import AVFoundation
import AVKit
import Combine
import SwiftUI

@MainActor
final class MediaPlaybackController: ObservableObject {
    let player = AVPlayer()

    @Published private(set) var isPlaying = false
    @Published private(set) var canPlay = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var isTimelinePlayback = false
    @Published private(set) var isSkimSeeking = false

    private var loadedAssetID: MediaAsset.ID?
    private var timeObserver: Any?
    private var pendingSkimTime: TimeInterval?
    private var isSkimSeekInFlight = false
    private var skimSeekGeneration = 0
    private var exactSeekGeneration = 0
    private var isExactSeeking = false

    init() {
        let interval = CMTime(value: 1, timescale: 25)
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: interval,
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                self?.updatePlaybackState(at: time)
            }
        }
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
    }

    func load(_ asset: MediaAsset?) {
        guard loadedAssetID != asset?.id || isTimelinePlayback || asset == nil else { return }

        resetSkimPipeline(cancelPendingSeek: true)
        player.pause()
        player.replaceCurrentItem(with: nil)
        loadedAssetID = asset?.id
        isPlaying = false
        currentTime = 0
        duration = 0
        isTimelinePlayback = false

        guard let asset,
              asset.kind == .video || asset.kind == .audio else {
            canPlay = false
            return
        }

        canPlay = true
        player.replaceCurrentItem(with: AVPlayerItem(url: asset.url))
    }

    func loadTimeline(
        _ build: TimelineCompositionBuild,
        at timelineTime: TimeInterval,
        autoplay: Bool
    ) {
        resetSkimPipeline(cancelPendingSeek: true)
        player.pause()
        player.replaceCurrentItem(with: nil)
        loadedAssetID = nil
        isPlaying = false
        isTimelinePlayback = true
        duration = max(0, build.duration)
        canPlay = duration > 0

        guard canPlay else {
            currentTime = 0
            return
        }

        let item = AVPlayerItem(asset: build.composition)
        item.videoComposition = build.videoComposition
        item.audioMix = build.audioMix
        player.replaceCurrentItem(with: item)
        seek(to: timelineTime)

        if autoplay {
            play()
        }
    }

    func prepareForTimelineRebuild() {
        resetSkimPipeline(cancelPendingSeek: true)
        player.pause()
        isPlaying = false
        canPlay = false
        isTimelinePlayback = true
    }

    func togglePlayback() {
        guard canPlay else { return }

        if isPlaying {
            pause()
            return
        }

        if duration > 0,
           currentTime >= duration - 0.05 {
            seek(to: 0)
        }
        play()
    }

    func play() {
        guard canPlay else { return }
        resetSkimPipeline(cancelPendingSeek: false)
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func seekToStart() {
        seek(to: 0)
    }

    func seekToEnd() {
        guard duration > 0 else { return }
        seek(to: duration)
        pause()
    }

    func seek(to proposedTime: TimeInterval) {
        guard canPlay, proposedTime.isFinite else { return }

        resetSkimPipeline(cancelPendingSeek: true)
        let safeTime = duration > 0
            ? min(duration, max(0, proposedTime))
            : max(0, proposedTime)

        exactSeekGeneration &+= 1
        let generation = exactSeekGeneration
        isExactSeeking = true
        player.seek(
            to: CMTime(seconds: safeTime, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.exactSeekGeneration == generation else { return }
                self.isExactSeeking = false
            }
        }
        currentTime = safeTime
    }

    /// Coalesced seeking for timeline hover previews. While one frame is being
    /// decoded, mouse updates replace one pending target instead of creating a
    /// queue of stale seeks.
    func skim(to proposedTime: TimeInterval) {
        guard canPlay, proposedTime.isFinite else { return }

        let safeTime = duration > 0
            ? min(duration, max(0, proposedTime))
            : max(0, proposedTime)

        player.pause()
        isPlaying = false
        isSkimSeeking = true
        pendingSkimTime = safeTime
        performPendingSkimIfNeeded()
    }

    private func performPendingSkimIfNeeded() {
        guard !isSkimSeekInFlight,
              let targetTime = pendingSkimTime else { return }

        pendingSkimTime = nil
        isSkimSeekInFlight = true
        let generation = skimSeekGeneration
        let tolerance = CMTime.zero

        player.seek(
            to: CMTime(seconds: targetTime, preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        ) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self,
                      self.skimSeekGeneration == generation else { return }

                self.isSkimSeekInFlight = false
                if self.pendingSkimTime == nil {
                    if finished {
                        self.currentTime = targetTime
                    }
                    self.isSkimSeeking = false
                } else {
                    self.performPendingSkimIfNeeded()
                }
            }
        }
    }

    private func resetSkimPipeline(cancelPendingSeek: Bool) {
        if cancelPendingSeek {
            exactSeekGeneration &+= 1; isExactSeeking = false
        }
        let hadActiveSkim = isSkimSeekInFlight
            || pendingSkimTime != nil
            || isSkimSeeking
        skimSeekGeneration &+= 1
        pendingSkimTime = nil
        isSkimSeekInFlight = false
        isSkimSeeking = false
        if cancelPendingSeek, hadActiveSkim {
            player.currentItem?.cancelPendingSeeks()
        }
    }

    var timecode: String { TimelineTime.timecode(for: currentTime) }

    private func updatePlaybackState(at time: CMTime) {
        let seconds = time.seconds
        if seconds.isFinite, !isSkimSeekInFlight, !isExactSeeking {
            let newTime = max(0, seconds)
            if currentTime != newTime { currentTime = newTime }
        }

        if let itemDuration = player.currentItem?.duration.seconds,
           itemDuration.isFinite,
           itemDuration > 0 {
            if duration != itemDuration { duration = itemDuration }
        }

        let playing = player.rate > 0 || player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        if isPlaying != playing { isPlaying = playing }
    }
}

struct MediaPreviewView: View {
    let asset: MediaAsset?
    @ObservedObject var playback: MediaPlaybackController
    let clipTransform: ClipTransform
    let timelineReferenceTransform: ClipTransform?

    init(
        asset: MediaAsset?,
        playback: MediaPlaybackController,
        clipTransform: ClipTransform = .identity,
        timelineReferenceTransform: ClipTransform? = nil
    ) {
        self.asset = asset
        self.playback = playback
        self.clipTransform = clipTransform
        self.timelineReferenceTransform = timelineReferenceTransform
    }

    var body: some View {
        GeometryReader { geometry in
            let effectiveTransform = displayTransform(in: geometry.size)
            ZStack {
                Color.black

                Group {
                    if playback.isTimelinePlayback {
                        NativeVideoSurface(player: playback.player)
                    } else if let asset {
                        preview(for: asset)
                    } else {
                        emptyPreview
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(effectiveTransform.scale)
                .rotationEffect(
                    .degrees(effectiveTransform.rotationDegrees)
                )
                .offset(
                    x: effectiveTransform.positionX * geometry.size.width,
                    y: effectiveTransform.positionY * geometry.size.height
                )
                .opacity(effectiveTransform.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear {
            playback.pause()
        }
    }

    private func displayTransform(in size: CGSize) -> ClipTransform {
        if playback.isTimelinePlayback {
            guard let reference = timelineReferenceTransform else { return .identity }
            return clipTransform.relative(to: reference, width: size.width, height: size.height)
        }
        guard let asset,
              asset.kind == .video || asset.kind == .image else {
            return .identity
        }
        return clipTransform
    }

    @ViewBuilder
    private func preview(for asset: MediaAsset) -> some View {
        switch asset.kind {
        case .image:
            if let image = NSImage(contentsOf: asset.url) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                unavailablePreview(for: asset)
            }

        case .video:
            NativeVideoSurface(player: playback.player)

        case .audio:
            VStack(spacing: 14) {
                Image(systemName: "waveform")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(AppTheme.accent)

                Text(asset.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)

                Text("AUDIO PREVIEW")
                    .font(.system(size: 9, weight: .medium))
                    .tracking(1.8)
                    .foregroundStyle(AppTheme.textMuted)
            }

        case .unsupported:
            unavailablePreview(for: asset)
        }
    }

    private var emptyPreview: some View {
        VStack(spacing: 7) {
            Image(systemName: "rectangle.dashed")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(AppTheme.textMuted)

            Text("DIRECT MANIPULATION CANVAS")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppTheme.textMuted)

            Text("SELECT  •  MOVE  •  DRAW  •  REFINE")
                .font(.system(size: 9))
                .tracking(2)
                .foregroundStyle(AppTheme.textMuted)
        }
    }

    private func unavailablePreview(for asset: MediaAsset) -> some View {
        VStack(spacing: 8) {
            Image(systemName: asset.icon)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(AppTheme.textMuted)

            Text(asset.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)

            Text("PREVIEW UNAVAILABLE")
                .font(.system(size: 9))
                .tracking(1.6)
                .foregroundStyle(AppTheme.textMuted)
        }
    }
}
