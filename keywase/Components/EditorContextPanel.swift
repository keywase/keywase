import SwiftUI

struct EditorContextPanel<Content: View>: View {
  let title: String
  let content: Content

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text(title).font(AppTheme.Typography.panelTitle)
        Spacer()
        Button {
        } label: {
          Image(systemName: "ellipsis")
            .font(AppTheme.Typography.body)
            .foregroundStyle(AppTheme.textSecondary)
        }
        .buttonStyle(AppInteractiveButtonStyle())
        .disabled(true)
        .help("More panel options are not available yet")
      }
      .padding(.horizontal, 16)
      .frame(height: 48)
      Divider().overlay(AppTheme.divider)
      ScrollView { content.padding(16) }
    }
    .frame(width: 240)
    .background(AppTheme.chrome)
  }
}
