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
