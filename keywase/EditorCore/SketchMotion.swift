import Foundation

nonisolated enum SketchMotionPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case fade
    case slide
    case scale
    case drawOn
    case wipe, iris, spring, stretch, focus, float

    var id: Self { self }

    var title: String {
        switch self {
        case .none: "None"
        case .fade: "Fade"
        case .slide: "Slide"
        case .scale: "Scale"
        case .drawOn: "Draw On"
        case .wipe: "Wipe"
        case .iris: "Iris"
        case .spring: "Spring"
        case .stretch: "Stretch"
        case .focus: "Focus"
        case .float: "Float"
        }
    }
}

nonisolated enum SketchMotionDirection: String, Codable, CaseIterable, Identifiable, Sendable {
    case left
    case right
    case up
    case down

    var id: Self { self }
    var title: String { rawValue.capitalized }
}

/// Persistent animation intent. It stays independent of Core Animation so the
/// same project can later be rendered by preview, export, or another engine.
nonisolated struct SketchMotion: Codable, Equatable, Sendable {
    var preset: SketchMotionPreset = .none
    var duration: TimeInterval = 0.8
    var direction: SketchMotionDirection = .left
    var amount: Double = 0.12
    var exitPreset: SketchMotionPreset? = nil
    var exitDuration: TimeInterval? = nil

    func sanitized(elementDuration: TimeInterval) -> SketchMotion {
        var copy = self
        // Trimming must not change animation speed; visibility clips its range.
        let maximum: Double = 10
        copy.duration = duration.isFinite ? min(maximum, max(0.1, duration)) : 0.8
        copy.amount = amount.isFinite ? min(0.5, max(0.02, amount)) : 0.12
        if let exitDuration { copy.exitDuration = exitDuration.isFinite ? min(10, max(0.1, exitDuration)) : 0.4 }
        return copy
    }
}

/// Frame-accurate values consumed by Apple's Core Animation renderer. Keeping
/// this evaluator pure makes scrubbing deterministic and independently testable.
nonisolated struct SketchMotionState: Equatable, Sendable {
    var opacity: Double = 1
    var offsetX: Double = 0
    var offsetY: Double = 0
    var scale: Double = 1
    var strokeEnd: Double = 1
    var fillProgress: Double = 1
    var scaleX: Double = 1
    var scaleY: Double = 1
    var revealX: Double = 1
    var iris: Double = 1
    var blur: Double = 0
}

nonisolated enum SketchMotionEvaluator {
    static func state(for element: SketchElement, at time: TimeInterval) -> SketchMotionState {
        let motion = element.effectiveMotion.sanitized(elementDuration: element.duration)
        let local = time - element.startTime + (element.animationOffset ?? 0)
        let end = element.animationEnd ?? ((element.animationOffset ?? 0) + element.duration)
        let entrance = phase(motion.preset, progress: smoothStep(min(1, max(0, local / motion.duration))), motion: motion)
        let exit = motion.exitPreset ?? (element.graphicID == nil ? .none : .slide)
        let exitLength = min(motion.exitDuration ?? 0.4, max(0.04, end / 2))
        let tail = phase(exit, progress: smoothStep(min(1, max(0, (end - local) / exitLength))), motion: motion)
        return SketchMotionState(opacity: entrance.opacity * tail.opacity,
            offsetX: entrance.offsetX - tail.offsetX, offsetY: entrance.offsetY - tail.offsetY,
            scale: entrance.scale * tail.scale, strokeEnd: entrance.strokeEnd * tail.strokeEnd,
            fillProgress: entrance.fillProgress * tail.fillProgress,
            scaleX: entrance.scaleX * tail.scaleX, scaleY: entrance.scaleY * tail.scaleY,
            revealX: min(entrance.revealX, tail.revealX), iris: min(entrance.iris, tail.iris),
            blur: max(entrance.blur, tail.blur))
    }

    private static func phase(_ preset: SketchMotionPreset, progress: Double, motion: SketchMotion) -> SketchMotionState {
        switch preset {
        case .none:
            return SketchMotionState()
        case .fade:
            return SketchMotionState(opacity: progress)
        case .slide:
            var state = SketchMotionState(opacity: progress)
            let remaining = motion.amount * (1 - progress)
            switch motion.direction {
            case .left: state.offsetX = -remaining
            case .right: state.offsetX = remaining
            case .up: state.offsetY = -remaining
            case .down: state.offsetY = remaining
            }
            return state
        case .scale:
            return SketchMotionState(
                opacity: progress,
                scale: 0.72 + 0.28 * progress
            )
        case .drawOn:
            return SketchMotionState(
                strokeEnd: progress,
                fillProgress: min(1, max(0, (progress - 0.72) / 0.28))
            )
        case .wipe:
            return SketchMotionState(opacity: progress > 0 ? 1 : 0, revealX: progress)
        case .iris:
            return SketchMotionState(opacity: progress > 0 ? 1 : 0, iris: progress)
        case .spring:
            let t = progress - 1
            let spring = 1 + 2.70158 * t * t * t + 1.70158 * t * t
            return SketchMotionState(opacity: min(1, progress * 4), offsetY: 0.055 * (1 - spring), scale: 0.45 + 0.55 * spring)
        case .stretch:
            return SketchMotionState(opacity: progress, scaleX: 0.15 + 0.85 * progress, scaleY: 1.22 - 0.22 * progress)
        case .focus:
            return SketchMotionState(opacity: progress, scale: 1.06 - 0.06 * progress, blur: 0.035 * (1 - progress))
        case .float:
            return SketchMotionState(opacity: progress, offsetX: 0.025 * sin(progress * .pi) * (1 - progress),
                offsetY: -0.09 * (1 - progress), scale: 0.96 + 0.04 * progress)
        }
    }

    private static func smoothStep(_ value: Double) -> Double {
        value * value * (3 - 2 * value)
    }
}
