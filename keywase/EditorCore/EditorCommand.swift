import Foundation

/// The editable timeline data owned by Keywase.
/// Views render this state but never own its editing history.
struct TimelineProjectState: Codable, Equatable {
    var clips: [TimelineClip] = []
    var selectedClipID: TimelineClip.ID?
    var playheadTime: TimeInterval = 0
}

/// One deterministic edit that can come from mouse, keyboard, or AI.
protocol EditorCommand {
    var actionName: String { get }
    func apply(to state: inout TimelineProjectState)
}

struct AddTimelineClipCommand: EditorCommand {
    let actionName = "Add Clip"
    let clip: TimelineClip

    func apply(to state: inout TimelineProjectState) {
        state.clips.append(clip)
        state.selectedClipID = clip.id
        state.playheadTime = clip.startTime
    }
}

struct UpdateTimelineClipCommand: EditorCommand {
    let actionName: String
    let clip: TimelineClip
    let playheadTime: TimeInterval?

    func apply(to state: inout TimelineProjectState) {
        guard let index = state.clips.firstIndex(where: {
            $0.id == clip.id
        }) else {
            return
        }

        state.clips[index] = clip
        if let playheadTime {
            state.playheadTime = playheadTime
        }
    }
}

struct UpdateTimelineClipsCommand: EditorCommand {
    let actionName: String
    let clips: [TimelineClip]
    let playheadTime: TimeInterval?

    func apply(to state: inout TimelineProjectState) {
        for clip in clips {
            guard let index = state.clips.firstIndex(where: {
                $0.id == clip.id
            }) else {
                continue
            }
            state.clips[index] = clip
        }

        if let playheadTime {
            state.playheadTime = playheadTime
        }
    }
}

struct SplitTimelineClipCommand: EditorCommand {
    let actionName = "Split Clip"
    let firstClip: TimelineClip
    let secondClip: TimelineClip

    func apply(to state: inout TimelineProjectState) {
        guard let index = state.clips.firstIndex(where: {
            $0.id == firstClip.id
        }) else {
            return
        }

        state.clips[index] = firstClip
        state.clips.append(secondClip)
        state.selectedClipID = secondClip.id
        state.playheadTime = secondClip.startTime
    }
}

struct DeleteTimelineClipCommand: EditorCommand {
    let actionName = "Delete Clip"
    let clipID: TimelineClip.ID

    func apply(to state: inout TimelineProjectState) {
        guard let clip = state.clips.first(where: {
            $0.id == clipID
        }) else {
            return
        }

        state.clips.removeAll { $0.id == clipID }
        if state.selectedClipID == clipID {
            state.selectedClipID = nil
            state.playheadTime = clip.startTime
        }
    }
}

struct DeleteTimelineClipsCommand: EditorCommand {
    let actionName = "Delete Clips"
    let clipIDs: Set<TimelineClip.ID>

    func apply(to state: inout TimelineProjectState) {
        guard !clipIDs.isEmpty else { return }
        let removedStart = state.clips
            .filter { clipIDs.contains($0.id) }
            .map(\.startTime)
            .min()
        state.clips.removeAll { clipIDs.contains($0.id) }
        if let selectedClipID = state.selectedClipID,
           clipIDs.contains(selectedClipID) {
            state.selectedClipID = nil
        }
        if let removedStart {
            state.playheadTime = removedStart
        }
    }
}
