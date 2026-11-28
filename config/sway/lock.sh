#!/bin/sh
# lock.sh — screen lock for sway: capture the live screen, blur + dim it, and
# feed it to swaylock as the background image.
#
# sway port of niri/lock.sh. Plain swaylock (no -effects build), so the blur
# is done with grim + ImageMagick. The output is auto-detected from sway
# instead of hardcoded, so this works on any monitor layout.
#
# Used by the Mod+L bind in ~/.config/sway/config.

set -eu

# Focused output; fall back to the first one sway reports.
out=$(swaymsg -t get_outputs -r 2>/dev/null |
    jq -r '([.[] | select(.focused)][0] // .[0]).name // empty' 2>/dev/null) || true
if [ -z "${out:-}" ]; then
    echo "lock.sh: could not determine the focused output" >&2
    exit 1
fi

shot="${XDG_RUNTIME_DIR:-/tmp}/sway-lock-${out}.png"

# Capture the current screen. -o specific output avoids multi-monitor surprises.
grim -o "$out" -t png "$shot"

# Blur + darken, GDM-style: 0x13 box blur (~swaylock-effects effect-blur=13x13)
# then dim 45% toward black to simulate effect-vignette dimming.
magick "$shot" \
    -blur 0x13 \
    -fill black -colorize 45 \
    "$shot"

# Plain-swaylock-compatible config. Kept inline so a legacy
# ~/.config/swaylock/config with swaylock-effects-only directives is never
# loaded (those break the plain build). Colours: Dracula.
lock_conf="${XDG_RUNTIME_DIR:-/tmp}/sway-swaylock.conf"
cat > "$lock_conf" <<'EOF'
ignore-empty-password
show-failed-attempts
color=282A36
font=Inter
indicator-radius=200
indicator-thickness=20
line-color=282A36
ring-color=BD93F9
inside-color=282A36
key-hl-color=50FA7B
separator-color=00000000
text-color=F8F8F2
line-ver-color=BD93F9
ring-ver-color=BD93F9
inside-ver-color=282A36
text-ver-color=8BE9FD
ring-wrong-color=FF5555
text-wrong-color=FF5555
inside-wrong-color=282A36
inside-clear-color=282A36
text-clear-color=8BE9FD
ring-clear-color=8BE9FD
line-clear-color=8BE9FD
line-wrong-color=282A36
bs-hl-color=8BE9FD
EOF

# NB: no auto DPMS/power-off timer here. GPU power-off can leave the display
# permanently black on nvidia-drm modeset=1 (NVKMS GEM alloc failure on wake
# -> hard reset). Locking stays on; the monitor is switched off manually.
cleanup() {
    rm -f "$shot" "$lock_conf"
}
trap cleanup EXIT INT TERM

# Foreground: blocks until the user authenticates. -c is a fallback colour in
# case the image path somehow fails to load.
swaylock -C "$lock_conf" -i "${out}:${shot}" -s fill -c 282A36
