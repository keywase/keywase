import AVFoundation
import SwiftUI

/// A shared source-level waveform. Every cut from the same file crops this one
/// cached envelope, keeping dense timelines cheap and visually continuous.
struct TimelineWaveformView: View {
    let media: MediaAsset
    let sourceStartTime: TimeInterval
    let sourceDuration: TimeInterval
    let pointsPerSecond: CGFloat
    let color: Color

    @State private var envelope: TimelineWaveformEnvelope?

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                guard let envelope, size.width > 0, size.height > 2 else { return }

                var baseline = Path()
                baseline.move(to: CGPoint(x: 0, y: size.height / 2))
                baseline.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(baseline, with: .color(color.opacity(0.16)), lineWidth: 0.5)

                let columnCount = min(2_048, max(1, Int(ceil(size.width))))
                let visibleDuration = max(0, TimeInterval(size.width / max(0.001, pointsPerSecond)))
                let visibleStart = min(envelope.duration, max(0, sourceStartTime))
                let visibleEnd = min(envelope.duration, visibleStart + visibleDuration)
                guard visibleEnd > visibleStart, !envelope.peaks.isEmpty else { return }

                var waveform = Path()
                for column in 0..<columnCount {
                    let lower = Double(column) / Double(columnCount)
                    let upper = Double(column + 1) / Double(columnCount)
                    let sourceA = visibleStart + (visibleEnd - visibleStart) * lower
                    let sourceB = visibleStart + (visibleEnd - visibleStart) * upper
                    let indexA = min(envelope.peaks.count - 1, max(0,
                        Int(floor(sourceA / envelope.duration * Double(envelope.peaks.count)))))
                    let indexB = min(envelope.peaks.count, max(indexA + 1,
                        Int(ceil(sourceB / envelope.duration * Double(envelope.peaks.count)))))
                    var peak: Float = 0
                    for index in indexA..<indexB { peak = max(peak, envelope.peaks[index]) }

                    let x = (CGFloat(column) + 0.5) / CGFloat(columnCount) * size.width
                    let amplitude = max(0.7,
                        CGFloat(sqrt(Double(min(1, max(0, peak))))) * (size.height / 2 - 1))
                    waveform.move(to: CGPoint(x: x, y: size.height / 2 - amplitude))
                    waveform.addLine(to: CGPoint(x: x, y: size.height / 2 + amplitude))
                }
                context.stroke(waveform, with: .color(color), lineWidth: 0.8)
            }
            .task(id: requestKey) {
                envelope = await TimelineWaveformStore.shared.envelope(
                    for: media.url,
                    expectedDuration: sourceDuration
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var requestKey: String {
        "\(media.id.uuidString)|\(Int(sourceDuration.rounded()))"
    }
}

private final class TimelineWaveformEnvelope: @unchecked Sendable {
    let duration: TimeInterval
    let peaks: [Float]

    init(duration: TimeInterval, peaks: [Float]) {
        self.duration = duration
        self.peaks = peaks
    }
}

private actor TimelineWaveformStore {
    static let shared = TimelineWaveformStore()

    private let cache: NSCache<NSString, TimelineWaveformEnvelope> = {
        let cache = NSCache<NSString, TimelineWaveformEnvelope>()
        cache.totalCostLimit = 8 * 1_024 * 1_024
        return cache
    }()
    private var inFlight: [String: Task<TimelineWaveformEnvelope?, Never>] = [:]
    private var unavailable: Set<String> = []

    func envelope(for url: URL, expectedDuration: TimeInterval) async -> TimelineWaveformEnvelope? {
        let key = "\(url.standardizedFileURL.path)|\(Int(expectedDuration.rounded()))"
        let cacheKey = key as NSString
        if let cached = cache.object(forKey: cacheKey) { return cached }
        if unavailable.contains(key) { return nil }
        if let pending = inFlight[key] { return await pending.value }

        let task = Task.detached(priority: .utility) {
            await TimelineWaveformGenerator.generate(
                url: url,
                expectedDuration: expectedDuration
            )
        }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        if let result {
            cache.setObject(result, forKey: cacheKey, cost: result.peaks.count * MemoryLayout<Float>.size)
        } else {
            unavailable.insert(key)
        }
        return result
    }
}

private enum TimelineWaveformGenerator {
    static func generate(url: URL, expectedDuration: TimeInterval) async -> TimelineWaveformEnvelope? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            guard let track = tracks.first else { return nil }
            let assetTime = try await asset.load(.duration).seconds
            let duration = assetTime.isFinite && assetTime > 0 ? assetTime : expectedDuration
            guard duration.isFinite, duration > 0 else { return nil }

            let binCount = max(512, min(12_000, Int(ceil(duration * 12))))
            var peaks = [Float](repeating: 0, count: binCount)
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 8_000,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ])
            guard reader.canAdd(output) else { return nil }
            reader.add(output)
            guard reader.startReading() else { return nil }
            defer { reader.cancelReading() }

            while let buffer = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let format = CMSampleBufferGetFormatDescription(buffer),
                      let audio = CMAudioFormatDescriptionGetStreamBasicDescription(format),
                      let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
                let channels = Int(audio.pointee.mChannelsPerFrame)
                let sampleRate = audio.pointee.mSampleRate
                let frames = CMSampleBufferGetNumSamples(buffer)
                guard channels > 0, sampleRate > 0, frames > 0 else { continue }
                let count = frames * channels
                guard CMBlockBufferGetDataLength(block) >= count * MemoryLayout<Float>.size else { continue }

                var samples = [Float](repeating: 0, count: count)
                let copyStatus = samples.withUnsafeMutableBytes {
                    CMBlockBufferCopyDataBytes(
                        block,
                        atOffset: 0,
                        dataLength: $0.count,
                        destination: $0.baseAddress!
                    )
                }
                guard copyStatus == noErr else { continue }
                let timestamp = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
                guard timestamp.isFinite else { continue }

                let hop = max(1, Int(sampleRate / 400))
                for frame in stride(from: 0, to: frames, by: hop) {
                    let endFrame = min(frames, frame + hop)
                    var peak: Float = 0
                    for index in frame * channels..<endFrame * channels {
                        peak = max(peak, abs(samples[index]))
                    }
                    let time = timestamp + Double(frame) / sampleRate
                    let bin = min(binCount - 1, max(0, Int(time / duration * Double(binCount))))
                    peaks[bin] = max(peaks[bin], peak)
                }
            }
            guard reader.status == .completed else { return nil }
            return TimelineWaveformEnvelope(duration: duration, peaks: peaks)
        } catch {
            return nil
        }
    }
}
