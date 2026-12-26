import Foundation
import Testing
@testable import keywase

@MainActor
struct DeepSeekPlannerTests {
    @Test func wholeSourcePlanSeesBothEndsAndCanProposeSpokenRetakes() async throws {
        let recorded = RequestRecorder()
        let reply = #"{"choices":[{"message":{"content":"{\"summary\":\"Use the complete take\",\"confidence\":0.9,\"cuts\":[{\"start\":200,\"end\":250,\"reason\":\"Earlier abandoned take repeated later\",\"confidence\":0.9}]}"}}]}"#
        let client = DeepSeekEditorAgentClient { request in
            await recorded.store(request.httpBody)
            return (Data(reply.utf8), HTTPURLResponse(
                url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil
            )!)
        }
        let analysis = AIClipAnalysis(clipStart: 0, clipEnd: 829,
            transcriptLocale: "ar", transcript: [
                .init(timelineStart: 1, timelineEnd: 1.4, text: "البداية"),
                .init(timelineStart: 805, timelineEnd: 805.5, text: "النهاية")
            ], usesWordTimings: true, silenceRanges: [], frames: [])
        let draft = try await client.planNarrativeCuts(request: "قص الإعادات",
            analysis: analysis, overview: "A revised explanation follows an abandoned attempt",
            apiKey: "test-key")
        #expect(draft.cuts.count == 1)
        #expect(draft.cuts[0].duration == 50)
        let body = try #require(await recorded.body)
        let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let messages = try #require(payload["messages"] as? [[String: Any]])
        let user = try #require(messages.last?["content"] as? [[String: Any]])
        let evidence = user.compactMap { $0["text"] as? String }.joined(separator: "\n")
        #expect(evidence.contains("1.00-1.40"))
        #expect(evidence.contains("805.00-805.50"))
        #expect(evidence.contains("COMPLETE spoken attempts"))
    }

    @Test func narrativeCutSnapsToSpeechGapsWithoutCuttingWords() {
        let words: [AITranscriptExcerpt] = [
            .init(timelineStart: 0.2, timelineEnd: 0.8, text: "بداية"),
            .init(timelineStart: 1.0, timelineEnd: 1.5, text: "الفكرة"),
            .init(timelineStart: 2.5, timelineEnd: 3.0, text: "خطأ"),
            .init(timelineStart: 3.1, timelineEnd: 3.5, text: "سأعيد"),
            .init(timelineStart: 3.6, timelineEnd: 4.0, text: "الكلام"),
            .init(timelineStart: 5.0, timelineEnd: 5.5, text: "الصحيح")
        ]
        let analysis = AIClipAnalysis(clipStart: 0, clipEnd: 8,
            transcriptLocale: "ar", transcript: words, usesWordTimings: true,
            silenceRanges: [], frames: [])
        let draft = AIEditPlan(summary: "Discard an aborted attempt", confidence: 0.9,
            cuts: [.init(start: 2.4, end: 4.6,
                reason: "Abandoned sentence before the complete take", confidence: 0.9)])
        let checked = AINarrativeCutValidator.validated(draft, analysis: analysis)
        #expect(checked.count == 1)
        #expect(checked[0].start >= 1.5 && checked[0].start <= 2.5)
        #expect(checked[0].end >= 4.0 && checked[0].end <= 5.0)
        #expect(abs(checked[0].start - 2.5) < 0.001 && checked[0].end > 4.0)
    }

    @Test func narrativeCutCanUseWordEdgesWhenSpeechHasNoSilenceGap() {
        let words: [AITranscriptExcerpt] = [
            .init(timelineStart: 10.00, timelineEnd: 10.35, text: "بداية"),
            .init(timelineStart: 10.37, timelineEnd: 10.72, text: "المحاولة"),
            .init(timelineStart: 10.74, timelineEnd: 11.10, text: "الأولى"),
            .init(timelineStart: 40.00, timelineEnd: 40.36, text: "بداية"),
            .init(timelineStart: 40.38, timelineEnd: 40.75, text: "المحاولة"),
            .init(timelineStart: 40.77, timelineEnd: 41.12, text: "الأفضل")
        ]
        let analysis = AIClipAnalysis(clipStart: 0, clipEnd: 60,
            transcriptLocale: "ar", transcript: words, usesWordTimings: true,
            silenceRanges: [], frames: [])
        let plan = AIEditPlan(summary: "Remove the abandoned first take", confidence: 0.9,
            cuts: [.init(start: 10.02, end: 11.08,
                reason: "The first spoken attempt is repeated more clearly later", confidence: 0.9)])

        let checked = AINarrativeCutValidator.validated(plan, analysis: analysis)

        #expect(checked.count == 1)
        #expect(abs(checked[0].start - 10.0) < 0.001)
        #expect(abs(checked[0].end - 11.1) < 0.001)
    }

    @Test func reviewMayRefineAValidCutWithoutDiscardingItsCore() {
        let draft = AIEditPlan.Cut(start: 100, end: 104,
            reason: "First attempt repeated later", confidence: 0.9)
        let reviewed = AIEditPlan.Cut(start: 98.5, end: 105.5,
            reason: "The first attempt is repeated in the later take", confidence: 0.85)

        #expect(AINarrativeCutValidator.isSupportedReview(reviewed, of: draft))
        #expect(!AINarrativeCutValidator.isSupportedReview(
            .init(start: 110, end: 114, reason: "Unrelated passage", confidence: 0.9),
            of: draft
        ))
    }

    @Test func aLongAbandonedTakeIsNotSilentlyDiscardedByAnOldShortCutLimit() {
        let words: [AITranscriptExcerpt] = [
            .init(timelineStart: 9, timelineEnd: 9.5, text: "intro"),
            .init(timelineStart: 10.5, timelineEnd: 11, text: "false"),
            .init(timelineStart: 12, timelineEnd: 12.5, text: "start"),
            .init(timelineStart: 160, timelineEnd: 160.5, text: "repeated"),
            .init(timelineStart: 161.5, timelineEnd: 162, text: "old"),
            .init(timelineStart: 163, timelineEnd: 163.5, text: "take"),
            .init(timelineStart: 165, timelineEnd: 165.5, text: "better")
        ]
        let analysis = AIClipAnalysis(clipStart: 0, clipEnd: 300,
            transcriptLocale: "en", transcript: words, usesWordTimings: true,
            silenceRanges: [], frames: [])
        let plan = AIEditPlan(summary: "Keep the later complete take", confidence: 0.9,
            cuts: [.init(start: 10, end: 164.25,
                reason: "The first attempt is abandoned and repeated later", confidence: 0.85)])
        let checked = AINarrativeCutValidator.validated(plan, analysis: analysis)
        #expect(checked.count == 1)
        #expect(checked[0].duration > 120)
    }

    @Test func aNegatedCutRequestDoesNotAuthorizeEditing() {
        #expect(!AIEditAuthorization.permitsAutomaticApply("لا تقص، بس حلّل المقطع"))
        #expect(!AIEditAuthorization.permitsAutomaticApply("Do not cut this video"))
        #expect(AIEditAuthorization.permitsAutomaticApply("حلل الفيديو الكامل وقص السكتات"))
        #expect(AIEditAuthorization.permitsSourceRoughCut("حلل الفيديو الكامل وقص السكتات"))
        #expect(!AIEditAuthorization.permitsSourceRoughCut("احذف اللور ثيرد"))
    }

    @Test func shortTimelineFragmentDoesNotCountAsWholeSource() {
        let mediaID = UUID()
        let fragment = TimelineClip(mediaID: mediaID, name: "long.mov", icon: "film",
            track: .video, startTime: 30, sourceStartTime: 300,
            duration: 4.32, maximumDuration: 780)
        #expect(abs(AISourceCutMapper.coveredSourceDuration(
            mediaID: mediaID, clips: [fragment]) - 4.32) < 0.0001)
        #expect(AISourceCutMapper.coveredSourceDuration(
            mediaID: mediaID, clips: [fragment]) < 780 * 0.98)
    }

    @Test func sourceCutsMapOnlyToVisibleSourceIntervals() {
        let mediaID = UUID()
        let clips = [
            TimelineClip(mediaID: mediaID, name: "source.mov", icon: "film",
                track: .video, startTime: 12, sourceStartTime: 100,
                duration: 10, maximumDuration: 600),
            TimelineClip(mediaID: mediaID, name: "source.mov", icon: "film",
                track: .video, startTime: 40, sourceStartTime: 300,
                duration: 5, maximumDuration: 600)
        ]
        let cuts = [
            AIEditPlan.Cut(start: 104, end: 106, reason: "pause", confidence: 0.9),
            AIEditPlan.Cut(start: 301, end: 303, reason: "repeat", confidence: 0.9),
            AIEditPlan.Cut(start: 500, end: 502, reason: "not on timeline", confidence: 0.9)
        ]
        let mapped = AISourceCutMapper.timelineCuts(cuts, mediaID: mediaID, clips: clips)
        #expect(mapped.count == 2)
        #expect(mapped[0].start == 16 && mapped[0].end == 18)
        #expect(mapped[1].start == 41 && mapped[1].end == 43)
    }

    @Test func chatAdvertisesWholeSourceCapabilitiesInsteadOfSelectedClipOnly() async throws {
        let recorded = RequestRecorder()
        let reply = #"{"choices":[{"message":{"content":"Ready."}}]}"#
        let client = DeepSeekEditorAgentClient { request in
            await recorded.store(request.httpBody)
            return (Data(reply.utf8), HTTPURLResponse(
                url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil
            )!)
        }
        _ = try await client.respond(messages: [DeepSeekAgentMessage(
            role: "user", content: "حلل الفيديو الكامل")], apiKey: "test-key")
        let body = try #require(await recorded.body)
        let payload = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let tools = try #require(payload["tools"] as? [[String: Any]])
        let names = tools.compactMap { ($0["function"] as? [String: Any])?["name"] as? String }
        #expect(names.contains("inspect_source_media"))
        #expect(names.contains("rough_cut_sources"))
        #expect(!names.contains("analyze_selected_clip"))
    }

    @Test func thirteenMinuteClipIsCoveredWithoutOverlappingWindows() {
        let windows = AIEditWindows.ranges(start: 12.4, duration: 827.84)
        #expect(windows.count == 10)
        #expect(windows.first?.start == 12.4)
        #expect(abs((windows.last?.end ?? 0) - 840.24) < 0.0001)
        for (left, right) in zip(windows, windows.dropFirst()) {
            #expect(abs(left.end - right.start) < 0.0001)
            #expect(left.duration <= 90)
        }
    }

    @Test func boundedPlanDecodesWithAbsoluteTimelineTimes() async throws {
        let recorded = RequestRecorder()
        let reply = #"{"choices":[{"message":{"content":"{\"summary\":\"Tighten the pause\",\"confidence\":0.9,\"cuts\":[{\"start\":632.0,\"end\":633.2,\"reason\":\"long silence\",\"confidence\":0.9}]}"}}]}"#
        let client = DeepSeekEditorAgentClient { request in
            await recorded.store(request.httpBody)
            return (Data(reply.utf8), HTTPURLResponse(
                url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil
            )!)
        }
        let analysis = AIClipAnalysis(
            clipStart: 0, clipEnd: 827.84, transcriptLocale: "ar",
            transcript: [AITranscriptExcerpt(timelineStart: 631, timelineEnd: 631.5, text: "مرحبا")],
            usesWordTimings: true,
            silenceRanges: [SilenceRange(start: 632, end: 633.2)], frames: []
        )
        let plan = try await client.planWindow(request: "قص السكوت",
            conversationContext: "", analysis: analysis,
            start: 630, end: 720, apiKey: "test-key")
        #expect(plan.cuts.count == 1)
        #expect(plan.cuts[0].start == 632)
        let body = await recorded.body
        let bytes = try #require(body)
        let payload = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(payload["model"] as? String == "deepseek-flash")
        #expect(payload["response_format"] != nil)
    }
}

private actor RequestRecorder {
    private(set) var body: Data?
    func store(_ data: Data?) { body = data }
}
