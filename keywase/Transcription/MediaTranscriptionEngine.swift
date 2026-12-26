import AVFoundation
import Speech

enum TranscriptionPhase: Equatable, Sendable {
    case preparingLanguage
    case downloadingLanguage
    case preparingAudio
    case transcribing
}

enum MediaTranscriptionError: LocalizedError {
    case serviceUnavailable
    case unsupportedLanguage
    case languageModelUnavailable
    case noAudio
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .serviceUnavailable:
            "On-device transcription is unavailable on this Mac."
        case .unsupportedLanguage:
            "The selected language is not supported for on-device transcription."
        case .languageModelUnavailable:
            "Keywase could not reserve the selected language model. Check available storage and try again."
        case .noAudio:
            "This media file does not contain a readable audio track."
        case .emptyResult:
            "No spoken words were detected in this media."
        }
    }
}

protocol MediaTranscriptionEngine {
    func transcribe(
        url: URL,
        locale: Locale,
        onPhaseChange: @escaping @Sendable (TranscriptionPhase) -> Void
    ) async throws -> (
        locale: Locale,
        segments: [TranscriptSegment],
        words: [TranscriptWord]
    )
}

final class AppleSpeechTranscriptionEngine: MediaTranscriptionEngine {
    func transcribe(
        url: URL,
        locale: Locale,
        onPhaseChange: @escaping @Sendable (TranscriptionPhase) -> Void
    ) async throws -> (
        locale: Locale,
        segments: [TranscriptSegment],
        words: [TranscriptWord]
    ) {
        onPhaseChange(.preparingLanguage)

        if SpeechTranscriber.isAvailable,
           let supportedLocale = await SpeechTranscriber.supportedLocale(
               equivalentTo: locale
           ) {
            return try await transcribeWithSpeechTranscriber(
                url: url,
                locale: supportedLocale,
                onPhaseChange: onPhaseChange
            )
        }

        if let supportedLocale = await DictationTranscriber.supportedLocale(
            equivalentTo: locale
        ) {
            return try await transcribeWithDictationTranscriber(
                url: url,
                locale: supportedLocale,
                onPhaseChange: onPhaseChange
            )
        }

        throw SpeechTranscriber.isAvailable
            ? MediaTranscriptionError.unsupportedLanguage
            : MediaTranscriptionError.serviceUnavailable
    }

    private func transcribeWithSpeechTranscriber(
        url: URL,
        locale: Locale,
        onPhaseChange: @escaping @Sendable (TranscriptionPhase) -> Void
    ) async throws -> (
        locale: Locale,
        segments: [TranscriptSegment],
        words: [TranscriptWord]
    ) {
        let transcriber = SpeechTranscriber(
            locale: locale,
            preset: .timeIndexedTranscriptionWithAlternatives
        )

        try await prepareLanguageAssets(
            for: transcriber,
            locale: locale,
            onPhaseChange: onPhaseChange
        )

        onPhaseChange(.preparingAudio)
        let preparedAudio = try await prepareAudio(from: url)
        defer { preparedAudio.removeTemporaryFileIfNeeded() }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let resultTask = Task {
            try await Self.collectSegments(from: transcriber)
        }

        do {
            onPhaseChange(.transcribing)
            if let lastSample = try await analyzer.analyzeSequence(
                from: preparedAudio.file
            ) {
                try await analyzer.finalizeAndFinish(through: lastSample)
            } else {
                await analyzer.cancelAndFinishNow()
            }

            let result = try await resultTask.value
            guard !result.segments.isEmpty else {
                throw MediaTranscriptionError.emptyResult
            }
            return (locale, result.segments, result.words)
        } catch {
            resultTask.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    private func transcribeWithDictationTranscriber(
        url: URL,
        locale: Locale,
        onPhaseChange: @escaping @Sendable (TranscriptionPhase) -> Void
    ) async throws -> (
        locale: Locale,
        segments: [TranscriptSegment],
        words: [TranscriptWord]
    ) {
        let transcriber = DictationTranscriber(
            locale: locale,
            preset: .timeIndexedLongDictation
        )

        try await prepareLanguageAssets(
            for: transcriber,
            locale: locale,
            onPhaseChange: onPhaseChange
        )

        onPhaseChange(.preparingAudio)
        let preparedAudio = try await prepareAudio(from: url)
        defer { preparedAudio.removeTemporaryFileIfNeeded() }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let resultTask = Task {
            try await Self.collectSegments(from: transcriber)
        }

        do {
            onPhaseChange(.transcribing)
            if let lastSample = try await analyzer.analyzeSequence(
                from: preparedAudio.file
            ) {
                try await analyzer.finalizeAndFinish(through: lastSample)
            } else {
                await analyzer.cancelAndFinishNow()
            }

            let result = try await resultTask.value
            guard !result.segments.isEmpty else {
                throw MediaTranscriptionError.emptyResult
            }
            return (locale, result.segments, result.words)
        } catch {
            resultTask.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }

    private func prepareLanguageAssets<Module: SpeechModule>(
        for module: Module,
        locale: Locale,
        onPhaseChange: @escaping @Sendable (TranscriptionPhase) -> Void
    ) async throws {
        do {
            try await AssetInventory.reserve(locale: locale)
        } catch {
            throw MediaTranscriptionError.languageModelUnavailable
        }
        try Task.checkCancellation()

        let assetStatus = await AssetInventory.status(forModules: [module])
        switch assetStatus {
        case .installed:
            break

        case .unsupported:
            throw MediaTranscriptionError.unsupportedLanguage

        case .supported, .downloading:
            if let installationRequest = try await AssetInventory
                .assetInstallationRequest(supporting: [module]) {
                onPhaseChange(.downloadingLanguage)
                try await installationRequest.downloadAndInstall()
            }

        @unknown default:
            throw MediaTranscriptionError.languageModelUnavailable
        }
        try Task.checkCancellation()
    }

    private static func collectSegments(
        from transcriber: SpeechTranscriber
    ) async throws -> CollectedTranscript {
        var segments: [TranscriptSegment] = []
        var words: [TranscriptWord] = []

        for try await result in transcriber.results {
            try Task.checkCancellation()
            let text = String(result.text.characters)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard containsSpokenContent(text) else { continue }

            let startTime = result.range.start.seconds
            let duration = result.range.duration.seconds
            guard startTime.isFinite, duration.isFinite else { continue }

            segments.append(
                TranscriptSegment(
                    startTime: max(0, startTime),
                    endTime: max(0, startTime + duration),
                    text: text
                )
            )
            words.append(contentsOf: transcriptWords(from: result.text))
        }
        return CollectedTranscript(
            segments: segments.sorted { $0.startTime < $1.startTime },
            words: normalizedWords(words)
        )
    }

    private static func collectSegments(
        from transcriber: DictationTranscriber
    ) async throws -> CollectedTranscript {
        var segments: [TranscriptSegment] = []
        var words: [TranscriptWord] = []

        for try await result in transcriber.results {
            try Task.checkCancellation()
            let text = String(result.text.characters)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard containsSpokenContent(text) else { continue }

            let startTime = result.range.start.seconds
            let duration = result.range.duration.seconds
            guard startTime.isFinite, duration.isFinite else { continue }

            segments.append(
                TranscriptSegment(
                    startTime: max(0, startTime),
                    endTime: max(0, startTime + duration),
                    text: text
                )
            )
            words.append(contentsOf: transcriptWords(from: result.text))
        }
        return CollectedTranscript(
            segments: segments.sorted { $0.startTime < $1.startTime },
            words: normalizedWords(words)
        )
    }

    /// Speech.framework stores precise audio timing on attributed-string runs.
    /// Keep these word-sized units separate from the readable phrase segments:
    /// captions stay clean while edit planning gets safe cut boundaries.
    private static func transcriptWords(
        from text: AttributedString
    ) -> [TranscriptWord] {
        text.runs.compactMap { run in
            guard let audioRange = run.audioTimeRange else { return nil }
            let value = String(text[run.range].characters)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard containsSpokenContent(value) else { return nil }

            let start = audioRange.start.seconds
            let duration = audioRange.duration.seconds
            guard start.isFinite, duration.isFinite, duration > 0 else {
                return nil
            }
            return TranscriptWord(
                startTime: max(0, start),
                endTime: max(0, start + duration),
                text: value
            )
        }
    }

    private static func normalizedWords(
        _ words: [TranscriptWord]
    ) -> [TranscriptWord] {
        let sorted = words.sorted {
            $0.startTime == $1.startTime
                ? $0.endTime < $1.endTime
                : $0.startTime < $1.startTime
        }
        var result: [TranscriptWord] = []
        for word in sorted {
            if let previous = result.last,
               abs(previous.startTime - word.startTime) < 0.000_1,
               abs(previous.endTime - word.endTime) < 0.000_1,
               previous.text == word.text {
                continue
            }
            result.append(word)
        }
        return result
    }

    private static func containsSpokenContent(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.letters.contains(scalar)
                || CharacterSet.decimalDigits.contains(scalar)
        }
    }

    private func prepareAudio(from sourceURL: URL) async throws -> PreparedAudio {
        if let directFile = try? AVAudioFile(forReading: sourceURL) {
            return PreparedAudio(file: directFile, temporaryURL: nil)
        }

        let sourceAsset = AVURLAsset(url: sourceURL)
        let audioTracks = try await sourceAsset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty,
              let exportSession = AVAssetExportSession(
                asset: sourceAsset,
                presetName: AVAssetExportPresetAppleM4A
              ) else {
            throw MediaTranscriptionError.noAudio
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("keywase-transcript-\(UUID().uuidString)")
            .appendingPathExtension("m4a")

        do {
            try await exportSession.export(to: temporaryURL, as: .m4a)
            let audioFile = try AVAudioFile(forReading: temporaryURL)
            return PreparedAudio(
                file: audioFile,
                temporaryURL: temporaryURL
            )
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }
    }
}

private struct CollectedTranscript {
    let segments: [TranscriptSegment]
    let words: [TranscriptWord]
}

private struct PreparedAudio {
    let file: AVAudioFile
    let temporaryURL: URL?

    func removeTemporaryFileIfNeeded() {
        guard let temporaryURL else { return }
        try? FileManager.default.removeItem(at: temporaryURL)
    }
}
