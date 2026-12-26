import AVFoundation

/// A tiny native video clock allows black gaps, stills and graphic-only edits
/// to continue playing. It is never visible in the rendered picture.
actor TimelineClockAsset {
    static let shared = TimelineClockAsset()
    private var cached: URL?
    private var preparation: Task<URL, Error>?

    func url() async throws -> URL {
        if let cached { return cached }
        if let preparation { return try await preparation.value }
        let task = Task.detached(priority: .userInitiated) { try await Self.make() }
        preparation = task
        do {
            let value = try await task.value
            cached = value; preparation = nil
            return value
        } catch { preparation = nil; throw error }
    }

    private nonisolated static func make() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Keywase-Clock-\(UUID()).mov")
        do {
            let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 16, AVVideoHeightKey: 16
            ])
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
                sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: 16, kCVPixelBufferHeightKey as String: 16])
            writer.add(input)
            guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            writer.startSession(atSourceTime: .zero)
            var pixelBuffer: CVPixelBuffer?
            CVPixelBufferCreate(kCFAllocatorDefault, 16, 16, kCVPixelFormatType_32BGRA, nil, &pixelBuffer)
            guard let pixelBuffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
                memset(base, 0, CVPixelBufferGetBytesPerRow(pixelBuffer) * 16)
            }
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            for index in 0..<25 {
                while !input.isReadyForMoreMediaData {
                    if writer.status == .failed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                    try await Task.sleep(for: .milliseconds(2))
                }
                guard adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: Int64(index), timescale: 25))
                else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            }
            writer.endSession(atSourceTime: CMTime(value: 1, timescale: 1))
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
