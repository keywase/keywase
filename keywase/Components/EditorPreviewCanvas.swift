import SwiftUI

/// Clip display updates stop at the canvas rather than refreshing the tool rail.
struct EditorPreviewCanvas: View {
  @EnvironmentObject private var uiState: EditorUIState
  @ObservedObject var timelineController: EditorTimelineController
  let selectedMedia: MediaAsset?
  @ObservedObject var previewController: MediaPlaybackController
  let sketchController: SketchController
  let isTimelineContext: Bool
  let isCompositionReady: Bool
  let projectSettings: ProjectSettings

  var body: some View {
    GeometryReader { geometry in
      let glowInset: CGFloat = 0
      let aspect = Double(projectSettings.canvasWidth) / Double(max(1, projectSettings.canvasHeight))
      let canvasWidth = min(
        max(0, geometry.size.width - glowInset),
        max(0, geometry.size.height - glowInset) * aspect
      )
      ZStack(alignment: .bottomLeading) {
        RoundedRectangle(cornerRadius: uiState.isSketchMode ? 2 : 12, style: .continuous)
          .fill(Color.black)

        MediaPreviewView(
          asset: selectedMedia,
          playback: previewController,
          clipTransform: selectedClipTransform,
          timelineReferenceTransform: isTimelineContext && canDirectlyTransformSelectedMedia
            ? timelineController.selectedClip?.transform : nil
        )
        .clipShape(
          RoundedRectangle(cornerRadius: uiState.isSketchMode ? 2 : 12, style: .continuous)
        )

        if canDirectlyTransformSelectedMedia && !uiState.isSketchMode {
          ViewerTransformOverlay(controller: timelineController)
        }

        SketchCanvasOverlay(
          controller: sketchController,
          playback: previewController,
          tool: uiState.creativeTool,
          isTimelineContext: isTimelineContext && previewController.isTimelinePlayback,
          isInputEnabled: uiState.isSketchMode && uiState.creativeTool != .motionPath
            && previewController.canPlay && isCompositionReady,
          projectCanvasWidth: Double(projectSettings.canvasWidth),
          framesPerSecond: projectSettings.framesPerSecond
        )
      }
      .frame(width: canvasWidth, height: canvasWidth / aspect)
      .clipped()
      .overlay {
        RoundedRectangle(cornerRadius: uiState.isSketchMode ? 2 : 12, style: .continuous)
          .strokeBorder(
            uiState.isSketchMode ? AppTheme.Creative.previewBorder : Color.clear,
            lineWidth: 1
          )
          .shadow(
            color: uiState.isSketchMode ? AppTheme.Creative.glow : Color.clear,
            radius: uiState.isSketchMode ? 14 : 0
          )
          .allowsHitTesting(false)
      }
      .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
    }
  }

  private var selectedClipTransform: ClipTransform {
    guard let selectedClip = timelineController.selectedClipForDisplay,
      selectedClip.mediaID == selectedMedia?.id
    else {
      return .identity
    }
    return selectedClip.transform
  }

  private var canDirectlyTransformSelectedMedia: Bool {
    if isTimelineContext, let clip = timelineController.selectedClip {
      guard previewController.currentTime >= clip.startTime,
            previewController.currentTime < clip.startTime + clip.duration else { return false }
    }
    guard let selectedMedia,
      timelineController.selectedClipID != nil,
      timelineController.selectedClip?.mediaID == selectedMedia.id
    else {
      return false
    }

    switch selectedMedia.kind {
    case .image, .video:
      return true
    case .audio, .unsupported:
      return false
    }
  }

  private var lowerThirdPreview: some View {

    HStack(spacing: 14) {

      Rectangle()
        .fill(AppTheme.accent)
        .frame(
          width: 4,
          height: 38
        )

      VStack(
        alignment: .leading,
        spacing: 3
      ) {

        Text("Dr. Ayman Khaled")
          .font(
            .system(
              size: 14,
              weight: .semibold
            )
          )

        Text("Energy Infrastructure Analyst")
          .font(.system(size: 10))
          .foregroundStyle(
            AppTheme.textSecondary
          )
      }

      Spacer()
    }
    .padding(.horizontal, 14)
    .frame(
      width: 330,
      height: 62
    )
    .background(
      AppTheme.surface.opacity(0.94)
    )
    .overlay {

      RoundedRectangle(
        cornerRadius: 8
      )
      .stroke(
        AppTheme.accent,
        lineWidth: 1
      )
    }
    .clipShape(
      RoundedRectangle(
        cornerRadius: 8,
        style: .continuous
      )
    )
  }

}
