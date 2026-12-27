import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick
import "../common/Outputs.js" as Outputs

// Whether notifications are muted, which the bell's right click (Bar.qml)
// switches. Notification.qml shows no popups while they are, and the sounds that
// come with notifications are muted along.
//
// Owns notificationsettings.json, the same way NightLight.qml owns its file, so
// they stay muted across a restart of the shell and a new login.
//
// The sounds are the apps' own, so two others keep them quiet:
//   - WirePlumber, with its purpura/notification-mute.lua: what chat and mail
//     apps play, and any sound marked as a notification's, goes to an output
//     nobody hears. It's told from here (tell, below).
//   - An app that follows the desktop's Do Not Disturb, itself: purpura-themed
//     (helpers/theme) watches the file, and tells apps through
//     xdg-desktop-portal, as the desktop's "show banners" setting.
Scope {
    id: root

    // Not watched: this is the only writer.
    FileView {
        id: settingsFile
        path: Quickshell.env("HOME") + "/.config/quickshell/notificationsettings.json"
        // Read before the first notification can come in.
        blockLoading: true
        // A fresh install has no file yet - that's not muted, not an error.
        printErrors: false
    }

    property var store: {
        try {
            return JSON.parse(settingsFile.text()) || {}
        } catch (e) {
            return {}
        }
    }

    readonly property bool muted: root.store.muted === true

    function toggle() {
        root.store = Object.assign({}, root.store, { muted: !root.muted })
        settingsFile.setText(JSON.stringify(root.store, null, 2) + "\n")
    }

    // ---------------- the apps ----------------
    // The chat and mail apps installed, going by what each one's .desktop file
    // says it is: they play a sound of their own with a notification, not marked
    // as one. But not the ones for meetings - what they play is the meeting. By
    // every name an app might play it under.
    readonly property var apps: {
        const names = []
        for (const entry of DesktopEntries.applications.values) {
            const isOne = kinds => kinds.some(kind => entry.categories.includes(kind))
            if (isOne(["InstantMessaging", "Chat", "IRCClient", "Email"]) && !isOne(["Telephony", "VideoConference"]))
                names.push(entry.id, entry.name, entry.startupClass)
        }
        return names.filter((name, i) => name && names.indexOf(name) === i)
    }

    // ---------------- telling WirePlumber ----------------
    // There while WirePlumber runs the script and there's an output to keep
    // quiet. WirePlumber forgets what it was told as it stops, so a new one of
    // these is told again.
    readonly property var silentOutput: Pipewire.nodes.values.find(n => n.name === Outputs.silent) ?? null

    // Once it's all caught up: the apps come in one by one.
    onMutedChanged: Qt.callLater(root.tell)
    onAppsChanged: Qt.callLater(root.tell)
    onSilentOutputChanged: Qt.callLater(root.tell)

    // One at a time, in order: each says it all, so the last one is what counts.
    property bool tellAgain: false

    function tell() {
        // No apps read yet, as the shell starts: with none, the ones still
        // muted from before it would be heard for a moment.
        if (!root.silentOutput || DesktopEntries.applications.values.length === 0) return
        if (teller.running) {
            root.tellAgain = true
            return
        }
        teller.command = ["sh", "-c",
            'wpctl settings purpura.notification-apps "$1"; wpctl settings purpura.mute-notifications "$2"',
            "sh", JSON.stringify(root.apps), String(root.muted)]
        teller.running = true
    }

    Process {
        id: teller

        onExited: {
            if (!root.tellAgain) return
            root.tellAgain = false
            root.tell()
        }
    }
}
