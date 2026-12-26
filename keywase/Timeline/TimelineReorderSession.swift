import Foundation

/// One drag uses one immutable snapshot. Animated preview positions never
/// participate in hit testing, and only commit changes the editor's data.
struct TimelineReorderSession {
    struct Preview: Equatable {
        let clips: [TimelineClip]
        let insertionTime: TimeInterval
        let isOriginalPosition: Bool
    }

    let snapshot: [TimelineClip]
    let movingClip: TimelineClip
    private let neighbors: [TimelineClip]
    private var previousBoundary: TimeInterval?

    init?(clips: [TimelineClip], movingClipID: TimelineClip.ID) {
        guard let moving = clips.first(where: { $0.id == movingClipID }) else {
            return nil
        }
        snapshot = clips
        movingClip = moving
        neighbors = clips.filter {
            $0.track == moving.track && $0.id != moving.id
        }.sorted {
            if $0.startTime == $1.startTime {
                return $0.id.uuidString < $1.id.uuidString
            }
            return $0.startTime < $1.startTime
        }
    }

    mutating func preview(
        pointerTime: TimeInterval,
        proposedStart: TimeInterval,
        tolerance: TimeInterval
    ) -> Preview {
        guard pointerTime.isFinite, proposedStart.isFinite else {
            return originalPreview
        }
        let pointer = max(0, pointerTime)
        let originalEnd = movingClip.startTime + movingClip.duration

        // A click with no horizontal move is not an edit. Do not use the
        // clip's whole original footprint as a dead zone: that made an
        // adjacent clip impossible to pull away and create a gap.
        if abs(proposedStart - movingClip.startTime) < TimelineTime.frameDuration / 2 {
            previousBoundary = nil
            return originalPreview
        }

        let slop = tolerance.isFinite ? max(0, tolerance) : 0
        var freeStart = TimelineTime.aligned(max(0, proposedStart))
        let edges = [TimeInterval(0)] + neighbors.flatMap {
            [$0.startTime, $0.startTime + $0.duration]
        }
        if let closest = edges.min(by: {
            abs($0 - freeStart) < abs($1 - freeStart)
        }), abs(closest - freeStart) <= slop {
            freeStart = TimelineTime.aligned(closest)
        }
        let freeEnd = freeStart + movingClip.duration
        let overlaps = neighbors.contains {
            $0.startTime < freeEnd - 0.000001
                && freeStart < $0.startTime + $0.duration - 0.000001
        }
        if !overlaps {
            previousBoundary = nil
            let result = snapshot.map { original -> TimelineClip in
                guard original.id == movingClip.id else { return original }
                var moved = original
                moved.startTime = freeStart
                return moved
            }
            return Preview(clips: result, insertionTime: freeStart, isOriginalPosition: result == snapshot)
        }

        var boundary: TimeInterval
        if let target = neighbors.first(where: {
            pointer >= $0.startTime && pointer < $0.startTime + $0.duration
        }) {
            let start = target.startTime
            let end = start + target.duration
            let midpoint = start + target.duration / 2
            let hysteresis = min(slop, target.duration * 0.15)
            if previousBoundary == start && pointer < midpoint + hysteresis {
                boundary = start
            } else if previousBoundary == end && pointer > midpoint - hysteresis {
                boundary = end
            } else {
                boundary = pointer < midpoint ? start : end
            }
        } else {
            // Existing gaps are real timeline time. Insert within a gap;
            // do not collapse every intentional gap into a packed sequence.
            boundary = max(0, proposedStart)
            if let closest = edges.min(by: {
                abs($0 - boundary) < abs($1 - boundary)
            }), abs(closest - boundary) <= slop {
                boundary = closest
            }
            // The grab offset may place the leading edge inside a clip even
            // though the pointer is in a gap. Never split/overwrite that clip.
            if let target = neighbors.first(where: {
                boundary > $0.startTime && boundary < $0.startTime + $0.duration
            }) {
                boundary = pointer >= target.startTime + target.duration
                    ? target.startTime + target.duration : target.startTime
            }
        }
        boundary = TimelineTime.aligned(boundary)
        previousBoundary = boundary

        // Remove the source interval, then insert at the destination boundary.
        // All clips between the two points ripple together, independent of
        // their lengths. Audio remains independently timed until links exist.
        let destination: TimeInterval
        if boundary >= originalEnd {
            destination = boundary - movingClip.duration
        } else if boundary > movingClip.startTime {
            destination = movingClip.startTime
        } else {
            destination = boundary
        }
        let insertion = TimelineTime.aligned(destination)
        let result = snapshot.map { original -> TimelineClip in
            var clip = original
            guard clip.track == movingClip.track else { return clip }
            if clip.id == movingClip.id {
                clip.startTime = insertion
                return clip
            }
            if clip.startTime >= originalEnd - 0.000001 {
                clip.startTime -= movingClip.duration
            }
            if clip.startTime >= insertion - 0.000001 {
                clip.startTime += movingClip.duration
            }
            clip.startTime = TimelineTime.aligned(clip.startTime)
            return clip
        }
        return Preview(
            clips: result,
            insertionTime: insertion,
            isOriginalPosition: result == snapshot
        )
    }

    private var originalPreview: Preview {
        Preview(clips: snapshot, insertionTime: movingClip.startTime, isOriginalPosition: true)
    }
}
