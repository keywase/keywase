import AVFoundation
import Foundation
import WhisperKit

/// Apple's on-device SpeechTranscriber is still useful for supported English
/// locales. Arabic and automatic detection use a multilingual local model;
/// silently sending Arabic speech to an English recognizer corrupts edit plans.
final class MultilingualTranscriptionEngine: MediaTranscriptionEngine {
    private let apple = AppleSpeechTranscriptionEngine()
    private let multilingual = WhisperTranscriptionEngine()

    func transcribe(
        url: URL,
        locale: Locale,
        onPhaseChange: @escaping @Sendable (TranscriptionPhase) -> Void
    ) async throws -> (
        locale: Locale,
        segments: [TranscriptSegment],
        words: [TranscriptWord]
    ) {
        let language = locale.language.languageCode?.identifier.lowercased()
        if language == "en" {
            do {
                return try await apple.transcribe(
                    url: url, locale: locale, onPhaseChange: onPhaseChange
                )
            } catch let error as MediaTranscriptionError {
                switch error {
                case .unsupportedLanguage, .serviceUnavailable, .languageModelUnavailable:
                    break
                case .noAudio, .emptyResult:
                    throw error
                }
            }
        }
        return try await multilingual.transcribe(
            url: url, locale: locale, onPhaseChange: onPhaseChange
        )
    }
}

/// WhisperKit runs locally after a one-time multilingual model download.
/// The original video never leaves the Mac for transcription. Model files
/// belong to the app container, so this dependency remains replaceable.
actor WhisperTranscriptionEngine: MediaTranscriptionEngine {
    private var cachedModel: WhisperKit?

    func transcribe(
        url: URL,
        locale: Locale,
        onPhaseChange: @escaping @Sendable (TranscriptionPhase) -> Void
    ) async throws -> (
        locale: Locale,
        segments: [TranscriptSegment],
        words: [TranscriptWord]
    ) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let modelDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0].appendingPathComponent("Keywase/Models/WhisperKit", isDirectory: true)
        try FileManager.default.createDirectory(
            at: modelDirectory, withIntermediateDirectories: true
        )
        let model: WhisperKit
        if let cachedModel {
            model = cachedModel
        } else {
            onPhaseChange(.downloadingLanguage)
            do {
                model = try await WhisperKit(WhisperKitConfig(
                    model: "large-v3-v20240930_626MB",
                    downloadBase: modelDirectory,
                    verbose: false,
                    load: true
                ))
                cachedModel = model
            } catch {
                throw WhisperTranscriptionError.modelUnavailable(error.localizedDescription)
            }
        }
        try Task.checkCancellation()

        onPhaseChange(.preparingAudio)
        let audioURL = try await prepareAudio(from: url)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        try Task.checkCancellation()

        onPhaseChange(.transcribing)
        let requestedLanguage = locale.language.languageCode?.identifier.lowercased()
        let options = DecodingOptions(
            language: requestedLanguage == "und" ? nil : requestedLanguage,
            wordTimestamps: true,
            chunkingStrategy: .vad
        )
        let results = try await model.transcribe(
            audioPath: audioURL.path,
            audioInputOptions: AudioInputOptions(audioLoadingMode: .incremental),
            decodeOptions: options
        )
        try Task.checkCancellation()
        let sourceDuration = try await AVURLAsset(url: url).load(.duration).seconds
        guard sourceDuration.isFinite, sourceDuration > 0 else {
            throw MediaTranscriptionError.emptyResult
        }
        let segments = results.flatMap(\.segments).compactMap { segment -> TranscriptSegment? in
            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, segment.start >= 0,
                  Double(segment.start) < sourceDuration,
                  segment.end > segment.start else { return nil }
            return TranscriptSegment(startTime: Double(segment.start),
                endTime: min(Double(segment.end), sourceDuration), text: text)
        }.sorted { $0.startTime < $1.startTime }
        let words = results.flatMap(\.allWords).compactMap { word -> TranscriptWord? in
            let text = word.word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, word.start >= 0,
                  Double(word.start) < sourceDuration,
                  word.end > word.start else { return nil }
            return TranscriptWord(startTime: Double(word.start),
                endTime: min(Double(word.end), sourceDuration), text: text)
        }.sorted { $0.startTime < $1.startTime }
        guard !segments.isEmpty else { throw MediaTranscriptionError.emptyResult }
        let detectedLanguage = results.first?.language ?? locale.identifier
        return (Locale(identifier: detectedLanguage), segments, words)
    }

    /// AVAudioFile cannot reliably seek some camera AAC files (it raises an
    /// Objective-C exception). Decode the source with AVAssetReader to a small
    /// 16 kHz mono PCM WAV instead; WhisperKit can seek it safely.
    private func prepareAudio(from sourceURL: URL) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw MediaTranscriptionError.noAudio
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("keywase-whisper-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        do {
            FileManager.default.createFile(atPath: temporaryURL.path, contents: nil)
            let file = try FileHandle(forWritingTo: temporaryURL)
            defer { try? file.close() }
            try file.write(contentsOf: Self.wavHeader(dataBytes: 0))
            guard reader.startReading() else {
                throw reader.error ?? MediaTranscriptionError.noAudio
            }
            var byteCount: UInt64 = 0
            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
                let length = CMBlockBufferGetDataLength(block)
                guard length > 0 else { continue }
                var pcm = Data(count: length)
                let status = pcm.withUnsafeMutableBytes { bytes in
                    CMBlockBufferCopyDataBytes(block, atOffset: 0,
                        dataLength: length, destination: bytes.baseAddress!)
                }
                guard status == noErr else { throw WhisperTranscriptionError.audioDecodeFailed }
                try file.write(contentsOf: pcm)
                byteCount += UInt64(length)
                guard byteCount <= UInt32.max - 36 else {
                    throw WhisperTranscriptionError.audioDecodeFailed
                }
            }
            guard reader.status == .completed, byteCount > 0 else {
                throw reader.error ?? WhisperTranscriptionError.audioDecodeFailed
            }
            try file.seek(toOffset: 0)
            try file.write(contentsOf: Self.wavHeader(dataBytes: UInt32(byteCount)))
            return temporaryURL
        } catch {
            reader.cancelReading()
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }
    }

    nonisolated private static func wavHeader(dataBytes: UInt32) -> Data {
        var data = Data()
        func label(_ value: String) { data.append(contentsOf: value.utf8) }
        func word(_ value: UInt16) {
            data.append(UInt8(truncatingIfNeeded: value))
            data.append(UInt8(truncatingIfNeeded: value >> 8))
        }
        func doubleWord(_ value: UInt32) {
            for shift in stride(from: 0, through: 24, by: 8) {
                data.append(UInt8(truncatingIfNeeded: value >> shift))
            }
        }
        label("RIFF"); doubleWord(36 + dataBytes); label("WAVE")
        label("fmt "); doubleWord(16); word(1); word(1)
        doubleWord(16_000); doubleWord(32_000); word(2); word(16)
        label("data"); doubleWord(dataBytes)
        return data
    }
}

enum WhisperTranscriptionError: LocalizedError {
    case modelUnavailable(String)
    case audioDecodeFailed

    var errorDescription: String? {
        switch self {
        case .modelUnavailable(let detail):
            "The local multilingual speech model could not be loaded. "
                + "Connect once to download it, then retry. \(detail)"
        case .audioDecodeFailed:
            "The video's audio could not be decoded safely for transcription."
        }
    }
}
