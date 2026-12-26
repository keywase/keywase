# Keywase

**A native macOS video editor with a multitrack timeline, on-device transcription, and motion graphics you can sketch over a paused frame.**

![Keywase editing a mountain interview with four source clips, the guest’s name on the Graphics track, a sound cue on the Audio track, and the clip inspector open](./docs/screenshots/workspace.jpg)

**Working prototype** · Apple silicon · macOS 26.5+ · SwiftUI · AVFoundation · Core Image

[Walk through an edit](#cut-an-interview) · [Build on macOS](#build-on-macos) · [How it works](#code-guide) · [Run the checks](#verification)

## Choosing the right cut

An interview guest pauses before answering. The waveform shows a gap. The transcript tells you what they said. Play the moment back and you can hear whether the pause adds weight to the answer.

Keywase brings those three views of the same moment together. Click a phrase to cue playback, audition a suggested cut, and decide which pauses to keep. You can make several cuts in one pass and still adjust a single join by hand.

For a title, the quickest way to explain where a name belongs is to draw a box over the shot. Keywase can use that layout to build a title whose text, shapes, animation, and timing you can revise separately. If the guest asks for a new job title the day before delivery, you can correct the wording and keep the animation you already timed.

## Cut an interview

The screenshots follow a sample interview called *Interview.mov* and three mountain cutaways. They were captured in the running macOS app. The fictional interview uses AI-generated stills and synthesized speech.

### 1. Find a line by ear and by text

Import the recording in **Media**, right-click it, and choose **Add to Video**. Select the clip, open **Captions**, choose **English**, and click **Transcribe Media**. Click a segment to jump to the corresponding moment in the recording.

![Captions shows the English transcript in timecoded segments beside the interview, with the current phrase highlighted](./docs/screenshots/transcript.jpg)

In this take, select *“could barely see the valley”* in the transcript. Listen to how the guest leads into the next thought. That gives you a reference for reviewing the pauses.

### 2. Listen before closing a gap

Select the interview clip and choose **Silence → Analyze Selected Clip**. Adjust the level threshold, minimum pause, and speech padding. Use **Listen** to hear the edges of each proposed removal.

<p align="center">
  <img src="./docs/screenshots/silence.jpg" width="560" alt="Review silence cuts showing three proposed ranges, 3.88 seconds selected, and a Listen button for each cut">
</p>

The detector found **three intervals totaling 3.88 seconds** in this recording. It measures audio level, so it can flag a quiet word or miss a pause under music. Uncheck any interval you want to keep. Applying the selection closes those gaps across video, audio, and graphics together. One **Undo** restores the batch.

### 3. Place a name card over the shot

Park the playhead where the guest first speaks. Click the pencil above the viewer to enter **Sketch Mode**. The guide occupies the right side of this frame, leaving room over the mountains on the left.

![Sketch Mode with a pen, shapes, arrow and text tools above the video and a row of lower third designs below it](./docs/screenshots/studio.jpg)

Draw one rectangle to set the position and proportions. An optional line marks an accent. Open **Lower Thirds** and enable **Use sketch layout** to use that geometry. For this interview, we chose **Identity Card** from the ten presets, entered the guest’s name and role, and kept the preset layout.

<p align="center">
  <img src="./docs/screenshots/titles.jpg" width="740" alt="Lower Third Library with ten designs and Identity Card selected for Elias Hart, Mountain Guide">
</p>

Choose **Add to Graphics**. The title gets its own timeline item. Select it to edit the name, description, accent color, type, and motion. Drag its edge to end the card before the next shot.

![Keywase’s title inspector showing editable text and styling for the selected graphic, with its duration visible above the video track](./docs/screenshots/hero.jpg)

### 4. Time a sound cue

Place the playhead at the start of the name card. Open **Audio**, preview an effect, and click **+** to add it at that position. The short block under the interview is a separate audio clip. Adjust its gain and timing while listening to the speaker.

![Audio panel showing the built-in sound library, the interview waveform, the title, and a short cue underneath](./docs/screenshots/sound.jpg)

### 5. Save the project and export the movie

Save a `.keywase` project to keep the edit decisions, graphic layers, and media references. Keep the original media accessible when moving a project. Use **Export** to create a QuickTime `.mov` for playback.

![A frame from the exported QuickTime movie with the guest’s finished lower third over the mountain interview](./docs/screenshots/export.jpg)

*Frame from the demo export. The 28.88-second movie contains 3840 × 2160 H.264 video and AAC audio. The source shots were 1280 × 720. Keywase rendered them and the title on the 4K project canvas.*

## On-device speech recognition

Editing, playback, silence analysis, graphics, and movie export run locally. You can complete the walkthrough without an account or API key.

| Speech setting | How Keywase transcribes your recording |
| --- | --- |
| English | Uses Apple’s on-device speech recognition where available, with WhisperKit as a fallback. |
| Arabic | Uses the multilingual WhisperKit model on your Mac. |
| Auto Detect | Uses the local multilingual model to identify the spoken language. |

The first transcription may need a network connection to download model files. [Transcription](./keywase/Transcription/) processes the recording locally. You can review the [speech engine selection](./keywase/Transcription/MultilingualTranscriptionEngine.swift) in Swift.

## Editing controls

| Task | Available controls |
| --- | --- |
| Assemble a sequence | Import video, audio, and stills. Split, trim, reorder, and zoom into the timeline. Filmstrips and waveforms help align edits. |
| Refine a shot | Change position, scale, rotation, and opacity. Choose from five video effects and five transitions. |
| Animate a graphic | Use grouped text and shapes, ten lower third designs, and ten motion presets with entrance and exit timing. |
| Mix audio | Layer audio clips, adjust gain, mute a clip, and choose from 35 bundled effects. |
| Recover an edit | Undo and redo across media and graphics, save named projects, and recover from local autosaves. |

## Experiments to try

| Experiment | How to evaluate it |
| --- | --- |
| Speech timing | Record the same short passage in Arabic and English. Compare transcript timestamps to the first audible word, especially around pauses. |
| Silence detection | Mark the pauses you would keep by ear. Compare them with the detector’s suggestions, then repeat with background sound under the dialogue. |
| Editable graphics | Change a guest’s description after saving and reopening the project. Check that the chosen design, entrance, and end frame survive the change. |

## Build on macOS

Use an Apple silicon Mac with **macOS 26.5 or later** and Xcode with a compatible macOS SDK. The project references the local Swift package in [Vendor/WhisperKit](./Vendor/WhisperKit/).

```bash
git clone https://github.com/keywase/keywase.git
cd keywase
open keywase.xcodeproj
```

Select the **keywase** scheme, choose **My Mac**, and press **⌘R**. For a first run, try importing a clip, splitting it, undoing the split, and exporting a short movie.

## Code guide

Start with [EditorView.swift](./UI/EditorView.swift) to see how the SwiftUI workspace coordinates the viewer, timeline, and inspector.

| Follow a change | Where to look |
| --- | --- |
| Move a clip and undo it | [Timeline](./keywase/Timeline/) handles placement and track layout. [EditorCommand](./keywase/EditorCore/EditorCommand.swift) applies edits to timeline state. [EditorHistory](./keywase/EditorCore/EditorHistory.swift) records undo and redo across media and graphics. |
| Turn a sketch into a title | [SketchLayoutIntent](./keywase/EditorCore/SketchLayoutIntent.swift) recognizes a box and an optional line. [LowerThirdBuilder](./keywase/EditorCore/LowerThirdBuilder.swift) builds grouped elements. [GraphicFrameRenderer](./keywase/Playback/GraphicFrameRenderer.swift) draws them at playback time. |
| Review a pause | [SilenceDetection](./keywase/EditorCore/SilenceDetection.swift) finds quiet ranges. [SilenceRemovalView](./keywase/Components/SilenceRemovalView.swift) handles listening and selection. [TimelineRangeRemoval](./keywase/EditorCore/TimelineRangeRemoval.swift) maps the chosen cuts across tracks. |
| Reopen a project | [KeywaseProject](./keywase/Project/KeywaseProject.swift) stores versioned project data and media bookmarks. [ProjectFileStore](./keywase/Project/ProjectFileStore.swift) handles reads, writes, and recovery checkpoints. |
| Compare preview with export | [TimelineCompositionBuilder](./keywase/Playback/TimelineCompositionBuilder.swift) assembles the composition. [EditorVideoCompositor](./keywase/Playback/EditorVideoCompositor.swift) renders frames. [TimelineExportController](./keywase/Playback/TimelineExportController.swift) writes the movie. |

## Verification

Press **⌘U** in Xcode to run the [test suite](./keywaseTests/). For the standalone editing and rendering checks, run this command at the repository root with Xcode selected as the active developer directory.

```bash
bash AuditChecks/run.sh
```

The [script](./AuditChecks/run.sh) compiles a separate Swift executable for `arm64-apple-macos26.5`. It prints the temporary output directory under `RESULTS`. The [render checks](./AuditChecks/RenderChecks.swift) export real movies and inspect frames and audio levels, including a 4K export with Arabic and English graphics.

### Test results for this build

On the build shown above, the standalone checks passed, including rendering, audio mixing, ripple edits, undo, and 4K export. The app also completed a manual export of the sample project.

**Known issue** · 18 of 19 unit tests passed on this build. The [timeline reorder test](./keywaseTests/TimelineReorderTests.swift) for inserting a clip into an existing gap failed. To reproduce the issue, run the following command.

```bash
xcodebuild test -project keywase.xcodeproj -scheme keywase \
  -destination 'platform=macOS,arch=arm64' \
  -only-testing:keywaseTests/TimelineReorderTests
```

## Third-party credits

- **WhisperKit** provides multilingual transcription. See the [MIT license](./Vendor/WhisperKit/LICENSE) and [third-party notices](./Vendor/WhisperKit/NOTICES).
- **Sound effects** are distributed under CC0 1.0. The [original collection](./keywase/Resources/SoundEffects/KW_SFX_CREDITS.txt) and [editor collection](./keywase/Resources/SoundEffects/EDITOR_SFX_CREDITS.txt) list their sources.

## License and rights

**All Rights Reserved.**

This repository is currently public for project review, demonstration, and evaluation purposes only. No license is granted to copy, redistribute, or use this codebase commercially without explicit permission from the author.
