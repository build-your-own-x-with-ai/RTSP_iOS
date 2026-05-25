import SwiftUI

struct PlayerView: View {
    @StateObject private var viewModel = RTSPPlayerViewModel()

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

            Rectangle()
                .fill(Color.black)
                .frame(height: 300)
                .overlay(
                    Text("视频预览区域")
                        .foregroundColor(.white)
                )
                .cornerRadius(8)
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
                    }
                    .font(.caption)

                    Spacer()

                    VStack(alignment: .trailing) {
                        Text("帧率: \(String(format: "%.1f", viewModel.statistics.currentFPS)) fps")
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
}

#Preview {
    PlayerView()
}
