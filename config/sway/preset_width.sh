#!/bin/bash
# preset_width.sh — cycle the focused window's width through presets, like
# niri's switch-preset-column-width (Mod+R) / switch-preset-column-width-back
# (Mod+Shift+R). sway has no preset-width concept, so the cycle position
# lives in a per-window state file and the resize is applied as ppt.
#
# Usage: preset_width.sh [forward|back]   (default: forward)
#
# Caveat: ppt is relative to the PARENT container, so inside a split the
# preset applies to the branch, not the whole workspace width.

set -euo pipefail

dir="${1:-forward}"
presets=(100 66 50 33)

focused=$(swaymsg -t get_tree | jq -c '[.. | objects | select(.focused? == true)][0]')
if [ -z "$focused" ] || [ "$focused" = "null" ]; then
    exit 0
fi
type=$(jq -r '.type' <<<"$focused")
case "$type" in
    con | floating_con) ;;
    *) exit 0 ;;
esac

id=$(jq -r '.id' <<<"$focused")
state_dir="${XDG_RUNTIME_DIR:-/tmp}/sway-preset-width"
mkdir -p "$state_dir"
state="$state_dir/$id"

# Reap state files for windows that no longer exist: the id is a container
# id, so a closed window's file would otherwise linger for the rest of the
# session (one small file per window you ever cycled).
live_ids=$(swaymsg -t get_tree -r |
    jq -r '.. | objects | select(.type? == "con" and .pid? != null) | .id' |
    sort -u)
for f in "$state_dir"/*; do
    [ -e "$f" ] || continue
    case " $(echo "$live_ids" | tr '\n' ' ') " in
        *" $(basename "$f") "*) ;;
        *) rm -f "$f" ;;
    esac
done

idx=0
if [ -s "$state" ]; then
    v=$(cat "$state" 2>/dev/null || echo 0)
    case "$v" in
        '' | *[!0-9]*) idx=0 ;;
        *) idx=$v ;;
    esac
fi

count=${#presets[@]}
case "$dir" in
    back) idx=$(( (idx - 1 + count) % count )) ;;
    *)    idx=$(( (idx + 1) % count )) ;;
esac

echo "$idx" > "$state"
swaymsg -q resize set width "${presets[$idx]}" ppt
