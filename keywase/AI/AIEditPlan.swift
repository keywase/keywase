import Foundation

/// Provider-neutral edit proposal. AI providers can suggest edits, but only
/// Keywase validates and executes them through its deterministic edit engine.
struct AIEditPlan: Codable, Equatable, Sendable {
    struct Cut: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        var start: TimeInterval
        var end: TimeInterval
        var reason: String
        var confidence: Double

        var duration: TimeInterval { max(0, end - start) }

        init(
            id: UUID = UUID(),
            start: TimeInterval,
            end: TimeInterval,
            reason: String,
            confidence: Double
        ) {
            self.id = id
            self.start = start
            self.end = end
            self.reason = reason
            self.confidence = confidence
        }

        private enum CodingKeys: String, CodingKey {
            case start, end, reason, confidence
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = UUID()
            start = try values.decode(TimeInterval.self, forKey: .start)
            end = try values.decode(TimeInterval.self, forKey: .end)
            reason = try values.decode(String.self, forKey: .reason)
            confidence = try values.decode(Double.self, forKey: .confidence)
        }
    }

    var summary: String
    var confidence: Double
    var cuts: [Cut]
}

struct AIEditProposal: Identifiable, Equatable {
    let id = UUID()
    let projectID: UUID
    let plan: AIEditPlan
    let analyzedClip: TimelineClip
    var sourceMediaIDs: Set<UUID> = []
    var replacementTimeline: TimelineProjectState? = nil
    let timeline: TimelineProjectState
    let graphics: SketchDocument
}

/// Converts edit decisions made against an entire source file into the parts
/// of that source that are actually present in the current timeline.
enum AISourceCutMapper {
    static func coveredSourceDuration(mediaID: UUID, clips: [TimelineClip]) -> TimeInterval {
        let intervals = clips.filter { $0.track == .video && $0.mediaID == mediaID }
            .map { (start: $0.sourceStartTime, end: $0.sourceStartTime + $0.duration) }
            .sorted { $0.start < $1.start }
        var covered = 0.0, end = 0.0
        for interval in intervals {
            covered += max(0, interval.end - max(interval.start, end))
            end = max(end, interval.end)
        }
        return covered
    }
    static func timelineCuts(
        _ sourceCuts: [AIEditPlan.Cut],
        mediaID: UUID,
        clips: [TimelineClip]
    ) -> [AIEditPlan.Cut] {
        clips.filter { $0.track == .video && $0.mediaID == mediaID }
            .flatMap { clip in
                sourceCuts.compactMap { cut -> AIEditPlan.Cut? in
                    let sourceStart = max(cut.start, clip.sourceStartTime)
                    let sourceEnd = min(cut.end, clip.sourceStartTime + clip.duration)
                    guard sourceEnd - sourceStart >= TimelineTime.frameDuration else { return nil }
                    return AIEditPlan.Cut(
                        start: clip.startTime + sourceStart - clip.sourceStartTime,
                        end: clip.startTime + sourceEnd - clip.sourceStartTime,
                        reason: cut.reason,
                        confidence: cut.confidence
                    )
                }
            }
            .sorted { $0.start < $1.start }
    }
}

/// A whole-source decision may remove spoken material, but only at measurable
/// word gaps. This is separate from silence trimming and never invents a cut
/// merely to reach a requested duration.
enum AINarrativeCutValidator {
    static func isSupportedReview(
        _ reviewed: AIEditPlan.Cut,
        of draft: AIEditPlan.Cut
    ) -> Bool {
        let overlap = max(0, min(reviewed.end, draft.end) - max(reviewed.start, draft.start))
        let requiredOverlap = min(1.5, min(reviewed.duration, draft.duration) * 0.5)
        // Let the safety pass tighten/expand a cut to nearby speech edges,
        // without allowing it to replace the proposal with an unrelated cut.
        return overlap >= requiredOverlap
            && abs(reviewed.start - draft.start) <= 2.0
            && abs(reviewed.end - draft.end) <= 2.0
    }

    static func validated(_ plan: AIEditPlan, analysis: AIClipAnalysis) -> [AIEditPlan.Cut] {
        guard analysis.usesWordTimings, !analysis.transcript.isEmpty else { return [] }
        let words = analysis.transcript.sorted { $0.timelineStart < $1.timelineStart }
        var boundaries: [TimeInterval] = [analysis.clipStart, analysis.clipEnd]
        if let first = words.first, first.timelineStart - analysis.clipStart >= 0.08 {
            boundaries.append(first.timelineStart - 0.08)
        }
        if let last = words.last, analysis.clipEnd - last.timelineEnd >= 0.08 {
            boundaries.append(last.timelineEnd + 0.08)
        }
        for (previous, next) in zip(words, words.dropFirst()) {
            if next.timelineStart - previous.timelineEnd >= 0.08 {
                boundaries.append((previous.timelineEnd + next.timelineStart) / 2)
            }
        }
        // Conversational Arabic often has no 80 ms gap between adjacent
        // words. Exact word edges are safe alternatives, while the checks
        // below still prevent cuts through a timed word.
        boundaries.append(contentsOf: words.flatMap { [$0.timelineStart, $0.timelineEnd] })
        boundaries = Array(Set(boundaries)).sorted()
        let candidates = plan.cuts.compactMap { cut -> AIEditPlan.Cut? in
            guard cut.start.isFinite, cut.end.isFinite,
                  cut.end - cut.start >= 2, cut.end - cut.start <= 240,
                  cut.confidence.isFinite, cut.confidence >= 0.6,
                  cut.reason.trimmingCharacters(in: .whitespacesAndNewlines).count >= 12,
                  let start = boundaries.min(by: { abs($0 - cut.start) < abs($1 - cut.start) }),
                  let end = boundaries.min(by: { abs($0 - cut.end) < abs($1 - cut.end) }),
                  abs(start - cut.start) <= 1.5, abs(end - cut.end) <= 1.5,
                  end - start >= 2 else { return nil }
            let removedWords = words.filter {
                $0.timelineStart >= start && $0.timelineEnd <= end
            }
            guard removedWords.count >= 3 else { return nil }
            return AIEditPlan.Cut(start: start, end: end,
                reason: cut.reason, confidence: cut.confidence)
        }
        let sourceClip = TimelineClip(mediaID: UUID(), name: "Source", icon: "film",
            track: .video, startTime: analysis.clipStart, sourceStartTime: 0,
            duration: analysis.clipEnd - analysis.clipStart,
            maximumDuration: analysis.clipEnd - analysis.clipStart)
        let checked = AIEditPlanValidator.validated(
            AIEditPlan(summary: plan.summary, confidence: plan.confidence, cuts: candidates),
            for: sourceClip, analysis: analysis
        ).cuts
        let maximumRemoved = (analysis.clipEnd - analysis.clipStart) * 0.70
        var accepted: [AIEditPlan.Cut] = []
        var removed = 0.0
        for cut in checked {
            guard removed + cut.duration <= maximumRemoved else { continue }
            accepted.append(cut)
            removed += cut.duration
        }
        return accepted
    }
}

enum AIEditWindows {
    struct Window: Equatable, Sendable {
        let start: TimeInterval
        let end: TimeInterval
        var duration: TimeInterval { end - start }
    }

    static func ranges(start: TimeInterval, duration: TimeInterval,
                       length: TimeInterval = 90) -> [Window] {
        guard start.isFinite, duration.isFinite, length.isFinite,
              duration > 0, length > 0 else { return [] }
        return (0..<Int(ceil(duration / length))).map { index in
            let windowStart = start + Double(index) * length
            return Window(start: windowStart,
                          end: min(start + duration, windowStart + length))
        }
    }
}

enum AIEditPlanValidator {
    /// Treat model output as untrusted input. Suggestions are aligned to the
    /// project frame grid, clamped to the analyzed clip, and cannot erase the
    /// entire clip in one approval.
    static func validated(
        _ plan: AIEditPlan,
        for clip: TimelineClip,
        analysis: AIClipAnalysis? = nil
    ) -> AIEditPlan {
        let clipStart = TimelineTime.aligned(clip.startTime)
        let clipEnd = TimelineTime.alignedDown(clip.startTime + clip.duration)
        let minimumKeptDuration = TimelineTime.frameDuration

        var cuts = plan.cuts.compactMap { suggestion -> AIEditPlan.Cut? in
            guard suggestion.start.isFinite,
                  suggestion.end.isFinite,
                  suggestion.confidence.isFinite else { return nil }

            let start = max(clipStart, analysis?.usesWordTimings == true
                ? TimelineTime.alignedDown(suggestion.start)
                : TimelineTime.aligned(suggestion.start))
            let end = min(clipEnd, analysis?.usesWordTimings == true
                ? ceil(suggestion.end * Double(TimelineTime.framesPerSecond))
                    / Double(TimelineTime.framesPerSecond)
                : TimelineTime.alignedDown(suggestion.end))
            guard end - start + 0.000_001 >= TimelineTime.frameDuration else { return nil }
            guard !suggestion.reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            if let analysis, analysis.usesWordTimings {
                let tolerance = TimelineTime.frameDuration / 2
                let crossesWord = analysis.transcript.contains { word in
                    (start > word.timelineStart + tolerance && start < word.timelineEnd - tolerance)
                        || (end > word.timelineStart + tolerance && end < word.timelineEnd - tolerance)
                }
                guard !crossesWord else { return nil }
            }

            return AIEditPlan.Cut(
                start: start,
                end: end,
                reason: suggestion.reason,
                confidence: min(1, max(0, suggestion.confidence))
            )
        }
        .sorted { first, second in
            first.start == second.start ? first.end < second.end : first.start < second.start
        }

        var nonOverlapping: [AIEditPlan.Cut] = []
        for cut in cuts {
            if let previous = nonOverlapping.last, cut.start < previous.end {
                continue
            }
            nonOverlapping.append(cut)
        }
        cuts = nonOverlapping

        let removed = cuts.reduce(0) { $0 + $1.duration }
        if clip.duration - removed < minimumKeptDuration {
            cuts = []
        }

        return AIEditPlan(
            summary: plan.summary.trimmingCharacters(in: .whitespacesAndNewlines),
            confidence: min(1, max(0, plan.confidence.isFinite ? plan.confidence : 0)),
            cuts: cuts
        )
    }
}

/// The final local permission gate for AI timeline mutations. This does not
/// choose edits; it only checks that the latest human message asks for action.
enum AIEditAuthorization {
    static func permitsAutomaticApply(_ message: String) -> Bool {
        let normalized = message
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return false }
        if normalized.contains("؟") || normalized.contains("?") { return false }
        let explicitNegations = [
            "لا تقص", "لا تحذف", "لا تنفذ", "لا تطبق", "ما تقص",
            "ماتقص", "ما ابيك تقص", "ما ابي تقص", "ما اريدك تقص",
            "don't cut", "do not cut",
            "don't delete", "do not delete", "don't apply", "do not apply"
        ]
        if explicitNegations.contains(where: normalized.contains) { return false }

        let discussionPrefixes = [
            "ليش", "لماذا", "هل", "شنو", "كيف", "متى", "وين", "ممكن", "ما رايك",
            "why", "what", "how", "when", "where", "do you think"
        ]
        if discussionPrefixes.contains(where: { normalized.hasPrefix($0) }) {
            return false
        }
        let executionWords: Set<String> = [
            "قص", "اقص", "تقص", "قصلي", "قصه", "قصها", "قصهم",
            "احذف", "احذفه", "احذفها", "احذفهم", "يحذف", "حذف",
            "شيل", "شيلها", "امسح", "نفذ", "نفذها", "طبق", "طبقها",
            "اعتمد", "موافق", "ابدا", "ابدأ",
            "cut", "trim", "remove", "delete", "apply", "execute"
        ]
        let words = normalized.split { !$0.isLetter && !$0.isNumber }
        return words.contains { word in
            let token = String(word)
            if executionWords.contains(token) { return true }
            // Arabic attaches و / ف to the following imperative verb.
            if (token.hasPrefix("و") || token.hasPrefix("ف")), token.count > 2 {
                return executionWords.contains(String(token.dropFirst()))
            }
            return false
        }
    }

    static func isApprovalOfExistingProposal(_ message: String) -> Bool {
        let normalized = message
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let approvals = [
            "نفذ", "نفذها", "نفذ القصات", "طبق", "طبقها", "طبق المقترح",
            "اعتمد", "موافق", "ابدأ", "قصهم", "احذفهم",
            "apply", "apply it", "apply the plan", "execute", "do it", "go ahead"
        ]
        return approvals.contains(normalized)
    }

    static func permitsSourceRoughCut(_ message: String) -> Bool {
        guard permitsAutomaticApply(message) else { return false }
        let normalized = message.folding(
            options: [.caseInsensitive, .diacriticInsensitive], locale: nil
        )
        let videoCutContext = [
            "قص", "اقص", "تقص", "cut", "trim", "rough cut",
            "سكت", "سكوت", "صمت", "تكرار", "اعاد", "أعاد",
            "امم", "آه", "فيلر", "لقط", "فيديو", "مقطع", "كليب",
            "silence", "pause", "filler", "repeat", "footage", "video", "clip"
        ]
        return videoCutContext.contains(where: normalized.contains)
    }
}

struct AITranscriptExcerpt: Codable, Sendable {
    let timelineStart: TimeInterval
    let timelineEnd: TimeInterval
    let text: String
}

struct AIVisualFrame: Sendable {
    let timelineTime: TimeInterval
    let jpegData: Data
}

struct AIClipAnalysis: Sendable {
    let clipStart: TimeInterval
    let clipEnd: TimeInterval
    let transcriptLocale: String
    let transcript: [AITranscriptExcerpt]
    let usesWordTimings: Bool
    let silenceRanges: [SilenceRange]
    let frames: [AIVisualFrame]
}

enum AIPlanningError: LocalizedError {
    case missingAPIKey
    case unsupportedMedia
    case noTranscript
    case noFrames
    case invalidResponse
    case rejectedRequest(String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "Add your DeepSeek API key before analyzing a clip."
        case .unsupportedMedia:
            "Select a video clip before asking AI to review the edit."
        case .noTranscript:
            "Keywase could not create a transcript for this clip. No media was sent."
        case .noFrames:
            "Keywase could not read visual frames from this clip. No media was sent."
        case .invalidResponse:
            "DeepSeek returned an edit plan Keywase could not validate. Nothing was changed."
        case .rejectedRequest(let message):
            message
        }
    }
}
