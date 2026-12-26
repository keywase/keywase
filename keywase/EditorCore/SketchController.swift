import Combine
import CoreGraphics
import Foundation

enum SketchResizeHandle: Hashable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case start
    case end
}

/// Owns vector-document commands and transient pointer interactions. It has no
/// knowledge of the current palette layout, preview chrome, or export engine.
@MainActor
final class SketchController: ObservableObject {
    @Published private(set) var document: SketchDocument
    @Published private(set) var draftElement: SketchElement?
    @Published private(set) var selectedElementID: SketchElement.ID?
    @Published private(set) var activeStyle: SketchStyle
    @Published private(set) var defaultStartTime: TimeInterval = 0
    @Published private(set) var defaultDuration: TimeInterval = 3
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var revision = 0
    var sharedHistory: EditorHistory?
    private var historyObservation: AnyCancellable?

    func connectHistory(_ history: EditorHistory) {
        sharedHistory = history
        historyObservation = Publishers.CombineLatest(history.$canUndo, history.$canRedo)
            .sink { [weak self] undo, redo in self?.canUndo = undo; self?.canRedo = redo }
    }

    private let frameRate: Double
    private var activeTool: CreativeTool = .pencil
    private var toolStyles: [CreativeTool: SketchStyle]
    private var undoStack: [SketchDocument] = []
    private var redoStack: [SketchDocument] = []
    private var continuousEditOrigin: SketchDocument?
    private var transformOrigin: SketchElement?
    private var transformDocumentOrigin: SketchDocument?
    private var transformPointerOrigin: SketchPoint?
    private var activeResizeHandle: SketchResizeHandle?

    init(
        document: SketchDocument? = nil,
        legacyStroke: SketchStroke? = nil,
        framesPerSecond: Int = 25
    ) {
        if let document {
            self.document = document.repairingTextBounds()
        } else if let legacyStroke {
            self.document = SketchDocument(legacyStroke: legacyStroke)
        } else {
            self.document = SketchDocument()
        }

        frameRate = Double(max(1, framesPerSecond))
        let pencil = SketchStyle(thickness: 10)
        let brush = SketchStyle(thickness: 32)
        let shape = SketchStyle(thickness: 10)
        toolStyles = [
            .pencil: pencil,
            .brush: brush,
            .line: shape,
            .rectangle: shape,
            .ellipse: shape,
            .arrow: shape,
            .text: SketchStyle(strokeColor: SketchColor(red: 0.97, green: 0.96, blue: 0.93), thickness: 1),
        ]
        activeStyle = pencil
    }

    var minimumDuration: TimeInterval { 1 / frameRate }
    var savedDocument: SketchDocument? { document.elements.isEmpty ? nil : document }
    var isDrawing: Bool { draftElement != nil }
    var selectedElement: SketchElement? {
        guard let selectedElementID else { return nil }
        return document.elements.first { $0.id == selectedElementID }
    }
    var inspectedStyle: SketchStyle { selectedElement?.style ?? activeStyle }
    var inspectedStartTime: TimeInterval { selectedElement?.startTime ?? defaultStartTime }
    var inspectedDuration: TimeInterval { selectedElement?.duration ?? defaultDuration }
    var selectedGraphicID: UUID? { selectedElement?.graphicID }
    var hasSelectedTimelineGraphic: Bool {
        guard let selected = selectedElement else { return false }
        return document.timelineGraphics.contains { $0.id == (selected.graphicID ?? selected.id) }
    }
    var selectedGraphicMembers: [SketchElement] {
        guard let id = selectedGraphicID else { return selectedElement.map { [$0] } ?? [] }
        return document.elements.filter { $0.graphicID == id }
    }
    var selectionFrameElement: SketchElement? {
        guard var frame = selectedElement else { return nil }
        guard selectedGraphicID != nil else { return frame }
        let bounds = SketchBounds(points: selectedGraphicMembers.flatMap(\.points))
        frame.kind = .rectangle
        frame.points = [SketchPoint(x: bounds.minX, y: bounds.minY), SketchPoint(x: bounds.maxX, y: bounds.maxY)]
        return frame
    }

    @discardableResult
    func createLowerThird(style: LowerThirdStyle, title: String, subtitle: String,
                         time: Double, canvasWidth: Double, useSketchLayout: Bool = true,
                         replacingTextID: UUID? = nil) -> Bool {
        guard time.isFinite, canvasWidth.isFinite, canvasWidth > 0 else { return false }
        cancelInteraction()
        let previous = document
        let source = useSketchLayout ? lowerThirdSource(at: time) : []
        let intent = SketchLayoutIntent.interpret(source)
        guard !useSketchLayout || intent != nil else { return false }
        let elements = LowerThirdBuilder.build(style: style, source: source, title: title, subtitle: subtitle,
            start: frameAligned(time), duration: 5, canvasWidth: canvasWidth)
        var ids = intent?.sourceIDs ?? []
        if let replacingTextID, let text = document.elements.first(where: { $0.id == replacingTextID }),
           text.kind == .text, text.graphicID == nil, !text.isLocked { ids.insert(text.id) }
        document.elements.removeAll { ids.contains($0.id) }
        document.elements.append(contentsOf: elements)
        selectedElementID = elements.first { $0.role == "title" }?.id
        registerChange(from: previous)
        return true
    }

    func lowerThirdSource(at time: Double) -> [SketchElement] {
        document.elements.filter {
            $0.graphicID == nil && $0.kind != .text && $0.effectiveMotion.preset == .none
                && $0.isVisible(at: time) && !$0.isLocked
        }
    }

    func addText(at time: Double) {
        let previous = document
        let element = SketchElement(kind: .text, name: "Text",
            points: [SketchPoint(x: 0.15, y: 0.7), SketchPoint(x: 0.7, y: 0.86)],
            startTime: frameAligned(time), duration: 5,
            motion: SketchMotion(preset: .fade, duration: 0.4), textContent: SketchTextContent())
        document.elements.append(element); selectedElementID = element.id
        registerChange(from: previous)
    }

    func setGraphicText(role: String, text: String) {
        guard !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        guard let group = selectedGraphicID else { setText(text); return }
        let previous = document
        for index in document.elements.indices where document.elements[index].graphicID == group && document.elements[index].role == role {
            document.elements[index].textContent?.text = text
        }
        registerChange(from: previous)
    }

    func setGraphicAccent(_ color: SketchColor) {
        guard !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        guard let group = selectedGraphicID else { setStrokeColor(color); return }
        let previous = document
        for index in document.elements.indices where document.elements[index].graphicID == group && document.elements[index].role == "accent" {
            document.elements[index].style.strokeColor = color.sanitized()
            document.elements[index].style.fillColor = color.sanitized()
        }
        registerChange(from: previous)
    }

    func updateGraphicTiming(
        _ id: UUID,
        start: Double,
        duration: Double,
        trimLeading: Bool = false,
        timelineLane: Int? = nil
    ) {
        guard start.isFinite, duration.isFinite,
              let item = document.timelineGraphics.first(where: { $0.id == id }), !item.isLocked else { return }
        let previous = document
        let targetStart = frameAligned(start)
        let targetDuration = max(minimumDuration, frameAligned(duration))
        for index in document.elements.indices where document.elements[index].graphicID == id || document.elements[index].id == id {
            if trimLeading {
                document.elements[index].animationOffset = max(0, (document.elements[index].animationOffset ?? 0) + targetStart - item.startTime)
            }
            document.elements[index].startTime = targetStart
            document.elements[index].duration = targetDuration
            if let timelineLane {
                document.elements[index].timelineLane = max(0, timelineLane)
            }
        }
        registerChange(from: previous)
    }

    func deleteGraphic(_ id: UUID) {
        let members = document.elements.filter { $0.graphicID == id || $0.id == id }
        guard !members.contains(where: { $0.isLocked }) else { return }
        let previous = document
        document.elements.removeAll { $0.graphicID == id || $0.id == id }
        repairSelection(); registerChange(from: previous)
    }

    func duplicateGraphic(_ id: UUID) {
        let members = document.elements.filter { $0.graphicID == id || $0.id == id }
        guard !members.isEmpty else { return }
        let previous = document
        let group = UUID()
        var copies: [SketchElement] = []
        for original in members {
            var copy = SketchElement(kind: original.kind, name: original.name,
                points: original.points, style: original.style, startTime: original.startTime + original.duration,
                duration: original.duration, motion: original.motion, textContent: original.textContent)
            copy.graphicID = original.graphicID == nil ? nil : group
            copy.role = original.role; copy.cornerRadius = original.cornerRadius; copy.animationOffset = original.animationOffset
            copy.animationEnd = original.animationEnd
            copy.timelineLane = original.timelineLane
            copies.append(copy)
        }
        document.elements.append(contentsOf: copies)
        selectedElementID = copies.first { $0.role == "title" }?.id ?? copies.first?.id
        registerChange(from: previous)
    }

    func canSplitSelectedGraphic(at time: Double) -> Bool {
        guard let selected = selectedElement,
              let item = document.timelineGraphics.first(where: { $0.id == (selected.graphicID ?? selected.id) }),
              !item.isLocked else { return false }
        let cut = frameAligned(time)
        return cut - item.startTime + 0.000001 >= minimumDuration
            && item.startTime + item.duration - cut + 0.000001 >= minimumDuration
    }

    func splitSelectedGraphic(at time: Double) {
        guard canSplitSelectedGraphic(at: time), let selected = selectedElement else { return }
        let id = selected.graphicID ?? selected.id
        let previous = document; let cut = frameAligned(time); let newGroup = UUID()
        var copies: [SketchElement] = []
        for index in document.elements.indices where document.elements[index].graphicID == id || document.elements[index].id == id {
            let original = document.elements[index]
            let offset = cut - original.startTime
            document.elements[index].duration = offset
            let motionEnd = original.animationEnd ?? ((original.animationOffset ?? 0) + original.duration)
            document.elements[index].animationEnd = motionEnd
            var copy = SketchElement(kind: original.kind, name: original.name, points: original.points,
                style: original.style, startTime: cut, duration: original.duration - offset,
                isHidden: original.isHidden, motion: original.motion, textContent: original.textContent)
            copy.graphicID = original.graphicID == nil ? nil : newGroup
            copy.role = original.role; copy.cornerRadius = original.cornerRadius
            copy.animationOffset = (original.animationOffset ?? 0) + offset
            copy.animationEnd = motionEnd
            copy.timelineLane = original.timelineLane
            copies.append(copy)
        }
        document.elements.append(contentsOf: copies)
        selectedElementID = copies.first { $0.role == "title" }?.id ?? copies.first?.id
        registerChange(from: previous)
    }

    func restore(_ snapshot: SketchDocument) {
        cancelInteraction(); document = snapshot.repairingTextBounds()
        selectedElementID = nil; undoStack.removeAll(); redoStack.removeAll(); revision += 1
    }

    func activate(tool: CreativeTool) {
        guard activeTool != tool else { return }
        if activeTool.elementKind != nil {
            toolStyles[activeTool] = activeStyle
        }
        activeTool = tool
        if let style = toolStyles[tool] {
            activeStyle = style
        }
    }

    func beginElement(
        tool: CreativeTool,
        at point: SketchPoint,
        time: TimeInterval,
        timelineDuration: TimeInterval
    ) {
        guard let kind = tool.elementKind, draftElement == nil,
              time.isFinite, timelineDuration.isFinite, timelineDuration > 0 else { return }

        activate(tool: tool)
        let startTime = frameAlignedStart(time, timelineDuration: timelineDuration)
        let duration = max(minimumDuration, min(defaultDuration, timelineDuration - startTime))
        let index = document.elements.filter { $0.kind == kind }.count + 1
        let endPoint = kind == .text
            ? SketchPoint(x: point.x + 0.28, y: point.y + 0.12)
            : point
        draftElement = SketchElement(
            kind: kind,
            name: "\(kind.displayName) \(index)",
            points: kind == .freehand ? [point] : [point, endPoint],
            style: activeStyle,
            startTime: startTime,
            duration: duration,
            textContent: kind == .text ? SketchTextContent() : nil
        )
    }

    func updateDraft(to point: SketchPoint) {
        guard var draftElement else { return }
        if draftElement.kind == .text, let first = draftElement.points.first,
           abs(point.x - first.x) < 0.015 || abs(point.y - first.y) < 0.015 {
            return
        }
        if draftElement.kind == .freehand {
            guard draftElement.points.last != point else { return }
            draftElement.points.append(point)
        } else if draftElement.points.count >= 2 {
            draftElement.points[1] = point
        }
        self.draftElement = draftElement
    }

    func finishElement() {
        guard var draftElement else { return }
        self.draftElement = nil
        draftElement = draftElement.repairingTextBounds()
        guard draftElement.hasGeometry else { return }
        let previous = document
        document.elements.append(draftElement)
        selectedElementID = draftElement.id
        registerChange(from: previous)
    }

    func cancelInteraction() {
        draftElement = nil
        if let transformDocumentOrigin {
            document = transformDocumentOrigin
        }
        clearTransformState()
    }

    func select(_ id: SketchElement.ID?) {
        guard id == nil || document.elements.contains(where: { $0.id == id }) else { return }
        selectedElementID = id
    }

    @discardableResult
    func selectElement(
        at point: SketchPoint,
        time: TimeInterval,
        canvasSize: CGSize,
        projectCanvasWidth: Double
    ) -> SketchElement.ID? {
        let match = document.elements.reversed().first { element in
            let state = SketchMotionEvaluator.state(for: element, at: time)
            let center = element.bounds.center
            let localPoint = SketchPoint(x: center.x + (point.x - center.x - state.offsetX) / max(0.01, state.scale * state.scaleX),
                                         y: center.y + (point.y - center.y - state.offsetY) / max(0.01, state.scale * state.scaleY))
            if state.revealX < 1, localPoint.x > element.bounds.minX + element.bounds.width * state.revealX { return false }
            if state.iris < 1 {
                let radius = hypot(element.bounds.width * canvasSize.width, element.bounds.height * canvasSize.height) * 0.5 * state.iris
                if hypot((localPoint.x - center.x) * canvasSize.width, (localPoint.y - center.y) * canvasSize.height) > radius { return false }
            }
            return element.isVisible(at: time) && !element.isLocked && state.opacity > 0.02
                && hitTest(
                    element,
                    at: localPoint,
                    canvasSize: canvasSize,
                    projectCanvasWidth: projectCanvasWidth
                )
        }
        selectedElementID = match?.id
        return match?.id
    }

    func beginMoveSelected(at point: SketchPoint) {
        guard let element = selectionFrameElement, !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        transformOrigin = element
        transformDocumentOrigin = document
        transformPointerOrigin = point
        activeResizeHandle = nil
    }

    func beginResizeSelected(handle: SketchResizeHandle) {
        guard let element = selectionFrameElement, !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        transformOrigin = element
        transformDocumentOrigin = document
        activeResizeHandle = handle
        transformPointerOrigin = nil
    }

    func updateTransform(to point: SketchPoint) {
        guard let original = transformOrigin else { return }
        if let group = original.graphicID, let snapshot = transformDocumentOrigin {
            let changed: SketchElement
            if let handle = activeResizeHandle { changed = resized(original, handle: handle, to: point) }
            else if let origin = transformPointerOrigin { changed = moved(original, deltaX: point.x - origin.x, deltaY: point.y - origin.y) }
            else { return }
            let before = original.bounds, after = changed.bounds
            guard after.width >= 0.03, after.height >= 0.02 else { return }
            let sx = after.width / max(0.000001, before.width), sy = after.height / max(0.000001, before.height)
            for var element in snapshot.elements where element.graphicID == group {
                element.points = element.points.map { SketchPoint(x: after.minX + ($0.x - before.minX) * sx,
                    y: after.minY + ($0.y - before.minY) * sy) }
                if activeResizeHandle != nil {
                    element.textContent?.fontSize *= sx
                    element.style.thickness *= min(sx, sy)
                    element.cornerRadius = element.cornerRadius.map { $0 * min(sx, sy) }
                }
                replaceElement(element)
            }
            return
        }
        if let handle = activeResizeHandle {
            replaceElement(resized(original, handle: handle, to: point))
        } else if let origin = transformPointerOrigin {
            replaceElement(moved(original, deltaX: point.x - origin.x, deltaY: point.y - origin.y))
        }
    }

    func finishTransform() {
        guard let previous = transformDocumentOrigin else {
            clearTransformState()
            return
        }
        clearTransformState()
        registerChange(from: previous)
    }

    func deleteSelected() {
        if let selectedGraphicID { deleteGraphic(selectedGraphicID); return }
        guard let id = selectedElementID, selectedElement?.isLocked != true else { return }
        let previous = document
        document.elements.removeAll { $0.id == id }
        selectedElementID = nil
        registerChange(from: previous)
    }

    func duplicateSelected() {
        if let selectedGraphicID { duplicateGraphic(selectedGraphicID); return }
        guard var copy = selectedElement else { return }
        let previous = document
        copy = SketchElement(
            kind: copy.kind,
            name: copy.name + " Copy",
            points: movedPoints(copy.points, deltaX: 0.025, deltaY: 0.025),
            style: copy.style,
            startTime: copy.startTime,
            duration: copy.duration,
            isHidden: copy.isHidden,
            isLocked: false,
            motion: copy.motion,
            textContent: copy.textContent
        )
        document.elements.append(copy)
        selectedElementID = copy.id
        registerChange(from: previous)
    }

    func moveSelectedForward() {
        guard let id = selectedElementID,
              let index = document.elements.firstIndex(where: { $0.id == id }),
              index < document.elements.index(before: document.elements.endIndex) else { return }
        let previous = document
        document.elements.swapAt(index, index + 1)
        registerChange(from: previous)
    }

    func moveSelectedBackward() {
        guard let id = selectedElementID,
              let index = document.elements.firstIndex(where: { $0.id == id }), index > 0 else { return }
        let previous = document
        document.elements.swapAt(index, index - 1)
        registerChange(from: previous)
    }

    func toggleVisibility(of id: SketchElement.ID) {
        mutateElement(id: id) { $0.isHidden.toggle() }
    }

    func toggleLock(of id: SketchElement.ID) {
        mutateElement(id: id) { $0.isLocked.toggle() }
    }

    func setStrokeColor(_ color: SketchColor) {
        updateStyle { $0.strokeColor = color.sanitized() }
    }

    func setFillColor(_ color: SketchColor) {
        updateStyle { $0.fillColor = color.sanitized() }
    }

    func setFillEnabled(_ enabled: Bool) {
        updateStyle { $0.isFillEnabled = enabled }
    }

    func setThickness(_ value: Double) {
        guard value.isFinite else { return }
        updateStyle { $0.thickness = min(160, max(1, value)) }
    }

    func setOpacity(_ value: Double) {
        guard value.isFinite else { return }
        updateStyle { $0.opacity = min(1, max(0.05, value)) }
    }

    func setText(_ value: String) {
        mutateSelected { element in
            guard element.kind == .text else { return }
            var content = element.textContent ?? SketchTextContent()
            content.text = value
            element.textContent = content
        }
    }

    func setFontSize(_ value: Double) {
        guard value.isFinite else { return }
        mutateSelected { element in
            guard element.kind == .text else { return }
            var content = element.textContent ?? SketchTextContent()
            content.fontSize = min(500, max(12, value))
            element.textContent = content
        }
    }

    func setMotionPreset(_ preset: SketchMotionPreset) {
        let ids = Set(selectedGraphicMembers.map(\.id)), previous = document
        guard !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        for index in document.elements.indices where ids.contains(document.elements[index].id) {
            var motion = document.elements[index].effectiveMotion
            motion.preset = preset
            document.elements[index].motion = motion.sanitized(elementDuration: document.elements[index].duration)
        }
        registerChange(from: previous)
    }

    func setExitPreset(_ preset: SketchMotionPreset) {
        let ids = Set(selectedGraphicMembers.map(\.id))
        guard !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        let previous = document
        for index in document.elements.indices where ids.contains(document.elements[index].id) {
            var motion = document.elements[index].effectiveMotion
            motion.exitPreset = preset
            document.elements[index].motion = motion
        }
        registerChange(from: previous)
    }

    func setExitDuration(_ duration: Double) {
        guard duration.isFinite, !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        let ids = Set(selectedGraphicMembers.map(\.id)), previous = document
        for index in document.elements.indices where ids.contains(document.elements[index].id) {
            var motion = document.elements[index].effectiveMotion
            motion.exitDuration = min(3, max(0.1, duration))
            document.elements[index].motion = motion
        }
        registerChange(from: previous)
    }

    func setMotionDuration(_ value: TimeInterval) {
        guard value.isFinite else { return }
        guard !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        let ids = Set(selectedGraphicMembers.map(\.id)), previous = document
        for index in document.elements.indices where ids.contains(document.elements[index].id) {
            var motion = document.elements[index].effectiveMotion
            motion.duration = value
            document.elements[index].motion = motion.sanitized(elementDuration: document.elements[index].duration)
        }
        registerChange(from: previous)
    }

    func setMotionDirection(_ direction: SketchMotionDirection) {
        guard !selectedGraphicMembers.contains(where: { $0.isLocked }) else { return }
        let ids = Set(selectedGraphicMembers.map(\.id)), previous = document
        for index in document.elements.indices where ids.contains(document.elements[index].id) {
            var motion = document.elements[index].effectiveMotion
            motion.direction = direction
            document.elements[index].motion = motion.sanitized(elementDuration: document.elements[index].duration)
        }
        registerChange(from: previous)
    }

    func moveElement(_ id: SketchElement.ID, to startTime: TimeInterval) {
        mutateElement(id: id) { $0.startTime = frameAligned(startTime) }
    }

    func setElementDuration(_ id: SketchElement.ID, duration: TimeInterval) {
        mutateElement(id: id) { element in
            element.duration = max(minimumDuration, frameAligned(duration))
            if let motion = element.motion {
                element.motion = motion.sanitized(elementDuration: element.duration)
            }
        }
    }

    func updateElementTiming(
        _ id: SketchElement.ID,
        startTime: TimeInterval,
        duration: TimeInterval
    ) {
        mutateElement(id: id) { element in
            element.startTime = frameAligned(startTime)
            element.duration = max(minimumDuration, frameAligned(duration))
            if let motion = element.motion {
                element.motion = motion.sanitized(elementDuration: element.duration)
            }
        }
    }

    func setStartTime(_ value: TimeInterval) {
        guard value.isFinite else { return }
        if let group = selectedGraphicID {
            updateGraphicTiming(group, start: value, duration: inspectedDuration); return
        }
        let aligned = frameAligned(value)
        if selectedElementID != nil {
            mutateSelected { $0.startTime = aligned }
        } else {
            defaultStartTime = aligned
        }
    }

    func setDuration(_ value: TimeInterval) {
        guard value.isFinite else { return }
        if let group = selectedGraphicID {
            updateGraphicTiming(group, start: inspectedStartTime, duration: value); return
        }
        let aligned = max(minimumDuration, frameAligned(value))
        if selectedElementID != nil {
            mutateSelected { $0.duration = aligned }
        } else {
            defaultDuration = aligned
        }
    }

    func beginContinuousEdit() {
        if selectedElementID != nil && continuousEditOrigin == nil {
            continuousEditOrigin = document
        }
    }

    func endContinuousEdit() {
        guard let previous = continuousEditOrigin else { return }
        continuousEditOrigin = nil
        registerChange(from: previous)
    }

    func undo() {
        if let sharedHistory { sharedHistory.undo(); return }
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(document)
        document = previous
        revision += 1
        repairSelection()
        updateHistoryAvailability()
    }

    func redo() {
        if let sharedHistory { sharedHistory.redo(); return }
        guard let next = redoStack.popLast() else { return }
        undoStack.append(document)
        document = next
        revision += 1
        repairSelection()
        updateHistoryAvailability()
    }

    private func updateStyle(_ update: (inout SketchStyle) -> Void) {
        if selectedElementID != nil {
            mutateSelected { element in
                update(&element.style)
                element.style = element.style.sanitized()
            }
        } else {
            update(&activeStyle)
            activeStyle = activeStyle.sanitized()
            toolStyles[activeTool] = activeStyle
        }
    }

    private func mutateSelected(_ update: (inout SketchElement) -> Void) {
        guard let id = selectedElementID, selectedElement?.isLocked != true else { return }
        mutateElement(id: id, update: update)
    }

    private func mutateElement(
        id: SketchElement.ID,
        update: (inout SketchElement) -> Void
    ) {
        guard let index = document.elements.firstIndex(where: { $0.id == id }) else { return }
        let previous = document
        update(&document.elements[index])
        if continuousEditOrigin == nil {
            registerChange(from: previous)
        }
    }

    private func replaceElement(_ element: SketchElement) {
        guard let index = document.elements.firstIndex(where: { $0.id == element.id }) else { return }
        document.elements[index] = element
    }

    private func moved(
        _ element: SketchElement,
        deltaX: Double,
        deltaY: Double
    ) -> SketchElement {
        var copy = element
        let bounds = element.bounds
        let safeX = min(1 - bounds.maxX, max(-bounds.minX, deltaX))
        let safeY = min(1 - bounds.maxY, max(-bounds.minY, deltaY))
        copy.points = element.points.map { SketchPoint(x: $0.x + safeX, y: $0.y + safeY) }
        return copy
    }

    private func movedPoints(
        _ points: [SketchPoint],
        deltaX: Double,
        deltaY: Double
    ) -> [SketchPoint] {
        let bounds = SketchBounds(points: points)
        let safeX = min(1 - bounds.maxX, max(-bounds.minX, deltaX))
        let safeY = min(1 - bounds.maxY, max(-bounds.minY, deltaY))
        return points.map { SketchPoint(x: $0.x + safeX, y: $0.y + safeY) }
    }

    private func resized(
        _ element: SketchElement,
        handle: SketchResizeHandle,
        to point: SketchPoint
    ) -> SketchElement {
        var copy = element
        guard !element.points.isEmpty else { return copy }

        if handle == .start || handle == .end {
            let index = handle == .start ? 0 : element.points.count - 1
            copy.points[index] = point
            return copy
        }

        let bounds = element.bounds
        let anchor: SketchPoint
        switch handle {
        case .topLeft: anchor = SketchPoint(x: bounds.maxX, y: bounds.maxY)
        case .topRight: anchor = SketchPoint(x: bounds.minX, y: bounds.maxY)
        case .bottomLeft: anchor = SketchPoint(x: bounds.maxX, y: bounds.minY)
        case .bottomRight: anchor = SketchPoint(x: bounds.minX, y: bounds.minY)
        case .start, .end: return copy
        }

        if element.kind == .rectangle || element.kind == .ellipse || element.kind == .text {
            copy.points = [anchor, point]
            return copy
        }

        let newMinX = min(anchor.x, point.x)
        let newMaxX = max(anchor.x, point.x)
        let newMinY = min(anchor.y, point.y)
        let newMaxY = max(anchor.y, point.y)
        copy.points = element.points.map { source in
            let unitX = bounds.width > 0.000_001 ? (source.x - bounds.minX) / bounds.width : 0.5
            let unitY = bounds.height > 0.000_001 ? (source.y - bounds.minY) / bounds.height : 0.5
            return SketchPoint(
                x: newMinX + unitX * (newMaxX - newMinX),
                y: newMinY + unitY * (newMaxY - newMinY)
            )
        }
        return copy
    }

    private func hitTest(
        _ element: SketchElement,
        at point: SketchPoint,
        canvasSize: CGSize,
        projectCanvasWidth: Double
    ) -> Bool {
        guard element.hasGeometry, canvasSize.width > 0, canvasSize.height > 0 else { return false }
        let target = pixelPoint(point, size: canvasSize)
        let previewThickness = element.style.thickness * Double(canvasSize.width)
            / max(1, projectCanvasWidth)
        let tolerance = max(7, previewThickness / 2 + 4)

        switch element.kind {
        case .freehand, .line, .arrow:
            let points = element.points.map { pixelPoint($0, size: canvasSize) }
            if points.count == 1 { return distance(target, points[0]) <= tolerance }
            return zip(points, points.dropFirst()).contains {
                distanceFromSegment(target, start: $0.0, end: $0.1) <= tolerance
            }
        case .text:
            return pixelRect(element.bounds, size: canvasSize)
                .insetBy(dx: -tolerance, dy: -tolerance).contains(target)
        case .rectangle:
            let rect = pixelRect(element.bounds, size: canvasSize)
            if element.style.isFillEnabled
                && rect.insetBy(dx: -tolerance, dy: -tolerance).contains(target) {
                return true
            }
            return distanceFromRectangle(target, rect: rect) <= tolerance
        case .ellipse:
            let rect = pixelRect(element.bounds, size: canvasSize)
            let radiusX = max(1, rect.width / 2)
            let radiusY = max(1, rect.height / 2)
            let normalizedX = (target.x - rect.midX) / radiusX
            let normalizedY = (target.y - rect.midY) / radiusY
            let radius = sqrt(normalizedX * normalizedX + normalizedY * normalizedY)
            if element.style.isFillEnabled && radius <= 1 { return true }
            return abs(radius - 1) * min(radiusX, radiusY) <= tolerance
        }
    }

    private func pixelPoint(_ point: SketchPoint, size: CGSize) -> CGPoint {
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

    private func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
        hypot(lhs.x - rhs.x, lhs.y - rhs.y)
    }

    private func distanceFromSegment(
        _ point: CGPoint,
        start: CGPoint,
        end: CGPoint
    ) -> Double {
        let deltaX = end.x - start.x
        let deltaY = end.y - start.y
        let lengthSquared = deltaX * deltaX + deltaY * deltaY
        guard lengthSquared > 0 else { return distance(point, start) }
        let projection = ((point.x - start.x) * deltaX + (point.y - start.y) * deltaY)
            / lengthSquared
        let amount = min(1, max(0, projection))
        return distance(
            point,
            CGPoint(x: start.x + amount * deltaX, y: start.y + amount * deltaY)
        )
    }

    private func distanceFromRectangle(_ point: CGPoint, rect: CGRect) -> Double {
        if rect.contains(point) {
            return min(
                abs(point.x - rect.minX), abs(point.x - rect.maxX),
                abs(point.y - rect.minY), abs(point.y - rect.maxY)
            )
        }
        let clamped = CGPoint(
            x: min(rect.maxX, max(rect.minX, point.x)),
            y: min(rect.maxY, max(rect.minY, point.y))
        )
        return distance(point, clamped)
    }

    private func frameAlignedStart(
        _ time: TimeInterval,
        timelineDuration: TimeInterval
    ) -> TimeInterval {
        let lastFrame = max(0, floor(timelineDuration * frameRate) - 1) / frameRate
        return min(lastFrame, max(0, floor(time * frameRate) / frameRate))
    }

    private func frameAligned(_ value: TimeInterval) -> TimeInterval {
        guard value.isFinite else { return 0 }
        return (min(86_400, max(0, value)) * frameRate).rounded() / frameRate
    }

    private func registerChange(from previous: SketchDocument) {
        guard previous != document else { return }
        revision += 1
        if let sharedHistory {
            let next = document
            sharedHistory.record(undo: { [weak self] in
                self?.document = previous; self?.repairSelection(); self?.revision += 1
            }, redo: { [weak self] in
                self?.document = next; self?.repairSelection(); self?.revision += 1
            })
            return
        }
        undoStack.append(previous)
        if undoStack.count > 100 { undoStack.removeFirst(undoStack.count - 100) }
        redoStack.removeAll()
        updateHistoryAvailability()
    }

    private func updateHistoryAvailability() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func repairSelection() {
        if let selectedElementID,
           !document.elements.contains(where: { $0.id == selectedElementID }) {
            self.selectedElementID = nil
        }
    }

    private func clearTransformState() {
        transformOrigin = nil
        transformDocumentOrigin = nil
        transformPointerOrigin = nil
        activeResizeHandle = nil
    }
}
