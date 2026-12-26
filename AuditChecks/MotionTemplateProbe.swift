import Foundation
import AVFoundation
import CoreText

/// Read-only compatibility experiment. Never executes a template, resolves its
/// media paths, opens Final Cut, or describes extracted text as a conversion.
@main struct MotionTemplateProbe {
    struct Report: Codable {
        var name: String
        var readableXML: Bool
        var size: [Int]
        var nominalFPS: Double
        var ntsc: Bool
        var durationSeconds: Double
        var text: [String]
        var publishedControls: [String]
        var masks: Int
        var behaviors: [String]
        var filters: [String]
        var keypoints: Int
        var rotationParameters: Int
        var imageSlots: Int
        var missingFonts: [String]
        var avFoundationPlayable: Bool
        var mediaProbeError: String?
        var editableImportSupported: Bool
        var blockers: [String]
    }
    static func main() async throws {
        guard CommandLine.arguments.count == 2 else {
            throw NSError(domain: "Probe", code: 1, userInfo: [NSLocalizedDescriptionKey: "Pass one .moti file or template folder"])
        }
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let files: [URL]
        if input.pathExtension == "moti" { files = [input] }
        else {
            let enumerator = FileManager.default.enumerator(at: input, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            files = (enumerator?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "moti" }.sorted { $0.path < $1.path }
        }
        guard !files.isEmpty else { throw NSError(domain: "Probe", code: 2) }
        let fonts = Set(CTFontManagerCopyAvailablePostScriptNames() as? [String] ?? [])
        var reports: [Report] = []
        for url in files {
            let data = try Data(contentsOf: url)
            guard data.count < 10_000_000, let xml = String(data: data, encoding: .utf8),
                  !xml.contains("<!ENTITY"), !xml.contains(" SYSTEM "), !xml.contains(" PUBLIC ") else {
                throw NSError(domain: "Probe", code: 3)
            }
            let doc = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever])
            func nodes(_ xpath: String) -> [XMLNode] { (try? doc.nodes(forXPath: xpath)) ?? [] }
            func strings(_ xpath: String) -> [String] { nodes(xpath).compactMap(\.stringValue) }
            func number(_ xpath: String) -> Double { Double(strings(xpath).first ?? "0") ?? 0 }
            let behaviors = Array(Set(strings("//behavior/@name"))).sorted()
            let filters = Array(Set(strings("//filter/@name"))).sorted()
            let maskCount = nodes("//mask").count
            let rotations = nodes("//parameter[@name='Rotation']").count
            let imageFactories = strings("//factory[description='Image']/@id")
            let imageSlots = imageFactories.reduce(0) { total, id in
                total + nodes("//scenenode[@factoryID='\(id)']").count
            }
            let missingFonts = Set(strings("//font")).subtracting(fonts).sorted()
            var playable = false, probeError: String?
            do { playable = try await AVURLAsset(url: url).load(.isPlayable) }
            catch { let e = error as NSError; probeError = "\(e.domain) \(e.code): \(e.localizedDescription)" }
            var blockers = ["No Motion scene importer/runtime in Keywase; extracting labels is not rendering the template."]
            if imageSlots > 0 { blockers.append("Image/drop-zone layers are not supported by the Sketch document model.") }
            if maskCount > 0 { blockers.append("Arbitrary linked masks are not supported (current wipe/iris presets are not Motion masks).") }
            if !behaviors.isEmpty { blockers.append("Motion text/other behaviors require translation; preset entrance/exit is not equivalent.") }
            if !filters.isEmpty { blockers.append("Motion filter graph is not translated.") }
            if rotations > 0 { blockers.append("Contains rotation parameters; rotation work is deliberately excluded from this prototype task.") }
            if !missingFonts.isEmpty { blockers.append("Missing fonts prevent typographic parity.") }
            let frameRate = number("//sceneSettings/frameRate")
            let ntsc = number("//sceneSettings/NTSC") == 1
            let timing = strings("//scene/timeRange/@duration").first?.split(separator: " ").compactMap { Double($0) } ?? []
            reports.append(Report(name: url.deletingPathExtension().lastPathComponent, readableXML: true,
                size: [Int(number("//sceneSettings/width")), Int(number("//sceneSettings/height"))],
                nominalFPS: frameRate, ntsc: ntsc,
                durationSeconds: timing.count >= 2 && timing[1] != 0 ? timing[0] / timing[1] : 0,
                text: strings("//parameter[@name='Text']/text"),
                publishedControls: strings("//publishSettings/target/@name"), masks: maskCount,
                behaviors: behaviors, filters: filters, keypoints: nodes("//keypoint").count,
                rotationParameters: rotations, imageSlots: imageSlots, missingFonts: missingFonts,
                avFoundationPlayable: playable, mediaProbeError: probeError,
                editableImportSupported: false, blockers: blockers))
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        print(String(data: try encoder.encode(reports), encoding: .utf8)!)
    }
}
