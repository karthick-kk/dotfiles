#!/bin/bash
# maximize_toggle.sh — niri's maximize-window-to-edges for sway.
#
# Under niri, Mod+M fills the work area (screen edges, waybar stays visible)
# and Mod+F is true fullscreen. sway's tile layout has no "maximize" state,
# and ppt resizing on a TILED container is a silent no-op (verified: `resize
# set width 100 ppt height 100 ppt` returns success but changes nothing), so
# this emulates it by FLOATING the focused window and sizing it to the
# workspace's usable rect (which excludes the bar). Pressing again restores
# tiling.
#
# State lives in a sway container MARK on the window itself, so it survives
# script restarts and never goes stale after windows close (the previous
# per-ID state files did, leaving wedged "already maximized" behaviour).

set -uo pipefail

MARK="__sway_maximized"

# The focused window, or exit silently if focus isn't a real window.
focused=$(swaymsg -t get_tree -r |
    jq -c '[.. | objects | select(.focused? == true)][0] // empty')
[ -n "$focused" ] || exit 0
case "$(jq -r '.type // empty' <<<"$focused")" in
    con | floating_con) ;;
    *) exit 0 ;;  # workspace or output has focus
esac
id=$(jq -r '.id' <<<"$focused")

# NB: join the command into ONE argv element — swaymsg's getopt would
# otherwise treat its own long-ish flags (--add) as swaymsg options and fail.
run() {
    local cmd
    cmd=$(printf '%s ' "$@")
    swaymsg -q "${cmd% }" 2>/dev/null || true
}

if jq -e --arg m "$MARK" '.marks | index($m)' <<<"$focused" >/dev/null; then
    # ---- restore: back to tiling, drop the mark
    run "[con_id=$id]" floating disable
    run "[con_id=$id]" unmark "$MARK"
    exit 0
fi

# ---- maximize: float and fill the usable area of the focused workspace.
# The workspace rect already excludes the bar (that's the usable area) and is
# in global layout coordinates, so it works on any output.
ws_rect=$(swaymsg -t get_workspaces -r |
    jq -c '[.[] | select(.focused)][0].rect // empty')

if [ -n "$ws_rect" ] && [ "$ws_rect" != "null" ]; then
    x=$(jq -r '.x' <<<"$ws_rect")
    y=$(jq -r '.y' <<<"$ws_rect")
    w=$(jq -r '.width' <<<"$ws_rect")
    h=$(jq -r '.height' <<<"$ws_rect")
    run "[con_id=$id]" floating enable
    # sway needs a beat to transition tiled→floating before the resize
    # arrives, otherwise `resize set ... px` silently no-ops on the
    # still-tiling container (verified: 0.1s is enough).
    sleep 0.1
    run "[con_id=$id]" resize set width "$w" px height "$h" px
    run "[con_id=$id]" move absolute position "$x" "$y"
else
    # Last resort: float and fill the parent container.
    run "[con_id=$id]" floating enable
    sleep 0.1
    run "[con_id=$id]" resize set width 100 ppt height 100 ppt
fi

run "[con_id=$id]" mark --add "$MARK"
