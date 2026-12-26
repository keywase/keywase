import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Converts a local clip into the smallest useful multimodal brief. The source
/// movie and audio never leave the Mac: only transcript text, timestamps,
/// detected quiet ranges, and compressed representative frames are returned.
enum AIClipAnalyzer {
    static func analyze(
        url: URL,
        clip: TimelineClip,
        transcript: MediaTranscript?,
        maximumFrames: Int = 10
    ) async throws -> AIClipAnalysis {
        guard clip.track == .video else { throw AIPlanningError.unsupportedMedia }

        let transcriptLocale = transcript?.localeIdentifier ?? "unavailable"
        let timedText: [(start: TimeInterval, end: TimeInterval, text: String)] =
            transcript?.words.isEmpty == false
                ? (transcript?.words ?? []).map { ($0.startTime, $0.endTime, $0.text) }
                : (transcript?.segments ?? []).map { ($0.startTime, $0.endTime, $0.text) }
        let excerpts = timedText.compactMap { unit -> AITranscriptExcerpt? in
            let sourceStart = max(unit.start, clip.sourceStartTime)
            let sourceEnd = min(unit.end, clip.sourceStartTime + clip.duration)
            guard sourceEnd > sourceStart else { return nil }
            return AITranscriptExcerpt(
                timelineStart: clip.startTime + sourceStart - clip.sourceStartTime,
                timelineEnd: clip.startTime + sourceEnd - clip.sourceStartTime,
                text: unit.text
            )
        }
        async let frames = visualFrames(
            url: url, clip: clip,
            timelineStart: clip.startTime,
            timelineEnd: clip.startTime + clip.duration,
            maximumCount: maximumFrames,
            secondsPerFrame: 8
        )
        async let silences = quietRanges(url: url, clip: clip)
        let (resolvedFrames, resolvedSilences) = try await (frames, silences)
        guard !excerpts.isEmpty || !resolvedSilences.isEmpty else {
            throw AIPlanningError.noTranscript
        }

        return AIClipAnalysis(
            clipStart: clip.startTime,
            clipEnd: clip.startTime + clip.duration,
            transcriptLocale: transcriptLocale,
            transcript: excerpts,
            usesWordTimings: transcript?.words.isEmpty == false,
            silenceRanges: resolvedSilences,
            frames: resolvedFrames
        )
    }

    /// The agent can request a closer visual review of a specific candidate
    /// cut without resending the whole source or redoing transcription.
    static func reviewFrames(
        url: URL,
        clip: TimelineClip,
        timelineStart: TimeInterval,
        timelineEnd: TimeInterval
    ) async throws -> [AIVisualFrame] {
        guard timelineStart.isFinite, timelineEnd.isFinite,
              timelineStart >= clip.startTime,
              timelineEnd <= clip.startTime + clip.duration,
              timelineEnd > timelineStart,
              timelineEnd - timelineStart <= 30 else {
            throw AIPlanningError.rejectedRequest(
                "Choose a review range within the selected clip, up to 30 seconds."
            )
        }
        return try await visualFrames(
            url: url, clip: clip,
            timelineStart: timelineStart,
            timelineEnd: timelineEnd,
            maximumCount: 6,
            secondsPerFrame: 0.8
        )
    }

    private static func quietRanges(url: URL, clip: TimelineClip) async -> [SilenceRange] {
        (try? await SilenceAnalyzer.analyze(
            url: url,
            clip: clip,
            settings: SilenceSettings()
        ) { _ in }) ?? []
    }

    private static func visualFrames(
        url: URL,
        clip: TimelineClip,
        timelineStart: TimeInterval,
        timelineEnd: TimeInterval,
        maximumCount: Int,
        secondsPerFrame: TimeInterval
    ) async throws -> [AIVisualFrame] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let asset = AVURLAsset(url: url)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else { throw AIPlanningError.unsupportedMedia }

        let intervalDuration = timelineEnd - timelineStart
        let count = max(2, min(maximumCount, Int(ceil(intervalDuration / secondsPerFrame))))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 768, height: 432)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.12, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.12, preferredTimescale: 600)

        var frames: [AIVisualFrame] = []
        frames.reserveCapacity(count)
        for index in 0..<count {
            try Task.checkCancellation()
            let fraction = count == 1 ? 0.5 : Double(index) / Double(count - 1)
            let timelineTime = timelineStart
                + max(0, intervalDuration - TimelineTime.frameDuration) * fraction
            let sourceTime = clip.sourceStartTime + timelineTime - clip.startTime
            do {
                let result = try await generator.image(
                    at: CMTime(seconds: sourceTime, preferredTimescale: 600)
                )
                guard let jpeg = jpegData(from: result.image) else { continue }
                frames.append(AIVisualFrame(
                    timelineTime: clip.startTime + sourceTime - clip.sourceStartTime,
                    jpegData: jpeg
                ))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }
        }
        return frames
    }

    private static func jpegData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { return nil }
        CGImageDestinationAddImage(
            destination,
            image,
            [kCGImageDestinationLossyCompressionQuality: 0.68] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
