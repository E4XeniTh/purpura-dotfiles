pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../../wallpaper/WallpaperLogic.js" as Logic

// The avatar the lock screen, the dashboard and rofi show: ~/.face, unless
// Settings > General > Style > Avatar has another image - and drawn in the
// accent color, the way the Purpura wallpaper is (wallpaper/Recolored.qml),
// with "Recolor with the accent" on. Kept in avatarsettings.json, which
// purpura.sh reads too: a change here runs `purpura.sh --avatar`, so rofi
// (~/.local/state/purpura/avatar) shows it as well.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string defaultPath: root.home + "/.face"

    // The image picked - "" for ~/.face.
    property string picked: ""
    property bool recolor: false

    // Not "path"/"source": names a base type could have, and Qt 6.12
    // won't let one be declared again.
    readonly property string imagePath: root.picked !== "" ? root.picked : root.defaultPath
    readonly property string imageUrl: Logic.fileUrl(root.imagePath)

    // recolor.frag built (make wallpaper), for Recolored - HueSaturation
    // stands in until it is.
    readonly property string shader: shaderFile.loaded ? Logic.fileUrl(shaderFile.path) : ""

    function setPath(path) {
        const next = path === root.defaultPath ? "" : path
        if (next === root.picked) return
        root.picked = next
        root.save()
    }

    function setRecolor(on) {
        if (on === root.recolor) return
        root.recolor = on
        root.save()
    }

    function save() {
        settingsFile.setText(JSON.stringify({ path: root.picked, recolor: root.recolor }, null, 2) + "\n")
        rofiTimer.restart()
    }

    FileView {
        id: settingsFile

        path: root.home + "/.config/quickshell/avatarsettings.json"
        // None yet is ~/.face, as it is.
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            let stored = null
            try {
                stored = JSON.parse(settingsFile.text())
            } catch (e) {
            }
            if (!stored || typeof stored !== "object") return
            if (typeof stored.path === "string") root.picked = stored.path.startsWith("/") ? stored.path : ""
            if (typeof stored.recolor === "boolean") root.recolor = stored.recolor
        }
    }

    FileView {
        id: shaderFile

        path: Quickshell.shellPath("wallpaper/recolor.frag.qsb")
        printErrors: false
    }

    // ---------------- rofi's ----------------
    // Once the file's written, and one run at a time.
    Timer {
        id: rofiTimer

        interval: 300
        onTriggered: {
            if (rofiProcess.running) {
                rofiTimer.restart()
                return
            }
            rofiProcess.running = true
        }
    }

    Process {
        id: rofiProcess

        command: ["sh", "-c",
            'state="${XDG_STATE_HOME:-$HOME/.local/state}/purpura"; '
            + 'dir=$(cat "$state/checkout" 2>/dev/null); '
            + '[ -n "$dir" ] && [ -x "$dir/purpura.sh" ] || exit 3; '
            + 'exec "$dir/purpura.sh" --avatar']
        stderr: StdioCollector {
            onStreamFinished: if (text.trim() !== "") console.warn("purpura.sh --avatar: " + text.trim())
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 3)
                console.warn("Avatar: no purpura checkout recorded, so rofi keeps the avatar it has")
        }
    }
}
