import SwiftUI

struct AICommandBar: View {
    @ObservedObject var controller: AICommandController
    let enterSketchMode: () -> Void
    let submit: (String) -> Void
    @State private var command = ""

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: controller.isWorking ? "sparkles" : "command")
                .font(.system(size: 13))
                .foregroundStyle(controller.isWorking ? AppTheme.accent : AppTheme.textMuted)

            if controller.isWorking {
                ProgressView().controlSize(.small)
                Text(controller.progressMessage ?? controller.phase.title)
                    .font(AppTheme.Typography.body)
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            } else {
                TextField("Ask DeepSeek or describe an edit…", text: $command)
                    .textFieldStyle(.plain)
                    .font(AppTheme.Typography.body)
                    .onSubmit(submitCommand)
            }

            Spacer(minLength: 4)

            Button {
                controller.showsChat.toggle()
            } label: {
                Image(systemName: controller.showsChat
                    ? "bubble.left.and.bubble.right.fill"
                    : "bubble.left.and.bubble.right")
            }
            .buttonStyle(AppInteractiveButtonStyle())
            .appHoverHighlight()
            .help(controller.showsChat ? "Hide AI chat" : "Show AI chat")

            if controller.isWorking {
                Button("Cancel", action: controller.cancel)
                    .buttonStyle(AppInteractiveButtonStyle())
                    .font(AppTheme.Typography.control)
            } else {
                Button {
                    controller.showsAPIKeySetup = true
                } label: {
                    Image(systemName: controller.hasAPIKey ? "key.fill" : "key")
                }
                .buttonStyle(AppInteractiveButtonStyle())
                .appHoverHighlight()
                .help("DeepSeek API key")

                Button(action: enterSketchMode) {
                    Image(systemName: "pencil.and.outline")
                }
                .buttonStyle(AppInteractiveButtonStyle())
                .appHoverHighlight()
                .help("Enter Sketch Mode")

                Button(action: submitCommand) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? AppTheme.textMuted : AppTheme.accent)
                        .clipShape(Circle())
                }
                .buttonStyle(AppInteractiveButtonStyle())
                .disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("Send to DeepSeek")
            }
        }
        .foregroundStyle(AppTheme.textSecondary)
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(AppTheme.surface)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(controller.errorMessage == nil ? AppTheme.divider : Color.red.opacity(0.7), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .sheet(isPresented: $controller.showsAPIKeySetup) {
            DeepSeekAPIKeyView(controller: controller)
        }
    }

    private func submitCommand() {
        let value = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        command = ""
        submit(value)
    }
}

struct AIConversationPanel: View {
    @ObservedObject var controller: AICommandController
    let reviewProposal: () -> Void
    let applyProposal: () -> Void
    let submit: (String) -> Void
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(AppTheme.accent)
                Text("DeepSeek")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    controller.clearConversation()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .help("New conversation")
                Button {
                    controller.showsChat = false
                } label: {
                    Image(systemName: "xmark")
                }
                .help("Hide chat")
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(AppTheme.textSecondary)
            .padding(.horizontal, 14)
            .frame(height: 38)

            Divider().overlay(AppTheme.divider)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 9) {
                        if controller.chatMessages.isEmpty {
                            Text("Ask about your edit, or select a clip and describe what to cut.")
                                .font(AppTheme.Typography.body)
                                .foregroundStyle(AppTheme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 8)
                        }

                        ForEach(controller.chatMessages) { message in
                            Text(message.text)
                                .font(AppTheme.Typography.body)
                                .foregroundStyle(AppTheme.textPrimary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(
                                    message.role == .user
                                        ? AppTheme.surfaceSecondary
                                        : AppTheme.surface,
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                                .id(message.id)
                        }

                        if let proposal = controller.proposal {
                            proposalCard(proposal)
                                .id("proposal")
                        }

                        if controller.isWorking {
                            HStack(spacing: 7) {
                                ProgressView().controlSize(.small)
                                Text(controller.progressMessage ?? controller.phase.title)
                                    .font(AppTheme.Typography.detail)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("working")
                        }
                    }
                    .padding(12)
                }
                .onChange(of: controller.chatMessages.count) { _, _ in
                    scrollToLatest(proxy)
                }
                .onChange(of: controller.proposal?.id) { _, _ in
                    scrollToLatest(proxy)
                }
            }

            Divider().overlay(AppTheme.divider)

            HStack(spacing: 8) {
                TextField("Message DeepSeek…", text: $draft)
                    .textFieldStyle(.plain)
                    .font(AppTheme.Typography.body)
                    .onSubmit(sendDraft)
                Button(action: sendDraft) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 27, height: 27)
                        .background(AppTheme.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help("Send message")
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppTheme.chrome)
    }

    private func sendDraft() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        draft = ""
        submit(value)
    }

    private func proposalCard(_ proposal: AIEditProposal) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(controller.appliedProposalID == proposal.id
                    ? "Applied edit"
                    : "Cut proposal")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(proposal.plan.cuts.count) cuts")
                    .font(AppTheme.Typography.detail)
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Text(proposal.plan.summary)
                .font(AppTheme.Typography.body)
                .fixedSize(horizontal: false, vertical: true)

            if !proposal.plan.cuts.isEmpty {
                Text("Removes \(TimelineTime.compactTimecode(for: proposal.plan.cuts.reduce(0) { $0 + $1.duration }))")
                    .font(AppTheme.Typography.timecode)
                    .foregroundStyle(AppTheme.textSecondary)

                HStack(spacing: 8) {
                    Button("Review", action: reviewProposal)
                    if controller.appliedProposalID != proposal.id {
                        Button("Apply", action: applyProposal)
                            .buttonStyle(.borderedProminent)
                            .tint(AppTheme.accent)
                    }
                }
                .font(AppTheme.Typography.control)
                .disabled(controller.isWorking)
            }
        }
        .foregroundStyle(AppTheme.textPrimary)
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        if controller.isWorking {
            proxy.scrollTo("working", anchor: .bottom)
        } else if controller.proposal != nil {
            proxy.scrollTo("proposal", anchor: .bottom)
        } else if let last = controller.chatMessages.last {
            proxy.scrollTo(last.id, anchor: .bottom)
        }
    }
}

private struct DeepSeekAPIKeyView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: AICommandController
    @State private var key = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect DeepSeek").font(.title3.weight(.semibold))
            Text("The key is stored in macOS Keychain. When you request an AI edit, Keywase sends selected compressed frames, transcript text, timestamps, and local audio-analysis results. The original video and audio files are not uploaded.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SecureField("DeepSeek API key", text: $key)
                .textFieldStyle(.roundedBorder)
            if controller.hasAPIKey {
                Label("An API key is saved on this Mac", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.green)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                if controller.hasAPIKey {
                    Button("Remove Saved Key", role: .destructive) {
                        controller.removeAPIKey(); key = ""
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do { try controller.saveAPIKey(key); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
                .buttonStyle(.borderedProminent).tint(AppTheme.accent)
                .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 520)
    }
}

struct AIEditReviewView: View {
    @Environment(\.dismiss) private var dismiss
    let proposal: AIEditProposal
    let preview: (TimeInterval) -> Void
    let apply: ([AIEditPlan.Cut]) -> Void
    @State private var selected: Set<UUID>

    init(
        proposal: AIEditProposal,
        preview: @escaping (TimeInterval) -> Void,
        apply: @escaping ([AIEditPlan.Cut]) -> Void
    ) {
        self.proposal = proposal
        self.preview = preview
        self.apply = apply
        _selected = State(initialValue: Set(proposal.plan.cuts.map(\.id)))
    }

    private var chosen: [AIEditPlan.Cut] {
        proposal.plan.cuts.filter { selected.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Review AI edit").font(.title3.weight(.semibold))
                    Text(proposal.analyzedClip.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text("\(Int(proposal.plan.confidence * 100))% confidence")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }

            Text(proposal.plan.summary).font(.callout).fixedSize(horizontal: false, vertical: true)
            Text("Nothing has changed yet. Selected ranges will ripple all tracks together and remain undoable.")
                .font(.caption).foregroundStyle(AppTheme.Creative.accent)

            if proposal.plan.cuts.isEmpty {
                ContentUnavailableView(
                    "No Safe Cuts Suggested",
                    systemImage: "checkmark.circle",
                    description: Text("DeepSeek did not find removals it could recommend confidently.")
                )
            } else {
                HStack {
                    Text("\(chosen.count) of \(proposal.plan.cuts.count) suggestions")
                    Spacer()
                    Button("Select all") { selected = Set(proposal.plan.cuts.map(\.id)) }
                    Button("None") { selected = [] }
                }.font(.caption)

                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(proposal.plan.cuts) { cut in
                            HStack(alignment: .top, spacing: 12) {
                                Toggle("", isOn: Binding(
                                    get: { selected.contains(cut.id) },
                                    set: { enabled in
                                        if enabled { selected.insert(cut.id) }
                                        else { selected.remove(cut.id) }
                                    }
                                )).labelsHidden()
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("\(TimelineTime.timecode(for: cut.start)) – \(TimelineTime.timecode(for: cut.end))")
                                        .font(.system(size: 12, design: .monospaced))
                                    Text(cut.reason).font(.callout).fixedSize(horizontal: false, vertical: true)
                                    Text("\(Int(cut.confidence * 100))% · removes \(TimelineTime.compactTimecode(for: cut.duration))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Preview") { preview(cut.start) }
                            }
                            .padding(10)
                            .background(AppTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
            }

            HStack {
                Text("One Undo restores the complete edit.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Apply \(chosen.count) Cuts") {
                    apply(chosen); dismiss()
                }
                .buttonStyle(.borderedProminent).tint(AppTheme.accent)
                .disabled(chosen.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24).frame(width: 720, height: 600)
        .background(AppTheme.background).foregroundStyle(AppTheme.textPrimary)
    }
}
