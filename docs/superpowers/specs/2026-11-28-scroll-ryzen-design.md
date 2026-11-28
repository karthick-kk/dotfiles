# scroll-ryzen — swap sway for Scroll, keep everything else working

Date: 2026-11-28
Branch: `scroll-ryzen` (cut from `sway-ryzen`)
Status: approved design, pending implementation plan

## Goal

Replace the sway session with [Scroll](https://github.com/dawsers/scroll) —
a sway fork with a PaperWM-style scrolling layout — as the default session,
with all animations enabled and Scroll's workspace-zoom / overview / jump
features bound. The sway session remains installed and selectable at GDM as
a fallback.

## Non-goals

- No changes to the niri configs or the main branch.
- No removal of the sway session, configs, or its helper scripts.
- No hyprland work.

## Verified compatibility facts (source-level)

These were verified against Scroll's master tree, not assumed:

- **IPC**: `sway/ipc-server.c` sets `I3SOCK`, `SWAYSOCK` and `SCROLLSOCK` to
  the same socket path. Waybar's `sway/workspaces` / `sway/window` modules
  and every `swaymsg`-based helper script keep working unchanged.
  `scrollmsg` is swaymsg renamed, plus extensions (`get_scroller`,
  `get_spaces`, `get_bindings`, `lua_eval`; events `scroller`, `trails`).
- **Layout**: all sway/i3 layouts are removed; there is no `split` command
  and no `layout` command (only `layout_transpose`, `layout_defaults`,
  `workspace_layout`). The one layout is the scroller.
- **Present command modules** (from `sway/commands/`): `for_window`,
  `assign`, `workspace` (supports `number N` and `--no-auto-back-and-forth`),
  `floating`, `floating_modifier`, `mark`/`unmark`, `move`, `resize`
  (px and ppt), `focus`, `fullscreen`, `kill`, `exec`, `exec_always`,
  `include`, `output` (scale/disable/enable/dpms), `gaps`, `smart_borders`,
  `smart_gaps`, `hide_edge_borders`, `default_border`, `client.*`, `set`,
  `font`, `mode`, `opacity`, `scratchpad`, `sticky`, `xwayland`,
  `focus_follows_mouse`, `ws_auto_back_and_forth`.
- **New commands used**: `toggle_size <this|active|all|reset> <w_frac>
  <h_frac>` (maximize), `cycle_size <h|v> <next|prev>` (width presets),
  `set_mode [<h|v|t> ...]` (insert direction), `scale_workspace
  <incr N|reset|overview>`, `scale_workspaces toggle`, `jump [active|all|
  tiling|floating|workspaces|...]` (easymotion), `overview`.
- **Animations**: an `animations { ... }` config block; per-operation
  enabled/duration/curve; curves are N-order Bezier `var <order> [points]`,
  `var simple` (CSS cubic-bezier), `spring <response_ms> <damping_ratio>`,
  or `decay <rate>`; `crossfade yes|no`; `style <clip|scale>`.
- **NVIDIA**: Scroll does not perform sway's GPU check; no
  `--unsupported-gpu` flag is needed.
- **Session**: upstream `scroll.desktop` is `Exec=scroll`,
  `DesktopNames=scroll;wlroots`.
- **Packaging**: AUR `sway-scroll` (stable) / `sway-scroll-git`; Fedora Terra
  repo; Nix flake; source build is meson/ninja with bundled wlroots and Lua
  >= 5.4.
- **Config**: `~/.config/scroll/config`, `include` supported; scroll does
  NOT support defining environment variables in its config (config `set`
  variables still work).

## Answers locked in with the user

1. **autotiling conflicts** → yes. Removed from the Scroll session (the
   scrolling layout replaces it). Kept for the sway fallback session.
2. **Super/Meta overview** → no conflict. keyd still turns a bare Super tap
   into Meta+Grave; under Scroll that bind runs Scroll's native
   `scale_workspace overview`. The Python overlay
   (`workspace_overview.py`) is retired from active use under Scroll and
   remains the overview for the sway fallback session.
3. **Overview choice** → Scroll's native overview everywhere (Super tap and
   the bar's Arch icon).
4. **Sessions** → both installed; Scroll is the default pick at GDM, sway
   stays as fallback.
5. **Branch** → new `scroll-ryzen` branch off `sway-ryzen`.

## Components

### 1. `config/scroll/config` (new)

Derived from `config/sway/config`. Kept verbatim where safe: font,
`floating_modifier`, `focus_follows_mouse`, client colors, borders/gaps,
`output HDMI-A-2 scale 1.3333333`, autostart execs (lxpolkit, dunst,
gnome-keyring, swaybg, waybar launch.sh), `for_window` app-to-workspace
rules (with the trailing `workspace --no-auto-back-and-forth number N`),
Mod+L lock, screenshots, volume/brightness, Mod+/ cheat sheet, workspace
binds through `ws_toggle.py`, Mod+Tab back_and_forth, Mod+Shift+1..0 moves,
scratchpad-less floating binds, GPU DPMS manual binds, `include
/etc/scroll/config.d/*`.

Changed / added:

| sway-ryzen | scroll-ryzen |
|---|---|
| `exec_always autotiling` | removed |
| `Mod+W layout toggle tabbed splith` | removed (single layout) |
| `Mod+M maximize_toggle.sh` | `toggle_size this 1.0 1.0` |
| `Mod+R / Mod+Shift+R preset_width.sh` | `cycle_size h next` / `cycle_size h prev` |
| `Mod+minus / Mod+equal resize 10 ppt` | `resize shrink/grow width 100 px` |
| `Mod+grave → workspace_overview.py` | `scale_workspace overview` |
| `Mod+Space focus mode_toggle` | `jump active` |
| `Mod+Shift+Tab app_switcher.sh` | `scale_workspaces toggle` (app switcher stays on the bar: right-click dot = wofi window list, middle-click = app_switcher.sh) |
| — | `Mod+[ / Mod+]` → `set_mode h / v` |
| — | `Mod+Shift+, / .` → `scale_workspace incr ±0.05`; `Mod+Ctrl+.` reset |
| — | `animations { ... }` block, upstream defaults, all enabled |
| `swaynag` exit confirm | `scrollnag` (`scrollmsg exit`) |

Note: `keybinds-help.sh` parses the live config; it must prefer
`~/.config/scroll/config` when it exists (small portability tweak), so the
cheat sheet stays truthful under both sessions.

### 2. Waybar

- `launch.sh`: add explicit `*scroll*` detection mapping to `config.sway`
  (the file is named for the IPC backend; Scroll speaks sway's protocol, and
  the module names `sway/*` are Waybar's, not the compositor's). Without
  this, scroll sessions fall through to the swaymsg socket probe and work by
  accident — make it explicit.
- New `config/waybar/scripts/overview.sh`: under Scroll runs
  `scrollmsg scale_workspace overview`; otherwise execs
  `workspace_overview.py`. The Arch icon's `on-click` points here so one bar
  config serves both sessions.

### 3. Session entries

- New `files/wayland-sessions/scroll.desktop` (Exec=scroll, no GPU flag),
  installed user-level by install.sh, same pattern as sway.desktop.
- sway.desktop stays installed as the fallback session.

### 4. install.sh

- Arch deps: add `sway-scroll` via AUR (`aur_install`), keep sway for the
  fallback session; keep autotiling (sway session uses it); keep lua out of
  explicit deps (bundled build pulls it via AUR makedepends).
- Install `config/scroll` → `~/.config/scroll`.
- Install the scroll session entry.
- Non-Arch distros: warn with a pointer to upstream build instructions
  (meson/ninja + Lua >= 5.4, wlroots bundled).
- README: document the scroll-ryzen branch, the feature binds, and that
  autotiling is sway-session-only.

### 5. What stays untouched

`ws_toggle.py`, `screenshot.sh`, `app_switcher.sh`, `lock.sh`,
`maximize_toggle.sh`, `preset_width.sh`, `workspace_overview.py` (all keep
working over SWAYSOCK; the latter two are simply not bound under Scroll),
dunst, foot, keyd (its comment text is already session-neutral after the
earlier update), sunsetr, GTK, wallpaper.

## Error handling / failure modes

- Scroll missing or failing to build: install.sh warns and continues; the
  sway session remains fully functional.
- Unknown command in the ported config (e.g. a stray sway-only directive):
  caught by config validation before deploy (see testing) and at startup via
  scrollnag error output.
- Waybar under Scroll without the explicit detection mapping would still
  work via the socket-probe fallback; the mapping makes it deterministic.
- Rollback: pick "Sway" at GDM; the sway-ryzen branch is untouched.

## Testing

1. Install `sway-scroll` via yay on this machine.
2. Validate the new config without a full session:
   `scroll -C -c ~/.config/scroll/config` if supported (sway fork; verify
   via `scroll --help`), else a headless run
   (`WLR_BACKENDS=headless scroll -c ...`) and read the log for config
   errors.
3. Headless Scroll session smoke test: `scrollmsg -t get_tree`,
   `ws_toggle.py`, `app_switcher.sh` listing, `overview.sh` dispatch (expect
   scrollmsg path), waybar `sway/workspaces` connect.
4. Visual verification of animations/overview/zoom happens at the user's
   next GDM login into the Scroll session (cannot be observed headless);
   sway session re-verified unchanged.
