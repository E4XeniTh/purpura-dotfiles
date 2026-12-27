.pragma library

// Where sound can play: the outputs the bar's volume menu and Settings > Sound
// list.

// The one muted notifications play to, which nobody hears - WirePlumber's
// purpura/notification-mute.lua makes it (see components/system/
// NotificationMute.qml). Other apps list it too; the shell doesn't.
var silent = "purpura-silent"

function all(nodes) {
    return nodes.filter(n => n.audio && !n.isStream && n.isSink && n.name !== silent)
}
