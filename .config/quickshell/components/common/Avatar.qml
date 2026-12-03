pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../../wallpaper/WallpaperLogic.js" as Logic

// The avatar the lock screen, the dashboard and rofi show: ~/.face, unless
// Settings > General > Style > Avatar has another image - and how it follows
// the accent ("Follow accent": AvatarImage.qml draws it). Kept in
// avatarsettings.json, which purpura.sh reads too: a change here runs
// `purpura.sh --avatar`, so rofi (~/.local/state/purpura/avatar) shows it as
// well.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string defaultPath: root.home + "/.face"

    // The image picked - "" for ~/.face.
    property string picked: ""

    // How it follows the accent, in the order "Follow accent" lists them
    // (wallpaper/Recolored.qml has what each does).
    readonly property var modes: [
        { value: "off", label: "Off" },
        { value: "colorize", label: "Colorize" },
        { value: "colorize-inverted", label: "Colorize inverted" },
        { value: "colorize-edges", label: "Colorize edges" },
        { value: "shift-hue", label: "Shift hue" }
    ]
    property string mode: "off"
    readonly property int modeIndex: Math.max(0, root.modes.findIndex(m => m.value === root.mode))

    // Not "path"/"source": names a base type could have, and Qt 6.12
    // won't let one be declared again.
    readonly property string imagePath: root.picked !== "" ? root.picked : root.defaultPath
    readonly property string imageUrl: Logic.fileUrl(root.imagePath)

    // recolor.frag built (make wallpaper), for Recolored - HueSaturation
    // stands in until it is.
    readonly property string shader: shaderFile.loaded ? Logic.fileUrl(shaderFile.path) : ""
    // edges.frag, for Colorize edges - only colorized until it's built.
    readonly property string edgesShader: edgesFile.loaded ? Logic.fileUrl(edgesFile.path) : ""

    function setPath(path) {
        const next = path === root.defaultPath ? "" : path
        if (next === root.picked) return
        root.picked = next
        root.save()
    }

    function setMode(mode) {
        if (mode === root.mode) return
        root.mode = mode
        root.save()
    }

    function save() {
        settingsFile.setText(JSON.stringify({ path: root.picked, mode: root.mode }, null, 2) + "\n")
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
            if (root.modes.some(m => m.value === stored.mode)) root.mode = stored.mode
            // Saved before there were modes: recoloring was Shift hue.
            else if (typeof stored.recolor === "boolean") root.mode = stored.recolor ? "shift-hue" : "off"
        }
    }

    FileView {
        id: shaderFile

        path: Quickshell.shellPath("wallpaper/recolor.frag.qsb")
        printErrors: false
    }

    FileView {
        id: edgesFile

        path: Quickshell.shellPath("wallpaper/edges.frag.qsb")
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
