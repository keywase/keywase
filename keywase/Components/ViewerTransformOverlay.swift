import AppKit
import SwiftUI

/// Direct manipulation controls for the selected visual clip.
/// Gesture previews stay transient; each completed gesture creates one command.
struct ViewerTransformOverlay: View {
    @ObservedObject var controller: EditorTimelineController

    private enum Operation {
        case position
        case scale
        case rotation
    }

    @State private var gestureStartTransform: ClipTransform?
    @State private var activeOperation: Operation?
    @State private var showsVerticalGuide = false
    @State private var showsHorizontalGuide = false

    private let selectionInset: CGFloat = 10
    private let centerSnapDistance: CGFloat = 7

    private var transform: ClipTransform {
        controller.selectedClipForDisplay?.transform ?? .identity
    }

    var body: some View {
        GeometryReader { geometry in
            let canvasSize = geometry.size
            let selectionSize = CGSize(
                width: max(1, canvasSize.width - selectionInset * 2),
                height: max(1, canvasSize.height - selectionInset * 2)
            )

            ZStack {
                alignmentGuides

                selectionBox(
                    selectionSize: selectionSize,
                    canvasSize: canvasSize
                )

                if activeOperation != nil {
                    transformReadout
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: .infinity,
                            alignment: .topLeading
                        )
                        .padding(12)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name: "viewerTransformCanvas")
        }
        .onChange(of: controller.selectedClipID) { _, _ in
            resetGestureState()
        }
        .onDisappear {
            controller.cancelSelectedClipTransformInteraction()
            resetGestureState()
        }
    }

    private var alignmentGuides: some View {
        ZStack {
            Rectangle()
                .fill(AppTheme.accent.opacity(showsVerticalGuide ? 0.88 : 0))
                .frame(width: 1)

            Rectangle()
                .fill(AppTheme.accent.opacity(showsHorizontalGuide ? 0.88 : 0))
                .frame(height: 1)
        }
        .animation(.easeOut(duration: 0.08), value: showsVerticalGuide)
        .animation(.easeOut(duration: 0.08), value: showsHorizontalGuide)
        .allowsHitTesting(false)
    }

    private func selectionBox(
        selectionSize: CGSize,
        canvasSize: CGSize
    ) -> some View {
        let visibleScale = max(0.01, transform.scale)
        let inverseHandleScale = 1 / visibleScale

        return ZStack {
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .contentShape(Rectangle())
                .gesture(positionGesture(canvasSize: canvasSize))
                .onHover { isHovered in
                    (isHovered ? NSCursor.openHand : NSCursor.arrow).set()
                }

            Rectangle()
                .stroke(AppTheme.accent.opacity(0.95), lineWidth: 1 / visibleScale)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            scaleHandle
                .scaleEffect(inverseHandleScale)
                .offset(x: -5, y: -5)
                .highPriorityGesture(scaleGesture(canvasSize: canvasSize))
        }
        .overlay(alignment: .topTrailing) {
            scaleHandle
                .scaleEffect(inverseHandleScale)
                .offset(x: 5, y: -5)
                .highPriorityGesture(scaleGesture(canvasSize: canvasSize))
        }
        .overlay(alignment: .bottomLeading) {
            scaleHandle
                .scaleEffect(inverseHandleScale)
                .offset(x: -5, y: 5)
                .highPriorityGesture(scaleGesture(canvasSize: canvasSize))
        }
        .overlay(alignment: .bottomTrailing) {
            scaleHandle
                .scaleEffect(inverseHandleScale)
                .offset(x: 5, y: 5)
                .highPriorityGesture(scaleGesture(canvasSize: canvasSize))
        }
        .overlay(alignment: .top) {
            rotationControl
                .scaleEffect(inverseHandleScale, anchor: .bottom)
                .offset(y: -35)
                .highPriorityGesture(rotationGesture(canvasSize: canvasSize))
        }
        .frame(width: selectionSize.width, height: selectionSize.height)
        .scaleEffect(visibleScale)
        .rotationEffect(.degrees(transform.rotationDegrees))
        .offset(
            x: transform.positionX * canvasSize.width,
            y: transform.positionY * canvasSize.height
        )
    }

    private var scaleHandle: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(AppTheme.textPrimary)
            .frame(width: 10, height: 10)
            .overlay {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(AppTheme.accent, lineWidth: 1.5)
            }
            .contentShape(Rectangle().inset(by: -6))
            .onHover { isHovered in
                (isHovered ? NSCursor.crosshair : NSCursor.arrow).set()
            }
    }

    private var rotationControl: some View {
        VStack(spacing: 0) {
            Circle()
                .fill(AppTheme.textPrimary)
                .frame(width: 11, height: 11)
                .overlay {
                    Circle().stroke(AppTheme.accent, lineWidth: 1.5)
                }
                .contentShape(Circle().inset(by: -7))

            Rectangle()
                .fill(AppTheme.accent.opacity(0.9))
                .frame(width: 1, height: 24)
        }
        .onHover { isHovered in
            (isHovered ? NSCursor.crosshair : NSCursor.arrow).set()
        }
    }

    private func positionGesture(canvasSize: CGSize) -> some Gesture {
        DragGesture(
            minimumDistance: 1,
            coordinateSpace: .named("viewerTransformCanvas")
        )
        .onChanged { value in
            let start = beginGesture(.position)
            guard canvasSize.width > 0, canvasSize.height > 0 else { return }

            var next = start
            next.positionX = start.positionX
                + Double(value.translation.width / canvasSize.width)
            next.positionY = start.positionY
                + Double(value.translation.height / canvasSize.height)

            let horizontalDistance = abs(
                CGFloat(next.positionX) * canvasSize.width
            )
            let verticalDistance = abs(
                CGFloat(next.positionY) * canvasSize.height
            )
            showsVerticalGuide = horizontalDistance <= centerSnapDistance
            showsHorizontalGuide = verticalDistance <= centerSnapDistance

            if showsVerticalGuide { next.positionX = 0 }
            if showsHorizontalGuide { next.positionY = 0 }

            NSCursor.closedHand.set()
            controller.previewSelectedClipTransform(next)
        }
        .onEnded { _ in
            finishGesture(actionName: "Position Clip")
        }
    }

    private func scaleGesture(canvasSize: CGSize) -> some Gesture {
        DragGesture(
            minimumDistance: 1,
            coordinateSpace: .named("viewerTransformCanvas")
        )
        .onChanged { value in
            let start = beginGesture(.scale)
            let center = transformedCenter(
                for: start,
                canvasSize: canvasSize
            )
            let startingDistance = distance(
                from: value.startLocation,
                to: center
            )
            guard startingDistance > 1 else { return }

            let currentDistance = distance(from: value.location, to: center)
            var next = start
            next.scale = start.scale * Double(currentDistance / startingDistance)
            controller.previewSelectedClipTransform(next)
        }
        .onEnded { _ in
            finishGesture(actionName: "Scale Clip")
        }
    }

    private func rotationGesture(canvasSize: CGSize) -> some Gesture {
        DragGesture(
            minimumDistance: 1,
            coordinateSpace: .named("viewerTransformCanvas")
        )
        .onChanged { value in
            let start = beginGesture(.rotation)
            let center = transformedCenter(
                for: start,
                canvasSize: canvasSize
            )
            let startingAngle = angle(from: center, to: value.startLocation)
            let currentAngle = angle(from: center, to: value.location)
            let delta = shortestAngle(from: startingAngle, to: currentAngle)

            var proposedRotation = start.rotationDegrees + delta
            let snappedRotation = (proposedRotation / 15).rounded() * 15
            if abs(proposedRotation - snappedRotation) <= 1.5 {
                proposedRotation = snappedRotation
            }

            var next = start
            next.rotationDegrees = proposedRotation
            controller.previewSelectedClipTransform(next)
        }
        .onEnded { _ in
            finishGesture(actionName: "Rotate Clip")
        }
    }

    private var transformReadout: some View {
        Text(readoutText)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(AppTheme.textPrimary)
            .padding(.horizontal, 9)
            .frame(height: 25)
            .background(AppTheme.chrome.opacity(0.92))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(AppTheme.divider, lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var readoutText: String {
        switch activeOperation {
        case .position:
            return String(
                format: "X %.1f%%   Y %.1f%%",
                transform.positionX * 100,
                transform.positionY * 100
            )
        case .scale:
            return String(format: "SCALE %.1f%%", transform.scale * 100)
        case .rotation:
            return String(format: "ROTATION %.1f°", transform.rotationDegrees)
        case nil:
            return ""
        }
    }

    private func beginGesture(_ operation: Operation) -> ClipTransform {
        if let gestureStartTransform {
            return gestureStartTransform
        }

        let start = controller.selectedClip?.transform ?? .identity
        gestureStartTransform = start
        activeOperation = operation
        controller.beginSelectedClipTransformInteraction()
        return start
    }

    private func finishGesture(actionName: String) {
        guard gestureStartTransform != nil else { return }
        controller.commitSelectedClipTransformInteraction(
            actionName: actionName
        )
        resetGestureState()
    }

    private func resetGestureState() {
        gestureStartTransform = nil
        activeOperation = nil
        showsVerticalGuide = false
        showsHorizontalGuide = false
        NSCursor.arrow.set()
    }

    private func transformedCenter(
        for transform: ClipTransform,
        canvasSize: CGSize
    ) -> CGPoint {
        CGPoint(
            x: canvasSize.width / 2
                + CGFloat(transform.positionX) * canvasSize.width,
            y: canvasSize.height / 2
                + CGFloat(transform.positionY) * canvasSize.height
        )
    }

    private func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }

    private func angle(from center: CGPoint, to point: CGPoint) -> Double {
        atan2(point.y - center.y, point.x - center.x) * 180 / .pi
    }

    private func shortestAngle(from start: Double, to end: Double) -> Double {
        var delta = end - start
        while delta > 180 { delta -= 360 }
        while delta < -180 { delta += 360 }
        return delta
    }
}
