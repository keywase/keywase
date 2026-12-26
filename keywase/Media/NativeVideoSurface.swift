import AVFoundation
import AppKit
import SwiftUI

/// Input-transparent Apple playback layer: the editor owns shortcuts, scrub
/// gestures and overlays instead of competing with AVKit's transport controls.
struct NativeVideoSurface: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> VideoSurfaceNSView { VideoSurfaceNSView() }
    func updateNSView(_ view: VideoSurfaceNSView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

final class VideoSurfaceNSView: NSView {
    let playerLayer = AVPlayerLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true; layer = playerLayer
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = NSColor.black.cgColor
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
