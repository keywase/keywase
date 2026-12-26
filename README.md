# Keywase

**An AI-native, local-first video editor for macOS** — built with SwiftUI, AVFoundation, CoreImage, and on-device multilingual speech transcription.

> **Professional capability + Direct control + AI speed + Reduced complexity**

---

## Vision

Keywase is built around **Task Parity, not Feature Parity**. Instead of replicating hundreds of legacy NLE menus or replacing the editor with a black-box chatbot, Keywase treats the user as the director and designer:

- **AI plans; the deterministic engine executes.** AI never clicks UI buttons or mutates state destructively.
- **Unified Command Layer.** Mouse, keyboard, text commands, and Sketch input flow into structured, editable, undoable operations.
- **Local-First & Privacy-Preserving.** Playback, compositing, silence detection, and multilingual transcription run locally on your Mac. Raw source media never leaves your device.

---

## Key Features

### 1. Non-Destructive Multi-Track Timeline
- Multi-track **Video**, **Audio**, and **Graphics** timeline with frame-accurate editing.
- **Dynamic lane solver** (`TimelineLaneLayout`) for overlapping audio and graphics layers with live drag previews and collision-aware reordering.
- Split, trim, gap creation, clip transforms, filmstrip thumbnails, audio waveforms, and unified chronological **Undo/Redo** across timeline and graphics (`EditorHistory`).

### 2. Unified Preview & 4K Export Pipeline
- Shared `AVFoundation` + `CoreImage` compositor (`TimelineCompositionBuilder`, `EditorVideoCompositor`) so timeline playback matches exported output.
- Supports clip transforms, still images, multi-source audio gain/mute mixing, **5 video effects**, **5 transitions**, and QuickTime `.mov` export up to **4K (3840×2160)**.

### 3. Sketch Studio & Editable Vector Motion Graphics
- Dedicated **Sketch Mode** (`SketchController`, `LowerThirdBuilder`) for drawing visual intent directly over video frames.
- **10 editable Lower Third designs** (*Editorial, Identity, Ribbon, Capsule, Monogram, Kinetic, Broadcast, Bracket, Ticket, Signature*) and **10 entrance/exit motion presets**.
- Graphics stay live, structured vector layers — never baked flat bitmaps or videos.

### 4. On-Device Multilingual Transcription (Arabic & English)
- Hybrid local transcription (`MultilingualTranscriptionEngine`): uses Apple on-device Speech for English and a local **WhisperKit** package (`Vendor/WhisperKit`) for Arabic and automatic multilingual detection with word-level timestamps.
- Safe 16 kHz PCM extraction via `AVAssetReader` with zero cloud upload for transcription.

### 5. Guardrailed AI Editorial Planning
- Multi-pass rough-cut planning (`AICommandController`, `AIEditPlan`) using local word timestamps, silence detections, and compressed representative frames.
- Deterministic safety guardrails prevent cutting through spoken words, cap destructive removals, enforce explicit user authorization before applying edits, and keep every AI edit undoable in a single step.
- API credentials are stored securely in **macOS Keychain** (`DeepSeekCredentialStore`) — never in project files.

### 6. Built-In Offline Sound Effects & Project Persistence
- **35 offline CC0 sound effects** (`SoundEffectLibrary`) bundled with provenance and credits.
- Versioned JSON project format (`KeywaseProject`, schema v6) with atomic autosave, corrupted-autosave backup recovery, and macOS security-scoped media bookmarks.

---

## Architecture

```text
Mouse · Keyboard · Command Bar · Sketch · AI Agent
                        │
                        ▼
        EditorCommand & Unified EditorHistory
                        │
                        ▼
         KeywaseProject (Source of Truth)
                        │
        ┌───────────────┴───────────────┐
        ▼                               ▼
TimelineCompositionBuilder     GraphicFrameRenderer
   & EditorVideoCompositor     (Vector + Motion Layers)
        │                               │
        └───────────────┬───────────────┘
                        ▼
       Real-Time Playback & 4K AVFoundation Export
```

### Repository Layout

| Path | Responsibility |
| --- | --- |
| `UI/` | Main `EditorView` workspace and `AppTheme` visual tokens |
| `keywase/EditorCore/` | `EditorCommand`, `EditorHistory`, `SketchController`, `SketchDocument`, `LowerThirdBuilder`, silence detection & range removal |
| `keywase/Timeline/` | `EditorTimelineController`, `EditorTimelineView`, dynamic lane layout, filmstrip/waveform rendering, video styles |
| `keywase/Playback/` | `TimelineCompositionBuilder`, `EditorVideoCompositor`, `GraphicFrameRenderer`, `TimelineExportController` |
| `keywase/Transcription/` | `TranscriptController` and hybrid Apple Speech + local `WhisperKit` transcription engine |
| `keywase/AI/` | Provider-neutral `AIEditPlan`, `AIClipAnalyzer`, `AICommandController`, Keychain credential store, agent client |
| `keywase/Media/` | Media asset resolution, native video surfaces, and built-in offline `SoundEffectLibrary` |
| `keywase/Project/` | Versioned `KeywaseProject` model, autosave, and `ProjectFileStore` |
| `keywase/Components/` | Modular SwiftUI panels, inspector, transport controls, Sketch canvas, and AI command bar |
| `Vendor/WhisperKit/` | Local Swift Package dependency for on-device multilingual Whisper transcription |
| `keywaseTests/` | Swift Testing unit tests (timeline composition, reorder, transcript, sketch, AI planner) |
| `AuditChecks/` | Standalone headless verification suite (`AuditChecks/run.sh`) |

---

## Getting Started

### Requirements
- **macOS** on Apple Silicon (project deployment target: macOS 26.5, Swift / Xcode)
- **Xcode** with macOS SDK installed

### Build & Run
1. Clone the repository:
   ```bash
   git clone https://github.com/keywase/keywase.git
   cd keywase
   ```
2. Open the Xcode project:
   ```bash
   open keywase.xcodeproj
   ```
3. Select the **`keywase`** scheme and press **`⌘R`** to build and run.

> **Note on AI features:** Core editing, timeline, Sketch Studio, sound effects, local transcription, and 4K export work offline without any API key. To use cloud AI editorial planning, add an API key via the key button in the in-app command bar (stored locally in macOS Keychain).

### Running Tests
- **Xcode Unit Tests:** Press **`⌘U`** in Xcode to run `keywaseTests`.
- **Headless Engine & Render Verification:**
  ```bash
  ./AuditChecks/run.sh
  ```

---

## Product Reference & Principles

Detailed product philosophy, UX principles, and architecture guidelines (written in Arabic):
- [`KEYWASE_REFERENCE.md`](./KEYWASE_REFERENCE.md)
- [`KEYWASE_BUILDING_PRINCIPLES.md`](./KEYWASE_BUILDING_PRINCIPLES.md)

---

## Third-Party Credits

- **WhisperKit** — Local Swift transcription dependency under MIT License (`Vendor/WhisperKit/LICENSE` and `Vendor/WhisperKit/NOTICES`).
- **Sound Effects** — Bundled offline sound effects are Creative Commons Zero (`CC0 1.0`). Full source provenance is listed in `keywase/Resources/SoundEffects/KW_SFX_CREDITS.txt` and `keywase/Resources/SoundEffects/EDITOR_SFX_CREDITS.txt`.

---

## License & Rights

**All Rights Reserved.**  
This repository is currently public for project review, demonstration, and evaluation purposes only. No license is granted to copy, redistribute, or use this codebase commercially without explicit permission from the author.
