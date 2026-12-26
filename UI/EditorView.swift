import AppKit
import AVFoundation
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    private enum ViewerPlaybackContext {
        case source
        case timeline
    }

    @State private var selectedTool: EditorTool?
    @State private var timelineClips: [TimelineClip]
    @State private var importedMedia: [MediaAsset] = []
    @State private var selectedMediaID: MediaAsset.ID?
    @State private var previewController = MediaPlaybackController()
    @StateObject private var uiState = EditorUIState()
    @StateObject private var editorHistory = EditorHistory()
    @StateObject private var aiCommandController = AICommandController()
    @State private var sketchController: SketchController
    @StateObject private var exportController = TimelineExportController()
    @State private var timelineController: EditorTimelineController
    @State private var transcriptController = TranscriptController()
    @State private var transcriptLanguage: TranscriptLanguage = .automatic
    @State private var projectID: UUID
    @State private var projectName: String
    @State private var projectCreatedAt: Date
    @State private var projectSettings: ProjectSettings
    @State private var projectSaveStatus = "Autosaved"
    @State private var projectURL: URL?
    @State private var projectMessage: String?
    @State private var showsLowerThirdSuggestions = false
    @State private var silenceReview: SilenceReviewRequest?
    @State private var aiProposalReview: AIEditProposal?
    @State private var projectAutosaveTask: Task<Void, Never>?
    @State private var shouldRestoreTimelineOnAppear: Bool
    @State private var viewerPlaybackContext: ViewerPlaybackContext = .source
    @State private var timelineCompositionTask: Task<Void, Never>?
    @State private var timelineRebuildDebounceTask: Task<Void, Never>?
    @State private var pendingTimelineRebuildResumePlayback = false
    @State private var timelineCompositionRequestID: UUID?
    @State private var pendingTimelineSeekTime: TimeInterval?
    @State private var isTimelineSkimming = false
    @State private var skimRestoreTime: TimeInterval?
    @State private var isShowingMediaImporter = false
    @State private var importErrorMessage: String?
    @State private var mediaIDAwaitingRelink: MediaAsset.ID?
    @State private var isToolPanelOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init() {
        let restoredProject = ProjectPersistence.loadAutosave()
        let timelineState = restoredProject?.timeline
            ?? TimelineProjectState()
        let restoredMedia = restoredProject?.media.map { $0.resolve() }
            ?? []
        let restoredSelection = timelineState.selectedClipID.flatMap { clipID in
            timelineState.clips.first { $0.id == clipID }?.mediaID
        }

        _timelineClips = State(initialValue: timelineState.clips)
        _importedMedia = State(initialValue: restoredMedia)
        _selectedMediaID = State(initialValue: restoredSelection)
        _timelineController = State(
            initialValue: EditorTimelineController(initialState: timelineState)
        )
        _sketchController = State(initialValue: SketchController(
            document: restoredProject?.sketchDocument,
            legacyStroke: restoredProject?.sketchStroke,
            framesPerSecond: restoredProject?.settings.framesPerSecond ?? TimelineTime.framesPerSecond
        ))
        _projectID = State(initialValue: restoredProject?.id ?? UUID())
        _projectName = State(
            initialValue: restoredProject?.name ?? "Untitled Film"
        )
        _projectCreatedAt = State(
            initialValue: restoredProject?.createdAt ?? Date()
        )
        _projectSettings = State(
            initialValue: restoredProject?.settings ?? ProjectSettings()
        )
        _shouldRestoreTimelineOnAppear = State(
            initialValue: !timelineState.clips.isEmpty || restoredProject?.sketchDocument?.elements.isEmpty == false
        )
    }

    var body: some View {
        EditorWorkspaceLayout(editingArea: mainEditingArea) { height in
            EditorTimelineView(
                controller: timelineController,
                sketchController: sketchController,
                mediaAssets: importedMedia,
                height: height,
                onBeginInteraction: {
                    finishTimelineTextEditing()
                    previewController.pause()
                },
                onSelectMedia: { mediaID in
                    aiCommandController.showsChat = false
                    sketchController.select(nil)
                    selectTimelineMedia(mediaID)
                },
                onScrub: scrubTimeline,
                onSkim: skimTimeline,
                onSelectGraphic: selectMotionGraphic,
                onEditGraphicInSketch: { id in
                    selectMotionGraphic(id)
                    enterCreativeMode(.select)
                }
            )
            .saturation(uiState.isSketchMode ? AppTheme.Creative.timelineSaturation : 1)
            .opacity(uiState.isSketchMode ? AppTheme.Creative.timelineOpacity : 1)
        }
        .background(AppTheme.background)
        .foregroundStyle(AppTheme.textPrimary)
        .environmentObject(uiState)
        .background(EditorKeyboardCommands(handle: handleEditorKey))
        .sheet(item: $silenceReview) { request in
            SilenceRemovalView(request: request) { ranges in applySilenceCuts(ranges, request: request) }
        }
        .sheet(item: $aiProposalReview) { proposal in
            AIEditReviewView(
                proposal: proposal,
                preview: { time in scrubTimeline(to: time) },
                apply: { cuts in applyAIEdit(cuts, proposal: proposal) }
            )
        }
        .sheet(isPresented: $showsLowerThirdSuggestions) {
            LowerThirdSuggestions(sketch: sketchController, time: timelineController.playheadTime,
                canvasWidth: Double(projectSettings.canvasWidth)) {
                if let id = sketchController.selectedElementID { selectMotionGraphic(id) }
            }
        }
        .alert("Project", isPresented: Binding(get: { projectMessage != nil },
            set: { if !$0 { projectMessage = nil } })) {
            Button("OK", role: .cancel) { projectMessage = nil }
        } message: { Text(projectMessage ?? "") }
        .onAppear {
            timelineController.connectHistory(editorHistory)
            sketchController.connectHistory(editorHistory)
            if let notice = ProjectPersistence.recoveryNotice { projectMessage = notice }
            restoreTimelineViewerIfNeeded()
        }
        .onDisappear {
            saveProjectNow()
            exportController.cancel()
            transcriptController.cancel()
            aiCommandController.cancel()
            timelineCompositionTask?.cancel()
            timelineCompositionTask = nil
            timelineRebuildDebounceTask?.cancel()
            timelineRebuildDebounceTask = nil
            if !isToolPanelOpen { selectedTool = nil }
        }
        .onReceive(previewController.$currentTime.removeDuplicates().dropFirst()) { sourceTime in
            guard !isTimelineSkimming,
                  !previewController.isSkimSeeking,
                  timelineController.movingClipID == nil else { return }
            if previewController.isTimelinePlayback {
                timelineController.previewPlayhead(at: sourceTime)
            } else {
                timelineController.syncPlayhead(toSourceTime: sourceTime)
            }
        }
        .onReceive(previewController.$isPlaying.removeDuplicates().dropFirst()) { isPlaying in
            guard isPlaying else { return }
            isTimelineSkimming = false
            skimRestoreTime = nil
        }
        .onReceive(timelineController.clipsPublisher.dropFirst().receive(on: RunLoop.main)) { clips in
            timelineClips = clips
            scheduleProjectAutosave()
            guard viewerPlaybackContext == .timeline else { return }
            scheduleTimelineCompositionRebuild(
                at: timelineController.playheadTime,
                resumePlayback: previewController.isPlaying
            )
        }
        .onChange(of: importedMedia.map(\.id)) { _, _ in
            scheduleProjectAutosave()
        }
        .onReceive(sketchController.$revision.dropFirst().receive(on: RunLoop.main)) { _ in
            scheduleProjectAutosave()
            let end = sketchController.document.elements.map { $0.startTime + $0.duration }.max() ?? 0
            if viewerPlaybackContext == .timeline, abs(previewController.duration - max(end, timelineController.totalDuration)) > 0.001 {
                scheduleTimelineCompositionRebuild(
                    at: timelineController.playheadTime,
                    resumePlayback: false
                )
            }
        }
        .fileImporter(
            isPresented: $isShowingMediaImporter,
            allowedContentTypes: [.movie, .audio, .image],
            allowsMultipleSelection: true
        ) { result in
            handleMediaImport(result)
        }
        .alert(
            mediaIDAwaitingRelink == nil
                ? "Unable to Import Media"
                : "Media Access Needed",
            isPresented: Binding(
                get: { importErrorMessage != nil },
                set: { isPresented in
                    if !isPresented {
                        importErrorMessage = nil
                    }
                }
            )
        ) {
            if mediaIDAwaitingRelink != nil {
                Button("Locate Media") {
                    importErrorMessage = nil
                    isShowingMediaImporter = true
                }
                Button("Not Now", role: .cancel) {
                    mediaIDAwaitingRelink = nil
                    importErrorMessage = nil
                }
            } else {
                Button("OK", role: .cancel) {
                    importErrorMessage = nil
                }
            }
        } message: {
            Text(importErrorMessage ?? "Please try again.")
        }
    }

    private var mainEditingArea: some View {
        HStack(spacing: 0) {
            EditorToolRailView(selectedTool: selectedTool, onSelect: toggleToolPanel)
                .zIndex(2)
                .frame(width: uiState.isSketchMode ? 0 : 72)
                .clipped().opacity(uiState.isSketchMode ? 0 : 1)
                .allowsHitTesting(!uiState.isSketchMode)
                .accessibilityHidden(uiState.isSketchMode)

            EditorContextPanel(title: toolPanelTitle, content: toolPanelContent)
                .frame(width: uiState.isSketchMode || !isToolPanelOpen ? 0 : 240, alignment: .leading)
                .clipped()
                .allowsHitTesting(isToolPanelOpen && !uiState.isSketchMode)
                .accessibilityHidden(!isToolPanelOpen || uiState.isSketchMode)

            viewerArea

            Divider()
                .overlay(AppTheme.divider)
                .frame(width: uiState.isSketchMode ? 0 : 1)

            inspector
                .frame(width: uiState.isSketchMode ? 0 : 300, alignment: .trailing)
                .clipped()
                .opacity(uiState.isSketchMode ? 0 : 1)
                .allowsHitTesting(!uiState.isSketchMode)
                .accessibilityHidden(uiState.isSketchMode)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(uiState.isSketchMode ? AppTheme.Studio.background : AppTheme.background)
    }

    private func enterCreativeMode(_ tool: CreativeTool) {
        previewController.pause()
        if viewerPlaybackContext != .timeline || !previewController.canPlay {
            viewerPlaybackContext = .timeline
            rebuildTimelineComposition(at: timelineController.playheadTime, resumePlayback: false)
        }
        if !uiState.isSketchMode {
            skimTimeline(to: nil)
            timelineController.cancelReorder()
            timelineController.cancelSelectedClipTransformInteraction()
        }

        withAnimation(EditorMotionTokens.mode(reduceMotion: reduceMotion)) {
            uiState.enterSketchMode(tool: tool)
        }
    }

    private func exitCreativeMode() {
        withAnimation(EditorMotionTokens.mode(reduceMotion: reduceMotion)) {
            uiState.returnToEditing()
        }
    }

    private func selectMotionGraphic(_ id: SketchElement.ID) {
        guard let element = sketchController.document.elements.first(where: { $0.id == id }) else {
            return
        }
        previewController.pause()
        aiCommandController.showsChat = false
        timelineController.clearClipSelectionKeepingPlayhead()
        sketchController.select(id)
        scrubTimeline(to: element.startTime + min(0.84, max(0, element.duration - TimelineTime.frameDuration)))
    }
    
    
    // MARK: - Export

    private var exportButton: some View {
        Button {
            if exportController.isExporting || exportController.isPreparing {
                exportController.cancel()
            } else {
                previewController.pause()
                exportController.beginExport(
                    projectName: projectName,
                    clips: timelineController.clips,
                    mediaAssets: importedMedia,
                    settings: projectSettings,
                    graphics: sketchController.document
                )
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: exportController.buttonIcon)
                Text(exportController.buttonTitle)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(AppTheme.accent)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(AppInteractiveButtonStyle())
        .appHoverHighlight(
            isEnabled: !timelineClips.isEmpty
                || !sketchController.document.elements.isEmpty
                || exportController.isExporting
                || exportController.isPreparing
        )
        .disabled(
            timelineClips.isEmpty && sketchController.document.elements.isEmpty
                && !exportController.isExporting
                && !exportController.isPreparing
        )
        .help(
            exportController.isExporting || exportController.isPreparing
                ? "Cancel Export"
                : "Export Movie"
        )
        .alert(
            exportController.notice?.title ?? "Export",
            isPresented: Binding(
                get: { exportController.notice != nil },
                set: { isPresented in
                    if !isPresented {
                        exportController.dismissNotice()
                    }
                }
            )
        ) {
            if exportController.notice?.exportedURL != nil {
                Button("Show in Finder") {
                    exportController.revealCompletedExport()
                    exportController.dismissNotice()
                }
            }
            Button("OK", role: .cancel) {
                exportController.dismissNotice()
            }
        } message: {
            Text(exportController.notice?.message ?? "")
        }
    }
    
    
    // MARK: - Contextual tool selection

    private func toggleToolPanel(for tool: EditorTool) {
        if uiState.isSketchMode {
            exitCreativeMode()
            if isToolPanelOpen && selectedTool == tool { return }
        }
        if isToolPanelOpen, selectedTool == tool {
            isToolPanelOpen = false
            selectedTool = nil
            return
        }
        selectedTool = tool
        isToolPanelOpen = true
    }

    // MARK: - Tool Panel

    private var toolPanelTitle: String {

        guard let selectedTool else {
            return ""
        }

        switch selectedTool {

        case .projects:
            return "Projects"

        case .media:
            return "Media"

        case .text:
            return "Text"

        case .graphics:
            return "Graphics"

        case .audio:
            return "Audio"

        case .captions:
            return "Captions"

        case .smart:
            return "Smart Tools"
        }
    }
    @ViewBuilder
    private var toolPanelContent: some View {

        if let selectedTool {

            switch selectedTool {

        case .projects:

            VStack(
                alignment: .leading,
                spacing: 10
            ) {

                panelItem(
                    icon: "plus",
                    title: "New Project", action: newProject
                )

                panelItem(
                    icon: "clock",
                    title: "Open Project…", action: openProject
                )

                panelItem(
                    icon: "archivebox",
                    title: "Save Project As…", action: { saveProjectFile(asNew: true) }
                )
            }


        case .media:

            VStack(
                alignment: .leading,
                spacing: 18
            ) {

                panelSectionTitle("IMPORT")

                panelItem(
                    icon: "square.and.arrow.down",
                    title: "Import Media",
                    action: {
                        isShowingMediaImporter = true
                    }
                )

                panelItem(
                    icon: "folder",
                    title: "Media Library"
                )

                panelItem(
                    icon: "photo.on.rectangle",
                    title: "Photos"
                )

                panelSectionTitle("PROJECT")

                if importedMedia.isEmpty {

                    panelItem(
                        icon: "tray",
                        title: "No media imported yet",
                        subtitle: "Imported files will appear here"
                    )

                } else {

                    ForEach(importedMedia) { media in

                        panelItem(
                            icon: media.icon,
                            title: media.name,
                            subtitle: media.typeLabel,
                            isSelected: selectedMediaID == media.id,
                            action: {
                                selectSourceMedia(media.id)
                            }
                        )
                        .draggable(media.id.uuidString)
                        .contextMenu {
                            if timelineController.accepts(media, on: .video) {
                                Button("Add to Video") { addMediaToTimeline(media, track: .video) }
                            }
                            if timelineController.accepts(media, on: .audio) {
                                Button("Add Audio Only") { addMediaToTimeline(media, track: .audio) }
                            }
                        }
                    }
                }
            }


        case .text:

            VStack(
                alignment: .leading,
                spacing: 18
            ) {

                panelSectionTitle("TEXT")

                panelItem(
                    icon: "textformat",
                    title: "Basic Text", action: addBasicText
                )

                panelItem(
                    icon: "character.cursor.ibeam",
                    title: "Title", action: addBasicText
                )

                panelItem(
                    icon: "rectangle.and.text.magnifyingglass",
                    title: "Lower Third", action: { showsLowerThirdSuggestions = true }
                )

                panelSectionTitle("STYLE")

                panelItem(
                    icon: "textformat.size",
                    title: "Typography"
                )

                panelItem(
                    icon: "paintbrush",
                    title: "Text Styles"
                )
            }


        case .graphics:

            VStack(
                alignment: .leading,
                spacing: 18
            ) {

                panelSectionTitle("GRAPHICS")

                panelItem(
                    icon: "square",
                    title: "Shapes", action: { enterCreativeMode(.rectangle) }
                )

                panelItem(
                    icon: "arrow.right",
                    title: "Arrows & Lines", action: { enterCreativeMode(.arrow) }
                )

                panelItem(
                    icon: "chart.bar",
                    title: "Charts"
                )

                panelItem(
                    icon: "person.text.rectangle",
                    title: "Lower Thirds", action: { showsLowerThirdSuggestions = true }
                )

                panelSectionTitle("CREATE")

                panelItem(
                    icon: "pencil.tip",
                    title: "Draw",
                    action: { enterCreativeMode(.pencil) }
                )

                panelItem(
                    icon: CreativeTool.motionPath.icon,
                    title: "Motion Path"
                )
            }


        case .audio:

            VStack(
                alignment: .leading,
                spacing: 18
            ) {

                panelSectionTitle("AUDIO")

                SoundEffectsPanel(onAdd: addBuiltInSound)

                panelItem(
                    icon: "music.note",
                    title: "Import Music", action: { isShowingMediaImporter = true }
                )

                panelItem(
                    icon: "waveform",
                    title: "Import Sound Effects", action: { isShowingMediaImporter = true }
                )

                panelItem(
                    icon: "mic",
                    title: "Voice"
                )

                panelSectionTitle("TOOLS")

                panelItem(
                    icon: "waveform.badge.minus",
                    title: "Noise Reduction"
                )

                panelItem(
                    icon: "slider.horizontal.3",
                    title: "Enhance Audio"
                )
            }


        case .captions:

            TranscriptPanelView(
                controller: transcriptController,
                media: selectedMedia,
                playback: previewController,
                onSeek: seekTranscript,
                selectedLanguage: $transcriptLanguage
            )


        case .smart:

            VStack(
                alignment: .leading,
                spacing: 18
            ) {

                panelSectionTitle("SMART TOOLS")

                panelItem(
                    icon: "scissors",
                    title: "Remove Silences"
                )

                panelItem(
                    icon: "rectangle.compress.vertical",
                    title: "Remove Repetitions"
                )

                panelItem(
                    icon: "wand.and.stars",
                    title: "Clean Edit"
                )

                panelItem(
                    icon: "viewfinder",
                    title: "Auto Reframe"
                )

                panelSectionTitle("PROJECT")

                panelItem(
                    icon: "brain",
                    title: "Analyze Project"
                )
            }
            }
        }
    }
    private func panelSectionTitle(
        _ title: String
    ) -> some View {

        Text(title)
            .font(AppTheme.Typography.section)
            .tracking(1.1)
            .foregroundStyle(AppTheme.textMuted)
            .padding(.top, 4)
    }
    private func panelItem(
        icon: String,
        title: String,
        subtitle: String? = nil,
        isSelected: Bool = false,
        action: (() -> Void)? = nil
    ) -> some View {

        Button(action: { action?() }) {

            HStack(spacing: 11) {

                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(
                        AppTheme.textSecondary
                    )
                    .frame(width: 20)

                VStack(
                    alignment: .leading,
                    spacing: 3
                ) {

                    Text(title)
                        .font(AppTheme.Typography.body)
                        .foregroundStyle(
                            AppTheme.textPrimary
                        )

                    if let subtitle {

                        Text(subtitle)
                            .font(AppTheme.Typography.detail)
                            .foregroundStyle(
                                AppTheme.textMuted
                            )
                    }
                }

                Spacer()
            }
            .contentShape(Rectangle())
            .frame(
                maxWidth: .infinity,
                minHeight: 40,
                alignment: .leading
            )
            .background {

                if isSelected {

                    RoundedRectangle(
                        cornerRadius: 8,
                        style: .continuous
                    )
                    .fill(AppTheme.surfaceSecondary)
                }
            }
        }
        .buttonStyle(AppInteractiveButtonStyle())
        .appHoverHighlight(isEnabled: action != nil)
        .disabled(action == nil)
        .help(action == nil ? "Not available in this prototype yet" : title)
    }

    // MARK: - Project Persistence

    private func addBasicText() {
        sketchController.addText(at: timelineController.playheadTime)
        if let id = sketchController.selectedElementID { selectMotionGraphic(id) }
    }

    private func addMediaToTimeline(_ media: MediaAsset, track: TimelineTrack) {
        previewController.pause()
        Task { @MainActor in
            if await timelineController.add(media, to: track) {
                sketchController.select(nil)
                selectTimelineMedia(media.id)
            } else { projectMessage = "This file has no readable media for the selected track." }
        }
    }

    private func addBuiltInSound(_ sound: BuiltInSound) {
        guard let url = sound.url else { projectMessage = "Sound resource missing. Rebuild Keywase."; return }
        previewController.pause()
        let time = skimRestoreTime ?? timelineController.playheadTime
        let requestProject = projectID
        let media = importedMedia.first { $0.builtInSoundID == sound.id }
            ?? MediaAsset(id: UUID(), url: url, kind: .audio, securityScopedBookmark: nil, builtInSoundID: sound.id)
        if !importedMedia.contains(where: { $0.id == media.id }) { importedMedia.append(media) }
        Task { @MainActor in
            let added = await timelineController.add(media, to: .audio, at: time)
            guard requestProject == projectID else { return }
            if added {
                sketchController.select(nil)
                selectTimelineMedia(media.id)
            } else { projectMessage = "The selected sound could not be added." }
        }
    }

    private var projectMenu: some View {
        Menu {
            Text("\(projectName) · \(projectSaveStatus)")
            Button("New Project", action: newProject).keyboardShortcut("n")
            Button("Open Project…", action: openProject).keyboardShortcut("o")
            Button("Save", action: { saveProjectFile(asNew: false) }).keyboardShortcut("s")
            Button("Save As…", action: { saveProjectFile(asNew: true) }).keyboardShortcut("s", modifiers: [.command, .shift])
        } label: { Image(systemName: "folder").frame(width: 28, height: 28) }
        .menuStyle(.borderlessButton).fixedSize().help("Project files · local save")
    }

    private func saveProjectFile(asNew: Bool) {
        func save(to url: URL) {
            do {
                var snapshot = makeProjectSnapshot()
                snapshot.name = url.deletingPathExtension().lastPathComponent
                try ProjectFileStore.write(snapshot, to: url)
                projectURL = url; projectName = snapshot.name
                saveProjectNow()
            } catch { projectMessage = error.localizedDescription }
        }
        if !asNew, let projectURL { save(to: projectURL); return }
        let panel = NSSavePanel()
        panel.title = "Save Keywase Project"; panel.nameFieldStringValue = projectName + ".keywase"
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            save(to: url.pathExtension == "keywase" ? url : url.appendingPathExtension("keywase"))
        }
    }

    private func newProject() {
        do {
            _ = try ProjectFileStore.checkpoint(makeProjectSnapshot())
            applyProject(KeywaseProject(id: UUID(), name: "Untitled Film", createdAt: Date(), modifiedAt: Date(),
                settings: ProjectSettings(), media: [], timeline: TimelineProjectState()), url: nil)
        } catch { projectMessage = error.localizedDescription }
    }

    private func openProject() {
        let panel = NSOpenPanel()
        panel.title = "Open Keywase Project"; panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let project = try ProjectFileStore.read(url)
                _ = try ProjectFileStore.checkpoint(makeProjectSnapshot())
                applyProject(project, url: url)
            } catch { projectMessage = error.localizedDescription }
        }
    }

    private func applyProject(_ project: KeywaseProject, url: URL?) {
        projectAutosaveTask?.cancel(); timelineCompositionTask?.cancel()
        timelineCompositionTask = nil; timelineCompositionRequestID = nil; pendingTimelineSeekTime = nil
        previewController.load(nil); previewController.pause()
        isTimelineSkimming = false; skimRestoreTime = nil
        projectID = project.id; projectName = project.name; projectCreatedAt = project.createdAt
        projectSettings = project.settings; projectURL = url
        importedMedia = project.media.map { $0.resolve() }
        selectedMediaID = nil; viewerPlaybackContext = .source
        timelineController.restore(project.timeline); timelineClips = project.timeline.clips
        sketchController.restore(project.sketchDocument ?? project.sketchStroke.map(SketchDocument.init(legacyStroke:)) ?? SketchDocument())
        editorHistory.clear(); uiState.returnToEditing()
        shouldRestoreTimelineOnAppear = !project.timeline.clips.isEmpty || !sketchController.document.elements.isEmpty
        restoreTimelineViewerIfNeeded(); saveProjectNow()
    }

    private func restoreTimelineViewerIfNeeded() {
        guard shouldRestoreTimelineOnAppear else { return }
        shouldRestoreTimelineOnAppear = false

        let referencedIDs = Set(timelineController.clips.map(\.mediaID))
        if let inaccessibleMedia = importedMedia.first(where: {
            referencedIDs.contains($0.id)
                && $0.builtInSoundID == nil
                && ($0.securityScopedBookmark == nil || !$0.isAvailable)
        }) {
            mediaIDAwaitingRelink = inaccessibleMedia.id
            importErrorMessage =
                "Keywase restored your edit, but needs you to locate "
                + "\(inaccessibleMedia.name) to restore access."
            return
        }

        viewerPlaybackContext = .timeline
        activateTimelinePlayback(at: timelineController.playheadTime)
    }

    private func scheduleProjectAutosave() {
        projectAutosaveTask?.cancel()
        projectSaveStatus = "Saving…"
        let project = makeProjectSnapshot()

        projectAutosaveTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(700))
                try Task.checkCancellation()
                try ProjectPersistence.saveAutosave(project)
                projectSaveStatus = "Autosaved"
                projectAutosaveTask = nil
            } catch is CancellationError {
                return
            } catch {
                projectSaveStatus = "Autosave Failed"
                projectAutosaveTask = nil
            }
        }
    }

    private func saveProjectNow() {
        projectAutosaveTask?.cancel()
        projectAutosaveTask = nil

        do {
            try ProjectPersistence.saveAutosave(makeProjectSnapshot())
            projectSaveStatus = "Autosaved"
        } catch {
            projectSaveStatus = "Autosave Failed"
        }
    }

    @MainActor
    private func makeProjectSnapshot() -> KeywaseProject {
        KeywaseProject(
            id: projectID,
            name: projectName,
            createdAt: projectCreatedAt,
            modifiedAt: Date(),
            settings: projectSettings,
            media: importedMedia.map { mediaAsset in
                ProjectMediaReference(asset: mediaAsset)
            },
            timeline: timelineController.projectSnapshot,
            sketchStroke: nil,
            sketchDocument: sketchController.savedDocument
        )
    }

    @MainActor
    private func handleMediaImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            if let relinkID = mediaIDAwaitingRelink,
               let selectedURL = urls.first {
                Task { @MainActor in
                    await relinkMedia(selectedURL, replacing: relinkID)
                }
                return
            }

            var authorizedMedia: [MediaAsset] = []

            for url in urls {
                let existingIndex = importedMedia.firstIndex { media in
                    media.url.standardizedFileURL == url.standardizedFileURL
                }
                let mediaID = existingIndex.map { importedMedia[$0].id }
                    ?? UUID()
                let media = MediaAsset(id: mediaID, url: url)

                guard media.securityScopedBookmark != nil else {
                    importErrorMessage =
                        "Keywase could not retain permission to open "
                        + "\(url.lastPathComponent) after relaunch."
                        + mediaBookmarkErrorDetails(for: media)
                    continue
                }

                if let existingIndex {
                    importedMedia[existingIndex] = media
                } else {
                    importedMedia.append(media)
                }
                authorizedMedia.append(media)
            }

            guard !authorizedMedia.isEmpty else { return }
            scheduleProjectAutosave()

            if let firstMedia = authorizedMedia.first {
                selectSourceMedia(firstMedia.id)
            }

        case .failure(let error):
            if let cocoaError = error as? CocoaError,
               cocoaError.code == .userCancelled {
                return
            }

            importErrorMessage = error.localizedDescription
        }
    }

    private func relinkMedia(
        _ selectedURL: URL,
        replacing mediaID: MediaAsset.ID
    ) async {
        guard let targetIndex = importedMedia.firstIndex(where: {
            $0.id == mediaID
        }) else {
            mediaIDAwaitingRelink = nil
            importErrorMessage = "The missing media reference no longer exists."
            return
        }

        let previousURL = importedMedia[targetIndex].url.standardizedFileURL
        let scoped = selectedURL.startAccessingSecurityScopedResource()
        defer { if scoped { selectedURL.stopAccessingSecurityScopedResource() } }
        do {
            let asset = AVURLAsset(url: selectedURL)
            let duration = try await asset.load(.duration).seconds
            let neededEnd = timelineController.clips
                .filter { $0.mediaID == mediaID }
                .map { $0.sourceStartTime + $0.duration }
                .max() ?? 0
            guard duration.isFinite, duration + 0.1 >= neededEnd else {
                importErrorMessage = "This file is shorter than the media used by the edit. "
                    + "Locate the original \(importedMedia[targetIndex].name)."
                return
            }
            let requiredType: AVMediaType = importedMedia[targetIndex].kind == .audio ? .audio : .video
            guard try await !asset.loadTracks(withMediaType: requiredType).isEmpty else {
                importErrorMessage = "This file does not contain the \(requiredType == .audio ? "audio" : "video") "
                    + "track used by the edit. Locate the original media."
                return
            }
        } catch {
            importErrorMessage = "Keywase could not read this media file: \(error.localizedDescription)"
            return
        }
        let matchingIndexes = importedMedia.indices.filter { index in
            importedMedia[index].url.standardizedFileURL == previousURL
        }
        var replacements: [(Int, MediaAsset)] = []

        for index in matchingIndexes {
            let replacement = MediaAsset(
                id: importedMedia[index].id,
                url: selectedURL
            )
            guard replacement.securityScopedBookmark != nil,
                  replacement.isAvailable else {
                importErrorMessage =
                    "Keywase still cannot read \(selectedURL.lastPathComponent). "
                    + "Choose the original file in Finder and check that it has finished downloading."
                    + mediaBookmarkErrorDetails(for: replacement)
                return
            }
            replacements.append((index, replacement))
        }

        for (index, replacement) in replacements {
            importedMedia[index] = replacement
        }

        mediaIDAwaitingRelink = nil
        importErrorMessage = nil
        selectedMediaID = mediaID
        saveProjectNow()
        shouldRestoreTimelineOnAppear = true
        restoreTimelineViewerIfNeeded()
        guard mediaIDAwaitingRelink == nil else { return }
        viewerPlaybackContext = .timeline
        activateTimelinePlayback(at: timelineController.playheadTime)
    }

    private func mediaBookmarkErrorDetails(for media: MediaAsset) -> String {
        guard let description = media.bookmarkCreationErrorDescription else {
            return ""
        }
        return "\n\nmacOS: \(description)"
    }

    private func selectSourceMedia(_ mediaID: MediaAsset.ID) {
        timelineCompositionTask?.cancel()
        timelineCompositionTask = nil
        timelineCompositionRequestID = nil
        pendingTimelineSeekTime = nil
        isTimelineSkimming = false
        skimRestoreTime = nil
        viewerPlaybackContext = .source
        timelineController.clearSelection()
        selectedMediaID = mediaID
        previewController.load(
            importedMedia.first { $0.id == mediaID }
        )
    }

    private func selectTimelineMedia(_ mediaID: MediaAsset.ID) {
        viewerPlaybackContext = .timeline
        selectedMediaID = mediaID
        activateTimelinePlayback(at: timelineController.playheadTime)
    }

    private func scrubTimeline(to timelineTime: TimeInterval) {
        finishTimelineTextEditing()
        previewController.pause()
        isTimelineSkimming = false
        skimRestoreTime = nil
        viewerPlaybackContext = .timeline
        let target = timelineController.seekTarget(at: timelineTime)
        if let target {
            selectedMediaID = target.mediaID
        }

        timelineController.previewPlayhead(at: timelineTime)
        activateTimelinePlayback(at: TimelineTime.aligned(timelineTime), useSkimSeek: true)
    }

    private func toggleEditorPlayback() {
        if previewController.isPlaying { previewController.pause(); return }
        guard previewController.canPlay else { return }
        if viewerPlaybackContext == .timeline {
            let parked = EditorTransportPolicy.resume(parked: timelineController.playheadTime,
                restored: skimRestoreTime, duration: previewController.duration)
            isTimelineSkimming = false
            skimRestoreTime = nil
            previewController.seek(to: parked)
            previewController.play()
        } else { previewController.togglePlayback() }
    }

    private func finishTimelineTextEditing() {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.isEditable {
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }

    private func reviewSilence() {
        guard let clip = timelineController.selectedClip,
              let media = importedMedia.first(where: { $0.id == clip.mediaID }) else { return }
        previewController.pause()
        silenceReview = SilenceReviewRequest(projectID: projectID, clip: clip, media: media,
            timeline: timelineController.projectSnapshot, graphics: sketchController.document)
    }

    private func applySilenceCuts(_ ranges: [SilenceRange], request: SilenceReviewRequest) {
        applyRangeRemoval(
            ranges,
            expectedProjectID: request.projectID,
            expectedTimeline: request.timeline,
            expectedGraphics: request.graphics,
            label: "silence"
        )
    }

    private func requestAIEdit(_ command: String) {
        let selectedVideoClip = timelineController.selectedClip.flatMap { clip in
            clip.track == .video ? clip : nil
        }
        let selectedVideoIDs = Set(timelineController.selectedClips
            .filter { $0.track == .video }.map(\.mediaID))
        let timelineVideoIDs = Set(timelineController.clips
            .filter { $0.track == .video }.map(\.mediaID))
        let requestedIDs = selectedVideoIDs.isEmpty ? timelineVideoIDs : selectedVideoIDs
        let sources = importedMedia.enumerated()
            .filter { requestedIDs.isEmpty
                ? $0.element.kind == .video
                : requestedIDs.contains($0.element.id) && $0.element.kind == .video }
            .sorted { left, right in
                let leftStart = timelineController.clips.filter { $0.mediaID == left.element.id }
                    .map(\.startTime).min() ?? .infinity
                let rightStart = timelineController.clips.filter { $0.mediaID == right.element.id }
                    .map(\.startTime).min() ?? .infinity
                return leftStart == rightStart ? left.offset < right.offset : leftStart < rightStart
            }
            .map(\.element)
        let transcriptProvider: @MainActor (MediaAsset) async throws -> MediaTranscript = { media in
            // Editing intent must not inherit the Captions panel's manual
            // language choice; detect the actual source speech independently.
            try await transcriptController.transcriptForAnalysis(
                media, language: .automatic, forceRefresh: true
            )
        }

        aiCommandController.sendMessage(
            command,
            context: AIEditorAgentContext(
                projectID: projectID,
                clip: selectedVideoClip,
                selectedClipCount: timelineController.selectedClipCount,
                mediaURL: selectedVideoClip.flatMap { clip in
                    importedMedia.first { $0.id == clip.mediaID }?.url
                },
                mediaLibrary: importedMedia,
                sourceMedia: sources,
                timeline: timelineController.projectSnapshot,
                graphics: sketchController.document
            ),
            transcriptProvider: transcriptProvider,
            applyProposal: applyAIProposal
        )
    }

    private func reviewAIProposal() {
        aiProposalReview = aiCommandController.proposal
    }

    private func applyAIProposal(_ proposal: AIEditProposal) -> Bool {
        applyAIEdit(proposal.plan.cuts, proposal: proposal)
    }

    private func applyLatestAIProposal() {
        guard let proposal = aiCommandController.proposal else { return }
        _ = applyAIProposal(proposal)
    }

    @discardableResult
    private func applyAIEdit(
        _ cuts: [AIEditPlan.Cut],
        proposal: AIEditProposal
    ) -> Bool {
        guard aiCommandController.appliedProposalID != proposal.id else { return false }
        guard projectID == proposal.projectID,
              timelineController.clips == proposal.timeline.clips,
              sketchController.document == proposal.graphics else {
            projectMessage = "The project changed during analysis. Nothing was changed. Analyze again."
            return false
        }
        if let replacement = proposal.replacementTimeline {
            return applyNewSourceMontage(cuts, proposal: proposal, replacement: replacement)
        }
        guard !proposal.sourceMediaIDs.isEmpty ||
              timelineController.selectedClip?.id == proposal.analyzedClip.id else {
            projectMessage = "Select the originally analyzed clip before applying these AI cuts. Nothing was changed."
            return false
        }
        let applied = applyRangeRemoval(
            cuts.map { SilenceRange(start: $0.start, end: $0.end) },
            expectedProjectID: proposal.projectID,
            expectedTimeline: proposal.timeline,
            expectedGraphics: proposal.graphics,
            label: "AI review"
        )
        if applied { aiCommandController.markProposalApplied(proposal) }
        return applied
    }

    /// A source-based edit never destroys the open timeline without first
    /// writing an independently openable project version. One Undo also
    /// restores the exact old timeline and graphics in the running editor.
    private func applyNewSourceMontage(
        _ cuts: [AIEditPlan.Cut],
        proposal: AIEditProposal,
        replacement: TimelineProjectState
    ) -> Bool {
        let newGraphics = SketchDocument()
        let result = TimelineRangeRemoval.apply(
            cuts.map { SilenceRange(start: $0.start, end: $0.end) },
            timeline: replacement,
            graphics: newGraphics
        )
        guard result.appliedCutCount > 0 else {
            projectMessage = "No safe cuts were available. The existing edit is unchanged."
            return false
        }
        let recoveryURL: URL
        do {
            recoveryURL = try ProjectFileStore.checkpoint(makeProjectSnapshot())
        } catch {
            projectMessage = "Could not save the original project before the AI edit: \(error.localizedDescription)"
            return false
        }

        let previousTimeline = timelineController.projectSnapshot
        let previousGraphics = sketchController.document
        previewController.pause()
        isTimelineSkimming = false
        skimRestoreTime = nil
        viewerPlaybackContext = .timeline
        timelineController.restore(result.timeline)
        sketchController.restore(result.graphics)
        editorHistory.record(undo: {
            timelineController.restore(previousTimeline)
            sketchController.restore(previousGraphics)
        }, redo: {
            timelineController.restore(result.timeline)
            sketchController.restore(result.graphics)
        })
        saveProjectNow()
        scheduleTimelineCompositionRebuild(at: result.timeline.playheadTime, resumePlayback: false)
        projectMessage = "Created a new rough cut from the full source. "
            + "The prior edit is saved at \(recoveryURL.path). "
            + "Undo also restores it in this session."
        aiCommandController.markProposalApplied(proposal)
        return true
    }

    @discardableResult
    private func applyRangeRemoval(
        _ ranges: [SilenceRange],
        expectedProjectID: UUID,
        expectedTimeline: TimelineProjectState,
        expectedGraphics: SketchDocument,
        label: String
    ) -> Bool {
        guard projectID == expectedProjectID,
              timelineController.clips == expectedTimeline.clips,
              sketchController.document == expectedGraphics else {
            projectMessage = "The project changed during analysis. Analyze again before applying cuts."
            return false
        }
        guard !ranges.isEmpty else { return false }
        if let earliest = ranges.map(\.start).min(),
           expectedGraphics.elements.contains(where: {
               $0.isLocked && $0.startTime + $0.duration > earliest
           }) {
            projectMessage = "Unlock the affected graphics before ripple cutting. No cuts were applied."
            return false
        }

        let before = timelineController.projectSnapshot
        let graphics = sketchController.document
        let result = TimelineRangeRemoval.apply(ranges, timeline: before, graphics: graphics)
        guard result.appliedCutCount > 0 else {
            projectMessage = "No valid frame-aligned cuts were available. Nothing was changed."
            return false
        }

        previewController.pause(); isTimelineSkimming = false; skimRestoreTime = nil
        viewerPlaybackContext = .timeline
        timelineController.restore(result.timeline); sketchController.restore(result.graphics)
        editorHistory.record(undo: {
            timelineController.restore(before); sketchController.restore(graphics)
        }, redo: {
            timelineController.restore(result.timeline); sketchController.restore(result.graphics)
        })
        scheduleTimelineCompositionRebuild(at: result.timeline.playheadTime, resumePlayback: false)
        projectMessage = "Removed \(TimelineTime.compactTimecode(for: result.removedDuration)) "
            + "across \(result.appliedCutCount) \(label) cuts.\n\n"
            + "Project duration: \(TimelineTime.compactTimecode(for: result.durationBefore)) → "
            + TimelineTime.compactTimecode(for: result.durationAfter)
        return true
    }

    private func seekEditor(to time: Double) {
        if viewerPlaybackContext == .timeline { scrubTimeline(to: time) }
        else { previewController.pause(); previewController.seek(to: time) }
    }

    private func handleEditorKey(_ key: UInt16, _ modifiers: NSEvent.ModifierFlags) -> Bool {
        guard !sketchController.isDrawing, timelineController.movingClipID == nil else { return false }
        if key == 49, modifiers.isEmpty { toggleEditorPlayback(); return true }
        if (key == 123 || key == 124), modifiers.isEmpty || modifiers == .shift {
            let origin = viewerPlaybackContext == .timeline
                ? (skimRestoreTime ?? timelineController.playheadTime) : previewController.currentTime
            let frames = modifiers == .shift ? 10 : 1
            seekEditor(to: EditorTransportPolicy.step(from: origin, frames: key == 123 ? -frames : frames,
                duration: previewController.duration, fps: projectSettings.framesPerSecond))
            return true
        }
        if key == 11, modifiers == .command {
            previewController.pause()
            // The parked edit point owns cuts; hover is only a temporary preview.
            if let parked = skimRestoreTime { timelineController.previewPlayhead(at: parked) }
            if sketchController.hasSelectedTimelineGraphic {
                sketchController.splitSelectedGraphic(at: timelineController.playheadTime)
            } else { timelineController.splitAtPlayhead() }
            return true
        }
        if key == 6, modifiers == .command || modifiers == [.command, .shift] {
            previewController.pause()
            if modifiers == .command { editorHistory.undo() } else { editorHistory.redo() }
            return true
        }
        if key == 51, modifiers.isEmpty {
            previewController.pause()
            if sketchController.selectedElementID != nil { sketchController.deleteSelected() }
            else { timelineController.deleteSelectedClip() }
            return true
        }
        return false
    }

    private func skimTimeline(to timelineTime: TimeInterval?) {
        // Playback owns the Viewer while running. The red skimmer can still
        // follow the pointer visually, but it must not pause or seek the player.
        guard !previewController.isPlaying else { return }

        guard let timelineTime else {
            guard isTimelineSkimming else { return }
            let restoreTime = skimRestoreTime
                ?? timelineController.playheadTime
            isTimelineSkimming = false
            skimRestoreTime = nil
            activateTimelinePlayback(
                at: restoreTime,
                useSkimSeek: true
            )
            return
        }

        if !isTimelineSkimming {
            skimRestoreTime = timelineController.playheadTime
            isTimelineSkimming = true
            previewController.pause()
        }

        viewerPlaybackContext = .timeline
        activateTimelinePlayback(
            at: timelineTime,
            useSkimSeek: true
        )
    }

    private func activateTimelinePlayback(
        at timelineTime: TimeInterval,
        useSkimSeek: Bool = false
    ) {
        pendingTimelineSeekTime = timelineTime

        if previewController.isTimelinePlayback,
           timelineCompositionTask == nil {
            pendingTimelineSeekTime = nil
            if useSkimSeek {
                previewController.skim(to: timelineTime)
            } else {
                previewController.seek(to: timelineTime)
            }
            return
        }

        // A first hover can arrive while the composition is being prepared.
        // Keep only its newest requested frame instead of rebuilding per pixel.
        guard timelineCompositionTask == nil else { return }

        rebuildTimelineComposition(
            at: timelineTime,
            resumePlayback: false
        )
    }

    private func rebuildTimelineComposition(
        at timelineTime: TimeInterval,
        resumePlayback: Bool
    ) {
        timelineCompositionTask?.cancel()
        pendingTimelineSeekTime = timelineTime
        previewController.prepareForTimelineRebuild()

        let requestID = UUID()
        timelineCompositionRequestID = requestID
        let clips = timelineController.clips
        let mediaAssets = importedMedia

        timelineCompositionTask = Task { @MainActor in
            do {
                let build = try await TimelineCompositionBuilder().build(
                    clips: clips,
                    mediaAssets: mediaAssets,
                    settings: projectSettings,
                    minimumDuration: max(sketchController.document.elements.map { $0.startTime + $0.duration }.max() ?? 0,
                                         timelineController.clips.isEmpty ? 5 : 0),
                    preview: true
                )
                try Task.checkCancellation()
                guard timelineCompositionRequestID == requestID,
                      viewerPlaybackContext == .timeline else { return }

                let targetTime = pendingTimelineSeekTime ?? timelineTime
                previewController.loadTimeline(
                    build,
                    at: targetTime,
                    autoplay: resumePlayback
                )
                if isTimelineSkimming {
                    previewController.skim(to: targetTime)
                }
                pendingTimelineSeekTime = nil
                timelineCompositionTask = nil
                timelineCompositionRequestID = nil
            } catch is CancellationError {
                return
            } catch {
                guard timelineCompositionRequestID == requestID else {
                    return
                }
                timelineCompositionTask = nil
                timelineCompositionRequestID = nil
                importErrorMessage = error.localizedDescription
            }
        }
    }

    /// Coalesce a batch edit (such as dozens of silence cuts across video,
    /// audio and graphics) into one AVFoundation rebuild instead of rebuilding
    /// once per observable document update.
    private func scheduleTimelineCompositionRebuild(
        at timelineTime: TimeInterval,
        resumePlayback: Bool
    ) {
        pendingTimelineRebuildResumePlayback =
            pendingTimelineRebuildResumePlayback || resumePlayback
        timelineRebuildDebounceTask?.cancel()
        timelineRebuildDebounceTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(55))
                try Task.checkCancellation()
                let shouldResume = pendingTimelineRebuildResumePlayback
                pendingTimelineRebuildResumePlayback = false
                timelineRebuildDebounceTask = nil
                rebuildTimelineComposition(
                    at: timelineTime,
                    resumePlayback: shouldResume
                )
            } catch is CancellationError {
                return
            } catch {
                return
            }
        }
    }

    private func seekTranscript(to sourceTime: TimeInterval) {
        previewController.pause()

        guard let clip = timelineController.selectedClip else {
            previewController.seek(to: sourceTime)
            return
        }

        let localTime = min(
            clip.duration,
            max(0, sourceTime - clip.sourceStartTime)
        )
        let timelineTime = clip.startTime + localTime
        viewerPlaybackContext = .timeline
        timelineController.previewPlayhead(at: timelineTime)
        activateTimelinePlayback(at: timelineTime)
    }

    private var selectedMedia: MediaAsset? {
        guard let selectedMediaID else {
            return nil
        }

        return importedMedia.first { $0.id == selectedMediaID }
    }

    // MARK: - Viewer

    private var viewerArea: some View {
        EditorViewerWorkspace(
            selectedMedia: selectedMedia,
            timelineController: timelineController,
            previewController: previewController,
            sketchController: sketchController,
            aiCommandController: aiCommandController,
            isTimelineContext: viewerPlaybackContext == .timeline,
            isCompositionReady: timelineCompositionTask == nil,
            projectSettings: projectSettings,
            exportButton: HStack(spacing: 10) {
                SilenceRemovalButton(timeline: timelineController, action: reviewSilence)
                projectMenu; exportButton
            },
            enterCreativeMode: enterCreativeMode,
            exitCreativeMode: exitCreativeMode,
            onShowSelection: {
                previewController.pause()
                guard let element = sketchController.selectedElement else { return }
                scrubTimeline(to: element.startTime + min(0.84, max(0, element.duration - TimelineTime.frameDuration)))
            },
            togglePlayback: toggleEditorPlayback,
            seek: seekEditor,
            submitAICommand: requestAIEdit,
            reviewAIProposal: reviewAIProposal,
            applyAIProposal: applyLatestAIProposal
        )
    }

    // MARK: - Inspector

    private var inspector: some View {
        Group {
            if aiCommandController.showsChat {
                AIConversationPanel(
                    controller: aiCommandController,
                    reviewProposal: reviewAIProposal,
                    applyProposal: applyLatestAIProposal,
                    submit: requestAIEdit
                )
            } else if sketchController.selectedElement != nil {
                CreativeToolPalette(
                    sketch: sketchController,
                    isTimelineReady: viewerPlaybackContext == .timeline && timelineCompositionTask == nil,
                    currentTime: timelineController.playheadTime,
                    timelineDuration: previewController.duration,
                    projectCanvasWidth: Double(projectSettings.canvasWidth),
                    inspectorOnly: true,
                    onShowSelection: {
                        guard let element = sketchController.selectedElement else { return }
                        scrubTimeline(to: element.startTime + min(0.84,
                            max(0, element.duration - TimelineTime.frameDuration)))
                    }
                )
            } else {
                ClipInspectorView(controller: timelineController)
            }
        }
    }
    
    
}


// MARK: - Preview

#Preview {
    EditorView()
        .frame(
            width: 1512,
            height: 982
        )
}
