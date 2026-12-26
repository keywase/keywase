import AVFoundation
import Foundation

nonisolated struct SilenceSettings: Equatable, Sendable {
    var thresholdDB: Double = -42
    var minimumSilence: Double = 0.5
    var padding: Double = 0.14
}

nonisolated struct SilenceRange: Identifiable, Equatable, Sendable {
    var start: Double
    var end: Double
    var id: Double { start }
    var duration: Double { end - start }
}

/// Streaming envelope detector; memory is independent of source duration.
/// RMS plus a peak guard protects consonants/transients. This is NOT speech recognition.
nonisolated struct SilenceDetector {
    let settings: SilenceSettings
    private var quietStart: Double?
    private var quietEnd: Double = 0
    private(set) var ranges: [SilenceRange] = []

    init(settings: SilenceSettings) { self.settings = settings }

    mutating func consume(start: Double, end: Double, rms: Double, peak: Double) {
        guard start.isFinite, end.isFinite, end > start, rms.isFinite, peak.isFinite else {
            finish(); return
        }
        let threshold = pow(10, settings.thresholdDB / 20)
        let quiet = rms <= threshold && peak <= threshold * pow(10, 6 / 20)
        if quietStart != nil, start > quietEnd + 0.002 { finish() }
        if quiet {
            if quietStart == nil { quietStart = start }
            quietEnd = end
        } else { finish() }
    }

    mutating func finish() {
        if let start = quietStart, quietEnd - start >= settings.minimumSilence {
            let a = start + settings.padding, b = quietEnd - settings.padding
            if b > a { ranges.append(SilenceRange(start: a, end: b)) }
        }
        quietStart = nil
    }
}

nonisolated enum SilenceAnalysisError: LocalizedError {
    case noAudio, multipleTracks, unreadable, empty
    var errorDescription: String? {
        switch self {
        case .noAudio: "This media has no audio track to analyze."
        case .multipleTracks: "This file has multiple audio tracks. Choose a single-track dialogue source before silence analysis."
        case .unreadable: "The audio could not be decoded safely. No cuts were applied."
        case .empty: "No audio samples were read in this clip range. No cuts were applied."
        }
    }
}

/// Replaceable AVFoundation adapter; decoding runs off the main actor.
nonisolated enum SilenceAnalyzer {
    static func analyze(url: URL, clip: TimelineClip, settings: SilenceSettings,
                        progress: @escaping @Sendable (Double) async -> Void) async throws -> [SilenceRange] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let track = tracks.first else { throw SilenceAnalysisError.noAudio }
        guard tracks.count == 1 else { throw SilenceAnalysisError.multipleTracks }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
        ])
        guard reader.canAdd(output) else { throw SilenceAnalysisError.unreadable }
        reader.add(output)
        reader.timeRange = CMTimeRange(start: CMTime(seconds: clip.sourceStartTime, preferredTimescale: 600),
            duration: CMTime(seconds: clip.duration, preferredTimescale: 600))
        guard reader.startReading() else { throw reader.error ?? SilenceAnalysisError.unreadable }
        defer { reader.cancelReading() }
        var detector = SilenceDetector(settings: settings)
        var sampleCount = 0
        var lastProgress = -1.0
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let format = CMSampleBufferGetFormatDescription(buffer),
                  let audio = CMAudioFormatDescriptionGetStreamBasicDescription(format),
                  let block = CMSampleBufferGetDataBuffer(buffer) else { throw SilenceAnalysisError.unreadable }
            let channels = Int(audio.pointee.mChannelsPerFrame)
            let rate = audio.pointee.mSampleRate
            let frames = CMSampleBufferGetNumSamples(buffer)
            guard channels > 0, rate > 0, frames > 0 else { continue }
            let count = frames * channels
            guard CMBlockBufferGetDataLength(block) >= count * MemoryLayout<Float>.size else {
                throw SilenceAnalysisError.unreadable
            }
            var samples = [Float](repeating: 0, count: count)
            let status = samples.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            guard status == noErr else { throw SilenceAnalysisError.unreadable }
            let timestamp = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
            guard timestamp.isFinite else { throw SilenceAnalysisError.unreadable }
            let hop = max(1, Int(rate * 0.01))
            for frame in stride(from: 0, to: frames, by: hop) {
                let endFrame = min(frames, frame + hop)
                var square = 0.0, peak = 0.0
                for index in frame * channels..<endFrame * channels {
                    let sample = Double(samples[index])
                    guard sample.isFinite else { throw SilenceAnalysisError.unreadable }
                    square += sample * sample; peak = max(peak, abs(sample))
                }
                let a = max(clip.sourceStartTime, timestamp + Double(frame) / rate)
                let b = min(clip.sourceStartTime + clip.duration, timestamp + Double(endFrame) / rate)
                if b > a {
                    detector.consume(start: a, end: b,
                        rms: sqrt(square / Double((endFrame - frame) * channels)), peak: peak)
                }
            }
            sampleCount += frames
            let completed = min(1, max(0, (timestamp + Double(frames) / rate - clip.sourceStartTime) / clip.duration))
            if completed - lastProgress >= 0.02 { await progress(completed); lastProgress = completed }
        }
        try Task.checkCancellation()
        guard reader.status == .completed else { throw reader.error ?? SilenceAnalysisError.unreadable }
        guard sampleCount > 0 else { throw SilenceAnalysisError.empty }
        detector.finish()
        await progress(1)
        // Round inward on the PROJECT grid after source→timeline mapping.
        // Never expand a removal interval into protected speech margins.
        let fps = Double(TimelineTime.framesPerSecond)
        return detector.ranges.compactMap { range in
            let start = ceil((clip.startTime + range.start - clip.sourceStartTime) * fps - 0.000001) / fps
            let end = floor((clip.startTime + range.end - clip.sourceStartTime) * fps + 0.000001) / fps
            return end - start >= 1 / fps - 0.000001 ? SilenceRange(start: start, end: end) : nil
        }
    }
}
