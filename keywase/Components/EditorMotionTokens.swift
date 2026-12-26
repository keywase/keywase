import SwiftUI

enum EditorMotionTokens {
    static let modeDuration: TimeInterval = 0.28
    static let paletteDuration: TimeInterval = 0.18
    static let toolStagger: TimeInterval = 0.025
    static let panelDuration: TimeInterval = 0.16
    static let feedbackDuration: TimeInterval = 0.08

    static func panel(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: panelDuration)
    }

    static func feedback(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: feedbackDuration)
    }

    static func mode(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: modeDuration)
    }

    static func palette(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .timingCurve(0.22, 0.8, 0.28, 1, duration: paletteDuration)
    }

    static func paletteTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity)
    }
}
