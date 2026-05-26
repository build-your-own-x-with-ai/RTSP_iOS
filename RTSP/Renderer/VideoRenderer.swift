import Foundation
import AVFoundation
import CoreMedia
import CoreVideo
import UIKit
import Combine

@MainActor
class VideoRenderer: ObservableObject {
    private var displayLayer: AVSampleBufferDisplayLayer?
    private var formatDescription: CMFormatDescription?
    private var frameCount: Int = 0
    private var lastFrameTime: Date?

    @Published var currentFPS: Double = 0.0

    var onDebugMessage: ((DebugMessage) -> Void)?

    func configure(with layer: AVSampleBufferDisplayLayer) {
        self.displayLayer = layer

        // 配置显示层
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor

        // 创建 timebase 用于控制播放
        var timebase: CMTimebase?
        let status = CMTimebaseCreateWithSourceClock(
            allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(),
            timebaseOut: &timebase
        )

        if status == noErr, let timebase = timebase {
            layer.controlTimebase = timebase

            // 设置初始时间
            CMTimebaseSetTime(timebase, time: .zero)

            // 立即开始播放（设置速率为 1.0）
            CMTimebaseSetRate(timebase, rate: 1.0)

            print("📺 VideoRenderer: timebase 已配置，rate=\(CMTimebaseGetRate(timebase))")
        } else {
            print("📺 VideoRenderer: timebase 创建失败，status=\(status)")
        }

        // 监听错误
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name.AVSampleBufferDisplayLayerFailedToDecode,
            object: layer,
            queue: .main
        ) { notification in
            if let error = notification.userInfo?[AVSampleBufferDisplayLayerFailedToDecodeNotificationErrorKey] as? NSError {
                print("📺 显示层解码失败: \(error)")
                self.notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "显示层解码失败: \(error.localizedDescription)"))
            }
        }

        notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "视频渲染器已配置"))
    }

    func render(pixelBuffer: CVPixelBuffer, presentationTime: CMTime) {
        guard let displayLayer = displayLayer else {
            notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "显示层未配置"))
            return
        }

        // 如果显示层失败，尝试恢复
        if displayLayer.status == .failed {
            displayLayer.flush()
            print("📺 VideoRenderer: 显示层失败，已刷新队列")
        }

        // 打印 pixelBuffer 信息
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        // 创建或更新 format description
        if formatDescription == nil {
            var newFormatDescription: CMFormatDescription?
            let status = CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: pixelBuffer,
                formatDescriptionOut: &newFormatDescription
            )

            if status == noErr, let formatDesc = newFormatDescription {
                formatDescription = formatDesc
                notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "渲染器 format description 创建成功，分辨率: \(width)x\(height)"))
            } else {
                notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "创建 format description 失败: \(status)"))
                return
            }
        }

        guard let formatDescription = formatDescription else { return }

        // 创建 sample buffer
        var timingInfo = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: formatDescription,
            sampleTiming: &timingInfo,
            sampleBufferOut: &sampleBuffer
        )

        guard status == noErr, let sampleBuffer = sampleBuffer else {
            notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "创建 sample buffer 失败: \(status)"))
            return
        }

        // 渲染到显示层
        if displayLayer.isReadyForMoreMediaData {
            displayLayer.enqueue(sampleBuffer)

            // 检查错误
            if let error = displayLayer.error {
                notifyDebug(DebugMessage(timestamp: Date(), type: .error, content: "显示层错误: \(error.localizedDescription)"))
                print("📺 VideoRenderer: 显示层错误: \(error)")
            }

            // 更新帧率统计
            updateFPS()

            // 每 30 帧输出一次渲染日志
            if frameCount == 1 {
                notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "首帧已渲染到显示层"))
                print("📺 VideoRenderer: 首帧已渲染，displayLayer.status=\(displayLayer.status.rawValue), frame=\(displayLayer.frame), error=\(String(describing: displayLayer.error))")
            } else if frameCount % 30 == 0 {
                print("📺 VideoRenderer: 已渲染 \(frameCount) 帧，status=\(displayLayer.status.rawValue), timebase rate=\(displayLayer.controlTimebase?.rate ?? 0)")
            }
        } else {
            // 显示层未就绪，刷新队列并重试
            displayLayer.flush()
            if displayLayer.isReadyForMoreMediaData {
                displayLayer.enqueue(sampleBuffer)
                updateFPS()
                print("📺 VideoRenderer: 刷新后成功渲染帧 \(frameCount + 1)")
            } else {
                print("📺 VideoRenderer: 显示层未就绪，跳过帧 \(frameCount + 1)")
            }
        }
    }

    private func updateFPS() {
        frameCount += 1

        let now = Date()
        if let lastTime = lastFrameTime {
            let elapsed = now.timeIntervalSince(lastTime)
            if elapsed >= 1.0 {
                let fps = Double(frameCount) / elapsed
                // 在主线程更新 @Published 属性
                Task { @MainActor in
                    self.currentFPS = fps
                }
                frameCount = 0
                lastFrameTime = now
            }
        } else {
            lastFrameTime = now
        }
    }

    func flush() {
        displayLayer?.flush()
        notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "显示层已刷新"))
    }

    func reset() {
        displayLayer?.flush()
        formatDescription = nil
        frameCount = 0
        lastFrameTime = nil
        currentFPS = 0.0
        notifyDebug(DebugMessage(timestamp: Date(), type: .info, content: "渲染器已重置"))
    }

    private func notifyDebug(_ message: DebugMessage) {
        onDebugMessage?(message)
    }
}
