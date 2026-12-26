import SwiftUI

/// The studio is a different workspace, not a permanent properties sidebar.
struct SketchStudioTools: View {
    @EnvironmentObject private var uiState: EditorUIState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var sketch: SketchController
    let timeline: EditorTimelineController
    let playback: MediaPlaybackController
    let isReady: Bool
    let canvasWidth: Double
    let onShowSelection: () -> Void
    @Binding var showsDesigns: Bool
    @State private var showsProperties = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(CreativeTool.allCases.filter { $0 != .motionPath }) { tool in
                let selected = uiState.creativeTool == tool
                Button {
                    sketch.activate(tool: tool)
                    if tool != .select { sketch.select(nil) }
                    uiState.enterSketchMode(tool: tool)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tool.icon).font(.system(size: 15, weight: .medium))
                        Text(tool.title).font(.system(size: 9.5, weight: .medium))
                    }
                    .frame(width: 52, height: 40)
                    .foregroundStyle(selected ? AppTheme.Studio.text : AppTheme.Studio.secondary)
                    .background(selected ? AppTheme.Studio.selection : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(alignment: .bottom) {
                        if selected {
                            Capsule().fill(AppTheme.Studio.highlight).frame(width: 18, height: 2)
                                .padding(.bottom, 2)
                        }
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).help(tool.title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Divider().frame(height: 26).padding(.horizontal, 5)
            Button {
                withAnimation(EditorMotionTokens.mode(reduceMotion: reduceMotion)) { showsDesigns.toggle() }
            } label: {
                Label("Lower Thirds", systemImage: "rectangle.grid.1x2")
                    .padding(.horizontal, 9).frame(height: 34)
                    .background(showsDesigns ? AppTheme.Studio.selection : .clear, in: RoundedRectangle(cornerRadius: 4))
            }.buttonStyle(.plain)
            Spacer(minLength: 0)
            Button { sketch.undo() } label: { Image(systemName: "arrow.uturn.backward").frame(width: 28, height: 32) }
                .disabled(!sketch.canUndo).help("Undo")
            Button { showsProperties.toggle() } label: {
                Label(sketch.selectedElement == nil ? "Layers" : "Edit Selected", systemImage: "slider.horizontal.3")
                    .padding(.horizontal, 9).frame(height: 34)
                    .background(AppTheme.Studio.raised, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(AppTheme.Studio.border))
            }.buttonStyle(.plain)
                .popover(isPresented: $showsProperties, arrowEdge: .bottom) {
                    CreativeToolPalette(sketch: sketch, isTimelineReady: isReady,
                        currentTime: timeline.playheadTime, timelineDuration: playback.duration,
                        projectCanvasWidth: canvasWidth, inspectorOnly: true, onShowSelection: onShowSelection)
                        .frame(height: 510).environment(\.colorScheme, .dark)
                }
        }
        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
        .foregroundStyle(AppTheme.Studio.text)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(AppTheme.Studio.surface.opacity(0.97), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(AppTheme.Studio.border))
        .shadow(color: .black.opacity(0.38), radius: 10, y: 4)
        .onAppear { sketch.activate(tool: uiState.creativeTool) }
    }
}

struct StudioDesignShelf: View {
    @EnvironmentObject private var uiState: EditorUIState
    let sketch: SketchController
    let timeline: EditorTimelineController
    let canvasWidth: Double
    let onShowSelection: () -> Void
    @State private var selectedStyle: LowerThirdStyle?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Lower Thirds").font(.system(size: 11, weight: .semibold))
                Spacer()
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(LowerThirdStyle.allCases) { style in
                        Button { selectedStyle = style } label: {
                            LowerThirdStyleCard(style: style).frame(width: 142)
                        }.buttonStyle(.plain).help(style.detail)
                    }
                }
            }.scrollIndicators(.hidden)
        }
        .foregroundStyle(AppTheme.Studio.text)
        .padding(10)
        .frame(height: 116)
        .background(AppTheme.Studio.surface.opacity(0.98))
        .overlay(alignment: .top) { Rectangle().fill(AppTheme.Studio.border).frame(height: 1) }
        .sheet(item: $selectedStyle) { style in
            LowerThirdSuggestions(sketch: sketch, time: timeline.playheadTime, canvasWidth: canvasWidth,
                initialStyle: style, onCreated: {
                    sketch.activate(tool: .select)
                    uiState.enterSketchMode(tool: .select)
                    onShowSelection()
                })
        }
    }
}

struct StudioStageBackground: View {
    var body: some View {
        AppTheme.Studio.canvas
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
