import SwiftUI
import AVFoundation

struct VideoPlayerView: UIViewRepresentable {
    let displayLayer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> VideoDisplayView {
        let view = VideoDisplayView()
        view.backgroundColor = .black
        view.displayLayer = displayLayer
        return view
    }

    func updateUIView(_ uiView: VideoDisplayView, context: Context) {
        // 布局会在 layoutSubviews 中自动处理
    }
}

class VideoDisplayView: UIView {
    var displayLayer: AVSampleBufferDisplayLayer? {
        didSet {
            if let oldLayer = oldValue {
                oldLayer.removeFromSuperlayer()
            }
            if let newLayer = displayLayer {
                newLayer.frame = bounds
                newLayer.videoGravity = .resizeAspect
                newLayer.backgroundColor = UIColor.black.cgColor
                layer.insertSublayer(newLayer, at: 0)

                print("📺 VideoDisplayView: displayLayer 已添加，frame=\(bounds), status=\(newLayer.status.rawValue)")
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let layer = displayLayer {
            layer.frame = bounds
            print("📺 VideoDisplayView: layoutSubviews, frame=\(bounds), status=\(layer.status.rawValue)")
        }
    }
}
