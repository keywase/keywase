import Foundation

/// Bounded, local geometry interpretation. Not a generic AI image generator.
/// Keeps evidence (source IDs, box and accent geometry) separate from styling.
nonisolated struct SketchLayoutIntent: Sendable {
    let container: SketchBounds
    let accent: SketchBounds?
    let accentColor: SketchColor
    let sourceIDs: Set<UUID>
    let summary: String

    static func interpret(_ elements: [SketchElement]) -> SketchLayoutIntent? {
        func isBox(_ element: SketchElement) -> Bool {
            if element.kind == .rectangle { return true }
            guard element.kind == .freehand, element.points.count >= 8,
                  let first = element.points.first, let last = element.points.last else { return false }
            let b = element.bounds
            guard b.width > 0.08, b.height > 0.04,
                  hypot(first.x - last.x, first.y - last.y) < min(b.width, b.height) * 0.35 else { return false }
            // Reject circles/scribbles: most points must hug a rectangular edge.
            let edgePoints = element.points.filter {
                min(abs($0.x - b.minX) / b.width, abs($0.x - b.maxX) / b.width,
                    abs($0.y - b.minY) / b.height, abs($0.y - b.maxY) / b.height) < 0.12
            }.count
            return Double(edgePoints) / Double(element.points.count) > 0.82
        }
        let boxes = elements.filter(isBox)
        // Ambiguous multiple containers need explicit selection, not guessing.
        guard boxes.count == 1, let box = boxes.first,
              box.bounds.width >= 0.08, box.bounds.height >= 0.04 else { return nil }
        let b = box.bounds
        let lines = elements.filter {
            guard $0.id != box.id, $0.kind == .line || $0.kind == .freehand else { return false }
            let r = $0.bounds
            let slender = r.width > 0.03 && r.height < max(0.008, r.width * 0.07)
                || r.height > 0.03 && r.width < max(0.008, r.height * 0.07)
            return slender && abs(r.center.x - b.center.x) < b.width * 0.9 + 0.06
                && abs(r.center.y - b.center.y) < b.height * 0.9 + 0.06
        }
        guard lines.count <= 1 else { return nil }
        let line = lines.first
        let location: String
        if let r = line?.bounds {
            if r.width >= r.height { location = r.center.y >= b.center.y ? "underline below" : "rule above" }
            else { location = r.center.x >= b.center.x ? "marker on right" : "marker on left" }
        } else { location = "no separate rule" }
        return SketchLayoutIntent(container: b, accent: line?.bounds,
            accentColor: line?.style.strokeColor ?? box.style.strokeColor,
            sourceIDs: Set(([box] + lines).map(\.id)), summary: "One panel · \(location) · original proportions")
    }
}
