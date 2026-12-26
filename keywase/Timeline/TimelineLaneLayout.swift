import Foundation

/// One shared lane solver for audio and graphics. Lanes are editing data, not
/// SwiftUI state: the same result is used while dragging and after reopening a project.
nonisolated struct TimelineLaneItem: Equatable, Sendable {
    let id: UUID
    let start: TimeInterval
    let duration: TimeInterval
    let preferredRow: Int?
}

nonisolated struct TimelineLanePreview: Equatable, Sendable {
    let id: UUID
    let start: TimeInterval
    let duration: TimeInterval
    let preferredRow: Int
}

nonisolated enum TimelineLaneLayout {
    static func rows(
        for source: [TimelineLaneItem],
        preview: TimelineLanePreview? = nil
    ) -> [UUID: Int] {
        let maximumRow = max(0, source.count - 1)
        let items = source.map { item -> TimelineLaneItem in
            guard let preview, preview.id == item.id else {
                return TimelineLaneItem(id: item.id, start: item.start, duration: item.duration,
                    preferredRow: item.preferredRow.map { min(maximumRow, max(0, $0)) })
            }
            return TimelineLaneItem(
                id: item.id,
                start: max(0, preview.start),
                duration: max(0, preview.duration),
                preferredRow: min(maximumRow, max(0, preview.preferredRow))
            )
        }

        var occupied: [[Range<TimeInterval>]] = []
        var result: [UUID: Int] = [:]

        // The lifted item reserves its proposed row first. Overlapping neighbors
        // then glide to the nearest available row before the mouse is released.
        let ordered = items.sorted { lhs, rhs in
            let lhsMoving = lhs.id == preview?.id
            let rhsMoving = rhs.id == preview?.id
            if lhsMoving != rhsMoving { return lhsMoving }
            if lhs.preferredRow != rhs.preferredRow {
                return (lhs.preferredRow ?? Int.max) < (rhs.preferredRow ?? Int.max)
            }
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        for item in ordered {
            let interval = item.start..<(item.start + item.duration)
            let desired = max(0, item.preferredRow ?? 0)
            let row = nearestAvailableRow(
                to: desired,
                interval: interval,
                occupied: occupied
            )
            while occupied.count <= row { occupied.append([]) }
            occupied[row].append(interval)
            result[item.id] = row
        }
        return result
    }

    private static func nearestAvailableRow(
        to desired: Int,
        interval: Range<TimeInterval>,
        occupied: [[Range<TimeInterval>]]
    ) -> Int {
        func available(_ row: Int) -> Bool {
            guard row < occupied.count else { return true }
            return occupied[row].allSatisfy { existing in
                existing.upperBound <= interval.lowerBound + 0.000001
                    || interval.upperBound <= existing.lowerBound + 0.000001
            }
        }

        if available(desired) { return desired }
        var distance = 1
        while distance <= occupied.count + 1 {
            let below = desired + distance
            if available(below) { return below }
            let above = desired - distance
            if above >= 0, available(above) { return above }
            distance += 1
        }
        return occupied.count
    }
}
