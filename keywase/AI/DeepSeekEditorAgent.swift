import Foundation

struct AIChatMessage: Identifiable, Equatable, Sendable {
    enum Role: Equatable, Sendable {
        case user
        case assistant
    }

    let id: UUID
    let role: Role
    let text: String

    init(id: UUID = UUID(), role: Role, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

nonisolated struct DeepSeekAgentToolCall: Codable, Sendable {
    struct Function: Codable, Sendable {
        let name: String
        let arguments: String
    }

    let id: String
    let type: String
    let function: Function
}

nonisolated struct DeepSeekAgentMessage: Sendable {
    let role: String
    let content: String?
    let reasoningContent: String?
    let toolCallID: String?
    let toolCalls: [DeepSeekAgentToolCall]
    let frames: [AIVisualFrame]

    init(
        role: String,
        content: String? = nil,
        reasoningContent: String? = nil,
        toolCallID: String? = nil,
        toolCalls: [DeepSeekAgentToolCall] = [],
        frames: [AIVisualFrame] = []
    ) {
        self.role = role
        self.content = content
        self.reasoningContent = reasoningContent
        self.toolCallID = toolCallID
        self.toolCalls = toolCalls
        self.frames = frames
    }
}

nonisolated struct DeepSeekAgentTurn: Sendable {
    let text: String?
    let reasoningContent: String?
    let toolCalls: [DeepSeekAgentToolCall]
}

nonisolated struct DeepSeekEditorAgentClient: Sendable {
    private let endpoint = URL(string: "https://api.deepseek.com/chat/completions")!
    private let transport: @Sendable (URLRequest) async throws -> (Data, URLResponse)

    init(transport: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
        try await URLSession.shared.data(for: $0)
    }) {
        self.transport = transport
    }

    /// Review the whole original source before making local edit decisions.
    /// Speech timing and sound measurements are evidence, not edit commands.
    func reviewWholeSource(
        request editRequest: String,
        analysis: AIClipAnalysis,
        apiKey: String
    ) async throws -> String {
        let transcript = analysis.transcript.map {
            String(format: "%.1f %@", $0.timelineStart, $0.text)
        }.joined(separator: " ")
        var parts: [[String: Any]] = [["type": "text", "text": """
            Editorial request: \(editRequest)
            FULL ORIGINAL SOURCE duration: \(String(format: "%.1f", analysis.clipEnd - analysis.clipStart)) seconds.
            Timed transcript (supporting evidence, not automatic cut decisions):
            \(transcript.isEmpty ? "UNAVAILABLE" : transcript)
            Detected quiet intervals: \(analysis.silenceRanges.count).
            Review the entire narrative and visual progression. Summarize topics, repeated takes,
            important pauses, and what must be preserved in at most 900 characters.
            If speech is unavailable, do not claim you heard or understood it.
            """]]
        let step = max(1, Int(ceil(Double(analysis.frames.count) / 12)))
        for index in stride(from: 0, to: analysis.frames.count, by: step).prefix(12) {
            let frame = analysis.frames[index]
            parts.append(["type": "text", "text": String(format: "Source frame %.1f s", frame.timelineTime)])
            parts.append(["type": "image_url", "image_url": [
                "url": "data:image/jpeg;base64,\(frame.jpegData.base64EncodedString())",
                "detail": "low"
            ]])
        }
        let payload: [String: Any] = [
            "model": "deepseek-flash",
            "thinking": ["type": "disabled"],
            "max_tokens": 900,
            "messages": [
                ["role": "system", "content": "You are a careful video editor. Review the full source evidence before proposing any cuts. Respond with a concise editorial brief, not edit timestamps."],
                ["role": "user", "content": parts]
            ]
        ]
        let data = try await send(payload: payload, apiKey: apiKey)
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard let text = envelope.choices.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { throw AIPlanningError.invalidResponse }
        return String(text.prefix(1_800))
    }

    /// First decide which complete spoken attempts belong in the finished
    /// story. Unlike the 90-second polish pass, this sees the whole source so
    /// a later, better take can replace an earlier attempt.
    func planNarrativeCuts(
        request editRequest: String,
        analysis: AIClipAnalysis,
        overview: String,
        apiKey: String
    ) async throws -> AIEditPlan {
        var parts: [[String: Any]] = [["type": "text", "text": """
            Editorial request: \(editRequest)
            Source duration: \(String(format: "%.2f", analysis.clipEnd)) seconds.
            Whole-source overview: \(overview)
            FULL timed spoken content (original-source seconds):
            \(utteranceEvidence(analysis))

            Decide which COMPLETE spoken attempts to remove. Compare early and later takes
            across the ENTIRE recording; keep the clearer, more complete explanation.
            Look for false starts, restated sentences, abandoned takes, setup chatter,
            and passages that add no new information. A justified removal can be tens
            of seconds; do not limit yourself to short silences. Preserve distinct
            ideas, examples, important reactions, and a coherent story.
            Work through the transcript from beginning to end and check every section
            for repeated explanations; do not return only the single most obvious cut.
            When the request names fillers or verbal stumbles, include those only when
            the transcript clearly identifies them and the neighboring words remain intact.
            The transcript lines are separated at measurable speech gaps. Prefer
            their start/end timestamps for complete-take boundaries.
            Do not force any target duration. Do not invent words, speech quality,
            or visual events absent from this evidence. Return only well-supported
            ranges, with a specific reason naming what is repeated or abandoned.
            """]]
        let step = max(1, Int(ceil(Double(analysis.frames.count) / 12)))
        for index in stride(from: 0, to: analysis.frames.count, by: step).prefix(12) {
            let frame = analysis.frames[index]
            parts.append(["type": "text", "text": String(format: "Visual sample %.1f s", frame.timelineTime)])
            parts.append(["type": "image_url", "image_url": [
                "url": "data:image/jpeg;base64,\(frame.jpegData.base64EncodedString())",
                "detail": "low"
            ]])
        }
        return try await requestEditPlan(
            system: """
                You are selecting the best spoken takes for a coherent rough cut,
                not merely trimming pauses. Return ONLY JSON: summary (string),
                confidence (0-1), cuts (array of {start,end,reason,confidence}).
                Times are absolute source seconds. Propose complete removable
                passages, including spoken material, when a better version exists
                elsewhere. Keep one best version of each idea. Each reason must
                identify the competing or abandoned content. Do not cut a unique
                useful point or pretend to hear tone from a transcript. Empty cuts
                are valid if evidence is insufficient.
                """,
            userParts: parts, apiKey: apiKey, maxTokens: 8_000
        )
    }

    /// An independent second pass catches plans that remove unique meaning.
    func reviewNarrativeCuts(
        request editRequest: String,
        analysis: AIClipAnalysis,
        draft: AIEditPlan,
        apiKey: String
    ) async throws -> AIEditPlan {
        let draftData = try JSONEncoder().encode(draft)
        let draftJSON = String(decoding: draftData, as: UTF8.self)
        return try await requestEditPlan(
            system: """
                Act as a second editor checking a proposed rough cut. Return ONLY
                JSON with summary, confidence, cuts [{start,end,reason,confidence}].
                Reject ranges that remove unique information, a better take, or
                are not supported by the timed speech. You may adjust boundaries
                to nearby full utterance edges. Keep the confirmed cuts only;
                do not add speculative deletions or force a target duration.
                Times are absolute original-source seconds.
                """,
            userParts: [["type": "text", "text": """
                User request: \(editRequest)
                COMPLETE source transcript:
                \(utteranceEvidence(analysis))
                DRAFT cuts to audit:
                \(draftJSON)
                """]],
            apiKey: apiKey, maxTokens: 8_000
        )
    }

    private func utteranceEvidence(_ analysis: AIClipAnalysis) -> String {
        var lines: [String] = []
        var group: [AITranscriptExcerpt] = []
        for word in analysis.transcript {
            if let previous = group.last,
               word.timelineStart - previous.timelineEnd >= 0.16 {
                lines.append(utteranceLine(group))
                group.removeAll(keepingCapacity: true)
            }
            group.append(word)
        }
        if !group.isEmpty { lines.append(utteranceLine(group)) }
        return lines.joined(separator: "\n")
    }

    private func utteranceLine(_ words: [AITranscriptExcerpt]) -> String {
        guard let first = words.first, let last = words.last else { return "" }
        return String(format: "%.2f-%.2f ", first.timelineStart, last.timelineEnd)
            + words.map(\.text).joined(separator: " ")
    }

    private func requestEditPlan(
        system: String,
        userParts: [[String: Any]],
        apiKey: String,
        maxTokens: Int
    ) async throws -> AIEditPlan {
        let payload: [String: Any] = [
            "model": "deepseek-flash",
            "thinking": ["type": "disabled"],
            "response_format": ["type": "json_object"],
            "max_tokens": maxTokens,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": userParts]
            ]
        ]
        for _ in 0..<2 {
            let data = try await send(payload: payload, apiKey: apiKey)
            if let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
               let content = envelope.choices.first?.message.content,
               let plan = try? JSONDecoder().decode(AIEditPlan.self, from: Data(content.utf8)) {
                return plan
            }
        }
        throw AIPlanningError.rejectedRequest(
            "DeepSeek did not return a readable full-source edit plan. No cuts were applied."
        )
    }

    /// A bounded editorial pass. Long clips are planned in small, independent
    /// windows so a single response never has to describe hundreds of cuts.
    func planWindow(
        request editRequest: String,
        conversationContext: String,
        sourceOverview: String = "",
        analysis: AIClipAnalysis,
        start: TimeInterval,
        end: TimeInterval,
        apiKey: String
    ) async throws -> AIEditPlan {
        let words = analysis.transcript.filter {
            $0.timelineEnd > start - 3 && $0.timelineStart < end + 3
        }.map {
            String(format: "%.2f-%.2f %@", $0.timelineStart, $0.timelineEnd, $0.text)
        }.joined(separator: "\n")
        let quiet = analysis.silenceRanges.filter {
            $0.end > start && $0.start < end
        }.map {
            String(format: "%.2f-%.2f", max(start, $0.start), min(end, $0.end))
        }.joined(separator: ", ")
        let evidence = """
        User request: \(editRequest)
        Relevant prior conversation: \(conversationContext.isEmpty ? "none" : conversationContext)
        Whole-source editorial brief: \(sourceOverview.isEmpty ? "not available" : sourceOverview)
        Current window: \(String(format: "%.2f", start)) to \(String(format: "%.2f", end)) original-source seconds.
        Transcript language: \(analysis.transcriptLocale).
        Timed speech:\n\(words.isEmpty ? "UNAVAILABLE" : words)
        Detected quiet intervals: \(quiet.isEmpty ? "none" : quiet)
        """
        var parts: [[String: Any]] = [["type": "text", "text": evidence]]
        for frame in analysis.frames.filter({ $0.timelineTime >= start && $0.timelineTime < end }).prefix(8) {
            parts.append(["type": "text", "text": String(format: "Frame at %.2f seconds", frame.timelineTime)])
            parts.append(["type": "image_url", "image_url": [
                "url": "data:image/jpeg;base64,\(frame.jpegData.base64EncodedString())",
                "detail": "low"
            ]])
        }
        let payload: [String: Any] = [
            "model": "deepseek-flash",
            "thinking": ["type": "disabled"],
            "response_format": ["type": "json_object"],
            "max_tokens": 3_000,
            "messages": [
                ["role": "system", "content": """
                You are a conservative professional video editor. Return ONLY a JSON object with keys
                summary (string), confidence (number 0-1), cuts (array of objects with start, end,
                reason, confidence). All times are ABSOLUTE original-source seconds within the supplied window.
                Decide contextually what is an accidental repeat, filler, or unnecessarily long silence.
                Preserve meaning, natural pauses, and complete words. Never invent speech not in the transcript.
                When timed speech is UNAVAILABLE, only suggest cuts supported by detected quiet intervals;
                do not claim to identify fillers or repetitions. Do not cut the entire window. Empty cuts is valid.
                Keep every cut strictly inside the window and make reasons specific.
                """],
                ["role": "user", "content": parts]
            ]
        ]
        for _ in 0..<2 {
            let data = try await send(payload: payload, apiKey: apiKey)
            if let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
               let content = envelope.choices.first?.message.content,
               let planData = content.data(using: .utf8),
               let plan = try? JSONDecoder().decode(AIEditPlan.self, from: planData) {
                return plan
            }
        }
        throw AIPlanningError.rejectedRequest(
            "DeepSeek returned an unreadable cut plan near \(Int(start)) seconds. No edits were applied."
        )
    }

    func respond(
        messages: [DeepSeekAgentMessage],
        apiKey: String
    ) async throws -> DeepSeekAgentTurn {
        let payload: [String: Any] = [
            "model": "deepseek-flash",
            "thinking": ["type": "enabled"],
            "reasoning_effort": "high",
            "messages": [["role": "system", "content": systemPrompt]]
                + messages.map(payloadMessage),
            "tools": tools,
            "tool_choice": "auto",
            "max_tokens": 8_000
        ]

        let data = try await send(payload: payload, apiKey: apiKey)
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard let message = envelope.choices.first?.message else {
            throw AIPlanningError.invalidResponse
        }
        let text = message.content?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return DeepSeekAgentTurn(
            text: text?.isEmpty == false ? text : nil,
            reasoningContent: message.reasoningContent,
            toolCalls: message.toolCalls ?? []
        )
    }

    private func send(payload: [String: Any], apiKey: String) async throws -> Data {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else {
            throw AIPlanningError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let message: String
            switch http.statusCode {
            case 401: message = "DeepSeek rejected the API key. Check it and try again."
            case 402: message = "The DeepSeek account has no available API balance."
            case 429: message = "DeepSeek is busy or rate-limited. Wait briefly and try again."
            default:
                let detail = (try? JSONDecoder().decode(APIErrorEnvelope.self, from: data))?
                    .error.message.prefix(300) ?? "Request rejected."
                message = "DeepSeek rejected the request (HTTP \(http.statusCode)): \(detail)"
            }
            throw AIPlanningError.rejectedRequest(message)
        }

        return data
    }

    private func payloadMessage(_ message: DeepSeekAgentMessage) -> [String: Any] {
        var result: [String: Any] = ["role": message.role]
        if message.frames.isEmpty {
            result["content"] = message.content ?? ""
        } else {
            var content: [[String: Any]] = [[
                "type": "text",
                "text": message.content ?? "Representative frames from the selected clip."
            ]]
            for frame in message.frames {
                content.append([
                    "type": "text",
                    "text": "timeline_time=\(String(format: "%.3f", frame.timelineTime))"
                ])
                content.append([
                    "type": "image_url",
                    "image_url": [
                        "url": "data:image/jpeg;base64,\(frame.jpegData.base64EncodedString())",
                        "detail": "low"
                    ]
                ])
            }
            result["content"] = content
        }
        if let toolCallID = message.toolCallID {
            result["tool_call_id"] = toolCallID
        }
        if let reasoningContent = message.reasoningContent {
            result["reasoning_content"] = reasoningContent
        }
        if !message.toolCalls.isEmpty,
           let data = try? JSONEncoder().encode(message.toolCalls),
           let value = try? JSONSerialization.jsonObject(with: data) {
            result["tool_calls"] = value
        }
        return result
    }

    private var systemPrompt: String {
        """
        You are Keywase's conversational editing agent, not a command classifier.
        Speak naturally in the user's language and discuss editorial intent before or after an edit when useful.
        You control only the provided Keywase tools. Never claim that you inspected media or changed the timeline unless a tool result confirms it.

        Editorial behavior:
        - Understand meaning and surrounding context, not isolated keywords.
        - For rough cuts, preserve the speaker's intended meaning, natural pacing, breaths, reactions, and visual continuity.
        - Repeated wording can be emphasis; remove it only when it is clearly a false start or accidental repetition.
        - Filler sounds such as Arabic «أمم/آآ» or English “um/uh” may be removed only when word timing and neighboring speech permit a clean cut.
        - Silence detections are evidence, not mandatory cuts. Keep useful dramatic pauses.
        - Prefer a conservative professional edit over many cuts. It is valid to recommend no cuts.
        - Never cut through a timed word. Use timeline seconds and frame-safe boundaries.

        Available Keywase capabilities:
        1. inspect_editor_context reads the project, selected clips, and original media available to the editor. A short timeline fragment does not limit a full-source analysis.
        2. inspect_source_media reviews complete original video files without editing anything. Use it to answer analysis or planning questions, even when the timeline has only a short fragment.
        3. rough_cut_sources analyzes the complete original video files represented by the selected video clips (or all timeline videos when none are selected), then makes a recoverable, undoable rough cut. Use it only for an explicit user request to cut or remove footage. If the current timeline has only fragments, it creates a new montage from the full sources after saving the original project.
        4. Other edits, including adding lower thirds, are not available as AI tools yet. Discuss them but never claim to have applied them.
        Media analysis runs locally for timed speech, quiet ranges, and sampled frames. DeepSeek receives evidence and still images, not the raw video or audio. Do not claim to have heard the original audio, inspected every frame, or applied cuts unless a tool result confirms it. A failed capability must be reported honestly. Do not reveal hidden reasoning.
        """
    }

    private var tools: [[String: Any]] {
        [
            functionTool(
                name: "inspect_editor_context",
                description: "Read the current project, playhead, selection, timeline clips, and available full original video sources.",
                properties: [:], required: []
            ),
            functionTool(
                name: "inspect_source_media",
                description: "Read-only analysis of all in-scope complete original video sources using local speech, quiet-range, and sampled-frame evidence. Does not edit the timeline.",
                properties: [:], required: []
            ),
            functionTool(
                name: "rough_cut_sources",
                description: "For an explicit user request to execute cuts: review each full original video source, decide conservative cuts, save the prior project if replacing a fragmentary timeline, and apply the resulting undoable montage. Never call for a question or analysis-only request.",
                properties: [:], required: []
            )
        ]
    }

    private func functionTool(
        name: String,
        description: String,
        properties: [String: Any],
        required: [String]
    ) -> [String: Any] {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": [
                    "type": "object",
                    "properties": properties,
                    "required": required,
                    "additionalProperties": false
                ]
            ]
        ]
    }

    private struct Envelope: Decodable {
        let choices: [Choice]
        struct Choice: Decodable { let message: Message }
        struct Message: Decodable {
            let content: String?
            let reasoningContent: String?
            let toolCalls: [DeepSeekAgentToolCall]?
            private enum CodingKeys: String, CodingKey {
                case content
                case reasoningContent = "reasoning_content"
                case toolCalls = "tool_calls"
            }
        }
    }

    private struct APIErrorEnvelope: Decodable {
        let error: Detail
        struct Detail: Decodable { let message: String }
    }
}
