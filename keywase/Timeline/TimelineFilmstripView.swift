import AVFoundation
import CoreGraphics
import SwiftUI

private struct FilmstripRequest: Hashable {
    let mediaID: MediaAsset.ID
    let url: URL
    let sourceDurationBucket: Int
}

struct TimelineFilmstripView: View {
    let media: MediaAsset
    let sourceStartTime: TimeInterval
    let sourceDuration: TimeInterval
    let pointsPerSecond: CGFloat

    @State private var filmstripImage: CGImage?

    var body: some View {
        GeometryReader { geometry in
            let request = FilmstripRequest(
                mediaID: media.id,
                url: media.url,
                sourceDurationBucket: Int(sourceDuration.rounded())
            )

            ZStack {
                AppTheme.surfaceSecondary

                if let filmstripImage,
                   let visibleImage = visibleFilmstrip(
                    from: filmstripImage,
                    width: geometry.size.width
                   ) {
                    Image(decorative: visibleImage, scale: 1)
                        .resizable()
                        .interpolation(.medium)
                        .frame(
                            width: geometry.size.width,
                            height: geometry.size.height
                        )
                } else {
                    LinearGradient(
                        colors: [
                            AppTheme.surfaceSecondary,
                            AppTheme.surface
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }

                LinearGradient(
                    colors: [
                        .black.opacity(0.34),
                        .clear,
                        .black.opacity(0.24)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
            .clipped()
            .task(id: request) {
                filmstripImage = nil
                let box = await TimelineThumbnailStore.shared.filmstrip(
                    for: media.url,
                    sourceDuration: sourceDuration
                )
                guard !Task.isCancelled else { return }
                filmstripImage = box?.image
            }
        }
    }

    /// Crop the shared source atlas to this fragment before SwiftUI lays it
    /// out. This avoids creating an enormous offscreen layer for every cut.
    private func visibleFilmstrip(
        from image: CGImage,
        width: CGFloat
    ) -> CGImage? {
        guard sourceDuration > 0, pointsPerSecond > 0, width > 0 else {
            return nil
        }

        let visibleDuration = TimeInterval(width / pointsPerSecond)
        let startFraction = min(
            1,
            max(0, sourceStartTime / sourceDuration)
        )
        let endFraction = min(
            1,
            max(startFraction, (sourceStartTime + visibleDuration) / sourceDuration)
        )
        let pixelStart = min(
            image.width - 1,
            max(0, Int(floor(Double(image.width) * startFraction)))
        )
        let pixelEnd = min(
            image.width,
            max(pixelStart + 1, Int(ceil(Double(image.width) * endFraction)))
        )

        return image.cropping(
            to: CGRect(
                x: pixelStart,
                y: 0,
                width: pixelEnd - pixelStart,
                height: image.height
            )
        )
    }
}

private final class FilmstripImageBox: @unchecked Sendable {
    let image: CGImage

    init(_ image: CGImage) {
        self.image = image
    }
}

/// One source request is shared by every fragment created from that source.
/// Without this single-flight store, applying silence cuts could launch the
/// same AVAssetImageGenerator job dozens of times simultaneously.
private actor TimelineThumbnailStore {
    static let shared = TimelineThumbnailStore()

    private let cache: NSCache<NSString, FilmstripImageBox> = {
        let cache = NSCache<NSString, FilmstripImageBox>()
        cache.totalCostLimit = 64 * 1_024 * 1_024
        return cache
    }()
    private var inFlight: [String: Task<FilmstripImageBox?, Never>] = [:]

    func filmstrip(
        for url: URL,
        sourceDuration: TimeInterval
    ) async -> FilmstripImageBox? {
        guard sourceDuration > 0 else { return nil }

        let key = "\(url.standardizedFileURL.path)|\(Int(sourceDuration.rounded()))"
        let cacheKey = key as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        if let pending = inFlight[key] {
            return await pending.value
        }

        let task = Task.detached(priority: .utility) {
            await TimelineThumbnailGenerator.generate(
                for: url,
                sourceDuration: sourceDuration
            )
        }
        inFlight[key] = task
        let box = await task.value
        inFlight[key] = nil
        if let box {
            cache.setObject(
                box,
                forKey: cacheKey,
                cost: box.image.bytesPerRow * box.image.height
            )
        }
        return box
    }
}

private enum TimelineThumbnailGenerator {
    static func generate(
        for url: URL,
        sourceDuration: TimeInterval
    ) async -> FilmstripImageBox? {
        let count = max(
            12,
            min(36, Int(ceil(sourceDuration / 3)))
        )

        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 270)
        generator.requestedTimeToleranceBefore = CMTime(
            seconds: 0.1,
            preferredTimescale: 600
        )
        generator.requestedTimeToleranceAfter = CMTime(
            seconds: 0.1,
            preferredTimescale: 600
        )

        var generatedFrames: [CGImage] = []
        generatedFrames.reserveCapacity(count)

        for index in 0..<count {
            guard !Task.isCancelled else { return nil }

            let fraction = (Double(index) + 0.5) / Double(count)
            let requestedTime = CMTime(
                seconds: max(0, sourceDuration * fraction),
                preferredTimescale: 600
            )

            do {
                let result = try await generator.image(at: requestedTime)
                generatedFrames.append(result.image)
            } catch {
                continue
            }
        }

        guard let image = compose(generatedFrames) else { return nil }
        return FilmstripImageBox(image)
    }

    private static func compose(_ frames: [CGImage]) -> CGImage? {
        guard !frames.isEmpty else { return nil }

        let cellWidth = 480
        let cellHeight = 270
        guard let context = CGContext(
            data: nil,
            width: cellWidth * frames.count,
            height: cellHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.interpolationQuality = .medium
        for (index, frame) in frames.enumerated() {
            context.draw(
                cropToWidescreen(frame),
                in: CGRect(
                    x: index * cellWidth,
                    y: 0,
                    width: cellWidth,
                    height: cellHeight
                )
            )
        }

        return context.makeImage()
    }

    private static func cropToWidescreen(_ image: CGImage) -> CGImage {
        let targetAspect = 16.0 / 9.0
        let width = Double(image.width)
        let height = Double(image.height)
        let sourceAspect = width / height

        let cropRect: CGRect
        if sourceAspect > targetAspect {
            let cropWidth = height * targetAspect
            cropRect = CGRect(
                x: (width - cropWidth) / 2,
                y: 0,
                width: cropWidth,
                height: height
            )
        } else {
            let cropHeight = width / targetAspect
            cropRect = CGRect(
                x: 0,
                y: (height - cropHeight) / 2,
                width: width,
                height: cropHeight
            )
        }

        return image.cropping(to: cropRect) ?? image
    }
}
