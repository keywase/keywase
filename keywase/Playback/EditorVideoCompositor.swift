import AVFoundation
import CoreImage

/// Immutable render instructions. AVFoundation still owns decoding, timing,
/// audio mixing and encoding; this adapter only composes the final picture.
nonisolated final class EditorVideoInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let requiredSourceTrackIDs: [NSValue]?
    let layers: [EditorVideoLayer]
    let graphics: SketchDocument
    let projectWidth: Double

    init(range: CMTimeRange, layers: [EditorVideoLayer], clockID: CMPersistentTrackID,
         graphics: SketchDocument, projectWidth: Double) {
        timeRange = range; self.layers = layers; self.graphics = graphics; self.projectWidth = projectWidth
        requiredSourceTrackIDs = ([clockID] + layers.compactMap(\.trackID)).map { NSNumber(value: $0) }
        super.init()
    }
}

nonisolated struct EditorVideoLayer: @unchecked Sendable {
    let trackID: CMPersistentTrackID?
    let image: CGImage?
    let preferredTransform: CGAffineTransform
    let transform: ClipTransform
    let timelineStart: TimeInterval
    let timelineEnd: TimeInterval
    let videoStyle: ClipVideoStyle
}

nonisolated final class EditorVideoCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.keywase.compositor", qos: .userInitiated)
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let graphics = GraphicFrameRenderer()
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    var sourcePixelBufferAttributes: [String: any Sendable]? {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
    }
    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] {
        [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
         kCVPixelBufferMetalCompatibilityKey as String: true]
    }
    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        queue.async { [self] in
            autoreleasepool {
                guard let instruction = request.videoCompositionInstruction as? EditorVideoInstruction,
                      let buffer = request.renderContext.newPixelBuffer() else {
                    request.finish(with: NSError(domain: "Keywase.Render", code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "Unable to allocate the output frame."]))
                    return
                }
                let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
                let bounds = CGRect(origin: .zero, size: size)
                var frame = CIImage(color: .black).cropped(to: bounds)
                for layer in instruction.layers {
                    let source: CIImage
                    if let id = layer.trackID {
                        guard let pixels = request.sourceFrame(byTrackID: id) else {
                            request.finish(with: NSError(domain: "Keywase.Render", code: 2,
                                userInfo: [NSLocalizedDescriptionKey: "A source video frame is unavailable."]))
                            return
                        }
                        let raw = CIImage(cvPixelBuffer: pixels)
                        // AVAssetTrack transforms use a top-left origin; Core Image uses bottom-left.
                        let t = layer.preferredTransform
                        let orientedBounds = raw.extent.applying(t)
                        let flipIn = CGAffineTransform(translationX: 0, y: raw.extent.height).scaledBy(x: 1, y: -1)
                        let flipOut = CGAffineTransform(translationX: 0, y: orientedBounds.height).scaledBy(x: 1, y: -1)
                        source = raw.transformed(by: flipIn.concatenating(t)
                            .concatenating(CGAffineTransform(translationX: -orientedBounds.minX, y: -orientedBounds.minY))
                            .concatenating(flipOut))
                    } else if let image = layer.image {
                        source = CIImage(cgImage: image)
                    } else { continue }
                    let styledSource = applyEffect(source, style: layer.videoStyle)
                    let extent = styledSource.extent
                    let fit = min(size.width / max(1, extent.width), size.height / max(1, extent.height))
                    let properties = layer.transform
                    let transform = CGAffineTransform(translationX: size.width * (0.5 + properties.positionX),
                                                       y: size.height * (0.5 - properties.positionY))
                        .rotated(by: -properties.rotationDegrees * .pi / 180)
                        .scaledBy(x: fit * properties.scale, y: fit * properties.scale)
                        .translatedBy(x: -extent.midX, y: -extent.midY)
                    let picture = styledSource.transformed(by: transform).applyingFilter("CIColorMatrix", parameters: [
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: properties.opacity)
                    ])
                    let transitioned = applyTransition(
                        picture,
                        style: layer.videoStyle,
                        time: request.compositionTime.seconds,
                        start: layer.timelineStart,
                        end: layer.timelineEnd,
                        bounds: bounds
                    )
                    frame = transitioned.composited(over: frame)
                }
                frame = graphics.composite(instruction.graphics, time: request.compositionTime.seconds,
                    size: size, projectWidth: instruction.projectWidth, over: frame)
                context.render(frame, to: buffer, bounds: bounds, colorSpace: colorSpace)
                request.finish(withComposedVideoFrame: buffer)
            }
        }
    }

    // Finish every already-enqueued request before AVFoundation changes items.
    func cancelAllPendingVideoCompositionRequests() { queue.sync {} }

    private func applyEffect(_ image: CIImage, style: ClipVideoStyle) -> CIImage {
        let amount = min(1, max(0, style.effectAmount))
        switch style.effect {
        case .none:
            return image
        case .blackAndWhite:
            return image.applyingFilter("CIColorControls", parameters: [
                "inputSaturation": 1 - amount,
                "inputContrast": 1 + 0.08 * amount
            ])
        case .vivid:
            return image.applyingFilter("CIColorControls", parameters: [
                "inputSaturation": 1 + 0.55 * amount,
                "inputContrast": 1 + 0.20 * amount,
                "inputBrightness": 0.025 * amount
            ])
        case .warmFilm:
            return image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6_500, y: 0),
                "inputTargetNeutral": CIVector(x: 6_500 - 1_700 * amount, y: 0)
            ]).applyingFilter("CIColorControls", parameters: [
                "inputSaturation": 1 + 0.12 * amount,
                "inputContrast": 1 + 0.08 * amount
            ])
        case .vignette:
            return image.applyingFilter("CIVignette", parameters: [
                "inputIntensity": 1.8 * amount,
                "inputRadius": max(1, min(image.extent.width, image.extent.height) * 0.55)
            ])
        case .sharpen:
            return image.applyingFilter("CISharpenLuminance", parameters: [
                "inputSharpness": 1.1 * amount
            ])
        }
    }

    private func applyTransition(
        _ image: CIImage,
        style: ClipVideoStyle,
        time: TimeInterval,
        start: TimeInterval,
        end: TimeInterval,
        bounds: CGRect
    ) -> CIImage {
        guard style.transition != .none else { return image }
        let duration = max(TimelineTime.frameDuration, min(style.transitionDuration, (end - start) / 2))
        let fromStart = max(0, time - start)
        let toEnd = max(0, end - time)
        let progress = min(1, max(0, min(fromStart, toEnd) / duration))
        let alpha = image.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: progress)
        ])

        switch style.transition {
        case .none:
            return image
        case .crossDissolve:
            return alpha
        case .dipToBlack:
            let black = CIImage(color: .black).cropped(to: bounds)
            return image.applyingFilter("CIDissolveTransition", parameters: [
                "inputTargetImage": black,
                "inputTime": 1 - progress
            ]).cropped(to: bounds)
        case .push:
            let entering = fromStart <= toEnd
            let offset = (1 - progress) * bounds.width * (entering ? 1 : -1)
            return image.transformed(by: CGAffineTransform(translationX: offset, y: 0)).cropped(to: bounds)
        case .wipe:
            let width = max(0.5, bounds.width * progress)
            return image.cropped(to: CGRect(x: bounds.minX, y: bounds.minY,
                width: width, height: bounds.height))
        case .crossZoom:
            let scale = 0.86 + 0.14 * progress
            let zoom = CGAffineTransform(translationX: bounds.midX, y: bounds.midY)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -bounds.midX, y: -bounds.midY)
            return alpha.transformed(by: zoom).cropped(to: bounds)
        }
    }
}
