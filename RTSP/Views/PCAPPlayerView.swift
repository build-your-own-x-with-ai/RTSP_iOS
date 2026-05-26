import SwiftUI
import AVFoundation

struct PCAPPlayerView: View {
    let file: PCAPFile
    @StateObject private var player = PCAPPlayer()
    @Environment(\.dismiss) var dismiss
    @State private var isLoading = true
    @State private var loadError: String?

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if isLoading {
                    VStack {
                        Spacer()
                        ProgressView("加载 PCAP 文件...")
                        if let error = loadError {
                            Text(error)
                                .foregroundColor(.red)
                                .padding()
                        }
                        Spacer()
                    }
                } else {
                    // 视频显示区域
                    VideoPlayerView(displayLayer: player.displayLayer)
                        .frame(height: 300)
                        .background(Color.black)

                    // 进度条
                    VStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { Double(player.currentFrame) },
                                set: { newValue in
                                    Task {
                                        await player.seekToFrame(Int(newValue))
                                    }
                                }
                            ),
                            in: 0...Double(max(player.totalFrames - 1, 0)),
                            step: 1
                        )
                        .disabled(player.isPlaying)

                        HStack {
                            Text(timeString(player.currentTime))
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Spacer()

                            Text("\(player.currentFrame + 1) / \(player.totalFrames)")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Spacer()

                            Text(timeString(player.duration))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding()

                    // 控制按钮
                    HStack(spacing: 40) {
                        Button {
                            Task {
                                await player.previousFrame()
                            }
                        } label: {
                            Image(systemName: "backward.frame.fill")
                                .font(.title)
                        }
                        .disabled(player.currentFrame == 0)

                        Button {
                            if player.isPlaying {
                                player.pause()
                            } else {
                                player.play()
                            }
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 60))
                        }

                        Button {
                            Task {
                                await player.nextFrame()
                            }
                        } label: {
                            Image(systemName: "forward.frame.fill")
                                .font(.title)
                        }
                        .disabled(player.currentFrame >= player.totalFrames - 1)
                    }
                    .padding()

                    Spacer()
                }
            }
            .navigationTitle(file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") {
                        player.pause()
                        dismiss()
                    }
                }
            }
            .task {
                do {
                    try await player.loadPCAP(url: file.url)
                    isLoading = false
                } catch {
                    loadError = "加载失败: \(error.localizedDescription)"
                }
            }
        }
    }

    private func timeString(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        let milliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 1000)
        return String(format: "%02d:%02d.%03d", minutes, seconds, milliseconds)
    }
}
