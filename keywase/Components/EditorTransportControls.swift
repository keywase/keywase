import SwiftUI

struct EditorTransportControls: View {
  @EnvironmentObject private var uiState: EditorUIState
  @ObservedObject var previewController: MediaPlaybackController
  let togglePlayback: () -> Void
  let seek: (Double) -> Void

  var body: some View {
    HStack {

      Text(previewController.timecode)
        .font(AppTheme.Typography.timecode)
        .foregroundStyle(uiState.isSketchMode ? AppTheme.Studio.secondary : AppTheme.textSecondary)

      Spacer()

      HStack(spacing: 24) {

        Button {
          seek(0)
        } label: {

          Image(
            systemName: "backward.end.fill"
          )
          .frame(width: 28, height: 28)
        }
        .buttonStyle(AppInteractiveButtonStyle())
        .appHoverHighlight()

        Button {
          togglePlayback()
        } label: {

          Image(
            systemName: previewController.isPlaying
              ? "pause.fill"
              : "play.fill"
          )
          .foregroundStyle(Color.white)
          .frame(
            width: 38,
            height: 38
          )
          .background(
            AppTheme.accent.opacity(
              previewController.canPlay
                ? 1 : 0.45
            )
          )
          .clipShape(Circle())
        }
        .disabled(!previewController.canPlay)
        .buttonStyle(AppInteractiveButtonStyle())
        .appHoverHighlight(cornerRadius: 19)

        Button {
          seek(previewController.duration)
        } label: {

          Image(
            systemName: "forward.end.fill"
          )
          .frame(width: 28, height: 28)
        }
        .buttonStyle(AppInteractiveButtonStyle())
        .appHoverHighlight()
      }

      Spacer()

      HStack(spacing: 18) {

        Image(systemName: "rectangle.on.rectangle")

        Image(systemName: "speaker.wave.2")

        Image(systemName: "ellipsis")
      }
      .foregroundStyle(uiState.isSketchMode ? AppTheme.Studio.secondary : AppTheme.textSecondary)
    }
    .font(.system(size: 12))
    .foregroundStyle(uiState.isSketchMode ? AppTheme.Studio.text : AppTheme.textPrimary)
    .padding(.horizontal, 24)
    .frame(height: uiState.isSketchMode ? 40 : 58)

  }
}
