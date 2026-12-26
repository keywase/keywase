import Foundation

/// Testable transport rules. Pointer preview time is intentionally NOT an input
/// to resume: the parked white edit point remains the playback authority.
nonisolated enum EditorTransportPolicy {
    static func resume(parked: Double, restored: Double?, duration: Double) -> Double {
        let anchor = restored ?? parked
        return anchor >= duration ? 0 : max(0, anchor)
    }
    static func step(from time: Double, frames: Int, duration: Double, fps: Int) -> Double {
        let rate = Double(max(1, fps))
        let targetFrame = (time * rate).rounded() + Double(frames)
        return max(0, min(floor(duration * rate), targetFrame)) / rate
    }
}
