import SwiftUI

struct ClipInspectorView: View {
    @ObservedObject var controller: EditorTimelineController

    private let framesPerSecond = TimelineTime.framesPerSecond

    var body: some View {
        Group {
            if controller.selectedClipCount > 1 {
                multipleClipsContent
            } else if let clip = controller.selectedClipForDisplay {
                selectedClipContent(clip)
            } else {
                emptyContent
            }
        }
        .frame(width: 300)
        .frame(maxHeight: .infinity)
        .background(AppTheme.chrome)
    }

    private var multipleClipsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let first = controller.selectedClips.first {
                    header(for: first)
                }

                Text("Changing a value here updates every selected clip on that track. Timing stays individual.")
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let video = controller.selectedClips.first(where: { $0.track == .video }) {
                    sectionDivider
                    videoStyleSection(video)
                    sectionDivider
                    transformSectionHeader

                    InspectorNumberField(
                        title: "Position X", value: video.transform.positionX * 100,
                        unit: "%", step: 1, allowedRange: -200...200
                    ) { controller.setSelectedClipPosition(x: $0 / 100) }
                    InspectorNumberField(
                        title: "Position Y", value: video.transform.positionY * 100,
                        unit: "%", step: 1, allowedRange: -200...200
                    ) { controller.setSelectedClipPosition(y: $0 / 100) }
                    InspectorNumberField(
                        title: "Scale", value: video.transform.scale * 100,
                        unit: "%", step: 5, allowedRange: 1...1_000
                    ) { controller.setSelectedClipScale($0 / 100) }
                    InspectorNumberField(
                        title: "Opacity", value: video.transform.opacity * 100,
                        unit: "%", step: 5, allowedRange: 0...100
                    ) { controller.setSelectedClipOpacity($0 / 100) }
                }

                if let sound = controller.selectedClips.first(where: {
                    $0.track == .audio || $0.track == .video
                }) {
                    sectionDivider
                    sectionTitle("AUDIO")
                    InspectorNumberField(
                        title: "Gain", value: (sound.audio ?? ClipAudio()).gainDB,
                        unit: "dB", step: 1, allowedRange: -60...12
                    ) { controller.setSelectedClipAudio(gainDB: $0) }
                    Toggle("Mute selected clips", isOn: Binding(
                        get: { controller.selectedClips.allSatisfy { ($0.audio ?? ClipAudio()).isMuted } },
                        set: { controller.setSelectedClipAudio(muted: $0) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 18)
        }
    }

    private func selectedClipContent(_ clip: TimelineClip) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(for: clip)

                sectionTitle("TIMELINE")

                InspectorTimecodeField(
                    title: "Start",
                    value: clip.startTime,
                    framesPerSecond: framesPerSecond,
                    minimumValue: 0
                ) { newValue in
                    controller.setSelectedClipStartTime(
                        newValue,
                        framesPerSecond: framesPerSecond
                    )
                }

                InspectorTimecodeField(
                    title: "Duration",
                    value: clip.duration,
                    framesPerSecond: framesPerSecond,
                    minimumValue: TimelineTime.frameDuration
                ) { newValue in
                    controller.setSelectedClipDuration(
                        newValue,
                        framesPerSecond: framesPerSecond
                    )
                }

                timecodeRow(
                    title: "End",
                    time: clip.startTime + clip.duration
                )

                sectionDivider

                if clip.track == .video {
                    videoStyleSection(clip)
                    sectionDivider
                }

                transformSectionHeader

                InspectorNumberField(
                    title: "Position X",
                    value: clip.transform.positionX * 100,
                    unit: "%",
                    step: 1,
                    allowedRange: -200...200
                ) { newValue in
                    controller.setSelectedClipPosition(x: newValue / 100)
                }

                InspectorNumberField(
                    title: "Position Y",
                    value: clip.transform.positionY * 100,
                    unit: "%",
                    step: 1,
                    allowedRange: -200...200
                ) { newValue in
                    controller.setSelectedClipPosition(y: newValue / 100)
                }

                InspectorNumberField(
                    title: "Scale",
                    value: clip.transform.scale * 100,
                    unit: "%",
                    step: 5,
                    allowedRange: 1...1_000
                ) { newValue in
                    controller.setSelectedClipScale(newValue / 100)
                }

                InspectorNumberField(
                    title: "Rotation",
                    value: clip.transform.rotationDegrees,
                    unit: "°",
                    step: 1,
                    allowedRange: -3_600...3_600
                ) { newValue in
                    controller.setSelectedClipRotation(newValue)
                }

                InspectorNumberField(
                    title: "Opacity",
                    value: clip.transform.opacity * 100,
                    unit: "%",
                    step: 5,
                    allowedRange: 0...100
                ) { newValue in
                    controller.setSelectedClipOpacity(newValue / 100)
                }

                sectionDivider

                sectionTitle("SOURCE")

                if clip.track == .audio || clip.track == .video {
                    InspectorNumberField(title: "Audio Gain", value: (clip.audio ?? ClipAudio()).gainDB,
                        unit: "dB", step: 1, allowedRange: -60...12) {
                        controller.setSelectedClipAudio(gainDB: $0)
                    }
                    Toggle("Mute clip audio", isOn: Binding(
                        get: { (clip.audio ?? ClipAudio()).isMuted },
                        set: { controller.setSelectedClipAudio(muted: $0) }))
                        .toggleStyle(.switch).controlSize(.small).padding(.vertical, 8)
                    sectionDivider
                }

                timecodeRow(
                    title: "In",
                    time: clip.sourceStartTime
                )

                timecodeRow(
                    title: "Out",
                    time: clip.sourceStartTime + clip.duration
                )

                HStack {
                    Text("Available")
                        .foregroundStyle(AppTheme.textSecondary)

                    Spacer()

                    Text(availableSourceLabel(for: clip))
                        .font(AppTheme.Typography.timecode)
                        .foregroundStyle(AppTheme.textPrimary)
                }
                .font(AppTheme.Typography.body)
                .frame(height: 32)

                sectionDivider

                sectionTitle("CLIP")
                valueRow(title: "Track", value: clip.track.inspectorTitle)
                valueRow(title: "Frame Rate", value: "25 fps")
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 18)
        }
    }

    private func header(for clip: TimelineClip) -> some View {
        HStack(spacing: 12) {
            Image(systemName: clip.icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
                .frame(width: 34, height: 34)
                .background(AppTheme.surfaceSecondary)
                .clipShape(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(controller.selectedClipCount > 1
                    ? "\(controller.selectedClipCount) Clips Selected"
                    : clip.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)

                Text(controller.selectedClipCount > 1
                    ? "Shared changes apply to the full selection"
                    : "\(clip.track.inspectorTitle) Clip")
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.textMuted)
            }

            Spacer(minLength: 0)
        }
        .padding(.bottom, 24)
    }

    private func videoStyleSection(_ clip: TimelineClip) -> some View {
        let style = (clip.videoStyle ?? ClipVideoStyle()).sanitized(for: clip.duration)
        return VStack(alignment: .leading, spacing: 8) {
            sectionTitle("EFFECT")
            inspectorPicker("Look", selection: Binding(
                get: { style.effect },
                set: controller.setSelectedVideoEffect
            ), options: VideoEffectPreset.allCases)
            if style.effect != .none {
                InspectorNumberField(
                    title: "Amount",
                    value: style.effectAmount * 100,
                    unit: "%",
                    step: 5,
                    allowedRange: 0...100
                ) { controller.setSelectedVideoEffectAmount($0 / 100) }
            }

            Divider().overlay(AppTheme.divider).padding(.vertical, 8)

            sectionTitle("TRANSITION")
            inspectorPicker("Style", selection: Binding(
                get: { style.transition },
                set: controller.setSelectedVideoTransition
            ), options: VideoTransitionPreset.allCases)
            if style.transition != .none {
                InspectorNumberField(
                    title: "Duration",
                    value: style.transitionDuration,
                    unit: "s",
                    step: 0.1,
                    allowedRange: TimelineTime.frameDuration...max(TimelineTime.frameDuration, clip.duration / 2)
                ) { controller.setSelectedVideoTransitionDuration($0) }
            }
        }
    }

    private func inspectorPicker<Option: Hashable & Identifiable>(
        _ title: String,
        selection: Binding<Option>,
        options: [Option]
    ) -> some View where Option.ID == Option {
        HStack {
            Text(title)
                .font(AppTheme.Typography.body)
                .foregroundStyle(AppTheme.textSecondary)
            Spacer()
            Picker(title, selection: selection) {
                ForEach(options) { option in
                    Text(optionTitle(option)).tag(option)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 150)
        }
        .frame(height: 32)
    }

    private func optionTitle<Option>(_ option: Option) -> String {
        if let effect = option as? VideoEffectPreset { return effect.title }
        if let transition = option as? VideoTransitionPreset { return transition.title }
        return String(describing: option)
    }

    private var emptyContent: some View {
        VStack(spacing: 10) {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(AppTheme.textMuted)

            Text("No Clip Selected")
                .font(.system(size: 13, weight: .medium))

            Text("Select a clip to inspect its timing and transform.")
                .font(AppTheme.Typography.detail)
                .foregroundStyle(AppTheme.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(AppTheme.Typography.section)
            .tracking(1.2)
            .foregroundStyle(AppTheme.textMuted)
            .padding(.bottom, 8)
    }

    private var transformSectionHeader: some View {
        HStack {
            Text("TRANSFORM")
                .font(AppTheme.Typography.section)
                .tracking(1.2)
                .foregroundStyle(AppTheme.textMuted)

            Spacer()

            Button("Reset") {
                controller.resetSelectedClipTransform()
            }
            .buttonStyle(.plain)
            .font(AppTheme.Typography.control)
            .foregroundStyle(AppTheme.textSecondary)
            .appHoverHighlight(cornerRadius: 5, minimumHitSize: 24)
        }
        .padding(.bottom, 8)
    }

    private var sectionDivider: some View {
        Divider()
            .overlay(AppTheme.divider)
            .padding(.vertical, 18)
    }

    private func timecodeRow(
        title: String,
        time: TimeInterval
    ) -> some View {
        valueRow(
            title: title,
            value: InspectorTimecode.string(
                from: time,
                framesPerSecond: framesPerSecond
            )
        )
    }

    private func valueRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(AppTheme.textSecondary)

            Spacer()

            Text(value)
                .font(AppTheme.Typography.timecode)
                .foregroundStyle(AppTheme.textPrimary)
        }
        .font(AppTheme.Typography.body)
        .frame(height: 32)
    }

    private func availableSourceLabel(for clip: TimelineClip) -> String {
        guard let maximumDuration = clip.maximumDuration else {
            return "Still"
        }
        return InspectorTimecode.string(
            from: maximumDuration,
            framesPerSecond: framesPerSecond
        )
    }
}

private struct InspectorNumberField: View {
    let title: String
    let value: Double
    let unit: String
    let step: Double
    let allowedRange: ClosedRange<Double>
    let onCommit: (Double) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(AppTheme.Typography.body)
                .foregroundStyle(AppTheme.textSecondary)

            Spacer(minLength: 8)

            adjustmentButton(systemName: "minus") {
                commit(value - step)
            }

            TextField("0", text: $text)
                .textFieldStyle(.plain)
                .font(AppTheme.Typography.timecode)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .onSubmit(commitText)
                .padding(.horizontal, 7)
                .frame(width: 62, height: 28)
                .background(AppTheme.surfaceSecondary)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(
                            isFocused
                            ? AppTheme.accent.opacity(0.8)
                            : AppTheme.divider,
                            lineWidth: 1
                        )
                }
                .clipShape(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                )

            Text(unit)
                .font(AppTheme.Typography.timecode)
                .foregroundStyle(AppTheme.textMuted)
                .frame(width: 14, alignment: .leading)

            adjustmentButton(systemName: "plus") {
                commit(value + step)
            }
        }
        .frame(height: 34)
        .onAppear(perform: synchronizeText)
        .onChange(of: value) { _, _ in
            guard !isFocused else { return }
            synchronizeText()
        }
        .onChange(of: isFocused) { wasFocused, isFocused in
            if wasFocused && !isFocused {
                commitText()
            }
        }
        .onExitCommand {
            synchronizeText()
            isFocused = false
        }
    }

    private func adjustmentButton(
        systemName: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(AppTheme.Typography.section)
                .foregroundStyle(AppTheme.textSecondary)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .appHoverHighlight(cornerRadius: 5, minimumHitSize: 22)
    }

    private func commitText() {
        let normalizedText = text.replacingOccurrences(of: ",", with: ".")
        guard let parsedValue = Double(normalizedText),
              parsedValue.isFinite else {
            synchronizeText()
            return
        }
        commit(parsedValue)
    }

    private func commit(_ proposedValue: Double) {
        let clampedValue = min(
            allowedRange.upperBound,
            max(allowedRange.lowerBound, proposedValue)
        )
        text = formatted(clampedValue)
        onCommit(clampedValue)
        isFocused = false
    }

    private func synchronizeText() {
        text = formatted(value)
    }

    private func formatted(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.0001 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.1f", value)
    }
}

private struct InspectorTimecodeField: View {
    let title: String
    let value: TimeInterval
    let framesPerSecond: Int
    let minimumValue: TimeInterval
    let onCommit: (TimeInterval) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var frameDuration: TimeInterval {
        1 / Double(framesPerSecond)
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(AppTheme.Typography.body)
                .foregroundStyle(AppTheme.textSecondary)

            Spacer(minLength: 8)

            frameButton(systemName: "minus") {
                commit(value - frameDuration)
            }

            TextField("00:00:00:00", text: $text)
                .textFieldStyle(.plain)
                .font(AppTheme.Typography.timecode)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .onSubmit(commitText)
                .padding(.horizontal, 7)
                .frame(width: 98, height: 28)
                .background(AppTheme.surfaceSecondary)
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(
                            isFocused
                            ? AppTheme.accent.opacity(0.8)
                            : AppTheme.divider,
                            lineWidth: 1
                        )
                }
                .clipShape(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                )

            frameButton(systemName: "plus") {
                commit(value + frameDuration)
            }
        }
        .frame(height: 34)
        .onAppear(perform: synchronizeText)
        .onChange(of: value) { _, _ in
            guard !isFocused else { return }
            synchronizeText()
        }
        .onChange(of: isFocused) { wasFocused, isFocused in
            if wasFocused && !isFocused {
                commitText()
            }
        }
        .onExitCommand {
            synchronizeText()
            isFocused = false
        }
    }

    private func frameButton(
        systemName: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(AppTheme.Typography.section)
                .foregroundStyle(AppTheme.textSecondary)
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.plain)
        .appHoverHighlight(cornerRadius: 5, minimumHitSize: 22)
    }

    private func commitText() {
        guard let parsedValue = InspectorTimecode.time(
            from: text,
            framesPerSecond: framesPerSecond
        ) else {
            synchronizeText()
            return
        }
        commit(parsedValue)
    }

    private func commit(_ proposedValue: TimeInterval) {
        onCommit(max(minimumValue, proposedValue))
        isFocused = false
    }

    private func synchronizeText() {
        text = InspectorTimecode.string(
            from: value,
            framesPerSecond: framesPerSecond
        )
    }
}

private enum InspectorTimecode {
    static func string(
        from time: TimeInterval,
        framesPerSecond: Int
    ) -> String {
        let fps = max(1, framesPerSecond)
        let totalFrames = max(0, Int((time * Double(fps)).rounded()))
        let frames = totalFrames % fps
        let totalSeconds = totalFrames / fps
        let seconds = totalSeconds % 60
        let minutes = (totalSeconds / 60) % 60
        let hours = totalSeconds / 3_600

        return String(
            format: "%02d:%02d:%02d:%02d",
            hours,
            minutes,
            seconds,
            frames
        )
    }

    static func time(
        from text: String,
        framesPerSecond: Int
    ) -> TimeInterval? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let seconds = Double(trimmed), seconds.isFinite, seconds >= 0 {
            return seconds
        }

        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 4,
              let hours = Int(parts[0]),
              let minutes = Int(parts[1]),
              let seconds = Int(parts[2]),
              let frames = Int(parts[3]),
              hours >= 0,
              (0..<60).contains(minutes),
              (0..<60).contains(seconds),
              (0..<framesPerSecond).contains(frames) else {
            return nil
        }

        let wholeSeconds = hours * 3_600 + minutes * 60 + seconds
        return Double(wholeSeconds) + Double(frames) / Double(framesPerSecond)
    }
}

private extension TimelineTrack {
    var inspectorTitle: String {
        switch self {
        case .titles: "Title"
        case .video: "Video"
        case .audio: "Audio"
        }
    }
}
