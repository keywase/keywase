import Combine
import Foundation

@MainActor
final class TranscriptController: ObservableObject {
    enum State: Equatable {
        case idle
        case working(mediaID: MediaAsset.ID, phase: TranscriptionPhase)
        case failed(mediaID: MediaAsset.ID, message: String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var transcripts: [MediaAsset.ID: MediaTranscript] = [:]
    private var cachedRequestLanguage: [MediaAsset.ID: TranscriptLanguage] = [:]

    private let engine: any MediaTranscriptionEngine
    private var transcriptionTask: Task<Void, Never>?
    private var activeRequestID: UUID?

    init(engine: (any MediaTranscriptionEngine)? = nil) {
        self.engine = engine ?? MultilingualTranscriptionEngine()
    }

    deinit {
        transcriptionTask?.cancel()
    }

    func transcript(for mediaID: MediaAsset.ID?) -> MediaTranscript? {
        guard let mediaID else { return nil }
        return transcripts[mediaID]
    }

    func transcribe(_ media: MediaAsset, language: TranscriptLanguage) {
        cancel()
        let mediaID = media.id
        let requestID = UUID()
        activeRequestID = requestID
        transcripts.removeValue(forKey: mediaID)
        cachedRequestLanguage.removeValue(forKey: mediaID)
        state = .working(mediaID: mediaID, phase: .preparingLanguage)

        transcriptionTask = Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.performTranscription(
                    media,
                    language: language,
                    requestID: requestID
                )
            } catch {
                // performTranscription publishes the user-facing state.
            }
        }
    }

    /// Used by AI planning and future searchable-edit workflows. A cached
    /// result returns immediately; otherwise callers await the same local
    /// transcription path used by the Captions panel.
    func transcriptForAnalysis(
        _ media: MediaAsset,
        language: TranscriptLanguage = .automatic,
        forceRefresh: Bool = false
    ) async throws -> MediaTranscript {
        if !forceRefresh,
           let transcript = transcripts[media.id],
           cachedRequestLanguage[media.id] == language {
            let cachedLanguage = transcript.localeIdentifier
                .split(whereSeparator: { $0 == "_" || $0 == "-" })
                .first.map(String.init)?.lowercased()
            let requestedLanguage: String? = switch language {
            case .automatic: nil
            case .arabic: "ar"
            case .english: "en"
            }
            if requestedLanguage == nil || requestedLanguage == cachedLanguage {
                return transcript
            }
        }

        cancel()
        let requestID = UUID()
        activeRequestID = requestID
        state = .working(mediaID: media.id, phase: .preparingLanguage)
        return try await performTranscription(
            media,
            language: language,
            requestID: requestID
        )
    }

    private func performTranscription(
        _ media: MediaAsset,
        language: TranscriptLanguage,
        requestID: UUID
    ) async throws -> MediaTranscript {
        let mediaID = media.id
        do {
            let result = try await engine.transcribe(
                url: media.url,
                locale: language.locale
            ) { [weak self] phase in
                Task { @MainActor [weak self] in
                    guard let self,
                          self.activeRequestID == requestID else { return }
                    self.state = .working(mediaID: mediaID, phase: phase)
                }
            }
            try Task.checkCancellation()
            guard activeRequestID == requestID else { throw CancellationError() }

            let transcript = MediaTranscript(
                mediaID: mediaID,
                localeIdentifier: result.locale.identifier,
                segments: result.segments,
                words: result.words,
                createdAt: Date()
            )
            transcripts[mediaID] = transcript
            cachedRequestLanguage[mediaID] = language
            state = .idle
            transcriptionTask = nil
            activeRequestID = nil
            return transcript
        } catch is CancellationError {
            if activeRequestID == requestID {
                state = .idle
                transcriptionTask = nil
                activeRequestID = nil
            }
            throw CancellationError()
        } catch {
            guard activeRequestID == requestID else { throw CancellationError() }
            state = .failed(mediaID: mediaID, message: error.localizedDescription)
            transcriptionTask = nil
            activeRequestID = nil
            throw error
        }
    }

    func cancel() {
        transcriptionTask?.cancel()
        transcriptionTask = nil
        activeRequestID = nil
        state = .idle
    }

    func clearFailure(for mediaID: MediaAsset.ID) {
        guard case .failed(let failedMediaID, _) = state,
              failedMediaID == mediaID else {
            return
        }
        state = .idle
    }
}
