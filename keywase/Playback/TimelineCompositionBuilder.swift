import AVFoundation
import Foundation
import ImageIO

/// A framework-independent description of what must be placed on the player
/// timeline. Keeping this plan separate makes the editing model testable and
/// prevents AVFoundation details from leaking into the SwiftUI views.
struct TimelineCompositionPlan: Equatable {
    struct Segment: Equatable {
        let clipID: TimelineClip.ID
        let mediaID: MediaAsset.ID
        let track: TimelineTrack
        let timelineStart: TimeInterval
        let sourceStart: TimeInterval
        let duration: TimeInterval
    }

    let segments: [Segment]
    let duration: TimeInterval

    init(clips: [TimelineClip]) {
        segments = clips
            .filter { $0.duration > 0 }
            .sorted { first, second in
                if first.startTime == second.startTime {
                    return first.id.uuidString < second.id.uuidString
                }
                return first.startTime < second.startTime
            }
            .map { clip in
                Segment(
                    clipID: clip.id,
                    mediaID: clip.mediaID,
                    track: clip.track,
                    timelineStart: max(0, clip.startTime),
                    sourceStart: max(0, clip.sourceStartTime),
                    duration: clip.duration
                )
            }

        duration = segments.map {
            $0.timelineStart + $0.duration
        }.max() ?? 0
    }
}

struct TimelineCompositionBuild {
    let composition: AVComposition
    let videoComposition: AVVideoComposition
    let audioMix: AVAudioMix
    let duration: TimeInterval
    let pendingImageClipIDs: [TimelineClip.ID] = []
}

enum TimelineCompositionBuilderError: LocalizedError {
    case missingMedia, unableToCreateTrack, invalidTimeline
    case missingTrack(mediaName: String)
    var errorDescription: String? {
        switch self {
        case .missingMedia: "A timeline clip refers to unavailable media. Locate it before continuing."
        case .unableToCreateTrack: "Unable to create an Apple media track."
        case .invalidTimeline: "The project contains invalid timing or canvas settings."
        case .missingTrack(let name): "The required video, audio or image could not be read from \(name)."
        }
    }
}

/// One adapter serves playback and export. Project coordinates and clip timing
/// remain framework-independent; Apple owns decoding, audio mixing and encoding.
@MainActor
struct TimelineCompositionBuilder {
    func build(clips: [TimelineClip], mediaAssets: [MediaAsset],
               settings: ProjectSettings = ProjectSettings(),
               graphics: SketchDocument = SketchDocument(),
               minimumDuration: TimeInterval = 0,
               preview: Bool = false) async throws -> TimelineCompositionBuild {
        let plan = TimelineCompositionPlan(clips: clips)
        let end = max(minimumDuration, plan.duration,
                      graphics.elements.map { $0.startTime + $0.duration }.max() ?? 0)
        guard end.isFinite, end >= 0, end <= 86400 * 7,
              settings.framesPerSecond == TimelineTime.framesPerSecond,
              (16...7680).contains(settings.canvasWidth), (16...7680).contains(settings.canvasHeight),
              settings.canvasWidth % 2 == 0, settings.canvasHeight % 2 == 0,
              clips.allSatisfy({ $0.startTime.isFinite && $0.sourceStartTime.isFinite && $0.duration.isFinite
                  && $0.startTime >= 0 && $0.sourceStartTime >= 0 && $0.sourceStartTime <= 86400 * 7 && $0.duration > 0 }) else {
            throw TimelineCompositionBuilderError.invalidTimeline
        }
        let composition = AVMutableComposition()
        let mediaByID = Dictionary(mediaAssets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let clipsByID = Dictionary(clips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var pictures: [(start: Double, end: Double, layer: EditorVideoLayer)] = []
        var audioParameters: [CMPersistentTrackID: AVMutableAudioMixInputParameters] = [:]
        var trackPool: [AVMediaType: [AVMutableCompositionTrack]] = [:]
        var assets: [UUID: AVURLAsset] = [:]
        func time(_ seconds: Double) -> CMTime { CMTime(value: Int64((seconds * 600).rounded()), timescale: 600) }
        func newTrack(_ type: AVMediaType) throws -> AVMutableCompositionTrack {
            guard let track = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw TimelineCompositionBuilderError.unableToCreateTrack }
            return track
        }
        func insert(_ source: AVAssetTrack, segment: TimelineCompositionPlan.Segment,
                    type: AVMediaType) async throws -> AVMutableCompositionTrack? {
            let available = try await source.load(.timeRange)
            let requested = CMTimeRange(start: time(segment.sourceStart), duration: time(segment.duration))
            let intersection = CMTimeRangeGetIntersection(available, otherRange: requested)
            guard intersection.duration.seconds > 0 else { return nil }
            let offset = max(0, intersection.start.seconds - segment.sourceStart)
            let insertionTime = time(segment.timelineStart + offset)
            // Reuse non-overlapping tracks so a hundred cuts don't create a
            // hundred concurrent decoders. Overlaps receive a separate lane.
            let track: AVMutableCompositionTrack
            if let reusable = trackPool[type]?.first(where: { CMTimeCompare($0.timeRange.end, insertionTime) <= 0 }) {
                track = reusable
            } else {
                track = try newTrack(type)
                trackPool[type, default: []].append(track)
            }
            try track.insertTimeRange(intersection, of: source, at: insertionTime)
            return track
        }
        for segment in plan.segments {
            try Task.checkCancellation()
            guard let media = mediaByID[segment.mediaID], let clip = clipsByID[segment.clipID] else {
                throw TimelineCompositionBuilderError.missingMedia
            }
            if segment.track == .titles { continue }
            if media.kind == .image {
                guard segment.track == .video,
                      let imageSource = CGImageSourceCreateWithURL(media.url as CFURL, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: max(settings.canvasWidth, settings.canvasHeight)
                      ] as CFDictionary) else {
                    throw TimelineCompositionBuilderError.missingTrack(mediaName: media.name)
                }
                pictures.append((segment.timelineStart, segment.timelineStart + segment.duration,
                    EditorVideoLayer(trackID: nil, image: image, preferredTransform: .identity,
                        transform: clip.transform, timelineStart: segment.timelineStart,
                        timelineEnd: segment.timelineStart + segment.duration,
                        videoStyle: (clip.videoStyle ?? ClipVideoStyle()).sanitized(for: clip.duration))))
                continue
            }
            let asset = assets[media.id] ?? AVURLAsset(url: media.url)
            assets[media.id] = asset
            if segment.track == .video {
                guard let source = try await asset.loadTracks(withMediaType: .video).first,
                      let track = try await insert(source, segment: segment, type: .video) else {
                    throw TimelineCompositionBuilderError.missingTrack(mediaName: media.name)
                }
                let inserted = track.segments.last(where: { !$0.isEmpty })!.timeMapping.target
                pictures.append((inserted.start.seconds, inserted.end.seconds,
                    EditorVideoLayer(trackID: track.trackID, image: nil,
                        preferredTransform: try await source.load(.preferredTransform), transform: clip.transform,
                        timelineStart: inserted.start.seconds, timelineEnd: inserted.end.seconds,
                        videoStyle: (clip.videoStyle ?? ClipVideoStyle()).sanitized(for: clip.duration))))
            }
            if let source = try await asset.loadTracks(withMediaType: .audio).first,
               let track = try await insert(source, segment: segment, type: .audio) {
                let parameters = audioParameters[track.trackID] ?? AVMutableAudioMixInputParameters(track: track)
                parameters.setVolume((clip.audio ?? ClipAudio()).volume, at: time(segment.timelineStart))
                audioParameters[track.trackID] = parameters
            } else if segment.track == .audio {
                throw TimelineCompositionBuilderError.missingTrack(mediaName: media.name)
            }
        }

        let clockURL = try await TimelineClockAsset.shared.url()
        let clock = AVURLAsset(url: clockURL)
        guard let sourceClock = try await clock.loadTracks(withMediaType: .video).first else {
            throw TimelineCompositionBuilderError.unableToCreateTrack
        }
        let clockTrack = try newTrack(.video)
        let clockRange = try await sourceClock.load(.timeRange)
        try clockTrack.insertTimeRange(clockRange, of: sourceClock, at: .zero)
        let renderDuration = max(TimelineTime.frameDuration, end)
        clockTrack.scaleTimeRange(CMTimeRange(start: .zero, duration: clockRange.duration), toDuration: time(renderDuration))

        let boundaries = Set([0, renderDuration] + pictures.flatMap { [$0.start, $0.end] })
            .filter { $0 >= 0 && $0 <= renderDuration }.sorted()
        var video = try await AVVideoComposition.Configuration(for: composition)
        video.customVideoCompositorClass = EditorVideoCompositor.self
        let previewScale = preview ? min(1, 1920 / Double(settings.canvasWidth)) : 1
        video.renderSize = CGSize(width: Int(Double(settings.canvasWidth) * previewScale / 2) * 2,
                                  height: Int(Double(settings.canvasHeight) * previewScale / 2) * 2)
        video.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
        video.frameDuration = CMTime(value: 1, timescale: Int32(settings.framesPerSecond))
        video.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        video.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        video.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        video.instructions = zip(boundaries, boundaries.dropFirst()).map { start, end in
            EditorVideoInstruction(range: CMTimeRange(start: time(start), end: time(end)),
                layers: pictures.filter { $0.start <= start && $0.end > start }.map(\.layer),
                clockID: clockTrack.trackID, graphics: graphics.repairingTextBounds(),
                projectWidth: Double(settings.canvasWidth))
        }
        let mix = AVMutableAudioMix()
        mix.inputParameters = audioParameters.keys.sorted().compactMap { audioParameters[$0] }
        return TimelineCompositionBuild(composition: composition, videoComposition: AVVideoComposition(configuration: video), audioMix: mix, duration: end)
    }
}
