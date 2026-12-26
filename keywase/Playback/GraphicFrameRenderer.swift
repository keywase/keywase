import CoreGraphics
import CoreImage
import CoreText
import Foundation

/// Shared by the preview and AVFoundation compositor. Expensive text/path
/// rasterization is cached per element; motion transforms run in Core Image.
/// Each instance belongs to one serial render context (no shared mutable cache).
nonisolated final class GraphicFrameRenderer {
    private struct Entry {
        let element: SketchElement
        let size: CGSize
        let projectWidth: Double
        let image: CIImage
    }
    private var cache: [UUID: Entry] = [:]
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    func composite(_ document: SketchDocument, time: Double, size: CGSize,
                   projectWidth: Double, over background: CIImage) -> CIImage {
        var result = background
        let ids = Set(document.elements.map(\.id))
        for id in Array(cache.keys) where !ids.contains(id) { cache[id] = nil }
        for element in document.elements where element.isVisible(at: time) {
            let state = SketchMotionEvaluator.state(for: element, at: time)
            guard state.opacity > 0, state.strokeEnd > 0 else { continue }
            var stable = element
            stable.motion = nil; stable.startTime = 0; stable.duration = 0
            stable.animationOffset = nil; stable.animationEnd = nil; stable.isLocked = false
            let image: CIImage
            if state.strokeEnd >= 1, let entry = cache[element.id], entry.element == stable,
               entry.size == size, entry.projectWidth == projectWidth {
                image = entry.image
            } else {
                guard let made = rasterize(element, size: size, projectWidth: projectWidth,
                                           progress: state.strokeEnd, fillProgress: state.fillProgress) else { continue }
                image = made
                if state.strokeEnd >= 1 {
                    cache[element.id] = Entry(element: stable, size: size, projectWidth: projectWidth, image: made)
                }
            }
            let center = CGPoint(x: element.bounds.center.x * size.width,
                                 y: (1 - element.bounds.center.y) * size.height)
            var animated = image
            if state.revealX < 1 {
                let rect = CGRect(x: element.bounds.minX * size.width - 2,
                    y: (1 - element.bounds.maxY) * size.height - 2,
                    width: (element.bounds.width * size.width + 4) * state.revealX,
                    height: element.bounds.height * size.height + 4)
                animated = animated.cropped(to: rect)
            }
            if state.iris < 1 {
                let radius = hypot(element.bounds.width * size.width, element.bounds.height * size.height) * 0.5 * state.iris
                let mask = CIFilter(name: "CIRadialGradient", parameters: [
                    "inputCenter": CIVector(cgPoint: center), "inputRadius0": max(0, radius - 1),
                    "inputRadius1": max(0.01, radius), "inputColor0": CIColor.white, "inputColor1": CIColor.black
                ])!.outputImage!.cropped(to: image.extent)
                animated = animated.applyingFilter("CIBlendWithMask", parameters: [
                    kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: image.extent), kCIInputMaskImageKey: mask])
            }
            if state.blur > 0 {
                animated = animated.applyingGaussianBlur(sigma: state.blur * element.bounds.width * size.width)
                    .cropped(to: image.extent)
            }
            let transform = CGAffineTransform(translationX: center.x + state.offsetX * size.width,
                                              y: center.y - state.offsetY * size.height)
                .scaledBy(x: state.scale * state.scaleX, y: state.scale * state.scaleY).translatedBy(x: -center.x, y: -center.y)
            let moved = animated.transformed(by: transform)
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: element.style.opacity * state.opacity)
                ])
            result = moved.composited(over: result)
        }
        return result.cropped(to: CGRect(origin: .zero, size: size))
    }

    private func rasterize(_ element: SketchElement, size: CGSize, projectWidth: Double,
                           progress: Double, fillProgress: Double) -> CIImage? {
        let scale = size.width / max(1, projectWidth)
        let bounds = element.bounds
        let rect = CGRect(x: bounds.minX * size.width, y: bounds.minY * size.height,
                          width: max(1, bounds.width * size.width), height: max(1, bounds.height * size.height))
        let padding = max(2, element.style.thickness * scale + 30 * scale)
        let region = rect.insetBy(dx: -padding, dy: -padding).integral
        guard region.width > 0, region.height > 0, region.width <= 16384, region.height <= 16384,
              let context = CGContext(data: nil, width: Int(region.width), height: Int(region.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: -region.minX, y: region.height + region.minY)
        context.scaleBy(x: 1, y: -1)
        if element.kind == .text {
            drawText(element, rect: rect, scale: scale, progress: progress, context: context)
        } else {
            let points = flattenedPath(element, size: size)
            if element.style.isFillEnabled, element.kind == .rectangle || element.kind == .ellipse {
                context.setFillColor(color(element.style.fillColor, alpha: fillProgress))
                let radius = (element.cornerRadius ?? 0) * scale
                let shape = element.kind == .ellipse
                    ? CGPath(ellipseIn: rect, transform: nil)
                    : CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                context.addPath(shape); context.fillPath()
            }
            context.setStrokeColor(color(element.style.strokeColor))
            context.setLineWidth(max(0.25, element.style.thickness * scale))
            context.setLineCap(.round); context.setLineJoin(.round)
            if points.count == 1, let point = points.first {
                let width = max(1, element.style.thickness * scale)
                context.setFillColor(color(element.style.strokeColor))
                context.fillEllipse(in: CGRect(x: point.x - width / 2, y: point.y - width / 2, width: width, height: width))
            } else if element.kind == .rectangle, let radius = element.cornerRadius, radius > 0, progress >= 1 {
                context.addPath(CGPath(roundedRect: rect, cornerWidth: radius * scale,
                                       cornerHeight: radius * scale, transform: nil))
                context.strokePath()
            } else {
                context.addPath(trimmedPath(points, progress: progress)); context.strokePath()
            }
        }
        guard let image = context.makeImage() else { return nil }
        return CIImage(cgImage: image).transformed(by: CGAffineTransform(
            translationX: region.minX, y: size.height - region.maxY))
    }

    private func drawText(_ element: SketchElement, rect: CGRect, scale: Double,
                          progress: Double, context: CGContext) {
        let content = (element.textContent ?? SketchTextContent()).sanitized()
        let visibleCount = Int(ceil(Double(content.text.count) * progress))
        let string = String(content.text.prefix(visibleCount))
        guard !string.isEmpty else { return }
        var fontSize = max(4, content.fontSize * scale)
        var alignment: CTTextAlignment = content.alignment == "center" ? .center : .natural
        let settings = withUnsafePointer(to: &alignment) {
            [CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: $0)]
                .withUnsafeBufferPointer { CTParagraphStyleCreate($0.baseAddress, $0.count) }
        }
        var framesetter: CTFramesetter!
        for _ in 0..<12 {
            let fontName = content.fontName == "SF Pro"
                ? (content.weight == "semibold" ? "HelveticaNeue-Bold" : "HelveticaNeue") : content.fontName
            let font = CTFontCreateWithName(fontName as CFString, fontSize, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(element.style.strokeColor),
                NSAttributedString.Key(kCTParagraphStyleAttributeName as String): settings
            ]
            framesetter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
            let measured = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(location: 0, length: 0),
                nil, CGSize(width: rect.width, height: .greatestFiniteMagnitude), nil)
            if measured.height <= rect.height { break }
            fontSize *= 0.88
        }
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0),
            CGPath(rect: CGRect(origin: .zero, size: rect.size), transform: nil), nil)
        CTFrameDraw(frame, context)
        context.restoreGState()
    }

    private func flattenedPath(_ element: SketchElement, size: CGSize) -> [CGPoint] {
        let points = element.points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        guard let first = points.first, let last = points.last else { return [] }
        let b = element.bounds
        let rect = CGRect(x: b.minX * size.width, y: b.minY * size.height,
                          width: b.width * size.width, height: b.height * size.height)
        switch element.kind {
        case .text: return []
        case .line: return [first, last]
        case .arrow:
            let angle = atan2(last.y - first.y, last.x - first.x)
            let length = min(0.02 * size.width, hypot(last.x - first.x, last.y - first.y) * 0.2)
            let a = CGPoint(x: last.x + cos(angle + .pi * 0.82) * length, y: last.y + sin(angle + .pi * 0.82) * length)
            let c = CGPoint(x: last.x + cos(angle - .pi * 0.82) * length, y: last.y + sin(angle - .pi * 0.82) * length)
            return [first, last, a, last, c]
        case .rectangle:
            return [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                    CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.minY)]
        case .ellipse:
            return (0...96).map { i in
                let a = Double(i) / 96 * .pi * 2
                return CGPoint(x: rect.midX + cos(a) * rect.width / 2, y: rect.midY + sin(a) * rect.height / 2)
            }
        case .freehand:
            guard points.count > 2 else { return points }
            var output = [first]
            var previous = first
            for index in 1..<(points.count - 1) {
                let control = points[index], next = points[index + 1]
                let end = CGPoint(x: (control.x + next.x) / 2, y: (control.y + next.y) / 2)
                for step in 1...4 {
                    let t = Double(step) / 4, u = 1 - t
                    output.append(CGPoint(x: u*u*previous.x + 2*u*t*control.x + t*t*end.x,
                                          y: u*u*previous.y + 2*u*t*control.y + t*t*end.y))
                }
                previous = end
            }
            output.append(last); return output
        }
    }

    private func trimmedPath(_ points: [CGPoint], progress: Double) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        let lengths = zip(points, points.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
        var remaining = lengths.reduce(0, +) * max(0, min(1, progress))
        for index in lengths.indices {
            let length = lengths[index]
            guard remaining > 0 else { break }
            let t = length > 0 ? min(1, remaining / length) : 1
            path.addLine(to: CGPoint(x: points[index].x + (points[index + 1].x - points[index].x) * t,
                                    y: points[index].y + (points[index + 1].y - points[index].y) * t))
            remaining -= length
        }
        return path
    }

    private func color(_ value: SketchColor, alpha: Double = 1) -> CGColor {
        let c = value.sanitized()
        return CGColor(colorSpace: colorSpace, components: [c.red, c.green, c.blue, alpha])!
    }
}
