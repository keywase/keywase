import AppKit
import SwiftUI

private enum TimelineEditingTool: String, CaseIterable, Identifiable {
    case pointer
    case select
    case trim
    case razor
    case zoom

    var id: Self { self }

    var title: String {
        switch self {
        case .pointer: "Mouse"
        case .select: "Select"
        case .trim: "Trim"
        case .razor: "Razor"
        case .zoom: "Zoom"
        }
    }

    var icon: String {
        switch self {
        case .pointer: "cursorarrow"
        case .select: "square.dashed"
        case .trim: "arrow.left.and.right"
        case .razor: "scissors"
        case .zoom: "magnifyingglass"
        }
    }
}

@MainActor
private enum TimelineToolCursor {
    static let razor = symbolCursor(
        "scissors",
        hotSpot: NSPoint(x: 5, y: 5)
    )
    static let zoom = symbolCursor(
        "magnifyingglass",
        hotSpot: NSPoint(x: 9, y: 9)
    )

    static func cursor(for tool: TimelineEditingTool) -> NSCursor {
        switch tool {
        case .pointer:
            return .arrow
        case .select:
            return .crosshair
        case .trim:
            return .resizeLeftRight
        case .razor:
            return razor
        case .zoom:
            return zoom
        }
    }

    private static func symbolCursor(
        _ symbolName: String,
        hotSpot: NSPoint
    ) -> NSCursor {
        let size = NSSize(width: 26, height: 26)
        let image = NSImage(size: size)
        image.lockFocus()

        NSColor.white.withAlphaComponent(0.94).setFill()
        NSBezierPath(
            ovalIn: NSRect(x: 1, y: 1, width: 22, height: 22)
        ).fill()

        let configuration = NSImage.SymbolConfiguration(
            pointSize: 14,
            weight: .semibold
        )
        let symbol = NSImage(
            systemSymbolName: symbolName,
            accessibilityDescription: nil
        )?.withSymbolConfiguration(configuration)
        symbol?.draw(
            in: NSRect(x: 5, y: 5, width: 14, height: 14),
            from: .zero,
            operation: .sourceOver,
            fraction: 1
        )

        image.unlockFocus()
        return NSCursor(image: image, hotSpot: hotSpot)
    }
}

/// A persistent event surface. Razor clicks never enter a SwiftUI Button's
/// mouse-tracking cycle, even when the click replaces clips underneath it.
private final class TimelineCursorNSView: NSView {
    var tool: TimelineEditingTool = .pointer
    var passesThrough: (CGPoint) -> Bool = { _ in false }
    var isTrimHandle: (CGPoint) -> Bool = { _ in false }
    var onHoverPoint: (CGPoint?) -> Void = { _ in }
    var onRazorClick: (CGPoint) -> Void = { _ in }
    private var cursorTrackingArea: NSTrackingArea?
    private var pressedPoint: CGPoint?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard tool == .razor, !isHidden,
              visibleRect.contains(local) else {
            return nil
        }
        // Forward an edge press to the existing trim gesture, but keep owning
        // cursor hit tests when a cut creates a new edge beneath a still mouse.
        if NSApp.currentEvent?.type == .leftMouseDown, passesThrough(local) {
            return nil
        }
        return self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let cursorTrackingArea {
            removeTrackingArea(cursorTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [
                .activeInKeyWindow, .inVisibleRect, .cursorUpdate,
                .mouseEnteredAndExited, .mouseMoved, .enabledDuringMouseDrag
            ],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        cursorTrackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        applyCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseEntered(with event: NSEvent) {
        mouseMoved(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        applyCursor(at: point)
        if tool == .razor { onHoverPoint(point) }
    }

    override func mouseExited(with event: NSEvent) {
        onHoverPoint(nil)
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        pressedPoint = convert(event.locationInWindow, from: nil)
        window?.makeFirstResponder(self)
        TimelineToolCursor.cursor(for: tool).set()
    }

    override func mouseDragged(with event: NSEvent) {
        mouseMoved(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let start = pressedPoint
        pressedPoint = nil
        guard tool == .razor else { return }
        if let start, visibleRect.contains(point),
           hypot(point.x - start.x, point.y - start.y) < 4 {
            onRazorClick(point)
        }
        TimelineToolCursor.cursor(for: tool).set()
    }

    override func scrollWheel(with event: NSEvent) {
        enclosingScrollView?.scrollWheel(with: event)
    }

    func refreshCursor() {
        guard let window, window.isKeyWindow,
              NSApp.isActive else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard visibleRect.contains(point) else { return }
        applyCursor(at: point)
    }

    private func applyCursor(at point: CGPoint) {
        let effectiveTool: TimelineEditingTool =
            tool != .razor && isTrimHandle(point) ? .trim : tool
        TimelineToolCursor.cursor(for: effectiveTool).set()
    }
}

private struct TimelineCursorRegion: NSViewRepresentable {
    let tool: TimelineEditingTool
    let passesThrough: (CGPoint) -> Bool
    let isTrimHandle: (CGPoint) -> Bool
    let onHoverPoint: (CGPoint?) -> Void
    let onRazorClick: (CGPoint) -> Void

    func makeNSView(context: Context) -> TimelineCursorNSView {
        TimelineCursorNSView()
    }

    func updateNSView(_ view: TimelineCursorNSView, context: Context) {
        view.tool = tool
        view.passesThrough = passesThrough
        view.isTrimHandle = isTrimHandle
        view.onHoverPoint = onHoverPoint
        view.onRazorClick = onRazorClick
        view.refreshCursor()
    }
}

struct EditorTimelineView: View {
    @EnvironmentObject private var uiState: EditorUIState
    @ObservedObject var controller: EditorTimelineController
    @ObservedObject var sketchController: SketchController
    let mediaAssets: [MediaAsset]
    let height: CGFloat
    let onBeginInteraction: () -> Void
    let onSelectMedia: (MediaAsset.ID) -> Void
    let onScrub: (TimeInterval) -> Void
    let onSkim: (TimeInterval?) -> Void
    let onSelectGraphic: (SketchElement.ID) -> Void
    let onEditGraphicInSketch: (SketchElement.ID) -> Void

    @State private var isVideoDropTargeted = false
    @State private var isAudioDropTargeted = false
    @State private var pointsPerSecond: CGFloat = 23
    @State private var playheadDragStartTime: TimeInterval?
    @State private var selectedTool: TimelineEditingTool = .pointer
    @State private var skimmerTime: TimeInterval?
    @State private var isClipInteractionActive = false
    @State private var timelineViewportWidth: CGFloat = 1200
    @State private var magnificationStartZoom: CGFloat?
    @State private var escapeMonitor: Any?
    @State private var graphicLanePreview: TimelineLanePreview?
    @State private var audioLanePreview: TimelineLanePreview?
    @State private var marqueeStart: CGPoint?
    @State private var marqueeCurrent: CGPoint?
    @State private var marqueeBaseSelection: Set<TimelineClip.ID> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let defaultMinimumZoom: CGFloat = 8
    private let maximumZoom: CGFloat = 500
    private let timelineFramesPerSecond = TimelineTime.framesPerSecond
    private let toolbarHeight: CGFloat = 42
    private let rulerHeight: CGFloat = 28
    private let clipVerticalPadding: CGFloat = 8

    // Drawing and hit testing share these dimensions at every panel height.
    private var canvasHeight: CGFloat {
        max(0, height - toolbarHeight - 1)
    }

    private var trackHeight: CGFloat {
        max(1, (canvasHeight - rulerHeight) / 3)
    }

    private var clipHeight: CGFloat {
        max(1, trackHeight - clipVerticalPadding * 2)
    }

    private var laneHeight: CGFloat { max(32, min(52, trackHeight - 8)) }
    private var graphicPlacements: [GraphicTimelinePlacement] {
        GraphicTimelinePlacement.arrange(motionGraphicElements, preview: graphicLanePreview)
    }
    private var audioPlacements: [AudioTimelinePlacement] {
        AudioTimelinePlacement.arrange(controller.clips(on: .audio), preview: audioLanePreview)
    }
    private var graphicTrackHeight: CGFloat {
        max(trackHeight, CGFloat((graphicPlacements.map(\.row).max() ?? 0) + 1) * laneHeight + 8)
    }
    private var audioTrackHeight: CGFloat {
        max(trackHeight, CGFloat((audioPlacements.map(\.row).max() ?? 0) + 1) * laneHeight + 8)
    }
    private var contentHeight: CGFloat { rulerHeight + graphicTrackHeight + trackHeight + audioTrackHeight }

    private var effectiveTool: TimelineEditingTool {
        uiState.isSketchMode ? .pointer : selectedTool
    }

    var body: some View {
        VStack(spacing: 0) {
            timelineToolbar

            Divider()
                .overlay(AppTheme.divider)

            ScrollView(.vertical) {
              HStack(spacing: 0) {
                trackHeaders

                Divider()
                    .overlay(AppTheme.divider)

                ScrollView(.horizontal, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            timelineRuler
                            titleTrack
                            videoTrack
                            audioTrack
                        }

                        Rectangle()
                            .fill(Color.white.opacity(0.72))
                            .frame(width: 1)
                            .padding(.top, 18)
                            .padding(.bottom, 4)
                            .offset(x: playheadX - 0.5)
                            .allowsHitTesting(false)

                        // The visible line is intentionally one pixel, but its
                        // full-height grab target must sit above clips. Without
                        // this, dragging the line over a clip starts a clip move.
                        Color.clear
                            .frame(
                                width: 14,
                                height: max(1, contentHeight - 22)
                            )
                            .contentShape(Rectangle())
                            .offset(x: playheadX - 7, y: 18)
                            .gesture(playheadDragGesture)
                            .zIndex(50)

                        Circle()
                            .fill(Color.white.opacity(0.88))
                            .frame(width: 8, height: 8)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                            .offset(x: playheadX - 9, y: 9)
                            .gesture(playheadDragGesture)
                            .zIndex(51)

                        if let skimmerTime {
                            Rectangle()
                                .fill(AppTheme.accent)
                                .frame(width: 1.5)
                                .padding(.top, 18)
                                .padding(.bottom, 4)
                                .offset(
                                    x: timelineX(for: skimmerTime) - 0.75
                                )
                                .allowsHitTesting(false)
                        }

                        if let marqueeRect {
                            Rectangle()
                                .fill(AppTheme.accent.opacity(0.10))
                                .overlay {
                                    Rectangle().strokeBorder(
                                        AppTheme.accent.opacity(0.88),
                                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                                    )
                                }
                                .frame(width: marqueeRect.width, height: marqueeRect.height)
                                .offset(x: marqueeRect.minX, y: marqueeRect.minY)
                                .allowsHitTesting(false)
                                .zIndex(40)
                        }
                    }
                    .frame(width: timelineWidth, height: contentHeight, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .coordinateSpace(name: "timelineCanvas")
                    .onContinuousHover { phase in
                        guard !uiState.isSketchMode,
                              selectedTool != .razor,
                              !isClipInteractionActive,
                              playheadDragStartTime == nil else {
                            return
                        }

                        switch phase {
                        case .active(let location):
                            updateSkimmer(
                                to: timelineTime(at: location.x)
                            )
                        case .ended:
                            updateSkimmer(to: nil)
                        }
                    }
                    .overlay {
                        TimelineCursorRegion(
                            tool: effectiveTool,
                            passesThrough: { point in
                                point.y < rulerHeight + graphicTrackHeight || abs(point.x - playheadX) < 9 || isTrimHandle(point)
                            },
                            isTrimHandle: isTrimHandle,
                            onHoverPoint: { point in
                                guard !uiState.isSketchMode,
                                      !isClipInteractionActive else { return }
                                updateSkimmer(
                                    to: point.map { timelineTime(at: $0.x) }
                                )
                            },
                            onRazorClick: cutAtCanvasPoint
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .overlay(alignment: .topLeading) {
                        if effectiveTool == .select {
                            Color.clear
                                .frame(
                                    width: timelineWidth,
                                    height: max(1, contentHeight - rulerHeight)
                                )
                                .contentShape(Rectangle())
                                .offset(y: rulerHeight)
                                .gesture(selectionCanvasGesture)
                        }
                    }
                }
                .simultaneousGesture(timelineMagnifyGesture)
            }
              .frame(height: contentHeight)
            }
            .frame(height: canvasHeight)
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear {
                            updateTimelineViewportWidth(
                                geometry.size.width - 93
                            )
                        }
                        .onChange(of: geometry.size.width) { _, width in
                            updateTimelineViewportWidth(width - 93)
                        }
                }
            }
        }
        .frame(height: height, alignment: .top)
        .background(AppTheme.chrome)
        .onChange(of: uiState.mode) { _, _ in
            controller.cancelReorder()
            graphicLanePreview = nil
            audioLanePreview = nil
            isClipInteractionActive = false
            playheadDragStartTime = nil
            isVideoDropTargeted = false
            isAudioDropTargeted = false
            updateSkimmer(to: nil)
        }
        .onChange(of: controller.movingClipID) { _, clipID in
            if let escapeMonitor {
                NSEvent.removeMonitor(escapeMonitor)
                self.escapeMonitor = nil
            }
            if clipID != nil {
                escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    guard event.keyCode == 53 else { return event }
                    controller.cancelReorder()
                    isClipInteractionActive = false
                    return nil
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            controller.cancelReorder()
            graphicLanePreview = nil
            audioLanePreview = nil
            isClipInteractionActive = false
        }
        .onDisappear {
            controller.cancelReorder()
            updateSkimmer(to: nil)
            if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
            escapeMonitor = nil
        }
        .onChange(of: controller.totalDuration) { _, _ in
            if pointsPerSecond < minimumZoom {
                pointsPerSecond = minimumZoom
            }
        }
    }

    private var timelineToolbar: some View {
        HStack(spacing: 14) {
            Text("Timeline")
                .font(.system(size: 13, weight: .semibold))

            Text(timelineTimecode)
                .font(AppTheme.Typography.timecode)
                .foregroundStyle(AppTheme.textSecondary)

            if !uiState.isSketchMode {
                timelineToolPicker
            } else {
                Label("Scrub to navigate", systemImage: "arrow.left.and.right")
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Spacer()

            timelineEditingActions

            Rectangle()
                .fill(AppTheme.divider)
                .frame(width: 1, height: 18)

            Button {
                changeZoom(by: 1 / 1.35)
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .buttonStyle(AppInteractiveButtonStyle())
            .appHoverHighlight()
            .disabled(isAtMinimumZoom)

            Button {
                fitTimeline()
            } label: {
                Text(isAtMinimumZoom ? "Fit" : "\(zoomPercentage)%")
                    .font(AppTheme.Typography.timecode)
                    .foregroundStyle(AppTheme.textMuted)
                    .frame(width: 42)
            }
            .buttonStyle(AppInteractiveButtonStyle())
            .appHoverHighlight(cornerRadius: 5)
            .help("Fit timeline")

            Button {
                changeZoom(by: 1.35)
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .buttonStyle(AppInteractiveButtonStyle())
            .appHoverHighlight()
            .disabled(pointsPerSecond >= maximumZoom)
        }
        .font(.system(size: 12))
        .foregroundStyle(AppTheme.textSecondary)
        .padding(.horizontal, 16)
        .frame(height: toolbarHeight)
    }

    private var timelineEditingActions: some View {
        Group {
            Button {
                controller.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(AppInteractiveButtonStyle())
            .appHoverHighlight(isEnabled: controller.canUndo)
            .disabled(!controller.canUndo)
            .keyboardShortcut("z", modifiers: .command)
            .help("Undo")

            Button {
                controller.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .buttonStyle(AppInteractiveButtonStyle())
            .appHoverHighlight(isEnabled: controller.canRedo)
            .disabled(!controller.canRedo)
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .help("Redo")

            Button {
                if sketchController.selectedElementID != nil { sketchController.deleteSelected() }
                else { controller.deleteSelectedClip() }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(AppInteractiveButtonStyle())
            .appHoverHighlight(isEnabled: controller.hasSelectedClips)
            .disabled(!controller.hasSelectedClips && sketchController.selectedElementID == nil)
            .keyboardShortcut(.delete, modifiers: [])
            .help(controller.selectedClipCount > 1
                ? "Delete \(controller.selectedClipCount) selected clips"
                : "Delete selected clip")

            Button {
                onBeginInteraction()
                if sketchController.hasSelectedTimelineGraphic {
                    sketchController.splitSelectedGraphic(at: controller.playheadTime)
                } else { controller.splitAtPlayhead() }
            } label: {
                Label("Split", systemImage: "scissors")
                    .font(AppTheme.Typography.control)
            }
            .buttonStyle(AppInteractiveButtonStyle())
            .appHoverHighlight(isEnabled: controller.canSplitAtPlayhead)
            .disabled(sketchController.hasSelectedTimelineGraphic
                ? !sketchController.canSplitSelectedGraphic(at: controller.playheadTime)
                : !controller.canSplitAtPlayhead)
            .keyboardShortcut("b", modifiers: .command)
            .help("Split at playhead")
        }
    }

    private var timelineToolPicker: some View {
        HStack(spacing: 2) {
            ForEach(TimelineEditingTool.allCases) { tool in
                Button {
                    selectedTool = tool
                } label: {
                    Label(tool.title, systemImage: tool.icon)
                        .font(AppTheme.Typography.control)
                        .padding(.horizontal, 7)
                        .frame(height: 28)
                        .background {
                            if selectedTool == tool {
                                RoundedRectangle(
                                    cornerRadius: 5,
                                    style: .continuous
                                )
                                .fill(AppTheme.surfaceSecondary)
                            }
                        }
                }
                .buttonStyle(AppInteractiveButtonStyle())
                .appHoverHighlight(cornerRadius: 5)
            }
        }
        .padding(2)
        .background(AppTheme.surface.opacity(0.72))
        .clipShape(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
    }

    private var trackHeaders: some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: rulerHeight)

            trackHeader(icon: "sparkles.rectangle.stack", name: "Graphics", height: graphicTrackHeight)
            trackHeader(icon: "film", name: "Video", height: trackHeight)
            trackHeader(icon: "waveform", name: "Audio", height: audioTrackHeight)
        }
        .frame(width: 92)
    }

    private func trackHeader(icon: String, name: String, height: CGFloat) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.textMuted)

            Text(name)
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.textSecondary)

            Spacer()
        }
        .padding(.horizontal, 12)
        .frame(height: height)
        .background(AppTheme.surface)
    }

    private var timelineRuler: some View {
        HStack(spacing: 0) {
            ForEach(0..<rulerTickCount, id: \.self) { index in
                VStack(alignment: .leading, spacing: 4) {
                    Text(rulerLabel(for: Double(index) * rulerInterval))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(AppTheme.textMuted)

                    Rectangle()
                        .fill(AppTheme.divider)
                        .frame(width: 1, height: 6)
                }
                .frame(
                    width: CGFloat(rulerInterval) * pointsPerSecond,
                    alignment: .leading
                )
            }
        }
        .frame(width: timelineWidth, height: rulerHeight, alignment: .leading)
        .background(AppTheme.surface)
        .overlay(alignment: .bottomLeading) {
            frameTickMarks
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    onScrub(timelineTime(at: value.location.x))
                }
        )
        .clipped()
    }

    private var titleTrack: some View {
        let placements = graphicPlacements
        let rowHeight = laneHeight
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Rectangle().fill(AppTheme.timelineTrack.opacity(0.72))
                    .contentShape(Rectangle()).gesture(timelineBackgroundGesture)
                if let preview = graphicLanePreview {
                    laneDestination(
                        start: preview.start,
                        duration: preview.duration,
                        row: placements.first { $0.id == preview.id }?.row ?? preview.preferredRow,
                        color: AppTheme.Studio.highlight
                    )
                }
                ForEach(placements) { placement in
                    let element = placement.item
                    MotionGraphicTimelineClipView(
                        element: element, pointsPerSecond: pointsPerSecond, clipHeight: rowHeight - 4,
                        row: placement.row, laneHeight: rowHeight,
                        isSelected: sketchController.selectedGraphicID == element.id || sketchController.selectedElementID == element.id,
                        onSelect: { onSelectGraphic(element.representativeID) },
                        onBegin: {
                            onBeginInteraction()
                            sketchController.select(element.representativeID)
                        },
                        onPreviewTiming: { start, duration, row in
                            let clampedRow = min(max(0, motionGraphicElements.count - 1), max(0, row))
                            graphicLanePreview = TimelineLanePreview(
                                id: element.id, start: start, duration: duration, preferredRow: clampedRow
                            )
                        },
                        onCommitTiming: { start, duration, leading, row in
                            let clampedRow = min(max(0, motionGraphicElements.count - 1), max(0, row))
                            graphicLanePreview = nil
                            sketchController.updateGraphicTiming(
                                element.id,
                                start: start,
                                duration: duration,
                                trimLeading: leading,
                                timelineLane: clampedRow
                            )
                        },
                        onCancel: {
                            graphicLanePreview = nil
                        }
                    )
                    .offset(x: 4 + CGFloat(element.startTime) * pointsPerSecond, y: 4 + CGFloat(placement.row) * rowHeight)
                    .animation(
                        graphicLanePreview?.id == element.id || reduceMotion ? nil : .smooth(duration: 0.18),
                        value: placement.row
                    )
                    .zIndex(graphicLanePreview?.id == element.id ? 12 : 1)
                    .contextMenu {
                        Button("Edit in Inspector") { onSelectGraphic(element.representativeID) }
                        Button("Edit in Sketch") { onEditGraphicInSketch(element.representativeID) }
                        Button("Duplicate") { sketchController.duplicateGraphic(element.id) }
                        Button("Delete", role: .destructive) { sketchController.deleteGraphic(element.id) }
                    }
                }
            }
            .frame(width: timelineWidth, height: graphicTrackHeight, alignment: .topLeading)
        }
        .frame(width: timelineWidth, height: graphicTrackHeight)
        .clipped()
    }

    private func laneDestination(
        start: TimeInterval,
        duration: TimeInterval,
        row: Int,
        color: Color
    ) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(color.opacity(0.08))
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(color.opacity(0.72), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
            .frame(width: max(1, CGFloat(duration) * pointsPerSecond), height: laneHeight - 4)
            .offset(x: 4 + CGFloat(start) * pointsPerSecond, y: 4 + CGFloat(row) * laneHeight)
            .allowsHitTesting(false)
    }

    private var videoTrack: some View {
        mediaTrack(
            .video,
            isTargeted: isVideoDropTargeted,
            emptyLabel: "Drop video or image here"
        )
        .dropDestination(for: String.self) { ids, _ in
            addDraggedMedia(ids, to: .video)
        } isTargeted: { isTargeted in
            isVideoDropTargeted = isTargeted && !uiState.isSketchMode
        }
    }

    private var audioTrack: some View {
        mediaTrack(
            .audio,
            isTargeted: isAudioDropTargeted,
            emptyLabel: "Drop audio or video here"
        )
        .dropDestination(for: String.self) { ids, location in
            addDraggedMedia(ids, to: .audio, at: timelineTime(at: location.x))
        } isTargeted: { isTargeted in
            isAudioDropTargeted = isTargeted && !uiState.isSketchMode
        }
    }

    private func mediaTrack(
        _ track: TimelineTrack,
        isTargeted: Bool,
        emptyLabel: String
    ) -> some View {
        let clips = controller.clips(on: track)
        let rowByID = Dictionary(uniqueKeysWithValues: audioPlacements.map { ($0.id, $0.row) })
        let connectedLeadingIDs = connectedLeadingClipIDs(
            clips,
            rows: track == .audio ? rowByID : [:]
        )
        let mediaHeight = track == .audio ? audioTrackHeight : trackHeight
        let itemHeight = track == .audio ? laneHeight - 4 : clipHeight

        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(
                    isTargeted
                    ? AppTheme.accent.opacity(0.08)
                    : AppTheme.timelineTrack.opacity(
                        track == .video ? 1 : 0.72
                    )
                )
                .contentShape(Rectangle())
                .gesture(mediaBackgroundGesture)

            if clips.isEmpty {
                Text(emptyLabel)
                    .font(.system(size: 10))
                    .foregroundStyle(
                        isTargeted ? AppTheme.accent : AppTheme.textMuted
                    )
                    .padding(.leading, 14)
                    .padding(.top, 12)
            } else {
                if track == .audio, let preview = audioLanePreview {
                    laneDestination(
                        start: preview.start,
                        duration: preview.duration,
                        row: audioPlacements.first { $0.id == preview.id }?.row ?? preview.preferredRow,
                        color: AppTheme.accent
                    )
                }
                ForEach(clips) { clip in
                    let displayedStartTime = controller.displayedStartTime(
                        for: clip
                    )
                    let isLifted = controller.movingClipID == clip.id

                    TimelineClipView(
                        clip: clip,
                        media: mediaAsset(for: clip),
                        pointsPerSecond: pointsPerSecond,
                        clipHeight: itemHeight,
                        lane: track == .audio ? rowByID[clip.id] : nil,
                        laneHeight: laneHeight,
                        tool: effectiveTool,
                        isSelected: controller.selectedClipIDs.contains(clip.id),
                        hasConnectedLeadingEdge: connectedLeadingIDs.contains(clip.id),
                        isReorderActive: isLifted,
                        onActivate: {
                            isClipInteractionActive = true
                            updateSkimmer(to: nil)
                            onBeginInteraction()
                            sketchController.select(nil)
                            controller.select(clip)
                        },
                        onSelect: {
                            sketchController.select(nil)
                            controller.select(
                                clip,
                                extending: NSEvent.modifierFlags.contains(.shift)
                            )
                            onSelectMedia(clip.mediaID)
                        },
                        onInteractionEnded: {
                            isClipInteractionActive = false
                            onSelectMedia(clip.mediaID)
                        },
                        onTrimLeft: { delta in
                            guard !uiState.isSketchMode else { return }
                            controller.trimLeft(clip.id, by: delta)
                        },
                        onTrimRight: { duration in
                            guard !uiState.isSketchMode else { return }
                            controller.trimRight(clip.id, to: duration)
                        },
                        onMoveBegin: {
                            guard !uiState.isSketchMode else { return }
                            controller.beginReorder(clip.id)
                            if track == .audio {
                                audioLanePreview = TimelineLanePreview(
                                    id: clip.id,
                                    start: clip.startTime,
                                    duration: clip.duration,
                                    preferredRow: rowByID[clip.id] ?? 0
                                )
                            }
                        },
                        onMovePreview: { pointerTime, proposedStart, preferredLane in
                            guard !uiState.isSketchMode else { return }
                            let clampedLane = preferredLane.map {
                                min(max(0, clips.count - 1), max(0, $0))
                            }
                            controller.previewReorder(
                                pointerTime: pointerTime,
                                proposedStart: proposedStart,
                                tolerance: TimeInterval(6 / pointsPerSecond),
                                preferredLane: clampedLane
                            )
                            if track == .audio, let clampedLane {
                                audioLanePreview = TimelineLanePreview(
                                    id: clip.id,
                                    start: TimelineTime.aligned(proposedStart),
                                    duration: clip.duration,
                                    preferredRow: clampedLane
                                )
                            }
                        },
                        onMoveCommit: {
                            guard !uiState.isSketchMode else { return }
                            audioLanePreview = nil
                            controller.commitReorder()
                        },
                        onMoveCancel: {
                            audioLanePreview = nil
                            controller.cancelReorder()
                            isClipInteractionActive = false
                        },
                        onZoom: {
                            changeZoom(by: 1.35)
                        }
                    )
                    .equatable()
                    // Background scrubbing remains available under read-only clips.
                    .allowsHitTesting(!uiState.isSketchMode)
                    .disabled(uiState.isSketchMode)
                    .offset(x: 4 + CGFloat(displayedStartTime) * pointsPerSecond,
                            y: track == .audio ? 4 + CGFloat(rowByID[clip.id] ?? 0) * laneHeight : clipVerticalPadding)
                    // Animate neighbors only. The lifted image tracks the
                    // pointer directly, without inheriting this animation.
                    .animation(
                        isLifted || reduceMotion ? nil : .smooth(duration: 0.20),
                        value: displayedStartTime
                    )
                    .animation(
                        isLifted || reduceMotion ? nil : .smooth(duration: 0.18),
                        value: rowByID[clip.id]
                    )
                    .zIndex(isLifted ? 10 : 1)
                }
            }
        }
        .frame(width: timelineWidth, height: mediaHeight)
        .overlay(alignment: .leading) {
            if let insertion = controller.insertionPreview(on: track) {
                RoundedRectangle(cornerRadius: 5)
                    .fill(AppTheme.accent.opacity(0.08))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(AppTheme.accent.opacity(0.8),
                                          style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    }
                    .frame(width: max(2, CGFloat(insertion.duration) * pointsPerSecond), height: clipHeight)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(AppTheme.accent)
                            .frame(width: 2, height: clipHeight + clipVerticalPadding)
                    }
                    .offset(x: 4 + CGFloat(insertion.time) * pointsPerSecond)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(AppTheme.accent.opacity(0.75), lineWidth: 1)
                    .padding(2)
            }
        }
    }

    private func connectedLeadingClipIDs(
        _ clips: [TimelineClip],
        rows: [TimelineClip.ID: Int]
    ) -> Set<TimelineClip.ID> {
        let grouped = Dictionary(grouping: clips) { rows[$0.id] ?? 0 }
        var result: Set<TimelineClip.ID> = []
        let tolerance = TimelineTime.frameDuration / 2 + 0.000_001
        for laneClips in grouped.values {
            let ordered = laneClips.sorted { first, second in
                first.startTime == second.startTime
                    ? first.id.uuidString < second.id.uuidString
                    : first.startTime < second.startTime
            }
            for index in ordered.indices where index > ordered.startIndex {
                let previous = ordered[ordered.index(before: index)]
                let current = ordered[index]
                if abs(previous.startTime + previous.duration - current.startTime) <= tolerance {
                    result.insert(current.id)
                }
            }
        }
        return result
    }

    // All hit testing uses the same unscrolled canvas coordinates as the clips.
    private func clip(at point: CGPoint) -> TimelineClip? {
        let time = max(0, Double((point.x - 4) / pointsPerSecond))
        let videoTop = rulerHeight + graphicTrackHeight
        let audioTop = videoTop + trackHeight
        if point.y >= audioTop {
            let row = Int(floor((point.y - audioTop - 4) / laneHeight))
            let top = audioTop + 4 + CGFloat(row) * laneHeight
            guard row >= 0, point.y <= top + laneHeight - 4 else { return nil }
            return audioPlacements.first {
                $0.row == row && time >= $0.clip.startTime && time < $0.clip.startTime + $0.clip.duration
            }?.clip
        }
        let top = videoTop + clipVerticalPadding
        guard point.y >= top, point.y <= top + clipHeight else { return nil }
        return controller.clips(on: .video).first {
            time >= $0.startTime && time < $0.startTime + $0.duration
        }
    }

    private func isTrimHandle(_ point: CGPoint) -> Bool {
        guard !uiState.isSketchMode,
              let clip = clip(at: point) else { return false }
        let left = 4 + CGFloat(clip.startTime) * pointsPerSecond
        let right = left + CGFloat(clip.duration) * pointsPerSecond
        return point.x < left + 12 || point.x > right - 12
    }

    private func cutAtCanvasPoint(_ point: CGPoint) {
        guard !uiState.isSketchMode else { return }
        let time = timelineTime(at: point.x)
        onBeginInteraction()
        if let clip = clip(at: point) {
            // Explicitly target the clicked track if audio and video overlap.
            controller.select(clip)
            onScrub(time)
            if controller.splitAtPlayhead() {
                onSelectMedia(clip.mediaID)
            }
        } else {
            onScrub(time)
        }
    }

    private var timelineWidth: CGFloat {
        max(
            timelineViewportWidth,
            CGFloat(max(0, totalTimelineDuration)) * pointsPerSecond + 24
        )
    }

    private var minimumZoom: CGFloat {
        let duration = totalTimelineDuration
        guard duration > 0 else { return defaultMinimumZoom }

        let fitZoom = max(
            0.01,
            (timelineViewportWidth - 24) / CGFloat(duration)
        )
        return min(defaultMinimumZoom, fitZoom)
    }

    private var motionGraphicElements: [GraphicTimelineItem] {
        sketchController.document.timelineGraphics
    }

    private var totalTimelineDuration: TimeInterval {
        max(
            controller.totalDuration,
            motionGraphicElements.map { $0.startTime + $0.duration }.max() ?? 0
        )
    }

    private var rulerInterval: TimeInterval {
        let intervals: [TimeInterval] = [
            1, 2, 5, 10, 30, 60, 300, 600, 900,
            1_800, 3_600, 7_200, 14_400
        ]
        return intervals.first {
            CGFloat($0) * pointsPerSecond >= 80
        } ?? 28_800
    }

    private var rulerTickCount: Int {
        let visibleDuration = Double(timelineWidth / pointsPerSecond)
        return Int(ceil(visibleDuration / rulerInterval)) + 1
    }

    private var frameTickStride: Int {
        let frameWidth = pointsPerSecond
            / CGFloat(timelineFramesPerSecond)
        let strides = [
            1, 2, 5, 10, 25, 50, 125, 250, 500,
            1_250, 2_500, 5_000, 12_500, 25_000, 50_000
        ]
        return strides.first {
            frameWidth * CGFloat($0) >= 3
        } ?? 100_000
    }

    private var frameTickMarks: some View {
        Canvas { context, size in
            let visibleDuration = Double(size.width / pointsPerSecond)
            let frameCount = Int(
                ceil(visibleDuration * Double(timelineFramesPerSecond))
            )
            var minorTicks = Path()
            var mediumTicks = Path()

            for frame in stride(
                from: 0,
                through: frameCount,
                by: frameTickStride
            ) {
                guard frame > 0 else { continue }

                let x = 4 + CGFloat(frame)
                    / CGFloat(timelineFramesPerSecond)
                    * pointsPerSecond
                let isMediumTick = frame
                    % max(5, frameTickStride * 5) == 0
                let height: CGFloat = isMediumTick ? 5 : 3
                let start = CGPoint(x: x, y: size.height - height)
                let end = CGPoint(x: x, y: size.height)

                if isMediumTick {
                    mediumTicks.move(to: start)
                    mediumTicks.addLine(to: end)
                } else {
                    minorTicks.move(to: start)
                    minorTicks.addLine(to: end)
                }
            }

            context.stroke(
                minorTicks,
                with: .color(.white.opacity(0.14)),
                lineWidth: 0.5
            )
            context.stroke(
                mediumTicks,
                with: .color(.white.opacity(0.24)),
                lineWidth: 0.7
            )
        }
        .frame(width: timelineWidth, height: 10)
        .allowsHitTesting(false)
    }

    private var zoomPercentage: Int {
        max(1, Int((pointsPerSecond / 23 * 100).rounded()))
    }

    private var isAtMinimumZoom: Bool {
        pointsPerSecond <= minimumZoom + 0.0001
    }

    private var playheadX: CGFloat {
        timelineX(for: controller.playheadTime)
    }

    private func timelineX(for time: TimeInterval) -> CGFloat {
        min(
            timelineWidth,
            max(4, 4 + CGFloat(time) * pointsPerSecond)
        )
    }

    private var playheadDragGesture: some Gesture {
        DragGesture(
            minimumDistance: 0,
            coordinateSpace: .named("timelineCanvas")
        )
            .onChanged { value in
                let startTime = playheadDragStartTime
                    ?? controller.playheadTime

                if playheadDragStartTime == nil {
                    playheadDragStartTime = controller.playheadTime
                    updateSkimmer(to: nil)
                }

                let proposedTime = startTime + TimeInterval(
                    value.translation.width / pointsPerSecond
                )
                onScrub(frameAlignedTime(max(0, proposedTime)))
            }
            .onEnded { value in
                playheadDragStartTime = nil
            }
    }

    private var timelineBackgroundGesture: some Gesture {
        DragGesture(
            minimumDistance: 0,
            coordinateSpace: .named("timelineCanvas")
        )
            .onChanged { value in
                guard uiState.isSketchMode || selectedTool != .zoom else { return }
                onScrub(timelineTime(at: value.location.x))
            }
            .onEnded { _ in
                guard !uiState.isSketchMode, selectedTool == .zoom else { return }
                changeZoom(by: 1.35)
            }
    }

    private var mediaBackgroundGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineCanvas"))
            .onChanged { value in
                guard !uiState.isSketchMode, selectedTool == .pointer else {
                    if selectedTool != .zoom {
                        onScrub(timelineTime(at: value.location.x))
                    }
                    return
                }

                if marqueeStart == nil {
                    marqueeStart = value.startLocation
                    marqueeCurrent = value.startLocation
                    marqueeBaseSelection = NSEvent.modifierFlags.contains(.shift)
                        ? controller.selectedClipIDs
                        : []
                    onBeginInteraction()
                    updateSkimmer(to: nil)
                }
                marqueeCurrent = value.location
                guard hypot(value.translation.width, value.translation.height) >= 4,
                      let rect = marqueeRect else { return }
                let intersecting = Set(controller.clips.compactMap { clip in
                    clipFrame(for: clip).intersects(rect) ? clip.id : nil
                })
                controller.selectClips(
                    intersecting,
                    extendingFrom: marqueeBaseSelection
                )
            }
            .onEnded { value in
                defer {
                    marqueeStart = nil
                    marqueeCurrent = nil
                    marqueeBaseSelection = []
                }
                guard !uiState.isSketchMode else { return }
                if selectedTool == .zoom {
                    changeZoom(by: 1.35)
                } else if selectedTool == .pointer,
                          hypot(value.translation.width, value.translation.height) < 4 {
                    if !NSEvent.modifierFlags.contains(.shift) {
                        controller.clearClipSelectionKeepingPlayhead()
                    }
                    onScrub(timelineTime(at: value.location.x))
                }
            }
    }

    private var selectionCanvasGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineCanvas"))
            .onChanged { value in
                guard !uiState.isSketchMode else { return }
                if marqueeStart == nil {
                    marqueeStart = value.startLocation
                    marqueeBaseSelection = NSEvent.modifierFlags.contains(.shift)
                        ? controller.selectedClipIDs
                        : []
                    updateSkimmer(to: nil)
                }
                marqueeCurrent = value.location
                guard hypot(value.translation.width, value.translation.height) >= 4,
                      let rect = marqueeRect else { return }
                let selectedIDs = Set(controller.clips.compactMap { clip in
                    clipFrame(for: clip).intersects(rect) ? clip.id : nil
                })
                controller.selectClips(
                    selectedIDs,
                    extendingFrom: marqueeBaseSelection
                )
            }
            .onEnded { value in
                defer {
                    marqueeStart = nil
                    marqueeCurrent = nil
                    marqueeBaseSelection = []
                }
                guard !uiState.isSketchMode else { return }
                if hypot(value.translation.width, value.translation.height) < 4 {
                    if let clip = clip(at: value.location) {
                        controller.select(
                            clip,
                            extending: NSEvent.modifierFlags.contains(.shift)
                        )
                        onSelectMedia(clip.mediaID)
                    } else if !NSEvent.modifierFlags.contains(.shift) {
                        controller.clearClipSelectionKeepingPlayhead()
                    }
                }
            }
    }

    private var marqueeRect: CGRect? {
        guard let marqueeStart, let marqueeCurrent else { return nil }
        return CGRect(
            x: min(marqueeStart.x, marqueeCurrent.x),
            y: min(marqueeStart.y, marqueeCurrent.y),
            width: abs(marqueeCurrent.x - marqueeStart.x),
            height: abs(marqueeCurrent.y - marqueeStart.y)
        )
    }

    private func clipFrame(for clip: TimelineClip) -> CGRect {
        let x = 4 + CGFloat(clip.startTime) * pointsPerSecond
        let width = max(1, CGFloat(clip.duration) * pointsPerSecond)
        let videoTop = rulerHeight + graphicTrackHeight
        if clip.track == .audio {
            let row = audioPlacements.first { $0.id == clip.id }?.row ?? 0
            return CGRect(
                x: x,
                y: videoTop + trackHeight + 4 + CGFloat(row) * laneHeight,
                width: width,
                height: laneHeight - 4
            )
        }
        return CGRect(
            x: x,
            y: videoTop + clipVerticalPadding,
            width: width,
            height: clipHeight
        )
    }

    private var timelineTimecode: String { TimelineTime.timecode(for: controller.playheadTime) }

    private func timelineTime(at xPosition: CGFloat) -> TimeInterval {
        frameAlignedTime(
            max(0, TimeInterval((xPosition - 4) / pointsPerSecond))
        )
    }

    private func frameAlignedTime(_ time: TimeInterval) -> TimeInterval {
        let fps = Double(timelineFramesPerSecond)
        return max(0, (time * fps).rounded() / fps)
    }

    private func updateSkimmer(to time: TimeInterval?) {
        guard skimmerTime != time else { return }
        skimmerTime = time
        onSkim(time)
    }

    private func changeZoom(by factor: CGFloat) {
        withAnimation(.easeInOut(duration: 0.16)) {
            pointsPerSecond = min(
                maximumZoom,
                max(minimumZoom, pointsPerSecond * factor)
            )
        }
    }

    private var timelineMagnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if magnificationStartZoom == nil {
                    magnificationStartZoom = pointsPerSecond
                }

                let startingZoom = magnificationStartZoom
                    ?? pointsPerSecond
                pointsPerSecond = min(
                    maximumZoom,
                    max(
                        minimumZoom,
                        startingZoom * value.magnification
                    )
                )
            }
            .onEnded { _ in
                magnificationStartZoom = nil
            }
    }

    private func fitTimeline() {
        withAnimation(.easeInOut(duration: 0.20)) {
            pointsPerSecond = minimumZoom
        }
    }

    private func updateTimelineViewportWidth(_ proposedWidth: CGFloat) {
        timelineViewportWidth = max(200, proposedWidth)
        if pointsPerSecond < minimumZoom {
            pointsPerSecond = minimumZoom
        }
    }

    private func rulerLabel(for time: TimeInterval) -> String {
        let totalSeconds = max(0, Int(time.rounded()))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60

        if hours > 0 {
            return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private func mediaAsset(for clip: TimelineClip) -> MediaAsset? {
        mediaAssets.first { $0.id == clip.mediaID }
    }

    private func addDraggedMedia(
        _ identifiers: [String],
        to track: TimelineTrack,
        at time: TimeInterval? = nil
    ) -> Bool {
        guard !uiState.isSketchMode,
              let identifier = identifiers.first,
              let id = UUID(uuidString: identifier),
              let media = mediaAssets.first(where: { $0.id == id }),
              controller.accepts(media, on: track) else {
            return false
        }

        Task { @MainActor in
            if await controller.add(media, to: track, at: time) {
                onSelectMedia(media.id)
            }
        }
        return true
    }
}

private struct MotionGraphicTimelineClipView: View {
    private enum Interaction {
        case move
        case trimLeading
        case trimTrailing
    }

    let element: GraphicTimelineItem
    let pointsPerSecond: CGFloat
    let clipHeight: CGFloat
    let row: Int
    let laneHeight: CGFloat
    let isSelected: Bool
    let onSelect: () -> Void
    let onBegin: () -> Void
    let onPreviewTiming: (TimeInterval, TimeInterval, Int) -> Void
    let onCommitTiming: (TimeInterval, TimeInterval, Bool, Int) -> Void
    let onCancel: () -> Void

    @State private var interaction: Interaction?
    @State private var previewStartTime: TimeInterval?
    @State private var previewDuration: TimeInterval?
    @State private var interactionStartRow: Int?

    private var displayedStartTime: TimeInterval {
        previewStartTime ?? element.startTime
    }

    private var displayedDuration: TimeInterval {
        previewDuration ?? element.duration
    }

    private var clipWidth: CGFloat {
        max(1, CGFloat(displayedDuration) * pointsPerSecond)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(element.name)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if clipWidth >= 110 {
                    Text("Graphic")
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
            }
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 10)
            .frame(width: clipWidth, height: clipHeight)
            .background(graphicColor.opacity(0.72))
            .overlay {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.white.opacity(0.9) : graphicColor,
                        lineWidth: isSelected ? 1.5 : 1
                    )
            }
            .overlay(alignment: .leading) { trimIndicator(.leading) }
            .overlay(alignment: .trailing) { trimIndicator(.trailing) }
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .appHoverHighlight(cornerRadius: 5)
        .offset(x: CGFloat(displayedStartTime - element.startTime) * pointsPerSecond)
        .scaleEffect(interaction == .move ? 1.018 : 1)
        .shadow(color: .black.opacity(interaction == .move ? 0.5 : 0), radius: 12, y: 5)
        .highPriorityGesture(timingGesture)
        .onDisappear(perform: onCancel)
        .help("\(element.name) · Editable graphic")
    }

    private func trimIndicator(_ edge: TimelineTrimEdge) -> some View {
        HStack(spacing: 1) {
            if edge == .trailing { Spacer(minLength: 0) }
            Image(systemName: edge == .leading ? "chevron.compact.left" : "chevron.compact.right")
                .font(.system(size: 9, weight: .bold))
            Rectangle().frame(width: 1)
            if edge == .leading { Spacer(minLength: 0) }
        }
        .foregroundStyle(Color.white.opacity(isSelected ? 0.88 : 0.48))
        .padding(.horizontal, 2)
        .frame(width: 15, height: clipHeight)
        .background(Color.black.opacity(0.16))
    }

    private var timingGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("timelineCanvas"))
            .onChanged { value in
                guard !element.isLocked else { return }
                if interaction == nil {
                    onBegin()
                    interactionStartRow = row
                    let localX = value.startLocation.x - 4 - CGFloat(element.startTime) * pointsPerSecond
                    let edge = min(12, clipWidth / 4)
                    if localX <= edge {
                        interaction = .trimLeading
                    } else if localX >= clipWidth - edge {
                        interaction = .trimTrailing
                    } else {
                        interaction = .move
                    }
                }

                let delta = TimeInterval(value.translation.width / pointsPerSecond)
                switch interaction {
                case .move:
                    previewStartTime = max(0, element.startTime + delta)
                    previewDuration = element.duration
                case .trimLeading:
                    let maximumDelta = element.duration - TimelineTime.frameDuration
                    let clamped = min(maximumDelta, max(-element.startTime, delta))
                    previewStartTime = element.startTime + clamped
                    previewDuration = element.duration - clamped
                case .trimTrailing:
                    previewStartTime = element.startTime
                    previewDuration = max(TimelineTime.frameDuration, element.duration + delta)
                case nil:
                    break
                }
                if let previewStartTime, let previewDuration {
                    let baseRow = interactionStartRow ?? row
                    let proposedRow = interaction == .move
                        ? max(0, baseRow + Int((value.translation.height / laneHeight).rounded()))
                        : baseRow
                    onPreviewTiming(previewStartTime, previewDuration, proposedRow)
                }
            }
            .onEnded { value in
                if let previewStartTime, let previewDuration {
                    let finalRow = max(0, interactionStartRow ?? row)
                    let previewRow = interaction == .move
                        ? max(0, finalRow + Int((value.translation.height / laneHeight).rounded()))
                        : finalRow
                    onCommitTiming(previewStartTime, previewDuration, interaction == .trimLeading, previewRow)
                } else {
                    onCancel()
                }
                interaction = nil
                interactionStartRow = nil
                self.previewStartTime = nil
                self.previewDuration = nil
            }
    }

    private var graphicColor: Color {
        Color(
            .sRGB,
            red: element.color.red,
            green: element.color.green,
            blue: element.color.blue,
            opacity: 1
        )
    }

    private var icon: String {
        "rectangle.stack"
    }
}

private enum TimelineTrimEdge {
    case leading
    case trailing
}

private struct TimelineClipView: View, Equatable {
    let clip: TimelineClip
    let media: MediaAsset?
    let pointsPerSecond: CGFloat
    let clipHeight: CGFloat
    let lane: Int?
    let laneHeight: CGFloat
    let tool: TimelineEditingTool
    let isSelected: Bool
    let hasConnectedLeadingEdge: Bool
    let isReorderActive: Bool
    let onActivate: () -> Void
    let onSelect: () -> Void
    let onInteractionEnded: () -> Void
    let onTrimLeft: (TimeInterval) -> Void
    let onTrimRight: (TimeInterval) -> Void
    let onMoveBegin: () -> Void
    let onMovePreview: (TimeInterval, TimeInterval, Int?) -> Void
    let onMoveCommit: () -> Void
    let onMoveCancel: () -> Void
    let onZoom: () -> Void

    @State private var resizeStartDuration: TimeInterval?
    @State private var trimStartTime: TimeInterval?
    @State private var previewStartTime: TimeInterval?
    @State private var previewDuration: TimeInterval?
    @State private var isResizing = false
    @State private var hoveredTrimEdge: TimelineTrimEdge?
    @State private var movePreviewStart: TimeInterval?
    @State private var isMoving = false
    @State private var moveStartTime: TimeInterval?
    @State private var moveStartLane: Int?
    @State private var dragWasCancelled = false
    @State private var isHovered = false
    @GestureState private var dragIsActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: TimelineClipView, rhs: TimelineClipView) -> Bool {
        lhs.clip == rhs.clip
            && lhs.media?.id == rhs.media?.id
            && lhs.media?.url == rhs.media?.url
            && lhs.media?.kind == rhs.media?.kind
            && lhs.pointsPerSecond == rhs.pointsPerSecond
            && lhs.clipHeight == rhs.clipHeight
            && lhs.lane == rhs.lane
            && lhs.laneHeight == rhs.laneHeight
            && lhs.tool == rhs.tool
            && lhs.isSelected == rhs.isSelected
            && lhs.hasConnectedLeadingEdge == rhs.hasConnectedLeadingEdge
            && lhs.isReorderActive == rhs.isReorderActive
    }

    private var displayedStartTime: TimeInterval {
        movePreviewStart ?? previewStartTime ?? clip.startTime
    }

    private var displayedDuration: TimeInterval {
        previewDuration ?? clip.duration
    }

    private var displayedSourceStartTime: TimeInterval {
        let leftTrimDelta = (previewStartTime ?? clip.startTime)
            - clip.startTime
        return max(0, clip.sourceStartTime + leftTrimDelta)
    }

    private var clipWidth: CGFloat {
        max(1, CGFloat(displayedDuration) * pointsPerSecond)
    }

    var body: some View {
        Button {
            switch tool {
            case .zoom:
                onZoom()
            case .razor:
                break
            case .pointer, .select, .trim:
                onSelect()
            }
        } label: {
            ZStack(alignment: .leading) {
                clipVisual

                Color.black.opacity(isSelected ? 0.02 : 0.07)

                if isSelected, clipWidth >= 70, clipHeight >= 30 {
                    VStack {
                        Spacer()

                        HStack {
                            Spacer()

                            Text(durationLabel)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.78))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.34))
                                .clipShape(
                                    RoundedRectangle(
                                        cornerRadius: 3,
                                        style: .continuous
                                    )
                                )
                        }
                    }
                    .padding(5)
                }
            }
            .frame(width: clipWidth, height: clipHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(AppTheme.surface)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.55)).frame(height: 1)
        }
        .overlay(alignment: .leading) {
            if hasConnectedLeadingEdge {
                Rectangle().fill(Color.black.opacity(0.88)).frame(width: 1)
            }
        }
        .overlay {
            if isSelected {
                Rectangle().strokeBorder(AppTheme.accent, lineWidth: 2)
            } else if isHovered {
                Rectangle().strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
            }
        }
        .clipShape(Rectangle())
        .onHover { isHovered = $0 }
        .highPriorityGesture(
            moveGesture,
            including: tool == .pointer ? .all : .none
        )
        .overlay(alignment: .leading) {
            trimHandle(.leading)
        }
        .overlay(alignment: .trailing) {
            trimHandle(.trailing)
        }
        .offset(
            x: CGFloat(displayedStartTime - clip.startTime)
                * pointsPerSecond,
            y: isMoving ? -5 : 0
        )

        .shadow(
            color: .black.opacity(isMoving ? 0.48 : 0),
            radius: isMoving ? 12 : 0,
            y: isMoving ? 6 : 0
        )
        .zIndex(isMoving ? 10 : 0)
        .onChange(of: isReorderActive) { _, active in
            if !active && isMoving {
                dragWasCancelled = true
                resetMove()
            }
        }
        .onChange(of: dragIsActive) { _, active in
            if !active {
                if isMoving {
                    resetMove()
                    onMoveCancel()
                }
                dragWasCancelled = false
            }
        }
    }

    @ViewBuilder
    private var clipVisual: some View {
        if let media {
            if clip.track == .audio {
                ZStack {
                    AppTheme.surfaceSecondary
                    TimelineWaveformView(
                        media: media,
                        sourceStartTime: displayedSourceStartTime,
                        sourceDuration: mediaSourceDuration,
                        pointsPerSecond: pointsPerSecond,
                        color: Color.white.opacity(isSelected ? 0.72 : 0.46)
                    )
                    .padding(.vertical, 4)
                }
            } else {
                switch media.kind {
                case .video:
                ZStack(alignment: .bottom) {
                    TimelineFilmstripView(
                        media: media,
                        sourceStartTime: displayedSourceStartTime,
                        sourceDuration: mediaSourceDuration,
                        pointsPerSecond: pointsPerSecond
                    )

                    TimelineWaveformView(
                        media: media,
                        sourceStartTime: displayedSourceStartTime,
                        sourceDuration: mediaSourceDuration,
                        pointsPerSecond: pointsPerSecond,
                        color: Color.white.opacity(isSelected ? 0.76 : 0.50)
                    )
                    .frame(height: max(14, min(26, clipHeight * 0.36)))
                    .padding(.horizontal, 1)
                    .background(Color.black.opacity(0.38))
                }

                case .image:
                    if let image = NSImage(contentsOf: media.url) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        AppTheme.surfaceSecondary
                    }

                case .audio:
                    ZStack {
                        AppTheme.surfaceSecondary
                        TimelineWaveformView(
                            media: media,
                            sourceStartTime: displayedSourceStartTime,
                            sourceDuration: mediaSourceDuration,
                            pointsPerSecond: pointsPerSecond,
                            color: Color.white.opacity(isSelected ? 0.72 : 0.46)
                        )
                        .padding(.vertical, 4)
                    }

                case .unsupported:
                    AppTheme.surfaceSecondary
                }
            }
        } else {
            AppTheme.surfaceSecondary
        }
    }

    private var mediaSourceDuration: TimeInterval {
        clip.maximumDuration ?? (clip.sourceStartTime + clip.duration)
    }

    private func trimHandle(_ edge: TimelineTrimEdge) -> some View {
        let isHovered = hoveredTrimEdge == edge
        let isActive = isHovered || isResizing
        let color = isAtSourceLimit(edge)
            ? Color.red.opacity(0.95)
            : AppTheme.accent

        return ZStack(
            alignment: edge == .leading ? .leading : .trailing
        ) {
            Color.clear

            if isActive {
                ZStack {
                    Rectangle()
                        .frame(width: 2)

                    VStack(spacing: 0) {
                        Rectangle()
                            .frame(width: 7, height: 2)
                        Spacer(minLength: 0)
                        Rectangle()
                            .frame(width: 7, height: 2)
                    }
                }
                .foregroundStyle(color)
                .frame(width: 7, height: clipHeight)
                .transition(.opacity)
            }
        }
        .frame(width: 12, height: clipHeight)
        .contentShape(Rectangle())
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.08),
            value: isActive
        )
        .onContinuousHover { phase in
            switch phase {
            case .active:
                hoveredTrimEdge = edge
                TimelineToolCursor.cursor(
                    for: tool == .razor ? .razor : .trim
                ).set()

            case .ended:
                hoveredTrimEdge = nil
                TimelineToolCursor.cursor(for: tool).set()
            }
        }
        .gesture(trimGesture(for: edge))
    }

    private func isAtSourceLimit(_ edge: TimelineTrimEdge) -> Bool {
        let tolerance = TimelineTime.frameDuration / 2
        switch edge {
        case .leading:
            let limit = clip.sourceBoundaryStart ?? 0
            return displayedSourceStartTime <= limit + tolerance
        case .trailing:
            let naturalLimit = clip.maximumDuration ?? .greatestFiniteMagnitude
            let limit = min(clip.sourceBoundaryEnd ?? naturalLimit, naturalLimit)
            return displayedSourceStartTime + displayedDuration >= limit - tolerance
        }
    }

    private func trimGesture(for edge: TimelineTrimEdge) -> some Gesture {
        DragGesture(
            minimumDistance: 1,
            coordinateSpace: .named("timelineCanvas")
        )
            .onChanged { value in
                if !isResizing {
                    resizeStartDuration = clip.duration
                    trimStartTime = clip.startTime
                    isResizing = true
                    onActivate()
                }

                let timeChange = TimeInterval(
                    value.translation.width / pointsPerSecond
                )

                switch edge {
                case .leading:
                    let delta = clampedLeftTrimDelta(timeChange)
                    previewStartTime = (trimStartTime ?? clip.startTime) + delta
                    previewDuration = (resizeStartDuration ?? clip.duration) - delta

                case .trailing:
                    previewDuration = clampedRightDuration(
                        (resizeStartDuration ?? clip.duration) + timeChange
                    )
                }
            }
            .onEnded { _ in
                switch edge {
                case .leading:
                    if let previewStartTime {
                        onTrimLeft(previewStartTime - clip.startTime)
                    }

                case .trailing:
                    if let previewDuration {
                        onTrimRight(previewDuration)
                    }
                }

                onInteractionEnded()
                Task { @MainActor in
                    await Task.yield()
                    resizeStartDuration = nil
                    trimStartTime = nil
                    previewStartTime = nil
                    previewDuration = nil
                    isResizing = false
                }
            }
    }

    private var moveGesture: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("timelineCanvas"))
            .updating($dragIsActive) { _, active, _ in active = true }
            .onChanged { value in
                guard !dragWasCancelled else { return }
                if !isMoving {
                    moveStartTime = clip.startTime
                    moveStartLane = lane
                    isMoving = true
                    onActivate()
                    onMoveBegin()
                }
                updateMove(value)
            }
            .onEnded { value in
                guard isMoving, !dragWasCancelled else {
                    dragWasCancelled = false
                    return
                }
                // Include mouse-up: the last move may have different coordinates.
                updateMove(value)
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.16)) {
                    resetMove()
                    onMoveCommit()
                }
                onInteractionEnded()
            }
    }

    private func updateMove(_ value: DragGesture.Value) {
        let proposedStart = max(0, (moveStartTime ?? clip.startTime)
            + TimeInterval(value.translation.width / pointsPerSecond))
        // No snapping or implicit animation on the lifted image.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { movePreviewStart = proposedStart }
        onMovePreview(
            max(0, TimeInterval((value.location.x - 4) / pointsPerSecond)),
            proposedStart,
            moveStartLane.map {
                max(0, $0 + Int((value.translation.height / max(1, laneHeight)).rounded()))
            }
        )
    }

    private func resetMove() {
        isMoving = false
        movePreviewStart = nil
        moveStartTime = nil
        moveStartLane = nil
    }

    private func clampedLeftTrimDelta(
        _ proposedDelta: TimeInterval
    ) -> TimeInterval {
        let sourceBoundaryDelta = (clip.sourceBoundaryStart ?? 0) - clip.sourceStartTime
        let earliestDelta = max(sourceBoundaryDelta, -clip.sourceStartTime, -clip.startTime)
        let latestDelta = clip.duration - TimelineTime.frameDuration
        return min(latestDelta, max(earliestDelta, proposedDelta))
    }

    private func clampedRightDuration(
        _ proposedDuration: TimeInterval
    ) -> TimeInterval {
        let availableSourceDuration = clip.maximumDuration.map {
            max(TimelineTime.frameDuration, $0 - clip.sourceStartTime)
        } ?? 3_600
        let boundedSourceDuration = clip.sourceBoundaryEnd.map {
            max(TimelineTime.frameDuration, $0 - clip.sourceStartTime)
        } ?? availableSourceDuration

        return min(
            min(availableSourceDuration, boundedSourceDuration),
            max(TimelineTime.frameDuration, proposedDuration)
        )
    }

    private var durationLabel: String {
        TimelineTime.compactTimecode(for: displayedDuration)
    }
}
