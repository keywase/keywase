import Foundation
import Testing
@testable import keywase

@MainActor
struct TranscriptControllerTests {
    @Test func awaitedTranscriptionIsCachedOnlyForMatchingLanguage() async throws {
        let media = MediaAsset(url: URL(fileURLWithPath: "/tmp/keywase-transcript-fixture.mov"))
        let engine = StubTranscriptionEngine()
        let controller = TranscriptController(engine: engine)

        let first = try await controller.transcriptForAnalysis(media, language: .arabic)
        let cached = try await controller.transcriptForAnalysis(media, language: .arabic)
        let second = try await controller.transcriptForAnalysis(media, language: .english)

        #expect(first == cached)
        #expect(first.localeIdentifier == "ar")
        #expect(second.localeIdentifier == "en")
        #expect(first.segments.map(\.text) == ["مرحبا", "بالعالم"])
        #expect(first.words.map(\.text) == ["مرحبا", "بالعالم"])
        #expect(engine.callCount == 2)
        #expect(controller.state == .idle)
    }

    @Test func automaticAnalysisDoesNotReuseAnEnglishOnlyTranscript() async throws {
        let media = MediaAsset(url: URL(fileURLWithPath: "/tmp/keywase-transcript-fixture.mov"))
        let engine = StubTranscriptionEngine()
        let controller = TranscriptController(engine: engine)
        _ = try await controller.transcriptForAnalysis(media, language: .english)
        _ = try await controller.transcriptForAnalysis(media, language: .automatic)
        #expect(engine.callCount == 2)
    }

    @Test func forcedAnalysisRefreshDoesNotReuseCachedTranscript() async throws {
        let media = MediaAsset(url: URL(fileURLWithPath: "/tmp/keywase-transcript-fixture.mov"))
        let engine = StubTranscriptionEngine()
        let controller = TranscriptController(engine: engine)
        let cached = try await controller.transcriptForAnalysis(media, language: .automatic)

        let refreshed = try await controller.transcriptForAnalysis(
            media, language: .automatic, forceRefresh: true
        )

        #expect(engine.callCount == 2)
        #expect(refreshed != cached)
    }
}

private final class StubTranscriptionEngine: MediaTranscriptionEngine {
    private(set) var callCount = 0

    func transcribe(
        url: URL,
        locale: Locale,
        onPhaseChange: @escaping @Sendable (TranscriptionPhase) -> Void
    ) async throws -> (
        locale: Locale,
        segments: [TranscriptSegment],
        words: [TranscriptWord]
    ) {
        callCount += 1
        onPhaseChange(.preparingAudio)
        onPhaseChange(.transcribing)
        return (
            locale,
            [
                TranscriptSegment(startTime: 0, endTime: 0.8, text: "مرحبا"),
                TranscriptSegment(startTime: 0.9, endTime: 1.6, text: "بالعالم")
            ],
            [
                TranscriptWord(startTime: 0, endTime: 0.8, text: "مرحبا"),
                TranscriptWord(startTime: 0.9, endTime: 1.6, text: "بالعالم")
            ]
        )
    }
}
