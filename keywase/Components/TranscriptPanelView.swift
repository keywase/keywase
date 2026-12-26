import SwiftUI

struct TranscriptPanelView: View {
    @ObservedObject var controller: TranscriptController
    let media: MediaAsset?
    @ObservedObject var playback: MediaPlaybackController
    let onSeek: (TimeInterval) -> Void
    @Binding var selectedLanguage: TranscriptLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            panelHeading("TRANSCRIPT")

            if let media, supportsTranscription(media) {
                transcriptionControls(for: media)

                if let transcript = controller.transcript(for: media.id) {
                    transcriptContent(transcript)
                } else if !isWorking(media.id),
                          errorMessage(for: media.id) == nil {
                    emptyTranscript
                }
            } else {
                unavailableContent
            }
        }
    }

    private func transcriptionControls(for media: MediaAsset) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Language", selection: $selectedLanguage) {
                ForEach(TranscriptLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }
            .pickerStyle(.menu)
            .font(.system(size: 11))
            .onChange(of: selectedLanguage) { _, _ in
                controller.clearFailure(for: media.id)
            }

            if let phase = workingPhase(for: media.id) {
                HStack(spacing: 9) {
                    ProgressView()
                        .controlSize(.small)

                    Text(phase.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppTheme.textSecondary)

                    Spacer(minLength: 0)
                }
                .frame(height: 30)

                Button("Cancel") {
                    controller.cancel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AppTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(AppTheme.surfaceSecondary)
                .clipShape(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .appHoverHighlight(cornerRadius: 7, minimumHitSize: 30)
            } else {
                Button {
                    controller.transcribe(media, language: selectedLanguage)
                } label: {
                    Label(
                        controller.transcript(for: media.id) == nil
                            ? "Transcribe Media"
                            : "Transcribe Again",
                        systemImage: "waveform.badge.magnifyingglass"
                    )
                    .font(.system(size: 10, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.textPrimary)
                .background(AppTheme.accent)
                .clipShape(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .appHoverHighlight(cornerRadius: 7, minimumHitSize: 32)
            }

            Text("On-device • audio stays on this Mac")
                .font(.system(size: 9))
                .foregroundStyle(AppTheme.textMuted)

            if let errorMessage = errorMessage(for: media.id) {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 9))
                    .foregroundStyle(AppTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.surfaceSecondary)
                    .clipShape(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
            }
        }
    }

    private func transcriptContent(_ transcript: MediaTranscript) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                panelHeading("RESULT")

                Spacer()

                Text(transcript.localeIdentifier.uppercased())
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(AppTheme.textMuted)
            }

            ForEach(transcript.segments) { segment in
                transcriptRow(segment)
            }
        }
    }

    private func transcriptRow(_ segment: TranscriptSegment) -> some View {
        let isActive = playback.currentTime >= segment.startTime
            && playback.currentTime < segment.endTime

        return Button {
            onSeek(segment.startTime)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(TimelineTime.compactTimecode(for: segment.startTime))
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(
                        isActive ? AppTheme.accent : AppTheme.textMuted
                    )

                Text(segment.text)
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isActive
                    ? AppTheme.accent.opacity(0.12)
                    : AppTheme.surfaceSecondary
            )
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(
                        isActive
                            ? AppTheme.accent.opacity(0.55)
                            : AppTheme.divider,
                        lineWidth: 1
                    )
            }
            .clipShape(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .appHoverHighlight(cornerRadius: 7, minimumHitSize: 34)
    }

    private var emptyTranscript: some View {
        VStack(spacing: 8) {
            Image(systemName: "text.bubble")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(AppTheme.textMuted)

            Text("No transcript yet")
                .font(.system(size: 11, weight: .medium))

            Text("Transcribe the selected media to create searchable, time-linked text.")
                .font(.system(size: 9))
                .foregroundStyle(AppTheme.textMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    private var unavailableContent: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform.slash")
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(AppTheme.textMuted)

            Text(media == nil ? "Select media" : "No audio to transcribe")
                .font(.system(size: 11, weight: .medium))

            Text("Choose a video or audio file from Media or the Timeline.")
                .font(.system(size: 9))
                .foregroundStyle(AppTheme.textMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }

    private func panelHeading(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .semibold))
            .tracking(1.1)
            .foregroundStyle(AppTheme.textMuted)
    }

    private func supportsTranscription(_ media: MediaAsset) -> Bool {
        switch media.kind {
        case .video, .audio: true
        case .image, .unsupported: false
        }
    }

    private func isWorking(_ mediaID: MediaAsset.ID) -> Bool {
        workingPhase(for: mediaID) != nil
    }

    private func workingPhase(for mediaID: MediaAsset.ID) -> TranscriptionPhase? {
        guard case .working(let activeMediaID, let phase) = controller.state,
              activeMediaID == mediaID else {
            return nil
        }
        return phase
    }

    private func errorMessage(for mediaID: MediaAsset.ID) -> String? {
        guard case .failed(let failedMediaID, let message) = controller.state,
              failedMediaID == mediaID else {
            return nil
        }
        return message
    }
}

private extension TranscriptionPhase {
    var title: String {
        switch self {
        case .preparingLanguage: "Checking language…"
        case .downloadingLanguage: "Downloading language model…"
        case .preparingAudio: "Preparing audio…"
        case .transcribing: "Transcribing on device…"
        }
    }
}
