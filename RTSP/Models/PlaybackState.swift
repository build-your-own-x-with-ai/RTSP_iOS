import Foundation

enum PlaybackState: Equatable {
    case idle
    case connecting
    case connected
    case playing
    case paused
    case stopped
    case error(String)

    var description: String {
        switch self {
        case .idle: return "空闲"
        case .connecting: return "连接中..."
        case .connected: return "已连接"
        case .playing: return "播放中"
        case .paused: return "已暂停"
        case .stopped: return "已停止"
        case .error(let message): return "错误: \(message)"
        }
    }

    static func == (lhs: PlaybackState, rhs: PlaybackState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle),
             (.connecting, .connecting),
             (.connected, .connected),
             (.playing, .playing),
             (.paused, .paused),
             (.stopped, .stopped):
            return true
        case (.error(let lhsMsg), .error(let rhsMsg)):
            return lhsMsg == rhsMsg
        default:
            return false
        }
    }
}
