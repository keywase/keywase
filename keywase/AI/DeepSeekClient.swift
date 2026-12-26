import Foundation

nonisolated protocol AIEditPlanningClient: Sendable {
    func createPlan(command: String, analysis: AIClipAnalysis, apiKey: String) async throws -> AIEditPlan
}

nonisolated struct DeepSeekClient: AIEditPlanningClient {
    private let endpoint = URL(string: "https://api.deepseek.com/chat/completions")!

    func createPlan(command: String, analysis: AIClipAnalysis, apiKey: String) async throws -> AIEditPlan {
        let trimmedCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCommand.isEmpty else {
            throw AIPlanningError.rejectedRequest("Describe the edit you want first.")
        }

        var content: [[String: Any]] = [[
            "type": "text",
            "text": try prompt(command: trimmedCommand, analysis: analysis)
        ]]
        for (index, frame) in analysis.frames.enumerated() {
            content.append([
                "type": "text",
                "text": "FRAME_\(index + 1) timeline_time=\(seconds(frame.timelineTime))"
            ])
            content.append([
                "type": "image_url",
                "image_url": [
                    "url": "data:image/jpeg;base64,\(frame.jpegData.base64EncodedString())",
                    "detail": "low"
                ]
            ])
        }

        let payload: [String: Any] = [
            "model": "deepseek-flash",
            "thinking": ["type": "enabled", "reasoning_effort": "high"],
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": content]
            ],
            "response_format": ["type": "json_object"],
            "max_tokens": 4_000
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIPlanningError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message: String
            switch http.statusCode {
            case 401: message = "DeepSeek rejected the API key. Check it and try again."
            case 402: message = "The DeepSeek account has no available API balance."
            case 429: message = "DeepSeek is busy or rate-limited. Wait briefly and try again."
            default: message = "DeepSeek could not analyze this clip (HTTP \(http.statusCode))."
            }
            throw AIPlanningError.rejectedRequest(message)
        }

        let envelope = try JSONDecoder().decode(ChatEnvelope.self, from: data)
        guard let json = envelope.choices.first?.message.content.data(using: .utf8) else {
            throw AIPlanningError.invalidResponse
        }
        do {
            return try JSONDecoder().decode(AIEditPlan.self, from: json)
        } catch {
            throw AIPlanningError.invalidResponse
        }
    }

    private func prompt(command: String, analysis: AIClipAnalysis) throws -> String {
        let context = PromptContext(
            userRequest: command,
            clipStart: analysis.clipStart,
            clipEnd: analysis.clipEnd,
            transcriptLocale: analysis.transcriptLocale,
            transcript: analysis.transcript,
            detectedQuietRanges: analysis.silenceRanges.map {
                PromptRange(start: $0.start, end: $0.end)
            }
        )
        let data = try JSONEncoder().encode(context)
        guard let json = String(data: data, encoding: .utf8) else {
            throw AIPlanningError.invalidResponse
        }
        return """
        Analyze the transcript, timing, local quiet-range detections, and the ordered visual frames below.
        Return a conservative rough-cut proposal matching the user's request.

        CONTEXT_JSON:
        \(json)
        """
    }

    private var systemPrompt: String {
        """
        You are the planning layer of Keywase, a professional non-destructive video editor.
        You may suggest removals only. You never execute edits.
        Use timeline seconds, not source-media seconds. Never cut through a spoken word.
        Preserve meaning, breaths needed for natural pacing, and visual continuity.
        Quiet-range detections are evidence, not mandatory cuts. Be conservative when uncertain.
        Before answering, review every proposed cut against the transcript and neighboring frames;
        silently discard any cut that risks truncating speech, meaning, or visual continuity.
        Every cut needs a short concrete reason. Avoid removing the whole clip.
        Reply with JSON only using exactly this shape:
        {"summary":"...","confidence":0.0,"cuts":[{"start":0.0,"end":0.0,"reason":"...","confidence":0.0}]}
        confidence values must be between 0 and 1. If no safe cuts exist, return an empty cuts array.
        """
    }

    private func seconds(_ value: TimeInterval) -> String {
        String(format: "%.3f", value)
    }

    private struct PromptContext: Encodable {
        let userRequest: String
        let clipStart: TimeInterval
        let clipEnd: TimeInterval
        let transcriptLocale: String
        let transcript: [AITranscriptExcerpt]
        let detectedQuietRanges: [PromptRange]
    }

    private struct PromptRange: Encodable {
        let start: TimeInterval
        let end: TimeInterval
    }

    private struct ChatEnvelope: Decodable {
        let choices: [Choice]
        struct Choice: Decodable {
            let message: Message
        }
        struct Message: Decodable {
            let content: String
        }
    }
}
