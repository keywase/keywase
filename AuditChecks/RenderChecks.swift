import AppKit
import AVFoundation
import CoreImage
import ImageIO

@main struct RenderChecks {
    @MainActor static func main() async throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        print("RESULTS", output.path)
        try modelChecks(at: output)
        try refinementChecks()
        try await silenceChecks(at: output)
        try await studioChecks(at: output)
        try await stackingChecks(at: output)
        let size = CGSize(width: 640, height: 360)
        let context = CIContext()
        let renderer = GraphicFrameRenderer()
        func render(_ document: SketchDocument, at time: Double = 2) -> CGImage {
            let result = renderer.composite(document, time: time, size: size, projectWidth: 3840,
                over: CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size)))
            return context.createCGImage(result, from: CGRect(origin: .zero, size: size))!
        }
        func brightPixels(_ image: CGImage) -> Int {
            let bytes = pixels(image)
            return stride(from: 0, to: bytes.count, by: 4).filter {
                bytes[$0] > 120 && bytes[$0 + 1] > 120 && bytes[$0 + 2] > 120
            }.count
        }
        for text in ["Keywase Editor", "كيواس — تجربة عربية"] {
            let element = SketchElement(kind: .text,
                points: [SketchPoint(x: 0.1, y: 0.3), SketchPoint(x: 0.9, y: 0.6)],
                style: SketchStyle(strokeColor: SketchColor(red: 0.97, green: 0.96, blue: 0.93)),
                textContent: SketchTextContent(text: text, fontSize: 180))
            let image = render(SketchDocument(elements: [element]))
            precondition(brightPixels(image) > 100, "Text rendered no readable pixels: \(text)")
        }
        var designImages: [Data] = []
        for style in LowerThirdStyle.allCases {
            let document = SketchDocument(elements: LowerThirdBuilder.build(style: style, source: [],
                title: "Keywase كيواس", subtitle: "Editable lower third", start: 0, duration: 3))
            precondition(document.timelineGraphics.count == 1)
            let image = render(document)
            precondition(brightPixels(image) > 50, "Missing lower-third text")
            designImages.append(Data(pixels(image)))
            let url = output.appendingPathComponent("\(style.rawValue).png")
            let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
            CGImageDestinationAddImage(destination, image, nil)
            precondition(CGImageDestinationFinalize(destination))
        }
        precondition(Set(designImages).count == 10, "Designs must differ structurally")
        print("PASS: English/Arabic text pixels; ten distinct editable designs")

        let mediaURL = try await makeVideo(at: output.appendingPathComponent("source.mov"))
        let media = MediaAsset(id: UUID(), url: mediaURL, kind: .video, securityScopedBookmark: nil)
        let first = TimelineClip(mediaID: media.id, name: "First", icon: "film", track: .video,
            startTime: 0, duration: 0.8, maximumDuration: 2)
        var last = TimelineClip(mediaID: media.id, name: "Last", icon: "film", track: .video,
            startTime: 1.2, sourceStartTime: 0.8, duration: 0.8, maximumDuration: 2)
        last.transform.scale = 0.5
        let document = SketchDocument(elements: LowerThirdBuilder.build(style: .ribbon, source: [],
            title: "Exported Title", subtitle: "Test", start: 0, duration: 2, canvasWidth: 640))
        let settings = ProjectSettings(framesPerSecond: 25, canvasWidth: 640, canvasHeight: 360)
        let build = try await TimelineCompositionBuilder().build(clips: [first, last], mediaAssets: [media],
            settings: settings, graphics: document)
        precondition(build.videoComposition.isValid(for: build.composition.tracks,
            assetDuration: build.composition.duration,
            timeRange: CMTimeRange(start: .zero, duration: build.composition.duration), validationDelegate: ValidationLogger()))
        let export = AVAssetExportSession(asset: build.composition, presetName: AVAssetExportPresetHighestQuality)!
        export.videoComposition = build.videoComposition; export.audioMix = build.audioMix
        let exported = output.appendingPathComponent("integration.mov")
        try await export.export(to: exported, as: .mov)
        let asset = AVURLAsset(url: exported)
        let duration = try await asset.load(.duration).seconds
        precondition(abs(duration - 2) < 0.041)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero
        let a = try await generator.image(at: CMTime(seconds: 0.6, preferredTimescale: 25)).image
        let gap = try await generator.image(at: CMTime(seconds: 1, preferredTimescale: 25)).image
        let b = try await generator.image(at: CMTime(seconds: 1.6, preferredTimescale: 25)).image
        precondition(pixel(a, x: 20, y: 20).0 > 140, "Source video missing")
        precondition(pixel(gap, x: 20, y: 20).0 < 20, "Gap should be black")
        precondition(pixel(b, x: 20, y: 20).0 < 20 && pixel(b, x: 320, y: 180).0 > 140,
                     "Transform was not exported")
        precondition(brightPixels(gap) > 50, "Graphic missing from exported gap")
        let previewBuild = try await TimelineCompositionBuilder().build(clips: [first, last], mediaAssets: [media],
            settings: settings, minimumDuration: 2, preview: true)
        let previewGenerator = AVAssetImageGenerator(asset: previewBuild.composition)
        previewGenerator.videoComposition = previewBuild.videoComposition
        previewGenerator.requestedTimeToleranceBefore = .zero; previewGenerator.requestedTimeToleranceAfter = .zero
        let previewBase = try await previewGenerator.image(at: CMTime(value: 1, timescale: 1)).image
        let previewImage = renderer.composite(document, time: 1, size: size, projectWidth: 640,
            over: CIImage(cgImage: previewBase))
        let previewFrame = context.createCGImage(previewImage, from: CGRect(origin: .zero, size: size))!
        let errorSum = zip(pixels(previewFrame), pixels(gap)).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) }
        precondition(errorSum / Double(640 * 360 * 4) < 3, "Preview/export mismatch")
        let graphicOnly = try await TimelineCompositionBuilder().build(clips: [], mediaAssets: [],
            settings: settings, graphics: document)
        let onlyExport = AVAssetExportSession(asset: graphicOnly.composition, presetName: AVAssetExportPresetHighestQuality)!
        onlyExport.videoComposition = graphicOnly.videoComposition
        try await onlyExport.export(to: output.appendingPathComponent("graphic-only.mov"), as: .mov)
        print("PASS: real AVFoundation export, gap, clip transform, graphics, graphic-only export")

        let effects = VideoEffectPreset.allCases.filter { $0 != .none }
        let transitions = VideoTransitionPreset.allCases.filter { $0 != .none }
        precondition(effects.count == 5 && transitions.count == 5)
        let styledClips = effects.indices.map { index -> TimelineClip in
            var clip = TimelineClip(mediaID: media.id, name: "Style \(index)", icon: "film", track: .video,
                startTime: Double(index) * 0.32, sourceStartTime: Double(index) * 0.08,
                duration: 0.32, maximumDuration: 2)
            clip.videoStyle = ClipVideoStyle(effect: effects[index], effectAmount: 1,
                transition: transitions[index], transitionDuration: 0.12)
            return clip
        }
        let stylesState = TimelineProjectState(clips: styledClips)
        let restoredStyles = try JSONDecoder().decode(TimelineProjectState.self,
            from: JSONEncoder().encode(stylesState))
        precondition(restoredStyles == stylesState, "Effects and transitions did not survive save data")
        let stylesBuild = try await TimelineCompositionBuilder().build(clips: styledClips,
            mediaAssets: [media], settings: settings)
        let stylesExport = AVAssetExportSession(asset: stylesBuild.composition,
            presetName: AVAssetExportPresetHighestQuality)!
        stylesExport.videoComposition = stylesBuild.videoComposition
        let stylesURL = output.appendingPathComponent("five-effects-five-transitions.mov")
        try await stylesExport.export(to: stylesURL, as: .mov)
        let stylesGenerator = AVAssetImageGenerator(asset: AVURLAsset(url: stylesURL))
        stylesGenerator.requestedTimeToleranceBefore = .zero
        stylesGenerator.requestedTimeToleranceAfter = .zero
        for index in effects.indices {
            let start = Double(index) * 0.32
            let edge = try await stylesGenerator.image(at: CMTime(seconds: start + 0.04,
                preferredTimescale: 25)).image
            let center = try await stylesGenerator.image(at: CMTime(seconds: start + 0.16,
                preferredTimescale: 25)).image
            precondition(pixels(edge) != pixels(center),
                "Transition \(transitions[index].title) produced no visible edge change")
        }
        let monochrome = try await stylesGenerator.image(at: CMTime(seconds: 0.16,
            preferredTimescale: 25)).image
        let monochromePixel = pixel(monochrome, x: 320, y: 180)
        precondition(abs(Int(monochromePixel.0) - Int(monochromePixel.1)) < 25,
            "Black & White effect did not alter color")
        print("PASS: five persistent video effects and five real clip-edge transitions in export")
        let audioURL = output.appendingPathComponent("tone.caf")
        try makeAudio(at: audioURL)
        let audio = MediaAsset(id: UUID(), url: audioURL, kind: .audio, securityScopedBookmark: nil)
        var loud = TimelineClip(mediaID: audio.id, name: "Tone", icon: "waveform", track: .audio,
            startTime: 0, duration: 0.8, maximumDuration: 2)
        loud.audio = ClipAudio(gainDB: -6)
        var muted = TimelineClip(mediaID: audio.id, name: "Muted", icon: "waveform", track: .audio,
            startTime: 1.2, duration: 0.8, maximumDuration: 2)
        muted.audio = ClipAudio(isMuted: true)
        let stillURL = output.appendingPathComponent("ribbon.png")
        let still = MediaAsset(id: UUID(), url: stillURL, kind: .image, securityScopedBookmark: nil)
        let stillClip = TimelineClip(mediaID: still.id, name: "Still", icon: "photo", track: .video,
            startTime: 0, duration: 2, maximumDuration: nil)
        let audioBuild = try await TimelineCompositionBuilder().build(clips: [stillClip, loud, muted],
            mediaAssets: [still, audio], settings: settings)
        let audioExport = AVAssetExportSession(asset: audioBuild.composition, presetName: AVAssetExportPresetHighestQuality)!
        audioExport.videoComposition = audioBuild.videoComposition; audioExport.audioMix = audioBuild.audioMix
        let audioOutput = output.appendingPathComponent("still-and-audio.mov")
        try await audioExport.export(to: audioOutput, as: .mov)
        let finalAsset = AVURLAsset(url: audioOutput)
        let track = try await finalAsset.loadTracks(withMediaType: .audio).first!
        let reader = try AVAssetReader(asset: finalAsset)
        let decoded = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false])
        reader.add(decoded); precondition(reader.startReading())
        var loudPeak: Float = 0, mutedPeak: Float = 0
        while let sample = decoded.copyNextSampleBuffer() {
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let count = CMBlockBufferGetDataLength(block) / 4
            var samples = [Float](repeating: 0, count: count)
            _ = samples.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 4, destination: $0.baseAddress!) }
            let peak = samples.map { abs($0) }.max() ?? 0
            if time > 0.2 && time < 0.6 { loudPeak = max(loudPeak, peak) }
            if time > 1.4 && time < 1.8 { mutedPeak = max(mutedPeak, peak) }
        }
        // AAC export may change mono/stereo layout. Compare gain against the
        // same exported mix at 0 dB, rather than assuming a channel peak.
        loud.audio = ClipAudio(gainDB: 0)
        let referenceBuild = try await TimelineCompositionBuilder().build(clips: [stillClip, loud, muted],
            mediaAssets: [still, audio], settings: settings)
        let referenceExport = AVAssetExportSession(asset: referenceBuild.composition, presetName: AVAssetExportPresetHighestQuality)!
        referenceExport.videoComposition = referenceBuild.videoComposition; referenceExport.audioMix = referenceBuild.audioMix
        let referenceURL = output.appendingPathComponent("audio-reference.mov")
        try await referenceExport.export(to: referenceURL, as: .mov)
        let referencePeak = try await audioPeak(url: referenceURL)
        let measuredDB = 20 * log10(loudPeak / referencePeak)
        precondition(abs(measuredDB + 6) < 0.3 && mutedPeak < 0.001,
                     "Audio mix mismatch: \(measuredDB) dB, mute \(mutedPeak)")
        let stillFrame = try await AVAssetImageGenerator(asset: finalAsset).image(at: CMTime(value: 1, timescale: 1)).image
        precondition(brightPixels(stillFrame) > 50, "Still image not exported")
        print("PASS: still-image export, measured -6 dB gain and muted region")
        var short = first; short.duration = 0.24
        var highGraphics = LowerThirdBuilder.build(style: .identity, source: [], title: "4K كيواس",
            subtitle: "Native export", start: 0, duration: 0.24)
        for index in highGraphics.indices { highGraphics[index].motion = nil }
        let highBuild = try await TimelineCompositionBuilder().build(clips: [short], mediaAssets: [media],
            graphics: SketchDocument(elements: highGraphics))
        let highExport = AVAssetExportSession(asset: highBuild.composition, presetName: AVAssetExportPresetHighestQuality)!
        highExport.videoComposition = highBuild.videoComposition
        let highURL = output.appendingPathComponent("4k.mov")
        try await highExport.export(to: highURL, as: .mov)
        let highImage = try await AVAssetImageGenerator(asset: AVURLAsset(url: highURL))
            .image(at: CMTime(value: 2, timescale: 25)).image
        precondition(highImage.width == 3840 && highImage.height == 2160 && brightPixels(highImage) > 500)
        print("PASS: actual 3840×2160 export with Arabic/English graphics")
    }

    @MainActor static func modelChecks(at output: URL) throws {
        let sketch = SketchController()
        let history = EditorHistory()
        let mediaID = UUID()
        let clip = TimelineClip(mediaID: mediaID, name: "Source", icon: "film", track: .video,
            startTime: 0, duration: 2, maximumDuration: 2)
        let timeline = EditorTimelineController(initialState: TimelineProjectState(clips: [clip], selectedClipID: clip.id))
        sketch.connectHistory(history); timeline.connectHistory(history)
        sketch.beginElement(tool: .text, at: SketchPoint(x: 0.2, y: 0.3), time: 0, timelineDuration: 2)
        sketch.updateDraft(to: SketchPoint(x: 0.2, y: 0.3)); sketch.finishElement()
        precondition(sketch.document.elements[0].bounds.width > 0.1, "Text click has zero bounds")
        timeline.previewPlayhead(at: 0.041); precondition(timeline.splitAtPlayhead())
        precondition(timeline.clips.count == 2 && abs(timeline.clips[0].duration - 0.04) < 0.00001)
        history.undo(); precondition(timeline.clips.count == 1 && sketch.document.elements.count == 1)
        history.undo(); precondition(sketch.document.elements.isEmpty)
        history.redo(); history.redo(); precondition(timeline.clips.count == 2)
        sketch.beginElement(tool: .rectangle, at: SketchPoint(x: 0.1, y: 0.6), time: 0, timelineDuration: 2)
        sketch.updateDraft(to: SketchPoint(x: 0.7, y: 0.85)); sketch.finishElement()
        sketch.createLowerThird(style: .identity, title: "Name", subtitle: "Role", time: 0, canvasWidth: 3840)
        precondition(sketch.document.elements.contains { $0.kind == .text && $0.graphicID == nil }, "Conversion overwrote unrelated text")
        let group = sketch.selectedGraphicID!
        sketch.updateGraphicTiming(group, start: 1, duration: 5)
        precondition(sketch.selectedGraphicMembers.allSatisfy { $0.startTime == 1 && $0.duration == 5 })
        sketch.setGraphicText(role: "title", text: "عنوان عربي")
        precondition(sketch.selectedGraphicMembers.first { $0.role == "title" }?.textContent?.text == "عنوان عربي")
        let beforeMove = sketch.selectedGraphicMembers
        sketch.beginMoveSelected(at: SketchPoint(x: 0.2, y: 0.8))
        sketch.updateTransform(to: SketchPoint(x: 0.25, y: 0.75)); sketch.finishTransform()
        for (before, after) in zip(beforeMove, sketch.selectedGraphicMembers) {
            precondition(abs(after.bounds.minX - before.bounds.minX - 0.05) < 0.00001)
            precondition(abs(after.bounds.minY - before.bounds.minY + 0.05) < 0.00001)
        }
        sketch.splitSelectedGraphic(at: 1.4)
        let secondGroup = sketch.selectedGraphicID!
        let secondTitle = sketch.selectedGraphicMembers.first { $0.role == "title" }!
        let firstTitle = sketch.document.elements.first { $0.graphicID == group && $0.role == "title" }!
        precondition(secondGroup != group && abs((secondTitle.animationOffset ?? 0) - 0.4) < 0.00001)
        let original = { () -> SketchElement in var e = firstTitle; e.duration = 5; return e }()
        precondition(SketchMotionEvaluator.state(for: secondTitle, at: 1.44) == SketchMotionEvaluator.state(for: original, at: 1.44))
        let project = KeywaseProject(id: UUID(), name: "Test", createdAt: Date(), modifiedAt: Date(), settings: ProjectSettings(),
            media: [], timeline: TimelineProjectState(), sketchDocument: sketch.document)
        let url = output.appendingPathComponent("roundtrip.keywase")
        try ProjectFileStore.write(project, to: url)
        let restored = try ProjectFileStore.read(url)
        precondition(restored.sketchDocument == project.sketchDocument)
        var invalid = project; invalid.settings.framesPerSecond = 0
        do { try ProjectFileStore.validate(invalid); preconditionFailure("Invalid project accepted") } catch {}
        print("PASS: text click, one-frame split, chronological Undo/Redo, grouped edits, continuous split motion, project round-trip")
        precondition(TimelineTime.timecode(for: 0.6) == "00:00:00:15")
        precondition(TimelineTime.timecode(for: 59.999) == "00:01:00:00")
        let a = TimelineClip(mediaID: UUID(), name: "A", icon: "film", track: .video, startTime: 0, duration: 6, maximumDuration: 6)
        let b = TimelineClip(mediaID: UUID(), name: "B", icon: "film", track: .video, startTime: 20, duration: 4, maximumDuration: 4)
        let reorder = EditorTimelineController(initialState: TimelineProjectState(clips: [a, b], selectedClipID: b.id))
        reorder.beginReorder(b.id); reorder.previewReorder(pointerTime: 1, proposedStart: 0, tolerance: 0.1)
        precondition(reorder.clips == [a, b]); precondition(reorder.commitReorder())
        precondition(reorder.clips.first { $0.id == b.id }?.startTime == 0)
        precondition(reorder.clips.first { $0.id == a.id }?.startTime == 4)
        reorder.undo(); precondition(reorder.clips == [a, b])
        print("PASS: consistent timecode; reorder across gap remains local and undoable")
    }

    static func makeAudio(at url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 96000)!
        buffer.frameLength = 96000
        for i in 0..<96000 { buffer.floatChannelData![0][i] = 0.4 * sin(Float(i) * 2 * .pi * 440 / 48000) }
        try file.write(from: buffer)
    }

    static func audioPeak(url: URL) async throws -> Float {
        let asset = AVURLAsset(url: url)
        let track = try await asset.loadTracks(withMediaType: .audio).first!
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false])
        reader.add(output); precondition(reader.startReading())
        var peak: Float = 0
        while let sample = output.copyNextSampleBuffer() {
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard time > 0.2 && time < 0.6, let data = CMSampleBufferGetDataBuffer(sample) else { continue }
            var samples = [Float](repeating: 0, count: CMBlockBufferGetDataLength(data) / 4)
            _ = samples.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(data, atOffset: 0,
                dataLength: $0.count, destination: $0.baseAddress!) }
            peak = max(peak, samples.map { abs($0) }.max() ?? 0)
        }
        return peak
    }

    static func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }
    static func pixel(_ image: CGImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        let data = pixels(image); let i = (y * image.width + x) * 4
        return (data[i], data[i+1], data[i+2])
    }
    static func makeVideo(at url: URL) async throws -> URL {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
        writer.add(input); precondition(writer.startWriting()); writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &buffer)
        let context = CIContext()
        context.render(CIImage(color: CIColor(red: 0.9, green: 0.12, blue: 0.05))
            .cropped(to: CGRect(x: 0, y: 0, width: 320, height: 180)), to: buffer!)
        for index in 0..<50 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            precondition(adaptor.append(buffer!, withPresentationTime: CMTime(value: Int64(index), timescale: 25)))
        }
        writer.endSession(atSourceTime: CMTime(value: 2, timescale: 1)); input.markAsFinished()
        await writer.finishWriting(); precondition(writer.status == .completed)
        return url
    }
}

final class ValidationLogger: NSObject, AVVideoCompositionValidationHandling {
    func videoComposition(_ videoComposition: AVVideoComposition, shouldContinueValidatingAfterFindingInvalidValueForKey key: String) -> Bool {
        print("INVALID KEY", key); return true
    }
    func videoComposition(_ videoComposition: AVVideoComposition, shouldContinueValidatingAfterFindingEmptyTimeRange range: CMTimeRange) -> Bool {
        print("EMPTY RANGE", range); return true
    }
    func videoComposition(_ videoComposition: AVVideoComposition, shouldContinueValidatingAfterFindingInvalidTimeRangeIn instruction: AVVideoCompositionInstructionProtocol) -> Bool {
        print("INVALID RANGE", instruction.timeRange); return true
    }
}
