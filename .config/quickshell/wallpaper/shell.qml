import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "WallpaperLogic.js" as Logic

// purpura's wallpaper: a window on the background layer of every monitor,
// showing what Settings > General > Style > Wallpaper has for it
// (wallpapers.json - see WallpaperLogic.js; Backdrop.qml draws it). Its own
// Quickshell instance, so it stays up while the shell restarts:
// ~/.config/hypr/scripts/wallpaper.sh starts it at login, and the shell
// whenever it starts, should it not be running.
//
// The Purpura wallpaper is drawn in the color picked, following it as the
// shell fades: the shell hands its color over while it moves (frame by
// frame, over this socket), and themesettings.json has it otherwise - when
// this starts, or should it change with no shell about.
ShellRoot {
    id: root

    // Not reloaded as its files change: purpura.sh starts it again once an
    // update has replaced them all.
    settings.watchFiles: false

    readonly property string home: Quickshell.env("HOME")
    readonly property string defaultImage: root.home + "/.config/hypr/wallpapers/default.png"

    // ---------------- what each monitor shows ----------------
    FileView {
        id: wallpapersFile

        path: root.home + "/.config/quickshell/wallpapers.json"
        // Read before any window opens, so each comes up with its own.
        blockLoading: true
        watchChanges: true
        // No file yet is every monitor on the Purpura wallpaper.
        printErrors: false
        onFileChanged: reload()
    }

    readonly property var wallpapers: Logic.parse(wallpapersFile.text())

    // The first start after hyprpaper: what hyprpaper.conf showed, taken
    // over - unless that's only the wallpaper purpura came with.
    FileView {
        id: hyprpaperFile

        path: root.home + "/.config/hypr/hyprpaper.conf"
        preload: false
        blockLoading: true
        printErrors: false
    }

    // ---------------- the color picked ----------------
    // A fade from fadeFrom to fadeTo as fadeProgress goes 0 -> 1, the way the
    // shell's own (Theme.qml) goes.
    property string fadeFrom: Logic.BASE_COLOR
    property string fadeTo: Logic.BASE_COLOR
    property real fadeProgress: 1
    property int fadeMs: 500
    readonly property string accent: root.fadeProgress >= 1
        ? root.fadeTo
        : Logic.mix(root.fadeFrom, root.fadeTo, root.fadeProgress)

    // When the shell last handed a color over.
    property double liveAt: 0
    property bool started: false

    NumberAnimation {
        id: fade

        target: root
        property: "fadeProgress"
        from: 0
        to: 1
        duration: root.fadeMs
        easing.type: Easing.InOutCubic
    }

    FileView {
        id: themeFile

        path: root.home + "/.config/quickshell/themesettings.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: if (root.started) root.themeChanged()
    }

    // The color purpura was installed in, for want of themesettings.json.
    FileView {
        id: installedFile

        path: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/purpura/highlight"
        blockLoading: true
        printErrors: false
    }

    // The color themesettings.json has (and how long the shell fades), or
    // the one purpura was installed in without it.
    function themeColor() {
        let hex = ""
        try {
            const stored = JSON.parse(themeFile.text())
            const rgb = Logic.rgbOf(stored && stored.primary)
            if (rgb) hex = Logic.hexOf(rgb)
            if (stored && Number(stored.fadeMs) > 0) root.fadeMs = Math.min(5000, Number(stored.fadeMs))
        } catch (e) {
        }
        if (hex !== "") return hex
        const installed = Logic.rgbOf(installedFile.text().trim())
        return installed ? Logic.hexOf(installed) : Logic.BASE_COLOR
    }

    // The file changed: the shell's handing this color over itself, frame by
    // frame - unless it hasn't for a moment, and then this fades there on its
    // own.
    function themeChanged() {
        if (Date.now() - root.liveAt < 1000) return
        const hex = root.themeColor()
        if (hex === root.fadeTo) return
        root.fadeFrom = root.accent
        root.fadeTo = hex
        fade.restart()
    }

    function live(text) {
        const rgb = Logic.rgbOf(text)
        if (!rgb) return
        fade.stop()
        root.fadeFrom = Logic.hexOf(rgb)
        root.fadeTo = root.fadeFrom
        root.fadeProgress = 1
        root.liveAt = Date.now()
    }

    // Follow wallpaper color: the monitor whose next image waits for the
    // shell to set the accent from it (Backdrop.qml's gated), "" for none.
    property string followed: ""
    signal released(string file)

    // The shell's Theme.qml connects as it starts, and sends lines: "#rrggbb",
    // the color it's drawn in; "follow NAME" (or "follow " for none); and
    // "go /path/to/image", the held image's color set.
    SocketServer {
        active: true
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/purpura-wallpaper.sock"
        handler: Socket {
            onConnectedChanged: if (!connected) root.followed = ""
            parser: SplitParser {
                onRead: (line) => {
                    if (line.startsWith("follow ")) root.followed = line.slice(7).trim()
                    else if (line.startsWith("go ")) root.released(line.slice(3))
                    else root.live(line.trim())
                }
            }
        }
    }

    // recolor.frag built (make -C ~/.config/quickshell/helpers wallpaper);
    // HueSaturation stands in for it until then.
    FileView {
        id: shaderFile

        path: Quickshell.shellPath("recolor.frag.qsb")
        blockLoading: true
        printErrors: false
    }

    readonly property string shader: shaderFile.loaded ? Logic.fileUrl(shaderFile.path) : ""

    Component.onCompleted: {
        const hex = root.themeColor()
        root.fadeFrom = hex
        root.fadeTo = hex
        root.fadeProgress = 1
        root.started = true

        if (wallpapersFile.text().trim() === "") {
            const moved = Logic.fromHyprpaper(hyprpaperFile.text(), root.home)
            if (moved) wallpapersFile.setText(Logic.stringify(moved))
        }
    }

    // ---------------- what's on screen ----------------
    // Each monitor's image, once it's faded in, for anything that wants to
    // know (a color to match the wallpaper, say): kept in
    // $XDG_RUNTIME_DIR/purpura-wallpaper.json as
    // {"monitors": {"DP-1": {"file": "/abs/path", "mode": "static"}}} -
    // mode "purpura" being default.png, drawn in the color picked.
    // With "pending": {"monitor", "file"} too while a followed monitor holds
    // its next image back for the shell (see Backdrop.qml's gated).
    // And "turns": {"DP-1": ms since the epoch} - when each Dynamic monitor
    // turns next (the carousel counts down to it).
    property var shownImages: ({})
    property var pending: null
    property var turnTimes: ({})

    function turn(monitor, at) {
        const next = {}
        for (const s of Quickshell.screens) {
            if (s.name === monitor) {
                if (at > 0) next[monitor] = at
            } else if (root.turnTimes[s.name]) {
                next[s.name] = root.turnTimes[s.name]
            }
        }
        root.turnTimes = next
        shownWrite.restart()
    }

    function report(monitor, file, mode) {
        const next = {}
        for (const s of Quickshell.screens) {
            if (s.name === monitor) next[monitor] = { file: file, mode: mode }
            else if (root.shownImages[s.name]) next[s.name] = root.shownImages[s.name]
        }
        root.shownImages = next
        if (root.pending && root.pending.monitor === monitor) root.pending = null
        shownWrite.restart()
    }

    // Written at once: the shell's waited on.
    function announce(monitor, file) {
        root.pending = { monitor: monitor, file: file }
        shownWrite.stop()
        root.writeShown()
    }

    function writeShown() {
        const state = { monitors: root.shownImages }
        if (root.pending) state.pending = root.pending
        if (Object.keys(root.turnTimes).length > 0) state.turns = root.turnTimes
        shownFile.setText(JSON.stringify(state, null, 2) + "\n")
    }

    // One write for monitors that change together.
    Timer {
        id: shownWrite

        interval: 100
        onTriggered: root.writeShown()
    }

    FileView {
        id: shownFile

        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/purpura-wallpaper.json"
        // Only ever written.
        preload: false
        printErrors: false
    }

    // ---------------- the windows ----------------
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: window

            required property ShellScreen modelData

            screen: window.modelData
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "purpura-wallpaper"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            color: "black"

            Backdrop {
                id: backdrop

                anchors.fill: parent
                gated: root.followed !== "" && root.followed === window.modelData.name
                onUpcoming: (file) => root.announce(window.modelData.name, file)
                entry: Logic.entryFor(root.wallpapers, window.modelData.name)
                defaultImage: root.defaultImage
                accent: root.accent
                shader: root.shader
                pixelSize: Qt.size(Math.round(window.modelData.width * window.modelData.devicePixelRatio),
                                   Math.round(window.modelData.height * window.modelData.devicePixelRatio))
                onShown: (file, mode) => root.report(window.modelData.name, file, mode)
                onTurnAtChanged: root.turn(window.modelData.name, backdrop.turnAt)
                Component.onCompleted: root.turn(window.modelData.name, backdrop.turnAt)
            }

            Connections {
                target: root

                function onReleased(file) {
                    backdrop.release(file)
                }
            }
        }
    }
}
