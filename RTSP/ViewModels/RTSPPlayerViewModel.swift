import Foundation
import SwiftUI
import Combine

@MainActor
class RTSPPlayerViewModel: ObservableObject {
    @Published var playbackState: PlaybackState = .idle
    @Published var debugMessages: [DebugMessage] = []
    @Published var statistics: StreamStatistics = StreamStatistics()
    @Published var urlString: String = "rtsp://192.168.1.254:554/xxx.mov"

    private let rtspClient = RTSPClient()
    private let rtpReceiver = RTPReceiver()
    private let nalParser = NALUnitParser()
    private var clientPorts: (Int, Int) = (50000, 50001)

    init() {
        Task {
            await rtspClient.setDebugMessageHandler { [weak self] message in
                Task { @MainActor in
                    self?.debugMessages.append(message)
                }
            }

            await rtpReceiver.setDebugMessageHandler { [weak self] message in
                Task { @MainActor in
                    self?.debugMessages.append(message)
                }
            }

            await rtpReceiver.setPacketReceivedHandler { [weak self] packet in
                Task { @MainActor in
                    await self?.handleRTPPacket(packet)
                }
            }

            await rtpReceiver.setStatisticsUpdateHandler { [weak self] received, lost in
                Task { @MainActor in
                    self?.statistics.packetsReceived = received
                    self?.statistics.packetsLost = lost
                }
            }
        }
    }

    func play() async {
        guard playbackState == .idle || playbackState == .stopped else {
            return
        }

        playbackState = .connecting
        addDebugMessage(.info, "开始连接 RTSP 服务器...")

        do {
            try await rtspClient.connect(urlString: urlString)
            addDebugMessage(.info, "TCP 连接成功")
            playbackState = .connected

            let optionsResponse = try await rtspClient.sendOptions()
            addDebugMessage(.info, "OPTIONS 成功: \(optionsResponse.statusCode)")

            let (_, sdpInfo) = try await rtspClient.sendDescribe()
            addDebugMessage(.info, "DESCRIBE 成功，收到 SDP")
            addDebugMessage(.info, "Session: \(sdpInfo.sessionName)")

            guard let videoTrack = sdpInfo.mediaDescriptions.first(where: { $0.mediaType == "video" }) else {
                throw RTSPError.invalidResponse
            }

            addDebugMessage(.info, "视频编码: \(videoTrack.rtpmap)")
            addDebugMessage(.info, "控制 URL: \(videoTrack.controlURL)")

            let setupResponse = try await rtspClient.sendSetup(
                trackURL: videoTrack.controlURL,
                clientPorts: clientPorts
            )
            addDebugMessage(.info, "SETUP 成功")

            if let transport = setupResponse.header("transport") {
                addDebugMessage(.info, "Transport: \(transport)")
            }
            if let session = setupResponse.header("session") {
                addDebugMessage(.info, "Session ID: \(session)")
            }

            let playResponse = try await rtspClient.sendPlay(sessionURL: "")
            addDebugMessage(.info, "PLAY 成功")

            if let rtpInfo = playResponse.header("rtp-info") {
                addDebugMessage(.info, "RTP-Info: \(rtpInfo)")
            }

            // 启动 RTP 接收器
            try await rtpReceiver.startReceiving(port: clientPorts.0)
            addDebugMessage(.info, "RTP 接收器已启动，监听端口 \(clientPorts.0)")

            playbackState = .playing
            addDebugMessage(.info, "开始播放")

        } catch {
            playbackState = .error(error.localizedDescription)
            addDebugMessage(.error, "错误: \(error.localizedDescription)")
        }
    }

    func stop() async {
        guard playbackState == .playing || playbackState == .paused else {
            return
        }

        addDebugMessage(.info, "停止播放")

        // 停止 RTP 接收器
        await rtpReceiver.stopReceiving()
        addDebugMessage(.info, "RTP 接收器已停止")

        do {
            try await rtspClient.sendTeardown()
            addDebugMessage(.info, "TEARDOWN 成功")
        } catch {
            addDebugMessage(.error, "TEARDOWN 失败: \(error.localizedDescription)")
        }

        await rtspClient.disconnect()
        nalParser.reset()
        playbackState = .stopped
    }

    func clearDebugMessages() {
        debugMessages.removeAll()
    }

    private func handleRTPPacket(_ packet: RTPPacket) async {
        if let nalUnits = nalParser.parseH264Payload(packet.payload) {
            for nalUnit in nalUnits {
                addDebugMessage(.rtpPacket, "NAL Unit: 类型=\(nalUnit.type), 大小=\(nalUnit.data.count) 字节")
                // TODO: 将 NAL unit 传递给解码器
            }
        }
    }

    private func addDebugMessage(_ type: MessageType, _ content: String) {
        let message = DebugMessage(timestamp: Date(), type: type, content: content)
        debugMessages.append(message)
    }
}
