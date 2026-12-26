import AppKit
import CoreImage
import SwiftUI

struct SketchMotionPreview: NSViewRepresentable {
    let document: SketchDocument
    let currentTime: TimeInterval
    let projectCanvasWidth: Double

    func makeNSView(context: Context) -> SketchMotionPreviewView { SketchMotionPreviewView() }
    func updateNSView(_ view: SketchMotionPreviewView, context: Context) {
        view.update(document: document, time: currentTime, projectCanvasWidth: projectCanvasWidth)
    }
}

@MainActor final class SketchMotionPreviewView: NSView {
    private let renderer = GraphicFrameRenderer()
    private let imageContext = CIContext(options: [.cacheIntermediates: false])
    private var document = SketchDocument()
    private var time: Double = 0
    private var projectWidth: Double = 3840
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resize
    }
    required init?(coder: NSCoder) { nil }
    override func layout() { super.layout(); render() }

    func update(document: SketchDocument, time: Double, projectCanvasWidth: Double) {
        guard self.document != document || self.time != time || projectWidth != projectCanvasWidth else { return }
        self.document = document; self.time = time; projectWidth = projectCanvasWidth
        render()
    }

    private func render() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.backingScaleFactor ?? 2
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        let extent = CGRect(origin: .zero, size: size)
        let transparent = CIImage(color: CIColor.clear).cropped(to: extent)
        let output = renderer.composite(document, time: time, size: size, projectWidth: projectWidth, over: transparent)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer?.contentsScale = scale
        layer?.contents = imageContext.createCGImage(output, from: extent)
        CATransaction.commit()
    }
}
