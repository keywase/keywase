import AppKit
import AVFoundation
import CoreImage

extension RenderChecks {
    @MainActor static func stackingChecks(at output: URL) async throws {
        let audioURL = output.appendingPathComponent("stack-source.wav")
        try makeAudio(at: audioURL)
        let media = MediaAsset(id: UUID(), url: audioURL, kind: .audio, securityScopedBookmark: nil)
        var a = TimelineClip(mediaID: media.id, name: "A", icon: "waveform", track: .audio,
            startTime: 0, duration: 1.2, maximumDuration: 2)
        a.audio = ClipAudio(gainDB: -12)
        var b = TimelineClip(mediaID: media.id, name: "B", icon: "waveform", track: .audio,
            startTime: 3, duration: 1.2, maximumDuration: 2)
        b.audio = ClipAudio(gainDB: -12)
        var c = TimelineClip(mediaID: media.id, name: "C", icon: "waveform", track: .audio,
            startTime: 0, duration: 1.2, maximumDuration: 2)
        c.audio = ClipAudio(isMuted: true)
        let history = EditorHistory()
        let controller = EditorTimelineController(initialState: TimelineProjectState(clips: [a, b, c], selectedClipID: b.id))
        controller.connectHistory(history)
        let original = controller.clips
        controller.beginReorder(b.id)
        controller.previewReorder(pointerTime: 0.2, proposedStart: 0, tolerance: 0.1)
        precondition(controller.clips == original, "Dragging must not mutate committed timing")
        precondition(controller.commitReorder())
        precondition(controller.clips.first { $0.id == a.id } == a && controller.clips.first { $0.id == c.id } == c)
        precondition(controller.clips.first { $0.id == b.id }!.startTime == 0, "Audio overlap was pushed away")
        let stacked = controller.clips
        history.undo(); precondition(controller.clips == original)
        history.redo(); precondition(controller.clips == stacked)
        controller.beginReorder(b.id)
        controller.previewReorder(pointerTime: 9, proposedStart: 9, tolerance: 0)
        controller.cancelReorder(); precondition(controller.clips == stacked)
        controller.move(b.id, to: 0.4)
        precondition(controller.clips.first { $0.id == b.id }!.startTime == 0.4)
        history.undo(); precondition(controller.clips == stacked)
        let lanes = AudioTimelinePlacement.arrange(controller.clips)
        precondition(Set(lanes.map(\.row)).count == 3)
        precondition(AudioTimelinePlacement.arrange(controller.clips.reversed()).map(\.id) == lanes.map(\.id))
        let adjacent = TimelineClip(mediaID: media.id, name: "Adjacent", icon: "waveform", track: .audio,
            startTime: a.duration, duration: 1.2, maximumDuration: 2)
        precondition(AudioTimelinePlacement.arrange([a, adjacent]).map(\.row) == [0, 0])

        var separate = b
        separate.startTime = 3
        separate.timelineLane = 0
        var anchored = a
        anchored.timelineLane = 0
        let livePreview = TimelineLanePreview(
            id: separate.id, start: 0.2, duration: separate.duration, preferredRow: 0
        )
        let liveRows = TimelineLaneLayout.rows(for: [anchored, separate].map {
            TimelineLaneItem(id: $0.id, start: $0.startTime, duration: $0.duration,
                preferredRow: $0.timelineLane)
        }, preview: livePreview)
        precondition(liveRows[separate.id] == 0 && liveRows[anchored.id] == 1,
            "Lifted item must reserve the target row while its neighbor previews the next row")

        let laneController = EditorTimelineController(initialState: TimelineProjectState(
            clips: [anchored, separate], selectedClipID: separate.id
        ))
        laneController.beginReorder(separate.id)
        laneController.previewReorder(pointerTime: 3, proposedStart: 3, tolerance: 0, preferredLane: 2)
        precondition(laneController.commitReorder())
        precondition(laneController.clips.first { $0.id == separate.id }?.timelineLane == 2,
            "A vertical-only move must persist even when its time is unchanged")
        laneController.undo()
        precondition(laneController.clips.first { $0.id == separate.id }?.timelineLane == 0)

        let videoID = UUID()
        let left = TimelineClip(mediaID: videoID, name: "Left", icon: "film", track: .video,
            startTime: 0, duration: 2, maximumDuration: 4)
        let right = TimelineClip(mediaID: videoID, name: "Right", icon: "film", track: .video,
            startTime: 2, sourceStartTime: 2, duration: 2, maximumDuration: 4)
        let gapController = EditorTimelineController(initialState: TimelineProjectState(
            clips: [left, right], selectedClipID: right.id
        ))
        gapController.beginReorder(right.id)
        gapController.previewReorder(pointerTime: 3, proposedStart: 3, tolerance: 0.05)
        precondition(gapController.commitReorder())
        precondition(gapController.clips.first { $0.id == right.id }?.startTime == 3,
            "An adjacent clip must be pullable away again to create a gap")
        precondition(gapController.clips.first { $0.id == left.id }?.startTime == 0)

        let splitSource = TimelineClip(mediaID: videoID, name: "Split", icon: "film", track: .video,
            startTime: 0, duration: 4, maximumDuration: 4)
        let splitController = EditorTimelineController(initialState: TimelineProjectState(
            clips: [splitSource], selectedClipID: splitSource.id, playheadTime: 2
        ))
        precondition(splitController.splitAtPlayhead())
        let fragments = splitController.clips.sorted { $0.startTime < $1.startTime }
        precondition(fragments[0].sourceBoundaryEnd == 2 && fragments[1].sourceBoundaryStart == 2)
        splitController.trimRight(fragments[0].id, to: 4)
        splitController.trimLeft(fragments[1].id, by: -1)
        let bounded = splitController.clips.sorted { $0.startTime < $1.startTime }
        precondition(bounded[0].duration == 2 && bounded[1].sourceStartTime == 2,
            "Split fragments must not grow back across their cut boundary")
        controller.previewPlayhead(at: 0.4)
        precondition(controller.splitAtPlayhead())
        precondition(controller.clips.count == 4 && controller.clips.contains(a) && controller.clips.contains(c))
        history.undo(); precondition(controller.clips == stacked)
        let decoded = try JSONDecoder().decode(TimelineProjectState.self, from: JSONEncoder().encode(controller.projectSnapshot))
        precondition(decoded.clips == stacked)

        var first = LowerThirdBuilder.build(style: .editorial, source: [], title: "First", subtitle: "A", start: 0, duration: 1.2, canvasWidth: 640)
        var second = LowerThirdBuilder.build(style: .signature, source: [], title: "Second", subtitle: "B", start: 0, duration: 1.2, canvasWidth: 640)
        for i in first.indices { first[i].motion = SketchMotion(preset: .none, exitPreset: SketchMotionPreset.none) }
        for i in second.indices {
            second[i].motion = SketchMotion(preset: .none, exitPreset: SketchMotionPreset.none)
            second[i].points = second[i].points.map { SketchPoint(x: $0.x + 0.45, y: $0.y - 0.3) }
        }
        let graphics = SketchDocument(elements: first + second)
        precondition(graphics.timelineGraphics.count == 2)
        precondition(Set(GraphicTimelinePlacement.arrange(graphics.timelineGraphics).map(\.row)).count == 2)
        let movingGraphic = graphics.timelineGraphics[1]
        let graphicPreview = TimelineLanePreview(id: movingGraphic.id,
            start: movingGraphic.startTime, duration: movingGraphic.duration, preferredRow: 0)
        let graphicRows = GraphicTimelinePlacement.arrange(graphics.timelineGraphics, preview: graphicPreview)
        precondition(graphicRows.first { $0.id == movingGraphic.id }?.row == 0)
        precondition(graphicRows.first { $0.id != movingGraphic.id }?.row == 1)
        // More than three simultaneous graphics retain individual rows.
        let many = (0..<12).flatMap { i in
            LowerThirdBuilder.build(style: .editorial, source: [], title: "Layer \(i)", subtitle: "", start: 0, duration: 2)
        }
        precondition(Set(GraphicTimelinePlacement.arrange(SketchDocument(elements: many).timelineGraphics).map(\.row)).count == 12)

        let settings = ProjectSettings(framesPerSecond: 25, canvasWidth: 640, canvasHeight: 360)
        let build = try await TimelineCompositionBuilder().build(clips: stacked, mediaAssets: [media], settings: settings, graphics: graphics)
        let audioTracks = try await build.composition.loadTracks(withMediaType: .audio)
        precondition(audioTracks.count == 3)
        precondition(build.audioMix.inputParameters.count == 3)
        let export = AVAssetExportSession(asset: build.composition, presetName: AVAssetExportPresetHighestQuality)!
        export.audioMix = build.audioMix; export.videoComposition = build.videoComposition
        let movie = output.appendingPathComponent("stacked-audio-graphics.mov")
        try await export.export(to: movie, as: .mov)
        let peak = try await audioPeak(url: movie)
        precondition(peak > 0.18 && peak < 0.23, "Two -12 dB tracks should sum; third must remain muted: \(peak)")
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(value: 20, timescale: 25)).image
        let bounds = CGRect(x: 0, y: 0, width: 640, height: 360)
        let expected = GraphicFrameRenderer().composite(graphics, time: 0.8, size: bounds.size, projectWidth: 640,
            over: CIImage(color: .black).cropped(to: bounds))
        let reference = CIContext().createCGImage(expected, from: bounds)!
        let difference = zip(pixels(image), pixels(reference)).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) }
        precondition(difference / Double(640 * 360 * 4) < 4, "Stacked graphics export differs from preview")
        print("PASS: overlapping audio moves without ripple; lanes, cancel, targeted split, Undo/Redo and save; 12 graphic lanes; real summed-audio + two-graphic export")
    }
}
