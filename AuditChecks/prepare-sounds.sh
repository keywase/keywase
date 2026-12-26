#!/bin/bash
set -euo pipefail
# Offline preparation only. ffmpeg is an existing developer tool, NOT an app dependency.
repo_dir="$(cd "$(dirname "$0")/.." && pwd)"
source_dir="${1:?Pass the extracted Kenney source directory}"
target_dir="$repo_dir/keywase/Resources/SoundEffects"
mkdir -p "$target_dir"
convert_sound() {
  local pack="$1" source="$2" identifier="$3"
  local destination="$target_dir/kw_sfx_$identifier.wav"
  if [[ -f "$destination" ]]; then return; fi
  /opt/homebrew/bin/ffmpeg -nostdin -v error -n -i "$source_dir/$pack/Audio/$source.ogg" \
    -af 'volume=0.5,apad=pad_dur=0.04' -ar 48000 -ac 2 -c:a pcm_s16le "$destination"
}
convert_sound interface scroll_001 sweep
convert_sound interface scroll_003 sweep-wide
convert_sound interface maximize_001 rise
convert_sound interface minimize_001 fall
convert_sound interface click_001 click
convert_sound interface tick_001 tick
convert_sound interface drop_001 pop
convert_sound interface pluck_001 pluck
convert_sound interface switch_001 switch
convert_sound interface glitch_001 glitch
convert_sound interface confirmation_001 confirm
convert_sound interface error_002 alert
convert_sound interface glass_001 glass
convert_sound interface bong_001 bong
convert_sound impact impactGeneric_light_000 impact
convert_sound impact impactSoft_heavy_000 thump
convert_sound impact impactPunch_heavy_000 punch
convert_sound impact impactWood_medium_000 wood
convert_sound impact impactMetal_heavy_000 metal
convert_sound impact impactBell_heavy_000 bell
