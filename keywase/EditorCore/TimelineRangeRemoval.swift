import Foundation

/// One time mapping shared by every track, so dialogue, music and graphics
/// stay synchronized after ripple removal. Originals on disk are untouched.
enum TimelineRangeRemoval {
    struct Result {
        let timeline: TimelineProjectState
        let graphics: SketchDocument
        let appliedCutCount: Int
        let durationBefore: TimeInterval
        let durationAfter: TimeInterval

        var removedDuration: TimeInterval {
            max(0, durationBefore - durationAfter)
        }
    }
    static func apply(_ ranges: [SilenceRange], timeline: TimelineProjectState, graphics: SketchDocument) -> Result {
        let end = max(timeline.clips.map { $0.startTime + $0.duration }.max() ?? 0,
                      graphics.elements.map { $0.startTime + $0.duration }.max() ?? 0)
        var cuts: [SilenceRange] = []
        for range in ranges.sorted(by: { $0.start < $1.start }) {
            guard range.start.isFinite, range.end.isFinite else { continue }
            let range = SilenceRange(start: max(0, range.start), end: min(end, range.end))
            guard range.end > range.start else { continue }
            if let last = cuts.last, range.start <= last.end {
                cuts[cuts.count - 1].end = max(last.end, range.end)
            } else { cuts.append(range) }
        }
        guard !cuts.isEmpty else {
            return Result(
                timeline: timeline,
                graphics: graphics,
                appliedCutCount: 0,
                durationBefore: end,
                durationAfter: end
            )
        }
        func mapped(_ time: Double) -> Double {
            time - cuts.reduce(0) { $0 + max(0, min(time, $1.end) - $1.start) }
        }
        var kept: [SilenceRange] = []; var cursor = 0.0
        for cut in cuts {
            if cut.start > cursor { kept.append(SilenceRange(start: cursor, end: cut.start)) }
            cursor = cut.end
        }
        if cursor < end { kept.append(SilenceRange(start: cursor, end: end)) }
        var state = timeline
        state.clips = timeline.clips.flatMap { clip in
            var fragments: [TimelineClip] = []
            for interval in kept {
                let a = max(interval.start, clip.startTime), b = min(interval.end, clip.startTime + clip.duration)
                guard b - a >= TimelineTime.frameDuration - 0.000001 else { continue }
                var part = TimelineClip(id: fragments.isEmpty ? clip.id : UUID(), mediaID: clip.mediaID,
                    name: clip.name, icon: clip.icon, track: clip.track, startTime: mapped(a),
                    sourceStartTime: clip.sourceStartTime + a - clip.startTime, duration: b - a,
                    maximumDuration: clip.maximumDuration, transform: clip.transform)
                part.audio = clip.audio
                part.timelineLane = clip.timelineLane
                part.videoStyle = clip.videoStyle
                part.sourceBoundaryStart = clip.sourceStartTime + a - clip.startTime
                part.sourceBoundaryEnd = clip.sourceStartTime + b - clip.startTime
                fragments.append(part)
            }
            return fragments
        }
        if !state.clips.contains(where: { $0.id == state.selectedClipID }) { state.selectedClipID = nil }
        state.playheadTime = max(0, mapped(state.playheadTime))
        var groups: [UUID: [Int: UUID]] = [:]
        let elements = graphics.elements.flatMap { element -> [SketchElement] in
            var fragments: [SketchElement] = []
            for (index, interval) in kept.enumerated() {
                let a = max(interval.start, element.startTime), b = min(interval.end, element.startTime + element.duration)
                guard b - a >= TimelineTime.frameDuration - 0.000001 else { continue }
                var part = SketchElement(id: fragments.isEmpty ? element.id : UUID(), kind: element.kind,
                    name: element.name, points: element.points, style: element.style, startTime: mapped(a),
                    duration: b - a, isHidden: element.isHidden, isLocked: element.isLocked,
                    motion: element.motion, textContent: element.textContent)
                if let group = element.graphicID {
                    if groups[group]?[index] == nil { groups[group, default: [:]][index] = UUID() }
                    part.graphicID = groups[group]?[index]
                }
                part.role = element.role; part.cornerRadius = element.cornerRadius
                part.animationOffset = (element.animationOffset ?? 0) + a - element.startTime
                part.animationEnd = element.animationEnd ?? ((element.animationOffset ?? 0) + element.duration)
                part.timelineLane = element.timelineLane
                fragments.append(part)
            }
            return fragments
        }
        let document = SketchDocument(elements: elements)
        let durationAfter = max(
            state.clips.map { $0.startTime + $0.duration }.max() ?? 0,
            document.elements.map { $0.startTime + $0.duration }.max() ?? 0
        )
        return Result(
            timeline: state,
            graphics: document,
            appliedCutCount: cuts.count,
            durationBefore: end,
            durationAfter: durationAfter
        )
    }
}
