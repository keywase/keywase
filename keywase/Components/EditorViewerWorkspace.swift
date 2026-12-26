import SwiftUI

struct EditorViewerWorkspace<ExportControls: View>: View {
  @EnvironmentObject private var uiState: EditorUIState
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let selectedMedia: MediaAsset?
  let timelineController: EditorTimelineController
  let previewController: MediaPlaybackController
  let sketchController: SketchController
  @ObservedObject var aiCommandController: AICommandController
  let isTimelineContext: Bool
  let isCompositionReady: Bool
  let projectSettings: ProjectSettings
  let exportButton: ExportControls
  let enterCreativeMode: (CreativeTool) -> Void
  let exitCreativeMode: () -> Void
  let onShowSelection: () -> Void
  let togglePlayback: () -> Void
  let seek: (Double) -> Void
  let submitAICommand: (String) -> Void
  let reviewAIProposal: () -> Void
  let applyAIProposal: () -> Void
  @State private var showsStudioDesigns = true

  var body: some View {

    VStack(spacing: 0) {

      // Viewer Header
      HStack(spacing: 14) {

        Text(uiState.isSketchMode ? "Sketch" : "Viewer")
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(uiState.isSketchMode ? AppTheme.Studio.text : AppTheme.textPrimary)

        Text(viewerStatus)
          .font(AppTheme.Typography.detail)
          .foregroundStyle(uiState.isSketchMode ? AppTheme.Studio.secondary : AppTheme.textSecondary)
          .lineLimit(1)

        Spacer()

        if uiState.isSketchMode {
          Button(action: exitCreativeMode) {
            Label("Back to Edit", systemImage: "xmark.circle")
              .font(AppTheme.Typography.control)
              .foregroundStyle(AppTheme.Studio.secondary)
              .padding(.horizontal, 8)
              .frame(height: 30)
          }
          .buttonStyle(AppInteractiveButtonStyle())
          .appHoverHighlight()
          .keyboardShortcut(.escape, modifiers: [])
          .help("Return to editing (Escape)")
        } else {
          Text("Fit")
            .font(.system(size: 11))
            .foregroundStyle(AppTheme.textSecondary)

          Button {
            enterCreativeMode(.pencil)
          } label: {
            Image(systemName: "pencil.tip")
              .font(.system(size: 14))
              .foregroundStyle(AppTheme.textSecondary)
              .frame(width: 30, height: 30)
          }
          .buttonStyle(AppInteractiveButtonStyle())
          .appHoverHighlight()
          .accessibilityLabel("Enter Sketch Mode")
          .help("Enter Sketch Mode")
        }

        exportButton.environment(\.colorScheme, .dark)
      }
      .padding(.horizontal, 20)
      .frame(height: 46)

      if uiState.isSketchMode {
        ZStack(alignment: .top) {
          StudioStageBackground()
          previewCanvas

          VStack(spacing: 0) {
            SketchStudioTools(sketch: sketchController, timeline: timelineController, playback: previewController,
                isReady: isTimelineContext && isCompositionReady, canvasWidth: Double(projectSettings.canvasWidth),
                onShowSelection: onShowSelection, showsDesigns: $showsStudioDesigns)
              .fixedSize(horizontal: false, vertical: true)
              .padding(.horizontal, 12).padding(.top, 10)
            Spacer(minLength: 0)
            if showsStudioDesigns {
              StudioDesignShelf(sketch: sketchController, timeline: timelineController,
                  canvasWidth: Double(projectSettings.canvasWidth), onShowSelection: onShowSelection)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
          }
        }
        .clipped()

        EditorTransportControls(previewController: previewController, togglePlayback: togglePlayback, seek: seek)
          .background(AppTheme.Studio.surface)
      } else {
        previewCanvas
          .padding(.horizontal, 20)
        EditorTransportControls(previewController: previewController, togglePlayback: togglePlayback, seek: seek)
        AICommandBar(
          controller: aiCommandController,
          enterSketchMode: { enterCreativeMode(.pencil) },
          submit: submitAICommand
        )
          .transition(.opacity)
          .padding(.horizontal, 20)
          .padding(.bottom, 14)
      }
    }
    .frame(
      maxWidth: .infinity,
      maxHeight: .infinity
    )
  }

  private var previewCanvas: some View {
    EditorPreviewCanvas(
      timelineController: timelineController,
      selectedMedia: selectedMedia,
      previewController: previewController,
      sketchController: sketchController,
      isTimelineContext: isTimelineContext,
      isCompositionReady: isCompositionReady,
      projectSettings: projectSettings
    )
  }

  private var viewerStatus: String {
    guard let selectedMedia else {
      return "Program  •  4K  •  25 fps"
    }

    return "\(selectedMedia.typeLabel)  •  \(selectedMedia.name)"
  }

}
