import AVFoundation
import Foundation
import UniformTypeIdentifiers

enum MediaKind: String, Codable {
    case image
    case video
    case audio
    case unsupported
}

/// One media file selected by the user.
///
/// The security-scoped access stays active while this object is retained by the
/// editor. Project persistence will replace this with bookmarks in a later step.
final class MediaAsset: Identifiable {
    let id: UUID
    let url: URL
    let kind: MediaKind
    let securityScopedBookmark: Data?
    let bookmarkCreationErrorDescription: String?
    let builtInSoundID: String?

    private let hasSecurityScopedAccess: Bool
    private var cachedTimelineDuration: TimeInterval?

    init(id: UUID = UUID(), url: URL) {
        self.id = id
        self.url = url
        builtInSoundID = nil
        hasSecurityScopedAccess = url.startAccessingSecurityScopedResource()
        do {
            securityScopedBookmark = try url.bookmarkData(
                options: [
                    .withSecurityScope,
                    .securityScopeAllowOnlyReadAccess
                ],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            bookmarkCreationErrorDescription = nil
        } catch {
            securityScopedBookmark = nil
            bookmarkCreationErrorDescription = error.localizedDescription
        }
        kind = Self.detectKind(for: url)
    }

    init(
        id: UUID,
        url: URL,
        kind: MediaKind,
        securityScopedBookmark: Data?,
        builtInSoundID: String? = nil
    ) {
        self.id = id
        self.url = url
        self.kind = kind
        self.securityScopedBookmark = securityScopedBookmark
        self.builtInSoundID = builtInSoundID
        bookmarkCreationErrorDescription = nil
        hasSecurityScopedAccess = url.startAccessingSecurityScopedResource()
    }

    private static func detectKind(for url: URL) -> MediaKind {
        let resourceType = try? url.resourceValues(
            forKeys: [.contentTypeKey]
        ).contentType
        let filenameType = UTType(filenameExtension: url.pathExtension)
        let contentType = resourceType ?? filenameType

        if contentType?.conforms(to: .image) == true {
            return .image
        } else if contentType?.conforms(to: .movie) == true {
            return .video
        } else if contentType?.conforms(to: .audio) == true {
            return .audio
        } else {
            return .unsupported
        }
    }

    deinit {
        if hasSecurityScopedAccess {
            url.stopAccessingSecurityScopedResource()
        }
    }

    var name: String {
        if let builtInSoundID, let sound = SoundEffectLibrary.sound(id: builtInSoundID) { return sound.name }
        return url.lastPathComponent
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    var typeLabel: String {
        switch kind {
        case .image: "Image"
        case .video: "Video"
        case .audio: "Audio"
        case .unsupported: "Media"
        }
    }

    var icon: String {
        switch kind {
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .unsupported: "questionmark.square.dashed"
        }
    }

    func timelineDuration() async -> TimeInterval {
        if let cachedTimelineDuration {
            return cachedTimelineDuration
        }

        if kind == .image {
            cachedTimelineDuration = 5
            return 5
        }

        guard kind == .video || kind == .audio else {
            return 0
        }

        do {
            let asset = AVURLAsset(url: url)
            let time = try await asset.load(.duration)
            let seconds = time.seconds
            let duration = seconds.isFinite && seconds > 0 ? seconds : 0
            cachedTimelineDuration = duration
            return duration
        } catch {
            return 0
        }
    }
}
