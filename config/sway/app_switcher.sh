#!/bin/bash

# List all open applications with their workspace and container ID.
# sway tree nodes carry no back-reference to their workspace, so walk the
# path to each container and take the enclosing workspace node's name.
apps=$(swaymsg -t get_tree | jq -r '
    paths(type == "object") as $p
    | getpath($p) as $n
    | select($n.type? == "con" and $n.app_id? != null)
    | ([range(0; ($p | length) + 1) as $i | getpath($p[:$i])]
       | map(select(.type? == "workspace")) | (first.name // "?")) as $ws
    | "\($n.app_id) - \($n.name // "untitled") [Workspace: \($ws)] \($n.id)"
')

# Use wofi or rofi to display the list and get the selected application
selected=$(echo "$apps" | wofi --show dmenu --prompt "Switch to:")

# Extract the container ID from the selected application
container_id=$(echo "$selected" | grep -oE '[0-9]+$')

# Focus the selected application
if [ -n "$container_id" ]; then
    swaymsg "[con_id=$container_id]" focus
fi
