import SwiftUI

// 全局共享的 PacketCapture 实例
class SharedPacketCapture {
    static let shared = PacketCapture()
}

struct PlayerView: View {
    @StateObject private var viewModel = RTSPPlayerViewModel()
    @StateObject private var packetCapture = SharedPacketCapture.shared
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            // 播放器标签页
            PlayerTabView(viewModel: viewModel)
                .tabItem {
                    Label("播放器", systemImage: "play.rectangle")
                }
                .tag(0)

            // 抓包标签页
            CaptureTabView(packetCapture: packetCapture)
                .tabItem {
                    Label("抓包", systemImage: "network")
                }
                .tag(1)

            // PCAP 库标签页
            PCAPLibraryView()
                .tabItem {
                    Label("PCAP 库", systemImage: "folder")
                }
                .tag(2)
        }
        .onAppear {
            viewModel.setPacketCapture(packetCapture)
        }
    }
}

struct CaptureTabView: View {
    @ObservedObject var packetCapture: PacketCapture

    var body: some View {
        PacketCaptureView(capture: packetCapture)
    }
}

struct PlayerTabView: View {
    @ObservedObject var viewModel: RTSPPlayerViewModel

    var body: some View {
        VStack(spacing: 16) {
            Text("RTSP 播放器")
                .font(.largeTitle)
                .fontWeight(.bold)
                .padding(.top)

            VStack(alignment: .leading, spacing: 8) {
                Text("RTSP URL")
                    .font(.headline)

                TextField("rtsp://", text: $viewModel.urlString)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
            }
            .padding(.horizontal)

            // 视频播放区域
            ZStack {
                VideoPlayerView(displayLayer: viewModel.displayLayer)
                    .frame(height: 300)
                    .background(Color.black)
                    .cornerRadius(8)

                // 状态覆盖层
                if viewModel.playbackState != .playing {
                    VStack {
                        Image(systemName: stateIcon)
                            .font(.system(size: 50))
                            .foregroundColor(.white.opacity(0.8))

                        Text(stateText)
                            .font(.headline)
                            .foregroundColor(.white.opacity(0.8))
                            .padding(.top, 8)
                    }
                }
            }
            .frame(height: 300)
            .padding(.horizontal)

            HStack(spacing: 20) {
                Button(action: {
                    Task {
                        await viewModel.play()
                    }
                }) {
                    Label("播放", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(viewModel.playbackState == .playing ? Color.gray : Color.green)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }
                .disabled(viewModel.playbackState == .playing || viewModel.playbackState == .connecting)

                Button(action: {
                    Task {
                        await viewModel.stop()
                    }
                }) {
                    Label("停止", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.red)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                }
                .disabled(viewModel.playbackState == .idle || viewModel.playbackState == .stopped)
            }
            .padding(.horizontal)

            VStack(alignment: .leading, spacing: 8) {
                Text("状态: \(viewModel.playbackState.description)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                HStack {
                    VStack(alignment: .leading) {
                        Text("接收包数: \(viewModel.statistics.packetsReceived)")
                        Text("丢包数: \(viewModel.statistics.packetsLost)")
                        Text("已解码帧: \(viewModel.statistics.framesDecoded)")
                    }
                    .font(.caption)

                    Spacer()

                    VStack(alignment: .trailing) {
                        Text("FPS: \(String(format: "%.1f", viewModel.renderer.currentFPS))")
                        Text("码率: \(String(format: "%.1f", viewModel.statistics.bitrate / 1000)) kbps")
                    }
                    .font(.caption)
                }
            }
            .padding()
            .background(Color(red: 0.95, green: 0.95, blue: 0.97))
            .cornerRadius(8)
            .padding(.horizontal)

            DebugConsoleView(
                messages: viewModel.debugMessages,
                onClear: { viewModel.clearDebugMessages() }
            )
            .padding(.horizontal)

            Spacer()
        }
    }

    private var stateIcon: String {
        switch viewModel.playbackState {
        case .idle, .stopped:
            return "stop.circle"
        case .connecting, .connected:
            return "arrow.clockwise.circle"
        case .playing:
            return "play.circle"
        case .paused:
            return "pause.circle"
        case .error:
            return "exclamationmark.triangle"
        }
    }

    private var stateText: String {
        switch viewModel.playbackState {
        case .idle:
            return "空闲"
        case .connecting:
            return "连接中..."
        case .connected:
            return "已连接"
        case .playing:
            return "播放中"
        case .paused:
            return "已暂停"
        case .stopped:
            return "已停止"
        case .error(let message):
            return "错误: \(message)"
        }
    }
}

#Preview {
    PlayerView()
}
