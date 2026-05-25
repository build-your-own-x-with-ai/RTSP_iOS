import Foundation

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
