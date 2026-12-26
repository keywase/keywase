import Foundation

enum LowerThirdStyle: String, CaseIterable, Identifiable {
    case editorial, identity, ribbon, capsule
    case monogram, kinetic, broadcast, bracket, ticket, signature
    var id: Self { self }
    var title: String {
        switch self {
        case .editorial: "Editorial"
        case .identity: "Identity Card"
        case .ribbon: "Accent Ribbon"
        case .capsule: "Soft Capsule"
        case .monogram: "Monogram"
        case .kinetic: "Kinetic Type"
        case .broadcast: "Newsroom"
        case .bracket: "Open Frame"
        case .ticket: "Studio Ticket"
        case .signature: "Signature"
        }
    }
    var detail: String {
        switch self {
        case .editorial: "Quiet editorial plate"
        case .identity: "A structured identity card"
        case .ribbon: "Two offset color bands"
        case .capsule: "Soft, compact silhouette"
        case .monogram: "Initial badge + name rail"
        case .kinetic: "Oversized type, no container"
        case .broadcast: "On-air tag + layered ticker"
        case .bracket: "Architectural open corners"
        case .ticket: "Paper label + perforated edge"
        case .signature: "Minimal type + twin rules"
        }
    }
}

/// A timeline projection of editable elements, never a second copy of them.
struct GraphicTimelineItem: Identifiable {
    let id: UUID
    let representativeID: UUID
    let name: String
    let startTime: TimeInterval
    let duration: TimeInterval
    let color: SketchColor
    let isLocked: Bool
    let timelineLane: Int?
}

struct GraphicTimelinePlacement: Identifiable {
    let item: GraphicTimelineItem
    let row: Int
    var id: UUID { item.id }
    static func arrange(_ items: [GraphicTimelineItem]) -> [GraphicTimelinePlacement] {
        arrange(items, preview: nil)
    }
    static func arrange(
        _ items: [GraphicTimelineItem],
        preview: TimelineLanePreview?
    ) -> [GraphicTimelinePlacement] {
        let rows = TimelineLaneLayout.rows(for: items.map {
            TimelineLaneItem(id: $0.id, start: $0.startTime, duration: $0.duration,
                preferredRow: $0.timelineLane)
        }, preview: preview)
        return items.map { GraphicTimelinePlacement(item: $0, row: rows[$0.id] ?? 0) }
    }
}

extension SketchDocument {
    var timelineGraphics: [GraphicTimelineItem] {
        var seen = Set<UUID>()
        return elements.compactMap { element in
            guard element.graphicID != nil || element.kind == .text || element.effectiveMotion.preset != .none
                || (element.effectiveMotion.exitPreset ?? .none) != .none else { return nil }
            let id = element.graphicID ?? element.id
            guard seen.insert(id).inserted else { return nil }
            let members = element.graphicID.map { group in elements.filter { $0.graphicID == group } } ?? [element]
            let title = members.first { $0.role == "title" }
            let start = members.map(\.startTime).min() ?? element.startTime
            let end = members.map { $0.startTime + $0.duration }.max() ?? start
            return GraphicTimelineItem(
                id: id, representativeID: title?.id ?? element.id,
                name: title?.textContent?.text ?? element.name,
                startTime: start, duration: end - start,
                color: members.first { $0.role == "accent" }?.style.fillColor ?? element.style.strokeColor,
                isLocked: members.contains { $0.isLocked },
                timelineLane: members.compactMap(\.timelineLane).first
            )
        }.sorted { $0.startTime == $1.startTime ? $0.id.uuidString < $1.id.uuidString : $0.startTime < $1.startTime }
    }
}

/// Deterministic design suggestions. A future intent interpreter can provide
/// this same input without changing the document, timeline, or renderer.
enum LowerThirdBuilder {
    static func build(style: LowerThirdStyle, source: [SketchElement], title: String,
                      subtitle: String, start: TimeInterval, duration: TimeInterval,
                      canvasWidth: Double = 3840) -> [SketchElement] {
        let group = UUID()
        let intent = SketchLayoutIntent.interpret(source)
        let raw = intent?.container ?? SketchBounds(points: source.flatMap(\.points))
        let width = intent == nil ? min(0.82, max(0.38, raw.width)) : raw.width
        let height = intent == nil ? min(0.32, max(0.16, raw.height)) : raw.height
        let x = source.isEmpty ? 0.08 : min(1 - width - 0.02, max(0.02, raw.minX))
        let y = source.isEmpty ? 0.73 : min(1 - height - 0.02, max(0.02, raw.minY))
        let ink = SketchColor(red: 0.97, green: 0.96, blue: 0.93)
        let secondary = SketchColor(red: 0.76, green: 0.77, blue: 0.79)
        let dark = SketchColor(red: 0.065, green: 0.07, blue: 0.085)
        let accent = intent?.accentColor ?? SketchColor(red: 0.64, green: 0.06, blue: 0.1)
        func points(_ bx: Double, _ by: Double, _ bw: Double, _ bh: Double) -> [SketchPoint] {
            [SketchPoint(x: x + bx * width, y: y + by * height),
             SketchPoint(x: x + (bx + bw) * width, y: y + (by + bh) * height)]
        }
        func shape(_ name: String, _ bx: Double, _ by: Double, _ bw: Double, _ bh: Double,
                   _ color: SketchColor, _ radius: Double = 0, _ role: String = "background") -> SketchElement {
            var element = SketchElement(kind: .rectangle, name: name, points: points(bx, by, bw, bh),
                style: SketchStyle(strokeColor: color, fillColor: color, isFillEnabled: true, thickness: 1),
                startTime: start, duration: duration, motion: SketchMotion(preset: .slide, duration: 0.5))
            element.graphicID = group; element.role = role; element.cornerRadius = radius
            return element
        }
        func text(_ value: String, _ role: String, _ bx: Double, _ by: Double,
                  _ bw: Double, _ bh: Double, _ color: SketchColor, bold: Bool) -> SketchElement {
            var content = SketchTextContent(text: value, fontSize: width * canvasWidth * (bold ? 0.062 : 0.038))
            content.alignment = "natural"; content.weight = bold ? "semibold" : "regular"
            var element = SketchElement(kind: .text, name: role == "title" ? "Name" : "Description",
                points: points(bx, by, bw, bh), style: SketchStyle(strokeColor: color),
                startTime: start, duration: duration,
                motion: SketchMotion(preset: .slide, duration: bold ? 0.65 : 0.8, direction: .up, amount: 0.015),
                textContent: content)
            element.graphicID = group; element.role = role
            return element
        }
        func compose(_ elements: [SketchElement]) -> [SketchElement] {
            guard let rule = intent?.accent else { return elements }
            // Retain a ribbon's plate but replace decorative markers with the
            // user's actual rule, including its side, length and gap.
            var result = elements.filter { $0.role != "accent" || style == .bracket
                || $0.bounds.width * $0.bounds.height > width * height * 0.03 }
            let horizontal = rule.width >= rule.height
            let thickness = max(0.002, min(0.008, height * 0.035))
            var line = shape("Sketch-derived rule", 0, 0, 1, 0.03, accent, style == .capsule ? 8 : 0, "accent")
            line.points = [SketchPoint(x: rule.minX, y: rule.minY),
                SketchPoint(x: horizontal ? rule.maxX : min(1, rule.minX + thickness),
                            y: horizontal ? min(1, rule.minY + thickness) : rule.maxY)]
            line.motion = SketchMotion(preset: .scale, duration: 0.65, exitPreset: .scale, exitDuration: 0.35)
            result.append(line)
            return result
        }
        switch style {
        case .editorial:
            return compose([shape("Editorial plate", 0, 0, 1, 1, dark),
                    shape("Underline", 0.055, 0.87, 0.28, 0.025, accent, 0, "accent"),
                    text(title, "title", 0.055, 0.12, 0.89, 0.4, ink, bold: true),
                    text(subtitle, "subtitle", 0.055, 0.53, 0.89, 0.27, secondary, bold: false)])
        case .identity:
            return compose([shape("Identity plate", 0, 0, 1, 1, dark, 18),
                    shape("Identity marker", 0, 0.14, 0.015, 0.72, accent, 0, "accent"),
                    text(title, "title", 0.065, 0.15, 0.87, 0.4, ink, bold: true),
                    text(subtitle, "subtitle", 0.065, 0.57, 0.87, 0.27, secondary, bold: false)])
        case .ribbon:
            return compose([shape("Name ribbon", 0, 0, 1, 0.61, accent, 0, "accent"),
                    shape("Description ribbon", 0.04, 0.61, 0.84, 0.39, dark),
                    text(title, "title", 0.055, 0.08, 0.89, 0.46, ink, bold: true),
                    text(subtitle, "subtitle", 0.085, 0.65, 0.74, 0.29, secondary, bold: false)])
        case .capsule:
            return compose([shape("Capsule", 0, 0, 1, 1, dark, 100),
                    shape("Accent badge", 0.06, 0.3, 0.02, 0.4, accent, 12, "accent"),
                    text(title, "title", 0.12, 0.15, 0.78, 0.4, ink, bold: true),
                    text(subtitle, "subtitle", 0.12, 0.56, 0.78, 0.27, secondary, bold: false)])
        case .monogram:
            let initial = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1))
            return compose([shape("Badge", 0, 0.06, 0.18, 0.88, accent, 16, "accent"),
                shape("Name rail", 0.21, 0.12, 0.79, 0.76, dark, 4),
                text(initial, "badge", 0.025, 0.2, 0.13, 0.6, ink, bold: true),
                text(title, "title", 0.25, 0.22, 0.71, 0.34, ink, bold: true),
                text(subtitle, "subtitle", 0.25, 0.59, 0.71, 0.23, secondary, bold: false)])
        case .kinetic:
            var headline = text(title, "title", 0.02, 0.03, 0.96, 0.58, ink, bold: true)
            headline.textContent?.fontSize *= 1.25
            return compose([shape("Type baseline", 0.02, 0.65, 0.98, 0.035, accent, 0, "accent"),
                shape("Caption tab", 0.02, 0.73, 0.78, 0.27, dark), headline,
                text(subtitle, "subtitle", 0.045, 0.755, 0.72, 0.22, secondary, bold: false)])
        case .broadcast:
            return compose([shape("On air flag", 0, 0, 0.19, 0.27, accent, 0, "accent"),
                shape("Headline strip", 0, 0.29, 1, 0.44, ink),
                shape("Ticker", 0.055, 0.75, 0.945, 0.25, dark),
                text("ON AIR", "tag", 0.025, 0.015, 0.14, 0.22, ink, bold: false),
                text(title, "title", 0.04, 0.31, 0.92, 0.39, dark, bold: true),
                text(subtitle, "subtitle", 0.085, 0.765, 0.87, 0.22, secondary, bold: false)])
        case .bracket:
            return compose([shape("Left upright", 0, 0.05, 0.012, 0.9, accent, 0, "accent"),
                shape("Top corner", 0, 0.05, 0.14, 0.03, accent, 0, "accent"),
                shape("Right upright", 0.988, 0.05, 0.012, 0.9, accent, 0, "accent"),
                shape("Bottom corner", 0.86, 0.92, 0.14, 0.03, accent, 0, "accent"),
                text(title, "title", 0.065, 0.18, 0.87, 0.39, ink, bold: true),
                text(subtitle, "subtitle", 0.065, 0.6, 0.87, 0.25, secondary, bold: false)])
        case .ticket:
            var pieces = [shape("Paper", 0, 0, 1, 1, ink, 8),
                shape("Color tab", 0, 0, 0.035, 1, accent, 0, "accent"),
                text(title, "title", 0.075, 0.12, 0.73, 0.4, dark, bold: true),
                text(subtitle, "subtitle", 0.075, 0.59, 0.73, 0.25, dark, bold: false),
                text("KW", "tag", 0.865, 0.35, 0.105, 0.32, accent, bold: true)]
            for i in 0..<7 { pieces.append(shape("Perforation \(i)", 0.835, 0.08 + Double(i) * 0.125, 0.004, 0.055, dark)) }
            return compose(pieces)
        case .signature:
            return compose([shape("Long rule", 0, 0.03, 0.96, 0.015, ink),
                shape("Color rule", 0, 0.075, 0.3, 0.025, accent, 0, "accent"),
                text(title, "title", 0.015, 0.18, 0.94, 0.4, ink, bold: true),
                text(subtitle, "subtitle", 0.015, 0.65, 0.94, 0.23, secondary, bold: false)])
        }
    }
}
