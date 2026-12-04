import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick

import "../../Config.js" as Config
import "../../wallpaper/WallpaperLogic.js" as Logic
import "../../wallpaper"
import "../common"

// The wallpaper carousel: held open with META + Y (hypr/purpura.lua's "Wallpaper
// carousel", rebindable in Settings > Shortcuts), on the monitor the cursor's on.
//
// Pressing it, the bar and the windows fade out, leaving the wallpaper, which
// shrinks into a frame on the left - a third of the screen's size - over black.
// Above and below it are the other wallpapers the shell knows (WallpaperCache.qml:
// every image shown at least once, and every one picked in Settings > General >
// Style > Wallpaper) - with Mode on Purpura, only Purpura's own, which is
// shown with no other. To the right, six columns, each named under it: three
// sliders - Hue, Saturation and Lightness, the accent color's, as on the Style
// page - and three switches: Mode (Purpura, Static or Dynamic, the monitor's),
// Shuffle (Dynamic's, only there with Dynamic) and Adaptive color (Follow
// wallpaper color, not there with Purpura). Back on Purpura, the accent's the
// Style page's first preset, if there is one, and Adaptive color goes off.
//
// While it's held:
//   Left / Right   move between the carousel and the columns, round from one
//                  end to the other (only the columns that are there)
//   Up / Down      the carousel: the wallpaper above or below slides into the
//                  frame, which stays put, its border in that wallpaper's color
//                  a slider: its value up or down, steadily while it's held
//                  a switch: Up on, Down off (Mode: a place up or down)
//   Escape         closes it, as letting go does
// Letting go of the shortcut closes it: the same animation, backwards - the
// wallpaper in the frame grows back to fill the screen, and the bar and the
// windows fade back in over it.
//
// Every change counts at once, as on the Style page: a wallpaper that stays in
// the frame for a moment is the monitor's (wallpapers.json - a Purpura one, a
// Static image, or with Mode on Dynamic, its folder's images taking turns, from
// that one on); a slider moves the accent live and saves it a moment after
// (turning Adaptive color off, as a slider on the Style page does).
//
// purpura.lua tells the shell over Hyprland's event socket -
// "purpura-carousel,open,<monitor>" and "purpura-carousel,close" - and holds a
// submap of its own while it's open, so no other bind takes the arrows, which
// come here (the carousel takes the keyboard). `qs ipc call carousel toggle`
// opens it too, without the hold: Escape closes it then.
Scope {
    id: root

    property real shellScale: 1.0
    // Never over the lock screen.
    property bool locked: false

    // ---------------- open / closed ----------------
    // Wanted open (the shortcut's held), and where.
    property bool active: false
    property string monitor: ""

    // 0 is the desktop, 1 the carousel; everything between follows it (see the
    // phases below), so closing midway just runs it back from there.
    property real progress: 0
    readonly property bool shown: root.active || root.progress > 0

    readonly property int openMs: 900
    readonly property int closeMs: 800

    // The phases: first the wallpaper fades in over the windows and the bar
    // (cover), then it shrinks into the frame (shrink, the border growing round
    // it), then the rest fades in (extras).
    readonly property real coverEnd: 0.3
    readonly property real cover: root.easeSine(root.clamp01(root.progress / root.coverEnd))
    readonly property real shrink: root.easeInOut(root.clamp01((root.progress - root.coverEnd) / 0.45))
    readonly property real extras: root.clamp01((root.progress - 0.7) / 0.3)

    function clamp01(v) {
        return Math.max(0, Math.min(1, v))
    }

    function easeSine(t) {
        return (1 - Math.cos(Math.PI * t)) / 2
    }

    function easeInOut(t) {
        return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2
    }

    function lerp(a, b, t) {
        return a + (b - a) * t
    }

    function openOn(name) {
        if (root.locked) return
        const screen = Quickshell.screens.find(s => s.name === name)
            || (Hyprland.focusedMonitor && Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor.name))
            || Quickshell.screens[0]
        if (!screen) return
        if (root.active && root.monitor === screen.name) return
        // Already up elsewhere, or still closing there: straight over.
        if (root.progress > 0 && root.monitor !== screen.name) root.progress = 0
        if (root.progress === 0) {
            root.monitor = screen.name
            root.prepare()
        }
        root.active = true
        closeA.stop()
        closeB.stop()
        holdTimer.stop()
        // From the desktop, only once the wallpaper's copy is there to fade
        // in - fading in black first would flash the windows away and back.
        if (root.progress === 0 && !root.heroReady) {
            heroWait.restart()
            return
        }
        root.startOpening()
    }

    // Set by the window it's on: its full-size copy of the wallpaper is loaded.
    property bool heroReady: false
    onHeroReadyChanged: if (root.heroReady && heroWait.running) {
        heroWait.stop()
        root.startOpening()
    }

    Timer {
        id: heroWait

        interval: 400
        onTriggered: if (root.active) root.startOpening()
    }

    function startOpening() {
        if (!root.active) return
        openAnim.from = root.progress
        openAnim.duration = Math.max(1, (1 - root.progress) * root.openMs)
        openAnim.start()
    }

    function close() {
        if (!root.active) return
        root.active = false
        heroWait.stop()
        root.stopHold()
        root.applyNow()
        root.commitAccent()
        openAnim.stop()
        if (root.progress > root.coverEnd) {
            closeA.from = root.progress
            closeA.duration = Math.max(1, (root.progress - root.coverEnd) * root.closeMs)
            closeA.start()
        } else {
            root.uncover()
        }
        // The submap's left whichever way it closed (Escape, IPC).
        root.resetSubmap()
    }

    NumberAnimation {
        id: openAnim

        target: root
        property: "progress"
        to: 1
    }

    // Back to where the wallpaper fills the screen; then, once the wallpaper
    // underneath is the one picked (or it's waited long enough), uncovered.
    NumberAnimation {
        id: closeA

        target: root
        property: "progress"
        to: root.coverEnd
        onFinished: {
            holdTimer.waited = 0
            if (root.settled()) root.uncover()
            else holdTimer.start()
        }
    }

    Timer {
        id: holdTimer

        property int waited: 0

        interval: 50
        repeat: true
        onTriggered: {
            holdTimer.waited += interval
            if (root.settled() || holdTimer.waited >= 1500) {
                holdTimer.stop()
                root.uncover()
            }
        }
    }

    function uncover() {
        closeB.from = root.progress
        closeB.duration = Math.max(1, root.progress * root.closeMs * 1.4)
        closeB.start()
    }

    NumberAnimation {
        id: closeB

        target: root
        property: "progress"
        to: 0
    }

    Process {
        id: submapReset

        command: ["hyprctl", "eval", "hl.dispatch(hl.dsp.submap(\"reset\"))"]
    }

    function resetSubmap() {
        if (!submapReset.running) submapReset.running = true
    }

    IpcHandler {
        target: "carousel"

        function open(): void {
            root.openOn(Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
        }
        function close(): void {
            root.close()
        }
        function toggle(): void {
            if (root.active) root.close()
            else root.openOn(Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name !== "custom") return
            const parts = String(event.data).split(",")
            if (parts[0] !== "purpura-carousel") return
            if (parts[1] === "open") root.openOn(/^[A-Za-z0-9_.-]{1,64}$/.test(parts[2] || "") ? parts[2] : "")
            else if (parts[1] === "close") root.close()
        }
    }

    onLockedChanged: if (root.locked && root.active) root.close()

    // ---------------- the wallpapers ----------------
    // wallpapers.json, as the Style page keeps it (WallpaperSettings.qml).
    FileView {
        id: storeFile

        path: Quickshell.env("HOME") + "/.config/quickshell/wallpapers.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    readonly property var stored: Logic.parse(storeFile.text())
    property var written: null
    onStoredChanged: root.written = null
    readonly property var wallpapers: root.written !== null ? root.written : root.stored
    readonly property var entry: Logic.entryFor(root.wallpapers, root.monitor)

    // What the monitor's showing (the wallpaper's own record).
    readonly property var showing: WallpaperCache.shown[root.monitor] || null

    // The carousel, taken as it opens: Purpura's own, then the images.
    // { file, purpura }
    property var items: []
    property int selected: 0
    // Where the carousel is, following selected (Behavior below).
    property real pos: 0
    property bool posAnimated: true
    Behavior on pos {
        enabled: root.posAnimated

        NumberAnimation {
            duration: 260
            easing.type: Easing.OutCubic
        }
    }

    // The monitor's Mode and Shuffle, as the switches have them.
    property string mode: "purpura"
    property bool shuffle: true
    // The wallpaper as it was when it opened - full size, ready for the
    // first frame.
    property string heroFile: ""

    function prepare() {
        const defaultImage = WallpaperCache.defaultImage
        const files = WallpaperCache.list.slice()
        const s = root.showing
        const e = root.entry
        let current = ""
        if (s && s.mode !== "purpura" && typeof s.file === "string" && s.file !== "") current = s.file
        else if (!s && e.mode === "static" && e.image !== "") current = e.image
        if (current !== "" && files.indexOf(current) < 0) files.push(current)
        const list = [{ file: defaultImage, purpura: true }].concat(files.map(f => ({ file: f, purpura: false })))
        // The Mode before the list, so its wallpapers come up as they are,
        // without fading.
        root.mode = e.mode
        root.items = list
        let at = current === "" ? 0 : Math.max(0, list.findIndex(i => !i.purpura && i.file === current))
        if (root.mode === "purpura") at = 0
        else if (at === 0 && list.length > 1) at = Math.max(1, list.findIndex(i => !i.purpura && i.file === e.image))
        root.selected = at
        root.posAnimated = false
        root.pos = at
        root.posAnimated = true
        root.heroFile = list[at].file
        root.shuffle = e.shuffle
        root.focusAt = root.fCarousel
        root.appliedKey = root.keyOf(list[at], e.mode)
        root.appliedFile = list[at].purpura ? "" : list[at].file
        root.appliedPurpura = !!list[at].purpura
        root.changedAny = false
        root.sync()
    }

    readonly property var selectedItem: root.items[root.selected] || null

    // The accent a wallpaper makes (Matugen.qml's, from WallpaperCache's
    // colors): the frame's border is in it. Purpura's own is drawn in the
    // accent already.
    function colorOf(item) {
        if (!item || item.purpura) return Theme.primary
        const raw = WallpaperCache.colorsOf(item.file)
        const accents = raw ? Matugen.accentsOf(raw) : []
        return accents.length > 0 ? accents[0] : Theme.fgcolor
    }

    // The carousel has the Mode's own: with Purpura, Purpura's alone (the
    // first); otherwise the images (all the rest) - or, with none at all,
    // Purpura's still, so the frame's never empty.
    readonly property int imageCount: Math.max(0, root.items.length - 1)
    readonly property bool imagesShown: root.mode !== "purpura" && root.imageCount > 0

    function belongs(item) {
        return !!item && (item.purpura ? !root.imagesShown : root.imagesShown)
    }

    function moveBy(step) {
        const first = root.imagesShown ? 1 : 0
        const last = root.imagesShown ? root.items.length - 1 : 0
        const next = Math.max(first, Math.min(last, root.selected + step))
        if (next === root.selected) return
        root.selected = next
        root.pos = next
        root.glideToSelected()
        applyTimer.restart()
    }

    // ---------------- applying ----------------
    // A wallpaper that stays in the frame this long is the monitor's.
    Timer {
        id: applyTimer

        interval: 450
        onTriggered: root.apply()
    }

    property string appliedKey: ""
    property string appliedFile: ""
    property bool appliedPurpura: true
    property bool changedAny: false

    function keyOf(item, mode) {
        if (!item) return ""
        return item.purpura ? "purpura" : mode + ":" + item.file
    }

    function applyNow() {
        if (!applyTimer.running) return
        applyTimer.stop()
        root.apply()
    }

    function apply() {
        const item = root.selectedItem
        if (!item) return
        const e = root.entry
        let fields
        if (item.purpura) {
            fields = { mode: "purpura" }
        } else if (root.mode === "dynamic") {
            const folder = Logic.parentOf(item.file)
            const name = Logic.baseName(item.file)
            fields = {
                mode: "dynamic",
                folder: folder,
                // It's to be shown, so it can't be left out.
                excluded: folder === e.folder ? e.excluded.filter(n => n !== name) : [],
                first: name,
                firstAt: Date.now()
            }
        } else {
            fields = { mode: "static", image: item.file }
        }
        fields.shuffle = root.shuffle
        const key = root.keyOf(item, root.mode)
        // Nothing new: nothing written.
        if (key === root.appliedKey && e.mode === fields.mode && e.shuffle === root.shuffle) return
        root.appliedKey = key
        root.appliedFile = item.purpura ? "" : item.file
        root.appliedPurpura = !!item.purpura
        root.changedAny = true
        // A Dynamic image that's showing already needn't be jumped to.
        if (fields.mode === "dynamic" && e.mode === "dynamic" && e.folder === fields.folder
                && root.showing && root.showing.file === item.file) {
            delete fields.first
            delete fields.firstAt
        }
        const next = Logic.withEntry(root.wallpapers, root.monitor, fields)
        root.written = next
        storeFile.setText(Logic.stringify(next))
    }

    // The monitor shows what was picked: the carousel can uncover the desktop.
    function settled() {
        if (!root.changedAny) return true
        const s = root.showing
        if (!s) return false
        return root.appliedPurpura ? s.mode === "purpura" : s.file === root.appliedFile
    }

    // ---------------- the switches ----------------
    readonly property var modes: ["purpura", "static", "dynamic"]

    // Up is on (the knob's top place), Down off.
    function setAdaptive(on) {
        if (!Matugen.available || on === Matugen.followWallpaper) return
        Matugen.setFollowWallpaper(on)
        root.glideToSelected()
    }

    function setShuffle(on) {
        if (on === root.shuffle) return
        root.shuffle = on
        applyTimer.restart()
    }

    // Mode, a place up (towards Purpura) or down (towards Dynamic). Off
    // Purpura's own, onto the image the monitor had (or the first there is);
    // with no image at all, it stays on Purpura. Back on Purpura, the accent's
    // the first preset (purpuraAccent()).
    function stepMode(dir) {
        const at = root.modes.indexOf(root.mode) + dir
        if (at < 0 || at >= root.modes.length) return
        const next = root.modes[at]
        if (next === "purpura") {
            root.mode = "purpura"
            root.selected = 0
            root.pos = 0
            root.purpuraAccent()
            applyTimer.restart()
            return
        }
        if (root.imageCount === 0) return
        if (root.selectedItem.purpura) {
            const e = root.entry
            let found = root.items.findIndex(i => !i.purpura && i.file === e.image)
            if (next === "dynamic") {
                const inFolder = root.items.findIndex(i => !i.purpura && e.folder !== "" && Logic.parentOf(i.file) === e.folder)
                if (inFolder >= 0) found = inFolder
            }
            if (found < 0) found = 1
            root.selected = found
            root.pos = found
        }
        root.mode = next
        root.glideToSelected()
        applyTimer.restart()
    }

    // Back on Purpura: Adaptive color off (it's hidden there), and the accent
    // the Style page's first preset (AccentPresets.qml), the sliders gliding
    // to it - or as it is, with none kept.
    function purpuraAccent() {
        root.commitAccent()
        if (Matugen.followWallpaper) Matugen.setFollowWallpaper(false)
        if (root.firstPreset === "") return
        root.glideTowards(root.firstPreset)
        Theme.set(root.firstPreset)
    }

    // accentpresets.json, as the Style page keeps it: its first, or "".
    property string firstPreset: ""

    FileView {
        id: presetsFile

        path: Quickshell.env("HOME") + "/.config/quickshell/accentpresets.json"
        // None yet is none kept.
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoadFailed: root.firstPreset = ""
        onLoaded: {
            let stored = null
            try {
                stored = JSON.parse(presetsFile.text())
            } catch (e) {
            }
            const list = stored && Array.isArray(stored.presets) ? stored.presets : []
            root.firstPreset = list.map(hex => Theme.normalize(hex)).find(hex => hex !== "") || ""
        }
    }

    // ---------------- the sliders ----------------
    // As the Style page's (StyleSettings.qml): perceptual hue, saturation and
    // lightness, kept where the accent reads on black.
    property real pickH: 0
    property real pickS: 1
    property real pickL: 0.6
    property bool sliding: false
    readonly property color sliderColor: Theme.pickerColor(root.pickH, root.pickS, root.pickL)

    // The sliders glide to a color: a wallpaper's, as it comes into the frame.
    property real glideT: 1
    property var glideFrom: null
    property var glideTo: null

    function glideTowards(color) {
        // A "#rrggbb" to a color first.
        if (typeof color === "string") {
            const hex = Theme.normalize(color)
            if (hex === "") return
            color = Qt.rgba(parseInt(hex.slice(1, 3), 16) / 255, parseInt(hex.slice(3, 5), 16) / 255,
                            parseInt(hex.slice(5, 7), 16) / 255, 1)
        }
        const p = Theme.pickerOf(color)
        root.glideFrom = { h: root.pickH, s: root.pickS, l: root.pickL }
        root.glideTo = {
            h: p.s > 0.02 ? p.h : root.pickH,
            s: Math.max(Theme.minSaturation, Math.min(1, p.s)),
            l: Math.max(Theme.minLightness, Math.min(Theme.maxLightness, p.l))
        }
        glide.restart()
    }

    onGlideTChanged: {
        if (!root.glideFrom || !root.glideTo) return
        const t = root.glideT
        // Round the shorter way.
        const dh = ((root.glideTo.h - root.glideFrom.h + 540) % 360) - 180
        root.pickH = ((root.glideFrom.h + dh * t) % 360 + 360) % 360
        root.pickS = root.lerp(root.glideFrom.s, root.glideTo.s, t)
        root.pickL = root.lerp(root.glideFrom.l, root.glideTo.l, t)
    }

    NumberAnimation {
        id: glide

        target: root
        property: "glideT"
        from: 0
        to: 1
        duration: 350
        easing.type: Easing.OutCubic
    }

    // With Adaptive color on, the wallpaper in the frame is the accent to
    // come: the sliders glide to it.
    function glideToSelected() {
        if (!Matugen.followWallpaper || root.sliding) return
        const item = root.selectedItem
        if (!item) return
        if (item.purpura) {
            root.glideTowards(Theme.picked)
            return
        }
        const raw = WallpaperCache.colorsOf(item.file)
        const accents = raw ? Matugen.accentsOf(raw) : []
        if (accents.length > 0) root.glideTowards(accents[0])
    }

    function sync() {
        if (root.sliding) return
        // Mid-glide: it's going there anyway.
        if (glide.running) {
            root.glideTowards(Theme.picked)
            return
        }
        const p = Theme.pickerOf(Theme.picked)
        if (p.s > 0.02) root.pickH = p.h
        root.pickS = Math.max(Theme.minSaturation, Math.min(1, p.s))
        root.pickL = Math.max(Theme.minLightness, Math.min(Theme.maxLightness, p.l))
    }

    Connections {
        target: Theme

        function onPickedChanged() {
            root.sync()
        }
    }

    // The slider's value moved by `amount` of its whole way (+ up, - down).
    // The shell follows a few times a second while it moves (every frame
    // would hold the keys up behind it), and the accent's saved once it rests.
    function slide(which, amount) {
        glide.stop()
        root.sliding = true
        if (which === root.fHue) {
            root.pickH = ((root.pickH + amount * 360) % 360 + 360) % 360
        } else if (which === root.fSat) {
            root.pickS = Math.max(Theme.minSaturation, Math.min(1, root.pickS + amount * (1 - Theme.minSaturation)))
        } else {
            root.pickL = Math.max(Theme.minLightness, Math.min(Theme.maxLightness,
                root.pickL + amount * (Theme.maxLightness - Theme.minLightness)))
        }
        // A color of your own: the wallpaper's no longer followed.
        if (Matugen.followWallpaper) Matugen.setFollowWallpaper(false)
        if (!previewTimer.running) {
            Theme.preview(Theme.hexOf(root.sliderColor))
            previewTimer.start()
        }
        accentTimer.restart()
    }

    Timer {
        id: previewTimer

        interval: 80
        onTriggered: if (root.sliding) Theme.preview(Theme.hexOf(root.sliderColor))
    }

    Timer {
        id: accentTimer

        interval: 500
        onTriggered: root.commitAccent()
    }

    function commitAccent() {
        if (!root.sliding) return
        accentTimer.stop()
        Theme.set(Theme.hexOf(root.sliderColor))
        root.sliding = false
    }

    // ---------------- the keys ----------------
    // What Left / Right go between, in order.
    readonly property int fCarousel: 0
    readonly property int fHue: 1
    readonly property int fSat: 2
    readonly property int fLight: 3
    // The switches, from here on.
    readonly property int fMode: 4
    readonly property int fShuffle: 5
    readonly property int fAdaptive: 6
    property int focusAt: 0

    // Up / Down held on a slider: it moves at one steady speed, from the
    // moment it's pressed till it's let go - the whole way in a second and a
    // half, by the clock rather than by the keyboard's repeats, which are
    // passed over (as is any press of the key already held). On the
    // carousel, the next wallpaper every 160ms.
    readonly property real slideStep: 1 / 90
    readonly property real slidePerMs: 1 / 1500
    property int holdDir: 0
    property int holdKey: 0
    property double holdLast: 0

    function stopHold() {
        root.holdDir = 0
        root.holdKey = 0
        holdRepeat.stop()
    }

    Timer {
        id: holdRepeat

        interval: root.focusAt === root.fCarousel ? 160 : 16
        repeat: true
        onTriggered: {
            if (!root.active || root.holdDir === 0 || root.focusAt >= root.fMode) {
                root.stopHold()
                return
            }
            const now = Date.now()
            if (root.focusAt === root.fCarousel) {
                root.moveBy(root.holdDir)
            } else {
                // Up (-1) raises the value.
                root.slide(root.focusAt, -root.holdDir * (now - root.holdLast) * root.slidePerMs)
            }
            root.holdLast = now
        }
    }

    function focusStops() {
        return [root.fCarousel, root.fHue, root.fSat, root.fLight, root.fMode]
            .concat(root.mode === "dynamic" ? [root.fShuffle] : [])
            .concat(root.mode !== "purpura" ? [root.fAdaptive] : [])
    }

    function handleRelease(event) {
        if (event.isAutoRepeat) return false
        if (root.holdKey !== 0 && event.key === root.holdKey) {
            root.stopHold()
            return true
        }
        return false
    }

    function handleKey(event) {
        if (!root.active) return false
        const k = event.key
        const f = root.focusAt
        if (k === Qt.Key_Escape) {
            root.close()
        } else if (k === Qt.Key_Left || k === Qt.Key_Right) {
            if (event.isAutoRepeat) return true
            root.stopHold()
            // Round from one end to the other, over the columns that are
            // there: Shuffle only with Dynamic, Adaptive color not with
            // Purpura.
            const stops = root.focusStops()
            const at = Math.max(0, stops.indexOf(f))
            root.focusAt = stops[(at + (k === Qt.Key_Left ? -1 : 1) + stops.length) % stops.length]
        } else if (k === Qt.Key_Up || k === Qt.Key_Down) {
            // Held already: the keyboard's repeats count for nothing.
            if (event.isAutoRepeat || root.holdKey === k) return true
            const dir = k === Qt.Key_Up ? -1 : 1
            if (f === root.fAdaptive) {
                if (root.mode !== "purpura") root.setAdaptive(dir < 0)
            } else if (f === root.fShuffle) {
                if (root.mode === "dynamic") root.setShuffle(dir < 0)
            } else if (f === root.fMode) {
                root.stepMode(dir)
            } else {
                // One step at once, so a tap moves it too; then steadily.
                if (f === root.fCarousel) root.moveBy(dir)
                else root.slide(f, -dir * root.slideStep)
                root.holdLast = Date.now()
                root.holdDir = dir
                root.holdKey = k
                holdRepeat.restart()
                return true
            }
            root.holdKey = k
        } else {
            return false
        }
        return true
    }

    // ---------------- the window ----------------
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win

            required property ShellScreen modelData
            readonly property bool here: win.modelData.name === root.monitor
            readonly property real uiScale: Config.uiScale(win.modelData, root.shellScale)

            screen: win.modelData
            visible: root.shown && win.here
            color: "transparent"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "purpura-carousel"
            // Kept the whole time it's on screen, closing included: handing it
            // back mid-animation refocuses a window under it.
            WlrLayershell.keyboardFocus: win.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            onVisibleChanged: if (win.visible) keys.forceActiveFocus()

            Binding {
                when: win.here
                target: root
                property: "heroReady"
                value: heroImage.status === Image.Ready && heroImage.heroPath === root.heroFile
            }

            // ---------------- layout ----------------
            readonly property real sw: Math.max(1, win.width)
            readonly property real sh: Math.max(1, win.height)
            // A carousel entry: a third of the screen, its shape.
            readonly property real entryW: Math.round(win.sw * 0.33)
            readonly property real entryH: Math.round(win.sh * 0.33)
            readonly property real gap: Math.round(win.sh * 0.04)
            readonly property real frameX: Math.round(win.sw * 0.07)
            readonly property real frameY: Math.round((win.sh - win.entryH) / 2)
            readonly property real borderW: Config.scaled(5, win.uiScale)
            readonly property size fullPixels: Qt.size(Math.round(win.modelData.width * win.modelData.devicePixelRatio),
                                                       Math.round(win.modelData.height * win.modelData.devicePixelRatio))

            // Where entry `offset` (from the frame's, in entries) is, while
            // the carousel's open.
            function slotY(offset) {
                return win.frameY + offset * (win.entryH + win.gap)
            }

            // The one in the frame, grown back to the whole screen as `grow`
            // goes to 1.
            function rectFor(offset, grow) {
                return Qt.rect(root.lerp(win.frameX, 0, grow), root.lerp(win.slotY(offset), 0, grow),
                               root.lerp(win.entryW, win.sw, grow), root.lerp(win.entryH, win.sh, grow))
            }

            readonly property real grow: 1 - root.shrink
            // How this monitor's wallpaper fits it (wallpapers.json).
            readonly property string fit: Logic.entryFor(root.wallpapers, win.modelData.name).fit

            Item {
                id: keys

                anchors.fill: parent
                focus: true
                Keys.onPressed: (event) => {
                    event.accepted = root.handleKey(event)
                }
                // Should the release of the shortcut's modifier get here (it
                // usually goes to purpura.lua first), it closes it as well.
                Keys.onReleased: (event) => {
                    if (root.handleRelease(event)) {
                        event.accepted = true
                        return
                    }
                    if (event.isAutoRepeat) return
                    if (event.key === Qt.Key_Super_L || event.key === Qt.Key_Super_R || event.key === Qt.Key_Meta) {
                        root.close()
                        event.accepted = true
                    }
                }
            }

            // A click anywhere closes it too.
            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }

            // Everything, faded in over the desktop.
            Item {
                anchors.fill: parent
                opacity: root.cover

                Rectangle {
                    anchors.fill: parent
                    color: "black"
                }

                // ---------------- the carousel ----------------
                Repeater {
                    model: win.here ? root.items : []

                    Item {
                        id: tile

                        required property var modelData
                        required property int index
                        readonly property real offset: tile.index - root.pos
                        readonly property bool inFrame: tile.index === root.selected
                        // Close enough to be seen, or about to be.
                        readonly property bool near: Math.abs(tile.index - root.selected) <= 3
                        // The wallpaper it opened on draws as the hero (below).
                        readonly property bool isHero: tile.inFrame && tile.modelData.file === root.heroFile && heroImage.ready
                        readonly property rect box: tile.inFrame ? win.rectFor(tile.offset, win.grow) : win.rectFor(tile.offset, 0)
                        // One of the Mode's (Purpura's own, or the images),
                        // fading in and out as the Mode changes.
                        property real kept: root.belongs(tile.modelData) ? 1 : 0
                        Behavior on kept {
                            NumberAnimation {
                                duration: 200
                            }
                        }

                        x: tile.box.x
                        y: tile.box.y
                        width: tile.box.width
                        height: tile.box.height
                        visible: tile.kept > 0 && tile.near && tile.box.y < win.sh && tile.box.y + tile.box.height > 0
                        // The others fade in after the one in the frame has
                        // shrunk into it, dimmer the further they are.
                        opacity: tile.kept * (tile.inFrame ? 1 : root.extras) * (1 - 0.45 * Math.min(1, Math.abs(tile.offset)))

                        Recolored {
                            id: thumb

                            anchors.fill: parent
                            visible: !tile.isHero && !(full.status === Image.Ready && full.visible)
                            source: tile.near ? Logic.fileUrl(tile.modelData.purpura ? tile.modelData.file
                                : WallpaperCache.thumbOf(tile.modelData.file)) : ""
                            asynchronous: true
                            smooth: true
                            fillMode: tile.modelData.purpura || win.fit === "fill" ? Image.PreserveAspectCrop
                                : win.fit === "fit" ? Image.PreserveAspectFit : Image.Stretch
                            sourceSize: Qt.size(1280, 1280)
                            recolored: tile.modelData.purpura
                            accent: Theme.hexOf(Theme.primary)
                            shader: Avatar.shader
                        }

                        // Full size, for the one in the frame - grown back to
                        // the whole screen as it closes.
                        Recolored {
                            id: full

                            anchors.fill: parent
                            visible: !tile.isHero && full.status === Image.Ready
                            source: tile.inFrame && !tile.isHero ? Logic.fileUrl(tile.modelData.file) : ""
                            asynchronous: true
                            smooth: true
                            fillMode: thumb.fillMode
                            sourceSize: win.fullPixels
                            recolored: tile.modelData.purpura
                            accent: Theme.hexOf(Theme.primary)
                            shader: Avatar.shader
                        }
                    }
                }

                // The wallpaper on screen, full size and loaded ahead, so the
                // first frame is the desktop's own.
                Item {
                    id: heroBox

                    readonly property bool inUse: root.selectedItem !== null && root.selectedItem.file === root.heroFile
                    readonly property rect box: win.rectFor(root.selected - root.pos, win.grow)

                    x: heroBox.box.x
                    y: heroBox.box.y
                    width: heroBox.box.width
                    height: heroBox.box.height
                    visible: heroBox.inUse && heroImage.ready

                    Recolored {
                        id: heroImage

                        // Kept loaded: the wallpaper showing now, whenever
                        // it's closed.
                        readonly property string heroPath: win.here || !root.shown
                            ? (root.shown ? root.heroFile : win.restingFile) : ""
                        readonly property bool purpura: heroImage.heroPath === WallpaperCache.defaultImage
                        readonly property bool ready: heroImage.status === Image.Ready && heroImage.heroPath === root.heroFile

                        anchors.fill: parent
                        source: Logic.fileUrl(heroImage.heroPath)
                        asynchronous: true
                        smooth: true
                        fillMode: heroImage.purpura || win.fit === "fill" ? Image.PreserveAspectCrop
                            : win.fit === "fit" ? Image.PreserveAspectFit : Image.Stretch
                        sourceSize: win.fullPixels
                        recolored: heroImage.purpura
                        accent: Theme.hexOf(Theme.primary)
                        shader: Avatar.shader
                    }
                }

                // ---------------- the frame ----------------
                // Round the one in the frame, growing as it shrinks into it;
                // it stays put while the wallpapers move through it. Four
                // solid strips, not a Rectangle's border round a transparent
                // middle: Qt can draw that middle as a hole right through the
                // window (QTBUG-137166, in Quickshell's FAQ), and with the
                // frame the whole screen's size as it starts to shrink, the
                // desktop blinked through it.
                Item {
                    id: frame

                    readonly property rect box: win.rectFor(0, win.grow)
                    readonly property real bw: win.borderW * root.shrink

                    anchors.fill: parent
                    visible: frame.bw > 0.01
                    opacity: root.focusAt === root.fCarousel ? 1 : 0.75

                    // Top and bottom, the corners included.
                    Rectangle {
                        x: frame.box.x - frame.bw
                        y: frame.box.y - frame.bw
                        width: frame.box.width + 2 * frame.bw
                        height: frame.bw
                        color: root.frameColor
                    }

                    Rectangle {
                        x: frame.box.x - frame.bw
                        y: frame.box.y + frame.box.height
                        width: frame.box.width + 2 * frame.bw
                        height: frame.bw
                        color: root.frameColor
                    }

                    // Left and right, between them.
                    Rectangle {
                        x: frame.box.x - frame.bw
                        y: frame.box.y
                        width: frame.bw
                        height: frame.box.height
                        color: root.frameColor
                    }

                    Rectangle {
                        x: frame.box.x + frame.box.width
                        y: frame.box.y
                        width: frame.bw
                        height: frame.box.height
                        color: root.frameColor
                    }
                }

                // The wallpaper's name, under the frame.
                Text {
                    x: win.frameX
                    y: win.frameY + win.entryH + win.borderW + Config.scaled(10, win.uiScale)
                    width: win.entryW
                    opacity: root.extras
                    elide: Text.ElideMiddle
                    horizontalAlignment: Text.AlignHCenter
                    text: !root.selectedItem ? "" : root.selectedItem.purpura ? "Purpura"
                        : Logic.tildePath(root.selectedItem.file, Quickshell.env("HOME"))
                    color: Theme.fgcolorhint
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(13, win.uiScale)
                }

                // ---------------- the sliders and switches ----------------
                // Six columns, left to right as Left / Right goes: the three
                // sliders, then Mode, Shuffle and Adaptive color - each named
                // under it.
                Item {
                    id: panel

                    x: win.frameX + win.entryW + Math.round(win.sw * 0.07)
                    width: win.sw - panel.x - Math.round(win.sw * 0.05)
                    height: win.sh
                    opacity: root.extras

                    readonly property real trackW: Config.scaled(56, win.uiScale)
                    readonly property real sliderW: Config.scaled(64, win.uiScale)
                    readonly property real sliderH: Math.round(win.sh * 0.42)
                    readonly property real switchH: Math.round(win.sh * 0.08)
                    readonly property real modeH: Math.round(win.sh * 0.3)

                    Row {
                        anchors.centerIn: parent
                        spacing: Config.scaled(30, win.uiScale)

                        CarouselSlider {
                            anchors.verticalCenter: parent.verticalCenter
                            uiScale: win.uiScale
                            trackW: panel.sliderW
                            trackH: panel.sliderH
                            label: "HUE"
                            valueText: Math.round(root.pickH) % 360 + "°"
                            value: root.pickH / 360
                            colorAt: t => Theme.pickerColor(t * 360, root.pickS, root.pickL)
                            headColor: root.sliderColor
                            focused: root.focusAt === root.fHue
                        }

                        CarouselSlider {
                            anchors.verticalCenter: parent.verticalCenter
                            uiScale: win.uiScale
                            trackW: panel.sliderW
                            trackH: panel.sliderH
                            label: "SATURATION"
                            valueText: Math.round(root.pickS * 100) + "%"
                            value: (root.pickS - Theme.minSaturation) / (1 - Theme.minSaturation)
                            colorAt: t => Theme.pickerColor(root.pickH, Theme.minSaturation + t * (1 - Theme.minSaturation), root.pickL)
                            headColor: root.sliderColor
                            focused: root.focusAt === root.fSat
                        }

                        CarouselSlider {
                            anchors.verticalCenter: parent.verticalCenter
                            uiScale: win.uiScale
                            trackW: panel.sliderW
                            trackH: panel.sliderH
                            label: "LIGHTNESS"
                            valueText: Math.round(root.pickL * 100) + "%"
                            value: (root.pickL - Theme.minLightness) / (Theme.maxLightness - Theme.minLightness)
                            colorAt: t => Theme.pickerColor(root.pickH, root.pickS,
                                Theme.minLightness + t * (Theme.maxLightness - Theme.minLightness))
                            headColor: root.sliderColor
                            focused: root.focusAt === root.fLight
                        }

                        CarouselSwitch {
                            anchors.verticalCenter: parent.verticalCenter
                            uiScale: win.uiScale
                            trackW: panel.trackW
                            trackH: panel.modeH
                            label: "MODE"
                            choices: ["Purpura", "Static", "Dynamic"]
                            at: Math.max(0, root.modes.indexOf(root.mode))
                            focused: root.focusAt === root.fMode
                        }

                        CarouselSwitch {
                            anchors.verticalCenter: parent.verticalCenter
                            uiScale: win.uiScale
                            trackW: panel.trackW
                            trackH: panel.switchH
                            label: "SHUFFLE"
                            // Only with Dynamic, whose it is - its place kept
                            // all the same, so nothing moves as it comes.
                            present: root.mode === "dynamic"
                            choices: ["On", "Off"]
                            at: root.shuffle ? 0 : 1
                            focused: root.focusAt === root.fShuffle
                        }

                        CarouselSwitch {
                            anchors.verticalCenter: parent.verticalCenter
                            uiScale: win.uiScale
                            trackW: panel.trackW
                            trackH: panel.switchH
                            label: "ADAPTIVE COLOR"
                            // Not with Purpura, whose wallpaper is in the
                            // accent already - its place kept, as Shuffle's.
                            present: root.mode !== "purpura"
                            choices: ["On", "Off"]
                            at: Matugen.followWallpaper ? 0 : 1
                            dimmed: !Matugen.available
                            focused: root.focusAt === root.fAdaptive
                        }
                    }
                }
            }

            // What this monitor's showing, for the hero while it's closed.
            readonly property string restingFile: {
                const s = WallpaperCache.shown[win.modelData.name]
                if (s && s.mode !== "purpura" && typeof s.file === "string" && s.file !== "") return s.file
                return WallpaperCache.defaultImage
            }
        }
    }

    // The frame's border: the color of the wallpaper in it.
    property color frameColor: root.colorOf(root.selectedItem)
    Behavior on frameColor {
        ColorAnimation {
            duration: 300
        }
    }

    // ---------------- the pieces ----------------
    // An option's name, and under it its value, centered under the option.
    component UnderLabel: Column {
        id: under

        property real uiScale: 1.0
        property string label: ""
        property string valueText: ""
        property bool focused: false

        spacing: Config.scaled(2, under.uiScale)

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: under.label
            color: under.focused ? Theme.fgcolorlight : Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(14, under.uiScale)
            font.bold: true
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: under.valueText
            color: under.focused ? Theme.fgcolorlight : Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, under.uiScale)
            font.bold: true
        }
    }

    // A tall slider: its track the colors it goes through, bottom (0) to top
    // (1), with a head on it filled with the color picked.
    component CarouselSlider: Column {
        id: slider

        property real uiScale: 1.0
        property real trackW: 56
        property real trackH: 400
        property string label: ""
        property string valueText: ""
        property real value: 0
        property var colorAt: t => "black"
        property color headColor: "black"
        property bool focused: false
        readonly property int segments: 24

        spacing: Config.scaled(8, slider.uiScale)


        Rectangle {
            id: track

            anchors.horizontalCenter: parent.horizontalCenter
            width: slider.trackW
            height: slider.trackH
            color: Config.fillcolor
            border.width: Config.scaled(slider.focused ? 3 : 2, slider.uiScale)
            border.color: slider.focused ? Theme.fgcolorlight : Theme.fgcolordark

            Item {
                id: strip

                anchors {
                    fill: parent
                    margins: track.border.width + Config.scaled(3, slider.uiScale)
                }

                Repeater {
                    model: slider.segments

                    // Top is 1: each from its own top to the next one's, a
                    // pixel over, so no seam shows.
                    Rectangle {
                        id: segment

                        required property int index
                        readonly property real startY: Math.floor(strip.height * segment.index / slider.segments)
                        readonly property real endY: Math.floor(strip.height * (segment.index + 1) / slider.segments)

                        y: segment.startY
                        width: strip.width
                        height: Math.min(strip.height - segment.startY, segment.endY - segment.startY + 1)
                        gradient: Gradient {
                            GradientStop { position: 0; color: slider.colorAt(1 - segment.index / slider.segments) }
                            GradientStop { position: 1; color: slider.colorAt(1 - (segment.index + 1) / slider.segments) }
                        }
                    }
                }

                Rectangle {
                    readonly property real headH: Config.scaled(18, slider.uiScale)

                    x: -Config.scaled(6, slider.uiScale)
                    width: strip.width + 2 * Config.scaled(6, slider.uiScale)
                    height: headH
                    y: Math.round((1 - Math.max(0, Math.min(1, slider.value))) * (strip.height - headH))
                    color: slider.headColor
                    border.width: Config.scaled(2, slider.uiScale)
                    border.color: slider.focused ? "white" : Theme.fgcolorlight
                }
            }
        }

        UnderLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            uiScale: slider.uiScale
            label: slider.label
            valueText: slider.valueText
            focused: slider.focused
        }
    }

    // A tall switch: its knob on one of `choices` (top first). Up / Down move
    // it while it's picked.
    component CarouselSwitch: Column {
        id: toggle

        property real uiScale: 1.0
        property real trackW: 56
        property real trackH: 160
        property string label: ""
        property var choices: ["On", "Off"]
        property int at: 0
        property bool focused: false
        property bool dimmed: false
        // Off, it fades out, keeping its place in the row.
        property bool present: true

        spacing: Config.scaled(8, toggle.uiScale)
        opacity: (toggle.present ? 1 : 0) * (toggle.dimmed && !toggle.focused ? 0.45 : 1)
        Behavior on opacity {
            NumberAnimation {
                duration: 160
            }
        }


        Rectangle {
            id: switchTrack

            anchors.horizontalCenter: parent.horizontalCenter
            width: toggle.trackW
            height: toggle.trackH
            color: Config.fillcolor
            border.width: Config.scaled(toggle.focused ? 3 : 2, toggle.uiScale)
            border.color: toggle.focused ? Theme.fgcolorlight : Theme.fgcolordark

            Item {
                id: inside

                anchors {
                    fill: parent
                    margins: switchTrack.border.width + Config.scaled(4, toggle.uiScale)
                }

                // A notch for each place it can be.
                Repeater {
                    model: toggle.choices.length

                    Rectangle {
                        required property int index

                        x: Math.round(inside.width * 0.3)
                        width: Math.round(inside.width * 0.4)
                        height: Config.scaled(2, toggle.uiScale)
                        y: Math.round(inside.height * (index + 0.5) / toggle.choices.length)
                        color: Theme.fgcolordark
                    }
                }

                Rectangle {
                    width: inside.width
                    height: Math.round(inside.height / toggle.choices.length)
                    y: Math.round(inside.height * toggle.at / toggle.choices.length)
                    // On (the top) is lit; the rest are the dark shade.
                    color: toggle.at === 0 ? Theme.fgcolor : Theme.fgcolordark
                    border.width: Config.scaled(2, toggle.uiScale)
                    border.color: toggle.focused ? Theme.fgcolorlight : Theme.fgcolor

                    Behavior on y {
                        NumberAnimation {
                            duration: 160
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }
        }

        UnderLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            uiScale: toggle.uiScale
            label: toggle.label
            valueText: toggle.choices[Math.max(0, Math.min(toggle.choices.length - 1, toggle.at))]
            focused: toggle.focused
        }
    }
}
