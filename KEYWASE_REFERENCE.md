# Keywase

## Product & Architecture Reference — Prototype V0.1

> هذا الملف هو المرجع العام لفكرة Keywase وفلسفة المنتج وتجربة المستخدم والمعمارية الأساسية.  
> يصف ما يجب أن يبقى صحيحًا أثناء بناء النسخة الأولية، حتى لو تغيّر شكل الواجهة أو تفاصيل التنفيذ.

---

## 1. ما هو Keywase؟

**Keywase هو محرر فيديو AI-native يعطي المستخدم سرعة الذكاء الاصطناعي مع درجة التحكم الموجودة في برامج المونتاج الاحترافية، لكن بدون التعقيد المتراكم في واجهاتها.**

الفكرة ليست أن نصنع Premiere أو Final Cut أو Resolve بشكل أبسط، وليست أن نصنع Chatbot يمنتج الفيديو بدل المستخدم.

الفكرة هي بناء طريقة جديدة لتحرير الفيديو يكون فيها:

**المستخدم هو المخرج والمصمم، والبرنامج يفهم نيته، يختصر الخطوات، وينفذ العمل المتكرر، لكنه لا يسحب منه التحكم.**

المعادلة الأساسية:

> **Professional capability + Direct control + AI speed + Reduced complexity**

يجب أن يكون Keywase مناسبًا للمبتدئ، لكن لا يصل إلى سقف منخفض عندما يصبح المستخدم محترفًا.

## 2. المبدأ الأساسي: Task Parity لا Feature Parity

بدل محاولة تقليد كل Feature موجود في البرامج التقليدية، نركز على:

> **Task Parity, not Feature Parity.**

السؤال ليس: هل عندنا نفس 150 زرًا الموجود في Premiere؟  
السؤال هو: هل يستطيع المستخدم إنجاز المهمة نفسها، أو نتيجة أفضل، بطريقة أسرع وأوضح؟

مثال: إنشاء Lower Third متحرك قد يحتاج في برنامج تقليدي إلى:

```text
Create Text
→ Create Shape
→ Position
→ Resize
→ Align
→ Add Keyframes
→ Animate Opacity
→ Animate Position
→ Ease
→ Nest
→ Adjust Timing
```

في Keywase يمكن أن يكون:

```text
Draw مكان العنصر
→ اكتب الاسم
→ اختر Style
→ النظام يبني العنصر
```

ثم تظل كل العناصر قابلة للتعديل:

```text
Text
Shape
Position
Timing
Animation
Color
Font
Easing
```

الـAI لا يلغي الأدوات الاحترافية؛ بل يقلل عدد القرارات والخطوات الصغيرة المطلوبة للوصول إليها.

## 3. المستخدم يبقى صاحب القرار

قاعدة ثابتة في Keywase:

> **AI makes work faster. It does not take creative ownership.**

أي نتيجة ينتجها AI يجب أن تصبح عناصر حقيقية داخل المشروع.

إذا قال المستخدم: «حط Lower Third باسم أحمد وخليه يدخل بشكل هادئ»، فلا ينتج النظام فيديو Flattened جديدًا، بل يبني بنية قابلة للتحرير:

```text
LowerThird
├── Background Shape
├── Name Text
├── Role Text
├── Position
├── Entrance Animation
├── Exit Animation
└── Timing
```

ويستطيع المستخدم تعديل أي جزء يدويًا. هذه من أهم قواعد المنتج بالكامل.

## 4. فلسفة تجربة المستخدم

واجهة Keywase لا يجب أن تكون «واجهة بسيطة بقدرات بسيطة». نريد:

> **Simple interface, deep capability.**

يمكن أن يملك البرنامج قدرات ضخمة، لكنه لا يعرضها كلها للمستخدم في اللحظة نفسها. الواجهة **Contextual**:

- عند اختيار Text تظهر خصائص النص وأدواته.
- عند اختيار Video Clip تظهر خصائص الفيديو وأدواته.
- عند اختيار Audio تظهر أدوات الصوت.
- عند عدم تحديد شيء تظهر معلومات المشروع أو السياق العام.

الهدف هو منع الواجهة من التحول إلى قمرة قيادة طائرة ركاب، مع إبقاء العمق متاحًا عند الحاجة.

## 5. البنية الأساسية للواجهة

المناطق الأساسية في Keywase هي:

| المنطقة | وظيفتها |
|---|---|
| Top Bar | المشروع، حالة الحفظ، أوضاع العمل، وExport |
| Tool Rail | اختيار نوع العمل: Media, Text, Graphics, Audio, Captions, Smart |
| Context Panel | محتوى الأداة المختارة |
| Viewer | مركز العمل والتحكم المباشر |
| Inspector | خصائص العنصر المحدد |
| Timeline | التحكم الدقيق في الزمن والطبقات |
| Command Bar | أوامر Text / Voice / Sketch |

هذه المناطق ليست Panels مقدسة. يجب أن تسمح المعمارية مستقبلًا بإعادة ترتيبها أو تغيير حجمها أو إخفائها دون إعادة بناء التطبيق.

## 6. الـViewer هو قلب Keywase

في البرامج التقليدية يكون Viewer غالبًا شاشة Preview. في Keywase هو:

> **Direct Manipulation Canvas**

يجب أن يستطيع المستخدم التعامل مع الفيديو والعناصر مباشرة:

```text
Select
Move
Resize
Rotate
Crop
Draw
Mask
Track
Align
Sketch
Edit text
Manipulate graphics
```

إذا أراد المستخدم تحريك Lower Third، يسحبه في Viewer. لا يُجبر على الذهاب إلى Inspector وكتابة `X = 312` و`Y = 728`، مع بقاء Inspector موجودًا لمن يريد الدقة.

```text
Viewer    = intuitive control
Inspector = precise control
```

يعمل الاثنان على البيانات نفسها.

## 7. الـInspector

الـInspector ليس Dashboard مليئًا بالبطاقات. يجب أن يكون هادئًا وواضحًا:

```text
Transform

Position
Scale
Rotation
Opacity

────────────

Appearance

Fill
Border
Corner
Blend

────────────

Motion

Entrance
Duration
Easing
Exit
```

يعتمد على Typography وspacing وalignment وdividers الخفيفة أكثر من اعتماده على Rectangles وصناديق داخل صناديق.

ويكون Contextual وProgressive: يعرض الأساسيات أولًا، ثم يفتح إعدادات الحركة والمنحنيات والـKeyframes عند طلب المستخدم.

## 8. Timeline احترافية، لكن أقل رعبًا

لا نلغي Timeline؛ فهي ما زالت أفضل طريقة للتحكم الدقيق في:

- timing
- cuts
- layering
- audio
- transitions
- synchronization
- keyframes
- sequences

ويجب أن تتضمن تدريجيًا:

```text
Time ruler
Playhead
Video tracks
Audio tracks
Graphics tracks
Text tracks
Waveforms
Clip handles
Selection
Snapping
Markers
Zoom
Scrolling
Layering
Keyframes
Transitions
Track controls
```

لا يلزم عرض كل شيء دائمًا. يمكن أن تكون Timeline **Adaptive**: المبتدئ يرى المطلوب، والمحترف يصل إلى التفاصيل.

## 9. Command Bar وليس AI Chatbot

لا يجب أن يشعر المستخدم أنه فتح ChatGPT داخل برنامج مونتاج. لا نريد Sidebar ضخمًا بعنوان `Ask AI`.

الـAI جزء من المحرر نفسه، ويظهر عبر Command Bar صغيرة مثل:

```text
⌘  Describe an edit or action…        Mic   Sketch   ↑
```

أمثلة للأوامر:

```text
احذف السكوت الطويل.
خل هذا المقطع أسرع شوي.
سو Zoom على وجه المتحدث لما يقول هذه الجملة.
خذ أفضل 30 ثانية من المقابلة.
```

الأمر يتحول إلى **Editor Command** وليس إلى Chat message فقط.

## 10. Mouse وKeyboard وChat وVoice وSketch لغة واحدة

لا نريد أنظمة منفصلة لكل وسيلة إدخال. كلها يجب أن تدخل إلى طبقة واحدة:

```text
Mouse
Keyboard
Chat
Voice
Sketch
AI

        ↓

Editor Command Layer
        ↓
Project State
        ↓
Editing Engine
```

هذا يجعل Undo/Redo موحدًا. سحب Clip بالماوس، أو قول «حرّك هذا المقطع ثانيتين للخلف»، يجب أن ينتجا Command متقاربًا مثل:

```text
MoveClip(
    clipID,
    newTime
)
```

هذا من أهم القرارات التي تحمي المشروع مستقبلًا.

## 11. Sketch Mode

Sketch ليس مجرد أداة رسم؛ هو وسيلة لإعطاء البرنامج **نية بصرية**.

يمكن للمستخدم إيقاف الفيديو ورسم تخطيط مثل:

```text
[ صورة ]

Ahmed
CEO
```

أو رسم سهم، أو دائرة حول وجه، أو مستطيل في مكان يريد Blur.

لا يتعامل Keywase مع الرسم كـpixels فقط، بل يحاول فهم:

```text
Position
Geometry
Relation between objects
Drawing order
Colors
Optional voice/text context
```

ثم يحوله إلى عناصر حقيقية:

```text
Container
├── ImageSlot
├── NameText
├── RoleText
└── Animation
```

وليس PNG مسطحًا.

## 12. AI بدرجة ثقة واضحة

لا يجب أن يتخذ AI قرارات مبهمة بثقة زائفة. نستخدم Confidence:

- إذا كان متأكدًا: ينفذ.
- إذا كانت هناك احتمالات قليلة: يعرض Option A وOption B وOption C.
- إذا كان الطلب غير واضح: يسأل سؤال Clarification صغيرًا.

مثلًا، مستطيل مرسوم فوق وجه قد يعني Blur أو Highlight أو Track أو Place Label. بدل التخمين وإتلاف العمل، يعرض النظام التفسيرات الأقرب.

## 13. Project Intelligence

عند استيراد Media لا نريد أن يبدأ كل AI command تحليل الفيديو من الصفر. نبني ونخزن:

> **Project Intelligence Map**

وقد يحتوي على:

```text
Transcript
Word timestamps
Speakers
Silence
Scenes
Shots
Faces
Objects
Camera motion
Scene changes
Audio events
Topics
Repetitions
Filler words
Quality information
Important moments
```

بعد ذلك تصبح الأوامر كثيرة سريعة. أمر مثل «احذف السكوت» يستطيع استخدام بيانات جاهزة:

```text
Silence:
00:04.2 → 00:05.7
00:18.1 → 00:20.6
```

ثم يطبق عمليات Timeline عادية بدل إعادة تشغيل Vision model كل مرة.

## 14. AI Cost Architecture

لا يجب إرسال كل Click إلى نموذج ضخم؛ فهذا بطيء ومكلف وغير ضروري. الترتيب الصحيح:

```text
Deterministic algorithm
        ↓ if needed
Small/local model
        ↓ if needed
Cheap language model
        ↓ if needed
Strong reasoning model
```

قص Clip أو تحريكه أو إضافة Fade لا يحتاج AI. إزالة Silence بعد معرفة التوقيت لا تحتاج AI. AI مطلوب لفهم النية المركبة، مثل:

> «خل البداية أكثر حماسًا لكن لا تجعلها مزعجة.»

ثم يحول النية إلى Plan قابل للمراجعة والتنفيذ.

## 15. AI Planner وليس AI Operator

لا نريد Agent يستخدم واجهة Keywase مثل إنسان ويضغط الأزرار واحدًا واحدًا؛ هذه طريقة بطيئة ومكلفة وغير موثوقة.

المسار الصحيح:

```text
User Intent
     ↓
AI Planner
     ↓
Structured Edit Plan
     ↓
Editor Commands
     ↓
Deterministic Engine
```

مثلًا يرجع AI خطة منظمة:

```text
Trim clip A
Remove silence B
Zoom clip C at 12.4s
Insert lower third
Fade music at 18s
```

ثم ينفذ البرنامج الخطة محليًا عبر الـCommand Layer والـEngine Adapter.

## 16. Motion Graphics

لا يجب أن يولد Keywase كل Animation من الصفر باستخدام AI. نبني مكتبة **Motion Primitives** مثل:

```text
Fade
Scale
Slide
Mask Reveal
Wipe
Path Animation
Counter
Bar Growth
Typewriter
Blur
Glow
Track Object
Camera Zoom
Parallax
Line Draw
Graph Animation
Shape Morph
```

يركب AI هذه القطع. مثلًا، عنوان وثائقي راقٍ قد يتحول إلى:

```text
Opacity 0 → 1
Y +18 → 0
Duration 0.55
EaseOut
Letter spacing animation
```

المحرك هو الذي ينفذ، فتكون النتيجة أسرع وأرخص وثابتة وقابلة للتعديل والـUndo.

## 17. Performance أهم من AI

لو كان Keywase ذكيًا لكنه ثقيل، فقد فشل. الأداء جزء من تجربة المستخدم:

- UI لا ينتظر AI.
- Playback لا يعتمد على الشبكة.
- عمليات Timeline الأساسية فورية.
- التحليل الثقيل يعمل في Background.
- النتائج المكلفة تُخزّن في Cache.

الأولوية هي أن يشعر المستخدم أن البرنامج مباشر، حتى عندما تكون عملية ذكية أو تحليلية ما زالت تعمل في الخلفية.

## 18. Media Pipeline

عند Import يكون المسار العام:

```text
Original Media
     ↓
Metadata
     ↓
Optional Proxy
     ↓
Thumbnail Cache
     ↓
Waveform Cache
     ↓
Project Intelligence
```

على جهاز قوي يمكن تشغيل Original، وعلى جهاز أضعف يستخدم Proxy، دون إجبار المستخدم على معرفة التفاصيل إلا إذا أراد.

## 19. النسخة الأولية V0.1

هذه النسخة **Prototype**، لكن Prototype لا يعني Throwaway Code. هدف V0.1 إثبات تجربة Keywase الأساسية مع أساس يمكن تطويره.

يجب أن يظل النطاق مركزًا على جوهر المنتج:

```text
Create/Open Project
→ Import Video
→ Viewer displays it
→ Timeline displays it
→ Play / Pause / Scrub
→ Select clip
→ Move / Split / Delete
→ Basic Inspector
→ Transcript
→ Smart Silence Removal
→ Command Bar command
→ Editable Lower Third
→ Basic Sketch interpretation
→ Export
```

## 20. ما لا نحتاجه في V0.1

لا نشتت النسخة الأولية حاليًا بـ:

```text
Windows
Mobile
Collaboration
Cloud projects
Generative video
100 transitions
Full color grading suite
Advanced compositing
Plugin ecosystem
Multicam
3D
Full After Effects replacement
```

هذه يمكن أن تأتي لاحقًا. السؤال الذي يجب أن تجيب عنه النسخة الأولى هو:

> هل طريقة Keywase في تحرير الفيديو أفضل فعلًا؟

## 21. المعمارية التي تمنع إعادة بناء المشروع

أي شيء يُبنى الآن يجب ألا يجعل تغيير التصميم لاحقًا كارثة. نقسم التطبيق إلى طبقات مستقلة:

```text
UI
↓
Editor State
↓
Editor Commands
↓
Project Model
↓
Engine Interface
↓
Media / Editing Engine
```

والـAI يكون فوق الـCommand Layer، وليس داخل UI.

## 22. UI لا تتحدث مباشرة مع Editing Engine

ممنوع أن ينادي زر مثل `Split` المحرك مباشرة. الصحيح:

```text
Split Button
     ↓
SplitClipCommand
     ↓
Project State
     ↓
Engine Adapter
     ↓
MLT / Future Engine
```

إذا تغير MLT لاحقًا إلى محرك آخر، لا نعيد كتابة التطبيق أو الواجهة.

## 23. Engine Adapter

يجب أن يوجد Interface ثابت يفصل Core عن محرك الوسائط، مثل:

```text
loadMedia()
play()
pause()
seek()
splitClip()
moveClip()
deleteClip()
setTransform()
addEffect()
render()
export()
```

تحته يمكن أن يوجد:

```text
MLTEngineAdapter
```

ومستقبلًا:

```text
NewEngineAdapter
```

الـUI لا تعرف الفرق بين المحركات.

## 24. Project Model ملك Keywase

صيغة المشروع لا تكون مجرد نسخة من البنية الداخلية للمحرك. Keywase يملك Project Model خاصًا به، مثل:

```text
Project
├── Media
├── Sequences
├── Tracks
├── Clips
├── Graphics
├── Text
├── Audio
├── Effects
├── Animations
├── Intelligence
└── Metadata
```

هذا النموذج هو Source of Truth، وتتحول حالته إلى تمثيل مناسب للمحرك عبر الـAdapter.

## 25. واجهة قابلة للتغيير السريع

أي قرار بصري متكرر لا يُكتب عشرات المرات. نستخدم `AppTheme` للألوان والنصوص والأسطح والفواصل، ونضيف تدريجيًا:

```text
Spacing
Corner radii
Typography
Control sizes
Panel widths
Animation durations
```

بدل كتابة `.cornerRadius(9)` في 38 مكانًا، نستخدم قيمة مركزية مثل `AppTheme.Radius.control` عندما ينضج النظام. التغيير البصري المتكرر يجب أن يتم من مكان واحد.

## 26. Components قابلة لإعادة الاستخدام

نستخرج Components ذات معنى وBehavior حقيقي، مثل:

```text
ToolbarButton
InspectorRow
TimelineClipView
```

لا نبالغ من البداية ونبني Design System بحجم Apple قبل أن يعمل الفيديو. نعيد الاستخدام عندما يتكرر العنصر أو يصبح له منطق مستقل، مع إبقاء الاستخراج سهلًا لاحقًا.

## 27. Content لا يكون Hardcoded

في Prototype يجوز استخدام أسماء مؤقتة مثل:

```text
Interview A
City B-Roll
Lower Third
```

لكن في النسخة الحقيقية تأتي البيانات من Project State. المحتوى المعروض للتصميم لا يجب أن يختلط بالمنطق الحقيقي للمشروع.

## 28. Layout Responsive

لا نبني Keywase لنافذة واحدة فقط. يجب أن تكون المناطق مرنة:

```text
Viewer expands
Timeline can resize
Inspector has sensible min/max
Tool Panel can collapse
Main regions use available space
```

لاحقًا يمكن للمستخدم إغلاق Inspector لزيادة Viewer، أو تصغير Tool Panel، أو تكبير Timeline. نتجنب المقاسات الثابتة التي تربط الواجهة بمقاس واحد.

## 29. فصل التصميم عن المنطق

النمط السيئ هو وضع كل شيء داخل View واحدة:

```text
Button
→ change timeline data
→ call engine
→ call AI
→ change selected state
→ export
```

النمط الصحيح:

```text
View
     ↓
Action

Editor State / Controller
     ↓
Command

Core
     ↓
Engine
```

هذا يجعل تغيير الواجهة لاحقًا أسهل بكثير.

## 30. State Management

في النموذج الأولي يمكن استخدام `@State` للحالات البسيطة مثل `selectedTool`. لكن Project State لا يعيش كله داخل `EditorView` عندما يكبر المشروع.

التقسيم التقريبي:

```text
EditorView
      ↓
EditorState
      ↓
Project
```

Viewer وTimeline وInspector يجب أن يشاهدوا الحالة نفسها. إذا حدد المستخدم Clip من Timeline:

```text
selectedObject = clip
```

يظهر للـViewer الـHandles المناسبة، ويعرض الـInspector إعدادات الـClip، دون حالات متضاربة.

## 31. Undo / Redo من البداية

أي تغيير حقيقي في المشروع يجب أن يكون قابلًا للتمثيل كـCommand، مثل:

```text
MoveClipCommand
DeleteClipCommand
AddTextCommand
ChangeOpacityCommand
SplitClipCommand
```

والهدف هو دعم:

```text
Execute
Undo
Redo
```

سواء جاء التغيير من Mouse أو Keyboard أو AI.

## 32. Autosave

يجب أن يشعر المستخدم بالأمان:

```text
Project State changes
      ↓
Autosave
```

يعمل الحفظ تلقائيًا بشكل متكرر وذكي، مع إمكانية إضافة Version History لاحقًا. لا يجب أن يخاف المستخدم من تجربة AI command لأنه يستطيع التراجع دائمًا.

## 33. شرح التغيير عند الحاجة

لا يكتفي المحرر بعبارة `Done` عندما يكون التغيير مركبًا. يمكنه عرض ملخص صغير مثل:

```text
Removed 7 silences
Saved 18.4 seconds
```

مع خيارات مثل `Review changes` و`Undo`، دون تحويل البرنامج إلى محادثة طويلة.

## 34. التصميم البصري

هوية Keywase الحالية:

```text
Obsidian / near-black base
Crimson accent #950606
Warm white primary text
Muted grey secondary text
Minimal borders
Very restrained cards
SF Symbols
System typography
```

الهدف هو إحساس:

> **Studio / Atelier / Creative instrument**

وليس:

> **AI SaaS dashboard**

هذه هوية أولية قابلة للتطوير، وليست قيدًا يمنع إعادة التصميم.

## 35. الأحمر #950606

الأحمر ليس لون Background؛ هو Accent ذو معنى، ويُستخدم باعتدال في:

```text
Selection
Playhead
Active state
Important action
Export
Recording
Focused detail
```

كلما استُخدم أقل زادت قيمته البصرية.

## 36. Typography

تعتمد الواجهة أساسًا على System Font على macOS:

```swift
.font(.system(...))
```

لأنه واضح، Native، سريع، مناسب لـmacOS، لا يحتاج إدارة Fonts، ولا يعطي إحساس Template مصمم بواسطة AI.

يمكن لاحقًا استخدام Typeface مختلف للـBrand فقط إذا أثبت نفسه.

## 37. Accessibility

حتى في Prototype لا نبني أنفسنا داخل زاوية. تبقى هذه الأمور ممكنة من البداية:

```text
Keyboard shortcuts
Tooltips
Contrast
Clickable target sizes
Clear selected states
VoiceOver labels
```

برنامج Pro جيد يعتمد على Keyboard بقوة، لكن يجب أن يعمل Keywase للمستخدم الذي لا يستخدم الاختصارات أيضًا.

## 38. Keyboard-first للمحترفين

المبتدئ يستخدم Mouse، والمحترف يبدأ بالاعتماد على:

```text
Space → Play/Pause
⌘Z → Undo
⌘⇧Z → Redo
B → Blade/Split
Delete
Arrow keys
J K L
```

لا نفرض حفظها على المستخدم. الواجهة تعمل بدونها، ثم تكافئ من يتعلمها.

## 39. Progressive Disclosure

هذه من أهم فلسفات Keywase. مثلًا، يرى المستخدم العادي في Animation:

```text
Entrance: Fade
Duration: 0.4
```

بينما يستطيع المستخدم المتقدم فتح:

```text
Opacity curve
Position curve
Easing
Keyframes
Delay
Direction
Velocity
```

القوة نفسها موجودة، لكن مستويات العرض مختلفة.

## 40. Content-aware UX

يجب أن يفهم Keywase نوع المشروع، حتى تتكيف الأدوات والسياق دون تغيير الـCore.

```text
Podcast:
Speakers
Silence
Transcript
Captions
Camera switching
```

```text
Travel video:
B-roll
Music
Map
Highlights
Location graphics
```

```text
Product video:
Product tracking
Callouts
Feature text
Logo
Color consistency
```

## 41. Local-first حيث يمكن

تعمل الأشياء الحساسة للسرعة محليًا:

```text
Playback
Scrubbing
Basic editing
Timeline
UI
Project State
Undo
Proxy
Waveform
Thumbnails
```

ويُستخدم AI Cloud عندما يعطي قيمة حقيقية. هذا يحسن responsiveness والخصوصية والتكلفة وإمكانية العمل دون اتصال.

## 42. Cache لكل شيء مكلف

إذا حُلّل Transcript مرة فلا نعيد تحليله دون سبب. وإذا بُنيت Waveform أو Thumbnails أو Shot boundaries تُخزّن النتائج وتُعاد الاستفادة منها.

يُفضّل ربط النتائج بهوية أو Hash للـMedia حتى نعرف متى تصلح إعادة استخدامها.

## 43. File Hashing

مستقبلًا يكون لكل Media Fingerprint. إذا لم يتغير الملف نستخدم النتائج القديمة، وإذا تغير نحلل المطلوب فقط بدل إعادة كل العمل.

## 44. Background Jobs

عمليات مثل:

```text
Transcription
Proxy generation
Object detection
Waveform generation
Scene detection
```

لا يجب أن تجمد التطبيق. تعمل في Background مع حالة واضحة للمستخدم، ويستطيع متابعة التحرير أثناء ذلك.

## 45. Innovation by Recombination

Keywase لا يفترض أن يبني كل شيء من الصفر، ولا يفترض أن يتبع الطريقة التي بُنيت بها برامج المونتاج خلال آخر 30 سنة لمجرد أن الجميع تعود عليها.

قبل بناء أي جزء مهم، نسأل:

- هل توجد API حديثة، Framework، Plugin، Open-source project، ML model، أو تقنية من مجال آخر نستطيع الاستفادة منها؟
- هل يمكن ربط تقنيتين لم تُصمما أصلًا للعمل معًا لنصنع Workflow أفضل؟
- هل نحتاج فعلًا هذا الزر أو الـPanel، أم أن النظام يستطيع استنتاج جزء من المهمة من السياق؟
- هل يمكن استخدام البيانات التي نملكها أصلًا لحل أكثر من مشكلة بدل إعادة التحليل؟
- هل هذه الطريقة أسرع للمستخدم، أسرع للحاسوب، وأقل تكلفة، من دون التضحية بالتحكم؟
- وإذا وجدنا شيئًا جديدًا، هل نضعه خلف Interface قابل للاستبدال بدل ربط Keywase به للأبد؟

أمثلة على تركيبات ممكنة:

### Transcript + Timeline + Speaker Detection + Viewer Selection

يضغط المستخدم على جملة في النص فينتقل الفيديو إليها، ويحذف الجملة فيُحذف الجزء المقابل من الـTimeline، ويتعرف النظام على المتحدث تلقائيًا.

### Sketch + Object Tracking + Motion Graphics

يرسم المستخدم سهمًا على سيارة في Frame واحد، فيفهم Keywase أن السهم مرتبط بالسيارة، ويتتبعها، ويحوّل الرسم إلى Graphic حقيقي قابل للتعديل.

### Audio Rhythm + Scene Understanding + Editing Intent

بدل الاكتفاء بـ`Auto cut to beat`، يفهم البرنامج أي Cuts مناسبة إبداعيًا للإيقاع، وأيها يجب تركها لأن المتحدث يقول شيئًا مهمًا.

### Project Intelligence + Inspector

بدل Inspector ثابت، يعرف النظام أن المستخدم يعدل مقابلة، فيظهر له الإعدادات والأدوات الأكثر احتمالًا أن يحتاجها الآن، ويترك التفاصيل المتقدمة على بعد نقرة واحدة.

الفكرة ليست استخدام AI في كل شيء. الفكرة أن نبحث باستمرار عن **تركيبات غير واضحة** توفر خطوة أو قرارًا أو وقت انتظار على المستخدم، سواء احتاجت AI أم لا.

يجب وضع فلتر صارم لأي «ابتكار»:

> **إذا لم يجعل Keywase أسرع، أو أوضح، أو أدق، أو أكثر قدرة مع الحفاظ على التحكم، فهو ليس ابتكارًا مفيدًا.**

قبل أي Feature كبيرة نعمل **Discovery Pass** صغيرًا: نراجع أحدث الأدوات والـFrameworks والـPlugins والمشاريع المفتوحة والتقنيات القريبة من المشكلة، بما فيها الأشياء من خارج عالم المونتاج. بعدها نقرر بوعي:

```text
نبنيها من الصفر
أو نستخدم الموجود
أو نربط أكثر من تقنية
أو نخترع Interaction جديدة فوق تقنيات موجودة
```

هذا يمكن أن يكون أحد أهم ما يميز Keywase: ليس اختراع كل تقنية، بل تركيب التقنيات الموجودة بطريقة لم تكن واضحة من قبل، حول تجربة المستخدم بدل أن تدور حول قائمة Features.

## 46. معيار إضافة أي Feature

قبل إضافة أي Feature نسأل:

1. هل تجعل تجربة التحرير الأساسية أفضل؟
2. هل نستطيع بناءها بطريقة لا تربط UI بالمحرك؟
3. هل ستبقى سريعة عند مشروع حقيقي؟
4. هل نتيجة AI قابلة للتعديل؟

إذا كانت الإجابة سلبية، نراجع التصميم أو نؤجل Feature.

## 47. القاعدة الذهبية للـPrototype

نحن نبني:

> **A real foundation with prototype scope.**

وليس Fake Prototype سنرميه كله بعدين، وفي الوقت نفسه لا نبني Final Production Architecture لكل سيناريو محتمل في 2032.

المنتصف الصحيح:

```text
Clean boundaries
Simple implementation
Replaceable components
Minimal coupling
Real working flows
```

## 48. ما الذي يمكن أن يكون مؤقتًا؟

في V0.1 يمكن أن تكون مؤقتة:

```text
Dummy media thumbnails
Fake timeline clips أثناء تصميم UI
Static inspector values
Simple project format
Single sequence
Limited effects
Basic export presets
Simple AI routing
```

لكن لا تكون مؤقتة المبادئ التالية:

```text
Separation between UI/Core/Engine
Command architecture
Editable AI output principle
Project ownership
Undo philosophy
Performance principles
Modularity
```

هذه يجب أن تكون صحيحة من البداية حتى لو كان التنفيذ الأول بسيطًا.

## 49. قاعدة لأي كود نكتبه من الآن

قبل كتابة أي Feature نسأل:

- هل أستطيع تغيير شكل هذه Feature لاحقًا بدون تغيير منطقها؟
- هل أستطيع تغيير المحرك بدون إعادة بناء UI؟
- هل أستطيع تغيير AI provider بدون إعادة بناء Editor؟
- هل المستخدم يستطيع Undo لهذا التغيير؟
- هل النتيجة تبقى Editable؟

إذا كانت الإجابة نعم، فنحن غالبًا نبنيها بالطريقة الصحيحة.

---

# خلاصة المبادئ

1. **المستخدم هو المخرج وصاحب القرار؛ AI يسرّع العمل ولا يستولي على الإبداع.**
2. **نقيس نجاحنا بتكافؤ المهام، لا بتقليد عدد الخصائص.**
3. **واجهة بسيطة لا تعني قدرات بسيطة؛ العمق يظهر حسب السياق والحاجة.**
4. **Viewer للتحكم المباشر، وInspector للدقة، وكلاهما يعمل على الحالة نفسها.**
5. **Timeline تبقى أساسية، لكنها Adaptive وتكشف التعقيد تدريجيًا.**
6. **Mouse وKeyboard وChat وVoice وSketch وAI تدخل من Command Layer موحدة.**
7. **كل مخرجات AI يجب أن تكون Structured وEditable وقابلة للـUndo.**
8. **AI يخطط، والمحرك الحتمي ينفذ؛ لا نعتمد على Agent يضغط الواجهة.**
9. **Project Intelligence تُحلل مرة وتُخزّن وتُستعمل بدل إعادة التحليل.**
10. **الأداء والـPlayback والعمليات الأساسية Local-first وسريعة.**
11. **UI لا تتحدث مباشرة مع المحرك؛ Engine Adapter يحمي المشروع من تغيّر التقنية.**
12. **Project Model ملك Keywase وهو Source of Truth.**
13. **التصميم والـState والـCommands والـEngine طبقات منفصلة.**
14. **المكونات والقيم البصرية المركزية تجعل إعادة التصميم سريعة وآمنة.**
15. **Prototype حقيقي النطاق، وليس كودًا مؤقتًا يُرمى، ولا نظامًا مبالغًا فيه.**
16. **نبحث عن Innovation by Recombination: نركّب التقنيات الموجودة حول تجربة المستخدم بدل اختراع كل شيء من الصفر.**
17. **قبل أي Feature كبيرة نعمل Discovery Pass ونستخدم فلترًا صارمًا: أسرع، أوضح، أدق، أو أكثر قدرة مع الحفاظ على التحكم.**
18. **كل قرار اليوم يجب أن يترك مساحة لتغيير الواجهة والمحرك وAI provider غدًا.**

> **Keywase = Professional capability + Direct control + AI speed + Reduced complexity.**
