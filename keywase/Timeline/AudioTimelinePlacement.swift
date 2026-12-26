import Foundation

/// Presentation lanes, not new media tracks or a second copy of project state.
/// Non-overlapping clips reuse a lane. Simultaneous clips remain individually
/// targetable; half-open intervals allow adjacent clips to share the same row.
nonisolated struct AudioTimelinePlacement: Identifiable {
    let clip: TimelineClip
    let row: Int
    var id: UUID { clip.id }

    static func arrange(
        _ clips: [TimelineClip],
        preview: TimelineLanePreview? = nil
    ) -> [AudioTimelinePlacement] {
        let sorted = clips.filter { $0.track == .audio }.sorted {
            $0.startTime == $1.startTime ? $0.id.uuidString < $1.id.uuidString : $0.startTime < $1.startTime
        }
        let rows = TimelineLaneLayout.rows(for: sorted.map {
            TimelineLaneItem(id: $0.id, start: $0.startTime, duration: $0.duration,
                preferredRow: $0.timelineLane)
        }, preview: preview)
        return sorted.map { AudioTimelinePlacement(clip: $0, row: rows[$0.id] ?? 0) }
    }
}
