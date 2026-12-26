# Keywase

**A native macOS video editor with a multitrack timeline, on-device Arabic and English transcription, and optional AI rough cuts.**

You’re cutting an interview. The guest starts the same answer three times. You want the last take, the breath before it, and a name card that disappears just before the camera cuts away. In Keywase you can delegate the first pass, bring back two frames by hand, and draw the title’s position directly over the shot.

**Prototype** · macOS 26.5+ · Apple silicon · SwiftUI · AVFoundation · Core Image

[بالعربي](#بالعربي) · [First edit](#edit-an-interview) · [AI and privacy](#ai-and-privacy) · [Build](#build-on-macos) · [Code guide](#code-guide)

## بالعربي

**Keywase محرّر فيديو على الماك تقدر تجمع فيه بين الشغل اليدوي والرسم والأوامر المكتوبة داخل نفس المشروع.** نبيك تقدر تفوّض جزء من المونتاج للمساعد، وتمسك التفاصيل بيدك متى ما احتجت.

تخيّل إنك تسوي مونتاج لمقابلة، والضيف أعاد بداية الجواب ثلاث مرات. تقدر تضغط على الجملة في التفريغ النصّي عشان تسمعها في سياقها. وإذا طلبت من المساعد يقصّ المحاولات الزايدة، تقدر بعدها تضبط بداية اللقطة بيدك عشان ترجع الوقفة اللي عطت الجواب وزنه.

ولو تبي تعرّف بالضيف، ارسم مستطيل على الفيديو في المكان اللي تبيه، واختر تصميم من **Lower Thirds**. تقدر تصحّح الاسم، وتحرك البطاقة، وتقصّر مدتها من التايملاين. جرّب تحفظ المشروع وتفتحه مرة ثانية وتغيّر مسمّى الضيف. هذي التفاصيل هي اللي نبي تظل بيدك مهما اختصر البرنامج عليك من خطوات.

التفريغ بالعربي يشتغل على جهازك بعد تنزيل النموذج أول مرة. إذا استخدمت مساعد DeepSeek للتحليل أو القص، ممكن يرسل نص الكلام وتوقيته وصورًا مختارة من الفيديو ومعلومات عن المشروع. التحليل ممكن يشمل التسجيل الأصلي كامل حتى لو حطّيت منه ثواني في التايملاين. وطلب تنفيذ القص بشكل صريح ممكن يطبّق القصّات مباشرة.

[رؤية المنتج وتجربة الاستخدام](./KEYWASE_REFERENCE.md) · [مبادئ التطوير](./KEYWASE_BUILDING_PRINCIPLES.md)

## Why the second edit matters

Sometimes you know what should happen before you know exactly where to cut. Other times you can point to the right spot on the picture faster than you can describe it. Keywase lets you choose how to express each decision.

The part of **vibe coding** we carry into video editing is the short loop between describing a change, seeing it, and refining it. Here, the result of a rough cut is a set of clips on the timeline. You can inspect the joins, trim one clip, or undo the whole pass. A title built from a sketch stays in the project as text, shapes, and motion settings.

| In the current prototype | Where we want to take it |
| --- | --- |
| Ask the assistant to inspect a recording or cut repeated takes. Fine-tune the result on the timeline. | Let the assistant work with the same selection and timing controls across more editing tasks. |
| Sketch a name card, choose a design, and edit its motion by hand. | Move the card, shorten its duration, then ask *“Slow down just the entrance.”* The assistant should preserve the position and timing you set. |

## Edit an interview

For a first edit, pick a short recording with a repeated sentence and a few pauses. These steps use the local tools. [Build the app](#build-on-macos) first.

### 1. Find the take you want

Import a video, add it to the timeline, and select it. Open **Captions**, choose **Arabic**, **English**, or **Auto Detect**, then choose **Transcribe Media**. Click a transcript segment to jump to that moment. Listen to the lead-in as well as the sentence itself.

### 2. Decide which pauses belong

Select the clip and open **Silence**. Choose **Analyze Selected Clip** and listen around each suggested cut. Adjust **Quiet below**, **Minimum pause**, and **Speech padding** to suit the recording. Deselect the pause before the final answer if you want to keep it.

Applying the selected ranges closes the gaps across video, audio, and graphics together. Check any music cues and titles that cross a cut. One **Undo** restores the batch.

### 3. Sketch the guest’s name card

Park the playhead where the guest first speaks. Enter **Sketch Mode** and draw one rectangle where the name should sit. Add a single line if you want an accent. Open the **Lower Third Library**, enable **Use sketch layout**, choose one of ten designs, and fill in **Name** and **Description**. Choose **Add to Graphics**.

The rectangle guides placement and proportions. The design supplies the typography, shapes, and motion. Select the graphic to edit its layers, change the entrance or exit, and adjust its timing on the Graphics track. Try correcting the guest’s job title after you have timed the animation.

### 4. Save the edit and deliver a movie

Save a `.keywase` project to keep working. The project stores edit decisions, graphics, and references to the original media. Keep the source files accessible when you move or reopen the project.

Export a QuickTime `.mov` for playback. The default project canvas is **3840 × 2160 at 25 fps**. Preview and export share the composition builder and video compositor.

## Editing tools

| Task | Controls in the current prototype |
| --- | --- |
| Assemble the story | Import video, audio, and stills. Split, trim, reorder, or leave gaps. Use filmstrips and waveforms to line up a cut. |
| Frame a shot | Set position, scale, and rotation in the inspector. Choose from five effects and five transitions. |
| Mix sound | Layer audio, adjust gain, mute clips, and place sounds from the bundled library of 35 effects. |
| Animate graphics | Edit text and shapes, inspect layers, and choose from ten motion presets including Slide, Draw On, and Spring. |
| Revisit a decision | Step through clip and graphic changes in a shared undo history. Save named projects and use local autosave for recovery. |

## AI and privacy

### Two ways to work with the assistant

Click the key icon in the command bar to save a DeepSeek API key in macOS Keychain. Select the video clip you want to discuss. Start with a question if you want to discuss an edit.

> **Analysis**
>
> Where does the guest restart the answer? Give me timestamps and compare the wording of each take. Keep this to analysis.

When the assistant returns a **Cut proposal**, open **Review** to see the time range, reason, and duration of each removal. Use **Preview** to jump to an edit point and choose which suggestions to apply.

> **Full-source rough cut**
>
> سوّ مونتاج أولي من المصدر كامل. احذف المحاولات المكررة، وخلّ الوقفة قبل الجواب الأخير.

An explicit request to execute a rough cut can apply edits immediately. Keywase can analyze the original recording behind a short timeline fragment. With no video selection, Keywase uses the videos on the timeline. An empty video timeline can bring all imported videos into scope. If the rough cut needs to replace a partial timeline with a new assembly, Keywase saves a recovery checkpoint first. One **Undo** restores the previous edit in the current session.

### How a suggestion becomes an edit

Keywase extracts speech timing, quiet intervals, and sample frames on the Mac. The planner returns proposed time ranges with reasons. Swift code checks those ranges against the available timing evidence and the current project before it applies them. If you change the timeline or graphics while a proposal is pending, Keywase asks for a fresh analysis.

### What runs where

| Operation | Processing and data |
| --- | --- |
| Editing, preview, Sketch, silence detection, and export | Run on your Mac without an API key. Silence detection measures audio level, so quiet speech and background music can affect suggestions. |
| Transcription | English uses Apple’s on-device speech recognition where available. Arabic, automatic detection, and English fallback use WhisperKit locally. The first run may need an internet connection to download speech models. |
| DeepSeek chat and planning | Requests can include messages, media names, timeline and selection details, timed transcript text, quiet intervals, and sampled still images. The original video and audio files stay on your Mac. |

For sensitive footage, consider the **full source** when deciding whether to request cloud analysis. A still image or a transcript excerpt can reveal material outside the current cut.

## Build on macOS

Use an Apple silicon Mac with **macOS 26.5 or later** and Xcode with a compatible macOS SDK. The project references the local Swift package in [Vendor/WhisperKit](./Vendor/WhisperKit/).

```bash
git clone https://github.com/keywase/keywase.git
cd keywase
open keywase.xcodeproj
```

Select the **keywase** scheme, choose **My Mac**, and press **⌘R**. For a first run, try importing a clip, splitting it, undoing the split, and exporting a short movie. You can configure DeepSeek later from the command bar.

## Code guide

Start with [EditorView.swift](./UI/EditorView.swift) to see how the SwiftUI workspace coordinates the viewer, timeline, inspector, and assistant.

| Follow a change | Where to look |
| --- | --- |
| Move a clip and undo it | [Timeline](./keywase/Timeline/) handles placement and track layout. [EditorCommand](./keywase/EditorCore/EditorCommand.swift) applies edits to timeline state. [EditorHistory](./keywase/EditorCore/EditorHistory.swift) records undo and redo across media and graphics. |
| Turn a sketch into a title | [SketchLayoutIntent](./keywase/EditorCore/SketchLayoutIntent.swift) recognizes a box and an optional line. [LowerThirdBuilder](./keywase/EditorCore/LowerThirdBuilder.swift) builds grouped elements. [GraphicFrameRenderer](./keywase/Playback/GraphicFrameRenderer.swift) draws them at playback time. |
| Turn a request into cuts | [AICommandController](./keywase/AI/AICommandController.swift) coordinates analysis and planning. [AIEditPlan](./keywase/AI/AIEditPlan.swift) defines time ranges and validation rules. [TimelineRangeRemoval](./keywase/EditorCore/TimelineRangeRemoval.swift) maps removals across tracks. |
| Reopen a project | [KeywaseProject](./keywase/Project/KeywaseProject.swift) stores versioned project data and media bookmarks. [ProjectFileStore](./keywase/Project/ProjectFileStore.swift) handles reads, writes, and recovery checkpoints. |
| Compare preview with export | [TimelineCompositionBuilder](./keywase/Playback/TimelineCompositionBuilder.swift) assembles the composition. [EditorVideoCompositor](./keywase/Playback/EditorVideoCompositor.swift) renders frames. [TimelineExportController](./keywase/Playback/TimelineExportController.swift) writes the movie. |

### Verification

Press **⌘U** in Xcode to run the [test suite](./keywaseTests/). For the standalone editing and rendering checks, run this command at the repository root with Xcode selected as the active developer directory.

```bash
bash AuditChecks/run.sh
```

The [script](./AuditChecks/run.sh) compiles a separate Swift executable for `arm64-apple-macos26.5`. It prints the temporary output directory under `RESULTS`. The [render checks](./AuditChecks/RenderChecks.swift) export real movies and inspect frames and audio levels, including a 4K export with Arabic and English graphics.

## Third-party credits

- **WhisperKit** provides multilingual transcription. See the [MIT license](./Vendor/WhisperKit/LICENSE) and [third-party notices](./Vendor/WhisperKit/NOTICES).
- **Sound effects** are distributed under CC0 1.0. The [original collection](./keywase/Resources/SoundEffects/KW_SFX_CREDITS.txt) and [editor collection](./keywase/Resources/SoundEffects/EDITOR_SFX_CREDITS.txt) list their sources.

## License and rights

**All Rights Reserved.**

This repository is currently public for project review, demonstration, and evaluation purposes only. No license is granted to copy, redistribute, or use this codebase commercially without explicit permission from the author.
