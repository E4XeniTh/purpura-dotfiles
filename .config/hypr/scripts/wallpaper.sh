#!/bin/bash
# Starts purpura's wallpaper (~/.config/quickshell/wallpaper - its own
# Quickshell instance, see shell.qml there), unless it's running already.
# hyprland.lua's autostart runs this at login, and the shell whenever it
# starts, so a wallpaper that went away comes back with it. What each
# monitor shows is set in Settings > General > Style > Wallpaper.
#
# It took over from hyprpaper, which would draw on the same layer: one
# still running is stopped. (Its hyprpaper.conf is read once, the first
# time, for the wallpapers it showed - see WallpaperLogic.js.)

dir="$HOME/.config/quickshell/wallpaper"
[ -f "$dir/shell.qml" ] || exit 0

# One at a time: login and the shell can both get here at once. The lock
# goes along with qs, and so is held for as long as the wallpaper runs.
lock="${XDG_RUNTIME_DIR:-/tmp}/purpura-wallpaper.lock"
exec 9>"$lock" || exit 1
flock -n 9 || exit 0

pkill -u "$EUID" -x hyprpaper 2>/dev/null

# -p: the folder's own shell.qml - the shell's ~/.config/quickshell/shell.qml
# being there, `qs -c` wouldn't find it. -n: no second copy.
exec qs -p "$dir" -n
