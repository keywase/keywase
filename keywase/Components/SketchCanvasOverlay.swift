import AVFoundation
import SwiftUI

/// Interaction and drawing surface for vector elements. Project geometry is
/// normalized, so this view can be replaced or resized without changing data.
struct SketchCanvasOverlay: View {
    private enum PointerInteraction {
        case none
        case drawing
        case moving
        case resizing
    }

    @ObservedObject var controller: SketchController
    @ObservedObject var playback: MediaPlaybackController
    let tool: CreativeTool
    let isTimelineContext: Bool
    let isInputEnabled: Bool
    let projectCanvasWidth: Double
    let framesPerSecond: Int
    @State private var pointerInteraction = PointerInteraction.none

    private var canInteract: Bool {
        isInputEnabled && isTimelineContext && tool != .motionPath
    }

    private var displayedTime: TimeInterval {
        playback.isPlaying ? playback.player.currentTime().seconds : playback.currentTime
    }

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(
                minimumInterval: 1 / Double(max(1, framesPerSecond)),
                paused: !playback.isPlaying
            )) { _ in
                ZStack {
                    SketchMotionPreview(
                        document: isTimelineContext ? renderDocument : SketchDocument(),
                        currentTime: displayedTime,
                        projectCanvasWidth: projectCanvasWidth
                    )
                    .allowsHitTesting(false)

                    Canvas { context, size in
                        if let draft = controller.draftElement, draft.kind != .text {
                            draw(draft, in: &context, size: size)
                        }

                        if isInputEnabled, tool == .select, !playback.isPlaying,
                           let selected = controller.selectionFrameElement,
                           selected.isVisible(at: displayedTime) {
                            drawSelection(for: selected, in: &context, size: size)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(pointerGesture(in: geometry.size))
            .onChange(of: geometry.size) { _, _ in cancelInteraction() }
        }
        .clipped()
        .allowsHitTesting(canInteract)
        .accessibilityLabel("Vector sketch canvas")
        .accessibilityHint("Draw with a creative tool, or select and transform an element.")
        .onChange(of: tool) { _, newTool in
            cancelInteraction()
            controller.activate(tool: newTool)
        }
        .onChange(of: isInputEnabled) { _, enabled in
            if !enabled { cancelInteraction() }
        }
        .onChange(of: isTimelineContext) { _, _ in cancelInteraction() }
        .onDisappear { cancelInteraction() }
        .transaction { $0.animation = nil }
    }

    private func pointerGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard canInteract, size.width > 0, size.height > 0 else { return }
                let point = normalized(value.location, in: size)

                if pointerInteraction == .none {
                    beginInteraction(at: value.startLocation,
                                     normalizedPoint: normalized(value.startLocation, in: size), size: size)
                }

                switch pointerInteraction {
                case .drawing:
                    controller.updateDraft(to: point)
                case .moving, .resizing:
                    controller.updateTransform(to: point)
                case .none:
                    break
                }
            }
            .onEnded { value in
                let point = normalized(value.location, in: size)
                switch pointerInteraction {
                case .drawing:
                    controller.updateDraft(to: point)
                    controller.finishElement()
                case .moving, .resizing:
                    controller.updateTransform(to: point)
                    controller.finishTransform()
                case .none:
                    break
                }
                pointerInteraction = .none
            }
    }

    private func beginInteraction(
        at location: CGPoint,
        normalizedPoint: SketchPoint,
        size: CGSize
    ) {
        playback.pause()
        if tool == .select {
            if let handle = resizeHandle(at: location, size: size) {
                controller.beginResizeSelected(handle: handle)
                pointerInteraction = .resizing
                return
            }

            if controller.selectElement(
                at: normalizedPoint,
                time: displayedTime,
                canvasSize: size,
                projectCanvasWidth: projectCanvasWidth
            ) != nil {
                controller.beginMoveSelected(at: normalizedPoint)
                pointerInteraction = .moving
            }
            return
        }

        guard tool.elementKind != nil else { return }
        let time = min(displayedTime, max(
            0,
            playback.duration - 1 / Double(max(1, framesPerSecond))
        ))
        playback.pause()
        playback.seek(to: time)
        controller.beginElement(
            tool: tool,
            at: normalizedPoint,
            time: time,
            timelineDuration: playback.duration
        )
        if controller.isDrawing {
            pointerInteraction = .drawing
        }
    }

    private func draw(
        _ element: SketchElement,
        in context: inout GraphicsContext,
        size: CGSize
    ) {
        guard let path = path(for: element, size: size) else { return }
        let style = element.style.sanitized()
        let strokeColor = color(style.strokeColor, opacity: style.opacity)
        let lineWidth = style.thickness * size.width / max(1, projectCanvasWidth)

        if style.isFillEnabled,
           element.kind == .rectangle || element.kind == .ellipse {
            context.fill(path, with: .color(color(style.fillColor, opacity: style.opacity * 0.72)))
        }

        if element.kind == .freehand, element.points.count == 1,
           let point = element.points.first {
            let center = pixel(point, size: size)
            context.fill(
                Path(ellipseIn: CGRect(
                    x: center.x - lineWidth / 2,
                    y: center.y - lineWidth / 2,
                    width: lineWidth,
                    height: lineWidth
                )),
                with: .color(strokeColor)
            )
        } else {
            context.stroke(
                path,
                with: .color(strokeColor),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func path(for element: SketchElement, size: CGSize) -> Path? {
        guard let first = element.points.first else { return nil }
        switch element.kind {
        case .freehand:
            return freehandPath(points: element.points, size: size)
        case .line:
            guard let last = element.points.last else { return nil }
            var path = Path()
            path.move(to: pixel(first, size: size))
            path.addLine(to: pixel(last, size: size))
            return path
        case .rectangle:
            return Path(pixelRect(element.bounds, size: size))
        case .ellipse:
            return Path(ellipseIn: pixelRect(element.bounds, size: size))
        case .arrow:
            guard let last = element.points.last else { return nil }
            return arrowPath(from: pixel(first, size: size), to: pixel(last, size: size))
        case .text:
            return Path(pixelRect(element.bounds, size: size))
        }
    }

    private func freehandPath(points: [SketchPoint], size: CGSize) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        let pixels = points.map { pixel($0, size: size) }
        path.move(to: pixel(first, size: size))
        guard pixels.count > 1 else { return path }
        if pixels.count == 2 {
            path.addLine(to: pixels[1])
            return path
        }

        for index in 1..<(pixels.count - 1) {
            let control = pixels[index]
            let next = pixels[index + 1]
            let midpoint = CGPoint(x: (control.x + next.x) / 2, y: (control.y + next.y) / 2)
            path.addQuadCurve(to: midpoint, control: control)
        }
        if let last = pixels.last { path.addLine(to: last) }
        return path
    }

    private func arrowPath(from start: CGPoint, to end: CGPoint) -> Path {
        var path = Path()
        path.move(to: start)
        path.addLine(to: end)
        let angle = atan2(end.y - start.y, end.x - start.x)
        let length = min(22, max(10, hypot(end.x - start.x, end.y - start.y) * 0.16))
        for offset in [-Double.pi * 0.82, Double.pi * 0.82] {
            path.move(to: end)
            path.addLine(to: CGPoint(
                x: end.x + cos(angle + offset) * length,
                y: end.y + sin(angle + offset) * length
            ))
        }
        return path
    }

    private func drawSelection(
        for element: SketchElement,
        in context: inout GraphicsContext,
        size: CGSize
    ) {
        let accent = Color(red: 0.82, green: 0.3, blue: 1)
        let rect = pixelRect(element.bounds, size: size).insetBy(dx: -5, dy: -5)
        context.stroke(
            Path(rect),
            with: .color(accent.opacity(0.9)),
            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
        )

        for (_, point) in handles(for: element, size: size) {
            context.fill(
                Path(roundedRect: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8), cornerRadius: 2),
                with: .color(Color.white)
            )
            context.stroke(
                Path(roundedRect: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8), cornerRadius: 2),
                with: .color(accent),
                lineWidth: 1.5
            )
        }
    }

    private func handles(
        for element: SketchElement,
        size: CGSize
    ) -> [(SketchResizeHandle, CGPoint)] {
        if element.kind == .line || element.kind == .arrow {
            guard let first = element.points.first, let last = element.points.last else { return [] }
            return [(.start, pixel(first, size: size)), (.end, pixel(last, size: size))]
        }

        let rect = pixelRect(element.bounds, size: size)
        return [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY)),
        ]
    }

    private func resizeHandle(at point: CGPoint, size: CGSize) -> SketchResizeHandle? {
        guard let selected = controller.selectionFrameElement,
              !selected.isLocked,
              selected.isVisible(at: displayedTime) else { return nil }
        return handles(for: selected, size: size).first {
            hypot($0.1.x - point.x, $0.1.y - point.y) <= 11
        }?.0
    }

    private func normalized(_ point: CGPoint, in size: CGSize) -> SketchPoint {
        SketchPoint(x: point.x / max(1, size.width), y: point.y / max(1, size.height))
    }

    private var renderDocument: SketchDocument {
        var document = controller.document
        if let draft = controller.draftElement, draft.kind == .text {
            document.elements.append(draft)
        }
        return document
    }

    private func pixel(_ point: SketchPoint, size: CGSize) -> CGPoint {
        CGPoint(x: point.x * size.width, y: point.y * size.height)
    }

    private func pixelRect(_ bounds: SketchBounds, size: CGSize) -> CGRect {
        CGRect(
            x: bounds.minX * size.width,
            y: bounds.minY * size.height,
            width: bounds.width * size.width,
            height: bounds.height * size.height
        )
    }

    private func color(_ color: SketchColor, opacity: Double) -> Color {
        Color(
            .sRGB,
            red: color.red,
            green: color.green,
            blue: color.blue,
            opacity: opacity
        )
    }

    private func cancelInteraction() {
        pointerInteraction = .none
        controller.cancelInteraction()
    }
}
