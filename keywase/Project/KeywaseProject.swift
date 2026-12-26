import Foundation

/// Versioned data for one Keywase edit. It deliberately contains no SwiftUI
/// state, so the interface can be redesigned without migrating editing logic.
struct KeywaseProject: Codable, Equatable {
    static let currentSchemaVersion = 6

    var schemaVersion = currentSchemaVersion
    let id: UUID
    var name: String
    let createdAt: Date
    var modifiedAt: Date
    var settings: ProjectSettings
    var media: [ProjectMediaReference]
    var timeline: TimelineProjectState
    // Kept only as a schema-v1 migration source.
    var sketchStroke: SketchStroke? = nil
    // Optional so schema-v1 projects continue to decode without custom logic.
    var sketchDocument: SketchDocument? = nil
}

nonisolated struct ProjectSettings: Codable, Equatable, Sendable {
    var framesPerSecond = TimelineTime.framesPerSecond
    var canvasWidth = 3_840
    var canvasHeight = 2_160
}

/// A persistent media identity plus the permission macOS needs after relaunch.
/// `originalURL` remains as recovery information if the bookmark becomes stale.
struct ProjectMediaReference: Codable, Equatable, Identifiable {
    let id: UUID
    let originalURL: URL
    let kind: MediaKind
    let securityScopedBookmark: Data?
    var builtInSoundID: String? = nil

    init(asset: MediaAsset) {
        id = asset.id
        originalURL = asset.url
        kind = asset.kind
        securityScopedBookmark = asset.securityScopedBookmark
        builtInSoundID = asset.builtInSoundID
    }

    func resolve() -> MediaAsset {
        if let builtInSoundID, let soundURL = SoundEffectLibrary.sound(id: builtInSoundID)?.url {
            return MediaAsset(id: id, url: soundURL, kind: .audio, securityScopedBookmark: nil, builtInSoundID: builtInSoundID)
        }
        var resolvedURL = originalURL

        if let securityScopedBookmark {
            var isStale = false
            if let bookmarkedURL = try? URL(
                resolvingBookmarkData: securityScopedBookmark,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                resolvedURL = bookmarkedURL
            }
        }

        return MediaAsset(
            id: id,
            url: resolvedURL,
            kind: kind,
            securityScopedBookmark: securityScopedBookmark, builtInSoundID: builtInSoundID
        )
    }
}

enum ProjectPersistence {
    private static let directoryName = "Projects"
    private static let autosaveFilename = "CurrentProject.keywase-autosave"
    private(set) static var recoveryNotice: String?
    private static var blocksAutosave = false

    static func loadAutosave() -> KeywaseProject? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        guard FileManager.default.fileExists(atPath: autosaveURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: autosaveURL)
            let project = try decoder.decode(KeywaseProject.self, from: data)
            try ProjectFileStore.validate(project)
            return project
        } catch {
            let recovery = autosaveURL.deletingLastPathComponent()
                .appendingPathComponent("Unreadable-\(UUID()).keywase")
            do {
                try FileManager.default.copyItem(at: autosaveURL, to: recovery)
                recoveryNotice = "The previous autosave could not be opened. Its original file was preserved at \(recovery.path)."
            } catch {
                blocksAutosave = true
                recoveryNotice = "The previous autosave could not be opened or backed up. Autosave is paused to protect it. Use Save As for this project."
            }
            return nil
        }
    }

    static func saveAutosave(_ project: KeywaseProject) throws {
        guard !blocksAutosave else { throw CocoaError(.fileWriteNoPermission) }
        try ProjectFileStore.validate(project)
        let directoryURL = autosaveURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(project)
        try data.write(to: autosaveURL, options: .atomic)
    }

    private static var autosaveURL: URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory

        return applicationSupport
            .appendingPathComponent("Keywase", isDirectory: true)
            .appendingPathComponent(directoryName, isDirectory: true)
            .appendingPathComponent(autosaveFilename)
    }
}
