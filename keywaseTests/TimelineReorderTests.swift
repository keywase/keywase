import Foundation
import Testing
@testable import keywase

@MainActor
struct TimelineReorderTests {
    private func clip(_ name: String, _ start: Double, _ duration: Double,
                      track: TimelineTrack = .video) -> TimelineClip {
        TimelineClip(mediaID: UUID(), name: name, icon: "film", track: track,
                     startTime: start, sourceStartTime: 2,
                     duration: duration, maximumDuration: duration + 2)
    }

    private func controller(_ clips: [TimelineClip], moving: TimelineClip) -> EditorTimelineController {
        EditorTimelineController(initialState: TimelineProjectState(
            clips: clips, selectedClipID: moving.id, playheadTime: moving.startTime + 1
        ))
    }

    private func starts(_ clips: [TimelineClip]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: clips.map { ($0.name, $0.startTime) })
    }

    private func assertValid(_ clips: [TimelineClip]) {
        for track in [TimelineTrack.video, .audio] {
            let sorted = clips.filter { $0.track == track }.sorted { $0.startTime < $1.startTime }
            for clip in sorted {
                #expect(clip.startTime >= 0)
                #expect(abs(clip.startTime * 25 - (clip.startTime * 25).rounded()) < 0.00001)
            }
            for (left, right) in zip(sorted, sorted.dropFirst()) {
                #expect(left.startTime + left.duration <= right.startTime + 0.00001)
            }
        }
    }

    @Test func movingAcrossLargeGapInsertsLocallyAndUndoRestoresEverything() {
        let a = clip("A", 0, 6), b = clip("B", 20, 4), c = clip("C", 24, 3)
        let audio = clip("Music", 1, 30, track: .audio)
        let original = [a, b, c, audio]
        let editor = controller(original, moving: b)
        editor.beginReorder(b.id)
        editor.previewReorder(pointerTime: 1, proposedStart: 0, tolerance: 0.1)
        #expect(editor.clips == original) // No edits or rebuilds while hovering.
        #expect(editor.displayedStartTime(for: a) == 4)
        #expect(editor.insertionPreview(on: .video)?.time == 0)
        #expect(!editor.canUndo)
        #expect(editor.commitReorder())
        #expect(starts(editor.clips) == ["A": 4, "B": 0, "C": 24, "Music": 1])
        #expect(editor.playheadTime == 1)
        assertValid(editor.clips)
        let committed = editor.clips
        editor.undo()
        #expect(editor.clips == original)
        #expect(editor.playheadTime == 21)
        #expect(!editor.canUndo) // One drag, one undo.
        editor.redo()
        #expect(editor.clips == committed)
    }

    @Test func draggingFirstPastTwoUnequalClipsRipplesTheWholeInterval() {
        let a = clip("A", 0, 6), b = clip("B", 6, 4)
        let c = clip("C", 10, 3), d = clip("D", 13, 5)
        let editor = controller([a, b, c, d], moving: a)
        editor.beginReorder(a.id)
        editor.previewReorder(pointerTime: 12, proposedStart: 11, tolerance: 0.1)
        #expect(editor.insertionPreview(on: .video)?.time == 7)
        #expect(editor.displayedStartTime(for: b) == 0)
        #expect(editor.displayedStartTime(for: c) == 4)
        #expect(editor.commitReorder())
        #expect(starts(editor.clips) == ["A": 7, "B": 0, "C": 4, "D": 13])
        assertValid(editor.clips)
    }

    @Test func movingLastToBeginningWorksAtTimeZero() {
        let a = clip("A", 0, 2), b = clip("B", 2, 7), c = clip("C", 9, 5)
        let editor = controller([a, b, c], moving: c)
        editor.beginReorder(c.id)
        editor.previewReorder(pointerTime: 0, proposedStart: -4, tolerance: 0.1)
        #expect(editor.commitReorder())
        #expect(starts(editor.clips) == ["C": 0, "A": 5, "B": 7])
        assertValid(editor.clips)
    }

    @Test func movingLeftToRightAcrossGapClosesOnlyTheRemovedClipInterval() {
        let a = clip("A", 0, 6), b = clip("B", 20, 4)
        let editor = controller([a, b], moving: a)
        editor.beginReorder(a.id)
        editor.previewReorder(pointerTime: 23, proposedStart: 22, tolerance: 0.1)
        #expect(editor.commitReorder())
        #expect(starts(editor.clips) == ["B": 14, "A": 18])
        assertValid(editor.clips)
    }

    @Test func insertingWithinAnExistingGapPreservesItsDuration() {
        let a = clip("A", 0, 3), b = clip("B", 10, 4), c = clip("C", 14, 2)
        let editor = controller([a, b, c], moving: c)
        editor.beginReorder(c.id)
        editor.previewReorder(pointerTime: 6, proposedStart: 5, tolerance: 0.1)
        #expect(editor.commitReorder())
        #expect(starts(editor.clips) == ["A": 0, "C": 5, "B": 12])
        assertValid(editor.clips)
    }

    @Test func pointerSelectsBeforeOrAfterAndDoesNotDependOnMovingClipLength() {
        let a = clip("A", 0, 4), b = clip("B", 4, 12), c = clip("C", 16, 1)
        let editor = controller([a, b, c], moving: c)
        editor.beginReorder(c.id)
        editor.previewReorder(pointerTime: 6, proposedStart: 5.8, tolerance: 0.1)
        #expect(editor.insertionPreview(on: .video)?.time == 4)
        editor.previewReorder(pointerTime: 14, proposedStart: 13.8, tolerance: 0.1)
        #expect(editor.insertionPreview(on: .video)?.time == 16)
        #expect(!editor.commitReorder()) // C is already after B.
        #expect(!editor.canUndo)
    }

    @Test func stationaryMouseAndSmallMidpointJitterDoNotOscillatePreview() {
        let a = clip("A", 0, 10), b = clip("B", 20, 2)
        let editor = controller([a, b], moving: b)
        editor.beginReorder(b.id)
        editor.previewReorder(pointerTime: 4.8, proposedStart: 4.5, tolerance: 0.2)
        for pointer in [4.9, 5.01, 5.05, 4.99, 5.05] {
            editor.previewReorder(pointerTime: pointer, proposedStart: pointer - 0.3, tolerance: 0.2)
            #expect(editor.insertionPreview(on: .video)?.time == 0)
            #expect(editor.displayedStartTime(for: a) == 2)
        }
        editor.previewReorder(pointerTime: 5.3, proposedStart: 5, tolerance: 0.2)
        #expect(editor.insertionPreview(on: .video)?.time == 10)
    }

    @Test func cancellationAndReturningHomeDoNotCreateHistory() {
        let a = clip("A", 0, 5), b = clip("B", 15, 3)
        let original = [a, b]
        let editor = controller(original, moving: b)
        editor.beginReorder(b.id)
        editor.previewReorder(pointerTime: 1, proposedStart: 0, tolerance: 0.1)
        editor.previewReorder(pointerTime: 16, proposedStart: 15, tolerance: 0.1)
        #expect(!editor.commitReorder())
        #expect(editor.clips == original)
        editor.beginReorder(b.id)
        editor.previewReorder(pointerTime: 1, proposedStart: 0, tolerance: 0.1)
        editor.cancelReorder()
        #expect(!editor.commitReorder())
        #expect(editor.clips == original)
        #expect(!editor.canUndo)
        #expect(editor.movingClipID == nil)
        #expect(editor.insertionPreview(on: .video) == nil)
    }

    @Test func anEditDuringDragInvalidatesThePreview() {
        let a = clip("A", 0, 5), b = clip("B", 15, 3)
        let editor = controller([a, b], moving: b)
        editor.beginReorder(b.id)
        editor.previewReorder(pointerTime: 1, proposedStart: 0, tolerance: 0.1)
        editor.deleteSelectedClip()
        #expect(!editor.commitReorder())
        #expect(editor.clips == [a])
        editor.undo()
        #expect(editor.clips == [a, b])
    }

    @Test func variedDurationsGapsAndGrabOffsetsNeverOverlapOrChangeSourceRanges() throws {
        for gap in [0.0, 0.4, 10.0, 300.0] {
            let a = clip("A", 0, 2), b = clip("B", 2 + gap, 7)
            let c = clip("C", 9 + gap, 1), d = clip("D", 10 + gap * 2, 5)
            let original = [a, b, c, d]
            let end = d.startTime + d.duration
            for moving in original {
                for grab in [0.0, moving.duration / 2, moving.duration * 0.95] {
                    for index in 0...80 {
                        let pointer = end * Double(index) / 80
                        var session = try #require(TimelineReorderSession(clips: original, movingClipID: moving.id))
                        let result = session.preview(pointerTime: pointer, proposedStart: pointer - grab, tolerance: 0.15)
                        assertValid(result.clips)
                        #expect(Set(result.clips.map(\.id)) == Set(original.map(\.id)))
                        for (before, after) in zip(original, result.clips) {
                            #expect(before.duration == after.duration)
                            #expect(before.sourceStartTime == after.sourceStartTime)
                            #expect(before.mediaID == after.mediaID)
                        }
                    }
                }
            }
        }
    }
}
