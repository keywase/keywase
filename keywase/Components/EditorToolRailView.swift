import SwiftUI

enum EditorTool: Hashable {
  case projects
  case media
  case text
  case graphics
  case audio
  case captions
  case smart

  var position: Int {
    switch self {
    case .projects: 0
    case .media: 1
    case .text: 2
    case .graphics: 3
    case .audio: 4
    case .captions: 5
    case .smart: 6
    }
  }
}

struct EditorToolRailView: View {
  let selectedTool: EditorTool?
  let onSelect: (EditorTool) -> Void

  var body: some View {

    VStack(spacing: 0) {

      ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 8) {

          toolbarButton(
            tool: .projects,
            icon: "square.grid.2x2"
          )

          toolbarButton(
            tool: .media,
            icon: "photo.on.rectangle.angled"
          )

          toolbarButton(
            tool: .text,
            icon: "textformat"
          )

          toolbarButton(
            tool: .graphics,
            icon: "square.on.circle"
          )

          toolbarButton(
            tool: .audio,
            icon: "waveform"
          )

          toolbarButton(
            tool: .captions,
            icon: "captions.bubble"
          )

          toolbarButton(
            tool: .smart,
            icon: "sparkles"
          )
        }
        .frame(maxWidth: .infinity)
      }
      .frame(maxHeight: .infinity)

      Rectangle()
        .fill(AppTheme.divider)
        .frame(
          width: 30,
          height: 1
        )
        .padding(.bottom, 12)

      utilityButton(
        icon: "person.crop.circle"
      )

      utilityButton(
        icon: "gearshape"
      )
    }
    .padding(.vertical, 18)
    .frame(width: 72)
    .background(AppTheme.surface)
  }
  private func toolbarButton(
    tool: EditorTool,
    icon: String
  ) -> some View {

    let isSelected = selectedTool == tool

    return Button {

      onSelect(tool)

    } label: {

      Image(systemName: icon)
        .font(
          .system(
            size: 16,
            weight: .regular
          )
        )
        .foregroundStyle(
          isSelected
            ? AppTheme.textPrimary
            : AppTheme.textSecondary
        )
        .frame(
          width: 40,
          height: 40
        )
        .background {

          if isSelected {

            RoundedRectangle(
              cornerRadius: 9,
              style: .continuous
            )
            .fill(
              AppTheme.surfaceSecondary
            )
          }
        }
        .overlay(
          alignment: .leading
        ) {

          if isSelected {

            Rectangle()
              .fill(AppTheme.accent)
              .frame(
                width: 2,
                height: 22
              )
              .offset(x: -8)
          }
        }
    }
    .buttonStyle(AppInteractiveButtonStyle())
    .appHoverHighlight()
  }

  private func utilityButton(
    icon: String
  ) -> some View {

    Button {

    } label: {

      Image(systemName: icon)
        .font(.system(size: 16))
        .foregroundStyle(
          AppTheme.textSecondary
        )
        .frame(
          width: 40,
          height: 40
        )
    }
    .buttonStyle(AppInteractiveButtonStyle())
    .disabled(true)
    .help("Not available in this prototype yet")
  }
}
