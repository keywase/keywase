import SwiftUI

struct EditorPanelDecoration: View {
  let motion: EditorPanelMotion
  let anchors: [EditorTool: Anchor<CGRect>]

  var body: some View {
    GeometryReader { geometry in
      let contactY =
        motion.animatedTool.flatMap { anchors[$0] }
        .map { geometry[$0].midY } ?? 38
      panelPushOverlay(contactY: contactY)
        .frame(width: max(0, geometry.size.width - 72), height: geometry.size.height)
        .clipped()
        .offset(x: 72)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func panelPushOverlay(contactY: CGFloat) -> some View {
    let panelEdge = 240 * motion.toolPanelExpansion
    let movingEdgeOpacity = min(1, panelEdge / 18)

    return ZStack(alignment: .topLeading) {
      // The original seam opens a real gap behind the flexible section.
      SplitDivider(
        edge: 0,
        gapCenter: contactY,
        gapRadius: motion.seamGap
      )
      .stroke(AppTheme.divider, lineWidth: 1)

      // This becomes the right edge of the panel as it moves away.
      SplitDivider(
        edge: panelEdge,
        gapCenter: contactY,
        gapRadius: motion.animatedTool == nil ? 0 : 64
      )
      .stroke(AppTheme.divider, lineWidth: 1)
      .opacity(Double(movingEdgeOpacity))

      if motion.animatedTool != nil {
        PushDivider(
          edge: panelEdge,
          bend: motion.seamBend,
          contactY: contactY
        )
        .stroke(AppTheme.divider, lineWidth: 1)

        PushDivider(
          edge: panelEdge,
          bend: motion.seamBend,
          contactY: contactY
        )
        .stroke(AppTheme.accent.opacity(0.68), lineWidth: 1.5)
        .opacity(motion.petOpacity)

        EditorPet(
          style: EditorPetStyle.sentinel,
          pose: .pushing,
          pressure: motion.petPressure
        )
        .frame(width: 54, height: 44)
        .scaleEffect(
          x: 1 - 0.08 * motion.petPressure,
          y: 1 + 0.05 * motion.petPressure,
          anchor: .trailing
        )
        .rotationEffect(.degrees(-Double(motion.petRetreat) / 4), anchor: .trailing)
        .opacity(motion.petOpacity)
        .offset(
          x: panelEdge + motion.seamBend - 54 - motion.petRetreat,
          y: contactY - 22)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

}

// MARK: - Panel Motion Artwork

/// Draws a vertical divider while omitting the section currently being pushed.
struct SplitDivider: Shape {
  var edge: CGFloat
  var gapCenter: CGFloat
  var gapRadius: CGFloat

  var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
    get { AnimatablePair(edge, AnimatablePair(gapCenter, gapRadius)) }
    set {
      edge = newValue.first
      gapCenter = newValue.second.first
      gapRadius = newValue.second.second
    }
  }

  func path(in rect: CGRect) -> Path {
    let upper = max(0, gapCenter - gapRadius)
    let lower = min(rect.height, gapCenter + gapRadius)
    return Path { path in
      path.move(to: CGPoint(x: edge, y: 0))
      path.addLine(to: CGPoint(x: edge, y: upper))
      path.move(to: CGPoint(x: edge, y: lower))
      path.addLine(to: CGPoint(x: edge, y: rect.height))
    }
  }
}

/// The flexible section whose center stays attached to the pet's pushing arm.
struct PushDivider: Shape {
  var edge: CGFloat
  var bend: CGFloat
  var contactY: CGFloat

  var animatableData: AnimatablePair<CGFloat, CGFloat> {
    get { AnimatablePair(edge, bend) }
    set {
      edge = newValue.first
      bend = newValue.second
    }
  }

  func path(in rect: CGRect) -> Path {
    let y = min(max(0, contactY), rect.height)
    let upper = max(0, y - 64)
    let lower = min(rect.height, y + 64)
    return Path { path in
      path.move(to: CGPoint(x: edge, y: upper))
      path.addCurve(
        to: CGPoint(x: edge + bend, y: y),
        control1: CGPoint(x: edge, y: upper + (y - upper) * 0.65),
        control2: CGPoint(x: edge + bend, y: y - 22)
      )
      path.addCurve(
        to: CGPoint(x: edge, y: lower),
        control1: CGPoint(x: edge + bend, y: y + 22),
        control2: CGPoint(x: edge, y: lower - (lower - y) * 0.65)
      )
    }
  }
}

/// The style is intentionally separate from behavior so more user-selected pets
/// can reuse the same editor motion later.
enum EditorPetStyle {
  case sentinel
}

enum EditorPetPose {
  case pushing
  case travelling
}

/// A compact technical companion: faceted shell, light visor, and a bracing arm.
struct EditorPet: View, Animatable {
  let style: EditorPetStyle
  let pose: EditorPetPose
  var pressure: CGFloat = 0

  var animatableData: CGFloat {
    get { pressure }
    set { pressure = newValue }
  }

  var body: some View {
    Canvas { context, size in
      let scale = min(size.width / 54, size.height / 44)
      context.translateBy(
        x: (size.width - (54 * scale)) / 2,
        y: (size.height - (44 * scale)) / 2
      )
      context.scaleBy(x: scale, y: scale)

      if pose == .travelling {
        let trail = Path { p in
          p.move(to: CGPoint(x: 4, y: 22))
          p.addLine(to: CGPoint(x: 15, y: 15))
          p.addLine(to: CGPoint(x: 13, y: 22))
          p.addLine(to: CGPoint(x: 15, y: 29))
          p.closeSubpath()
        }
        context.fill(trail, with: .color(AppTheme.accent.opacity(0.28)))
      }

      if pose == .pushing {
        let arm = Path { p in
          p.move(to: CGPoint(x: 34, y: 17 + pressure))
          p.addLine(to: CGPoint(x: 48, y: 17 + pressure))
          p.addLine(to: CGPoint(x: 52, y: 13))
          p.addLine(to: CGPoint(x: 54, y: 15))
          p.addLine(to: CGPoint(x: 54, y: 29))
          p.addLine(to: CGPoint(x: 52, y: 31))
          p.addLine(to: CGPoint(x: 48, y: 27 - pressure))
          p.addLine(to: CGPoint(x: 34, y: 27 - pressure))
          p.closeSubpath()
        }
        context.fill(arm, with: .color(AppTheme.accent.opacity(0.82)))
        context.stroke(arm, with: .color(.white.opacity(0.14)), lineWidth: 0.65)
      }

      let shell = Path { p in
        p.move(to: CGPoint(x: 8, y: 22))
        p.addCurve(
          to: CGPoint(x: 17, y: 8),
          control1: CGPoint(x: 9, y: 15), control2: CGPoint(x: 12, y: 10))
        p.addCurve(
          to: CGPoint(x: 33, y: 9),
          control1: CGPoint(x: 22, y: 5), control2: CGPoint(x: 29, y: 6))
        p.addCurve(
          to: CGPoint(x: 41, y: 22),
          control1: CGPoint(x: 38, y: 12), control2: CGPoint(x: 41, y: 17))
        p.addCurve(
          to: CGPoint(x: 32, y: 36),
          control1: CGPoint(x: 41, y: 29), control2: CGPoint(x: 37, y: 34))
        p.addCurve(
          to: CGPoint(x: 16, y: 35),
          control1: CGPoint(x: 27, y: 39), control2: CGPoint(x: 20, y: 38))
        p.addCurve(
          to: CGPoint(x: 8, y: 22),
          control1: CGPoint(x: 11, y: 32), control2: CGPoint(x: 8, y: 27))
        p.closeSubpath()
      }
      context.fill(shell, with: .color(AppTheme.accent))
      context.stroke(shell, with: .color(.white.opacity(0.2)), lineWidth: 0.7)

      let facet = Path { p in
        p.move(to: CGPoint(x: 10, y: 22))
        p.addLine(to: CGPoint(x: 18, y: 9))
        p.addLine(to: CGPoint(x: 24, y: 22))
        p.addLine(to: CGPoint(x: 17, y: 35))
        p.closeSubpath()
      }
      context.fill(facet, with: .color(.black.opacity(0.18)))

      // One luminous visor reads as intentional and technical at small sizes.
      let visor = Path(
        roundedRect: CGRect(x: 20, y: 18.5, width: 14, height: 3.5),
        cornerRadius: 1.75
      )
      context.fill(visor, with: .color(.white.opacity(0.88)))
      context.fill(
        Path(ellipseIn: CGRect(x: 30.5, y: 19.25, width: 2, height: 2)),
        with: .color(AppTheme.background.opacity(0.8))
      )

      let lowerDetail = Path { p in
        p.move(to: CGPoint(x: 20, y: 29))
        p.addLine(to: CGPoint(x: 29, y: 31))
      }
      context.stroke(lowerDetail, with: .color(.white.opacity(0.18)), lineWidth: 0.8)
    }
    .shadow(color: AppTheme.accent.opacity(0.2), radius: 4)
    .shadow(color: .black.opacity(0.34), radius: 3, x: -2, y: 3)
  }
}
