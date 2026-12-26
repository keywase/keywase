import AVFoundation
import Combine
import SwiftUI

@MainActor final class SoundAudition: ObservableObject {
    @Published private(set) var playingID: String?
    @Published private(set) var error: String?
    private var player: AVAudioPlayer?
    private var completion: Task<Void, Never>?

    func toggle(_ sound: BuiltInSound) {
        if playingID == sound.id { stop(); return }
        stop(); error = nil
        guard let url = sound.url else { error = "Sound resource missing. Rebuild the app."; return }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.volume = 0.7
            guard player.play() else { throw CocoaError(.fileReadCorruptFile) }
            self.player = player; playingID = sound.id
            completion = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(player.duration + 0.05)) } catch { return }
                self?.stop()
            }
        } catch { self.error = "Cannot preview this sound: \(error.localizedDescription)" }
    }
    func stop() { completion?.cancel(); completion = nil; player?.stop(); player = nil; playingID = nil }
}

struct SoundEffectsPanel: View {
    let onAdd: (BuiltInSound) -> Void
    @StateObject private var audition = SoundAudition()
    @State private var search = ""
    @State private var category = "All"
    @State private var collection = "All"
    private var selectedCollection: [BuiltInSound] {
        switch collection {
        case "Editing": SoundEffectLibrary.editingEssentials
        case "Original": SoundEffectLibrary.originalSounds
        default: SoundEffectLibrary.sounds
        }
    }
    private var categories: [String] { ["All"] + Set(selectedCollection.map(\.category)).sorted() }
    private var filtered: [BuiltInSound] {
        selectedCollection.filter {
            (category == "All" || $0.category == category)
                && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                    || $0.category.localizedCaseInsensitiveContains(search))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("SOUND LIBRARY · \(SoundEffectLibrary.sounds.count)").font(AppTheme.Typography.section).foregroundStyle(AppTheme.textSecondary)
            Text("Preview, then + to add at the white playhead.")
                .font(AppTheme.Typography.detail).foregroundStyle(AppTheme.textMuted)
            TextField("Search sounds", text: $search).textFieldStyle(.roundedBorder)
            Picker("Collection", selection: $collection) {
                Text("All sounds · 35").tag("All")
                Text("Editing essentials · 20").tag("Editing")
                Text("Original library · 20").tag("Original")
            }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
                .onChange(of: collection) { _, _ in category = "All" }
            Picker("Category", selection: $category) {
                ForEach(categories, id: \.self) { Text($0).tag($0) }
            }.labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
            if let error = audition.error { Text(error).font(.caption).foregroundStyle(.red) }
            if filtered.isEmpty { Text("No sounds match. Try another search.").font(.caption).foregroundStyle(.secondary) }
            ForEach(filtered) { sound in
                HStack(spacing: 8) {
                    Button { audition.toggle(sound) } label: {
                        Image(systemName: audition.playingID == sound.id ? "stop.fill" : "play.fill")
                            .frame(width: 26, height: 30)
                    }.buttonStyle(.plain).help("Preview \(sound.name) · \(sound.sourceFile)")
                        .accessibilityLabel("Preview \(sound.name)")
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sound.name).font(.system(size: 11, weight: .medium))
                        Text(sound.category).font(.system(size: 10)).foregroundStyle(AppTheme.textMuted)
                    }
                    Spacer(minLength: 0)
                    Button { audition.stop(); onAdd(sound) } label: {
                        Image(systemName: "plus").frame(width: 26, height: 30)
                    }.buttonStyle(.plain).help("Add \(sound.name) at playhead")
                        .accessibilityLabel("Add \(sound.name) at playhead")
                }.padding(6).background(AppTheme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 6))
            }
            Link("Sounds by Kenney · CC0", destination: URL(string: "https://kenney.nl/assets/interface-sounds")!)
                .font(.caption).foregroundStyle(AppTheme.textSecondary)
            Link("Editing sounds · Freesound / MixClap · CC0", destination: URL(string: "https://www.mixclap.com/en/blog/transition-sound-effects")!)
                .font(.caption).foregroundStyle(AppTheme.textSecondary)
        }
        .onDisappear { audition.stop() }
    }
}
