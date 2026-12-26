import Foundation

/// Stable vector primitives stored by the project. Rendering and tool layout
/// intentionally live elsewhere so either can be replaced without migration.
nonisolated enum SketchElementKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case freehand
    case line
    case rectangle
    case ellipse
    case arrow
    case text

    var id: Self { self }

    var displayName: String {
        switch self {
        case .freehand: "Drawing"
        case .line: "Line"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .arrow: "Arrow"
        case .text: "Text"
        }
    }
}

nonisolated struct SketchTextContent: Codable, Equatable, Sendable {
    var text = "Text"
    var fontName = "SF Pro"
    var fontSize: Double = 96
    var alignment: String? = nil
    var weight: String? = nil

    func sanitized() -> SketchTextContent {
        var copy = self
        copy.fontSize = fontSize.isFinite ? min(500, max(12, fontSize)) : 96
        return copy
    }
}

/// Appearance is project data rather than SwiftUI state. Thickness is stored
/// in project pixels and scales with the preview or final render target.
nonisolated struct SketchStyle: Codable, Equatable, Sendable {
    var strokeColor = SketchColor()
    var fillColor = SketchColor(red: 0.62, green: 0.055, blue: 0.045)
    var isFillEnabled = false
    var thickness: Double = 12
    var opacity: Double = 1

    func sanitized() -> SketchStyle {
        var copy = self
        copy.strokeColor = copy.strokeColor.sanitized()
        copy.fillColor = copy.fillColor.sanitized()
        copy.thickness = copy.thickness.isFinite ? min(160, max(1, copy.thickness)) : 12
        copy.opacity = copy.opacity.isFinite ? min(1, max(0.05, copy.opacity)) : 1
        return copy
    }
}

nonisolated struct SketchBounds: Codable, Equatable, Sendable {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double

    init(points: [SketchPoint]) {
        minX = points.map(\.x).min() ?? 0
        minY = points.map(\.y).min() ?? 0
        maxX = points.map(\.x).max() ?? minX
        maxY = points.map(\.y).max() ?? minY
    }

    var width: Double { maxX - minX }
    var height: Double { maxY - minY }
    var center: SketchPoint {
        SketchPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
    }

    func contains(_ point: SketchPoint, tolerance: Double = 0) -> Bool {
        point.x >= minX - tolerance && point.x <= maxX + tolerance
            && point.y >= minY - tolerance && point.y <= maxY + tolerance
    }
}

/// A single editable vector layer. Geometry uses normalized project-canvas
/// coordinates: freehand stores every sampled point; geometric tools store
/// their start and end corners. No window size or current UI layout is saved.
nonisolated struct SketchElement: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    var kind: SketchElementKind
    var name: String
    var points: [SketchPoint]
    var style: SketchStyle
    var startTime: TimeInterval
    var duration: TimeInterval
    var isHidden: Bool
    var isLocked: Bool
    // Optional so documents saved before motion support keep decoding.
    var motion: SketchMotion?
    var textContent: SketchTextContent?
    var graphicID: UUID? = nil
    var role: String? = nil
    var cornerRadius: Double? = nil
    var animationOffset: TimeInterval? = nil
    /// Original motion end, pinned on split so a cut does not invent an exit.
    var animationEnd: TimeInterval? = nil
    /// Preferred timeline lane for the editable graphic group.
    var timelineLane: Int? = nil

    init(
        id: UUID = UUID(),
        kind: SketchElementKind,
        name: String? = nil,
        points: [SketchPoint],
        style: SketchStyle = SketchStyle(),
        startTime: TimeInterval = 0,
        duration: TimeInterval = 3,
        isHidden: Bool = false,
        isLocked: Bool = false,
        motion: SketchMotion? = nil,
        textContent: SketchTextContent? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.displayName
        self.points = points
        self.style = style.sanitized()
        self.startTime = startTime.isFinite ? max(0, startTime) : 0
        self.duration = duration.isFinite ? max(0, duration) : 3
        self.isHidden = isHidden
        self.isLocked = isLocked
        self.motion = motion
        self.textContent = textContent?.sanitized()
    }

    var bounds: SketchBounds { SketchBounds(points: points) }
    var hasGeometry: Bool { kind == .freehand ? !points.isEmpty : points.count >= 2 }
    var effectiveMotion: SketchMotion { motion ?? SketchMotion() }

    func repairingTextBounds() -> SketchElement {
        guard kind == .text, bounds.width < 0.000001 || bounds.height < 0.000001 else { return self }
        var copy = self
        let x = min(0.68, bounds.minX)
        let y = min(0.85, bounds.minY)
        copy.points = [SketchPoint(x: x, y: y), SketchPoint(x: x + 0.3, y: y + 0.14)]
        return copy
    }

    func isVisible(at time: TimeInterval) -> Bool {
        !isHidden && hasGeometry && time.isFinite
            && time >= startTime && time < startTime + duration
    }
}

/// Ordered back-to-front, matching a conventional layers panel.
nonisolated struct SketchDocument: Codable, Equatable, Sendable {
    var elements: [SketchElement] = []

    func repairingTextBounds() -> SketchDocument {
        SketchDocument(elements: elements.map { $0.repairingTextBounds() })
    }

    init(elements: [SketchElement] = []) {
        self.elements = elements
    }

    init(legacyStroke: SketchStroke) {
        guard legacyStroke.hasPoints else {
            elements = []
            return
        }

        elements = [SketchElement(
            kind: .freehand,
            name: "Drawing 1",
            points: legacyStroke.points,
            style: SketchStyle(
                strokeColor: legacyStroke.color,
                fillColor: SketchColor(red: 0.48, green: 0.24, blue: 0.96),
                isFillEnabled: false,
                thickness: legacyStroke.thickness,
                opacity: legacyStroke.opacity
            ),
            startTime: legacyStroke.startTime,
            duration: legacyStroke.duration
        )]
    }
}

extension SketchColor {
    nonisolated func sanitized() -> SketchColor {
        SketchColor(
            red: red.isFinite ? min(1, max(0, red)) : 0,
            green: green.isFinite ? min(1, max(0, green)) : 0,
            blue: blue.isFinite ? min(1, max(0, blue)) : 0
        )
    }
}
