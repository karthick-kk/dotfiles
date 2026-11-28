#!/usr/bin/python3
"""workspace_overview.py — visual overview of every sway workspace.

Opened by the Arch launcher in waybar. Renders a full-screen layer-shell
overlay with one tile per workspace (1..10), lists the apps in each, and
switches to the clicked workspace.

Esc, or a click on the backdrop, closes it without switching.

Why a list of app names instead of live thumbnails: sway only renders the
visible workspace, so `grim` cannot capture the hidden ones (unlike GNOME,
where every workspace stays rendered). App names are the honest summary.
"""

import json
import os
import pathlib
import signal
import subprocess
import sys

import gi

gi.require_version("Gtk", "3.0")
# Pin Gdk too: without it PyGObject may resolve Gdk 4.0 (GtkLayerShell's
# typelib pulls GTK in), and the later Gdk 3.0 import then fails.
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, GLib, Gtk, GtkLayerShell  # noqa: E402

# sway names workspaces "1".."10"; Mod+0 selects the tenth.
WORKSPACES = [str(n) for n in range(1, 11)]
MAX_APPS_SHOWN = 3
PID_FILE = pathlib.Path(os.environ.get("XDG_RUNTIME_DIR", "/tmp")) / "sway-workspace-overview.pid"


def toggle_existing():
    """Close the currently running overview; return whether one was found."""
    try:
        pid = int(PID_FILE.read_text().strip())
        cmdline = pathlib.Path(f"/proc/{pid}/cmdline").read_bytes()
        if b"workspace_overview.py" not in cmdline:
            PID_FILE.unlink(missing_ok=True)
            return False
        # Remove the marker before terminating. SIGTERM skips Python's finally
        # block; removing it here prevents a stale PID from surviving a toggle.
        PID_FILE.unlink(missing_ok=True)
        os.kill(pid, signal.SIGTERM)
    except (OSError, ValueError):
        PID_FILE.unlink(missing_ok=True)
        return False
    return True


def claim_instance():
    """Record this process as the sole overview instance."""
    PID_FILE.parent.mkdir(parents=True, exist_ok=True)
    PID_FILE.write_text(str(os.getpid()))


def release_instance():
    """Remove the PID marker only if it still belongs to this process."""
    try:
        if PID_FILE.read_text().strip() == str(os.getpid()):
            PID_FILE.unlink()
    except OSError:
        pass


def main_entry():
    if toggle_existing():
        return 0
    claim_instance()
    try:
        main()
    finally:
        release_instance()
    return 0


def sway_json(*args):
    """Return parsed `swaymsg -t <args> -r`, or None if sway is unreachable."""
    try:
        out = subprocess.run(
            ["swaymsg", "-t", *args, "-r"],
            capture_output=True, text=True, check=True,
        ).stdout
        return json.loads(out)
    except (subprocess.CalledProcessError, json.JSONDecodeError, FileNotFoundError):
        return None


def collect_windows(tree):
    """Map workspace name -> list of app labels (app_id, else XWayland class)."""
    found = {}

    def walk(node, workspace=None):
        node_type = node.get("type")
        if node_type == "workspace":
            workspace = node.get("name")
            found.setdefault(workspace, [])
        if node_type in ("con", "floating_con") and workspace is not None:
            props = node.get("window_properties") or {}
            app = node.get("app_id") or props.get("class") or node.get("class")
            if app:
                found[workspace].append(str(app))
        for key in ("nodes", "floating_nodes"):
            for child in node.get(key) or []:
                walk(child, workspace)

    walk(tree or {})
    return found


def switch_to(workspace):
    # One argv element: swaymsg's getopt would otherwise swallow the flags.
    subprocess.run(
        ["swaymsg", f"workspace --no-auto-back-and-forth number {workspace}"],
        capture_output=True, check=False,
    )


CSS = b"""
window { background-color: transparent; }
#overview-backdrop { background-color: rgba(0, 0, 0, 0.55); }

.tile {
  background-color: rgba(58, 58, 58, 0.94);
  border: 2px solid rgba(255, 255, 255, 0.06);
  border-radius: 14px;
  padding: 0;
  min-width: 190px;
  min-height: 132px;
}
.tile:hover { background-color: rgba(78, 78, 78, 0.97); }
.tile.occupied { background-color: rgba(74, 74, 74, 0.95); }
.tile.focused {
  background-color: rgba(255, 255, 255, 0.16);
  border-color: #ffffff;
}

.tile .number {
  color: rgba(255, 255, 255, 0.88);
  font-size: 30px;
  font-weight: 700;
}
.tile.empty .number { color: rgba(255, 255, 255, 0.30); }

.tile .apps {
  color: rgba(255, 255, 255, 0.72);
  font-size: 11px;
}
.tile.empty .apps { color: rgba(255, 255, 255, 0.32); }
"""


def build_tile(number, apps, is_focused):
    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
    box.set_valign(Gtk.Align.CENTER)
    box.set_halign(Gtk.Align.CENTER)

    num = Gtk.Label(label=number)
    num.get_style_context().add_class("number")
    box.pack_start(num, False, False, 0)

    if apps:
        shown = apps[:MAX_APPS_SHOWN]
        text = "\n".join(shown)
        if len(apps) > MAX_APPS_SHOWN:
            text += f"\n+{len(apps) - MAX_APPS_SHOWN} more"
    else:
        text = "empty"

    label = Gtk.Label(label=text)
    label.get_style_context().add_class("apps")
    label.set_justify(Gtk.Justification.CENTER)
    label.set_line_wrap(True)
    label.set_max_width_chars(20)
    box.pack_start(label, False, False, 0)

    button = Gtk.Button()
    button.add(box)
    context = button.get_style_context()
    context.add_class("tile")
    if apps:
        context.add_class("occupied")
    else:
        context.add_class("empty")
    if is_focused:
        context.add_class("focused")
    button.connect("clicked", lambda *_: (switch_to(number), Gtk.main_quit()))
    button.connect("key-press-event", lambda _button, event: (
        switch_to(number), Gtk.main_quit(), True
    )[2] if event.keyval in (Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space)
    else False)
    button.set_tooltip_text(f"Switch to workspace {number}")
    return button


def main():
    workspaces = sway_json("get_workspaces") or []
    focused = next((w.get("name") for w in workspaces if w.get("focused")), None)
    windows = collect_windows(sway_json("get_tree"))

    window = Gtk.Window()
    window.set_decorated(False)
    window.set_resizable(False)
    window.set_can_focus(True)
    window.set_focus_on_map(True)
    window.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)

    GtkLayerShell.init_for_window(window)
    GtkLayerShell.set_namespace(window, "sway-overview")
    GtkLayerShell.set_layer(window, GtkLayerShell.Layer.OVERLAY)
    for edge in (GtkLayerShell.Edge.TOP, GtkLayerShell.Edge.BOTTOM,
                 GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
        GtkLayerShell.set_anchor(window, edge, True)
    # Own the keyboard so Esc always works while the overlay is open.
    GtkLayerShell.set_keyboard_mode(window, GtkLayerShell.KeyboardMode.EXCLUSIVE)
    GtkLayerShell.set_exclusive_zone(window, -1)

    # A plain Box, not an EventBox: EventBox owns a separate GdkWindow and
    # swallows button presses before the tile buttons can see them, which
    # makes every tile unclickable. A Box has no window, so clicks on tiles
    # reach the buttons and clicks on the backdrop bubble up to the window.
    backdrop = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    backdrop.set_name("overview-backdrop")

    grid = Gtk.Grid()
    grid.set_row_spacing(14)
    grid.set_column_spacing(14)
    grid.set_halign(Gtk.Align.CENTER)
    grid.set_valign(Gtk.Align.CENTER)

    for index, number in enumerate(WORKSPACES):
        apps = windows.get(number, [])
        tile = build_tile(number, apps, number == focused)
        grid.attach(tile, index % 5, index // 5, 1, 1)

    backdrop.add(grid)
    window.add(backdrop)

    provider = Gtk.CssProvider()
    provider.load_from_data(CSS)
    Gtk.StyleContext.add_provider_for_screen(
        Gdk.Screen.get_default(), provider,
        Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
    )

    def on_key_press(_widget, event):
        # Must return a bool: GTK treats None as "not handled" and may warn.
        if event.keyval == Gdk.KEY_Escape:
            Gtk.main_quit()
            return True
        # Gratuitous: usable if the user switches keyd to send Grave directly.
        # Sway normally intercepts Mod+Grave first, so the real toggle is the
        # PID check in main_entry().
        if event.keyval == Gdk.KEY_grave:
            Gtk.main_quit()
            return True
        # Number shortcuts mirror sway's own binds: 1-9 pick that workspace,
        # 0 picks the tenth (Mod+0).
        char = Gdk.keyval_name(event.keyval) or ""
        if len(char) == 1 and char.isdigit():
            target = "10" if char == "0" else char
            switch_to(target)
            Gtk.main_quit()
            return True
        return False

    def on_click(_widget, _event):
        # Only reached when a click missed every tile (tiles consume theirs).
        Gtk.main_quit()
        return True

    window.connect("key-press-event", on_key_press)
    window.connect("button-press-event", on_click)
    window.connect("map-event", lambda *_: (window.grab_focus(), False)[1])
    window.connect("destroy", Gtk.main_quit)
    window.show_all()
    Gtk.main()


if __name__ == "__main__":
    sys.exit(main_entry())
