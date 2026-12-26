import AppKit
import AVFoundation
import Combine
import UniformTypeIdentifiers

struct ExportNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let exportedURL: URL?
}

enum TimelineExportError: LocalizedError {
    case emptyTimeline
    case stillImagesNotReady
    case unableToCreateSession
    case unsupportedMovieFormat
    case renderingFailed(String)
    case savingFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyTimeline:
            "Add at least one playable clip before exporting."
        case .stillImagesNotReady:
            "Still-image rendering is not part of the first export pass yet."
        case .unableToCreateSession:
            "Apple's export session could not be created for this timeline."
        case .unsupportedMovieFormat:
            "This timeline cannot be exported as a QuickTime movie."
        case .renderingFailed(let details):
            "Apple's media exporter failed while rendering.\n\n\(details)"
        case .savingFailed(let details):
            "The movie rendered, but Keywase could not save it to the selected location.\n\n\(details)"
        }
    }
}

/// Owns export work independently from the current EditorView design.
/// A future export panel can use this controller without changing the pipeline.
@MainActor
final class TimelineExportController: ObservableObject {
    @Published private(set) var isExporting = false
    @Published private(set) var isPreparing = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var notice: ExportNotice?

    private var exportTask: Task<Void, Never>?
    private var progressTask: Task<Void, Never>?

    var buttonTitle: String {
        if isPreparing {
            return "Preparing…"
        }
        if isExporting {
            return "Cancel \(Int((progress * 100).rounded()))%"
        }
        return "Export"
    }

    var buttonIcon: String {
        isExporting || isPreparing ? "xmark" : "square.and.arrow.up"
    }

    func beginExport(
        projectName: String,
        clips: [TimelineClip],
        mediaAssets: [MediaAsset],
        settings: ProjectSettings = ProjectSettings(),
        graphics: SketchDocument = SketchDocument()
    ) {
        guard !isExporting, !isPreparing else {
            cancel()
            return
        }

        guard !clips.isEmpty || !graphics.elements.isEmpty else {
            notice = ExportNotice(
                title: "Nothing to Export",
                message: TimelineExportError.emptyTimeline.localizedDescription,
                exportedURL: nil
            )
            return
        }

        let panel = NSSavePanel()
        panel.title = "Export Movie"
        panel.prompt = "Export"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [.quickTimeMovie]
        panel.nameFieldStringValue = safeFilename(for: projectName) + ".mov"

        panel.begin { [weak self] response in
            guard response == .OK, let outputURL = panel.url else { return }
            Task { @MainActor [weak self] in
                self?.startExport(
                    to: outputURL,
                    clips: clips,
                    mediaAssets: mediaAssets,
                    settings: settings,
                    graphics: graphics
                )
            }
        }
    }

    func cancel() {
        exportTask?.cancel()
        progressTask?.cancel()
    }

    func dismissNotice() {
        notice = nil
    }

    func revealCompletedExport() {
        guard let url = notice?.exportedURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func startExport(
        to outputURL: URL,
        clips: [TimelineClip],
        mediaAssets: [MediaAsset],
        settings: ProjectSettings,
        graphics: SketchDocument
    ) {
        exportTask?.cancel()
        progressTask?.cancel()
        notice = nil
        progress = 0
        isPreparing = true

        exportTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let temporaryURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(
                    "Keywase-Export-\(UUID().uuidString)"
                )
                .appendingPathExtension("mov")
            let gainedAccess = outputURL.startAccessingSecurityScopedResource()

            defer {
                try? FileManager.default.removeItem(at: temporaryURL)
                if gainedAccess {
                    outputURL.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let build = try await TimelineCompositionBuilder().build(
                    clips: clips,
                    mediaAssets: mediaAssets,
                    settings: settings,
                    graphics: graphics
                )
                try Task.checkCancellation()

                guard build.pendingImageClipIDs.isEmpty else {
                    throw TimelineExportError.stillImagesNotReady
                }
                guard build.duration > 0 else {
                    throw TimelineExportError.emptyTimeline
                }
                guard let session = AVAssetExportSession(
                    asset: build.composition,
                    presetName: AVAssetExportPresetHighestQuality
                ) else {
                    throw TimelineExportError.unableToCreateSession
                }
                guard session.supportedFileTypes.contains(.mov) else {
                    throw TimelineExportError.unsupportedMovieFormat
                }

                isPreparing = false
                isExporting = true
                session.videoComposition = build.videoComposition
                session.audioMix = build.audioMix
                monitorProgress(of: session)
                do {
                    try await session.export(to: temporaryURL, as: .mov)
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    throw TimelineExportError.renderingFailed(
                        diagnosticDetails(for: error)
                    )
                }
                try Task.checkCancellation()

                do {
                    try installExportedMovie(
                        from: temporaryURL,
                        at: outputURL
                    )
                } catch {
                    throw TimelineExportError.savingFailed(
                        diagnosticDetails(for: error)
                    )
                }

                progressTask?.cancel()
                progressTask = nil
                progress = 1
                isExporting = false
                exportTask = nil
                notice = ExportNotice(
                    title: "Export Complete",
                    message: "Your movie was exported successfully.",
                    exportedURL: outputURL
                )
            } catch is CancellationError {
                progressTask?.cancel()
                progressTask = nil
                isPreparing = false
                isExporting = false
                progress = 0
                exportTask = nil
            } catch {
                if Task.isCancelled {
                    progressTask?.cancel()
                    progressTask = nil
                    isPreparing = false
                    isExporting = false
                    progress = 0
                    exportTask = nil
                    return
                }
                progressTask?.cancel()
                progressTask = nil
                isPreparing = false
                isExporting = false
                progress = 0
                exportTask = nil
                notice = ExportNotice(
                    title: "Export Failed",
                    message: error.localizedDescription,
                    exportedURL: nil
                )
            }
        }
    }

    private func installExportedMovie(
        from temporaryURL: URL,
        at outputURL: URL
    ) throws {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            _ = try FileManager.default.replaceItemAt(
                outputURL,
                withItemAt: temporaryURL
            )
        } else {
            try FileManager.default.copyItem(
                at: temporaryURL,
                to: outputURL
            )
        }
    }

    private func diagnosticDetails(for error: Error) -> String {
        let cocoaError = error as NSError
        var details = "\(cocoaError.localizedDescription) "
            + "[\(cocoaError.domain) \(cocoaError.code)]"
        if let reason = cocoaError.localizedFailureReason,
           reason != cocoaError.localizedDescription {
            details += "\n\(reason)"
        }
        return details
    }

    private func monitorProgress(of session: AVAssetExportSession) {
        progressTask?.cancel()
        progressTask = Task { @MainActor [weak self] in
            for await state in session.states(updateInterval: 0.1) {
                guard !Task.isCancelled else { return }
                if case .exporting(let exportProgress) = state {
                    self?.progress = exportProgress.fractionCompleted
                }
            }
        }
    }

    private func safeFilename(for projectName: String) -> String {
        let cleaned = projectName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Keywase Export" : cleaned
    }
}
