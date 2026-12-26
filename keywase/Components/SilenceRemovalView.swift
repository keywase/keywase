import AVFoundation
import Combine
import SwiftUI

struct SilenceReviewRequest: Identifiable {
    let id = UUID()
    let projectID: UUID
    let clip: TimelineClip
    let media: MediaAsset
    let timeline: TimelineProjectState
    let graphics: SketchDocument
}

struct SilenceRemovalButton: View {
    @ObservedObject var timeline: EditorTimelineController
    let action: () -> Void
    var body: some View {
        Button(action: action) { Label("Silence", systemImage: "waveform.badge.minus") }
            .buttonStyle(.bordered).controlSize(.small)
            .disabled(timeline.selectedClip == nil)
            .help(timeline.selectedClip == nil ? "Select a dialogue clip to review silence cuts" : "Review silence cuts in selected clip")
    }
}

@MainActor final class SilenceReviewModel: ObservableObject {
    @Published var progress = 0.0
    @Published var isAnalyzing = false
    @Published var hasResult = false
    @Published var ranges: [SilenceRange] = []
    @Published var selected: Set<Double> = []
    @Published var error: String?
    @Published var listening: Double?
    private var worker: Task<[SilenceRange], Error>?
    private var requestID: UUID?
    private var player: AVPlayer?
    private var listeningTask: Task<Void, Never>?

    func analyze(_ request: SilenceReviewRequest, settings: SilenceSettings) {
        cancel(); hasResult = false; ranges = []; selected = []; error = nil; progress = 0
        isAnalyzing = true
        let id = UUID(); requestID = id
        let url = request.media.url, clip = request.clip
        let report: @Sendable (Double) async -> Void = { [weak self] value in
            await self?.updateProgress(value, id: id)
        }
        let worker = Task.detached(priority: .userInitiated) {
            try await SilenceAnalyzer.analyze(url: url, clip: clip, settings: settings, progress: report)
        }
        self.worker = worker
        Task { [weak self] in
            do {
                let result = try await worker.value
                guard let self, self.requestID == id else { return }
                self.ranges = result; self.selected = Set(result.map(\.id)); self.hasResult = true
                self.isAnalyzing = false; self.worker = nil
            } catch {
                guard let self, self.requestID == id else { return }
                self.isAnalyzing = false; self.worker = nil
                if !(error is CancellationError) { self.error = error.localizedDescription }
            }
        }
    }
    private func updateProgress(_ value: Double, id: UUID) {
        if requestID == id { progress = value }
    }
    func cancel() {
        requestID = nil; worker?.cancel(); worker = nil; isAnalyzing = false; stopListening()
    }
    func invalidate() { cancel(); hasResult = false; ranges = []; selected = []; error = nil }
    func stopListening() { listeningTask?.cancel(); listeningTask = nil; player?.pause(); player = nil; listening = nil }
    func listen(_ range: SilenceRange, request: SilenceReviewRequest) {
        stopListening()
        let start = max(request.clip.sourceStartTime, range.start - request.clip.startTime + request.clip.sourceStartTime - 0.35)
        let end = min(request.clip.sourceStartTime + request.clip.duration,
                      range.end - request.clip.startTime + request.clip.sourceStartTime + 0.35)
        let player = AVPlayer(url: request.media.url); self.player = player; listening = range.id
        listeningTask = Task { [weak self] in
            let finished = await player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            guard finished, !Task.isCancelled else { return }
            player.play()
            // Poll actual media time, not wall time: buffering must not truncate audition.
            while !Task.isCancelled, player.currentTime().seconds < end {
                do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
                if player.currentItem?.status == .failed { break }
            }
            guard !Task.isCancelled else { return }
            self?.stopListening()
        }
    }
}

struct SilenceRemovalView: View {
    @Environment(\.dismiss) private var dismiss
    let request: SilenceReviewRequest
    let apply: ([SilenceRange]) -> Void
    @StateObject private var model = SilenceReviewModel()
    @State private var settings = SilenceSettings()
    private var chosen: [SilenceRange] { model.ranges.filter { model.selected.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Review silence cuts").font(.title3.weight(.semibold))
                    Text(request.clip.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Button("Cancel") { model.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Local audio analysis · originals stay untouched")
                .font(.callout).foregroundStyle(AppTheme.Creative.accent)
            HStack(spacing: 18) {
                setting("Quiet below", value: $settings.thresholdDB, range: -60 ... -20, suffix: "dBFS")
                setting("Minimum pause", value: $settings.minimumSilence, range: 0.3...2, suffix: "s")
                setting("Speech padding", value: $settings.padding, range: 0.08...0.4, suffix: "s")
            }.disabled(model.isAnalyzing)
            Text("Detects quiet audio, not words. Music/noise may hide pauses; quiet speech may be flagged. Listen before applying. Cuts ripple ALL tracks, including music and graphics, to keep sync.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.isAnalyzing {
                ProgressView(value: model.progress)
                Text("Analyzing \(Int(model.progress * 100))%…").font(.caption)
                Button("Stop analysis") { model.cancel() }
            } else {
                Button(model.hasResult ? "Analyze Again" : "Analyze Selected Clip") { model.analyze(request, settings: settings) }
                    .buttonStyle(.borderedProminent).tint(AppTheme.accent)
            }
            if let error = model.error { Text(error).foregroundStyle(.red).font(.callout) }
            if model.hasResult {
                HStack {
                    Text("\(chosen.count) cuts · \(String(format: "%.2f", chosen.reduce(0) { $0 + $1.duration })) s removed")
                    Spacer()
                    Button("Select all") { model.selected = Set(model.ranges.map(\.id)) }
                    Button("None") { model.selected = [] }
                }.font(.caption)
                if model.ranges.isEmpty { Text("No pauses meet these settings. Nothing will be changed.").font(.callout) }
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(model.ranges) { range in
                            HStack {
                                Toggle(isOn: Binding(get: { model.selected.contains(range.id) }, set: {
                                    if $0 { model.selected.insert(range.id) } else { model.selected.remove(range.id) }
                                })) {
                                    Text("\(TimelineTime.timecode(for: range.start)) – \(TimelineTime.timecode(for: range.end))")
                                        .font(.system(size: 12, design: .monospaced))
                                }
                                Spacer()
                                Button(model.listening == range.id ? "Stop" : "Listen ±0.35s") {
                                    if model.listening == range.id { model.stopListening() }
                                    else { model.listen(range, request: request) }
                                }
                            }.padding(8).background(AppTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }.frame(maxHeight: .infinity)
            } else { Spacer(minLength: 0) }
            HStack {
                Text("One undo restores all affected tracks.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Apply \(chosen.count) Cuts") {
                    model.cancel(); apply(chosen); dismiss()
                }.buttonStyle(.borderedProminent).tint(AppTheme.accent)
                    .disabled(chosen.isEmpty || model.isAnalyzing || !model.hasResult)
            }
        }
        .padding(24).frame(width: 690, height: 560)
        .background(AppTheme.background).foregroundStyle(AppTheme.textPrimary)
        .onChange(of: settings) { _, _ in model.invalidate() }
        .onDisappear { model.cancel() }
    }

    private func setting(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption)
            Slider(value: value, in: range)
            Text("\(String(format: suffix == "s" ? "%.2f" : "%.0f", value.wrappedValue)) \(suffix)")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}
