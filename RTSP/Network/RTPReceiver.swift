import Foundation
import Network

struct RTPPacket {
    let version: UInt8
    let padding: Bool
    let hasExtension: Bool
    let csrcCount: UInt8
    let marker: Bool
    let payloadType: UInt8
    let sequenceNumber: UInt16
    let timestamp: UInt32
    let ssrc: UInt32
    let payload: Data
}

actor RTPReceiver {
    private var listener: NWListener?
    private var connection: NWConnection?
    private var isReceiving = false
    private var expectedSequence: UInt16 = 0
    private var packetsReceived: Int = 0
    private var packetsLost: Int = 0
    private var bytesReceived: Int = 0
    private var lastBitrateUpdate: Date?

    var onPacketReceived: ((RTPPacket) -> Void)?
    var onStatisticsUpdate: ((Int, Int) -> Void)?
    var onBitrateUpdate: ((Double) -> Void)?
    var onDebugMessage: ((DebugMessage) -> Void)?
    var onPacketCapture: ((Data, UInt16, UInt32, UInt8, UInt32) -> Void)?  // data, seq, ts, pt, ssrc

    func setPacketReceivedHandler(_ handler: @escaping (RTPPacket) -> Void) {
        self.onPacketReceived = handler
    }

    func setStatisticsUpdateHandler(_ handler: @escaping (Int, Int) -> Void) {
        self.onStatisticsUpdate = handler
    }

    func setBitrateUpdateHandler(_ handler: @escaping (Double) -> Void) {
        self.onBitrateUpdate = handler
    }

    func setDebugMessageHandler(_ handler: @escaping (DebugMessage) -> Void) {
        self.onDebugMessage = handler
    }

    func setPacketCaptureHandler(_ handler: @escaping (Data, UInt16, UInt32, UInt8, UInt32) -> Void) {
        self.onPacketCapture = handler
    }

    func startReceiving(port: Int) async throws {
        let parameters = NWParameters.udp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: .ipv4(.any),
            port: NWEndpoint.Port(integerLiteral: UInt16(port))
        )

        guard let listener = try? NWListener(using: parameters) else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "无法创建 UDP 监听器"))
            throw RTSPError.connectionFailed
        }

        self.listener = listener
        self.isReceiving = true

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "开始监听 UDP 端口 \(port)"))

        listener.stateUpdateHandler = { [weak self] state in
            Task {
                await self?.handleListenerState(state)
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            Task {
                await self?.handleNewConnection(connection)
            }
        }

        listener.start(queue: .global())
    }

    func stopReceiving() {
        isReceiving = false
        connection?.cancel()
        connection = nil
        listener?.cancel()
        listener = nil
    }

    private func handleListenerState(_ state: NWListener.State) async {
        switch state {
        case .ready:
            await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "RTP 接收器已启动，监听端口 \(listener?.port?.rawValue ?? 0)"))
        case .failed(let error):
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "UDP 监听器失败: \(error.localizedDescription)"))
        case .waiting(let error):
            await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "UDP 监听器等待: \(error.localizedDescription)"))
        default:
            break
        }
    }

    private func handleNewConnection(_ newConnection: NWConnection) async {
        guard connection == nil else {
            newConnection.cancel()
            return
        }

        self.connection = newConnection
        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "接收到新的 UDP 连接"))

        newConnection.stateUpdateHandler = { [weak self] state in
            Task {
                await self?.handleConnectionState(state)
            }
        }

        newConnection.start(queue: .global())

        Task {
            await receiveLoop()
        }
    }

    private func handleConnectionState(_ state: NWConnection.State) async {
        switch state {
        case .ready:
            await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "UDP 连接就绪"))
        case .failed(let error):
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "UDP 连接失败: \(error.localizedDescription)"))
        case .waiting(let error):
            await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "UDP 等待: \(error.localizedDescription)"))
        default:
            break
        }
    }

    private func receiveLoop() async {
        while isReceiving {
            guard let connection = connection else { break }

            do {
                let data = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
                        if let error = error {
                            continuation.resume(throwing: error)
                            return
                        }

                        if let data = data {
                            continuation.resume(returning: data)
                        } else if isComplete {
                            continuation.resume(throwing: NSError(domain: "RTP", code: -1, userInfo: [NSLocalizedDescriptionKey: "Connection closed"]))
                        }
                    }
                }

                if let packet = parseRTPPacket(data) {
                    // 捕获完整的 RTP 数据包
                    onPacketCapture?(data, packet.sequenceNumber, packet.timestamp, packet.payloadType, packet.ssrc)
                    await handlePacket(packet)
                }
            } catch {
                if isReceiving {
                    await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "接收 RTP 包错误: \(error.localizedDescription)"))
                }
                break
            }
        }
    }

    private func parseRTPPacket(_ data: Data) -> RTPPacket? {
        guard data.count >= 12 else { return nil }

        let byte0 = data[0]
        let byte1 = data[1]

        let version = (byte0 >> 6) & 0x03
        guard version == 2 else { return nil }

        let padding = (byte0 & 0x20) != 0
        let hasExtension = (byte0 & 0x10) != 0
        let csrcCount = byte0 & 0x0F

        let marker = (byte1 & 0x80) != 0
        let payloadType = byte1 & 0x7F

        let sequenceNumber = UInt16(data[2]) << 8 | UInt16(data[3])
        let timestamp = UInt32(data[4]) << 24 | UInt32(data[5]) << 16 | UInt32(data[6]) << 8 | UInt32(data[7])
        let ssrc = UInt32(data[8]) << 24 | UInt32(data[9]) << 16 | UInt32(data[10]) << 8 | UInt32(data[11])

        var headerLength = 12 + Int(csrcCount) * 4

        if hasExtension && data.count > headerLength + 4 {
            let extensionLength = Int(UInt16(data[headerLength + 2]) << 8 | UInt16(data[headerLength + 3])) * 4
            headerLength += 4 + extensionLength
        }

        guard data.count > headerLength else { return nil }

        var payloadData = data[headerLength...]

        if padding && payloadData.count > 0 {
            let paddingLength = Int(payloadData[payloadData.count - 1])
            if paddingLength <= payloadData.count {
                payloadData = payloadData.dropLast(paddingLength)
            }
        }

        return RTPPacket(
            version: version,
            padding: padding,
            hasExtension: hasExtension,
            csrcCount: csrcCount,
            marker: marker,
            payloadType: payloadType,
            sequenceNumber: sequenceNumber,
            timestamp: timestamp,
            ssrc: ssrc,
            payload: Data(payloadData)
        )
    }

    private func handlePacket(_ packet: RTPPacket) async {
        packetsReceived += 1
        bytesReceived += packet.payload.count

        // 计算码率（每秒更新一次）
        let now = Date()
        if let lastUpdate = lastBitrateUpdate {
            let elapsed = now.timeIntervalSince(lastUpdate)
            if elapsed >= 1.0 {
                let bitrate = Double(bytesReceived) * 8.0 / elapsed // bits per second
                onBitrateUpdate?(bitrate)
                bytesReceived = 0
                lastBitrateUpdate = now
            }
        } else {
            lastBitrateUpdate = now
        }

        if expectedSequence != 0 {
            let seqDiff = Int(packet.sequenceNumber) - Int(expectedSequence)
            if seqDiff > 0 {
                packetsLost += seqDiff
                await notifyDebug(DebugMessage(timestamp: Date(), type: .rtpPacket, content: "检测到丢包: \(seqDiff) 个包"))
            }
        }

        expectedSequence = packet.sequenceNumber &+ 1

        if packetsReceived % 100 == 0 {
            await notifyDebug(DebugMessage(
                timestamp: Date(),
                type: .rtpPacket,
                content: "RTP 统计: 接收 \(packetsReceived) 包，丢失 \(packetsLost) 包，序列号 \(packet.sequenceNumber)"
            ))
            onStatisticsUpdate?(packetsReceived, packetsLost)
        }

        onPacketReceived?(packet)
    }

    private func notifyDebug(_ message: DebugMessage) async {
        onDebugMessage?(message)
    }
}
