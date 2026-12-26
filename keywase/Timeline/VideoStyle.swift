import Foundation

nonisolated enum VideoEffectPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, blackAndWhite, vivid, warmFilm, vignette, sharpen
    var id: Self { self }
    var title: String {
        switch self {
        case .none: "None"
        case .blackAndWhite: "Black & White"
        case .vivid: "Vivid"
        case .warmFilm: "Warm Film"
        case .vignette: "Vignette"
        case .sharpen: "Sharpen"
        }
    }
}

nonisolated enum VideoTransitionPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, crossDissolve, dipToBlack, push, wipe, crossZoom
    var id: Self { self }
    var title: String {
        switch self {
        case .none: "None"
        case .crossDissolve: "Cross Dissolve"
        case .dipToBlack: "Dip to Black"
        case .push: "Push"
        case .wipe: "Wipe"
        case .crossZoom: "Cross Zoom"
        }
    }
}

/// Stored on the clip so effects survive redesigns, autosave and export.
nonisolated struct ClipVideoStyle: Codable, Equatable, Sendable {
    var effect: VideoEffectPreset = .none
    var effectAmount: Double = 0.65
    var transition: VideoTransitionPreset = .none
    var transitionDuration: TimeInterval = 0.4

    func sanitized(for clipDuration: TimeInterval) -> ClipVideoStyle {
        var copy = self
        copy.effectAmount = effectAmount.isFinite ? min(1, max(0, effectAmount)) : 0.65
        copy.transitionDuration = transitionDuration.isFinite
            ? min(max(TimelineTime.frameDuration, clipDuration / 2), max(TimelineTime.frameDuration, transitionDuration))
            : min(0.4, max(TimelineTime.frameDuration, clipDuration / 2))
        return copy
    }
}
