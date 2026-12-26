import Foundation

/// Explicit project documents complement crash-recovery autosave. Media stays
/// linked by security-scoped bookmarks; it is never moved or copied implicitly.
enum ProjectFileStore {
    static func read(_ url: URL) throws -> KeywaseProject {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let project = try decoder.decode(KeywaseProject.self, from: Data(contentsOf: url))
        try validate(project)
        return project
    }

    static func write(_ project: KeywaseProject, to url: URL) throws {
        try validate(project)
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(project).write(to: url, options: .atomic)
    }

    /// Opening/New never discards the previous edit. A recoverable snapshot is
    /// committed before replacing the in-memory project or current autosave.
    static func checkpoint(_ project: KeywaseProject) throws -> URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Keywase/Projects/Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(project.id)-\(UUID()).keywase")
        try write(project, to: url)
        return url
    }

    static func validate(_ project: KeywaseProject) throws {
        guard project.schemaVersion <= KeywaseProject.currentSchemaVersion,
              project.settings.framesPerSecond == TimelineTime.framesPerSecond,
              (16...7680).contains(project.settings.canvasWidth), (16...7680).contains(project.settings.canvasHeight),
              project.settings.canvasWidth % 2 == 0, project.settings.canvasHeight % 2 == 0,
              Set(project.media.map(\.id)).count == project.media.count,
              Set(project.timeline.clips.map(\.id)).count == project.timeline.clips.count,
              project.timeline.playheadTime.isFinite, project.timeline.playheadTime >= 0 else { throw invalid() }
        let mediaIDs = Set(project.media.map(\.id))
        for clip in project.timeline.clips {
            guard mediaIDs.contains(clip.mediaID), clip.duration.isFinite, clip.duration > 0,
                  clip.startTime.isFinite, clip.startTime >= 0, clip.sourceStartTime.isFinite, clip.sourceStartTime >= 0,
                  [clip.transform.scale, clip.transform.positionX, clip.transform.positionY,
                   clip.transform.rotationDegrees, clip.transform.opacity].allSatisfy(\.isFinite),
                  clip.transform.scale > 0, (clip.audio?.gainDB ?? 0).isFinite else { throw invalid() }
        }
        let elements = project.sketchDocument?.elements ?? []
        guard Set(elements.map(\.id)).count == elements.count else { throw invalid() }
        for element in elements {
            guard element.startTime.isFinite, element.startTime >= 0, element.duration.isFinite, element.duration > 0,
                  (element.animationOffset ?? 0).isFinite, (element.animationOffset ?? 0) >= 0,
                  (element.animationEnd ?? 0).isFinite, (element.animationEnd ?? 0) >= 0,
                  (element.motion?.exitDuration ?? 0.4).isFinite,
                  element.points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && (0...1).contains($0.x) && (0...1).contains($0.y) })
            else { throw invalid() }
        }
    }

    private static func invalid() -> NSError {
        NSError(domain: "Keywase.Project", code: 1, userInfo: [NSLocalizedDescriptionKey:
            "This project has unsupported settings or invalid data. This prototype supports 25 fps. Your current edit has not been replaced."])
    }
}
