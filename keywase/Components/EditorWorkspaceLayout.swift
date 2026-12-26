import AppKit
import SwiftUI

/// Resize state stays here, so a divider drag doesn't reevaluate project workflows.
struct EditorWorkspaceLayout<EditingArea: View, Timeline: View>: View {
  @EnvironmentObject private var uiState: EditorUIState
  let editingArea: EditingArea
  let timeline: (CGFloat) -> Timeline
  @State private var timelineHeight: CGFloat = 260
  @State private var timelineResizeStartHeight: CGFloat?
  private let minimumTimelineHeight: CGFloat = 180
  private let maximumTimelineHeight: CGFloat = 560
  private let minimumEditingHeight: CGFloat = 300
  private let timelineDividerHeight: CGFloat = 8

  init(editingArea: EditingArea, @ViewBuilder timeline: @escaping (CGFloat) -> Timeline) {
    self.editingArea = editingArea
    self.timeline = timeline
  }

  var body: some View {
    GeometryReader { geometry in
      let resolvedHeight = constrainedTimelineHeight(
        uiState.isSketchMode ? minimumTimelineHeight : timelineHeight,
        availableHeight: geometry.size.height
      )
      VStack(spacing: 0) {
        editingArea
          .frame(height: max(0, geometry.size.height - resolvedHeight - timelineDividerHeight))
          .clipped()
        timelineResizeHandle(availableHeight: geometry.size.height)
        timeline(resolvedHeight)
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
    .onChange(of: uiState.mode) { _, _ in timelineResizeStartHeight = nil }
  }

  private func constrainedTimelineHeight(
    _ proposedHeight: CGFloat,
    availableHeight: CGFloat
  ) -> CGFloat {
    let upperLimit = max(
      minimumTimelineHeight,
      min(
        maximumTimelineHeight,
        availableHeight - minimumEditingHeight - timelineDividerHeight)
    )
    return min(upperLimit, max(minimumTimelineHeight, proposedHeight))
  }

  private func timelineResizeHandle(availableHeight: CGFloat) -> some View {
    Color.clear
      .frame(height: timelineDividerHeight)
      .contentShape(Rectangle())
      .overlay {
        Rectangle()
          .fill(AppTheme.divider)
          .frame(height: 1)
      }
      .onHover { isHovering in
        if isHovering && !uiState.isSketchMode {
          NSCursor.resizeUpDown.set()
        } else {
          NSCursor.arrow.set()
        }
      }
      .gesture(
        // The divider moves during resizing; screen coordinates stay stable.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
          .onChanged { value in
            guard !uiState.isSketchMode else { return }
            let startingHeight =
              timelineResizeStartHeight
              ?? constrainedTimelineHeight(
                timelineHeight, availableHeight: availableHeight
              )
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
              timelineResizeStartHeight = startingHeight
              timelineHeight = constrainedTimelineHeight(
                startingHeight - value.translation.height,
                availableHeight: availableHeight
              )
            }
          }
          .onEnded { _ in
            timelineResizeStartHeight = nil
          }
      )
      .accessibilityLabel("Resize Timeline")
      .allowsHitTesting(!uiState.isSketchMode)
      .help(
        uiState.isSketchMode
          ? "Exit Sketch Mode to resize the timeline" : "Drag to resize the timeline")
  }

}
