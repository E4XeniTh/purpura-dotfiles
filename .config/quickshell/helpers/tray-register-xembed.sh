#!/usr/bin/env bash
# Registers xembedsniproxy's tray icons (Wine/Proton apps' - see hypr/purpura.lua's
# TRAY ICONS FROM X11 APPS) with whichever StatusNotifierWatcher is running now.
# xembedsniproxy registers each icon once, and again only when the watcher's name
# goes from no owner to one - not when it passes straight from one owner to the
# next. kded6 (started by KDE apps, Dolphin among them) queues for that name, so
# it takes it straight from the shell the moment the shell's process ends, and
# those icons never reach it, while other apps register theirs again. The shell
# runs this as it starts (components/bar/Tray.qml); an icon registered twice is
# ignored the second time.
#
# usage: tray-register-xembed.sh
set -uo pipefail

mapfile -t pids < <(pgrep -x xembedsniproxy)
((${#pids[@]})) || exit 0

sni=org.kde.StatusNotifierItem
registered=0
# Each icon is on a D-Bus connection of its own, with its item at /StatusNotifierItem.
while read -r name pid _; do
    [[ " ${pids[*]} " == *" $pid "* ]] || continue
    busctl --user get-property "$name" /StatusNotifierItem "$sni" Id >/dev/null 2>&1 || continue
    busctl --user call org.kde.StatusNotifierWatcher /StatusNotifierWatcher \
        org.kde.StatusNotifierWatcher RegisterStatusNotifierItem s "$name" >/dev/null &&
        registered=$((registered + 1))
done < <(busctl --user list --unique --no-legend 2>/dev/null)

echo "tray-register-xembed.sh: $registered xembedsniproxy icon(s) registered" >&2
