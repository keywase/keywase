import AppKit
import AVFoundation
import CoreImage
import ImageIO

extension RenderChecks {
    @MainActor static func studioChecks(at output: URL) async throws {
        precondition(LowerThirdStyle.allCases.count == 10)
        let motions = SketchMotionPreset.allCases.filter { $0 != .none }
        precondition(motions.count == 10)
        // Regression: text-only users must not need a recognized box to use the library.
        let text = SketchElement(kind: .text, points: [SketchPoint(x: 0.1, y: 0.7), SketchPoint(x: 0.5, y: 0.8)],
            textContent: SketchTextContent(text: "اسم المستخدم"))
        let sketch = SketchController(document: SketchDocument(elements: [text]))
        let history = EditorHistory(); sketch.connectHistory(history); sketch.select(text.id)
        precondition(sketch.createLowerThird(style: .broadcast, title: "اسم المستخدم", subtitle: "Designer", time: 0,
            canvasWidth: 1920, useSketchLayout: false, replacingTextID: text.id))
        precondition(sketch.document.timelineGraphics.count == 1)
        precondition(!sketch.document.elements.contains { $0.id == text.id })
        history.undo(); precondition(sketch.document.elements == [text])
        history.redo()
        for motion in motions {
            sketch.setMotionPreset(motion); sketch.setExitPreset(motion)
            sketch.setMotionDirection(.right)
            precondition(sketch.selectedGraphicMembers.allSatisfy {
                $0.effectiveMotion.preset == motion && $0.effectiveMotion.exitPreset == motion
                && $0.effectiveMotion.direction == .right
            })
        }
        let context = CIContext(), renderer = GraphicFrameRenderer()
        let size = CGSize(width: 640, height: 360), bounds = CGRect(origin: .zero, size: CGSize(width: 640, height: 360))
        let source = [SketchElement(kind: .rectangle, points: [SketchPoint(x: 0.1, y: 0.5), SketchPoint(x: 0.85, y: 0.85)])]
        var allElements: [SketchElement] = []
        var signatures = Set<Data>()
        for (index, preset) in motions.enumerated() {
            var elements = LowerThirdBuilder.build(style: .editorial, source: source, title: "Motion study",
                subtitle: "الدخول والخروج", start: Double(index) * 2, duration: 2, canvasWidth: 640)
            for i in elements.indices {
                elements[i].motion = SketchMotion(preset: preset, duration: 0.5, exitPreset: preset, exitDuration: 0.5)
            }
            let document = SketchDocument(elements: elements)
            for local in [0.0, 0.16, 0.8, 1.84, 2.0] {
                let time = Double(index) * 2 + local
                let state = SketchMotionEvaluator.state(for: elements[0], at: time)
                precondition([state.opacity, state.scale, state.scaleX, state.scaleY, state.revealX, state.iris, state.blur].allSatisfy(\.isFinite))
                let frame = renderer.composite(document, time: time, size: size, projectWidth: 640,
                    over: CIImage(color: .black).cropped(to: bounds))
                let image = context.createCGImage(frame, from: bounds)!
                let data = pixels(image)
                if local == 0 || local == 2 { precondition(stride(from: 0, to: data.count, by: 4).allSatisfy { data[$0] < 2 }) }
                if local == 0.16 { signatures.insert(Data(data)) }
                if local == 1.84 {
                    let url = output.appendingPathComponent("exit-\(preset.rawValue).png")
                    let png = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
                    CGImageDestinationAddImage(png, image, nil); precondition(CGImageDestinationFinalize(png))
                }
            }
            allElements += elements
        }
        precondition(signatures.count == 10, "Motion renders collapsed to identical effects")
        let graphics = SketchDocument(elements: allElements)
        let build = try await TimelineCompositionBuilder().build(clips: [], mediaAssets: [],
            settings: ProjectSettings(framesPerSecond: 25, canvasWidth: 640, canvasHeight: 360), graphics: graphics)
        let exporter = AVAssetExportSession(asset: build.composition, presetName: AVAssetExportPresetHighestQuality)!
        exporter.videoComposition = build.videoComposition
        let movie = output.appendingPathComponent("ten-motions.mov")
        try await exporter.export(to: movie, as: .mov)
        let exported = AVURLAsset(url: movie)
        let duration = try await exported.load(.duration).seconds
        precondition(abs(duration - 20) < 0.041)
        let generator = AVAssetImageGenerator(asset: exported)
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        for i in 0..<10 {
            let time = Double(i) * 2 + 1.8
            let image = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 25)).image
            let expected = renderer.composite(graphics, time: time, size: size, projectWidth: 640,
                over: CIImage(color: .black).cropped(to: bounds))
            let reference = context.createCGImage(expected, from: bounds)!
            let difference = zip(pixels(image), pixels(reference)).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) }
            precondition(difference / Double(640 * 360 * 4) < 4, "Exit preview/export mismatch for \(motions[i])")
        }
        print("PASS: text → library without sketch; 10 motions on grouped layers; actual entrance/exit rendering + 20-second export parity")

        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("keywase/Resources/SoundEffects")
        precondition(SoundEffectLibrary.sounds.count == 35)
        precondition(Set(SoundEffectLibrary.sounds.map(\.id)).count == 35)
        precondition(SoundEffectLibrary.originalSounds.count == 20)
        precondition(SoundEffectLibrary.editingAdditions.count == 15)
        precondition(SoundEffectLibrary.editingEssentials.count == 20)
        precondition(Set(SoundEffectLibrary.editingEssentials.map(\.id)).count == 20)
        for sound in SoundEffectLibrary.sounds {
            let url = root.appendingPathComponent(sound.resourceName + ".wav")
            let file = try AVAudioFile(forReading: url)
            precondition(file.processingFormat.sampleRate == 48000 && file.processingFormat.channelCount == 2)
            precondition(file.length > 0)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: buffer)
            let count = Int(buffer.frameLength)
            let peak = (0..<Int(buffer.format.channelCount)).flatMap { channel in
                (0..<count).map { abs(buffer.floatChannelData![channel][$0]) }
            }.max()!
            precondition(peak > 0.0001 && peak < 1, "Silent/clipped SFX \(sound.id)")
            let media = MediaAsset(id: UUID(), url: url, kind: .audio, securityScopedBookmark: nil, builtInSoundID: sound.id)
            let reference = ProjectMediaReference(asset: media)
            let saved = try JSONEncoder().encode(reference)
            let restored = try JSONDecoder().decode(ProjectMediaReference.self, from: saved)
            precondition(restored.builtInSoundID == sound.id && restored.resolve().name == sound.name)
        }
        let sound = SoundEffectLibrary.sounds[0]
        let media = MediaAsset(id: UUID(), url: root.appendingPathComponent(sound.resourceName + ".wav"),
            kind: .audio, securityScopedBookmark: nil, builtInSoundID: sound.id)
        let controller = EditorTimelineController()
        let added = await controller.add(media, to: .audio, at: 3.24)
        precondition(added && controller.clips[0].startTime == 3.24)
        controller.undo(); precondition(controller.clips.isEmpty)
        print("PASS: 35 bundled WAVs decode on both channels; original 20 retained; 20 editing essentials; stable saved identities, insertion at white playhead + Undo")
    }
}
