import Foundation
import SwiftUI
import CoreMedia
import AVFoundation
import Combine

@MainActor
class RTSPPlayerViewModel: ObservableObject {
    @Published var playbackState: PlaybackState = .idle
    @Published var debugMessages: [DebugMessage] = []
    @Published var statistics: StreamStatistics = StreamStatistics()
    @Published var urlString: String = "rtsp://192.168.1.254/xxx.mov"

    private let rtspClient = RTSPClient()
    private let rtpReceiver = RTPReceiver()
    private let nalParser = NALUnitParser()
    private let decoder = H264Decoder()
    let renderer = VideoRenderer()
    let displayLayer = AVSampleBufferDisplayLayer()
    private var clientPorts: (Int, Int) = (50000, 50001)
    private var isDecoderConfigured = false
    private weak var packetCapture: PacketCapture?

    func setPacketCapture(_ capture: PacketCapture) {
        self.packetCapture = capture
    }

    init() {
        // 配置渲染器
        renderer.configure(with: displayLayer)

        Task {
            await rtspClient.setDebugMessageHandler { [weak self] message in
                Task { @MainActor in
                    self?.debugMessages.append(message)
                }
            }

            await rtspClient.setPacketCaptureHandler { [weak self] data, srcIP, srcPort, dstIP, dstPort, isOutgoing in
                Task { @MainActor in
                    if isOutgoing {
                        // Outgoing RTSP request
                        self?.packetCapture?.captureRTSPRequest(
                            method: "RTSP",
                            url: self?.urlString ?? "",
                            headers: [:],
                            data: data,
                            sourceIP: srcIP,
                            sourcePort: srcPort,
                            destIP: dstIP,
                            destPort: dstPort
                        )
                    } else {
                        // Incoming RTSP response
                        self?.packetCapture?.captureRTSPResponse(
                            statusCode: 200,
                            headers: [:],
                            data: data,
                            sourceIP: srcIP,
                            sourcePort: srcPort,
                            destIP: dstIP,
                            destPort: dstPort
                        )
                    }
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

            await rtpReceiver.setBitrateUpdateHandler { [weak self] bitrate in
                Task { @MainActor in
                    self?.statistics.bitrate = bitrate
                }
            }

            await rtpReceiver.setPacketCaptureHandler { [weak self] data, seq, ts, pt, ssrc in
                Task { @MainActor in
                    self?.packetCapture?.captureRTPPacket(
                        data: data,
                        sequence: seq,
                        timestamp: ts,
                        payloadType: pt,
                        ssrc: ssrc,
                        sourceIP: "192.168.1.254",
                        sourcePort: 6970,
                        destIP: "192.168.1.22",
                        destPort: 50000
                    )
                }
            }

            await decoder.setDebugMessageHandler { [weak self] message in
                Task { @MainActor in
                    self?.debugMessages.append(message)
                }
            }

            await decoder.setFrameDecodedHandler { [weak self] pixelBuffer, presentationTime in
                Task { @MainActor in
                    await self?.handleDecodedFrame(pixelBuffer, presentationTime)
                }
            }
        }

        renderer.onDebugMessage = { [weak self] message in
            Task { @MainActor in
                self?.debugMessages.append(message)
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

            // 提取 SPS/PPS 并配置解码器
            if let spropValue = videoTrack.spropParameterSets {
                let (sps, pps) = NALUnitParser.extractSPSPPS(from: spropValue)

                if let sps = sps, let pps = pps {
                    try await decoder.configure(sps: sps, pps: pps)
                    isDecoderConfigured = true
                    addDebugMessage(.info, "解码器配置成功")
                } else {
                    addDebugMessage(.error, "无法提取 SPS/PPS")
                }
            } else {
                addDebugMessage(.error, "SDP 中没有 sprop-parameter-sets")
            }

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

        // 刷新并重置解码器
        await decoder.flush()
        await decoder.reset()
        isDecoderConfigured = false
        addDebugMessage(.info, "解码器已重置")

        // 重置渲染器
        renderer.reset()
        addDebugMessage(.info, "渲染器已重置")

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
                // 只记录关键帧和错误，减少日志量
                if nalUnit.type == .idr || nalUnit.type == .sps || nalUnit.type == .pps {
                    addDebugMessage(.info, "NAL Unit: 类型=\(nalUnit.type), 大小=\(nalUnit.data.count) 字节")
                }

                // 如果解码器已配置，解码 NAL unit
                if isDecoderConfigured {
                    do {
                        try await decoder.decode(nalUnit: nalUnit, timestamp: packet.timestamp)
                    } catch {
                        addDebugMessage(.error, "解码错误: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func handleDecodedFrame(_ pixelBuffer: CVPixelBuffer, _ presentationTime: CMTime) async {
        statistics.framesDecoded += 1

        // 渲染视频帧
        renderer.render(pixelBuffer: pixelBuffer, presentationTime: presentationTime)

        // 每 30 帧输出一次日志
        if statistics.framesDecoded % 30 == 0 {
            addDebugMessage(.info, "已解码 \(statistics.framesDecoded) 帧，FPS: \(String(format: "%.1f", renderer.currentFPS))")
        }
    }

    private func addDebugMessage(_ type: MessageType, _ content: String) {
        let message = DebugMessage(timestamp: Date(), type: type, content: content)
        debugMessages.append(message)
    }
}
