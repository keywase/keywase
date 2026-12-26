import Combine
import Foundation

@MainActor
final class AICommandController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case transcribing
        case analyzingLocally
        case planning
        case responding
        case applying

        var title: String {
            switch self {
            case .idle: "Ready"
            case .transcribing: "Transcribing on this Mac…"
            case .analyzingLocally: "Reading frames and audio…"
            case .planning: "DeepSeek is planning the edit…"
            case .responding: "DeepSeek is thinking…"
            case .applying: "Applying the approved edit…"
            }
        }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var progressMessage: String?
    @Published private(set) var proposal: AIEditProposal?
    @Published private(set) var appliedProposalID: UUID?
    @Published private(set) var chatMessages: [AIChatMessage] = []
    @Published var showsChat = false
    @Published private(set) var hasAPIKey: Bool
    @Published var errorMessage: String?
    @Published var showsAPIKeySetup = false

    private let agentClient = DeepSeekEditorAgentClient()
    private var planningTask: Task<Void, Never>?
    private var activeRequestID: UUID?
    private var completedConversation: [DeepSeekAgentMessage] = []
    private var agentMessages: [DeepSeekAgentMessage] = []
    private var latestAnalysis: AIClipAnalysis?
    private var latestAgentContext: AIEditorAgentContext?

    init() {
        hasAPIKey = DeepSeekCredentialStore.load() != nil
    }

    deinit { planningTask?.cancel() }

    var isWorking: Bool { phase != .idle }
    func saveAPIKey(_ key: String) throws {
        try DeepSeekCredentialStore.save(key)
        hasAPIKey = DeepSeekCredentialStore.load() != nil
        showsAPIKeySetup = false
    }

    func removeAPIKey() {
        DeepSeekCredentialStore.delete()
        hasAPIKey = false
    }

    func sendMessage(
        _ text: String,
        context: AIEditorAgentContext,
        transcriptProvider: @escaping @MainActor (MediaAsset) async throws -> MediaTranscript,
        applyProposal: @escaping @MainActor (AIEditProposal) -> Bool
    ) {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        planningTask?.cancel()
        let requestID = UUID()
        activeRequestID = requestID
        phase = .idle
        progressMessage = nil
        errorMessage = nil
        showsChat = true
        chatMessages.append(AIChatMessage(role: .user, text: message))

        guard let apiKey = DeepSeekCredentialStore.load() else {
            activeRequestID = nil
            showsAPIKeySetup = true
            chatMessages.append(AIChatMessage(
                role: .assistant,
                text: "Add your DeepSeek API key, then send that message again."
            ))
            return
        }

        if AIEditAuthorization.isApprovalOfExistingProposal(message),
           let proposal, proposal.id != appliedProposalID,
           !proposal.plan.cuts.isEmpty {
            let applied = applyProposal(proposal)
            if applied { markProposalApplied(proposal) }
            chatMessages.append(AIChatMessage(role: .assistant, text: applied
                ? "Applied the reviewed cuts. One Undo restores the previous timeline."
                : "The project changed since that plan was reviewed. No cuts were applied; analyze again."))
            activeRequestID = nil
            return
        }

        if AIEditAuthorization.permitsSourceRoughCut(message),
           !AIEditAuthorization.isApprovalOfExistingProposal(message),
           !context.sourceMedia.isEmpty {
            planningTask = Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await performSourceRoughCut(
                        request: message,
                        requestID: requestID,
                        context: context,
                        transcriptProvider: transcriptProvider,
                        apiKey: apiKey,
                        applyProposal: applyProposal
                    )
                    guard activeRequestID == requestID else { return }
                    phase = .idle
                    progressMessage = nil
                    planningTask = nil
                    activeRequestID = nil
                } catch is CancellationError {
                    guard activeRequestID == requestID else { return }
                    phase = .idle
                    progressMessage = nil
                    planningTask = nil
                    activeRequestID = nil
                } catch {
                    guard activeRequestID == requestID, !Task.isCancelled else { return }
                    phase = .idle
                    progressMessage = nil
                    planningTask = nil
                    activeRequestID = nil
                    errorMessage = error.localizedDescription
                    chatMessages.append(AIChatMessage(role: .assistant,
                        text: "I couldn't complete the cut: \(error.localizedDescription) No edits were applied."))
                }
            }
            return
        }

        agentMessages = completedConversation
        agentMessages.append(DeepSeekAgentMessage(role: "user", content: message))
        planningTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                phase = .responding
                var completed = false
                var proposedInThisRequest = false
                let mayApplyExistingProposal = AIEditAuthorization.isApprovalOfExistingProposal(message)
                for _ in 0..<12 {
                    try Task.checkCancellation()
                    let turn = try await agentClient.respond(
                        messages: agentMessages,
                        apiKey: apiKey
                    )
                    try Task.checkCancellation()
                    guard activeRequestID == requestID else { throw CancellationError() }
                    let analysisAvailableBeforeTurn = latestAnalysis != nil
                    let proposalAvailableBeforeTurn = proposal != nil
                        && (proposedInThisRequest || mayApplyExistingProposal)
                    agentMessages.append(DeepSeekAgentMessage(
                        role: "assistant",
                        content: turn.text,
                        reasoningContent: turn.reasoningContent,
                        toolCalls: turn.toolCalls
                    ))

                    if turn.toolCalls.isEmpty {
                        let reply = turn.text ?? "I finished reviewing the request."
                        chatMessages.append(AIChatMessage(role: .assistant, text: reply))
                        completedConversation.append(DeepSeekAgentMessage(
                            role: "user", content: message
                        ))
                        completedConversation.append(DeepSeekAgentMessage(
                            role: "assistant",
                            content: reply,
                            reasoningContent: turn.reasoningContent
                        ))
                        if completedConversation.count > 12 {
                            completedConversation.removeFirst(completedConversation.count - 12)
                        }
                        completed = true
                        break
                    }

                    for call in turn.toolCalls {
                        let priorProposalID = proposal?.id
                        let result = try await executeAgentTool(
                            call,
                            userRequest: message,
                            requestID: requestID,
                            apiKey: apiKey,
                            context: context,
                            analysisAvailableBeforeTurn: analysisAvailableBeforeTurn,
                            proposalAvailableBeforeTurn: proposalAvailableBeforeTurn,
                            transcriptProvider: transcriptProvider,
                            applyProposal: applyProposal
                        )
                        try Task.checkCancellation()
                        guard activeRequestID == requestID else { throw CancellationError() }
                        if call.function.name == "propose_cut_plan",
                           proposal?.id != priorProposalID {
                            proposedInThisRequest = true
                        }
                        agentMessages.append(DeepSeekAgentMessage(
                            role: "tool",
                            content: result.content,
                            toolCallID: call.id
                        ))
                        if !result.frames.isEmpty {
                            agentMessages.append(DeepSeekAgentMessage(
                                role: "user",
                                content: "These are ordered representative frames returned by analyze_selected_clip.",
                                frames: result.frames
                            ))
                        }
                    }
                    phase = .responding
                }
                if !completed {
                    throw AIPlanningError.rejectedRequest(
                        "DeepSeek used too many analysis steps. Try a more focused request."
                    )
                }
                // Keep the conversation and tool facts, but do not repeatedly
                // resend base64 frame data on later chat turns.
                agentMessages.removeAll()
                phase = .idle
                planningTask = nil
                activeRequestID = nil
            } catch is CancellationError {
                guard activeRequestID == requestID else { return }
                phase = .idle
                planningTask = nil
                activeRequestID = nil
            } catch {
                guard activeRequestID == requestID, !Task.isCancelled else { return }
                phase = .idle
                planningTask = nil
                activeRequestID = nil
                errorMessage = error.localizedDescription
                chatMessages.append(AIChatMessage(
                    role: .assistant,
                    text: "I couldn't complete that request: \(error.localizedDescription)"
                ))
            }
        }
    }

    func cancel() {
        planningTask?.cancel()
        planningTask = nil
        activeRequestID = nil
        phase = .idle
        progressMessage = nil
    }

    func dismissProposal() { proposal = nil }

    func markProposalApplied(_ proposal: AIEditProposal) {
        appliedProposalID = proposal.id
    }

    func clearConversation() {
        planningTask?.cancel()
        planningTask = nil
        activeRequestID = nil
        phase = .idle
        progressMessage = nil
        chatMessages.removeAll()
        completedConversation.removeAll()
        agentMessages.removeAll()
        proposal = nil
        appliedProposalID = nil
        latestAnalysis = nil
        latestAgentContext = nil
    }

    private struct SourcePlan {
        let media: MediaAsset
        let duration: TimeInterval
        let cuts: [AIEditPlan.Cut]
        let narrativeCutCount: Int
        let narrativeRemovedDuration: TimeInterval
        let recognizedWordCount: Int
    }

    private struct SourceReview {
        let duration: TimeInterval
        let analysis: AIClipAnalysis
        let overview: String
    }

    private func performSourceRoughCut(
        request: String,
        requestID: UUID,
        context: AIEditorAgentContext,
        transcriptProvider: @MainActor (MediaAsset) async throws -> MediaTranscript,
        apiKey: String,
        applyProposal: @escaping @MainActor (AIEditProposal) -> Bool,
        announceResult: Bool = true
    ) async throws {
        guard !context.sourceMedia.isEmpty else { throw AIPlanningError.unsupportedMedia }
        let conversationContext = chatMessages.dropLast().suffix(6).map {
            "\($0.role == .user ? "User" : "Assistant"): \(String($0.text.prefix(450)))"
        }.joined(separator: "\n")
        var sourcePlans: [SourcePlan] = []
        for (index, media) in context.sourceMedia.enumerated() {
            progressMessage = "Reading source \(index + 1) of \(context.sourceMedia.count)…"
            sourcePlans.append(try await analyzeWholeSource(
                media, request: request, requestID: requestID,
                conversationContext: conversationContext,
                transcriptProvider: transcriptProvider, apiKey: apiKey
            ))
        }
        try Task.checkCancellation()
        guard activeRequestID == requestID else { throw CancellationError() }

        let needsNewMontage = sourcePlans.contains { plan in
            AISourceCutMapper.coveredSourceDuration(
                mediaID: plan.media.id, clips: context.timeline.clips
            ) < plan.duration * 0.98
        }
        var replacement: TimelineProjectState?
        var timelineCuts: [AIEditPlan.Cut] = []
        if needsNewMontage {
            var newTimeline = TimelineProjectState()
            var cursor = 0.0
            for plan in sourcePlans {
                let clip = TimelineClip(mediaID: plan.media.id, name: plan.media.name,
                    icon: plan.media.icon, track: .video, startTime: cursor,
                    sourceStartTime: 0, duration: plan.duration,
                    maximumDuration: plan.duration)
                newTimeline.clips.append(clip)
                timelineCuts.append(contentsOf: plan.cuts.map { cut in
                    AIEditPlan.Cut(start: cursor + cut.start, end: cursor + cut.end,
                        reason: cut.reason, confidence: cut.confidence)
                })
                cursor += plan.duration
            }
            newTimeline.selectedClipID = newTimeline.clips.first?.id
            replacement = newTimeline
        } else {
            for plan in sourcePlans {
                timelineCuts.append(contentsOf: AISourceCutMapper.timelineCuts(
                    plan.cuts, mediaID: plan.media.id, clips: context.timeline.clips
                ))
            }
        }
        let selectedIDs = Set(sourcePlans.map { $0.media.id })
        guard let representative = context.timeline.clips.first(where: {
            $0.track == .video && selectedIDs.contains($0.mediaID)
        }) else { throw AIPlanningError.unsupportedMedia }
        let validated = AIEditPlan(
            summary: "Full-source review of \(sourcePlans.count) video\(sourcePlans.count == 1 ? "" : "s").",
            confidence: 0.75,
            cuts: timelineCuts.sorted { $0.start < $1.start }
        )
        proposal = AIEditProposal(projectID: context.projectID, plan: validated,
            analyzedClip: representative, sourceMediaIDs: selectedIDs,
            replacementTimeline: replacement, timeline: context.timeline,
            graphics: context.graphics)
        appliedProposalID = nil
        guard let proposal, !validated.cuts.isEmpty else {
            if announceResult {
                chatMessages.append(AIChatMessage(role: .assistant,
                    text: "I reviewed the full source media but found no safe cuts. The timeline was not changed."))
            }
            return
        }
        phase = .applying
        let applied = applyProposal(proposal)
        if applied { markProposalApplied(proposal) }
        if announceResult {
            let narrativeSeconds = sourcePlans.reduce(0) { $0 + $1.narrativeRemovedDuration }
            let narrativeCount = sourcePlans.reduce(0) { $0 + $1.narrativeCutCount }
            let wordCount = sourcePlans.reduce(0) { $0 + $1.recognizedWordCount }
            let estimatedDuration = sourcePlans.reduce(0) { $0 + $1.duration }
                - validated.cuts.reduce(0) { $0 + $1.duration }
            chatMessages.append(AIChatMessage(role: .assistant, text: applied
                ? "Reviewed \(wordCount) timed words across the full source. Applied \(validated.cuts.count) cuts, including \(narrativeCount) whole-take/repetition cuts (\(Int(narrativeSeconds))s). Estimated new duration: \(Int(estimatedDuration / 60)):\(String(format: "%02d", Int(estimatedDuration) % 60)). \(needsNewMontage ? "The previous project was checkpointed before creating this montage." : "The existing timeline was updated.") One Undo restores it."
                : "The project changed before the cuts could be applied. Nothing was changed; review or analyze again."))
        }
    }

    private func analyzeWholeSource(
        _ media: MediaAsset,
        request: String,
        requestID: UUID,
        conversationContext: String,
        transcriptProvider: @MainActor (MediaAsset) async throws -> MediaTranscript,
        apiKey: String
    ) async throws -> SourcePlan {
        let review = try await reviewFullSource(media, request: request,
            requestID: requestID, transcriptProvider: transcriptProvider, apiKey: apiKey)
        let duration = review.duration
        let analysis = review.analysis
        let overview = review.overview
        let sourceClip = TimelineClip(mediaID: media.id, name: media.name,
            icon: media.icon, track: .video, startTime: 0,
            sourceStartTime: 0, duration: duration, maximumDuration: duration)
        phase = .planning
        progressMessage = "Comparing all spoken takes in \(media.name)…"
        let draftNarrative = try await agentClient.planNarrativeCuts(
            request: request, analysis: analysis, overview: overview, apiKey: apiKey
        )
        try Task.checkCancellation()
        guard activeRequestID == requestID else { throw CancellationError() }
        progressMessage = "Checking the whole-source edit for lost meaning…"
        let reviewedNarrative: AIEditPlan
        if draftNarrative.cuts.isEmpty {
            reviewedNarrative = draftNarrative
        } else {
            reviewedNarrative = try await agentClient.reviewNarrativeCuts(
                request: request, analysis: analysis, draft: draftNarrative, apiKey: apiKey
            )
        }
        let narrativeCuts = AINarrativeCutValidator.validated(
            reviewedNarrative, analysis: analysis
        ).filter { reviewed in
            draftNarrative.cuts.contains {
                AINarrativeCutValidator.isSupportedReview(reviewed, of: $0)
            }
        }
        let windows = AIEditWindows.ranges(start: 0, duration: duration)
        var suggestions: [AIEditPlan.Cut] = []
        for (index, window) in windows.enumerated() {
            try Task.checkCancellation()
            guard activeRequestID == requestID else { throw CancellationError() }
            progressMessage = "\(media.name): reviewing \(index + 1) of \(windows.count)…"
            let part = try await agentClient.planWindow(
                request: request, conversationContext: conversationContext,
                sourceOverview: overview, analysis: analysis,
                start: window.start, end: window.end, apiKey: apiKey
            )
            suggestions.append(contentsOf: part.cuts.filter { candidate in
                candidate.start >= window.start && candidate.end <= window.end
                    && !narrativeCuts.contains(where: { narrative in
                        candidate.start < narrative.end && candidate.end > narrative.start
                    })
            })
        }
        let sourcePlan = AIEditPlan(summary: "Full-source review",
            confidence: 0.75, cuts: narrativeCuts + suggestions)
        let checkedCuts = AIEditPlanValidator.validated(sourcePlan,
            for: sourceClip, analysis: analysis).cuts
        var finalCuts: [AIEditPlan.Cut] = []
        var removed = 0.0
        for cut in checkedCuts {
            guard removed + cut.duration <= duration * 0.78 else { continue }
            finalCuts.append(cut)
            removed += cut.duration
        }
        let actualNarrative = finalCuts.filter { cut in
            narrativeCuts.contains { narrative in
                abs(cut.start - narrative.start) < TimelineTime.frameDuration
                    && abs(cut.end - narrative.end) < TimelineTime.frameDuration
            }
        }
        return SourcePlan(media: media, duration: duration,
            cuts: finalCuts,
            narrativeCutCount: actualNarrative.count,
            narrativeRemovedDuration: actualNarrative.reduce(0) { $0 + $1.duration },
            recognizedWordCount: analysis.transcript.count)
    }

    private func reviewFullSource(
        _ media: MediaAsset,
        request: String,
        requestID: UUID,
        transcriptProvider: @MainActor (MediaAsset) async throws -> MediaTranscript,
        apiKey: String
    ) async throws -> SourceReview {
        let duration = await media.timelineDuration()
        guard duration.isFinite, duration >= TimelineTime.frameDuration else {
            throw AIPlanningError.rejectedRequest("Could not read the full original file \(media.name).")
        }
        let sourceClip = TimelineClip(mediaID: media.id, name: media.name,
            icon: media.icon, track: .video, startTime: 0,
            sourceStartTime: 0, duration: duration, maximumDuration: duration)
        phase = .transcribing
        let transcript = try await transcriptProvider(media)
        let minimumWords = max(12, Int(duration / 12))
        guard transcript.words.count >= minimumWords else {
            throw AIPlanningError.rejectedRequest(
                "Speech recognition covered only \(transcript.words.count) timed words in \(media.name). "
                + "A content-aware cut would be unreliable, so the timeline was not changed."
            )
        }
        if duration > 120,
           (transcript.words.map(\.endTime).max() ?? 0) < duration * 0.8 {
            throw AIPlanningError.rejectedRequest(
                "Timed speech stops before the last fifth of \(media.name). "
                + "The full-source transcript may be incomplete; no cuts were applied."
            )
        }
        try Task.checkCancellation()
        guard activeRequestID == requestID else { throw CancellationError() }
        phase = .analyzingLocally
        progressMessage = "Scanning full video and audio of \(media.name)…"
        let analysis = try await AIClipAnalyzer.analyze(url: media.url,
            clip: sourceClip, transcript: transcript, maximumFrames: 120)
        try Task.checkCancellation()
        guard activeRequestID == requestID else { throw CancellationError() }
        phase = .planning
        progressMessage = "Understanding the full source \(media.name)…"
        let overview = try await agentClient.reviewWholeSource(
            request: request, analysis: analysis, apiKey: apiKey
        )
        try Task.checkCancellation()
        guard activeRequestID == requestID else { throw CancellationError() }
        return SourceReview(duration: duration, analysis: analysis, overview: overview)
    }

    private func executeAgentTool(
        _ call: DeepSeekAgentToolCall,
        userRequest: String,
        requestID: UUID,
        apiKey: String,
        context: AIEditorAgentContext,
        analysisAvailableBeforeTurn: Bool,
        proposalAvailableBeforeTurn: Bool,
        transcriptProvider: @MainActor (MediaAsset) async throws -> MediaTranscript,
        applyProposal: @escaping @MainActor (AIEditProposal) -> Bool
    ) async throws -> AgentToolResult {
        switch call.function.name {
        case "inspect_editor_context":
            return AgentToolResult(content: try contextJSON(context), frames: [])

        case "inspect_source_media":
            guard !context.sourceMedia.isEmpty else {
                return AgentToolResult(content: #"{"ok":false,"error":"No original video source is available for this timeline selection."}"#, frames: [])
            }
            var reviews: [[String: Any]] = []
            for (index, media) in context.sourceMedia.enumerated() {
                progressMessage = "Reading source \(index + 1) of \(context.sourceMedia.count)…"
                let review = try await reviewFullSource(media, request: userRequest,
                    requestID: requestID, transcriptProvider: transcriptProvider, apiKey: apiKey)
                reviews.append([
                    "media_id": media.id.uuidString,
                    "name": media.name,
                    "full_duration_seconds": review.duration,
                    "editorial_overview": review.overview,
                    "timed_speech_segments": review.analysis.transcript.count,
                    "quiet_intervals": review.analysis.silenceRanges.count,
                    "sampled_frames": review.analysis.frames.count
                ])
            }
            return AgentToolResult(content: try jsonString([
                "ok": true, "sources": reviews, "timeline_changed": false
            ]), frames: [])

        case "rough_cut_sources":
            guard AIEditAuthorization.permitsSourceRoughCut(userRequest) else {
                return AgentToolResult(content: #"{"ok":false,"error":"The user did not explicitly ask to execute cuts. No edit was made."}"#, frames: [])
            }
            guard !context.sourceMedia.isEmpty else {
                return AgentToolResult(content: #"{"ok":false,"error":"No original video source is available for this timeline selection."}"#, frames: [])
            }
            try await performSourceRoughCut(request: userRequest, requestID: requestID,
                context: context, transcriptProvider: transcriptProvider, apiKey: apiKey,
                applyProposal: applyProposal, announceResult: false)
            return AgentToolResult(content: try jsonString([
                "ok": appliedProposalID == proposal?.id && proposal != nil,
                "applied_cut_count": appliedProposalID == proposal?.id ? (proposal?.plan.cuts.count ?? 0) : 0,
                "new_montage": proposal?.replacementTimeline != nil,
                "undo_available": appliedProposalID == proposal?.id
            ]), frames: [])

        case "analyze_selected_clip":
            guard context.selectedClipCount == 1,
                  let clip = context.clip,
                  let mediaURL = context.mediaURL,
                  let media = context.sourceMedia.first(where: { $0.id == clip.mediaID }) else {
                return AgentToolResult(
                    content: #"{"ok":false,"error":"Select one video clip for AI analysis."}"#,
                    frames: []
                )
            }
            phase = .transcribing
            let transcript = try? await transcriptProvider(media)
            try Task.checkCancellation()
            phase = .analyzingLocally
            let analysis = try await AIClipAnalyzer.analyze(
                url: mediaURL,
                clip: clip,
                transcript: transcript
            )
            try Task.checkCancellation()
            latestAnalysis = analysis
            latestAgentContext = context
            return AgentToolResult(
                content: try analysisJSON(analysis),
                frames: analysis.frames
            )

        case "inspect_selected_clip_range":
            guard analysisAvailableBeforeTurn,
                  let analysis = latestAnalysis,
                  let analyzedContext = latestAgentContext,
                  analyzedContext.projectID == context.projectID,
                  analyzedContext.clip?.id == context.clip?.id,
                  analyzedContext.timeline.clips == context.timeline.clips,
                  let clip = context.clip,
                  let mediaURL = context.mediaURL else {
                return AgentToolResult(
                    content: #"{"ok":false,"error":"Analyze the selected clip first."}"#,
                    frames: []
                )
            }
            guard let data = call.function.arguments.data(using: .utf8),
                  let range = try? JSONDecoder().decode(AIRangeRequest.self, from: data),
                  range.start.isFinite, range.end.isFinite,
                  range.start >= clip.startTime,
                  range.end <= clip.startTime + clip.duration,
                  range.end > range.start,
                  range.end - range.start <= 30 else {
                return AgentToolResult(
                    content: #"{"ok":false,"error":"Choose a range inside the selected clip, no longer than 30 seconds."}"#,
                    frames: []
                )
            }
            phase = .analyzingLocally
            let frames = try await AIClipAnalyzer.reviewFrames(
                url: mediaURL,
                clip: clip,
                timelineStart: range.start,
                timelineEnd: range.end
            )
            let nearbyWords = analysis.transcript.filter {
                $0.timelineEnd >= range.start - 1
                    && $0.timelineStart <= range.end + 1
            }.map { word in
                ["start": word.timelineStart, "end": word.timelineEnd, "text": word.text] as [String: Any]
            }
            return AgentToolResult(
                content: try jsonString([
                    "ok": true,
                    "range_start": range.start,
                    "range_end": range.end,
                    "nearby_timed_words": nearbyWords,
                    "frame_count": frames.count
                ]),
                frames: frames
            )

        case "propose_cut_plan":
            guard analysisAvailableBeforeTurn,
                  let analysis = latestAnalysis,
                  let analyzedContext = latestAgentContext,
                  analyzedContext.projectID == context.projectID,
                  analyzedContext.clip?.id == context.clip?.id,
                  analyzedContext.timeline.clips == context.timeline.clips,
                  let clip = context.clip else {
                return AgentToolResult(
                    content: #"{"ok":false,"error":"Analyze the selected clip before proposing cuts."}"#,
                    frames: []
                )
            }
            guard let data = call.function.arguments.data(using: .utf8),
                  let untrusted = try? JSONDecoder().decode(AIEditPlan.self, from: data) else {
                throw AIPlanningError.invalidResponse
            }
            phase = .planning
            let plan = AIEditPlanValidator.validated(
                untrusted,
                for: clip,
                analysis: analysis
            )
            guard !plan.summary.isEmpty else { throw AIPlanningError.invalidResponse }
            appliedProposalID = nil
            proposal = AIEditProposal(
                projectID: context.projectID,
                plan: plan,
                analyzedClip: clip,
                timeline: context.timeline,
                graphics: context.graphics
            )
            return AgentToolResult(
                content: try jsonString([
                    "ok": true,
                    "validated_cut_count": plan.cuts.count,
                    "removed_duration": plan.cuts.reduce(0) { $0 + $1.duration },
                    "proposal_visible_in_chat": true
                ]),
                frames: []
            )

        case "apply_latest_plan":
            guard AIEditAuthorization.permitsAutomaticApply(chatMessages.last?.text ?? "") else {
                return AgentToolResult(
                    content: #"{"ok":false,"error":"The latest user message did not clearly authorize applying cuts. Leave the proposal for manual review."}"#,
                    frames: []
                )
            }
            guard proposalAvailableBeforeTurn,
                  let proposal, proposal.id != appliedProposalID,
                  !proposal.plan.cuts.isEmpty else {
                return AgentToolResult(
                    content: #"{"ok":false,"error":"There is no unapplied cut proposal."}"#,
                    frames: []
                )
            }
            phase = .applying
            let applied = applyProposal(proposal)
            if applied { markProposalApplied(proposal) }
            return AgentToolResult(
                content: try jsonString([
                    "ok": applied,
                    "applied_cut_count": applied ? proposal.plan.cuts.count : 0,
                    "undo_available": applied
                ]),
                frames: []
            )

        default:
            return AgentToolResult(
                content: #"{"ok":false,"error":"Unknown tool."}"#,
                frames: []
            )
        }
    }

    private func contextJSON(_ context: AIEditorAgentContext) throws -> String {
        let library: [[String: Any]] = context.mediaLibrary.map { media in
            ["id": media.id.uuidString, "name": media.name,
             "kind": media.kind.rawValue, "available": media.isAvailable]
        }
        let timelineClips: [[String: Any]] = context.timeline.clips.map { clip in
            ["id": clip.id.uuidString, "media_id": clip.mediaID.uuidString,
             "name": clip.name, "track": clip.track.rawValue,
             "start": clip.startTime, "duration": clip.duration,
             "source_start": clip.sourceStartTime]
        }
        let sources: [[String: Any]] = context.sourceMedia.map { media in
            let clips = context.timeline.clips.filter {
                $0.track == .video && $0.mediaID == media.id
            }
            return [
                "id": media.id.uuidString,
                "name": media.name,
                "available": media.isAvailable,
                "timeline_fragment_count": clips.count,
                "source_seconds_visible_on_timeline": AISourceCutMapper.coveredSourceDuration(
                    mediaID: media.id, clips: context.timeline.clips
                )
            ]
        }
        var value: [String: Any] = [
            "ok": true,
            "project_id": context.projectID.uuidString,
            "playhead_time": context.timeline.playheadTime,
            "timeline_duration": context.timeline.clips.map { $0.startTime + $0.duration }.max() ?? 0,
            "clip_count": context.timeline.clips.count,
            "selected_clip_count": context.selectedClipCount,
            "media_library": library,
            "timeline_clips": timelineClips,
            "graphic_element_count": context.graphics.elements.count,
            "original_video_sources": sources,
            "available_capabilities": ["inspect_editor_context", "inspect_source_media", "rough_cut_sources"]
        ]
        if let clip = context.clip {
            value["selected_clip"] = [
                "id": clip.id.uuidString,
                "name": clip.name,
                "track": clip.track.rawValue,
                "start": clip.startTime,
                "duration": clip.duration,
                "end": clip.startTime + clip.duration
            ]
        }
        return try jsonString(value)
    }

    private func analysisJSON(_ analysis: AIClipAnalysis) throws -> String {
        let transcript: [[String: Any]] = analysis.transcript.map {
            ["start": $0.timelineStart, "end": $0.timelineEnd, "text": $0.text]
        }
        let silences: [[String: Any]] = analysis.silenceRanges.map {
            ["start": $0.start, "end": $0.end]
        }
        return try jsonString([
            "ok": true,
            "clip_start": analysis.clipStart,
            "clip_end": analysis.clipEnd,
            "transcript_locale": analysis.transcriptLocale,
            "timed_words_or_phrases": transcript,
            "detected_quiet_ranges": silences,
            "representative_frame_count": analysis.frames.count
        ])
    }

    private func jsonString(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value)
        guard let string = String(data: data, encoding: .utf8) else {
            throw AIPlanningError.invalidResponse
        }
        return string
    }
}

struct AIEditorAgentContext {
    let projectID: UUID
    let clip: TimelineClip?
    let selectedClipCount: Int
    let mediaURL: URL?
    let mediaLibrary: [MediaAsset]
    let sourceMedia: [MediaAsset]
    let timeline: TimelineProjectState
    let graphics: SketchDocument
}

private struct AgentToolResult {
    let content: String
    let frames: [AIVisualFrame]
}

private struct AIRangeRequest: Decodable {
    let start: TimeInterval
    let end: TimeInterval
}
