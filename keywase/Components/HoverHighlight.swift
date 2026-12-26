import SwiftUI

struct AppInteractiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: 28, minHeight: 28)
            .contentShape(Rectangle())
            .opacity(
                isEnabled
                ? (configuration.isPressed ? 0.70 : 1)
                : 0.46
            )
            .animation(
                EditorMotionTokens.feedback(reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
    }
}

private struct AppHoverHighlightModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isEnabled: Bool
    let minimumHitSize: CGFloat

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .frame(
                minWidth: minimumHitSize,
                minHeight: minimumHitSize
            )
            .contentShape(Rectangle())
            .overlay {
                RoundedRectangle(
                    cornerRadius: cornerRadius,
                    style: .continuous
                )
                .fill(
                    Color.white.opacity(
                        isHovered && isEnabled ? 0.045 : 0
                    )
                )
                .allowsHitTesting(false)

                RoundedRectangle(
                    cornerRadius: cornerRadius,
                    style: .continuous
                )
                .stroke(
                    Color.white.opacity(
                        isHovered && isEnabled ? 0.14 : 0
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
            }
            .animation(EditorMotionTokens.feedback(reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered in
                self.isHovered = isHovered
            }
    }
}

extension View {
    func appHoverHighlight(
        cornerRadius: CGFloat = 7,
        isEnabled: Bool = true,
        minimumHitSize: CGFloat = 28
    ) -> some View {
        modifier(
            AppHoverHighlightModifier(
                cornerRadius: cornerRadius,
                isEnabled: isEnabled,
                minimumHitSize: minimumHitSize
            )
        )
    }
}
