#!/usr/bin/env bash
# Asks a tray item for its own right-click menu, with the tray standard's
# ContextMenu call - for an item that has no menu for the bar to show itself
# (components/bar/Tray.qml). A Wine or Proton app's icon is one: xembedsniproxy
# passes the call on as a right click on the icon, and the app opens its own
# menu. Quickshell makes no such call, and doesn't say which bus name an item
# is on, so the item is found among the registered ones by its id and title.
#
# usage: tray-context-menu.sh ID [TITLE]
set -uo pipefail

want_id=$1
want_title=${2-}
sni=org.kde.StatusNotifierItem

items=$(busctl --user --json=short get-property org.kde.StatusNotifierWatcher \
    /StatusNotifierWatcher org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems |
    jq -r '.data[]') || exit 1

# Where the menu goes: the mouse, in Hyprland's layout coordinates, which are
# the X ones xembedsniproxy wants.
read -r x y < <(hyprctl cursorpos -j 2>/dev/null | jq -r '"\(.x | floor) \(.y | floor)"' 2>/dev/null)
[[ ${x-} =~ ^-?[0-9]+$ && ${y-} =~ ^-?[0-9]+$ ]] || { x=0; y=0; }

prop() {
    busctl --user --json=short get-property "$1" "$2" "$sni" "$3" 2>/dev/null | jq -r '.data // empty'
}

while IFS= read -r item; do
    [[ -n $item ]] || continue
    # "service/path", or a bare service on the standard path.
    if [[ $item == */* ]]; then
        service=${item%%/*}
        path=/${item#*/}
    else
        service=$item
        path=/StatusNotifierItem
    fi
    [[ $(prop "$service" "$path" Id) == "$want_id" ]] || continue
    [[ $(prop "$service" "$path" Title) == "$want_title" ]] || continue
    exec busctl --user call "$service" "$path" "$sni" ContextMenu ii "$x" "$y"
done <<< "$items"

echo "tray-context-menu.sh: no tray item with id '$want_id' and title '$want_title'" >&2
exit 1
