import AppKit
import SwiftUI

struct CreativeToolPalette: View {
    @EnvironmentObject private var uiState: EditorUIState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var sketch: SketchController
    let isTimelineReady: Bool
    let currentTime: TimeInterval
    let timelineDuration: TimeInterval
    var projectCanvasWidth: Double = 3840
    var inspectorOnly = false
    let onShowSelection: () -> Void
    @State private var revealed = false
    @State private var showsSuggestions = false
    @State private var showsAppearance = true

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                paletteHeader
                if !inspectorOnly {
                workflowStatus
                sectionLabel("01 / DRAW YOUR LAYOUT")
                toolGrid
                Button {
                    showsSuggestions = true
                } label: {
                    Label("Lower Third Library · 10 designs", systemImage: "rectangle.3.group")
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                }
                .buttonStyle(.borderedProminent).tint(AppTheme.accent)
                .disabled(!isTimelineReady || sketch.isDrawing)
                .sheet(isPresented: $showsSuggestions) {
                    LowerThirdSuggestions(sketch: sketch, time: currentTime, canvasWidth: projectCanvasWidth) {
                        uiState.enterSketchMode(tool: .select)
                        onShowSelection()
                    }
                }
                Divider().overlay(AppTheme.Creative.border)
                }

                Text(guidance)
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                sectionLabel("DESIGN & MOTION")
                propertyControls
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(sketch.isDrawing || sketch.selectedElement?.isLocked == true)
                    .padding(12)
                    .background(AppTheme.Creative.card, in: RoundedRectangle(cornerRadius: 8))

                Divider().overlay(AppTheme.Creative.border)
                layerPanel

                Text("Editable graphics · saved with project")
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
        }
        .scrollIndicators(.hidden)
        .frame(width: 296)
        .frame(maxHeight: .infinity)
        .background(AppTheme.Creative.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.Creative.border, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onAppear {
            sketch.activate(tool: uiState.creativeTool)
            revealed = true
        }
        .onDisappear { revealed = false }
        .onChange(of: sketch.selectedGraphicID) { _, group in showsAppearance = group == nil }
    }

    private var paletteHeader: some View {
        HStack {
            Label(inspectorOnly ? "SELECTION & LAYERS" : "SKETCH STUDIO", systemImage: "pencil.and.outline")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)

            Spacer()

            HStack(spacing: 2) {
                compactButton("arrow.uturn.backward", help: "Undo", disabled: !sketch.canUndo) {
                    sketch.undo()
                }
                compactButton("arrow.uturn.forward", help: "Redo", disabled: !sketch.canRedo) {
                    sketch.redo()
                }
            }
        }
    }

    private var toolGrid: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(CreativeTool.allCases.filter { $0 != .motionPath }.enumerated()), id: \.element.id) { index, tool in
                toolButton(tool)
                    .opacity(revealed ? 1 : 0)
                    .offset(x: revealed || reduceMotion ? 0 : 8)
                    .animation(
                        EditorMotionTokens.palette(reduceMotion: reduceMotion)?
                            .delay(Double(index) * EditorMotionTokens.toolStagger),
                        value: revealed
                    )
            }
        }
    }

    private var workflowStatus: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(sketch.selectedGraphicID == nil ? "Layout draft" : "Editable motion design",
                  systemImage: sketch.selectedGraphicID == nil ? "square.dashed" : "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Creative.accent)
            Text(sketch.selectedGraphicID == nil
                ? "Draw one panel + a nearby rule. Their position and proportions guide the design."
                : "Select its Graphics clip to edit text, color and timing. Undo restores the original drawing.")
                .font(AppTheme.Typography.detail).foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.Creative.card, in: RoundedRectangle(cornerRadius: 8))
    }

    private func toolButton(_ tool: CreativeTool) -> some View {
        let selected = uiState.creativeTool == tool

        return Button {
            withAnimation(EditorMotionTokens.palette(reduceMotion: reduceMotion)) {
                sketch.activate(tool: tool)
                if tool != .select { sketch.select(nil) }
                uiState.enterSketchMode(tool: tool)
            }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: tool.icon)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(selected ? AppTheme.Creative.accent : AppTheme.textSecondary)

                Text(tool.title)
                    .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(selected ? AppTheme.textPrimary : AppTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 58)
            .background(
                selected ? AppTheme.Creative.activeToolFill : Color.clear,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        selected ? AppTheme.Creative.activeToolBorder : Color.clear,
                        lineWidth: 1
                    )
                    .shadow(
                        color: selected ? AppTheme.Creative.activeToolGlow : Color.clear,
                        radius: 7
                    )
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(AppInteractiveButtonStyle())
        .appHoverHighlight(cornerRadius: 9)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(tool.title)
    }

    @ViewBuilder
    private var propertyControls: some View {
        if uiState.creativeTool == .motionPath {
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("MOTION PATH")
                Text("The vector foundation is ready. Motion-path authoring will use these elements in the next engine step.")
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        } else if uiState.creativeTool == .select && sketch.selectedElement == nil {
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("PROPERTIES")
                Text("Click an element in the preview or Layers to edit it.")
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        } else {
            VStack(alignment: .leading, spacing: 13) {
                if sketch.selectedGraphicID != nil {
                    sectionLabel("LOWER THIRD")
                    TextField("Name", text: Binding(
                        get: { sketch.selectedGraphicMembers.first { $0.role == "title" }?.textContent?.text ?? "" },
                        set: { sketch.setGraphicText(role: "title", text: $0) }
                    )).textFieldStyle(.roundedBorder)
                    TextField("Description", text: Binding(
                        get: { sketch.selectedGraphicMembers.first { $0.role == "subtitle" }?.textContent?.text ?? "" },
                        set: { sketch.setGraphicText(role: "subtitle", text: $0) }
                    )).textFieldStyle(.roundedBorder)
                    ColorPicker("Accent", selection: Binding(
                        get: { swiftUIColor(sketch.selectedGraphicMembers.first { $0.role == "accent" }?.style.fillColor ?? SketchColor()) },
                        set: { sketch.setGraphicAccent(sketchColor($0)) }
                    ), supportsOpacity: false)
                    Divider()
                }
                DisclosureGroup("Appearance & typography", isExpanded: $showsAppearance) {
                VStack(alignment: .leading, spacing: 13) {
                sectionLabel(sketch.selectedElement == nil ? "NEW ELEMENT" : "SELECTED ELEMENT")

                ColorPicker(
                    sketch.selectedElement?.kind == .text ? "Text Color" : "Stroke",
                    selection: strokeColorBinding,
                    supportsOpacity: false
                )

                if sketch.selectedElement?.kind == .text {
                    TextField("Text", text: Binding(
                        get: { sketch.selectedElement?.textContent?.text ?? "Text" },
                        set: sketch.setText
                    ))
                    .textFieldStyle(.roundedBorder)

                    valueSlider(
                        title: "Font Size",
                        value: Binding(
                            get: { sketch.selectedElement?.textContent?.fontSize ?? 96 },
                            set: sketch.setFontSize
                        ),
                        range: 12...500,
                        step: 1,
                        valueText: "\(Int(sketch.selectedElement?.textContent?.fontSize ?? 96)) px"
                    )
                }

                if supportsFill {
                    Toggle("Fill", isOn: Binding(
                        get: { sketch.inspectedStyle.isFillEnabled },
                        set: sketch.setFillEnabled
                    ))
                    if sketch.inspectedStyle.isFillEnabled {
                        ColorPicker("Fill Color", selection: fillColorBinding, supportsOpacity: false)
                    }
                }

                valueSlider(
                    title: "Thickness",
                    value: Binding(get: { sketch.inspectedStyle.thickness }, set: sketch.setThickness),
                    range: 1...160,
                    step: 1,
                    valueText: "\(Int(sketch.inspectedStyle.thickness)) px"
                )

                valueSlider(
                    title: "Opacity",
                    value: Binding(get: { sketch.inspectedStyle.opacity }, set: sketch.setOpacity),
                    range: 0.05...1,
                    step: 0.01,
                    valueText: "\(Int((sketch.inspectedStyle.opacity * 100).rounded()))%"
                )

                }
                .padding(.top, 8)
                }

                if sketch.selectedElement != nil {
                    Divider().overlay(AppTheme.Creative.border)
                    motionControls
                }

                Divider().overlay(AppTheme.Creative.border)

                timeField(
                    "Start",
                    value: Binding(get: { sketch.inspectedStartTime }, set: sketch.setStartTime)
                )
                timeField(
                    "Duration",
                    value: Binding(get: { sketch.inspectedDuration }, set: sketch.setDuration)
                )
            }
            .font(AppTheme.Typography.detail)
            .foregroundStyle(AppTheme.textSecondary)
            .tint(AppTheme.Creative.accent)
        }
    }

    private var motionControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("MOTION GRAPHIC")

            Picker("Entrance", selection: Binding(
                get: { sketch.selectedElement?.effectiveMotion.preset ?? .none },
                set: sketch.setMotionPreset
            )) {
                ForEach(SketchMotionPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.menu)

            Picker("Exit", selection: Binding(
                get: { sketch.selectedElement?.effectiveMotion.exitPreset
                    ?? (sketch.selectedGraphicID == nil ? .none : .slide) },
                set: sketch.setExitPreset
            )) {
                ForEach(SketchMotionPreset.allCases) { preset in
                    Text(preset.title).tag(preset)
                }
            }.pickerStyle(.menu)

            if let element = sketch.selectedElement,
               (element.effectiveMotion.exitPreset ?? (sketch.selectedGraphicID == nil ? .none : .slide)) != .none {
                valueSlider(title: "Exit time", value: Binding(
                    get: { element.effectiveMotion.exitDuration ?? 0.4 }, set: sketch.setExitDuration),
                    range: 0.1...3, step: 0.05,
                    valueText: String(format: "%.2f s", element.effectiveMotion.exitDuration ?? 0.4))
            }

            if let element = sketch.selectedElement,
               element.effectiveMotion.preset != .none {
                valueSlider(
                    title: "Animation Time",
                    value: Binding(
                        get: { element.effectiveMotion.duration },
                        set: sketch.setMotionDuration
                    ),
                    range: 0.1...max(0.1, min(5, element.duration)),
                    step: 0.05,
                    valueText: String(format: "%.2f s", element.effectiveMotion.duration)
                )

                if element.effectiveMotion.preset == .slide {
                    Picker("Direction", selection: Binding(
                        get: { element.effectiveMotion.direction },
                        set: sketch.setMotionDirection
                    )) {
                        ForEach(SketchMotionDirection.allCases) { direction in
                            Text(direction.title).tag(direction)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Text("Timing is linked to the Graphics track.")
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.Creative.accent)
            }
        }
    }

    private var layerPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Layers", systemImage: "square.3.layers.3d")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Text("\(sketch.document.elements.count)")
                    .font(AppTheme.Typography.detail.monospacedDigit())
                    .foregroundStyle(AppTheme.textMuted)
            }

            if sketch.document.elements.isEmpty {
                Text("No elements yet")
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.textMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                ForEach(Array(sketch.document.elements.reversed())) { element in
                    layerRow(element)
                }

                HStack(spacing: 4) {
                    compactButton("square.on.square", help: "Duplicate", disabled: sketch.selectedElement == nil) {
                        sketch.duplicateSelected()
                    }
                    compactButton("arrow.up.to.line", help: "Bring forward", disabled: sketch.selectedElement == nil) {
                        sketch.moveSelectedForward()
                    }
                    compactButton("arrow.down.to.line", help: "Send backward", disabled: sketch.selectedElement == nil) {
                        sketch.moveSelectedBackward()
                    }
                    Spacer()
                    compactButton("trash", help: "Delete", disabled: sketch.selectedElement == nil, role: .destructive) {
                        sketch.deleteSelected()
                    }
                }

                Button("Show Selected", action: onShowSelection)
                    .disabled(
                        !isTimelineReady || sketch.selectedElement == nil
                            || sketch.inspectedStartTime >= timelineDuration
                    )
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func layerRow(_ element: SketchElement) -> some View {
        let selected = sketch.selectedElementID == element.id
        return HStack(spacing: 5) {
            Button {
                sketch.select(element.id)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: icon(for: element.kind))
                        .frame(width: 15)
                    Text(element.name)
                        .lineLimit(1)
                    Spacer()
                }
                .font(AppTheme.Typography.detail)
                .foregroundStyle(selected ? AppTheme.textPrimary : AppTheme.textSecondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            compactButton(
                element.isHidden ? "eye.slash" : "eye",
                help: element.isHidden ? "Show" : "Hide"
            ) {
                sketch.toggleVisibility(of: element.id)
            }
            compactButton(
                element.isLocked ? "lock.fill" : "lock.open",
                help: element.isLocked ? "Unlock" : "Lock"
            ) {
                sketch.toggleLock(of: element.id)
            }
        }
        .padding(.leading, 8)
        .frame(height: 30)
        .background(
            selected ? AppTheme.Creative.activeToolFill : Color.clear,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
    }

    private func valueSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        valueText: String
    ) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text(valueText).monospacedDigit()
            }
            Slider(
                value: value,
                in: range,
                step: step,
                onEditingChanged: { editing in
                    if editing { sketch.beginContinuousEdit() } else { sketch.endContinuousEdit() }
                }
            )
        }
    }

    private func timeField(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, value: value, format: .number.precision(.fractionLength(2)))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 82)
                .accessibilityLabel("Element \(title.lowercased()) in seconds")
            Text("s")
        }
    }

    private func compactButton(
        _ icon: String,
        help: String,
        disabled: Bool = false,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(role == .destructive ? Color.red : AppTheme.textSecondary)
        .disabled(disabled)
        .help(help)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(AppTheme.Typography.control)
            .foregroundStyle(AppTheme.textMuted)
    }

    private var strokeColorBinding: Binding<Color> {
        Binding(
            get: { swiftUIColor(sketch.inspectedStyle.strokeColor) },
            set: { sketch.setStrokeColor(sketchColor($0)) }
        )
    }

    private var fillColorBinding: Binding<Color> {
        Binding(
            get: { swiftUIColor(sketch.inspectedStyle.fillColor) },
            set: { sketch.setFillColor(sketchColor($0)) }
        )
    }

    private var supportsFill: Bool {
        let kind = sketch.selectedElement?.kind ?? uiState.creativeTool.elementKind
        return kind == .rectangle || kind == .ellipse
    }

    private func swiftUIColor(_ color: SketchColor) -> Color {
        Color(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: 1)
    }

    private func sketchColor(_ color: Color) -> SketchColor {
        guard let converted = NSColor(color).usingColorSpace(.sRGB) else { return SketchColor() }
        return SketchColor(
            red: converted.redComponent,
            green: converted.greenComponent,
            blue: converted.blueComponent
        )
    }

    private func icon(for kind: SketchElementKind) -> String {
        switch kind {
        case .freehand: "scribble.variable"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .arrow: "arrow.right"
        case .text: "textformat"
        }
    }

    private var guidance: String {
        if uiState.creativeTool == .motionPath {
            return "Motion Path stays separate from drawing so it can become a proper animation system."
        }
        if !isTimelineReady {
            return "Place a clip in the timeline and select it to draw over the preview."
        }
        if sketch.isDrawing { return "Release to create this vector element." }
        if uiState.creativeTool == .select {
            return sketch.selectedElement == nil
                ? "Select an element to move, resize, style, or reorder it."
                : "Drag the element to move it, or drag a white handle to resize it."
        }
        if let selected = sketch.selectedElement, !selected.isVisible(at: currentTime) {
            return "The selected element is outside the current time. Use Show Selected below."
        }
        if uiState.creativeTool == .text {
            return "Drag a text box, then edit its writing, color, timing, and animation."
        }
        return "Drag over the preview to create a new \(uiState.creativeTool.title.lowercased())."
    }
}
