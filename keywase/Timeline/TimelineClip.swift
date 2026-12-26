import Foundation

nonisolated enum TimelineTrack: String, Codable, Hashable, Sendable {
    case titles
    case video
    case audio
}

/// The single timeline clock used by trimming, the ruler, and the Inspector.
nonisolated enum TimelineTime {
    static let framesPerSecond = 25

    static var frameDuration: TimeInterval {
        1 / Double(framesPerSecond)
    }

    static func aligned(_ time: TimeInterval) -> TimeInterval {
        max(
            0,
            (time * Double(framesPerSecond)).rounded()
                / Double(framesPerSecond)
        )
    }

    static func alignedDelta(_ time: TimeInterval) -> TimeInterval {
        (time * Double(framesPerSecond)).rounded()
            / Double(framesPerSecond)
    }

    static func alignedDown(_ time: TimeInterval) -> TimeInterval {
        max(
            0,
            floor(time * Double(framesPerSecond))
                / Double(framesPerSecond)
        )
    }

    static func compactTimecode(for time: TimeInterval) -> String {
        let totalFrames = max(
            0,
            Int((time * Double(framesPerSecond)).rounded())
        )
        let frames = totalFrames % framesPerSecond
        let totalSeconds = totalFrames / framesPerSecond
        let seconds = totalSeconds % 60
        let minutes = (totalSeconds / 60) % 60
        let hours = totalSeconds / 3_600

        if hours > 0 {
            return String(
                format: "%02d:%02d:%02d:%02d",
                hours,
                minutes,
                seconds,
                frames
            )
        }
        return String(format: "%02d:%02d:%02d", minutes, seconds, frames)
    }

    static func timecode(for time: TimeInterval) -> String {
        let compact = compactTimecode(for: time.isFinite ? time : 0)
        return compact.count == 8 ? "00:" + compact : compact
    }
}

/// Visual properties stored with a clip, independent from the Inspector design.
/// Position is normalized to the canvas: 1.0 equals one full canvas dimension.
nonisolated struct ClipTransform: Codable, Equatable, Sendable {
    var positionX: Double = 0
    var positionY: Double = 0
    var scale: Double = 1
    var rotationDegrees: Double = 0
    var opacity: Double = 1

    static let identity = ClipTransform()

    /// During a viewer gesture the native frame already contains the committed
    /// transform. Apply only its delta, without decoding/rebuilding every pixel.
    func relative(to base: ClipTransform, width: Double, height: Double) -> ClipTransform {
        guard width > 0, height > 0 else { return .identity }
        let ratio = scale / max(0.01, base.scale)
        let angle = (rotationDegrees - base.rotationDegrees) * .pi / 180
        let x = base.positionX * width, y = base.positionY * height
        return ClipTransform(positionX: positionX - ratio * (cos(angle) * x - sin(angle) * y) / width,
            positionY: positionY - ratio * (sin(angle) * x + cos(angle) * y) / height,
            scale: ratio, rotationDegrees: rotationDegrees - base.rotationDegrees,
            opacity: base.opacity > 0 ? min(1, opacity / base.opacity) : 1)
    }
}

/// Timeline data is independent from its current visual design.
nonisolated struct ClipAudio: Codable, Equatable, Sendable {
    var gainDB: Double = 0
    var isMuted = false
    var volume: Float { isMuted ? 0 : Float(pow(10, min(12, max(-60, gainDB)) / 20)) }
}

nonisolated struct TimelineClip: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let mediaID: MediaAsset.ID
    let name: String
    let icon: String
    let track: TimelineTrack
    var startTime: TimeInterval
    var sourceStartTime: TimeInterval
    var duration: TimeInterval
    let maximumDuration: TimeInterval?
    var transform: ClipTransform
    var audio: ClipAudio? = nil
    /// Optional for backward-compatible project decoding.
    var timelineLane: Int? = nil
    var videoStyle: ClipVideoStyle? = nil
    /// Split boundaries prevent one fragment from silently growing back over
    /// a deleted neighboring fragment. Outer source handles remain editable.
    var sourceBoundaryStart: TimeInterval? = nil
    var sourceBoundaryEnd: TimeInterval? = nil

    init(
        id: UUID = UUID(),
        mediaID: MediaAsset.ID,
        name: String,
        icon: String,
        track: TimelineTrack,
        startTime: TimeInterval,
        sourceStartTime: TimeInterval = 0,
        duration: TimeInterval,
        maximumDuration: TimeInterval?,
        transform: ClipTransform = .identity,
        timelineLane: Int? = nil,
        videoStyle: ClipVideoStyle? = nil,
        sourceBoundaryStart: TimeInterval? = nil,
        sourceBoundaryEnd: TimeInterval? = nil
    ) {
        self.id = id
        self.mediaID = mediaID
        self.name = name
        self.icon = icon
        self.track = track
        self.startTime = startTime
        self.sourceStartTime = sourceStartTime
        self.duration = duration
        self.maximumDuration = maximumDuration
        self.transform = transform
        self.timelineLane = timelineLane.map { max(0, $0) }
        self.videoStyle = videoStyle
        self.sourceBoundaryStart = sourceBoundaryStart
        self.sourceBoundaryEnd = sourceBoundaryEnd
    }
}
