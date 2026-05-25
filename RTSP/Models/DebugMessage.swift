import Foundation
import os.log

enum MessageType {
    case request
    case response
    case rtpPacket
    case error
    case info

    var icon: String {
        switch self {
        case .request: return "↑"
        case .response: return "↓"
        case .rtpPacket: return "📦"
        case .error: return "❌"
        case .info: return "ℹ️"
        }
    }

    var color: String {
        switch self {
        case .request: return "blue"
        case .response: return "green"
        case .rtpPacket: return "gray"
        case .error: return "red"
        case .info: return "orange"
        }
    }
}

struct DebugMessage: Identifiable {
    let id = UUID()
    let timestamp: Date
    let type: MessageType
    let content: String

    var formattedTimestamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: timestamp)
    }

    init(timestamp: Date, type: MessageType, content: String) {
        self.timestamp = timestamp
        self.type = type
        self.content = content

        // 同时输出到 Xcode Console
        let logger = Logger(subsystem: "com.polaroid.RTSP", category: "RTSP")
        let message = "\(type.icon) \(content)"

        switch type {
        case .error:
            logger.error("\(message)")
        case .info, .request, .response:
            logger.info("\(message)")
        case .rtpPacket:
            logger.debug("\(message)")
        }
    }
}

struct StreamStatistics {
    var packetsReceived: Int = 0
    var packetsLost: Int = 0
    var bytesReceived: Int = 0
    var framesDecoded: Int = 0
    var currentFPS: Double = 0.0
    var bitrate: Double = 0.0

    var packetLossRate: Double {
        let total = packetsReceived + packetsLost
        return total > 0 ? Double(packetsLost) / Double(total) * 100.0 : 0.0
    }
}
