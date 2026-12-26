import SwiftUI

/// Preview first, commit explicitly. Library designs never require a sketch.
struct LowerThirdSuggestions: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var sketch: SketchController
    let time: Double
    var canvasWidth: Double = 3840
    var initialStyle: LowerThirdStyle = .editorial
    let onCreated: () -> Void
    @State private var name = "Your name"
    @State private var subtitle = "Your role or description"
    @State private var selected: LowerThirdStyle = .editorial
    @State private var useSketch = false
    @State private var replaceText = true
    @State private var previewStart = Date()
    @State private var previewDocument = SketchDocument()
    @State private var error: String?
    private var source: [SketchElement] { sketch.lowerThirdSource(at: time) }
    private var intent: SketchLayoutIntent? { SketchLayoutIntent.interpret(source) }
    private var reusableText: SketchElement? {
        guard let text = sketch.selectedElement, text.kind == .text,
              text.graphicID == nil, !text.isLocked else { return nil }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Lower Third Library").font(.title2.weight(.semibold))
                    Text("10 editable designs · choose, personalize, then add")
                        .font(.callout).foregroundStyle(AppTheme.Studio.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    TimelineView(.animation(minimumInterval: 1 / 25, paused: reduceMotion)) { context in
                        SketchMotionPreview(document: previewDocument,
                            currentTime: reduceMotion ? 2 : context.date.timeIntervalSince(previewStart).truncatingRemainder(dividingBy: 6),
                            projectCanvasWidth: canvasWidth)
                    }
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(height: 224)
                    .background(AppTheme.background, in: RoundedRectangle(cornerRadius: 12))
                    .allowsHitTesting(false)
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(selected.title).font(.headline)
                            Text(selected.detail).font(.caption).foregroundStyle(AppTheme.Studio.secondary)
                        }
                        Spacer()
                        Button("Replay") { previewStart = Date() }.disabled(reduceMotion)
                    }
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 12) {
                    Text("CONTENT").font(.caption.weight(.semibold))
                    TextField("Name", text: $name).textFieldStyle(.roundedBorder)
                    TextField("Description", text: $subtitle).textFieldStyle(.roundedBorder)
                    if reusableText != nil {
                        Toggle("Replace selected text", isOn: $replaceText).font(.caption)
                    }
                    Divider()
                    Toggle("Use sketch layout", isOn: $useSketch).disabled(intent == nil)
                    Text(useSketch ? (intent?.summary ?? "Layout unavailable")
                         : "Optional: one rectangle + one line. Limited geometry matching, not AI sketch conversion.")
                        .font(.caption).foregroundStyle(AppTheme.Studio.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let error { Text(error).font(.caption).foregroundStyle(.red) }
                    Button {
                        let didCreate = sketch.createLowerThird(style: selected, title: name, subtitle: subtitle,
                            time: time, canvasWidth: canvasWidth, useSketchLayout: useSketch,
                            replacingTextID: replaceText ? reusableText?.id : nil)
                        if didCreate { dismiss(); onCreated() }
                        else { error = "The sketch changed. Disable Use sketch layout to add this design." }
                    } label: {
                        Label("Add to Graphics", systemImage: "plus")
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                    }.buttonStyle(.borderedProminent).tint(AppTheme.accent)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.frame(width: 255)
            }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                    ForEach(LowerThirdStyle.allCases) { style in
                        Button { selected = style } label: {
                            LowerThirdStyleCard(style: style, selected: selected == style)
                        }.buttonStyle(.plain).accessibilityAddTraits(selected == style ? .isSelected : [])
                    }
                }
            }.frame(height: 236)
        }
        .padding(24).frame(width: 890)
        .background(AppTheme.Studio.background).foregroundStyle(AppTheme.Studio.text)
        .environment(\.colorScheme, .dark)
        .onAppear {
            selected = initialStyle
            if let text = reusableText?.textContent?.text { name = text }
            refreshPreview()
        }
        .onChange(of: selected) { _, _ in refreshPreview() }
        .onChange(of: name) { _, _ in refreshPreview(restart: false) }
        .onChange(of: subtitle) { _, _ in refreshPreview(restart: false) }
        .onChange(of: useSketch) { _, _ in refreshPreview() }
    }

    private func refreshPreview(restart: Bool = true) {
        previewDocument = SketchDocument(elements: LowerThirdBuilder.build(style: selected,
            source: useSketch ? source : [], title: name, subtitle: subtitle, start: 0, duration: 5,
            canvasWidth: canvasWidth))
        if restart { previewStart = Date() }
    }
}

struct LowerThirdStyleCard: View {
    let style: LowerThirdStyle
    var selected = false
    @State private var thumbnail = SketchDocument()
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SketchMotionPreview(document: thumbnail, currentTime: 2, projectCanvasWidth: 1920)
                .frame(height: 64).background(AppTheme.Studio.canvas, in: RoundedRectangle(cornerRadius: 5))
                .allowsHitTesting(false)
            HStack {
                Text(style.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.Studio.highlight) }
            }
        }
        .padding(8).background(selected ? AppTheme.Studio.selection : AppTheme.Studio.surface,
                               in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? AppTheme.Studio.highlight : AppTheme.Studio.border))
        .foregroundStyle(AppTheme.Studio.text).contentShape(Rectangle())
        .onAppear {
            let box = SketchElement(kind: .rectangle,
                points: [SketchPoint(x: 0.08, y: 0.18), SketchPoint(x: 0.92, y: 0.82)],
                style: SketchStyle(strokeColor: SketchColor(red: 0.64, green: 0.06, blue: 0.1)))
            thumbnail = SketchDocument(elements: LowerThirdBuilder.build(style: style, source: [box],
                title: "Alex Morgan", subtitle: "Creative director", start: 0, duration: 5, canvasWidth: 1920))
        }
    }
}
