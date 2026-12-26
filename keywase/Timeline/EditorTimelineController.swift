import Combine
import Foundation

struct TimelineSeekTarget {
    let mediaID: MediaAsset.ID
    let sourceTime: TimeInterval
    let sourceStartTime: TimeInterval
    let sourceEndTime: TimeInterval
}

@MainActor
final class EditorTimelineController: ObservableObject {
    private struct HistoryEntry {
        let state: TimelineProjectState
        let actionName: String
    }

    private struct TransformPreview {
        let clipID: TimelineClip.ID
        var transform: ClipTransform
    }


    @Published private var projectState = TimelineProjectState()
    @Published private var transformPreview: TransformPreview?
    @Published private var reorderPreview: TimelineReorderSession.Preview?
    private var reorderSession: TimelineReorderSession?
    private struct AudioMovePreview {
        let original: TimelineClip
        var start: Double
        var lane: Int
    }
    private var audioMovePreview: AudioMovePreview?
    @Published private var movingAudioID: UUID?
    @Published private(set) var selectedClipIDs: Set<TimelineClip.ID> = []
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    private var undoStack: [HistoryEntry] = []
    private var redoStack: [HistoryEntry] = []
    private let maximumHistoryCount = 100
    private var sharedHistory: EditorHistory?
    private var historyObservation: AnyCancellable?
    private var documentGeneration = UUID()
    /// Clip ordering changes far less often than the playhead. Keeping these
    /// indexes out of SwiftUI's frame-by-frame path prevents large, cut-heavy
    /// timelines from sorting the same clips on every hover/playback update.
    private var clipsByTrack: [TimelineTrack: [TimelineClip]] = [:]
    private var clipsByID: [TimelineClip.ID: TimelineClip] = [:]
    private var orderedPlayableClipCache: [TimelineClip] = []
    private var totalDurationCache: TimeInterval = 0

    func connectHistory(_ history: EditorHistory) {
        sharedHistory = history
        historyObservation = Publishers.CombineLatest(history.$canUndo, history.$canRedo)
            .sink { [weak self] undo, redo in self?.canUndo = undo; self?.canRedo = redo }
    }

    func restore(_ state: TimelineProjectState) {
        documentGeneration = UUID()
        cancelReorder(); transformPreview = nil
        replaceProjectState(with: state)
        undoStack.removeAll(); redoStack.removeAll()
    }

    func setSelectedClipAudio(gainDB: Double? = nil, muted: Bool? = nil) {
        let updated = selectedClips.map { original in
            var clip = original
            var audio = clip.audio ?? ClipAudio()
            if let gainDB, gainDB.isFinite { audio.gainDB = min(12, max(-60, gainDB)) }
            if let muted { audio.isMuted = muted }
            clip.audio = audio
            return clip
        }
        updateSelectedClips(updated, actionName: "Adjust Audio")
    }

    func setSelectedVideoEffect(_ preset: VideoEffectPreset) {
        let updated = selectedClips.filter { $0.track == .video }.map { original in
            var clip = original
            var style = clip.videoStyle ?? ClipVideoStyle()
            style.effect = preset
            clip.videoStyle = style.sanitized(for: clip.duration)
            return clip
        }
        updateSelectedClips(updated, actionName: "Change Video Effect")
    }

    func setSelectedVideoEffectAmount(_ amount: Double) {
        let updated = selectedClips.filter { $0.track == .video }.map { original in
            var clip = original
            var style = clip.videoStyle ?? ClipVideoStyle()
            style.effectAmount = amount
            clip.videoStyle = style.sanitized(for: clip.duration)
            return clip
        }
        updateSelectedClips(updated, actionName: "Adjust Video Effect")
    }

    func setSelectedVideoTransition(_ preset: VideoTransitionPreset) {
        let updated = selectedClips.filter { $0.track == .video }.map { original in
            var clip = original
            var style = clip.videoStyle ?? ClipVideoStyle()
            style.transition = preset
            clip.videoStyle = style.sanitized(for: clip.duration)
            return clip
        }
        updateSelectedClips(updated, actionName: "Change Transition")
    }

    func setSelectedVideoTransitionDuration(_ duration: TimeInterval) {
        let updated = selectedClips.filter { $0.track == .video }.map { original in
            var clip = original
            var style = clip.videoStyle ?? ClipVideoStyle()
            style.transitionDuration = duration
            clip.videoStyle = style.sanitized(for: clip.duration)
            return clip
        }
        updateSelectedClips(updated, actionName: "Adjust Transition")
    }

    init(initialState: TimelineProjectState? = nil) {
        projectState = initialState ?? TimelineProjectState()
        rebuildClipIndexes(for: projectState.clips)
        if let selectedClipID = projectState.selectedClipID {
            selectedClipIDs = [selectedClipID]
        }
    }

    var movingClipID: TimelineClip.ID? { movingAudioID ?? reorderSession?.movingClip.id }

    func insertionPreview(on track: TimelineTrack) -> (time: TimeInterval, duration: TimeInterval)? {
        guard let session = reorderSession, session.movingClip.track == track,
              let preview = reorderPreview else { return nil }
        return (preview.insertionTime, session.movingClip.duration)
    }

    var clips: [TimelineClip] {
        projectState.clips
    }

    /// Project workflows observe committed clip changes, not every playhead tick.
    var clipsPublisher: AnyPublisher<[TimelineClip], Never> {
        $projectState.map(\.clips).removeDuplicates().eraseToAnyPublisher()
    }

    /// Stable editor data used by autosave and, later, explicit project files.
    var projectSnapshot: TimelineProjectState {
        projectState
    }

    var selectedClipID: TimelineClip.ID? {
        projectState.selectedClipID
    }

    var playheadTime: TimeInterval {
        projectState.playheadTime
    }

    var selectedClip: TimelineClip? {
        guard let selectedClipID else { return nil }
        return clipsByID[selectedClipID]
    }

    var selectedClips: [TimelineClip] {
        clips.filter { selectedClipIDs.contains($0.id) }
    }

    var selectedClipCount: Int { selectedClipIDs.count }
    var hasSelectedClips: Bool { !selectedClipIDs.isEmpty }

    var selectedClipForDisplay: TimelineClip? {
        guard var clip = selectedClip else { return nil }
        if transformPreview?.clipID == clip.id,
           let previewTransform = transformPreview?.transform {
            clip.transform = previewTransform
        }
        return clip
    }

    var canSplitAtPlayhead: Bool {
        guard let clip = clipAtPlayhead else { return false }
        let offset = TimelineTime.aligned(playheadTime) - clip.startTime
        return offset + 0.000001 >= TimelineTime.frameDuration && clip.duration - offset + 0.000001 >= TimelineTime.frameDuration
    }

    var totalDuration: TimeInterval {
        totalDurationCache
    }

    func clips(on track: TimelineTrack) -> [TimelineClip] {
        clipsByTrack[track] ?? []
    }

    func displayedStartTime(for clip: TimelineClip) -> TimeInterval {
        // The lifted clip follows the pointer; only its neighbors use the plan.
        guard clip.id != movingClipID else { return clip.startTime }
        return reorderPreview?.clips.first { $0.id == clip.id }?.startTime
            ?? clip.startTime
    }

    func beginReorder(_ clipID: TimelineClip.ID) {
        cancelReorder()
        if let clip = clips.first(where: { $0.id == clipID }), clip.track == .audio {
            audioMovePreview = AudioMovePreview(
                original: clip,
                start: clip.startTime,
                lane: max(0, clip.timelineLane ?? 0)
            )
            movingAudioID = clip.id
            return
        }
        reorderSession = TimelineReorderSession(clips: clips, movingClipID: clipID)
    }

    func previewReorder(
        pointerTime: TimeInterval,
        proposedStart: TimeInterval,
        tolerance: TimeInterval,
        preferredLane: Int? = nil
    ) {
        if var preview = audioMovePreview {
            guard proposedStart.isFinite else { return }
            // Sound overlays never ripple/swap neighboring clips.
            preview.start = TimelineTime.aligned(proposedStart)
            if let preferredLane { preview.lane = max(0, preferredLane) }
            if audioMovePreview?.start != preview.start || audioMovePreview?.lane != preview.lane {
                audioMovePreview = preview
            }
            return
        }
        guard var session = reorderSession else { return }
        let preview = session.preview(
            pointerTime: pointerTime, proposedStart: proposedStart, tolerance: tolerance
        )
        reorderSession = session
        if reorderPreview != preview { reorderPreview = preview }
    }

    @discardableResult
    func commitReorder() -> Bool {
        if let preview = audioMovePreview {
            guard var clip = clips.first(where: { $0.id == preview.original.id }),
                  clip == preview.original else { cancelReorder(); return false }
            let offset = min(clip.duration, max(0, playheadTime - clip.startTime))
            cancelReorder()
            guard clip.startTime != preview.start || clip.timelineLane != preview.lane else { return false }
            clip.startTime = preview.start
            clip.timelineLane = preview.lane
            execute(UpdateTimelineClipCommand(actionName: "Move Audio", clip: clip,
                playheadTime: clip.startTime + offset))
            return true
        }
        guard let session = reorderSession, let preview = reorderPreview,
              clips == session.snapshot else {
            cancelReorder()
            return false
        }
        let offset = min(session.movingClip.duration,
                         max(0, playheadTime - session.movingClip.startTime))
        cancelReorder()
        guard !preview.isOriginalPosition else { return false }
        execute(UpdateTimelineClipsCommand(
            actionName: "Reorder Clips",
            clips: preview.clips,
            playheadTime: preview.insertionTime + offset
        ))
        return true
    }

    func cancelReorder() {
        audioMovePreview = nil
        movingAudioID = nil
        reorderSession = nil
        reorderPreview = nil
    }

    func add(_ media: MediaAsset, to track: TimelineTrack, at proposedTime: Double? = nil) async -> Bool {
        guard accepts(media, on: track) else { return false }
        let generation = documentGeneration

        let sourceDuration = TimelineTime.alignedDown(
            await media.timelineDuration()
        )
        guard sourceDuration > 0, generation == documentGeneration, !Task.isCancelled else { return false }

        let startTime = proposedTime.map { TimelineTime.aligned($0.isFinite ? $0 : 0) } ?? clips(on: track).map {
            $0.startTime + $0.duration
        }.max() ?? 0

        let clip = TimelineClip(
            mediaID: media.id,
            name: media.name,
            icon: media.icon,
            track: track,
            startTime: startTime,
            duration: sourceDuration,
            maximumDuration: media.kind == .image ? nil : sourceDuration
        )

        execute(AddTimelineClipCommand(clip: clip))
        return true
    }

    func select(_ clip: TimelineClip, extending: Bool = false) {
        transformPreview = nil
        if extending {
            if selectedClipIDs.contains(clip.id) {
                selectedClipIDs.remove(clip.id)
                if projectState.selectedClipID == clip.id {
                    projectState.selectedClipID = selectedClips.first?.id
                }
            } else {
                selectedClipIDs.insert(clip.id)
                projectState.selectedClipID = clip.id
            }
            return
        }
        let isNewSelection = selectedClipID != clip.id
        selectedClipIDs = [clip.id]
        projectState.selectedClipID = clip.id

        if isNewSelection {
            projectState.playheadTime = clip.startTime
        }
    }

    func selectClips(
        _ clipIDs: Set<TimelineClip.ID>,
        extendingFrom baseSelection: Set<TimelineClip.ID> = []
    ) {
        transformPreview = nil
        let validIDs = Set(clips.map(\.id))
        selectedClipIDs = baseSelection.union(clipIDs).intersection(validIDs)
        if let current = projectState.selectedClipID,
           selectedClipIDs.contains(current) {
            return
        }
        projectState.selectedClipID = clips.first {
            selectedClipIDs.contains($0.id)
        }?.id
    }

    func clearSelection() {
        transformPreview = nil
        cancelReorder()
        selectedClipIDs.removeAll()
        projectState.selectedClipID = nil
        projectState.playheadTime = 0
    }

    func clearClipSelectionKeepingPlayhead() {
        transformPreview = nil
        cancelReorder()
        selectedClipIDs.removeAll()
        projectState.selectedClipID = nil
    }

    func syncPlayhead(toSourceTime sourceTime: TimeInterval) {
        guard let selectedClip else { return }

        let localTime = sourceTime - selectedClip.sourceStartTime
        projectState.playheadTime = selectedClip.startTime + min(
            selectedClip.duration,
            max(0, localTime)
        )
    }

    func previewPlayhead(at timelineTime: TimeInterval) {
        projectState.playheadTime = max(0, timelineTime)
    }

    func seekTarget(at proposedTimelineTime: TimeInterval) -> TimelineSeekTarget? {
        let timelineTime = max(0, proposedTimelineTime)
        projectState.playheadTime = timelineTime

        let selected = selectedClip
        let targetClip = selected.flatMap { clip in
            contains(timelineTime, in: clip) ? clip : nil
        } ?? orderedPlayableClips.first {
            contains(timelineTime, in: $0)
        }

        guard let targetClip else {
            selectedClipIDs.removeAll()
            projectState.selectedClipID = nil
            return nil
        }

        let localTime = min(
            targetClip.duration,
            max(0, timelineTime - targetClip.startTime)
        )
        selectedClipIDs = [targetClip.id]
        projectState.selectedClipID = targetClip.id

        return TimelineSeekTarget(
            mediaID: targetClip.mediaID,
            sourceTime: targetClip.sourceStartTime + localTime,
            sourceStartTime: targetClip.sourceStartTime,
            sourceEndTime: targetClip.sourceStartTime + targetClip.duration
        )
    }

    func trimRight(
        _ clipID: TimelineClip.ID,
        to proposedDuration: TimeInterval
    ) {
        guard var clip = clips.first(where: { $0.id == clipID }) else {
            return
        }

        let minimumDuration = TimelineTime.frameDuration
        let rawAvailableSourceDuration = clip.maximumDuration.map {
            max(TimelineTime.frameDuration, $0 - clip.sourceStartTime)
        } ?? 3_600
        let boundedSourceDuration = clip.sourceBoundaryEnd.map {
            max(TimelineTime.frameDuration, $0 - clip.sourceStartTime)
        } ?? rawAvailableSourceDuration
        let availableSourceDuration = max(
            minimumDuration,
            TimelineTime.alignedDown(min(rawAvailableSourceDuration, boundedSourceDuration))
        )
        clip.duration = min(
            availableSourceDuration,
            max(minimumDuration, TimelineTime.aligned(proposedDuration))
        )
        execute(
            UpdateTimelineClipCommand(
                actionName: "Trim Clip",
                clip: clip,
                playheadTime: clampedPlayhead(for: clip)
            )
        )
    }

    func trimLeft(
        _ clipID: TimelineClip.ID,
        by proposedDelta: TimeInterval
    ) {
        guard var clip = clips.first(where: { $0.id == clipID }) else {
            return
        }

        let minimumDuration = TimelineTime.frameDuration
        let sourceBoundaryDelta = (clip.sourceBoundaryStart ?? 0) - clip.sourceStartTime
        let earliestDelta = max(sourceBoundaryDelta, -clip.sourceStartTime, -clip.startTime)
        let latestDelta = clip.duration - minimumDuration
        let alignedDelta = TimelineTime.alignedDelta(proposedDelta)
        let delta = min(latestDelta, max(earliestDelta, alignedDelta))

        clip.startTime += delta
        clip.sourceStartTime += delta
        clip.duration -= delta
        execute(
            UpdateTimelineClipCommand(
                actionName: "Trim Clip",
                clip: clip,
                playheadTime: clampedPlayhead(for: clip)
            )
        )
    }

    /// Exact positioning from the Inspector keeps its existing non-ripple behavior.
    func move(_ clipID: TimelineClip.ID, to startTime: TimeInterval) {
        cancelReorder()
        guard var clip = clips.first(where: { $0.id == clipID }) else { return }
        let offset = selectedClipID == clip.id
            ? min(clip.duration, max(0, playheadTime - clip.startTime)) : nil
        clip.startTime = TimelineTime.aligned(
            resolveOverlap(for: clip, proposedStart: startTime)
        )
        execute(UpdateTimelineClipCommand(
            actionName: "Move Clip", clip: clip,
            playheadTime: offset.map { clip.startTime + $0 }
        ))
    }

    func setSelectedClipStartTime(
        _ proposedTime: TimeInterval,
        framesPerSecond: Int = 25
    ) {
        guard let selectedClip else { return }
        let alignedTime = frameAligned(
            proposedTime,
            framesPerSecond: framesPerSecond
        )
        let resolvedTime = resolveOverlap(
            for: selectedClip,
            proposedStart: alignedTime
        )
        move(selectedClip.id, to: resolvedTime)
    }

    func setSelectedClipDuration(
        _ proposedDuration: TimeInterval,
        framesPerSecond: Int = 25
    ) {
        guard let selectedClip else { return }
        let minimumFrameDuration = 1 / Double(framesPerSecond)
        let alignedDuration = max(
            minimumFrameDuration,
            frameAligned(
                proposedDuration,
                framesPerSecond: framesPerSecond
            )
        )
        trimRight(selectedClip.id, to: alignedDuration)
    }

    func setSelectedClipPosition(x: Double? = nil, y: Double? = nil) {
        transformPreview = nil
        updateSelectedClipTransform(actionName: "Position Clip") { transform in
            if let x {
                transform.positionX = min(2, max(-2, x))
            }
            if let y {
                transform.positionY = min(2, max(-2, y))
            }
        }
    }

    func setSelectedClipScale(_ scale: Double) {
        transformPreview = nil
        updateSelectedClipTransform(actionName: "Scale Clip") { transform in
            transform.scale = min(10, max(0.01, scale))
        }
    }

    func setSelectedClipRotation(_ degrees: Double) {
        transformPreview = nil
        updateSelectedClipTransform(actionName: "Rotate Clip") { transform in
            transform.rotationDegrees = min(3_600, max(-3_600, degrees))
        }
    }

    func setSelectedClipOpacity(_ opacity: Double) {
        transformPreview = nil
        updateSelectedClipTransform(actionName: "Change Opacity") { transform in
            transform.opacity = min(1, max(0, opacity))
        }
    }

    func resetSelectedClipTransform() {
        transformPreview = nil
        let updated = selectedClips.filter { $0.track == .video }.map { original in
            var clip = original
            clip.transform = .identity
            return clip
        }
        updateSelectedClips(updated, actionName: "Reset Transform")
    }

    func beginSelectedClipTransformInteraction() {
        guard let selectedClip else { return }
        guard transformPreview?.clipID != selectedClip.id else { return }
        transformPreview = TransformPreview(
            clipID: selectedClip.id,
            transform: selectedClip.transform
        )
    }

    func previewSelectedClipTransform(_ proposedTransform: ClipTransform) {
        guard let selectedClip else { return }
        if transformPreview?.clipID != selectedClip.id {
            beginSelectedClipTransformInteraction()
        }
        transformPreview = TransformPreview(
            clipID: selectedClip.id,
            transform: clamped(proposedTransform)
        )
    }

    func commitSelectedClipTransformInteraction(actionName: String) {
        guard let preview = transformPreview,
              var clip = selectedClip,
              preview.clipID == clip.id else {
            transformPreview = nil
            return
        }

        transformPreview = nil
        clip.transform = preview.transform
        execute(
            UpdateTimelineClipCommand(
                actionName: actionName,
                clip: clip,
                playheadTime: nil
            )
        )
    }

    func cancelSelectedClipTransformInteraction() {
        transformPreview = nil
    }

    @discardableResult
    func splitAtPlayhead() -> Bool {
        guard let clip = clipAtPlayhead,
              clips.contains(where: { $0.id == clip.id }) else {
            return false
        }

        let cutTime = TimelineTime.aligned(playheadTime)
        let firstDuration = cutTime - clip.startTime
        let secondDuration = clip.duration - firstDuration
        guard firstDuration + 0.000001 >= TimelineTime.frameDuration, secondDuration + 0.000001 >= TimelineTime.frameDuration else {
            return false
        }

        var firstClip = clip
        firstClip.duration = firstDuration
        let cutSourceTime = clip.sourceStartTime + firstDuration
        firstClip.sourceBoundaryEnd = cutSourceTime
        var secondClip = TimelineClip(
            mediaID: clip.mediaID,
            name: clip.name,
            icon: clip.icon,
            track: clip.track,
            startTime: cutTime,
            sourceStartTime: clip.sourceStartTime + firstDuration,
            duration: secondDuration,
            maximumDuration: clip.maximumDuration,
            transform: clip.transform,
            timelineLane: clip.timelineLane,
            videoStyle: clip.videoStyle,
            sourceBoundaryStart: cutSourceTime,
            sourceBoundaryEnd: clip.sourceBoundaryEnd
        )
        secondClip.audio = clip.audio
        execute(
            SplitTimelineClipCommand(
                firstClip: firstClip,
                secondClip: secondClip
            )
        )
        return true
    }

    func deleteSelectedClip() {
        guard !selectedClipIDs.isEmpty else { return }
        execute(DeleteTimelineClipsCommand(clipIDs: selectedClipIDs))
    }

    func undo() {
        if let sharedHistory { sharedHistory.undo(); return }
        transformPreview = nil
        cancelReorder()
        guard let entry = undoStack.popLast() else { return }

        redoStack.append(
            HistoryEntry(
                state: projectState,
                actionName: entry.actionName
            )
        )
        replaceProjectState(with: entry.state)
        updateHistoryAvailability()
    }

    func redo() {
        if let sharedHistory { sharedHistory.redo(); return }
        transformPreview = nil
        cancelReorder()
        guard let entry = redoStack.popLast() else { return }

        undoStack.append(
            HistoryEntry(
                state: projectState,
                actionName: entry.actionName
            )
        )
        replaceProjectState(with: entry.state)
        updateHistoryAvailability()
    }

    func accepts(_ media: MediaAsset, on track: TimelineTrack) -> Bool {
        switch (media.kind, track) {
        case (.image, .video), (.video, .video),
             (.audio, .audio), (.video, .audio):
            return true
        default:
            return false
        }
    }

    private var clipAtPlayhead: TimelineClip? {
        selectedClip.flatMap { clip in
            contains(playheadTime, in: clip) ? clip : nil
        } ?? orderedPlayableClips.first {
            contains(playheadTime, in: $0)
        }
    }

    private var orderedPlayableClips: [TimelineClip] {
        orderedPlayableClipCache
    }

    private func resolveOverlap(
        for movingClip: TimelineClip,
        proposedStart: TimeInterval
    ) -> TimeInterval {
        if movingClip.track == .audio { return max(0, proposedStart.isFinite ? proposedStart : 0) }
        let otherClips = clips(on: movingClip.track)
            .filter { $0.id != movingClip.id }
        var candidate = max(0, proposedStart)

        for _ in 0...otherClips.count {
            guard let overlap = otherClips.first(where: { other in
                candidate < other.startTime + other.duration
                    && candidate + movingClip.duration > other.startTime
            }) else {
                break
            }

            let beforeOverlap = max(
                0,
                overlap.startTime - movingClip.duration
            )
            let afterOverlap = overlap.startTime + overlap.duration
            candidate = abs(candidate - beforeOverlap)
                <= abs(afterOverlap - candidate)
                ? beforeOverlap
                : afterOverlap
        }

        return candidate
    }

    private func execute(_ command: any EditorCommand) {
        cancelReorder()
        let previousState = projectState
        var nextState = previousState
        command.apply(to: &nextState)
        guard nextState != previousState else { return }

        if let sharedHistory {
            sharedHistory.record(undo: { [weak self] in self?.restore(previousState) },
                                 redo: { [weak self] in self?.restore(nextState) })
            replaceProjectState(with: nextState)
            return
        }

        undoStack.append(
            HistoryEntry(
                state: previousState,
                actionName: command.actionName
            )
        )
        if undoStack.count > maximumHistoryCount {
            undoStack.removeFirst()
        }

        redoStack.removeAll()
        replaceProjectState(with: nextState)
        updateHistoryAvailability()
    }

    private func replaceProjectState(with nextState: TimelineProjectState) {
        let previousPrimary = projectState.selectedClipID
        if nextState.clips != projectState.clips {
            rebuildClipIndexes(for: nextState.clips)
        }
        projectState = nextState
        let validIDs = Set(nextState.clips.map(\.id))
        if nextState.selectedClipID != previousPrimary {
            selectedClipIDs = nextState.selectedClipID.map { [$0] } ?? []
        } else {
            selectedClipIDs.formIntersection(validIDs)
            if selectedClipIDs.isEmpty, let selectedClipID = nextState.selectedClipID {
                selectedClipIDs = [selectedClipID]
            }
        }
    }

    private func rebuildClipIndexes(for clips: [TimelineClip]) {
        clipsByID = Dictionary(
            clips.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        clipsByTrack = Dictionary(grouping: clips, by: \.track)
            .mapValues { trackClips in
                trackClips.sorted { first, second in
                    if first.startTime == second.startTime {
                        return first.id.uuidString < second.id.uuidString
                    }
                    return first.startTime < second.startTime
                }
            }
        orderedPlayableClipCache = clips.sorted { first, second in
            if first.startTime == second.startTime {
                return trackPriority(first.track) < trackPriority(second.track)
            }
            return first.startTime < second.startTime
        }
        totalDurationCache = clips.map { $0.startTime + $0.duration }.max() ?? 0
    }

    private func updateSelectedClipTransform(
        actionName: String,
        update: (inout ClipTransform) -> Void
    ) {
        let updated = selectedClips.filter { $0.track == .video }.map { original in
            var clip = original
            update(&clip.transform)
            return clip
        }
        updateSelectedClips(updated, actionName: actionName)
    }

    private func updateSelectedClips(
        _ clips: [TimelineClip],
        actionName: String
    ) {
        guard !clips.isEmpty else { return }
        execute(UpdateTimelineClipsCommand(
            actionName: actionName,
            clips: clips,
            playheadTime: nil
        ))
    }

    private func clamped(_ transform: ClipTransform) -> ClipTransform {
        var result = transform
        result.positionX = min(2, max(-2, result.positionX))
        result.positionY = min(2, max(-2, result.positionY))
        result.scale = min(10, max(0.01, result.scale))
        result.rotationDegrees = min(
            3_600,
            max(-3_600, result.rotationDegrees)
        )
        result.opacity = min(1, max(0, result.opacity))
        return result
    }

    private func updateHistoryAvailability() {
        canUndo = !undoStack.isEmpty
        canRedo = !redoStack.isEmpty
    }

    private func clampedPlayhead(
        for clip: TimelineClip
    ) -> TimeInterval? {
        guard selectedClipID == clip.id else { return nil }
        return min(
            clip.startTime + clip.duration,
            max(clip.startTime, playheadTime)
        )
    }

    private func frameAligned(
        _ time: TimeInterval,
        framesPerSecond: Int
    ) -> TimeInterval {
        guard framesPerSecond != TimelineTime.framesPerSecond else {
            return TimelineTime.aligned(time)
        }
        let fps = Double(max(1, framesPerSecond))
        return max(0, (time * fps).rounded() / fps)
    }

    private func contains(
        _ timelineTime: TimeInterval,
        in clip: TimelineClip
    ) -> Bool {
        timelineTime >= clip.startTime
            && timelineTime < clip.startTime + clip.duration
    }

    private func trackPriority(_ track: TimelineTrack) -> Int {
        switch track {
        case .video: 0
        case .audio: 1
        case .titles: 2
        }
    }
}
