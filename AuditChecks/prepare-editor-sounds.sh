#!/bin/bash
set -euo pipefail
# Development-only preparation. New IDs protect existing projects from changes
# to the audible content of their previously saved built-in sound references.
repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
download_dir="${1:?Pass the downloaded MixClap CC0 selection directory}"
kenney_dir="${2:?Pass the extracted Kenney Interface Sounds directory}"
target_dir="$repo_dir/keywase/Resources/SoundEffects"
convert_sound() {
  local source="$1" identifier="$2" processing="${3:-anull}"
  local destination="$target_dir/kw_sfx_$identifier.wav"
  if [[ -f "$destination" ]]; then return; fi
  /opt/homebrew/bin/ffmpeg -nostdin -v error -n -i "$source" \
    -af "$processing,volume=0.5,apad=pad_dur=0.04" -ar 48000 -ac 2 -c:a pcm_s16le "$destination"
}
for sound in whoosh whoosh-fast noise-sweep riser riser-impact impact impact-short sub-drop downlifter reverse-cymbal; do
  convert_sound "$download_dir/$sound.mp3" "edit-$sound"
done
convert_sound "$download_dir/whoosh.mp3" edit-whoosh-reverse areverse
# Explicit derivative: shorter, higher-pitched fast whoosh, not another recording.
convert_sound "$download_dir/whoosh-fast.mp3" edit-swish 'aresample=48000,asetrate=60000,aresample=48000'
convert_sound "$kenney_dir/Audio/drop_003.ogg" edit-pop-02
convert_sound "$kenney_dir/Audio/drop_004.ogg" edit-pop-03
convert_sound "$kenney_dir/Audio/click_003.ogg" edit-click-02
