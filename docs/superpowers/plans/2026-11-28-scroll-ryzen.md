# scroll-ryzen Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Scroll (dawsers/scroll, a sway fork with a scrolling layout) the default session on the `scroll-ryzen` branch, with all animations enabled and Scroll's native overview/zoom/jump features bound — while the sway session stays installed and fully functional as fallback.

**Architecture:** A new `config/scroll/config` derived from the existing sway config (same IPC, minus sway-only layout commands, plus Scroll's `animations` block and native feature binds). Waybar keeps one bar config; a tiny `overview.sh` dispatcher picks Scroll's native overview or the existing Python overlay per session. Installer grows scroll deps/config/session-entry. Everything else (scripts, dunst, foot, keyd) is untouched.

**Tech Stack:** Scroll (C, sway fork, bundled wlroots), sway/i3 config format, POSIX shell, Waybar JSONC, AUR (`sway-scroll`), systemd user sessions.

**Spec:** `docs/superpowers/specs/2026-11-28-scroll-ryzen-design.md` (read together with this plan; the spec carries the verified compatibility facts).

## Global Constraints

- Branch: all work happens on `scroll-ryzen` (already created from `sway-ryzen`, spec committed as `d27e7b7`). Never commit to `main`.
- The sway session must stay fully functional: do not remove sway configs, scripts, `autotiling`, or the sway session entry.
- Repo convention: absolute `/home/kk` paths stay in committed configs; `install.sh` rewrites them via its `sed` loop.
- Scroll configs must NOT define environment variables (Scroll limitation); config `set` variables are fine.
- No secrets, no `*.bak`/`*.orig`/`__pycache__`/`*.pre-install.*` files committed (`.gitignore` covers most; check `git status` before every commit).
- New shell scripts are POSIX `sh` (matching `launch.sh`/`keybinds-help.sh` style); no bashisms in the new files.
- Every commit passes: `bash -n` on touched shell scripts, `python3 -I /tmp/jsonc_check.py config/waybar/config.sway` when Waybar JSON changed, `sway -c config/sway/config -C` exit 0 (sway config untouched => must stay green).
- The working compositor on this box is sway; Scroll is verified headless this session. Visual confirmation of animations/overview happens at the user's next GDM login — do not claim visual verification headlessly.

---

### Task 1: Install Scroll on this machine (no repo changes)

**Files:**
- None (system package install via AUR).

**Interfaces:**
- Produces: `scroll`, `scrollmsg`, `scrollnag` binaries on PATH, and the `/etc/scroll/config` reference config. Later tasks validate against these.

- [ ] **Step 1: Install the AUR package**

```bash
cd /home/kk/dotfiles-repo
aur_install() { yay --noconfirm -S --needed "$@"; }
aur_install sway-scroll
```

Run it as a plain command (not the function):

```bash
yay --noconfirm -S --needed sway-scroll
```

Expected: build completes; on NVIDIA this can take several minutes (wlroots is bundled and compiled statically). If the AUR build fails, STOP this task, record the error, and continue with Task 2 (config authoring) — the headless verification in Task 6 becomes config-parse-only.

- [ ] **Step 2: Verify the binaries and CLI surface**

```bash
command -v scroll scrollmsg scrollnag
scroll --version | head -1
scroll --help 2>&1 | head -40
```

Expected: all three binaries exist. From `--help`, record whether a `-C`/`--validate` flag exists (needed in Task 6) and whether `-s <socket>` exists (headless socket override).

- [ ] **Step 3: Confirm no repo changes leaked**

```bash
cd /home/kk/dotfiles-repo && git status --porcelain
```

Expected: only `?? docs/superpowers/plans/...` if this plan file is present, nothing else.

---

### Task 2: Create `config/scroll/config` (the ported config)

**Files:**
- Create: `config/scroll/config` (derived from `config/sway/config`)

**Interfaces:**
- Consumes: `config/sway/config` (source of the port).
- Produces: `config/scroll/config` — installed later to `~/.config/scroll/config` by Task 3; validated headlessly in Task 6.

- [ ] **Step 1: Write the assertion script FIRST (the failing test)**

```bash
cat > /tmp/scroll-config-check.sh <<'EOF'
#!/bin/bash
# Fails unless config/scroll/config is a correct Scroll port of the sway config.
set -u
f=/home/kk/dotfiles-repo/config/scroll/config
fail=0
must_not_contain() {  # label, pattern
  if grep -qEn "$2" "$f"; then echo "FAIL: $1"; fail=1; else echo "ok: $1"; fi
}
must_contain() {
  if grep -qE "$2" "$f"; then echo "ok: $1"; else echo "FAIL: $1"; fail=1; fi
}
must_not_contain "no autotiling"                 "autotiling"
must_not_contain "no sway layout command"        "bindsym .*layout (toggle|default)"
must_not_contain "no focus mode_toggle"          "focus mode_toggle"
must_not_contain "no preset_width helper"        "preset_width.sh"
must_not_contain "no maximize helper"            "maximize_toggle.sh"
must_not_contain "no swaynag"                    "swaynag"
must_not_contain "no swaymsg"                    "swaymsg"
must_not_contain "no Python overview"            "workspace_overview.py"
must_not_contain "no app_switcher bind"          "bindsym .*app_switcher.sh"
must_contain    "animations block"               "^animations \{"
must_contain    "animations enabled"             "^\s*enabled yes"
must_contain    "native overview on Mod+grave"   "bindsym --no-repeat \$mod\+grave scale_workspace overview"
must_contain    "zoom in"                        "scale_workspace incr -0.05"
must_contain    "zoom out"                       "scale_workspace incr 0.05"
must_contain    "zoom reset"                     "scale_workspace reset"
must_contain    "all-workspaces overview"        "scale_workspaces toggle"
must_contain    "maximize via toggle_size"       "toggle_size this 1.0 1.0"
must_contain    "width presets via cycle_size"   "cycle_size h next"
must_contain    "width presets back"             "cycle_size h prev"
must_contain    "jump active"                    "jump active"
must_contain    "insert mode h"                  "set_mode h"
must_contain    "insert mode v"                  "set_mode v"
must_contain    "scrollnag exit dialog"          "scrollnag"
must_contain    "exit via scrollmsg"             "scrollmsg exit"
must_contain    "scroll config include"          "include /etc/scroll/config.d/\*"
must_contain    "workspace rules kept"           "for_window \[app_id=\"floorp\"\]"
must_contain    "ws_toggle kept"                 "ws_toggle.py"
must_contain    "lock kept"                      "sway/lock.sh"
must_contain    "output scale kept"              "output HDMI-A-2 scale 1.3333333"
must_contain    "waybar launcher kept"           "exec_always /home/kk/.config/waybar/launch.sh"
must_contain    "swaybg kept"                    "swaybg -m fill"
exit "$fail"
EOF
chmod +x /tmp/scroll-config-check.sh
/tmp/scroll-config-check.sh
```

Expected: FAIL with every `ok:`/`FAIL:` line showing `FAIL` (file does not exist yet — grep errors on missing file count as failure).

- [ ] **Step 2: Seed the file from the sway config**

```bash
cd /home/kk/dotfiles-repo
cp config/sway/config config/scroll/config
```

- [ ] **Step 3: Apply the exact replacements**

Apply each replacement with the Edit tool (exact-match old → new). If any old string is not found, STOP and re-read `config/scroll/config` — the sway config drifted; re-derive from the current file instead of guessing.

3a. Header comment — replace:

```
# Sway config - ported from niri (~/.config/niri/config.kdl)
#
# Appearance (teal borders, pixel borders, zero gaps) is RETAINED from this
# sway setup; everything else mirrors the niri config. cairo-dock is
# intentionally NOT started in this session for now.
#
# Validate with: sway -c ~/.config/sway/config -C
```

with:

```
# Scroll config - ported from the sway-ryzen sway config (same IPC: scroll
# exports SWAYSOCK, so waybar and the swaymsg helpers work unchanged).
#
# Differences from the sway config:
#   - no autotiling: scroll's scrolling layout replaces it entirely
#   - no layout/split commands (scroll removed all sway/i3 layouts)
#   - maximize/width-presets/overview use scroll's native commands
#   - animations enabled (block below)
#
# Validate with: scroll -C -c ~/.config/scroll/config   (or a headless run)
```

3b. autotiling block — delete the whole block (comment + exec line):

```
# Dynamic split tiling, sway's stand-in for niri's column layout.
# Must be ONE command: as two separate exec_always lines sway runs them
# concurrently and the pkill kills the instance the same reload just spawned.
# And it must be `pkill -x` (exact process NAME), not `pkill -f`: with -f the
# pattern also matches this very shell's command line (which ends in
# "exec autotiling"), so the shell killed itself before starting the daemon.
exec_always sh -c 'pkill -x autotiling; sleep 0.2; exec autotiling'
```

replaced with:

```
# NOTE: no autotiling here. Scroll's scroller arranges columns itself
# (set_mode / reorder_auto); there is no split command to drive.
```

3c. include line — replace `include /etc/sway/config.d/*` with `include /etc/scroll/config.d/*`.

3d. Super-tap overview — replace:

```
    # Bare Super tap opens the workspace overview. keyd turns a lone Super tap
    # into Meta+Grave (/etc/keyd/default.conf), and this is the bind it lands
    # on. The bar's Arch launcher runs the same script.
    # Holding Super still works as a normal modifier for every other bind.
    # (The window list is still reachable: right-click a workspace dot in the
    # bar, or Mod+Shift+Tab for the app switcher.)
    bindsym $mod+grave exec --no-startup-id /home/kk/.config/sway/workspace_overview.py
```

with:

```
    # Bare Super tap opens Scroll's native animated overview (keyd turns a
    # lone Super tap into Meta+Grave; this is the bind it lands on). The
    # workspace zooms out, all windows stay visible and interactive.
    # Holding Super still works as a normal modifier for every other bind.
    bindsym --no-repeat $mod+grave scale_workspace overview
```

3e. Exit dialogs — replace:

```
    # Exit sway with a confirm dialog (niri Mod+Shift+E)
    bindsym $mod+Shift+e exec swaynag -t warning -m 'You pressed the exit shortcut. Do you really want to exit sway? This will end your Wayland session.' -B 'Yes, exit sway' 'swaymsg exit'
    # Exit immediately, no dialog (niri Mod+Shift+Q)
    bindsym $mod+Shift+q exec swaymsg exit
```

with:

```
    # Exit scroll with a confirm dialog (niri Mod+Shift+E)
    bindsym $mod+Shift+e exec scrollnag -t warning -m 'You pressed the exit shortcut. Do you really want to exit scroll? This will end your Wayland session.' -B 'Yes, exit scroll' 'scrollmsg exit' -w 500 -e center -y overlay
    # Exit immediately, no dialog (niri Mod+Shift+Q)
    bindsym $mod+Shift+q exec scrollmsg exit
```

3f. Maximize — replace:

```
    # Maximize: window fills the work area, waybar stays visible
    # (niri maximize-window-to-edges; sway has no native maximize, hence the
    # helper script). True fullscreen covers everything (niri fullscreen-window).
    bindsym $mod+m exec --no-startup-id /home/kk/.config/sway/maximize_toggle.sh
    bindsym $mod+f fullscreen toggle
```

with:

```
    # Maximize: scroll's toggle_size fills the viewport (bar stays visible);
    # Mod+M again restores the previous size. True fullscreen covers
    # everything (niri fullscreen-window).
    bindsym $mod+m toggle_size this 1.0 1.0
    bindsym $mod+f fullscreen toggle
```

3g. App switcher / all-workspaces overview — replace:

```
    # App switcher (niri Mod+Shift+Tab)
    bindsym $mod+Shift+Tab exec --no-startup-id /home/kk/.config/sway/app_switcher.sh
```

with:

```
    # All-workspaces overview: every workspace of every monitor, scaled into
    # view; click or jump to pick one. The old wofi app switcher is still
    # reachable from the bar (right-click a workspace dot = window list,
    # middle-click = app_switcher.sh).
    bindsym $mod+Shift+Tab scale_workspaces toggle
```

3h. Floating toggle pair — replace:

```
    # Floating (niri Mod+Shift+Space / Mod+Space)
    bindsym $mod+Shift+space floating toggle
    bindsym $mod+space focus mode_toggle
```

with:

```
    # Floating windows still exist under scroll. Mod+Space now runs scroll's
    # easymotion-style jump (flash labels over every window, type to focus) —
    # the sway mode_toggle it replaces has no scroller equivalent.
    bindsym $mod+Shift+space floating toggle
    bindsym $mod+space jump active
```

3i. Width presets — replace:

```
    # Width presets (niri switch-preset-column-width / -back). sway has no
    # preset widths; the script cycles 100/66/50/33%.
    bindsym $mod+r exec --no-startup-id /home/kk/.config/sway/preset_width.sh
    bindsym $mod+Shift+r exec --no-startup-id /home/kk/.config/sway/preset_width.sh back
    # Fine width adjust, like the resize-mode arrow keys
    bindsym $mod+minus resize shrink width 10 ppt
    bindsym $mod+equal resize grow width 10 ppt
```

with:

```
    # Column width: scroll cycles preset widths natively (no helper script).
    bindsym $mod+r cycle_size h next
    bindsym $mod+Shift+r cycle_size h prev
    # Fine width adjust
    bindsym $mod+minus resize shrink width 100 px
    bindsym $mod+equal resize grow width 100 px
```

3j. New Scroll feature binds — insert directly BEFORE the line `# Config reload (niri live-reloads on save; sway needs an explicit reload)`:

```
    # --- Scroll features -------------------------------------------------
    # Workspace zoom: scale the focused workspace up/down, reset on demand.
    bindsym $mod+Shift+comma scale_workspace incr -0.05
    bindsym $mod+Shift+period scale_workspace incr 0.05
    bindsym $mod+Ctrl+period scale_workspace reset

    # Insert direction: where the next window goes (horizontally/vertically),
    # scroll's replacement for sway's split commands.
    bindsym $mod+bracketleft set_mode h
    bindsym $mod+bracketright set_mode v
```

3k. Animations block — insert directly AFTER the line `smart_gaps off` (and its surrounding blank line):

```

# Animations - upstream Scroll defaults, everything enabled. Curves are
# N-order Beziers ("var N [points]"), "var simple" = CSS cubic-bezier,
# springs/decays replace duration. window_move keeps its overshoot tail.
animations {
    enabled yes
    crossfade yes
    default yes 300 var 3 [ 0.215 0.61 0.355 1 ]
    window_open yes 300 var 3 [ 0 0 1 1 ]
    window_move yes 300 var 3 [ 0.215 0.61 0.355 1 ] off 0.05 6 [0 0.6 0.4 0 1 0 0.4 -0.6 1 -0.6]
    window_size yes spring 500 1
    workspace_switch yes 500 var simple [ 0.215 0.61 0.355 1 ]
    window_fullscreen yes 500 var simple [ 0.3 0.5 0.4 1 ]
    jump yes 500 var simple [ 0.215 0.61 0.355 1 ]
    layer_shell yes 300 var 3 [ 0 0 1 1 ]
    fade_in yes 300 var simple [ 0.32 0 0.67 0 ]
    fade_out yes 300 var simple [ 0.33 1 0.68 1 ]
    gesture yes decay 8
}
```

- [ ] **Step 4: Run the assertion script and verify it passes**

```bash
/tmp/scroll-config-check.sh
```

Expected: every line `ok:`, exit code 0.

- [ ] **Step 5: Static sanity greps**

```bash
cd /home/kk/dotfiles-repo
grep -c 'bindsym' config/scroll/config   # > 30 expected
diff <(grep -oE '^\s*for_window .*' config/sway/config) \
     <(grep -oE '^\s*for_window .*' config/scroll/config) \
  && echo 'for_window rules identical'
```

Expected: for_window rules identical between the two configs.

- [ ] **Step 6: Commit**

```bash
cd /home/kk/dotfiles-repo
git add config/scroll/config
git status --porcelain   # confirm ONLY config/scroll/config is staged
git commit -m "feat(scroll): port sway config to scroll (animations, native overview/zoom/width binds)"
```

---

### Task 3: Session entry + installer support

**Files:**
- Create: `files/wayland-sessions/scroll.desktop`
- Modify: `install.sh` (deps, config dirs, session installs, sed loop, verify text)
- Test: dry-run `./install.sh --no-deps --home /tmp/scroll-test-home`

**Interfaces:**
- Consumes: `config/scroll/config` from Task 2.
- Produces: `install.sh` installs `~/.config/scroll/` and `~/.local/share/wayland-sessions/scroll.desktop`; Task 7 deploys the same files live.

- [ ] **Step 1: Write the session file**

Create `files/wayland-sessions/scroll.desktop` with exactly:

```ini
[Desktop Entry]
Name=Scroll
Comment=An i3-compatible Wayland compositor (sway) with a PaperWM layout
Exec=scroll
Type=Application
# Sets XDG_CURRENT_DESKTOP=scroll, which waybar's launch.sh uses to pick the
# right session config. Matches upstream's scroll.desktop. No
# --unsupported-gpu: scroll does not perform sway's NVIDIA GPU check.
DesktopNames=scroll;wlroots
```

- [ ] **Step 2: installer — Arch deps**

In `install.sh`, in the `pacman)` case, replace:

```bash
      # AUR-only: TUIs the bar/handlers launch, plus a light polkit agent.
      aur_install bluetui impala lxpolkit
```

with:

```bash
      # Scroll compositor (the default session on this branch; sway stays as
      # the fallback session). AUR: sway-scroll bundles its own wlroots.
      aur_install sway-scroll
      # AUR-only: TUIs the bar/handlers launch, plus a light polkit agent.
      aur_install bluetui impala lxpolkit
```

- [ ] **Step 3: installer — config dirs**

Replace:

```bash
install_config_dir "$REPO_DIR/config/sway"    "$TARGET_HOME/.config/sway"
```

with:

```bash
install_config_dir "$REPO_DIR/config/sway"    "$TARGET_HOME/.config/sway"
install_config_dir "$REPO_DIR/config/scroll"  "$TARGET_HOME/.config/scroll"
```

- [ ] **Step 4: installer — sed rewrite loop**

Replace:

```bash
for d in "$TARGET_HOME/.config/sway" "$TARGET_HOME/.config/waybar" "$TARGET_HOME/.config/niri"; do
```

with:

```bash
for d in "$TARGET_HOME/.config/sway" "$TARGET_HOME/.config/scroll" "$TARGET_HOME/.config/waybar" "$TARGET_HOME/.config/niri"; do
```

- [ ] **Step 5: installer — session entries**

Replace (including the comment above it):

```bash
# ---------------------------------------------- 6. sway session entry (NVIDIA)
# On NVIDIA proprietary drivers sway must launch with --unsupported-gpu or it
# refuses to start ("Proprietary Nvidia drivers are in use"). The user-level
# entry is preferred over editing /usr/share/wayland-sessions/sway.desktop,
# which gets reverted on every sway package update.
log "6/7 Installing sway session entry (--unsupported-gpu for NVIDIA)"
SESSION_DIR="$TARGET_HOME/.local/share/wayland-sessions"
install -Dm644 "$REPO_DIR/files/wayland-sessions/sway.desktop" "$SESSION_DIR/sway.desktop"
echo "session: $SESSION_DIR/sway.desktop (Exec=sway --unsupported-gpu)"
```

with:

```bash
# ---------------------------------------------- 6. session entries
# scroll needs no GPU flag; sway on NVIDIA needs --unsupported-gpu.
# User-level entries survive package updates (system copies get reverted).
log "6/7 Installing session entries (scroll default, sway fallback)"
SESSION_DIR="$TARGET_HOME/.local/share/wayland-sessions"
install -Dm644 "$REPO_DIR/files/wayland-sessions/scroll.desktop" "$SESSION_DIR/scroll.desktop"
install -Dm644 "$REPO_DIR/files/wayland-sessions/sway.desktop" "$SESSION_DIR/sway.desktop"
echo "sessions: $SESSION_DIR/{scroll,sway}.desktop"
echo "  scroll: Exec=scroll (no GPU flag needed)"
echo "  sway:   Exec=sway --unsupported-gpu (NVIDIA fallback)"
```

- [ ] **Step 6: installer — verify section**

Replace:

```bash
command -v sway && sway --version 2>/dev/null | head -1 || warn "sway not on PATH"
```

with:

```bash
command -v scroll && scroll --version 2>/dev/null | head -1 || warn "scroll not on PATH (Arch: AUR sway-scroll)"
command -v sway && sway --version 2>/dev/null | head -1 || warn "sway not on PATH (fallback session)"
```

- [ ] **Step 7: installer — NVIDIA notes text**

In the final `cat <<EOF` block, replace:

```
NVIDIA notes:
  - Ensure nvidia-drm modeset=1 (kernel param nvidia-drm.modeset=1, or
    /etc/modprobe.d/nvidia-drm.conf containing:
      options nvidia-drm modeset=1)
  - This config deliberately has NO swayidle DPMS timer: unattended GPU
    power-off can leave the display black on nvidia-drm wake. Lock with
    Mod+L; switch the monitor off manually with Mod+Shift+O.
```

with:

```
NVIDIA notes:
  - Scroll does NOT need --unsupported-gpu (no sway-style GPU check).
  - Ensure nvidia-drm modeset=1 (kernel param nvidia-drm.modeset=1, or
    /etc/modprobe.d/nvidia-drm.conf containing:
      options nvidia-drm modeset=1)
  - No DPMS timer on purpose: unattended GPU power-off can leave the
    display black on nvidia-drm wake. Lock with Mod+L; switch the monitor
    off manually with Mod+Shift+O.
```

Keep the rest of the EOF block (branch layout paragraph) as-is.

- [ ] **Step 8: Dry-run the installer and verify**

```bash
cd /home/kk/dotfiles-repo
bash -n install.sh && echo 'syntax OK'
rm -rf /tmp/scroll-test-home && mkdir -p /tmp/scroll-test-home
./install.sh --no-deps --home /tmp/scroll-test-home >/tmp/scroll-install.log 2>&1
echo "exit: $?"
ls /tmp/scroll-test-home/.config/
ls /tmp/scroll-test-home/.local/share/wayland-sessions/
grep -rl '/home/kk' /tmp/scroll-test-home/.config/scroll /tmp/scroll-test-home/.config/waybar || echo 'no source-home paths'
test -x /tmp/scroll-test-home/.config/waybar/scripts/overview.sh && echo 'overview.sh executable'
```

Expected: exit 0; `.config` contains `scroll` and `sway`; sessions dir contains `scroll.desktop` and `sway.desktop`; no `/home/kk` in scroll/waybar configs; overview.sh present and executable (created in Task 4 — if Task 4 has not run yet, this line reports failure; run Task 4 first or note it).

- [ ] **Step 9: Commit**

```bash
cd /home/kk/dotfiles-repo
git add files/wayland-sessions/scroll.desktop install.sh
git commit -m "feat(install): scroll session support (deps, config dir, session entry)"
```

---

### Task 4: Waybar — scroll detection + overview dispatcher

**Files:**
- Modify: `config/waybar/launch.sh` (XDG_CURRENT_DESKTOP case)
- Create: `config/waybar/scripts/overview.sh`
- Modify: `config/waybar/config.sway` (Arch icon on-click)

**Interfaces:**
- Produces: `overview.sh` — POSIX sh, no args, execs the session's overview. Consumed by `config.sway`'s `custom/arch` `on-click`, and by Task 6's headless dispatch test.

- [ ] **Step 1: Write the dispatcher**

Create `config/waybar/scripts/overview.sh` with exactly:

```sh
#!/bin/sh
# Workspace overview dispatcher.
#
# Under scroll: scroll's native animated overview (scale_workspace overview)
# via scrollmsg, which speaks the same IPC socket sway exports.
# Otherwise (sway fallback session): the Python layer-shell grid.
#
# The bar's Arch icon binds on-click here, so one bar config serves both
# sessions.

case "${XDG_CURRENT_DESKTOP:-}" in
    *scroll*)
        exec scrollmsg scale_workspace overview
        ;;
esac

exec "$HOME/.config/sway/workspace_overview.py"
```

- [ ] **Step 2: launch.sh — explicit scroll detection**

In `config/waybar/launch.sh`, replace:

```sh
    case "${XDG_CURRENT_DESKTOP:-}" in
        *Hyprland*) echo hyprland; return ;;
        *sway*)     echo sway;     return ;;
        *niri*)     echo niri;     return ;;
    esac
```

with:

```sh
    case "${XDG_CURRENT_DESKTOP:-}" in
        *Hyprland*) echo hyprland; return ;;
        *scroll*)   echo sway;     return ;;
        *sway*)     echo sway;     return ;;
        *niri*)     echo niri;     return ;;
    esac
```

(`*scroll*` must precede `*sway*` is not required — "scroll" contains no "sway" — but listing it first documents intent. The mapped value is `sway` because the bar config filename and Waybar's `sway/*` module names describe the IPC backend, which scroll shares.)

- [ ] **Step 3: config.sway — Arch icon runs the dispatcher**

In `config/waybar/config.sway`, replace:

```
    "on-click": "/home/kk/.config/sway/workspace_overview.py"
```

with:

```
    "on-click": "/home/kk/.config/waybar/scripts/overview.sh"
```

and update the comment block above it — replace:

```
  // Arch launcher. U+F303 is nf-linux-archlinux, which the bar's own Nerd
  // Font (CaskaydiaMono NF) provides — so this needs no image asset, no
  // image module, and stays crisp at any size. Click opens the visual
  // workspace overview (config/sway/workspace_overview.py).
```

with:

```
  // Arch launcher. U+F303 is nf-linux-archlinux, which the bar's own Nerd
  // Font (CaskaydiaMono NF) provides — so this needs no image asset, no
  // image module, and stays crisp at any size. Click opens the session's
  // workspace overview via scripts/overview.sh: scroll's native animated
  // overview under scroll, the Python layer-shell grid under sway.
```

- [ ] **Step 4: Validate**

```bash
cd /home/kk/dotfiles-repo
bash -n config/waybar/launch.sh config/waybar/scripts/overview.sh && echo 'sh syntax OK'
sh -n config/waybar/scripts/overview.sh && echo 'posix OK'
# String-aware JSONC parse (self-contained; strips full-line // comments only,
# which is all this config uses — URLs inside strings are untouched).
python3 - <<'PY'
import json, re, sys
raw = open('config/waybar/config.sway', encoding='utf-8').read()
stripped = '\n'.join(l for l in raw.splitlines() if not l.lstrip().startswith('//'))
cfg = json.loads(stripped)
mods = [m for m in cfg['modules-left'] + cfg['modules-center'] + cfg['modules-right'] if isinstance(m, str)]
assert 'custom/arch' in mods, 'arch launcher missing'
assert cfg['custom/arch']['on-click'] == '/home/kk/.config/waybar/scripts/overview.sh', cfg['custom/arch']['on-click']
print('config.sway JSON OK; arch on-click ->', cfg['custom/arch']['on-click'])
PY
XDG_CURRENT_DESKTOP=scroll:wlroots bash -c 'case "${XDG_CURRENT_DESKTOP:-}" in *scroll*) echo dispatch-scroll;; esac'
XDG_CURRENT_DESKTOP=sway:wlroots bash -c 'case "${XDG_CURRENT_DESKTOP:-}" in *scroll*) echo dispatch-scroll;; *sway*) echo dispatch-sway;; esac'
```

Expected: syntax OK; the Python check prints the overview.sh path; first case prints `dispatch-scroll`, second `dispatch-sway`.

- [ ] **Step 5: Commit**

```bash
cd /home/kk/dotfiles-repo
git add config/waybar/launch.sh config/waybar/scripts/overview.sh config/waybar/config.sway
git commit -m "feat(waybar): session-aware overview dispatch + explicit scroll detection"
```

---

### Task 5: keybinds-help.sh reads the right config per session

**Files:**
- Modify: `config/sway/keybinds-help.sh`

**Interfaces:**
- Consumes: `~/.config/scroll/config` (Task 2) and `~/.config/sway/config`.
- Produces: same output contract as before (bindsym lines piped to less in a floating foot window), sourced from the running session's config.

- [ ] **Step 1: Replace the config path with session detection**

In `config/sway/keybinds-help.sh`, replace:

```sh
exec foot -a sway-keybinds -W 96x40 -f 'CaskaydiaMono Nerd Font:size=12' -e sh -c '
    i=0
    while [ "$(stty size 2>/dev/null | cut -d" " -f1)" != "40" ] && [ $i -lt 100 ]; do
        sleep 0.05
        i=$((i+1))
    done
    grep -E "^[[:space:]]*bindsym" "$HOME/.config/sway/config" |
```

with:

```sh
exec foot -a sway-keybinds -W 96x40 -f 'CaskaydiaMono Nerd Font:size=12' -e sh -c '
    i=0
    while [ "$(stty size 2>/dev/null | cut -d" " -f1)" != "40" ] && [ $i -lt 100 ]; do
        sleep 0.05
        i=$((i+1))
    done
    # Parse the config of the session that is actually running. The whole
    # body sits inside a single-quoted sh -c string, so use double quotes
    # only in here.
    case "${XDG_CURRENT_DESKTOP:-}" in
        *scroll*) conf="$HOME/.config/scroll/config" ;;
        *)        conf="$HOME/.config/sway/config" ;;
    esac
    grep -E "^[[:space:]]*bindsym" "$conf" |
```

(No nested single quotes: the embedded body must stay inside the outer
`sh -c '...'` string — double quotes only.)

- [ ] **Step 2: Validate**

```bash
cd /home/kk/dotfiles-repo
sh -n config/sway/keybinds-help.sh && echo 'syntax OK'
grep -n 'scroll/config' config/sway/keybinds-help.sh
XDG_CURRENT_DESKTOP=scroll:wlroots sh -c 'case "${XDG_CURRENT_DESKTOP:-}" in *scroll*) echo scroll-config;; *) echo sway-config;; esac'
```

Expected: `syntax OK`; the grep shows the scroll path inside the embedded case; the probe prints `scroll-config`.

- [ ] **Step 3: Commit**

```bash
cd /home/kk/dotfiles-repo
git add config/sway/keybinds-help.sh
git commit -m "fix(keybinds-help): parse the scroll config under scroll sessions"
```

---

### Task 6: Headless Scroll verification

**Files:**
- None created (verification + fix-ups if the config trips Scroll's parser).

**Interfaces:**
- Consumes: `scroll`/`scrollmsg` (Task 1), `config/scroll/config` (Task 2), `overview.sh` (Task 4).
- Produces: evidence the config loads and IPC helpers work under a real Scroll instance.

- [ ] **Step 1: Config validation**

```bash
scroll --help 2>&1 | grep -E '^\s+-C|validate' && echo 'has -C'
scroll -C -c /home/kk/dotfiles-repo/config/scroll/config; echo "validate exit: $?"
```

Expected: exit 0 and no error lines (if `-C` does not exist, skip to Step 2 and treat the headless run as the validation).

- [ ] **Step 2: Boot Scroll headless**

```bash
pkill -f 'scroll -c' 2>/dev/null; sleep 0.5
WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
  setsid -f scroll -c /home/kk/dotfiles-repo/config/scroll/config \
  -s /tmp/scroll-headless.sock >/tmp/scroll-headless.log 2>&1
sleep 3
pgrep -af 'scroll -c' || { echo 'SCROLL DID NOT START'; tail -30 /tmp/scroll-headless.log; }
```

Expected: process alive; log shows the wlroots headless backend. If `-s` is not a valid flag (check `scroll --help`), drop it and export `SCROLLSOCK` from the socket path Scroll prints/logs instead.

- [ ] **Step 3: IPC over both clients**

```bash
export SCROLLSOCK=/tmp/scroll-headless.sock SWAYSOCK=/tmp/scroll-headless.sock
scrollmsg -t get_version
swaymsg -t get_version
scrollmsg -t get_workspaces | jq -r '.[].name' | head
```

Expected: both clients return version/workspaces JSON — proving Waybar's sway modules and every `swaymsg` script will work.

- [ ] **Step 4: ws_toggle.py against headless Scroll**

```bash
export SWAYSOCK=/tmp/scroll-headless.sock
python3 /home/kk/dotfiles-repo/config/sway/ws_toggle.py 3
sleep 0.5
swaymsg -t get_workspaces | jq -r '.[] | select(.focused) | .name'
python3 /home/kk/dotfiles-repo/config/sway/ws_toggle.py 3   # toggle back
```

Expected: first call focuses workspace `3`; second returns to the previous workspace. This proves the sway-specific `workspace --no-auto-back-and-forth number N` command works under Scroll.

- [ ] **Step 5: overview dispatcher dispatches to scrollmsg**

```bash
export SWAYSOCK=/tmp/scroll-headless.sock
XDG_CURRENT_DESKTOP=scroll:wlroots /home/kk/dotfiles-repo/config/waybar/scripts/overview.sh
echo "dispatch exit: $?"
```

Expected: exit 0 (scrollmsg sends `scale_workspace overview`; nothing visible headless, but a non-zero would mean the command was rejected — if rejected, check `/tmp/scroll-headless.log` for the parser error and fix `config/scroll/config` accordingly, then re-run the Task 2 assertion script).

- [ ] **Step 6: Shutdown and record**

```bash
pkill -f 'scroll -c'; sleep 1; pgrep -af 'scroll -c' || echo 'headless scroll stopped'
tail -5 /tmp/scroll-headless.log
```

- [ ] **Step 7: Commit any fix-ups**

Only if Steps 3–5 forced config/script changes:

```bash
cd /home/kk/dotfiles-repo
git add -A
git commit -m "fix(scroll): corrections from headless verification"
```

If nothing changed, no commit.

---

### Task 7: Live deploy, docs, push

**Files:**
- Modify: `README.md`
- Deploy (not committed): `~/.config/scroll/`, `~/.config/waybar/{launch.sh,config.sway,scripts/overview.sh}`, `~/.local/share/wayland-sessions/scroll.desktop`

**Interfaces:**
- Consumes: everything above.
- Produces: the running box's configs match the branch; branch pushed to origin.

- [ ] **Step 1: README — document the scroll-ryzen branch**

In `README.md`, after the NVIDIA requirement section, insert:

````markdown
## Scroll session (branch `scroll-ryzen`)

`scroll-ryzen` swaps the default session from sway to
[Scroll](https://github.com/dawsers/scroll) — a sway fork with a
PaperWM-style scrolling layout. The sway session stays installed as a
fallback; both entries appear at GDM.

- **IPC is unchanged**: scroll exports `SWAYSOCK`, so waybar and every
  `swaymsg`-based script work without modification.
- **autotiling is sway-session-only** — scroll's scroller arranges columns
  itself and has no split command to drive.
- **No `--unsupported-gpu`** — scroll skips sway's NVIDIA GPU check.

Extra binds under scroll:

| keybind | action |
|---|---|
| `Super` (tap) | native animated workspace overview (`scale_workspace overview`) |
| `Mod+Shift+Tab` | all-workspaces overview (`scale_workspaces toggle`) |
| `Mod+Shift+,` / `Mod+Shift+.` | zoom workspace ∓5% (`scale_workspace incr`) |
| `Mod+Ctrl+.` | reset workspace zoom |
| `Mod+Space` | easymotion window jump (`jump active`) |
| `Mod+[` / `Mod+]` | insert next window horizontally / vertically (`set_mode`) |
| `Mod+M` | maximize column (`toggle_size this 1.0 1.0`) |
| `Mod+R` / `Mod+Shift+R` | cycle column width (`cycle_size h next/prev`) |

Animations ship enabled with upstream Scroll's defaults (Bezier/spring/decay
curves, crossfade) — see the `animations` block in `config/scroll/config`.
````

- [ ] **Step 2: Deploy to the live box**

```bash
cd /home/kk/dotfiles-repo
mkdir -p /home/kk/.config/scroll
cp config/scroll/config /home/kk/.config/scroll/config
cp config/waybar/launch.sh /home/kk/.config/waybar/launch.sh
cp config/waybar/config.sway /home/kk/.config/waybar/config.sway
cp config/waybar/scripts/overview.sh /home/kk/.config/waybar/scripts/overview.sh
chmod +x /home/kk/.config/waybar/scripts/overview.sh
install -Dm644 files/wayland-sessions/scroll.desktop /home/kk/.local/share/wayland-sessions/scroll.desktop
```

Then restart the running bar so the Arch icon picks up the dispatcher:

```bash
/home/kk/.config/waybar/launch.sh >/dev/null 2>&1 &
sleep 2
pgrep -cx waybar
```

Expected: 1 instance. The running sway session is unaffected otherwise; Scroll activates at the next GDM login (pick "Scroll").

- [ ] **Step 3: Live smoke test under the RUNNING sway session**

```bash
XDG_CURRENT_DESKTOP=sway:wlroots /home/kk/.config/waybar/scripts/overview.sh & sleep 1.5
pgrep -f 'workspace_overview.py' >/dev/null && echo 'sway path OK (python grid)'
pkill -f 'workspace_overview.py'
```

Expected: the dispatcher still opens the Python grid under sway.

- [ ] **Step 4: Final repo checks**

```bash
cd /home/kk/dotfiles-repo
git status --porcelain
bash -n install.sh config/waybar/launch.sh config/waybar/scripts/overview.sh config/sway/keybinds-help.sh && echo 'all sh OK'
python3 -I /tmp/jsonc_check.py config/waybar/config.sway | head -1
sway -c config/sway/config -C >/dev/null 2>&1; echo "sway -C exit: $?"
grep -rnE '(ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|sk-[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY)' README.md config/ install.sh | grep -v Binary || echo 'secret scan clean'
```

- [ ] **Step 5: Commit docs and push**

```bash
cd /home/kk/dotfiles-repo
git add README.md
git commit -m "docs(readme): scroll-ryzen session, feature binds, autotiling note"
git push -u origin scroll-ryzen
git status -sb | head -2
```

Expected: branch pushed; `scroll-ryzen...origin/scroll-ryzen` in sync.

- [ ] **Step 6: Tell the user how to switch**

Report: log out, pick **Scroll** in GDM (it will also become the remembered default after one login). Super tap opens the animated overview. If anything is wrong, pick **Sway** — it is untouched.
