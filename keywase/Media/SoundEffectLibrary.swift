import Foundation

struct BuiltInSound: Identifiable, Equatable {
    let id: String
    let name: String
    let category: String
    let sourceFile: String
    let pack: String
    var resourceName: String { "kw_sfx_" + id }
    var url: URL? {
        Bundle.main.url(forResource: resourceName, withExtension: "wav")
            ?? Bundle.main.url(forResource: resourceName, withExtension: "wav", subdirectory: "SoundEffects")
    }
}

enum SoundEffectLibrary {
    // Never change the audible file associated with a saved ID.
    static let originalSounds: [BuiltInSound] = [
        .init(id: "sweep", name: "Scroll Whoosh", category: "Transitions", sourceFile: "scroll_001", pack: "interface"),
        .init(id: "sweep-wide", name: "Wide Sweep", category: "Transitions", sourceFile: "scroll_003", pack: "interface"),
        .init(id: "rise", name: "Expand", category: "Transitions", sourceFile: "maximize_001", pack: "interface"),
        .init(id: "fall", name: "Contract", category: "Transitions", sourceFile: "minimize_001", pack: "interface"),
        .init(id: "click", name: "Soft Click", category: "Motion", sourceFile: "click_001", pack: "interface"),
        .init(id: "tick", name: "Precise Tick", category: "Motion", sourceFile: "tick_001", pack: "interface"),
        .init(id: "pop", name: "Drop Pop", category: "Motion", sourceFile: "drop_001", pack: "interface"),
        .init(id: "pluck", name: "Pluck", category: "Motion", sourceFile: "pluck_001", pack: "interface"),
        .init(id: "switch", name: "Switch", category: "Motion", sourceFile: "switch_001", pack: "interface"),
        .init(id: "glitch", name: "Digital Glitch", category: "Motion", sourceFile: "glitch_001", pack: "interface"),
        .init(id: "confirm", name: "Confirmation", category: "Signals", sourceFile: "confirmation_001", pack: "interface"),
        .init(id: "alert", name: "Alert", category: "Signals", sourceFile: "error_002", pack: "interface"),
        .init(id: "glass", name: "Glass Ping", category: "Signals", sourceFile: "glass_001", pack: "interface"),
        .init(id: "bong", name: "Soft Bong", category: "Signals", sourceFile: "bong_001", pack: "interface"),
        .init(id: "impact", name: "Light Impact", category: "Impacts", sourceFile: "impactGeneric_light_000", pack: "impact"),
        .init(id: "thump", name: "Soft Thump", category: "Impacts", sourceFile: "impactSoft_heavy_000", pack: "impact"),
        .init(id: "punch", name: "Punch Hit", category: "Impacts", sourceFile: "impactPunch_heavy_000", pack: "impact"),
        .init(id: "wood", name: "Wood Knock", category: "Impacts", sourceFile: "impactWood_medium_000", pack: "impact"),
        .init(id: "metal", name: "Metal Hit", category: "Impacts", sourceFile: "impactMetal_heavy_000", pack: "impact"),
        .init(id: "bell", name: "Bell Accent", category: "Signals", sourceFile: "impactBell_heavy_000", pack: "impact")
    ]
    static let editingAdditions: [BuiltInSound] = [
        .init(id: "edit-whoosh", name: "Stereo Whoosh", category: "Whooshes", sourceFile: "701104 — xkeril", pack: "freesound-cc0"),
        .init(id: "edit-whoosh-fast", name: "Fast Whoosh", category: "Whooshes", sourceFile: "400372 — Psykoosiossi", pack: "freesound-cc0"),
        .init(id: "edit-whoosh-reverse", name: "Reverse Whoosh", category: "Whooshes", sourceFile: "701104 — xkeril (reversed)", pack: "freesound-cc0"),
        .init(id: "edit-swish", name: "Short Swish", category: "Whooshes", sourceFile: "400372 — Psykoosiossi (1.25× speed)", pack: "freesound-cc0"),
        .init(id: "edit-noise-sweep", name: "Noise Sweep", category: "Whooshes", sourceFile: "262014 — ondrosik", pack: "freesound-cc0"),
        .init(id: "edit-downlifter", name: "Downlifter", category: "Whooshes", sourceFile: "482146 — reathance", pack: "freesound-cc0"),
        .init(id: "edit-riser", name: "Cinematic Riser", category: "Risers", sourceFile: "676333 — InMotionAudio", pack: "freesound-cc0"),
        .init(id: "edit-riser-impact", name: "Riser + Impact", category: "Risers", sourceFile: "511876 — AudioPapkin", pack: "freesound-cc0"),
        .init(id: "edit-reverse-cymbal", name: "Reverse Cymbal", category: "Risers", sourceFile: "23127 — John Rayson", pack: "freesound-cc0"),
        .init(id: "edit-impact", name: "Cinematic Boom", category: "Impacts", sourceFile: "816376 — harrisonlace", pack: "freesound-cc0"),
        .init(id: "edit-impact-short", name: "Short Impact", category: "Impacts", sourceFile: "757898 — AudioPapkin", pack: "freesound-cc0"),
        .init(id: "edit-sub-drop", name: "Sub Drop", category: "Impacts", sourceFile: "475005 — AlexLane", pack: "freesound-cc0"),
        .init(id: "edit-pop-02", name: "Pop 02", category: "Pops", sourceFile: "drop_003", pack: "interface"),
        .init(id: "edit-pop-03", name: "Pop 03", category: "Pops", sourceFile: "drop_004", pack: "interface"),
        .init(id: "edit-click-02", name: "Click 02", category: "Clicks", sourceFile: "click_003", pack: "interface")
    ]
    static let sounds = originalSounds + editingAdditions
    // A shortcut to the editing use cases; not a claim that these recordings are trending.
    static let editingEssentials = editingAdditions + originalSounds.filter {
        ["click", "tick", "pop", "pluck", "switch"].contains($0.id)
    }
    static func sound(id: String) -> BuiltInSound? { sounds.first { $0.id == id } }
}
