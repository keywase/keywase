import Foundation

struct TranscriptWord: Identifiable, Equatable, Sendable {
    let id: UUID
    let startTime: TimeInterval
    let endTime: TimeInterval
    let text: String

    nonisolated init(
        id: UUID = UUID(),
        startTime: TimeInterval,
        endTime: TimeInterval,
        text: String
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

struct TranscriptSegment: Identifiable, Equatable, Sendable {
    let id: UUID
    let startTime: TimeInterval
    let endTime: TimeInterval
    let text: String

    nonisolated init(
        id: UUID = UUID(),
        startTime: TimeInterval,
        endTime: TimeInterval,
        text: String
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

struct MediaTranscript: Equatable, Sendable {
    let mediaID: UUID
    let localeIdentifier: String
    let segments: [TranscriptSegment]
    let words: [TranscriptWord]
    let createdAt: Date

    var fullText: String {
        segments.map(\.text).joined(separator: " ")
    }
}

enum TranscriptLanguage: String, CaseIterable, Identifiable {
    case automatic
    case arabic
    case english

    var id: Self { self }

    var title: String {
        switch self {
        case .automatic: "Auto Detect"
        case .arabic: "Arabic"
        case .english: "English"
        }
    }

    var locale: Locale {
        switch self {
        case .automatic: Locale(identifier: "und")
        case .arabic: Locale(identifier: "ar")
        case .english: Locale(identifier: "en")
        }
    }
}

extension String {
    var containsArabicText: Bool {
        unicodeScalars.contains { scalar in
            (0x0600...0x06FF).contains(Int(scalar.value))
                || (0x0750...0x077F).contains(Int(scalar.value))
                || (0x08A0...0x08FF).contains(Int(scalar.value))
        }
    }
}
