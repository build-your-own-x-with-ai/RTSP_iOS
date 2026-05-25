import Foundation
import Network

enum RTSPError: Error {
    case invalidURL
    case connectionFailed
    case sendFailed
    case receiveFailed
    case invalidResponse
    case serverError(Int, String)
    case timeout
}

actor RTSPClient {
    private var connection: NWConnection?
    private var cseq: Int = 1
    private var sessionId: String?
    private var rtspURL: URL?
    private var contentBase: String?

    var onDebugMessage: ((DebugMessage) -> Void)?
    var onPacketCapture: ((Data, String, Int, String, Int, Bool) -> Void)?  // data, srcIP, srcPort, dstIP, dstPort, isOutgoing

    func setDebugMessageHandler(_ handler: @escaping (DebugMessage) -> Void) {
        self.onDebugMessage = handler
    }

    func setPacketCaptureHandler(_ handler: @escaping (Data, String, Int, String, Int, Bool) -> Void) {
        self.onPacketCapture = handler
    }

    func connect(urlString: String) async throws {
        guard let url = URL(string: urlString),
              let host = url.host,
              let scheme = url.scheme,
              scheme == "rtsp" else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "无效的 RTSP URL: \(urlString)"))
            throw RTSPError.invalidURL
        }

        self.rtspURL = url
        let port = url.port ?? 554

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "正在连接到 \(host):\(port)..."))

        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(integerLiteral: UInt16(port)))
        let connection = NWConnection(to: endpoint, using: .tcp)

        self.connection = connection

        return try await withCheckedThrowingContinuation { continuation in
            var resumed = false

            connection.stateUpdateHandler = { state in
                Task {
                    switch state {
                    case .ready:
                        await self.notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "TCP 连接已建立"))
                        if !resumed {
                            resumed = true
                            continuation.resume()
                        }
                    case .failed(let error):
                        await self.notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "连接失败: \(error.localizedDescription)"))
                        if !resumed {
                            resumed = true
                            continuation.resume(throwing: RTSPError.connectionFailed)
                        }
                    case .waiting(let error):
                        await self.notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "等待连接: \(error.localizedDescription)"))
                    case .cancelled:
                        if !resumed {
                            resumed = true
                            continuation.resume(throwing: RTSPError.connectionFailed)
                        }
                    default:
                        break
                    }
                }
            }

            connection.start(queue: .global())
        }
    }

    func sendOptions() async throws -> RTSPResponse {
        guard let url = rtspURL else {
            throw RTSPError.invalidURL
        }

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "发送 OPTIONS 命令"))

        let request = RTSPRequest(
            method: "OPTIONS",
            url: url.absoluteString,
            headers: [
                "User-Agent": "RTSPPlayer/1.0"
            ],
            cseq: cseq
        )

        cseq += 1
        return try await sendRequest(request)
    }

    func sendDescribe() async throws -> (RTSPResponse, SDPInfo) {
        guard let url = rtspURL else {
            throw RTSPError.invalidURL
        }

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "发送 DESCRIBE 命令"))

        let request = RTSPRequest(
            method: "DESCRIBE",
            url: url.absoluteString,
            headers: [
                "User-Agent": "RTSPPlayer/1.0",
                "Accept": "application/sdp"
            ],
            cseq: cseq
        )

        cseq += 1
        let response = try await sendRequest(request)

        guard let body = response.body,
              let sdpInfo = SDPInfo.parse(from: body) else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "无法解析 SDP"))
            throw RTSPError.invalidResponse
        }

        if let base = response.header("content-base") {
            self.contentBase = base
            await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "Content-Base: \(base)"))
        }

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "SDP 解析成功，找到 \(sdpInfo.mediaDescriptions.count) 个媒体轨道"))

        return (response, sdpInfo)
    }

    func sendSetup(trackURL: String, clientPorts: (Int, Int)) async throws -> RTSPResponse {
        let fullURL: String
        if trackURL.hasPrefix("rtsp://") {
            fullURL = trackURL
        } else if let base = contentBase {
            fullURL = base + trackURL
        } else if let url = rtspURL {
            fullURL = url.deletingLastPathComponent().appendingPathComponent(trackURL).absoluteString
        } else {
            throw RTSPError.invalidURL
        }

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "发送 SETUP 命令，轨道: \(trackURL)"))
        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "客户端端口: \(clientPorts.0)-\(clientPorts.1)"))

        let transport = "RTP/AVP;unicast;client_port=\(clientPorts.0)-\(clientPorts.1)"

        let request = RTSPRequest(
            method: "SETUP",
            url: fullURL,
            headers: [
                "User-Agent": "RTSPPlayer/1.0",
                "Transport": transport
            ],
            cseq: cseq
        )

        cseq += 1
        let response = try await sendRequest(request)

        if let session = response.header("session") {
            self.sessionId = session.components(separatedBy: ";").first
            await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "会话 ID: \(self.sessionId ?? "")"))
        }

        if let transport = response.header("transport") {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "传输参数: \(transport)"))
        }

        return response
    }

    func sendPlay(sessionURL: String) async throws -> RTSPResponse {
        guard let session = sessionId else {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "没有会话 ID，无法发送 PLAY"))
            throw RTSPError.invalidResponse
        }

        let fullURL: String
        if sessionURL.hasPrefix("rtsp://") {
            fullURL = sessionURL
        } else if let base = contentBase {
            fullURL = base
        } else if let url = rtspURL {
            fullURL = url.deletingLastPathComponent().absoluteString + "/"
        } else {
            throw RTSPError.invalidURL
        }

        await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "发送 PLAY 命令"))

        let request = RTSPRequest(
            method: "PLAY",
            url: fullURL,
            headers: [
                "User-Agent": "RTSPPlayer/1.0",
                "Session": session,
                "Range": "npt=0.000-"
            ],
            cseq: cseq
        )

        cseq += 1
        let response = try await sendRequest(request)

        if let rtpInfo = response.header("rtp-info") {
            await notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "RTP-Info: \(rtpInfo)"))
        }

        return response
    }

    func sendTeardown() async throws {
        guard let session = sessionId,
              let url = rtspURL else {
            return
        }

        let request = RTSPRequest(
            method: "TEARDOWN",
            url: url.absoluteString,
            headers: [
                "User-Agent": "RTSPPlayer/1.0",
                "Session": session
            ],
            cseq: cseq
        )

        cseq += 1
        _ = try? await sendRequest(request)
    }

    func disconnect() {
        connection?.cancel()
        connection = nil
        sessionId = nil
        cseq = 1
    }

    private func sendRequest(_ request: RTSPRequest) async throws -> RTSPResponse {
        guard let connection = connection else {
            throw RTSPError.connectionFailed
        }

        let requestData = request.formatted().data(using: .utf8)!

        let debugMsg = DebugMessage(
            timestamp: Date(),
            type: .request,
            content: request.formatted()
        )
        await notifyDebug(debugMsg)

        // Capture outgoing RTSP packet
        if let host = rtspURL?.host {
            let port = rtspURL?.port ?? 554
            let localIP = getLocalIPAddress() ?? "0.0.0.0"
            onPacketCapture?(requestData, localIP, 0, host, port, true)
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: requestData, completion: .contentProcessed { error in
                if let error = error {
                    continuation.resume(throwing: RTSPError.sendFailed)
                } else {
                    continuation.resume()
                }
            })
        }

        let responseData = try await receiveResponse()
        let response = try parseResponse(responseData)

        let responseDebugMsg = DebugMessage(
            timestamp: Date(),
            type: .response,
            content: String(data: responseData, encoding: .utf8) ?? "Invalid response"
        )
        await notifyDebug(responseDebugMsg)

        // Capture incoming RTSP packet
        if let host = rtspURL?.host {
            let port = rtspURL?.port ?? 554
            let localIP = getLocalIPAddress() ?? "0.0.0.0"
            onPacketCapture?(responseData, host, port, localIP, 0, false)
        }

        if !response.isSuccess {
            throw RTSPError.serverError(response.statusCode, response.statusText)
        }

        return response
    }

    private func receiveResponse() async throws -> Data {
        guard let connection = connection else {
            throw RTSPError.connectionFailed
        }

        return try await withCheckedThrowingContinuation { continuation in
            var receivedData = Data()
            var headerComplete = false
            var contentLength = 0

            func receiveNext() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, isComplete, error in
                    if let error = error {
                        continuation.resume(throwing: RTSPError.receiveFailed)
                        return
                    }

                    if let data = data {
                        receivedData.append(data)

                        if !headerComplete {
                            if let headerEnd = receivedData.range(of: "\r\n\r\n".data(using: .utf8)!) {
                                headerComplete = true
                                let headerData = receivedData[..<headerEnd.upperBound]
                                if let headerString = String(data: headerData, encoding: .utf8) {
                                    for line in headerString.components(separatedBy: "\r\n") {
                                        if line.lowercased().hasPrefix("content-length:") {
                                            let value = line.components(separatedBy: ":")[1].trimmingCharacters(in: .whitespaces)
                                            contentLength = Int(value) ?? 0
                                            break
                                        }
                                    }
                                }

                                if contentLength == 0 {
                                    continuation.resume(returning: receivedData)
                                    return
                                }
                            }
                        }

                        if headerComplete {
                            if let headerEnd = receivedData.range(of: "\r\n\r\n".data(using: .utf8)!) {
                                let bodyData = receivedData[headerEnd.upperBound...]
                                if bodyData.count >= contentLength {
                                    continuation.resume(returning: receivedData)
                                    return
                                }
                            }
                        }
                    }

                    if isComplete {
                        continuation.resume(returning: receivedData)
                        return
                    }

                    receiveNext()
                }
            }

            receiveNext()
        }
    }

    private func parseResponse(_ data: Data) throws -> RTSPResponse {
        guard let responseString = String(data: data, encoding: .utf8) else {
            throw RTSPError.invalidResponse
        }

        let parts = responseString.components(separatedBy: "\r\n\r\n")
        let headerPart = parts[0]
        let body = parts.count > 1 ? parts[1] : nil

        let lines = headerPart.components(separatedBy: "\r\n")
        guard let statusLine = lines.first else {
            throw RTSPError.invalidResponse
        }

        let statusComponents = statusLine.split(separator: " ", maxSplits: 2)
        guard statusComponents.count >= 3 else {
            throw RTSPError.invalidResponse
        }

        let statusCode = Int(statusComponents[1]) ?? 0
        let statusText = String(statusComponents[2])

        var headers: [String: String] = [:]
        var cseq = 0

        for line in lines.dropFirst() {
            if let colonIndex = line.firstIndex(of: ":") {
                let key = String(line[..<colonIndex]).trimmingCharacters(in: .whitespaces).lowercased()
                let value = String(line[line.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)
                headers[key] = value

                if key == "cseq" {
                    cseq = Int(value) ?? 0
                }
            }
        }

        return RTSPResponse(
            statusCode: statusCode,
            statusText: statusText,
            headers: headers,
            body: body,
            cseq: cseq
        )
    }

    private func notifyDebug(_ message: DebugMessage) async {
        onDebugMessage?(message)
    }

    private func getLocalIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?

        guard getifaddrs(&ifaddr) == 0 else { return nil }
        guard let firstAddr = ifaddr else { return nil }

        for ifptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ifptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family

            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name == "pdp_ip0" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                               &hostname, socklen_t(hostname.count),
                               nil, socklen_t(0), NI_NUMERICHOST)
                    address = String(cString: hostname)
                }
            }
        }

        freeifaddrs(ifaddr)
        return address
    }
}
