#!/usr/bin/env python3
"""sway ws_toggle: toggle-focus a numbered workspace (niri ws_toggle port).

Usage: ws_toggle.py <workspace-number>

Press Mod+N once -> focus workspace N (remembering where you were).
Press Mod+N again (while on N) -> return to the remembered workspace.
Press it a third time -> back to N. A two-state back-and-forth on the
same key.

This replaces sway's native `workspace auto_back_and_forth yes`, which is
inert in sway 1.12 (verified: the bounce never triggers with the flag set
from the config file or IPC, for `number N` and by-name targets), while
explicit `workspace back_and_forth` keeps working.

State (target -> previous workspace name) lives in a JSON file so it
survives across key presses. Key presses are serial, so no locking.
"""
import json
import os
import pathlib
import subprocess
import sys


def focused_name():
    """Return the name of the currently focused workspace."""
    out = subprocess.run(
        ["swaymsg", "-t", "get_workspaces", "-r"],
        capture_output=True, text=True, check=True).stdout
    for w in json.loads(out):
        if w.get("focused"):
            return w.get("name")
    return None


def main():
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <workspace-number>", file=sys.stderr)
        sys.exit(2)
    target = sys.argv[1]

    state_file = pathlib.Path(os.environ.get(
        "SWAY_WS_TOGGLE_STATE",
        str(pathlib.Path.home() / ".local/state/sway-ws_toggle.json")))
    state = {}
    if state_file.exists():
        try:
            state = json.loads(state_file.read_text())
        except (ValueError, OSError):
            state = {}

    cur = focused_name()
    prev = state.get(target)

    if cur == target:
        if prev is not None and prev != target:
            dest = prev  # on the target, press again -> go back
        else:
            dest = None  # already on the target, nothing to toggle to
    else:
        dest = target    # go to the target, remember where we are now
        if cur is not None:
            state[target] = cur
            state_file.parent.mkdir(parents=True, exist_ok=True)
            state_file.write_text(json.dumps(state))

    if dest is not None:
        # NB: the command goes as ONE argv element — swaymsg would eat
        # "--no-auto-back-and-forth" as its own option otherwise.
        subprocess.run(
            ["swaymsg", "workspace --no-auto-back-and-forth number "
             + str(dest)],
            capture_output=True, text=True, check=False)


if __name__ == "__main__":
    main()
