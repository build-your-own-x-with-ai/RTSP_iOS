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
        var pcapData = Data()

        // PCAP 文件头
        var header = PCAPFileHeader()
        pcapData.append(Data(bytes: &header, count: MemoryLayout<PCAPFileHeader>.size))

        // 写入每个数据包
        for packet in packets {
            // 构建完整的网络包：Ethernet + IP + UDP/TCP + 数据
            var packetData = Data()

            // Ethernet 头 (14 字节)
            let ethernetHeader = buildEthernetHeader()
            packetData.append(ethernetHeader)

            // IP 头 (20 字节)
            let ipHeader = buildIPHeader(
                sourceIP: packet.sourceIP,
                destIP: packet.destIP,
                protocol: packet.type == .rtsp ? 6 : 17, // TCP=6, UDP=17
                payloadLength: packet.data.count + (packet.type == .rtsp ? 20 : 8)
            )
            packetData.append(ipHeader)

            // TCP/UDP 头
            if packet.type == .rtsp {
                // TCP 头 (20 字节)
                let tcpHeader = buildTCPHeader(
                    sourcePort: UInt16(packet.sourcePort),
                    destPort: UInt16(packet.destPort),
                    dataLength: packet.data.count
                )
                packetData.append(tcpHeader)
            } else {
                // UDP 头 (8 字节)
                let udpHeader = buildUDPHeader(
                    sourcePort: UInt16(packet.sourcePort),
                    destPort: UInt16(packet.destPort),
                    length: UInt16(8 + packet.data.count)
                )
                packetData.append(udpHeader)
            }

            // 数据
            packetData.append(packet.data)

            // PCAP 包头
            var packetHeader = PCAPPacketHeader(
                ts_sec: UInt32(packet.timestamp.timeIntervalSince1970),
                ts_usec: UInt32((packet.timestamp.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)) * 1_000_000),
                incl_len: UInt32(packetData.count),
                orig_len: UInt32(packetData.count)
            )
            pcapData.append(Data(bytes: &packetHeader, count: MemoryLayout<PCAPPacketHeader>.size))
            pcapData.append(packetData)
        }

        return pcapData
    }

    private func buildEthernetHeader() -> Data {
        var header = Data(count: 14)
        // Destination MAC (6 bytes) - all zeros
        // Source MAC (6 bytes) - all zeros
        // Type (2 bytes) - 0x0800 = IPv4
        header[12] = 0x08
        header[13] = 0x00
        return header
    }

    private func buildIPHeader(sourceIP: String, destIP: String, protocol: UInt8, payloadLength: Int) -> Data {
        var header = Data(count: 20)

        // Version (4) + Header length (4) = 0x45
        header[0] = 0x45
        // TOS
        header[1] = 0x00
        // Total length
        let totalLength = UInt16(20 + payloadLength)
        header[2] = UInt8(totalLength >> 8)
        header[3] = UInt8(totalLength & 0xFF)
        // ID
        header[4] = 0x00
        header[5] = 0x00
        // Flags + Fragment offset
        header[6] = 0x40  // Don't fragment
        header[7] = 0x00
        // TTL
        header[8] = 64
        // Protocol
        header[9] = `protocol`
        // Checksum (fill with 0 first)
        header[10] = 0x00
        header[11] = 0x00
        // Source IP
        if let srcIP = ipStringToBytes(sourceIP) {
            header[12..<16] = srcIP
        }
        // Destination IP
        if let dstIP = ipStringToBytes(destIP) {
            header[16..<20] = dstIP
        }

        // Calculate checksum
        let checksum = calculateChecksum(header)
        header[10] = UInt8(checksum >> 8)
        header[11] = UInt8(checksum & 0xFF)

        return header
    }

    private func buildUDPHeader(sourcePort: UInt16, destPort: UInt16, length: UInt16) -> Data {
        var header = Data(count: 8)

        // Source port
        header[0] = UInt8(sourcePort >> 8)
        header[1] = UInt8(sourcePort & 0xFF)
        // Destination port
        header[2] = UInt8(destPort >> 8)
        header[3] = UInt8(destPort & 0xFF)
        // Length
        header[4] = UInt8(length >> 8)
        header[5] = UInt8(length & 0xFF)
        // Checksum (optional, set to 0)
        header[6] = 0x00
        header[7] = 0x00

        return header
    }

    private func buildTCPHeader(sourcePort: UInt16, destPort: UInt16, dataLength: Int) -> Data {
        var header = Data(count: 20)

        // Source port
        header[0] = UInt8(sourcePort >> 8)
        header[1] = UInt8(sourcePort & 0xFF)
        // Destination port
        header[2] = UInt8(destPort >> 8)
        header[3] = UInt8(destPort & 0xFF)
        // Sequence number (set to 0)
        header[4..<8] = Data(count: 4)
        // Acknowledgment number (set to 0)
        header[8..<12] = Data(count: 4)
        // Data offset (5 * 4 = 20 bytes) + reserved + flags
        header[12] = 0x50  // Data offset = 5
        header[13] = 0x18  // PSH + ACK
        // Window size
        header[14] = 0xFF
        header[15] = 0xFF
        // Checksum (set to 0)
        header[16] = 0x00
        header[17] = 0x00
        // Urgent pointer
        header[18] = 0x00
        header[19] = 0x00

        return header
    }

    private func ipStringToBytes(_ ip: String) -> Data? {
        let parts = ip.split(separator: ".").compactMap { UInt8($0) }
        guard parts.count == 4 else { return nil }
        return Data(parts)
    }

    private func calculateChecksum(_ data: Data) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0

        while i < data.count - 1 {
            let word = UInt32(data[i]) << 8 | UInt32(data[i + 1])
            sum += word
            i += 2
        }

        if i < data.count {
            sum += UInt32(data[i]) << 8
        }

        while sum >> 16 != 0 {
            sum = (sum & 0xFFFF) + (sum >> 16)
        }

        return ~UInt16(sum & 0xFFFF)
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
