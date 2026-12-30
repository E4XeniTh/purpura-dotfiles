import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import QtQuick
import Qt5Compat.GraphicalEffects

import "../../Config.js" as Config
import "../../wallpaper/WallpaperLogic.js" as Logic
import "../../wallpaper"
import "../common"

// The wallpaper carousel: held open with META + the key next to X (code:52, Y on
// QWERTZ and Z on QWERTY - hypr/purpura.lua's "Wallpaper carousel", rebindable in
// Settings > Shortcuts), on the monitor the cursor's on.
//
// Pressing it, the bar and the windows fade out, leaving the wallpaper, which
// shrinks into a frame on the left - a third of the screen's size - over black.
// Above and below it are the other images in the monitor's wallpaper folder
// (Settings > General > Style > Wallpaper, Static's and Dynamic's both; their
// thumbnails and colors kept by WallpaperCache.qml) - with Mode on Purpura,
// only Purpura's own, which is shown with no other. To the right, columns, each
// named under it: Mode first - Purpura, Static, Dynamic or Dynamic + Shuffle,
// the monitor's Mode and Shuffle in one (the Style page keeps them apart);
// then, with Static or Dynamic, Adaptive color (Follow wallpaper color); then
// the accent color's Hue, Saturation and Lightness sliders, as on the Style
// page - with Purpura, or with Adaptive color off. With Dynamic, a repeat
// icon (shuffle, with Shuffle) and the time till the next turn sit under
// Mode's name. Back on Purpura, the
// accent's the Style page's first preset, if there is one, and Adaptive color
// goes off.
//
// While it's held:
//   Left / Right   move between the carousel and the columns, round from one
//                  end to the other (only the columns that are there),
//                  corner marks round the one picked
//   Up / Down      the carousel: the wallpaper above or below slides into the
//                  frame, which stays put, its border in that wallpaper's color
//                  with Adaptive color on (the accent to come), otherwise in
//                  the accent - and the columns and the wallpaper's name with
//                  it, at once rather than once the accent's been set
//                  a slider: its value up or down, steadily while it's held
//                  a switch: Up on, Down off (Mode: a place up or down -
//                  off Purpura only with a wallpaper folder that has images
//                  in it; without, Mode's lower places are dashed, and
//                  trying says so at the bottom)
//   Escape         closes it, as letting go does
// Letting go of the shortcut closes it: the same animation, backwards - the
// wallpaper in the frame grows back to fill the screen, and the bar and the
// windows fade back in over it. Let go right after a new one's picked, the
// wallpaper's still loading it: the carousel draws it under the windows
// meanwhile (the stand-in, below), so they needn't wait.
//
// Every change counts at once, as on the Style page: a wallpaper that stays in
// the frame for a moment is the monitor's (wallpapers.json - a Purpura one, a
// Static image, or with Mode on Dynamic, its folder's images taking turns, from
// that one on, it getting a whole turn); a slider moves the accent live and saves it a moment after.
// The lights of Logitech devices are in the accent to come as it's swapped
// through (common/DeviceLights.qml), without waiting for either.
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

    // How long each part takes, the whole way (part of the way, part of the
    // time): the fade over the windows and the bar, in and out, and the
    // shrink into the carousel and the grow back.
    readonly property int fadeInMs: 150
    readonly property int fadeOutMs: 150
    readonly property int carouselInMs: 315
    readonly property int carouselOutMs: 280

    // The phases: first the wallpaper fades in over the windows and the bar
    // (cover), then it shrinks into the frame (shrink, the border growing round
    // it), then the rest fades in (extras). The fade goes at an even pace and
    // the shrink's eased in and out only gently (a sine), so it's moving a
    // frame or two after the fade's done: the fade easing to a stop and the
    // shrink easing out of one (a cubic) read as a pause between them.
    readonly property real coverEnd: 0.3
    readonly property real cover: root.clamp01(root.progress / root.coverEnd)
    readonly property real shrink: root.easeSine(root.clamp01((root.progress - root.coverEnd) / 0.45))
    readonly property real extras: root.clamp01((root.progress - 0.7) / 0.3)

    function clamp01(v) {
        return Math.max(0, Math.min(1, v))
    }

    function easeSine(t) {
        return (1 - Math.cos(Math.PI * t)) / 2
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
        root.stopProgress()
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
        if (root.progress < root.coverEnd)
            root.runProgress(root.coverEnd, (root.coverEnd - root.progress) / root.coverEnd * root.fadeInMs, "carousel")
        else
            root.runProgress(1, (1 - root.progress) / (1 - root.coverEnd) * root.carouselInMs, "")
    }

    function close() {
        if (!root.active) return
        root.active = false
        heroWait.stop()
        root.stopHold()
        root.applyNow()
        root.commitAccent()
        root.stopProgress()
        if (root.progress > root.coverEnd)
            root.runProgress(root.coverEnd, (root.progress - root.coverEnd) / (1 - root.coverEnd) * root.carouselOutMs, "covered")
        else
            root.uncover()
        // The submap's left whichever way it closed (Escape, IPC).
        root.resetSubmap()
    }

    // Grown back to fill the screen: uncovered once the wallpaper under the
    // windows is the one picked - the wallpaper's own, or the stand-in (see
    // below) till it is - or it's waited long enough.
    readonly property bool uncoverable: root.settled || root.standInReady

    function covered() {
        if (root.uncoverable) root.uncover()
        else holdTimer.start()
    }

    onUncoverableChanged: if (root.uncoverable && holdTimer.running) root.uncover()

    Timer {
        id: holdTimer

        interval: 1500
        onTriggered: root.uncover()
    }

    function uncover() {
        holdTimer.stop()
        root.runProgress(0, root.progress / root.coverEnd * root.fadeOutMs, "")
    }

    // ---------------- the clock ----------------
    // The carousel's own animations - opening and closing (progress), the
    // scrolling (pos), the sliders' glide and hold - are stepped here once a
    // frame, as the window it's on draws them (frameSwapped), each from the
    // time it's been going: at the monitor's own rate, 144 times a second on
    // a 144 Hz one. Qt's own animations aren't, with more than one window up
    // (each bar is one): it steps them all on a timer at the first monitor's
    // rate, 60 times a second there. A timer at that goes on alongside, for a
    // frame that doesn't come.
    property var frameWindow: null
    readonly property bool ticking: root.progressRunning || root.posRunning || root.glideRunning || root.colsRunning
        || (root.holdDir !== 0 && root.focusAt >= root.fHue && root.focusAt <= root.fLight)

    function frameTick() {
        const now = Date.now()
        root.stepProgress(now)
        root.stepPos(now)
        root.stepGlide(now)
        root.stepHold(now)
        root.stepColumns(now)
        if (root.ticking) root.nextFrame()
    }

    // Another frame, drawn even with nothing changed in it.
    function nextFrame() {
        if (root.frameWindow) root.frameWindow.update()
    }

    Timer {
        interval: 16
        repeat: true
        running: root.ticking
        onTriggered: root.frameTick()
    }

    // The columns that come and go, right of Mode: Adaptive color with
    // Static or Dynamic, and the sliders with Purpura or with Adaptive color
    // off. How much of each is there (0-1) eases to what's wanted over
    // colsMs, sliding the sliders over as Adaptive color comes and goes;
    // closed, it's there at once.
    readonly property real adaptiveWanted: root.mode !== "purpura" ? 1 : 0
    readonly property real slidersWanted: root.mode === "purpura" || !(Matugen.available && Matugen.followWallpaper) ? 1 : 0
    property real adaptiveIn: 0
    property real slidersIn: 1
    readonly property int colsMs: 220
    property bool colsRunning: false
    property var colsFrom: null
    property double colsStart: -1

    onAdaptiveWantedChanged: root.moveColumns()
    onSlidersWantedChanged: root.moveColumns()

    function moveColumns() {
        if (!root.shown) {
            root.colsRunning = false
            root.adaptiveIn = root.adaptiveWanted
            root.slidersIn = root.slidersWanted
            return
        }
        root.colsFrom = { adaptive: root.adaptiveIn, sliders: root.slidersIn }
        root.colsStart = -1
        root.colsRunning = true
        root.nextFrame()
    }

    function stepColumns(now) {
        if (!root.colsRunning) return
        if (root.colsStart < 0) root.colsStart = now
        const t = Math.min(1, (now - root.colsStart) / root.colsMs)
        const e = 1 - Math.pow(1 - t, 3)
        root.adaptiveIn = root.lerp(root.colsFrom.adaptive, root.adaptiveWanted, e)
        root.slidersIn = root.lerp(root.colsFrom.sliders, root.slidersWanted, e)
        if (t >= 1) root.colsRunning = false
    }

    // progress on its way from progFrom to progTo, over progMs from
    // progStart (-1: from the first step), then progThen: "carousel" (on into
    // it, once covered), "covered" (grown back, see covered()) or "".
    property bool progressRunning: false
    property real progFrom: 0
    property real progTo: 0
    property real progMs: 1
    property double progStart: -1
    property string progThen: ""

    function runProgress(to, ms, then, start) {
        root.progFrom = root.progress
        root.progTo = to
        root.progMs = Math.max(1, ms)
        root.progStart = start === undefined ? -1 : start
        root.progThen = then
        root.progressRunning = true
        root.nextFrame()
    }

    function stopProgress() {
        root.progressRunning = false
        root.progThen = ""
    }

    function stepProgress(now) {
        if (!root.progressRunning) return
        if (root.progStart < 0) root.progStart = now
        const t = Math.min(1, (now - root.progStart) / root.progMs)
        root.progress = root.lerp(root.progFrom, root.progTo, t)
        if (t < 1) return
        root.progressRunning = false
        const then = root.progThen
        root.progThen = ""
        if (then === "carousel") {
            // On without a pause, from the moment the fade ended.
            root.runProgress(1, root.carouselInMs, "", root.progStart + root.progMs)
            root.stepProgress(now)
        } else if (then === "covered") {
            root.covered()
        }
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

    // The carousel, taken as it opens: Purpura's own, then the images - and
    // following the folder while it's open (refreshItems()). { file, purpura }
    property var items: []
    property int selected: 0

    // The same, for the tiles to be made from: changed a row at a time
    // (Logic.syncModel()), so an image added or removed leaves the other
    // tiles be.
    ListModel {
        id: tileModel
    }

    function setItems(list) {
        root.items = list
        Logic.syncModel(tileModel, list.map(i => ({ key: i.purpura ? "purpura" : i.file, file: i.file, purpura: !!i.purpura })), "key")
    }

    // Where the carousel is, following selected (scrollTo()).
    property real pos: 0
    readonly property int scrollMs: 260
    property bool posRunning: false
    property real posFrom: 0
    property real posTo: 0
    property double posStart: 0

    // Easing out, from where it is now; or at once.
    function scrollTo(index, animated) {
        if (!animated) {
            root.posRunning = false
            root.pos = index
            return
        }
        root.posFrom = root.pos
        root.posTo = index
        root.posStart = Date.now()
        root.posRunning = true
        root.nextFrame()
    }

    function stepPos(now) {
        if (!root.posRunning) return
        const t = Math.min(1, (now - root.posStart) / root.scrollMs)
        root.pos = root.lerp(root.posFrom, root.posTo, 1 - Math.pow(1 - t, 3))
        if (t >= 1) root.posRunning = false
    }

    // The monitor's Mode and Shuffle, as the switches have them.
    property string mode: "purpura"
    property bool shuffle: true

    // With Dynamic, the time till the next turn, under Mode: when the
    // wallpaper said it comes (WallpaperCache.turns), or a whole turn
    // before it's said.
    readonly property double turnAt: Number(WallpaperCache.turns[root.monitor]) || 0
    property double now: Date.now()
    readonly property bool counting: root.shown && root.mode === "dynamic"
    onCountingChanged: root.now = Date.now()

    Timer {
        interval: 250
        repeat: true
        running: root.counting
        onTriggered: root.now = Date.now()
    }

    readonly property string turnText: {
        const left = root.turnAt > 0
            ? Math.max(0, Math.ceil((root.turnAt - root.now) / 1000))
            : Math.round(root.entry.interval)
        const h = Math.floor(left / 3600)
        const m = Math.floor(left / 60) % 60
        const sec = String(left % 60).padStart(2, "0")
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + sec : m + ":" + sec
    }
    // The wallpaper as it was when it opened - full size, ready for the
    // first frame.
    property string heroFile: ""

    function prepare() {
        root.noticeShown = false
        const defaultImage = WallpaperCache.defaultImage
        const s = root.showing
        const e = root.entry
        // The monitor's wallpaper folder's images (Static's and Dynamic's,
        // as the Style page lists them), as the folder is now - it's
        // watched (WallpaperCache.qml).
        const files = WallpaperCache.imagesIn(e.folder)
        let current = ""
        // One picked a moment ago that the wallpaper's still loading or
        // fading in (the stand-in's drawing it meanwhile): that one, rather
        // than the one it still shows.
        if (root.standInFile !== "" && root.standInMonitor === root.monitor) {
            if (!root.standInPurpura) current = root.standInFile
        } else if (s && s.mode !== "purpura" && typeof s.file === "string" && s.file !== "") {
            current = s.file
        } else if (!s && e.mode === "static" && e.image !== "") {
            current = e.image
        }
        root.openedOn = current
        const list = [{ file: defaultImage, purpura: true }]
            .concat(root.withFile(files, e.folder, current).map(f => ({ file: f, purpura: false })))
        // The Mode before the list, so its wallpapers come up as they are,
        // without fading.
        // Static or Dynamic without a folder that has images in it
        // (never set, gone, empty) is Purpura till it has one.
        root.mode = list.length > 1 ? e.mode : "purpura"
        root.setItems(list)
        let at = current === "" ? 0 : Math.max(0, list.findIndex(i => !i.purpura && i.file === current))
        if (root.mode === "purpura") at = 0
        else if (at === 0 && list.length > 1) at = Math.max(1, list.findIndex(i => !i.purpura && i.file === e.image))
        root.selected = at
        root.scrollTo(at, false)
        root.heroFile = list[at].file
        root.shuffle = e.shuffle
        root.focusAt = root.fCarousel
        root.appliedKey = root.keyOf(list[at], root.mode)
        root.appliedFile = list[at].purpura ? "" : list[at].file
        root.appliedPurpura = !!list[at].purpura
        root.changedAny = false
        root.sync()
    }

    readonly property var selectedItem: root.items[root.selected] || null

    // The folder's images while it's open, as WallpaperCache has them: it
    // watches the folder, so an image added to it joins the carousel and one
    // removed leaves it, as it happens.
    readonly property var folderFiles: root.shown ? WallpaperCache.imagesIn(root.entry.folder) : []
    onFolderFilesChanged: if (root.shown && root.items.length > 0) root.refreshItems()

    // The wallpaper it opened on (prepare()): what's on screen.
    property string openedOn: ""

    // `files` (the folder's images) with `file` among them, if it isn't
    // already: where it goes in name order, if it's one of the folder's
    // (gone from it since), otherwise at the end.
    function withFile(files, folder, file) {
        if (file === "" || files.indexOf(file) >= 0) return files
        let at = files.length
        if (Logic.parentOf(file) === folder) {
            const name = Logic.baseName(file)
            const after = files.findIndex(f => Logic.naturalCompare(Logic.baseName(f), name) > 0)
            if (after >= 0) at = after
        }
        return files.slice(0, at).concat([file], files.slice(at))
    }

    // The carousel, the folder's images as they are now - and, gone from it
    // or never in it, the one on screen and the one in the frame still.
    function refreshItems() {
        const folder = root.entry.folder
        const item = root.selectedItem
        let files = root.withFile(root.folderFiles, folder, root.openedOn)
        if (item && !item.purpura) files = root.withFile(files, folder, item.file)
        const list = [root.items[0]].concat(files.map(f => ({ file: f, purpura: false })))
        if (list.length === root.items.length && list.every((i, n) => i.file === root.items[n].file)) return
        const at = !item ? 0 : item.purpura ? 0 : Math.max(0, list.findIndex(i => !i.purpura && i.file === item.file))
        const was = {}
        root.items.forEach((i, n) => {
            if (!i.purpura) was[i.file] = n - root.pos
        })
        root.setItems(list)
        // Still on the same one: the carousel moves along with it, so it
        // stays in the frame.
        const step = at - root.selected
        if (step !== 0) {
            root.selected = at
            root.pos += step
            root.posFrom += step
            root.posTo += step
        }
        // The rest slide over to where they are now (a place up or down,
        // as one's added or removed between them and the frame).
        const moves = {}
        list.forEach((i, n) => {
            const by = i.purpura || was[i.file] === undefined ? 0 : was[i.file] - (n - root.pos)
            if (Math.abs(by) > 0.001) moves[i.file] = by
        })
        root.itemsShifted(moves)
    }

    // file -> where its tile was, from where it is now (in entries, + down
    // the carousel), to slide from there.
    signal itemsShifted(var moves)

    // The accent a wallpaper makes (Matugen.qml's, from WallpaperCache's
    // colors): the frame's border is in it. Purpura's own is drawn in the
    // accent already - the one being set (Theme.picked, not the shade it's
    // fading through), as is one whose colors aren't known yet.
    function colorOf(item) {
        if (!item || item.purpura) return Theme.picked
        const raw = WallpaperCache.colorsOf(item.file)
        const accents = raw ? Matugen.accentsOf(raw) : []
        return accents.length > 0 ? accents[0] : Theme.picked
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
        root.scrollTo(next, true)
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
        root.standInFor(item)
    }

    // The monitor shows what was picked: the carousel can uncover the desktop.
    readonly property bool settled: {
        if (!root.changedAny) return true
        const s = root.showing
        if (!s) return false
        return root.appliedPurpura ? s.mode === "purpura" : s.file === root.appliedFile
    }

    // ---------------- the switches ----------------
    // Mode's places, top to bottom: Dynamic twice, its images in turn and
    // shuffled - the Style page's Mode and Shuffle in one, here alone.
    readonly property var modePlaces: [
        { mode: "purpura", shuffle: false, label: "Purpura" },
        { mode: "static", shuffle: false, label: "Static" },
        { mode: "dynamic", shuffle: false, label: "Dynamic" },
        { mode: "dynamic", shuffle: true, label: "Dynamic + Shuffle" }
    ]
    readonly property int modeAt: root.mode === "dynamic" ? (root.shuffle ? 3 : 2) : root.mode === "static" ? 1 : 0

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

    // Mode, a place up (towards Purpura) or down (towards Dynamic +
    // Shuffle). Off Purpura's own, onto the image the monitor had (or the
    // first there is), Adaptive color on; with no image at all, it stays on
    // Purpura. Back on Purpura, the accent's the first preset
    // (purpuraAccent()). Between Dynamic's two, only Shuffle changes.
    function stepMode(dir) {
        const at = root.modeAt + dir
        if (at < 0 || at >= root.modePlaces.length) return
        const place = root.modePlaces[at]
        const next = place.mode
        if (next === "dynamic" && root.mode === "dynamic") {
            root.setShuffle(place.shuffle)
            return
        }
        if (next === "purpura") {
            root.mode = "purpura"
            root.selected = 0
            root.scrollTo(0, true)
            root.purpuraAccent()
            applyTimer.restart()
            return
        }
        // No wallpaper folder (or none with images in it): no further.
        if (root.imageCount === 0) {
            root.tell("Wallpaper path invalid/not set in style settings.")
            return
        }
        const fromPurpura = root.mode === "purpura"
        if (next === "dynamic") root.shuffle = place.shuffle
        if (root.selectedItem.purpura) {
            const e = root.entry
            let found = root.items.findIndex(i => !i.purpura && i.file === e.image)
            if (next === "dynamic") {
                const inFolder = root.items.findIndex(i => !i.purpura && e.folder !== "" && Logic.parentOf(i.file) === e.folder)
                if (inFolder >= 0) found = inFolder
            }
            if (found < 0) found = 1
            root.selected = found
            root.scrollTo(found, true)
        }
        root.mode = next
        // Off Purpura, the accent follows the wallpaper again.
        if (fromPurpura && Matugen.available && !Matugen.followWallpaper) root.setAdaptive(true)
        else root.glideToSelected()
        applyTimer.restart()
    }

    // A line at the bottom of the screen, for a moment.
    property string notice: ""
    property bool noticeShown: false

    function tell(text) {
        root.notice = text
        root.noticeShown = true
        noticeTimer.restart()
    }

    Timer {
        id: noticeTimer

        interval: 2500
        onTriggered: root.noticeShown = false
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
        root.glideT = 0
        root.glideStart = Date.now()
        root.glideRunning = true
        root.nextFrame()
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

    // Easing out over glideMs.
    readonly property int glideMs: 350
    property bool glideRunning: false
    property double glideStart: 0

    function stepGlide(now) {
        if (!root.glideRunning) return
        const t = Math.min(1, (now - root.glideStart) / root.glideMs)
        root.glideT = 1 - Math.pow(1 - t, 3)
        if (t >= 1) root.glideRunning = false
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
        if (root.glideRunning) {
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
        root.glideRunning = false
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
    // What Left / Right go between: the carousel, then the columns there are
    // (stops).
    readonly property int fCarousel: 0
    readonly property int fHue: 1
    readonly property int fSat: 2
    readonly property int fLight: 3
    readonly property int fMode: 4
    readonly property int fAdaptive: 5
    property int focusAt: 0

    // Up / Down held on a slider: it moves at one steady speed, from the
    // moment it's pressed till it's let go - the whole way in a second and a
    // half, a step every frame (stepHold()) rather than by the keyboard's
    // repeats, which are passed over (as is any press of the key already
    // held). On the carousel, the next wallpaper every 160ms.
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

        interval: 160
        repeat: true
        onTriggered: {
            if (!root.active || root.holdDir === 0 || root.focusAt !== root.fCarousel) {
                root.stopHold()
                return
            }
            root.moveBy(root.holdDir)
        }
    }

    function stepHold(now) {
        if (root.holdDir === 0 || root.focusAt < root.fHue || root.focusAt > root.fLight) return
        if (!root.active) {
            root.stopHold()
            return
        }
        // Up (-1) raises the value.
        root.slide(root.focusAt, -root.holdDir * (now - root.holdLast) * root.slidePerMs)
        root.holdLast = now
    }

    // In order, left to right: the carousel and Mode, then Adaptive color
    // (not with Purpura), then the sliders (with Purpura, or with Adaptive
    // color off).
    readonly property var stops: [root.fCarousel, root.fMode]
        .concat(root.adaptiveWanted > 0 ? [root.fAdaptive] : [])
        .concat(root.slidersWanted > 0 ? [root.fHue, root.fSat, root.fLight] : [])
    // One gone from under it: back to Mode.
    onStopsChanged: if (root.stops.indexOf(root.focusAt) < 0) root.focusAt = root.fMode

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
            // there.
            const stops = root.stops
            const at = Math.max(0, stops.indexOf(f))
            root.focusAt = stops[(at + (k === Qt.Key_Left ? -1 : 1) + stops.length) % stops.length]
        } else if (k === Qt.Key_Up || k === Qt.Key_Down) {
            // Held already: the keyboard's repeats count for nothing.
            if (event.isAutoRepeat || root.holdKey === k) return true
            const dir = k === Qt.Key_Up ? -1 : 1
            if (f === root.fAdaptive) {
                if (root.mode !== "purpura") root.setAdaptive(dir < 0)
            } else if (f === root.fMode) {
                root.stepMode(dir)
            } else {
                // One step at once, so a tap moves it too; then steadily.
                if (f === root.fCarousel) root.moveBy(dir)
                else root.slide(f, -dir * root.slideStep)
                root.holdLast = Date.now()
                root.holdDir = dir
                root.holdKey = k
                if (f === root.fCarousel) holdRepeat.restart()
                else root.nextFrame()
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

            // Its frames are the carousel's clock (frameTick()).
            Binding {
                when: win.here
                target: root
                property: "frameWindow"
                value: keys.Window.window
            }

            Connections {
                target: win.here ? keys.Window.window : null

                function onFrameSwapped() {
                    root.frameTick()
                }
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

            // Everything, faded in over the desktop - as one picture while it
            // fades (a layer): faded each on its own, the black under the
            // wallpaper showed through the wallpaper's half-faded copy,
            // darkening it midway (with no windows, plain to see).
            Item {
                anchors.fill: parent
                opacity: root.cover
                layer.enabled: root.cover > 0 && root.cover < 1

                Rectangle {
                    anchors.fill: parent
                    color: "black"
                }

                // ---------------- the carousel ----------------
                Repeater {
                    model: win.here ? tileModel : null

                    Item {
                        id: tile

                        required property string file
                        required property bool purpura
                        required property int index
                        readonly property real offset: tile.index - root.pos + tile.shift
                        // Moved by an image added or removed while it's
                        // open: from where it was, sliding to its place.
                        property real shift: 0

                        NumberAnimation {
                            id: slide

                            target: tile
                            property: "shift"
                            to: 0
                            duration: 200
                            easing.type: Easing.OutCubic
                        }

                        Connections {
                            target: root

                            function onItemsShifted(moves) {
                                const by = moves[tile.file]
                                if (by === undefined) return
                                tile.shift += by
                                slide.restart()
                            }
                        }
                        readonly property bool inFrame: tile.index === root.selected
                        // Close enough to be seen, or about to be.
                        readonly property bool near: Math.abs(tile.index - root.selected) <= 3
                        // The wallpaper it opened on draws as the hero (below).
                        readonly property bool isHero: tile.inFrame && tile.file === root.heroFile && heroImage.ready
                        readonly property rect box: tile.inFrame ? win.rectFor(tile.offset, win.grow) : win.rectFor(tile.offset, 0)
                        // One of the Mode's (Purpura's own, or the images),
                        // fading in and out as the Mode changes - or in the
                        // frame still: Purpura's, with Static or Dynamic on
                        // and their first images come into an empty folder.
                        property real kept: root.belongs(tile) || (tile.purpura && tile.inFrame) ? 1 : 0
                        Behavior on kept {
                            NumberAnimation {
                                duration: 200
                            }
                        }
                        // One come into the folder while it's open: faded
                        // in.
                        property real born: root.progress >= 1 ? 0 : 1
                        Component.onCompleted: tile.born = 1
                        Behavior on born {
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
                        opacity: tile.kept * tile.born * (tile.inFrame ? 1 : root.extras) * (1 - 0.45 * Math.min(1, Math.abs(tile.offset)))

                        Recolored {
                            id: thumb

                            anchors.fill: parent
                            visible: !tile.isHero && !(full.status === Image.Ready && full.visible)
                            source: tile.near ? Logic.fileUrl(tile.purpura ? tile.file
                                : WallpaperCache.thumbOf(tile.file)) : ""
                            asynchronous: true
                            smooth: true
                            fillMode: tile.purpura || win.fit === "fill" ? Image.PreserveAspectCrop
                                : win.fit === "fit" ? Image.PreserveAspectFit : Image.Stretch
                            sourceSize: Qt.size(1280, 1280)
                            recolored: tile.purpura
                            accent: Theme.hexOf(Theme.primary)
                            shader: Avatar.shader
                        }

                        // Full size, for the one in the frame - grown back to
                        // the whole screen as it closes.
                        Recolored {
                            id: full

                            anchors.fill: parent
                            visible: !tile.isHero && full.status === Image.Ready
                            source: tile.inFrame && !tile.isHero ? Logic.fileUrl(tile.file) : ""
                            asynchronous: true
                            smooth: true
                            fillMode: thumb.fillMode
                            sourceSize: win.fullPixels
                            recolored: tile.purpura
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

                // The wallpaper's name, under the frame - none for Purpura's.
                Text {
                    x: win.frameX
                    y: win.frameY + win.entryH + win.borderW + Config.scaled(10, win.uiScale)
                    width: win.entryW
                    opacity: root.extras
                    elide: Text.ElideMiddle
                    horizontalAlignment: Text.AlignHCenter
                    text: !root.selectedItem || root.selectedItem.purpura ? ""
                        : Logic.tildePath(root.selectedItem.file, Quickshell.env("HOME"))
                    color: Theme.hintOf(root.frameColor)
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(13, win.uiScale)
                }

                // The notice (tell()), at the bottom.
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: win.sh - height - Config.scaled(48, win.uiScale)
                    opacity: root.noticeShown && root.active ? root.extras : 0
                    visible: opacity > 0
                    text: root.notice
                    color: Theme.lightOf(root.frameColor)
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(14, win.uiScale)
                    font.bold: true

                    Behavior on opacity {
                        NumberAnimation {
                            duration: 160
                        }
                    }
                }

                // ---------------- the sliders and switches ----------------
                // Columns, left to right as Left / Right goes, each named
                // under it and all in the frame's color (tint): Mode, which
                // stays put; then Adaptive color, with Static or Dynamic;
                // then the sliders, with Purpura or with Adaptive color off -
                // those two fading in and out where they stand as they come
                // and go (adaptiveIn, slidersIn).
                Item {
                    id: panel

                    x: win.frameX + win.entryW + Math.round(win.sw * 0.07)
                    width: win.sw - panel.x - Math.round(win.sw * 0.05)
                    height: win.sh
                    opacity: root.extras

                    readonly property real trackW: Config.scaled(56, win.uiScale)
                    readonly property real sliderW: Config.scaled(64, win.uiScale)
                    readonly property real sliderH: Math.round(win.sh * 0.42)
                    readonly property real switchH: Math.round(win.sh * 0.12)
                    readonly property real modeH: Math.round(win.sh * 0.4)
                    // From one column's middle to the next's - the tracks',
                    // whatever's written under them.
                    readonly property real pitch: Config.scaled(150, win.uiScale)
                    // Mode's middle: where it'd be with all five there, them
                    // centered, then a little nearer the carousel.
                    readonly property real modeX: Math.round(panel.width / 2 - 2 * panel.pitch - Config.scaled(50, win.uiScale))
                    // Each track's middle level with the frame's; the names
                    // under them hang below.
                    readonly property real middleY: win.frameY + win.entryH / 2

                    function topFor(trackH) {
                        return Math.round(panel.middleY - trackH / 2)
                    }
                    // The first slider's: always after Adaptive color's
                    // place - with Purpura, a gap where it'd be.
                    readonly property real slidersX: panel.modeX + 2 * panel.pitch

                    CarouselSwitch {
                        id: modeSwitch

                        x: Math.round(panel.modeX - width / 2)
                        y: panel.topFor(panel.modeH)
                        uiScale: win.uiScale
                        trackW: panel.trackW
                        trackH: panel.modeH
                        label: "MODE"
                        choices: root.modePlaces.map(p => p.label)
                        at: root.modeAt
                        // Off Purpura only with images to show.
                        lockedFrom: root.imageCount === 0 ? 1 : -1
                        tint: root.frameColor
                        focused: root.focusAt === root.fMode
                    }

                    // With Dynamic, under Mode's name: a repeat icon (a
                    // shuffle one with Shuffle) and the time till the next
                    // wallpaper.
                    Column {
                        id: turnBox

                        readonly property color shade: root.focusAt === root.fMode
                            ? Theme.lightOf(root.frameColor) : Theme.hintOf(root.frameColor)

                        x: Math.round(panel.modeX - width / 2)
                        y: modeSwitch.y + modeSwitch.height + Config.scaled(10, win.uiScale)
                        spacing: Config.scaled(4, win.uiScale)
                        opacity: root.mode === "dynamic" ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity {
                            NumberAnimation {
                                duration: 160
                            }
                        }

                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: turnIcon.width
                            height: turnIcon.height

                            IconImage {
                                id: turnIcon
                                // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                                visible: false
                                implicitSize: Config.scaled(18, win.uiScale)
                                source: Quickshell.iconPath(root.shuffle ? "media-playlist-shuffle-symbolic" : "media-playlist-repeat-symbolic")
                            }

                            ColorOverlay {
                                anchors.fill: turnIcon
                                source: turnIcon
                                color: turnBox.shade
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.turnText
                            color: turnBox.shade
                            font.family: Config.fontfamily
                            font.pixelSize: Config.scaled(13, win.uiScale)
                            font.bold: true
                        }
                    }

                    CarouselSwitch {
                        x: Math.round(panel.modeX + panel.pitch - width / 2)
                        y: panel.topFor(panel.switchH)
                        // Not with Purpura, whose wallpaper is in the accent
                        // already.
                        visible: root.adaptiveIn > 0
                        shownAmount: root.adaptiveIn
                        uiScale: win.uiScale
                        trackW: panel.trackW
                        trackH: panel.switchH
                        label: "ADAPTIVE COLOR"
                        choices: ["On", "Off"]
                        at: Matugen.followWallpaper ? 0 : 1
                        dimmed: !Matugen.available
                        tint: root.frameColor
                        focused: root.focusAt === root.fAdaptive
                    }

                    // With Adaptive color on, the accent's the wallpaper's:
                    // no sliders.
                    CarouselSlider {
                        x: Math.round(panel.slidersX - width / 2)
                        y: panel.topFor(panel.sliderH)
                        visible: root.slidersIn > 0
                        shownAmount: root.slidersIn
                        uiScale: win.uiScale
                        trackW: panel.sliderW
                        trackH: panel.sliderH
                        label: "HUE"
                        valueText: Math.round(root.pickH) % 360 + "°"
                        value: root.pickH / 360
                        colorAt: t => Theme.pickerColor(t * 360, root.pickS, root.pickL)
                        headColor: root.sliderColor
                        tint: root.frameColor
                        focused: root.focusAt === root.fHue
                    }

                    CarouselSlider {
                        x: Math.round(panel.slidersX + panel.pitch - width / 2)
                        y: panel.topFor(panel.sliderH)
                        visible: root.slidersIn > 0
                        shownAmount: root.slidersIn
                        uiScale: win.uiScale
                        trackW: panel.sliderW
                        trackH: panel.sliderH
                        label: "SATURATION"
                        valueText: Math.round(root.pickS * 100) + "%"
                        value: (root.pickS - Theme.minSaturation) / (1 - Theme.minSaturation)
                        colorAt: t => Theme.pickerColor(root.pickH, Theme.minSaturation + t * (1 - Theme.minSaturation), root.pickL)
                        headColor: root.sliderColor
                        tint: root.frameColor
                        focused: root.focusAt === root.fSat
                    }

                    CarouselSlider {
                        x: Math.round(panel.slidersX + 2 * panel.pitch - width / 2)
                        y: panel.topFor(panel.sliderH)
                        visible: root.slidersIn > 0
                        shownAmount: root.slidersIn
                        uiScale: win.uiScale
                        trackW: panel.sliderW
                        trackH: panel.sliderH
                        label: "LIGHTNESS"
                        valueText: Math.round(root.pickL * 100) + "%"
                        value: (root.pickL - Theme.minLightness) / (Theme.maxLightness - Theme.minLightness)
                        colorAt: t => Theme.pickerColor(root.pickH, root.pickS,
                            Theme.minLightness + t * (Theme.maxLightness - Theme.minLightness))
                        headColor: root.sliderColor
                        tint: root.frameColor
                        focused: root.focusAt === root.fLight
                    }

                    // Corner marks round what Left / Right has picked: the
                    // frame, or a column's track (the name under it left
                    // out). They jump straight to the next, no glide.
                    Item {
                        id: corners

                        readonly property real gap: Config.scaled(10, win.uiScale)
                        readonly property real arm: Config.scaled(16, win.uiScale)
                        readonly property real line: Config.scaled(2, win.uiScale)
                        readonly property color tone: Theme.lightOf(root.frameColor)

                        // The focused element's box, in the panel's terms.
                        function boxFor(f) {
                            if (f === root.fCarousel) {
                                const bw = win.borderW
                                return Qt.rect(win.frameX - bw - panel.x, win.frameY - bw,
                                               win.entryW + 2 * bw, win.entryH + 2 * bw)
                            }
                            let cx = panel.modeX, w = panel.trackW, h = panel.modeH
                            if (f === root.fAdaptive) {
                                cx = panel.modeX + panel.pitch
                                h = panel.switchH
                            } else if (f === root.fHue || f === root.fSat || f === root.fLight) {
                                cx = panel.slidersX + (f - root.fHue) * panel.pitch
                                w = panel.sliderW
                                h = panel.sliderH
                            }
                            return Qt.rect(cx - w / 2, panel.topFor(h), w, h)
                        }

                        // At once on the focused one's box.
                        readonly property rect box: corners.boxFor(root.focusAt)

                        x: Math.round(corners.box.x - corners.gap)
                        y: Math.round(corners.box.y - corners.gap)
                        width: Math.round(corners.box.width + 2 * corners.gap)
                        height: Math.round(corners.box.height + 2 * corners.gap)

                        // ┌ ┐ └ ┘: each corner two strips, along and down.
                        Repeater {
                            model: 4

                            Item {
                                required property int index
                                readonly property bool atRight: index % 2 === 1
                                readonly property bool atBottom: index >= 2

                                x: atRight ? corners.width - corners.arm : 0
                                y: atBottom ? corners.height - corners.arm : 0
                                width: corners.arm
                                height: corners.arm

                                Rectangle {
                                    y: parent.atBottom ? parent.height - corners.line : 0
                                    width: parent.width
                                    height: corners.line
                                    color: corners.tone
                                }

                                Rectangle {
                                    x: parent.atRight ? parent.width - corners.line : 0
                                    width: corners.line
                                    height: parent.height
                                    color: corners.tone
                                }
                            }
                        }
                    }
                }
            }

            // What this monitor's showing, for the hero while it's closed -
            // the stand-in's, while there's one.
            readonly property string restingFile: {
                if (root.standInFile !== "" && root.standInMonitor === win.modelData.name) return root.standInFile
                const s = WallpaperCache.shown[win.modelData.name]
                if (s && s.mode !== "purpura" && typeof s.file === "string" && s.file !== "") return s.file
                return WallpaperCache.defaultImage
            }
        }
    }

    // ---------------- the stand-in ----------------
    // The wallpaper last picked, drawn under the windows and the bar (on the
    // Bottom layer, over the wallpaper's own) till the wallpaper shows it
    // itself - loading it and fading it in takes it a while, longer than the
    // carousel takes to close. So it uncovers the desktop at once, rather
    // than wait for it.
    property string standInMonitor: ""
    // The image, Purpura's own included ("" for none).
    property string standInFile: ""
    property bool standInPurpura: false
    // Set by its window: drawn, its image loaded.
    property bool standInDrawn: false
    readonly property bool standInReady: root.standInFile !== "" && root.standInDrawn
        && root.standInMonitor === root.monitor

    onStandInFileChanged: root.standInDrawn = false

    function standInFor(item) {
        root.standInMonitor = root.monitor
        root.standInPurpura = !!item.purpura
        root.standInFile = item.purpura ? WallpaperCache.defaultImage : item.file
        standInLimit.restart()
        root.checkStandIn()
    }

    // Gone once the wallpaper shows the same (faded in all the way).
    function checkStandIn() {
        if (root.standInFile === "") return
        const s = WallpaperCache.shown[root.standInMonitor] || null
        if (!s) return
        if (root.standInPurpura ? s.mode === "purpura" : s.file === root.standInFile) {
            standInLimit.stop()
            root.standInFile = ""
        }
    }

    Connections {
        target: WallpaperCache

        function onShownChanged() {
            root.checkStandIn()
        }
    }

    // Never longer than this, should the wallpaper not get there.
    Timer {
        id: standInLimit

        interval: 6000
        onTriggered: root.standInFile = ""
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: standIn

            required property ShellScreen modelData
            readonly property bool here: standIn.modelData.name === root.standInMonitor
            // How this monitor's wallpaper fits it (wallpapers.json).
            readonly property string fit: Logic.entryFor(root.wallpapers, standIn.modelData.name).fit

            screen: standIn.modelData
            visible: standIn.here && root.standInFile !== ""
            // As the wallpaper's own window is, round an image that fits.
            color: "black"
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.namespace: "purpura-carousel-standin"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            // Clicks go through it.
            mask: Region {}

            // Drawn as the wallpaper draws it (Backdrop.qml), at the size
            // the carousel had it, so it's the copy that's loaded already.
            Recolored {
                id: standInImage

                anchors.fill: parent
                source: standIn.visible ? Logic.fileUrl(root.standInFile) : ""
                asynchronous: true
                smooth: true
                fillMode: root.standInPurpura || standIn.fit === "fill" ? Image.PreserveAspectCrop
                    : standIn.fit === "fit" ? Image.PreserveAspectFit : Image.Stretch
                sourceSize: Qt.size(Math.round(standIn.modelData.width * standIn.modelData.devicePixelRatio),
                                    Math.round(standIn.modelData.height * standIn.modelData.devicePixelRatio))
                recolored: root.standInPurpura
                accent: Theme.hexOf(Theme.primary)
                shader: Avatar.shader
            }

            Connections {
                target: standIn.here ? standInImage.Window.window : null

                function onFrameSwapped() {
                    if (standInImage.status === Image.Ready && root.standInFile !== "") root.standInDrawn = true
                }
            }
        }
    }

    // The frame's border: with Adaptive color on, the color of the wallpaper
    // in it, the accent it'd make; off, the accent being set, following the
    // sliders - Theme.picked, which changes at once, rather than the accent
    // as it fades there (Theme.primary): Mode back on Purpura, it's the
    // first preset straight away, as a wallpaper's color is. The columns on
    // the right and the wallpaper's name are in it too, in Theme's shades of
    // it, so they change with the frame - not later, once matugen's set the
    // accent - and look as they will then.
    property color frameColor: Matugen.followWallpaper ? root.colorOf(root.selectedItem) : Theme.picked
    Behavior on frameColor {
        ColorAnimation {
            duration: 300
        }
    }

    // The accent to come, for the lights of Logitech devices: the wallpaper's
    // in the frame, on the monitor whose wallpaper the accent follows (another's
    // doesn't change it); otherwise the one being set.
    readonly property bool followedHere: Matugen.available && Matugen.followWallpaper
        && (root.monitor === Matugen.primaryName || Matugen.wallpaperMonitor === "" || root.monitor === Matugen.wallpaperMonitor)
    readonly property string accentToCome: {
        if (!root.active) return ""
        const color = root.followedHere ? root.colorOf(root.selectedItem) : Theme.picked
        return typeof color === "string" ? Theme.normalize(color) : Theme.hexOf(color)
    }

    Binding {
        target: DeviceLights
        property: "coming"
        value: root.accentToCome
    }

    // ---------------- the pieces ----------------
    // An option's name, and under it its value, centered under the option.
    component UnderLabel: Column {
        id: under

        property real uiScale: 1.0
        property string label: ""
        property string valueText: ""
        property bool focused: false
        // The color it's in, as Theme.fgcolor (its shades Theme's of it).
        property color tint: Theme.fgcolor

        spacing: Config.scaled(2, under.uiScale)

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: under.label
            color: under.focused ? Theme.lightOf(under.tint) : under.tint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(14, under.uiScale)
            font.bold: true
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: under.valueText
            color: under.focused ? Theme.lightOf(under.tint) : Theme.hintOf(under.tint)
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
        // Its border's color, as Theme.fgcolor (see UnderLabel).
        property color tint: Theme.fgcolor
        property bool focused: false
        // How much of it's there (0-1), coming or going.
        property real shownAmount: 1
        readonly property int segments: 24

        // Clear of the corner marks round the track.
        spacing: Config.scaled(20, slider.uiScale)
        opacity: slider.shownAmount


        Rectangle {
            id: track

            anchors.horizontalCenter: parent.horizontalCenter
            width: slider.trackW
            height: slider.trackH
            color: Config.fillcolor
            border.width: Config.scaled(slider.focused ? 3 : 2, slider.uiScale)
            border.color: slider.focused ? Theme.lightOf(slider.tint) : Theme.darkOf(slider.tint)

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
                    border.color: slider.focused ? "white" : Theme.lightOf(slider.tint)
                }
            }
        }

        UnderLabel {
            anchors.horizontalCenter: parent.horizontalCenter
            uiScale: slider.uiScale
            label: slider.label
            valueText: slider.valueText
            tint: slider.tint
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
        // Its color, as Theme.fgcolor (see UnderLabel).
        property color tint: Theme.fgcolor
        // How much of it's there (0-1), coming or going.
        property real shownAmount: 1
        // The first place it can't go to, -1 with none: from there down,
        // its edges are dashed.
        property int lockedFrom: -1
        readonly property real edge: Config.scaled(toggle.focused ? 3 : 2, toggle.uiScale)
        readonly property color edgeColor: toggle.focused ? Theme.lightOf(toggle.tint) : Theme.darkOf(toggle.tint)
        // Where the dashes start, down the track.
        readonly property real solidH: toggle.lockedFrom < 0 ? toggle.trackH
            : Math.round(toggle.trackH * toggle.lockedFrom / toggle.choices.length)
        // Dimmed, it's faint till it's picked.
        property real dim: toggle.dimmed && !toggle.focused ? 0.45 : 1
        Behavior on dim {
            NumberAnimation {
                duration: 160
            }
        }

        // Clear of the corner marks round the track.
        spacing: Config.scaled(20, toggle.uiScale)
        opacity: toggle.shownAmount * toggle.dim


        Rectangle {
            id: switchTrack

            anchors.horizontalCenter: parent.horizontalCenter
            width: toggle.trackW
            height: toggle.trackH
            color: Config.fillcolor
            // Drawn by hand below while some places are locked.
            border.width: toggle.lockedFrom < 0 ? toggle.edge : 0
            border.color: toggle.edgeColor

            // Locked: solid edges down to the first place it can't go to,
            // dashed from there.
            Item {
                anchors.fill: parent
                visible: toggle.lockedFrom >= 0

                Rectangle {
                    width: parent.width
                    height: toggle.edge
                    visible: toggle.solidH > 0
                    color: toggle.edgeColor
                }
                Rectangle {
                    width: toggle.edge
                    height: toggle.solidH
                    color: toggle.edgeColor
                }
                Rectangle {
                    x: parent.width - toggle.edge
                    width: toggle.edge
                    height: toggle.solidH
                    color: toggle.edgeColor
                }
                DashLine {
                    y: toggle.solidH
                    width: toggle.edge
                    height: parent.height - toggle.solidH
                    vertical: true
                    color: toggle.edgeColor
                    uiScale: toggle.uiScale
                }
                DashLine {
                    x: parent.width - toggle.edge
                    y: toggle.solidH
                    width: toggle.edge
                    height: parent.height - toggle.solidH
                    vertical: true
                    color: toggle.edgeColor
                    uiScale: toggle.uiScale
                }
                DashLine {
                    y: parent.height - toggle.edge
                    width: parent.width
                    height: toggle.edge
                    color: toggle.edgeColor
                    uiScale: toggle.uiScale
                }
            }

            Item {
                id: inside

                anchors {
                    fill: parent
                    margins: toggle.edge + Config.scaled(4, toggle.uiScale)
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
                        color: Theme.darkOf(toggle.tint)
                    }
                }

                Rectangle {
                    width: inside.width
                    height: Math.round(inside.height / toggle.choices.length)
                    y: Math.round(inside.height * toggle.at / toggle.choices.length)
                    // On (the top) is lit; the rest are the dark shade.
                    color: toggle.at === 0 ? toggle.tint : Theme.darkOf(toggle.tint)
                    border.width: Config.scaled(2, toggle.uiScale)
                    border.color: toggle.focused ? Theme.lightOf(toggle.tint) : toggle.tint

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
            tint: toggle.tint
            focused: toggle.focused
        }
    }
}
