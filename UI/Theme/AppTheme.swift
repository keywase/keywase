import SwiftUI

enum AppTheme {

    // Brand
    static let accent = Color(
        red: 149.0 / 255.0,
        green: 6.0 / 255.0,
        blue: 6.0 / 255.0
    )

    // Backgrounds
    static let background = Color(
        red: 12.0 / 255.0,
        green: 12.0 / 255.0,
        blue: 13.0 / 255.0
    )

    static let surface = Color(
        red: 27.0 / 255.0,
        green: 27.0 / 255.0,
        blue: 29.0 / 255.0
    )

    static let surfaceSecondary = Color(
        red: 38.0 / 255.0,
        green: 38.0 / 255.0,
        blue: 40.0 / 255.0
    )

    static let chrome = Color(
        red: 20.0 / 255.0,
        green: 20.0 / 255.0,
        blue: 21.0 / 255.0
    )

    static let timelineTrack = Color(
        red: 31.0 / 255.0,
        green: 31.0 / 255.0,
        blue: 33.0 / 255.0
    )

    // Borders
    static let divider = Color.white.opacity(0.08)

    // Text
    static let textPrimary = Color(
        red: 245.0 / 255.0,
        green: 243.0 / 255.0,
        blue: 240.0 / 255.0
    )

    static let textSecondary = Color(
        red: 184.0 / 255.0,
        green: 188.0 / 255.0,
        blue: 195.0 / 255.0
    )

    static let textMuted = Color.white.opacity(0.52)

    enum Typography {
        static let panelTitle = Font.system(size: 14, weight: .semibold)
        static let body = Font.system(size: 13)
        static let detail = Font.system(size: 11)
        static let section = Font.system(size: 11, weight: .semibold)
        static let control = Font.system(size: 11, weight: .medium)
        static let timecode = Font.system(size: 11, weight: .medium, design: .monospaced)
    }

    enum Creative {
        static let accent = Studio.highlight
        static let background = Studio.canvas
        static let surface = Studio.surface
        static let card = Studio.raised
        static let border = Studio.border
        static let glow = Color.clear
        static let activeToolFill = Studio.selection
        static let activeToolBorder = accent.opacity(0.85)
        static let activeToolGlow = Color.clear
        static let previewBorder = Color.white.opacity(0.25)
        static let timelineOpacity: Double = 0.85
        static let timelineSaturation: Double = 0.65
    }

    enum Studio {
        // Neutral post-production charcoal with one Keywase crimson signal.
        // changing the studio must never recolor a saved graphic or export.
        static let background = Color(red: 13 / 255, green: 13 / 255, blue: 14 / 255)
        static let canvas = Color(red: 7 / 255, green: 7 / 255, blue: 8 / 255)
        static let surface = Color(red: 22 / 255, green: 22 / 255, blue: 24 / 255)
        static let raised = Color(red: 31 / 255, green: 31 / 255, blue: 34 / 255)
        static let text = Color(red: 244 / 255, green: 244 / 255, blue: 245 / 255)
        static let secondary = Color(red: 166 / 255, green: 166 / 255, blue: 174 / 255)
        static let border = Color.white.opacity(0.085)
        static let highlight = Color(red: 206 / 255, green: 50 / 255, blue: 58 / 255)
        static let selection = Color(red: 48 / 255, green: 22 / 255, blue: 25 / 255)
        static let cornerMark = Color.clear
        static let stageRadius: CGFloat = 4
    }
}
