import Foundation
import Network
import Combine

// MARK: - 数据包类型

enum PacketType {
    case rtsp
    case rtp
    case rtcp
}

enum PacketDirection {
    case outgoing  // 发送
    case incoming  // 接收
}

// MARK: - 捕获的数据包

struct CapturedPacket: Identifiable {
    let id = UUID()
    let timestamp: Date
    let type: PacketType
    let direction: PacketDirection
    let data: Data
    let sourceIP: String
    let sourcePort: Int
    let destIP: String
    let destPort: Int

    // RTSP 特定
    var rtspMethod: String?
    var rtspStatusCode: Int?
    var rtspHeaders: [String: String]?

    // RTP 特定
    var rtpSequence: UInt16?
    var rtpTimestamp: UInt32?
    var rtpPayloadType: UInt8?
    var rtpSSRC: UInt32?

    var displayInfo: String {
        switch type {
        case .rtsp:
            if let method = rtspMethod {
                return "RTSP \(method)"
            } else if let code = rtspStatusCode {
                return "RTSP \(code)"
            }
            return "RTSP"
        case .rtp:
            if let seq = rtpSequence, let ts = rtpTimestamp {
                return "RTP seq=\(seq) ts=\(ts)"
            }
            return "RTP"
        case .rtcp:
            return "RTCP"
        }
    }

    var lengthInfo: String {
        "\(data.count) bytes"
    }

    var timeInfo: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: timestamp)
    }

    var directionIcon: String {
        direction == .outgoing ? "↑" : "↓"
    }
}

// MARK: - 数据包捕获器

@MainActor
class PacketCapture: ObservableObject {
    @Published var packets: [CapturedPacket] = []
    @Published var isCapturing = false
    @Published var filterType: PacketType?

    private var captureStartTime: Date?

    var filteredPackets: [CapturedPacket] {
        if let filter = filterType {
            return packets.filter { $0.type == filter }
        }
        return packets
    }

    var statistics: CaptureStatistics {
        CaptureStatistics(
            totalPackets: packets.count,
            rtspPackets: packets.filter { $0.type == .rtsp }.count,
            rtpPackets: packets.filter { $0.type == .rtp }.count,
            rtcpPackets: packets.filter { $0.type == .rtcp }.count,
            totalBytes: packets.reduce(0) { $0 + $1.data.count },
            duration: captureStartTime.map { Date().timeIntervalSince($0) } ?? 0
        )
    }

    func startCapture() {
        isCapturing = true
        captureStartTime = Date()
        packets.removeAll()
    }

    func stopCapture() {
        isCapturing = false
    }

    func clearCapture() {
        packets.removeAll()
        captureStartTime = nil
    }

    func captureRTSPRequest(method: String, url: String, headers: [String: String], data: Data, sourceIP: String, sourcePort: Int, destIP: String, destPort: Int) {
        guard isCapturing else { return }

        let packet = CapturedPacket(
            timestamp: Date(),
            type: .rtsp,
            direction: .outgoing,
            data: data,
            sourceIP: sourceIP,
            sourcePort: sourcePort,
            destIP: destIP,
            destPort: destPort,
            rtspMethod: method,
            rtspHeaders: headers
        )

        packets.append(packet)
    }

    func captureRTSPResponse(statusCode: Int, headers: [String: String], data: Data, sourceIP: String, sourcePort: Int, destIP: String, destPort: Int) {
        guard isCapturing else { return }

        let packet = CapturedPacket(
            timestamp: Date(),
            type: .rtsp,
            direction: .incoming,
            data: data,
            sourceIP: sourceIP,
            sourcePort: sourcePort,
            destIP: destIP,
            destPort: destPort,
            rtspStatusCode: statusCode,
            rtspHeaders: headers
        )

        packets.append(packet)
    }

    func captureRTPPacket(data: Data, sequence: UInt16, timestamp: UInt32, payloadType: UInt8, ssrc: UInt32, sourceIP: String, sourcePort: Int, destIP: String, destPort: Int) {
        guard isCapturing else { return }

        let packet = CapturedPacket(
            timestamp: Date(),
            type: .rtp,
            direction: .incoming,
            data: data,
            sourceIP: sourceIP,
            sourcePort: sourcePort,
            destIP: destIP,
            destPort: destPort,
            rtpSequence: sequence,
            rtpTimestamp: timestamp,
            rtpPayloadType: payloadType,
            rtpSSRC: ssrc
        )

        packets.append(packet)
    }

    func exportToPCAP() -> Data? {
        // 简化的 PCAP 导出（只包含原始数据）
        // 完整的 PCAP 格式需要更复杂的实现
        var pcapData = Data()

        // PCAP 文件头
        var header = PCAPFileHeader()
        pcapData.append(Data(bytes: &header, count: MemoryLayout<PCAPFileHeader>.size))

        // 写入每个数据包
        for packet in packets {
            var packetHeader = PCAPPacketHeader(
                ts_sec: UInt32(packet.timestamp.timeIntervalSince1970),
                ts_usec: UInt32((packet.timestamp.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)) * 1_000_000),
                incl_len: UInt32(packet.data.count),
                orig_len: UInt32(packet.data.count)
            )
            pcapData.append(Data(bytes: &packetHeader, count: MemoryLayout<PCAPPacketHeader>.size))
            pcapData.append(packet.data)
        }

        return pcapData
    }
}

// MARK: - 统计信息

struct CaptureStatistics {
    let totalPackets: Int
    let rtspPackets: Int
    let rtpPackets: Int
    let rtcpPackets: Int
    let totalBytes: Int
    let duration: TimeInterval

    var averageBitrate: Double {
        duration > 0 ? Double(totalBytes * 8) / duration : 0
    }
}

// MARK: - PCAP 格式

struct PCAPFileHeader {
    var magic_number: UInt32 = 0xa1b2c3d4
    var version_major: UInt16 = 2
    var version_minor: UInt16 = 4
    var thiszone: Int32 = 0
    var sigfigs: UInt32 = 0
    var snaplen: UInt32 = 65535
    var network: UInt32 = 1  // Ethernet
}

struct PCAPPacketHeader {
    var ts_sec: UInt32
    var ts_usec: UInt32
    var incl_len: UInt32
    var orig_len: UInt32
}
