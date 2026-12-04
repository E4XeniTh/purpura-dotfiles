import QtQuick
import Quickshell.Io
import "WallpaperLogic.js" as Logic

// One monitor's wallpaper (shell.qml has one for each): `entry`, what
// wallpapers.json has for that monitor. Purpura is default.png in the color
// picked, recolored live as the shell fades; Static, one image; Dynamic, the
// images picked from a folder taking turns - the folder's looked at again
// each turn, so an image put there since joins in. Each new image fades in
// over the last. One that won't load (gone, say, or not an image after all)
// is passed over: a Dynamic one for the next, a Static one for the Purpura
// wallpaper.
Item {
    id: root

    property var entry: Logic.normalizeEntry({})
    // ~/.config/hypr/wallpapers/default.png
    property string defaultImage: ""
    // "#rrggbb": the color picked, as the shell's drawn in it right now.
    property string accent: Logic.BASE_COLOR
    // recolor.frag.qsb's file:// URL, or "" while it isn't built.
    property string shader: ""
    // The monitor's size in pixels: images are decoded to it, no larger.
    property size pixelSize: Qt.size(1920, 1080)

    readonly property int crossfadeMs: 900

    // Follow wallpaper color is on for this monitor (shell.qml): a new image,
    // once loaded, waits - upcoming() - till release() names it, the moment
    // the shell's set the accent from it, so the two fade in together. Never
    // longer than holdMs. Not Purpura's own, which is drawn in the accent.
    property bool gated: false
    readonly property int holdMs: 3000
    signal upcoming(string file)
    // Turned off while one's held: no more waiting for it.
    onGatedChanged: if (!root.gated) root.release(root.heldFile)

    // An image has faded in, and is the one on screen now: its path, and
    // "purpura" (default.png, recolored to the color picked - a Static or
    // Dynamic one that won't load falls back to it), "static" or "dynamic".
    signal shown(string file, string mode)

    // ---------------- what to show ----------------
    readonly property string entryKey: JSON.stringify(root.entry)
    onEntryKeyChanged: {
        root.failedImage = ""
        root.brokenNames = []
        root.relist()
    }
    Component.onCompleted: {
        root.relist()
        Qt.callLater(root.showWanted)
    }

    // A Static image that wouldn't load, and Dynamic ones.
    property string failedImage: ""
    property var brokenNames: []

    // Dynamic: the images picked, in the order they take turns, and which
    // one's up - from listedFolder, "" until it's been looked at.
    property var playlist: []
    property int position: 0
    property string listedFolder: ""
    property bool advancePending: false
    // The entry's firstAt last shown (see listed()).
    property double firstDone: 0

    // { file, recolored, fit } - null while the folder's being looked at
    // (what's on screen stays till then).
    readonly property var wanted: {
        const e = root.entry
        if (e.mode === "static" && e.image !== "" && e.image !== root.failedImage)
            return { file: e.image, recolored: false, fit: e.fit }
        if (e.mode === "dynamic" && e.folder !== "") {
            if (root.listedFolder !== e.folder) return null
            if (root.playlist.length > 0) {
                const name = root.playlist[Math.max(0, Math.min(root.position, root.playlist.length - 1))]
                return { file: Logic.joinPath(e.folder, name), recolored: false, fit: e.fit }
            }
        }
        return { file: root.defaultImage, recolored: true, fit: "fill" }
    }
    onWantedChanged: Qt.callLater(root.showWanted)

    // ---------------- dynamic ----------------
    // Also with one image or none: the folder's still looked at each turn,
    // for images put there since (or a drive that wasn't there yet).
    // When the next turn comes (ms since the epoch), 0 with none coming:
    // the carousel counts down to it.
    property double turnAt: 0

    Timer {
        id: turns
        interval: root.entry.interval * 1000
        repeat: true
        running: root.entry.mode === "dynamic" && root.entry.folder !== ""
        onRunningChanged: root.timeTurn()
        // Qt starts a running timer over when its interval changes.
        onIntervalChanged: root.timeTurn()
        onTriggered: {
            root.timeTurn()
            root.advancePending = true
            root.relist()
        }
        Component.onCompleted: root.timeTurn()
    }

    function timeTurn() {
        root.turnAt = turns.running ? Date.now() + turns.interval : 0
    }

    // The folder's files, by name. One look at a time: one asked for
    // meanwhile follows it.
    property bool relistPending: false

    function relist() {
        const e = root.entry
        if (e.mode !== "dynamic" || e.folder === "") {
            root.playlist = []
            root.listedFolder = ""
            root.advancePending = false
            return
        }
        if (lister.running) {
            root.relistPending = true
            return
        }
        lister.folder = e.folder
        lister.command = ["find", "-L", e.folder, "-mindepth", "1", "-maxdepth", "1", "-type", "f", "-printf", "%f\\0"]
        lister.running = true
    }

    Process {
        id: lister

        property string folder: ""

        stdout: StdioCollector {
            onStreamFinished: root.listed(lister.folder, text.split("\0").filter(n => n.length > 0))
        }
        onExited: {
            if (!root.relistPending) return
            root.relistPending = false
            root.relist()
        }
    }

    function listed(folder, names) {
        const e = root.entry
        if (e.mode !== "dynamic" || folder !== e.folder) return
        const images = Logic.chosen(names, e.excluded).filter(n => root.brokenNames.indexOf(n) < 0)
        const showing = root.listedFolder === folder && root.playlist.length > 0
            ? root.playlist[Math.min(root.position, root.playlist.length - 1)] : ""
        const same = root.listedFolder === folder && images.length === root.playlist.length
            && images.every(n => root.playlist.indexOf(n) >= 0)
        if (!same) {
            // A new turn order, carrying on from the image showing if it's
            // still one of them.
            if (e.shuffle) {
                const rest = Logic.order(images.filter(n => n !== showing), true, "")
                root.playlist = images.indexOf(showing) >= 0 ? [showing].concat(rest) : rest
            } else {
                root.playlist = images
            }
        }
        root.position = Math.max(0, root.playlist.indexOf(showing))
        root.listedFolder = folder
        // One picked to show next (the wallpaper carousel): shown now, in
        // the place of the one showing, the turns carrying on from there.
        if (e.firstAt > 0 && e.firstAt !== root.firstDone) {
            root.firstDone = e.firstAt
            const at = root.playlist.indexOf(e.first)
            if (at >= 0 && e.first !== showing) {
                const list = root.playlist.filter(n => n !== e.first)
                const here = Math.min(root.position, list.length)
                list.splice(here, 0, e.first)
                root.playlist = list
                root.position = here
                root.advancePending = false
                // A whole turn for the one picked.
                if (turns.running) {
                    turns.restart()
                    root.timeTurn()
                }
                return
            }
        }
        if (root.advancePending) {
            root.advancePending = false
            root.advance()
        }
    }

    function advance() {
        const count = root.playlist.length
        if (count < 2) return
        if (root.position + 1 < count) {
            root.position += 1
            return
        }
        // A new round, shuffled again - never the last image first.
        if (root.entry.shuffle) root.playlist = Logic.order(root.playlist, true, root.playlist[root.position])
        root.position = 0
    }

    // ---------------- showing it ----------------
    // Two slots take turns: `front` is shown, `back` loads what's next and
    // fades in over it once it's ready.
    property Item front: slotA
    property Item back: slotB

    function matches(slot, w) {
        return !!w && slot.file === w.file && slot.recolored === w.recolored && slot.fit === w.fit
    }

    function showWanted() {
        const w = root.wanted
        if (!w || root.matches(root.back, w)) return
        if (crossfade.running) {
            crossfade.stop()
            root.back.opacity = 1
            root.settle()
        }
        if (root.matches(root.front, w)) {
            root.back.file = ""
            return
        }
        hold.stop()
        root.heldFile = ""
        root.front.z = 0
        root.back.z = 1
        root.back.opacity = 0
        root.back.recolored = w.recolored
        root.back.fit = w.fit
        root.back.file = w.file
        if (root.back.isReady) root.fadeIn(root.back)
    }

    function fadeIn(slot) {
        if (slot !== root.back || crossfade.running || hold.running) return
        if (root.gated && !slot.recolored && root.heldFile !== slot.file) {
            root.heldFile = slot.file
            hold.restart()
            root.upcoming(slot.file)
            return
        }
        crossfade.target = slot
        crossfade.start()
    }

    // The image held back, once its color's set or it's waited long enough.
    property string heldFile: ""

    function release(file) {
        if (!hold.running || file !== root.heldFile) return
        hold.stop()
        root.fadeIn(root.back)
    }

    Timer {
        id: hold

        interval: root.holdMs
        onTriggered: root.fadeIn(root.back)
    }

    // The slot faded in is the one shown now; the other lets its image go.
    function settle() {
        const faded = root.back
        root.back = root.front
        root.front = faded
        root.back.opacity = 0
        root.back.file = ""
        if (faded.file !== "") root.shown(faded.file, faded.recolored ? "purpura" : root.entry.mode)
    }

    function failed(slot) {
        const file = slot.file
        slot.file = ""
        if (slot !== root.back) return
        console.warn("wallpaper: couldn't load " + file)
        const e = root.entry
        if (file === root.defaultImage) return
        if (e.mode === "dynamic" && Logic.parentOf(file) === e.folder) {
            const name = Logic.baseName(file)
            root.brokenNames = root.brokenNames.concat([name])
            const at = root.playlist.indexOf(name)
            if (at >= 0) {
                root.playlist = root.playlist.filter(n => n !== name)
                root.position = Math.min(at, Math.max(0, root.playlist.length - 1))
            }
        } else {
            root.failedImage = file
        }
    }

    NumberAnimation {
        id: crossfade

        property: "opacity"
        from: 0
        to: 1
        duration: root.crossfadeMs
        easing.type: Easing.InOutQuad
        onFinished: root.settle()
    }

    // An inline component sees none of the ids around it: what it needs
    // comes in as properties, and goes out as signals.
    component Slot: Item {
        id: slot

        property string file: ""
        property bool recolored: false
        property string fit: "fill"
        property size pixelSize: Qt.size(1920, 1080)
        property string accent: Logic.BASE_COLOR
        property string shader: ""
        readonly property bool isReady: slot.file !== "" && picture.status === Image.Ready

        signal ready()
        signal failed()

        anchors.fill: parent
        opacity: 0
        visible: slot.opacity > 0

        Recolored {
            id: picture

            anchors.fill: parent
            source: Logic.fileUrl(slot.file)
            asynchronous: true
            cache: false
            smooth: true
            fillMode: slot.fit === "fit" ? Image.PreserveAspectFit
                : slot.fit === "stretch" ? Image.Stretch
                : Image.PreserveAspectCrop
            sourceSize: slot.pixelSize
            recolored: slot.recolored
            accent: slot.accent
            shader: slot.shader

            onStatusChanged: {
                if (slot.file === "") return
                if (picture.status === Image.Ready) slot.ready()
                else if (picture.status === Image.Error) slot.failed()
            }
        }
    }

    Slot {
        id: slotA

        pixelSize: root.pixelSize
        accent: root.accent
        shader: root.shader
        onReady: root.fadeIn(slotA)
        onFailed: root.failed(slotA)
    }

    Slot {
        id: slotB

        pixelSize: root.pixelSize
        accent: root.accent
        shader: root.shader
        onReady: root.fadeIn(slotB)
        onFailed: root.failed(slotB)
    }
}
