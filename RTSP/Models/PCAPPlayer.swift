import Foundation
import AVFoundation
import VideoToolbox
import Combine

// MARK: - PCAP 播放器

@MainActor
class PCAPPlayer: ObservableObject {
    @Published var isPlaying = false
    @Published var currentFrame = 0
    @Published var totalFrames = 0
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0

    private var frames: [VideoFrame] = []
    private var playbackTimer: Timer?
    private let decoder = H264Decoder()
    private let renderer = VideoRenderer()
    let displayLayer = AVSampleBufferDisplayLayer()

    init() {
        Task {
            await decoder.setFrameDecodedHandler { [weak self] pixelBuffer, presentationTime in
                Task { @MainActor in
                    self?.renderer.render(pixelBuffer: pixelBuffer, presentationTime: presentationTime)
                }
            }
        }
    }

    func loadPCAP(url: URL) async throws {
        let data = try Data(contentsOf: url)
        let parser = PCAPParser()
        let packets = try parser.parse(data)

        // 提取 RTP 包并解析为视频帧
        var rtpPackets: [RTPPacket] = []
        for packet in packets {
            if packet.type == .rtp, let rtpPacket = parseRTPFromPCAP(packet.data) {
                rtpPackets.append(rtpPacket)
            }
        }

        // 按时间戳排序
        rtpPackets.sort { $0.timestamp < $1.timestamp }

        // 解析 NAL units
        let nalParser = NALUnitParser()
        var videoFrames: [VideoFrame] = []
        var currentFrameNALs: [NALUnit] = []
        var lastTimestamp: UInt32 = 0

        for rtpPacket in rtpPackets {
            if let nalUnits = nalParser.parseH264Payload(rtpPacket.payload) {
                for nalUnit in nalUnits {
                    // 检测帧边界 (IDR 或 Non-IDR slice)
                    if nalUnit.type == .idr || nalUnit.type == .slice {
                        if !currentFrameNALs.isEmpty {
                            videoFrames.append(VideoFrame(
                                nalUnits: currentFrameNALs,
                                timestamp: lastTimestamp
                            ))
                            currentFrameNALs = []
                        }
                    }
                    currentFrameNALs.append(nalUnit)
                    lastTimestamp = rtpPacket.timestamp
                }
            }
        }

        // 添加最后一帧
        if !currentFrameNALs.isEmpty {
            videoFrames.append(VideoFrame(
                nalUnits: currentFrameNALs,
                timestamp: lastTimestamp
            ))
        }

        frames = videoFrames
        totalFrames = frames.count
        currentFrame = 0

        if let firstFrame = frames.first {
            duration = Double(frames.last?.timestamp ?? 0 - firstFrame.timestamp) / 90000.0
        }

        // 配置解码器
        if let sps = frames.first?.nalUnits.first(where: { $0.type == .sps }),
           let pps = frames.first?.nalUnits.first(where: { $0.type == .pps }) {
            try await decoder.configure(sps: sps.data, pps: pps.data)
        }

        // 配置渲染器
        renderer.configure(with: displayLayer)

        // 显示第一帧
        try await showFrame(0)
    }

    func play() {
        guard !isPlaying, currentFrame < totalFrames else { return }

        isPlaying = true
        playbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.nextFrame()
            }
        }
    }

    func pause() {
        isPlaying = false
        playbackTimer?.invalidate()
        playbackTimer = nil
    }

    func nextFrame() async {
        guard currentFrame < totalFrames - 1 else {
            pause()
            return
        }

        currentFrame += 1
        try? await showFrame(currentFrame)
    }

    func previousFrame() async {
        guard currentFrame > 0 else { return }

        currentFrame -= 1
        try? await showFrame(currentFrame)
    }

    func seekToFrame(_ frame: Int) async {
        guard frame >= 0 && frame < totalFrames else { return }

        currentFrame = frame
        try? await showFrame(currentFrame)
    }

    private func showFrame(_ index: Int) async throws {
        guard index >= 0 && index < frames.count else { return }

        let frame = frames[index]

        // 解码并显示
        for nalUnit in frame.nalUnits {
            try await decoder.decode(nalUnit: nalUnit, timestamp: frame.timestamp)
        }

        // 更新当前时间
        if let firstFrame = frames.first {
            currentTime = Double(frame.timestamp - firstFrame.timestamp) / 90000.0
        }
    }

    private func parseRTPFromPCAP(_ data: Data) -> RTPPacket? {
        // 跳过 Ethernet (14) + IP (20) + UDP (8) = 42 字节
        guard data.count > 42 else { return nil }

        let rtpData = data.subdata(in: 42..<data.count)
        guard rtpData.count >= 12 else { return nil }

        let byte0 = rtpData[0]
        let byte1 = rtpData[1]

        let version = (byte0 >> 6) & 0x03
        guard version == 2 else { return nil }

        let padding = (byte0 & 0x20) != 0
        let hasExtension = (byte0 & 0x10) != 0
        let csrcCount = byte0 & 0x0F
        let marker = (byte1 & 0x80) != 0
        let payloadType = byte1 & 0x7F

        let sequenceNumber = UInt16(rtpData[2]) << 8 | UInt16(rtpData[3])
        let timestamp = UInt32(rtpData[4]) << 24 | UInt32(rtpData[5]) << 16 |
                       UInt32(rtpData[6]) << 8 | UInt32(rtpData[7])
        let ssrc = UInt32(rtpData[8]) << 24 | UInt32(rtpData[9]) << 16 |
                  UInt32(rtpData[10]) << 8 | UInt32(rtpData[11])

        var headerLength = 12 + Int(csrcCount) * 4

        if hasExtension && rtpData.count > headerLength + 4 {
            let extensionLength = Int(UInt16(rtpData[headerLength + 2]) << 8 | UInt16(rtpData[headerLength + 3])) * 4
            headerLength += 4 + extensionLength
        }

        guard rtpData.count > headerLength else { return nil }

        var payloadData = rtpData.subdata(in: headerLength..<rtpData.count)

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
}

struct VideoFrame {
    let nalUnits: [NALUnit]
    let timestamp: UInt32
}

// MARK: - PCAP 解析器

class PCAPParser {
    func parse(_ data: Data) throws -> [CapturedPacket] {
        var packets: [CapturedPacket] = []
        var offset = 24 // Skip PCAP file header

        while offset < data.count {
            // Read packet header (16 bytes)
            guard offset + 16 <= data.count else { break }

            // 使用安全的方式读取，避免内存对齐问题
            var ts_sec: UInt32 = 0
            var ts_usec: UInt32 = 0
            var incl_len: UInt32 = 0

            data.withUnsafeBytes { ptr in
                let baseAddress = ptr.baseAddress!.advanced(by: offset)
                memcpy(&ts_sec, baseAddress, 4)
                memcpy(&ts_usec, baseAddress.advanced(by: 4), 4)
                memcpy(&incl_len, baseAddress.advanced(by: 8), 4)
            }

            offset += 16

            guard offset + Int(incl_len) <= data.count else { break }

            let packetData = data.subdata(in: offset..<offset + Int(incl_len))
            offset += Int(incl_len)

            // Parse packet
            if let packet = parsePacket(packetData, timestamp: TimeInterval(ts_sec) + TimeInterval(ts_usec) / 1_000_000) {
                packets.append(packet)
            }
        }

        return packets
    }

    private func parsePacket(_ data: Data, timestamp: TimeInterval) -> CapturedPacket? {
        guard data.count > 42 else { return nil }

        // Parse IP header
        let ipHeaderStart = 14 // After Ethernet
        var `protocol` = data[ipHeaderStart + 9]

        let srcIP = "\(data[ipHeaderStart + 12]).\(data[ipHeaderStart + 13]).\(data[ipHeaderStart + 14]).\(data[ipHeaderStart + 15])"
        let dstIP = "\(data[ipHeaderStart + 16]).\(data[ipHeaderStart + 17]).\(data[ipHeaderStart + 18]).\(data[ipHeaderStart + 19])"

        if `protocol` == 17 { // UDP
            let udpHeaderStart = ipHeaderStart + 20
            let srcPort = Int(UInt16(data[udpHeaderStart]) << 8 | UInt16(data[udpHeaderStart + 1]))
            let dstPort = Int(UInt16(data[udpHeaderStart + 2]) << 8 | UInt16(data[udpHeaderStart + 3]))

            return CapturedPacket(
                timestamp: Date(timeIntervalSince1970: timestamp),
                type: .rtp,
                direction: .incoming,
                data: data,
                sourceIP: srcIP,
                sourcePort: srcPort,
                destIP: dstIP,
                destPort: dstPort
            )
        }

        return nil
    }
}
