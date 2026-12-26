import Foundation

/// Coordinates belong to the project canvas, not the window or a clip transform.
nonisolated struct SketchPoint: Codable, Equatable, Sendable {
    let x: Double
    let y: Double

    init(x: Double, y: Double) {
        self.x = x.isFinite ? min(1, max(0, x)) : 0
        self.y = y.isFinite ? min(1, max(0, y)) : 0
    }
}

nonisolated struct SketchColor: Codable, Equatable, Sendable {
    var red: Double = 0.96
    var green: Double = 0.38
    var blue: Double = 0.34
}

/// One editable, project-level stroke. Thickness is measured in project pixels.
/// The preview scales both the coordinates and thickness with its canvas.
nonisolated struct SketchStroke: Codable, Equatable, Sendable {
    var points: [SketchPoint] = []
    var color = SketchColor()
    var thickness: Double = 12
    var opacity: Double = 1
    var startTime: TimeInterval = 0
    var duration: TimeInterval = 3

    var hasPoints: Bool { !points.isEmpty }

    func isVisible(at time: TimeInterval) -> Bool {
        hasPoints && time.isFinite && time >= startTime && time < startTime + duration
    }
}
