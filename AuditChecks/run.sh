#!/bin/bash
set -euo pipefail
repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_dir"
results_dir="$(mktemp -d /tmp/keywase-checks-XXXXXX)"
sources=(
  keywase/EditorCore/SketchStroke.swift
  keywase/EditorCore/SketchDocument.swift
  keywase/EditorCore/SketchMotion.swift
  keywase/EditorCore/SketchLayoutIntent.swift
  keywase/EditorCore/EditorTransportPolicy.swift
  keywase/EditorCore/SilenceDetection.swift
  keywase/EditorCore/TimelineRangeRemoval.swift
  keywase/EditorCore/LowerThirdBuilder.swift
  keywase/EditorCore/EditorCommand.swift
  keywase/EditorCore/EditorHistory.swift
  keywase/EditorCore/EditorUIState.swift
  keywase/AI/AIEditPlan.swift
  keywase/EditorCore/SketchController.swift
  keywase/Timeline/TimelineClip.swift
  keywase/Timeline/VideoStyle.swift
  keywase/Timeline/TimelineLaneLayout.swift
  keywase/Timeline/AudioTimelinePlacement.swift
  keywase/Timeline/EditorTimelineController.swift
  keywase/Timeline/TimelineReorderSession.swift
  keywase/Media/MediaAsset.swift
  keywase/Media/SoundEffectLibrary.swift
  keywase/Project/KeywaseProject.swift
  keywase/Project/ProjectFileStore.swift
  keywase/Playback/GraphicFrameRenderer.swift
  keywase/Playback/EditorVideoCompositor.swift
  keywase/Playback/TimelineClockAsset.swift
  keywase/Playback/TimelineCompositionBuilder.swift
)
xcrun swiftc -target arm64-apple-macos26.5 -module-cache-path "$results_dir/module-cache" \
  -parse-as-library "${sources[@]}" AuditChecks/RenderChecks.swift AuditChecks/RefinementChecks.swift AuditChecks/StudioChecks.swift AuditChecks/StackingChecks.swift -o "$results_dir/checks"
NSUnbufferedIO=YES "$results_dir/checks" "$results_dir"
