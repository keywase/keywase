import AVFoundation
import Foundation

extension RenderChecks {
    @MainActor static func refinementChecks() throws {
        precondition(EditorTransportPolicy.resume(parked: 2, restored: 2, duration: 10) == 2)
        precondition(EditorTransportPolicy.resume(parked: 3, restored: nil, duration: 10) == 3)
        precondition(EditorTransportPolicy.resume(parked: 10, restored: nil, duration: 10) == 0)
        precondition(EditorTransportPolicy.step(from: 1.003, frames: 1, duration: 10, fps: 25) == 1.04)
        precondition(EditorTransportPolicy.step(from: 0, frames: -1, duration: 10, fps: 25) == 0)
        precondition(EditorTransportPolicy.step(from: 2, frames: -10, duration: 10, fps: 25) == 1.6)
        print("PASS: parked-playhead resume; exact frame stepping and bounds")
        let box = SketchElement(kind: .rectangle,
            points: [SketchPoint(x: 0.1, y: 0.6), SketchPoint(x: 0.65, y: 0.8)])
        let below = SketchElement(kind: .line,
            points: [SketchPoint(x: 0.13, y: 0.84), SketchPoint(x: 0.55, y: 0.84)])
        var above = below
        above.points = [SketchPoint(x: 0.13, y: 0.56), SketchPoint(x: 0.55, y: 0.56)]
        let intent = SketchLayoutIntent.interpret([box, below])!
        precondition(intent.sourceIDs.count == 2 && intent.summary.contains("below"))
        precondition(SketchLayoutIntent.interpret([box, box]) == nil, "Ambiguous layout silently guessed")
        precondition(SketchLayoutIntent.interpret([below]) == nil, "Line-only drawing faked into template")
        for style in LowerThirdStyle.allCases {
            let a = LowerThirdBuilder.build(style: style, source: [box, below], title: "Name", subtitle: "Role", start: 0, duration: 5)
            let b = LowerThirdBuilder.build(style: style, source: [box, above], title: "Name", subtitle: "Role", start: 0, duration: 5)
            let ruleA = a.first { $0.name == "Sketch-derived rule" }!
            let ruleB = b.first { $0.name == "Sketch-derived rule" }!
            precondition(abs(ruleA.bounds.minY - 0.84) < 0.00001 && abs(ruleB.bounds.minY - 0.56) < 0.00001)
            precondition(abs(ruleA.bounds.width - below.bounds.width) < 0.00001)
            let layout = SketchBounds(points: a.filter { $0.name != "Sketch-derived rule" }.flatMap(\.points))
            precondition(layout.width >= box.bounds.width * 0.85 && layout.width <= box.bounds.width + 0.00001)
            let title = a.first { $0.role == "title" }!
            precondition(SketchMotionEvaluator.state(for: title, at: 2).opacity == 1)
            precondition(SketchMotionEvaluator.state(for: title, at: 4.84).opacity < 0.5)
            precondition(SketchMotionEvaluator.state(for: title, at: 5).opacity == 0)
        }
        let sketch = SketchController(document: SketchDocument(elements: [box, below]))
        let history = EditorHistory(); sketch.connectHistory(history)
        sketch.createLowerThird(style: .editorial, title: "عربي", subtitle: "Subtitle", time: 0, canvasWidth: 3840)
        let full = sketch.document
        precondition(full.elements.allSatisfy { $0.id != box.id && $0.id != below.id })
        history.undo(); precondition(sketch.document.elements == [box, below])
        history.redo(); precondition(sketch.document == full)
        sketch.select(full.elements.first { $0.role == "title" }!.id)
        sketch.splitSelectedGraphic(at: 2)
        let originalTitle = full.elements.first { $0.role == "title" }!
        let head = sketch.document.elements.first { $0.id == originalTitle.id }!
        precondition(SketchMotionEvaluator.state(for: head, at: 1.96) == SketchMotionEvaluator.state(for: originalTitle, at: 1.96))
        let tail = sketch.selectedGraphicMembers.first { $0.role == "title" }!
        precondition(SketchMotionEvaluator.state(for: tail, at: 4.8) == SketchMotionEvaluator.state(for: originalTitle, at: 4.8))
        let encoded = try JSONEncoder().encode(sketch.document)
        let decoded = try JSONDecoder().decode(SketchDocument.self, from: encoded)
        precondition(decoded == sketch.document)

        var detector = SilenceDetector(settings: SilenceSettings())
        for i in 0..<300 {
            let quiet = (100..<200).contains(i)
            detector.consume(start: Double(i) / 100, end: Double(i + 1) / 100,
                rms: quiet ? 0 : 0.1, peak: quiet ? 0 : 0.2)
        }
        detector.finish()
        precondition(detector.ranges.count == 1)
        precondition(abs(detector.ranges[0].start - 1.14) < 0.00001 && abs(detector.ranges[0].end - 1.86) < 0.00001)
        var transients = SilenceDetector(settings: SilenceSettings())
        for i in 0..<100 {
            transients.consume(start: Double(i) / 100, end: Double(i + 1) / 100, rms: 0.001,
                peak: i % 20 == 0 ? 0.1 : 0)
        }
        transients.finish(); precondition(transients.ranges.isEmpty, "Transient protection failed")
        let clip = TimelineClip(mediaID: UUID(), name: "Dialogue", icon: "film", track: .video,
            startTime: 0, sourceStartTime: 10, duration: 5, maximumDuration: 20)
        var audio = TimelineClip(mediaID: UUID(), name: "Music", icon: "waveform", track: .audio,
            startTime: 0, sourceStartTime: 3, duration: 5, maximumDuration: 20)
        audio.audio = ClipAudio(gainDB: -6)
        let timeline = TimelineProjectState(clips: [clip, audio], selectedClipID: clip.id, playheadTime: 3)
        let cut = [SilenceRange(start: 1, end: 2)]
        let result = TimelineRangeRemoval.apply(cut, timeline: timeline, graphics: full)
        precondition(result.timeline.clips.count == 4 && result.timeline.playheadTime == 2)
        precondition(result.appliedCutCount == 1 && result.durationBefore == 5
            && result.durationAfter == 4 && result.removedDuration == 1,
            "Ripple removal must reduce the real project duration")
        let video = result.timeline.clips.filter { $0.track == .video }
        precondition(video[0].sourceStartTime == 10 && video[0].duration == 1)
        precondition(video[1].sourceStartTime == 12 && video[1].startTime == 1 && video[1].duration == 3)
        precondition(result.timeline.clips.filter { $0.track == .audio }.allSatisfy { $0.audio?.gainDB == -6 })
        let sourceFragment = TimelineClip(mediaID: clip.mediaID, name: "Long source", icon: "film",
            track: .video, startTime: 30, sourceStartTime: 300,
            duration: 4.32, maximumDuration: 780)
        precondition(abs(AISourceCutMapper.coveredSourceDuration(
            mediaID: clip.mediaID, clips: [sourceFragment]) - 4.32) < 0.0001,
            "A short timeline fragment was mistaken for full-source coverage")
        let mappedSourceCuts = AISourceCutMapper.timelineCuts([
            .init(start: 301, end: 303, reason: "pause", confidence: 0.9),
            .init(start: 500, end: 502, reason: "outside fragment", confidence: 0.9)
        ], mediaID: clip.mediaID, clips: [sourceFragment])
        precondition(mappedSourceCuts.count == 1
            && mappedSourceCuts[0].start == 31 && mappedSourceCuts[0].end == 33,
            "Source cut coordinates were not mapped to the visible timeline fragment")
        precondition(!AIEditAuthorization.permitsAutomaticApply("لا تقص، بس حلل"),
            "A negated cut request authorized editing")
        precondition(!AIEditAuthorization.permitsSourceRoughCut("احذف اللور ثيرد"),
            "A lower-third deletion was misrouted to video rough cut")
        let narrativeAnalysis = AIClipAnalysis(clipStart: 0, clipEnd: 8,
            transcriptLocale: "ar", transcript: [
                .init(timelineStart: 0.2, timelineEnd: 0.8, text: "مقدمة"),
                .init(timelineStart: 1.0, timelineEnd: 1.5, text: "جيدة"),
                .init(timelineStart: 2.5, timelineEnd: 3.0, text: "خطأ"),
                .init(timelineStart: 3.1, timelineEnd: 3.5, text: "إعادة"),
                .init(timelineStart: 3.6, timelineEnd: 4.0, text: "كلام"),
                .init(timelineStart: 5.0, timelineEnd: 5.5, text: "نسخة")
            ], usesWordTimings: true, silenceRanges: [], frames: [])
        let narrative = AINarrativeCutValidator.validated(
            AIEditPlan(summary: "retake", confidence: 0.9, cuts: [
                .init(start: 2.4, end: 4.6,
                    reason: "Remove abandoned wording before the good take", confidence: 0.9)
            ]), analysis: narrativeAnalysis)
        precondition(narrative.count == 1 && narrative[0].start < 2.5
            && narrative[0].end > 4.0,
            "A full-take removal did not snap to speech-safe boundaries")
        precondition(result.graphics.timelineGraphics.count == 2)
        precondition(Set(result.graphics.elements.map(\.id)).count == result.graphics.elements.count)
        let multipleCuts = TimelineRangeRemoval.apply([
            SilenceRange(start: 1, end: 2),
            SilenceRange(start: 3, end: 4)
        ], timeline: timeline, graphics: full)
        precondition(multipleCuts.appliedCutCount == 2
            && multipleCuts.durationAfter == 3
            && multipleCuts.removedDuration == 2,
            "Multiple silence cuts must close every removed interval")

        let unsafePlan = AIEditPlan(summary: "  Tighten pacing  ", confidence: 1.4, cuts: [
            .init(start: -4, end: 0.01, reason: "Too short", confidence: 0.9),
            .init(start: 0.83, end: 1.96, reason: "Pause", confidence: 1.2),
            .init(start: 1.5, end: 2.4, reason: "Overlaps", confidence: 0.7),
            .init(start: 4.2, end: 8, reason: "Past clip", confidence: -0.2)
        ])
        let safePlan = AIEditPlanValidator.validated(unsafePlan, for: clip)
        precondition(safePlan.summary == "Tighten pacing" && safePlan.confidence == 1)
        precondition(safePlan.cuts.count == 2, "Invalid or overlapping AI cuts were accepted")
        precondition(safePlan.cuts[0].start == 0.84 && safePlan.cuts[0].end == 1.96)
        precondition(safePlan.cuts[0].confidence == 1)
        precondition(safePlan.cuts[1].start == 4.2 && safePlan.cuts[1].end == 5)
        let eraseEverything = AIEditPlan(summary: "Bad", confidence: 1, cuts: [
            .init(start: 0, end: 5, reason: "Delete all", confidence: 1)
        ])
        precondition(AIEditPlanValidator.validated(eraseEverything, for: clip).cuts.isEmpty,
            "AI was allowed to erase the entire analyzed clip")
        let wordTimed = AIClipAnalysis(
            clipStart: 0, clipEnd: 5, transcriptLocale: "ar",
            transcript: [AITranscriptExcerpt(timelineStart: 1, timelineEnd: 1.32, text: "أمم")],
            usesWordTimings: true, silenceRanges: [], frames: []
        )
        let cleanFiller = AIEditPlan(summary: "Remove filler", confidence: 0.9, cuts: [
            .init(start: 1, end: 1.31, reason: "Isolated filler", confidence: 0.9)
        ])
        let cleanPlan = AIEditPlanValidator.validated(cleanFiller, for: clip, analysis: wordTimed)
        precondition(cleanPlan.cuts.count == 1 && cleanPlan.cuts[0].end == 1.32,
            "Word boundary rounding discarded a clean filler cut")
        let damagedWord = AIEditPlan(summary: "Bad cut", confidence: 0.9, cuts: [
            .init(start: 1.12, end: 1.32, reason: "Truncates filler", confidence: 0.9)
        ])
        precondition(AIEditPlanValidator.validated(damagedWord, for: clip, analysis: wordTimed).cuts.isEmpty,
            "AI cut crossed a spoken word")
        precondition(AIEditAuthorization.permitsAutomaticApply("حلل المقطع وقص التكرار"))
        precondition(!AIEditAuthorization.permitsAutomaticApply("ليش قصيت الكلام هنا؟"))
        precondition(!AIEditAuthorization.permitsAutomaticApply("حلل المقطع واقترح قصات"))
        precondition(AIEditAuthorization.isApprovalOfExistingProposal("نفذها"))
        precondition(!AIEditAuthorization.isApprovalOfExistingProposal("قص السكوت في المقطع"))
        let multiController = EditorTimelineController(initialState: timeline)
        multiController.selectClips([clip.id, audio.id])
        precondition(multiController.selectedClipCount == 2)
        multiController.deleteSelectedClip()
        precondition(multiController.clips.isEmpty, "Multi-selection delete missed a clip")
        multiController.undo()
        precondition(multiController.clips.count == 2, "Multi-selection undo did not restore both clips")
        let controller = EditorTimelineController(initialState: timeline)
        let graphicController = SketchController(document: full)
        let undo = EditorHistory()
        controller.restore(result.timeline); graphicController.restore(result.graphics)
        undo.record(undo: { controller.restore(timeline); graphicController.restore(full) },
            redo: { controller.restore(result.timeline); graphicController.restore(result.graphics) })
        undo.undo(); precondition(controller.projectSnapshot == timeline && graphicController.document == full)
        undo.redo(); precondition(controller.projectSnapshot == result.timeline && graphicController.document == result.graphics)
        print("PASS: sketch-derived proportions/rules; ambiguous-input protection; entrance/exit; split continuity; silence padding/peaks; synchronized ripple + one Undo; guarded AI plans")
    }

    static func silenceChecks(at output: URL) async throws {
        let url = output.appendingPathComponent("silence-stereo.caf")
        func writeFixture() throws {
            let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 144_000)!
            buffer.frameLength = 144_000
            for i in 0..<144_000 {
                let value: Float = (48_000..<96_000).contains(i) ? 0 : 0.3 * sin(Float(i) * 2 * .pi * 440 / 48_000)
                buffer.floatChannelData![0][i] = value
                buffer.floatChannelData![1][i] = -value // must NOT cancel through mono downmix
            }
            try file.write(from: buffer)
        }
        try writeFixture()
        let clip = TimelineClip(mediaID: UUID(), name: "Audio", icon: "waveform", track: .audio,
            startTime: 4, sourceStartTime: 0.24, duration: 2.52, maximumDuration: 3)
        let ranges = try await SilenceAnalyzer.analyze(url: url, clip: clip, settings: SilenceSettings()) { _ in }
        precondition(ranges.count == 1, "Stereo energy mistaken for silence: \(ranges)")
        precondition(ranges[0].start >= 4.9 && ranges[0].start < 4.97 && ranges[0].end <= 5.62 && ranges[0].end > 5.55,
            "Source offsets or padding wrong: \(ranges)")
        precondition(abs(ranges[0].start * 25 - (ranges[0].start * 25).rounded()) < 0.00001)
        let cancelled = Task { try await SilenceAnalyzer.analyze(url: url, clip: clip, settings: SilenceSettings()) { _ in } }
        cancelled.cancel()
        do { _ = try await cancelled.value; preconditionFailure("Cancelled analysis produced cuts") } catch is CancellationError {} catch { throw error }
        print("PASS: real AVAssetReader stereo decoding, trimmed source mapping, inward frame alignment, cancellation")
    }
}
