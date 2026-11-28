#!/bin/bash
# screenshot.sh — sway port of niri's screenshot actions.
#
# Saves to niri's screenshot-path layout (~/Pictures/Screenshots/"Screenshot
# from <timestamp>.png") and copies the image to the clipboard, like niri's
# built-in screenshot UI.
#
# Usage: screenshot.sh [area|full|window]
#   area   — select a region with slurp           (Print / Mod+S)
#   full   — the focused monitor, full screen     (Ctrl+Print)
#   window — the focused window                   (Alt+Print)

set -euo pipefail

mode="${1:-area}"
dir="$HOME/Pictures/Screenshots"
mkdir -p "$dir"
file="$dir/Screenshot from $(date +'%Y-%m-%d %H-%M-%S').png"

case "$mode" in
    area)
        geom=$(slurp)  # exits non-zero (and aborts via set -e) on Escape
        grim -g "$geom" "$file"
        ;;
    full)
        out=$(swaymsg -t get_outputs | jq -r '.[] | select(.focused == true) | .name')
        if [ -n "$out" ]; then
            grim -o "$out" "$file"
        else
            grim "$file"
        fi
        ;;
    window)
        geom=$(swaymsg -t get_tree | jq -r '[.. | objects | select(.focused? == true)][0].rect | "\(.x),\(.y) \(.width)x\(.height)"')
        grim -g "$geom" "$file"
        ;;
    *)
        echo "usage: $0 [area|full|window]" >&2
        exit 2
        ;;
esac

wl-copy < "$file"
notify-send -a sway "Screenshot" "Saved and copied: $file" 2>/dev/null || true
