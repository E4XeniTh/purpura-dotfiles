pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../../wallpaper/WallpaperLogic.js" as Logic

// The wallpapers the shell knows: every image a monitor has shown at least
// once, and every one in a monitor's wallpaper folder in Settings > General >
// Style > Wallpaper (Static's and Dynamic's both), with a Static image of its
// own - whichever mode is on now. Each keeps a small copy (a thumbnail, made
// with ImageMagick) and the colors matugen finds in it, so the wallpaper
// carousel (META + the key next to X, see panels/WallpaperCarousel.qml) scrolls through a
// folder's images without decoding whole photos, and Follow wallpaper color
// (Matugen.qml) has a known image's color at once instead of asking matugen
// again. Each folder's looked in as the shell starts, and again whenever a
// monitor's put on it (imagesIn()) - and watched meanwhile (FolderWatch.qml),
// so an image added to it, removed or renamed is in the list at once.
//
// Kept in $XDG_CACHE_HOME/purpura/wallpapers/ (~/.cache unless set):
// index.json, and the thumbnails beside it. index.json is
//
//   { "version": 1, "images": { "/abs/path.png": {
//       "mtime": 1733000000, "thumb": "/…/wallpapers/<key>-<mtime>.jpg",
//       "colors": ["#rrggbb", …] (matugen's, as found - Matugen.qml lightens
//                                 them into accents), or null not yet,
//       "used": ms since the epoch it was last on screen (0 never),
//       "picked": true while the Style page has it } } }
//
// An image that's changed since (a newer modification time) is done again;
// one that's gone is forgotten, its thumbnail with it. Only one image is
// worked on at a time, at the lowest priority, so a big Dynamic folder
// fills in in the background without getting in the way.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string dir: (Quickshell.env("XDG_CACHE_HOME") || root.home + "/.cache") + "/purpura/wallpapers"
    readonly property string defaultImage: root.home + "/.config/hypr/wallpapers/default.png"

    // path -> { mtime, thumb, colors, used, picked }
    property var images: ({})
    // Read once the index is: nothing's queued before.
    property bool ready: false

    // The images with a thumbnail made (or none to make - no ImageMagick -
    // then the image itself stands in), folder by folder, each in name order.
    readonly property var list: {
        const out = Object.keys(root.images).filter(p => root.images[p].mtime > 0)
        return out.sort((a, b) => {
            const pa = Logic.parentOf(a), pb = Logic.parentOf(b)
            if (pa !== pb) return Logic.naturalCompare(pa, pb)
            return Logic.naturalCompare(Logic.baseName(a), Logic.baseName(b))
        })
    }

    // The images in `folder` (a monitor's wallpaper folder), as full paths in
    // name order - [] till it's been looked in. Bound to, it follows the
    // folder as it changes.
    function imagesIn(folder) {
        const names = folder ? root.folders[folder] : undefined
        if (names === undefined) return []
        return names.map(n => Logic.joinPath(folder, n))
    }

    // What to draw for `path`: its thumbnail, or the image itself without one.
    function thumbOf(path) {
        const e = root.images[path]
        return e && e.thumb ? e.thumb : path
    }

    // matugen's colors for `path`, best first, or null when they're not known
    // yet.
    function colorsOf(path) {
        const e = root.images[path]
        return e && Array.isArray(e.colors) ? e.colors : null
    }

    // Matugen.qml found these in `path` itself: kept, so it needn't again.
    function remember(path, colors) {
        if (typeof path !== "string" || path === "" || path === root.defaultImage || !Array.isArray(colors)) return
        const e = root.images[path]
        if (e && JSON.stringify(e.colors) === JSON.stringify(colors)) return
        // Matugen only looks at what's on screen, or about to be: used.
        root.update(path, e ? { colors: colors.slice() } : { colors: colors.slice(), used: Date.now() })
        if (!e && root.ready) root.enqueue(path)
    }

    function update(path, fields) {
        const next = Object.assign({}, root.images)
        next[path] = Object.assign({ mtime: 0, thumb: "", colors: null, used: 0, picked: false }, next[path] || {}, fields)
        root.images = next
        writeTimer.restart()
    }

    function forget(path) {
        if (!root.images[path]) return
        const next = Object.assign({}, root.images)
        delete next[path]
        root.images = next
        writeTimer.restart()
        pruneTimer.restart()
    }

    // ---------------- index.json ----------------
    FileView {
        id: indexFile

        path: root.dir + "/index.json"
        printErrors: false
        onLoaded: root.readIndex(indexFile.text())
        onLoadFailed: root.readIndex("")
    }

    function readIndex(text) {
        let stored = null
        try {
            stored = JSON.parse(text)
        } catch (e) {
        }
        const images = {}
        const raw = stored && stored.version === 1 && stored.images
        if (raw && typeof raw === "object") {
            for (const path of Object.keys(raw)) {
                const e = raw[path]
                if (!path.startsWith("/") || !e || typeof e !== "object") continue
                images[path] = {
                    mtime: Number(e.mtime) || 0,
                    thumb: typeof e.thumb === "string" ? e.thumb : "",
                    colors: Array.isArray(e.colors) ? e.colors.filter(c => typeof c === "string") : null,
                    used: Number(e.used) || 0,
                    picked: e.picked === true
                }
            }
        }
        root.images = images
        root.ready = true
        // Each looked at again: still there, still the same.
        for (const path of Object.keys(images)) root.enqueue(path)
        root.collect()
    }

    Timer {
        id: writeTimer

        interval: 1000
        onTriggered: {
            mkdir.running = true
        }
    }

    Process {
        id: mkdir

        command: ["mkdir", "-p", root.dir]
        onExited: indexFile.setText(JSON.stringify({ version: 1, images: root.images }, null, 1) + "\n")
    }

    // ---------------- what's been shown ----------------
    // The wallpaper's own record of what each monitor has on screen (see
    // wallpaper/shell.qml).
    FileView {
        id: shownFile

        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/purpura-wallpaper.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.collect()
    }

    // monitor -> { file, mode }
    property var shown: ({})
    // monitor -> when its Dynamic wallpaper turns next (ms since the epoch)
    property var turns: ({})

    // ---------------- what the Style page has ----------------
    FileView {
        id: storeFile

        path: root.home + "/.config/quickshell/wallpapers.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.collect()
    }

    // folder -> the images in it, by name (Logic.chosen()'s: in name order),
    // once looked in.
    property var folders: ({})
    property var folderQueue: []
    // The folders the monitors were on, last time round (collect()).
    property var foldersWanted: ({})

    // Each one's looked in with `find` first, which also says it's there,
    // and then watched (FolderWatch.qml, Qt's FolderListModel) till no
    // monitor's on it - unless Qt's Qt.labs.folderlistmodel isn't there, when
    // `find` looks in them again only as the Style page opens
    // (refreshFolders()).
    // folder -> its FolderWatch
    property var watchers: ({})
    property var watchComponent: null

    function canWatch() {
        if (root.watchComponent === null) {
            root.watchComponent = Qt.createComponent(Qt.resolvedUrl("FolderWatch.qml"))
            if (root.watchComponent.status === Component.Error)
                console.warn("WallpaperCache: wallpaper folders aren't watched, only looked in (" + root.watchComponent.errorString().trim() + ")")
        }
        return root.watchComponent.status === Component.Ready
    }

    function watch(folder) {
        if (root.watchers[folder] || !root.foldersWanted[folder] || !root.canWatch()) return
        // What `find` found is there already: none of it held back as new.
        const seen = {}
        for (const n of root.folders[folder] || []) seen[n] = true
        const w = root.watchComponent.createObject(root, { path: folder, reported: seen })
        if (!w) return
        w.listed.connect(root.gotFolder)
        const next = Object.assign({}, root.watchers)
        next[folder] = w
        root.watchers = next
    }

    // Those no monitor's on now.
    function unwatch(wanted) {
        const gone = Object.keys(root.watchers).filter(folder => !wanted[folder])
        if (gone.length === 0) return
        const next = Object.assign({}, root.watchers)
        for (const folder of gone) {
            next[folder].destroy()
            delete next[folder]
        }
        root.watchers = next
    }

    // What's in `folder` now (its files' names, all of them or the images),
    // from `find` or its FolderWatch.
    function gotFolder(folder, names) {
        const images = Logic.chosen(names, [])
        const old = root.folders[folder]
        if (old !== undefined && old.length === images.length && old.every((n, i) => n === images[i])) return
        const next = Object.assign({}, root.folders)
        next[folder] = images
        root.folders = next
        root.collect()
    }

    function collect() {
        if (!root.ready) return
        let shownState = null
        try {
            shownState = JSON.parse(shownFile.text())
        } catch (e) {
        }
        root.shown = (shownState && shownState.monitors) || {}
        root.turns = (shownState && shownState.turns) || {}
        const now = Date.now()
        for (const name of Object.keys(root.shown)) {
            const s = root.shown[name]
            if (!s || s.mode === "purpura" || typeof s.file !== "string" || !s.file.startsWith("/")) continue
            if (s.file === root.defaultImage) continue
            const e = root.images[s.file]
            // Once a minute at most: shown again, it's the one used last.
            if (!e || now - e.used > 60000) {
                root.update(s.file, { used: now })
                root.enqueue(s.file)
            }
        }

        // Picked on the Style page: each monitor's Static image, and every
        // image in its wallpaper folder - all of them, the carousel's.
        const settings = Logic.parse(storeFile.text())
        const picked = {}
        const wantedFolders = {}
        for (const name of Object.keys(settings.monitors)) {
            const entry = settings.monitors[name]
            if (entry.image !== "") picked[entry.image] = true
            if (entry.folder !== "") wantedFolders[entry.folder] = true
        }
        // One a monitor's just been put on: looked in again, whatever was
        // found there before.
        const folders = Object.assign({}, root.folders)
        let relist = false
        for (const folder of Object.keys(wantedFolders)) {
            if (!root.foldersWanted[folder] && folders[folder] !== undefined) {
                delete folders[folder]
                relist = true
            }
        }
        if (relist) root.folders = folders
        root.foldersWanted = wantedFolders
        root.unwatch(wantedFolders)
        // A folder not looked at yet: its images stay as they are till it is.
        const unlisted = {}
        for (const folder of Object.keys(wantedFolders)) {
            const names = root.folders[folder]
            if (names === undefined) {
                unlisted[folder] = true
                if (root.folderQueue.indexOf(folder) < 0 && !(lister.running && lister.folder === folder))
                    root.folderQueue = root.folderQueue.concat([folder])
                continue
            }
            for (const n of names) picked[Logic.joinPath(folder, n)] = true
        }
        for (const path of Object.keys(picked)) {
            if (path === root.defaultImage) continue
            const e = root.images[path]
            if (!e || !e.picked) {
                root.update(path, { picked: true })
                root.enqueue(path)
            }
        }
        // No longer picked, and never shown: forgotten.
        for (const path of Object.keys(root.images)) {
            const e = root.images[path]
            if (e.picked && !picked[path] && !unlisted[Logic.parentOf(path)]) {
                if (e.used > 0) root.update(path, { picked: false })
                else root.forget(path)
            }
        }
        root.listFolders()
    }

    function listFolders() {
        if (lister.running || root.folderQueue.length === 0) return
        const folder = root.folderQueue[0]
        root.folderQueue = root.folderQueue.slice(1)
        lister.folder = folder
        lister.command = ["find", "-L", folder, "-mindepth", "1", "-maxdepth", "1", "-type", "f", "-printf", "%f\\0"]
        lister.running = true
    }

    Process {
        id: lister

        property string folder: ""

        stdout: StdioCollector {
            id: listed
        }
        onExited: exitCode => {
            const folder = lister.folder
            root.gotFolder(folder, listed.text.split("\0").filter(n => n.length > 0))
            // There: watched from now on.
            if (exitCode === 0) root.watch(folder)
            Qt.callLater(root.listFolders)
        }
    }

    // The Style page, opening: without watching, each folder's looked in
    // again, so it lists what's there now.
    function refreshFolders() {
        if (root.canWatch()) return
        root.folders = ({})
        root.collect()
    }

    // ---------------- thumbnails and colors ----------------
    property var queue: []

    function enqueue(path) {
        if (root.queue.indexOf(path) >= 0 || worker.path === path) return
        root.queue = root.queue.concat([path])
        Qt.callLater(root.work)
    }

    // One at a time: the thumbnail (if it's not made already for this
    // modification time), then matugen's colors (if they're not known for it).
    function work() {
        if (worker.running || root.queue.length === 0) return
        const path = root.queue[0]
        root.queue = root.queue.slice(1)
        const e = root.images[path]
        if (!e) {
            Qt.callLater(root.work)
            return
        }
        worker.path = path
        worker.command = ["nice", "-n", "19", "sh", "-c", root.script, "sh",
            path, root.dir, String(e.mtime || 0), Array.isArray(e.colors) ? "1" : "0",
            root.home + "/.config/purpura/matugen/config.toml"]
        worker.running = true
    }

    // Prints "gone", or "thumb <mtime> <file>" (no file without ImageMagick,
    // or for an image it can't read) and then, when the colors are wanted,
    // "colors" and matugen's lines. One written in the last couple of
    // seconds - a folder's watched, so it's here as it's being copied in -
    // is given a moment to finish first.
    readonly property string script:
        'f=$1 dir=$2 known=$3 have=$4 cfg=$5\n'
        + '[ -f "$f" ] || { echo gone; exit 0; }\n'
        + 'm=$(stat -L -c %Y "$f" 2>/dev/null) || { echo gone; exit 0; }\n'
        + 'if [ $(($(date +%s) - m)) -lt 2 ]; then\n'
        + '  sleep 2\n'
        + '  m=$(stat -L -c %Y "$f" 2>/dev/null) || { echo gone; exit 0; }\n'
        + 'fi\n'
        + 'key=$(printf %s "$f" | sha1sum | cut -c1-20)\n'
        + 't="$dir/$key-$m.jpg"\n'
        + 'if [ ! -s "$t" ] && command -v magick >/dev/null; then\n'
        + '  mkdir -p "$dir" && rm -f "$dir/$key"-*.jpg\n'
        + '  magick "$f[0]" -auto-orient -thumbnail "1280x1280>" -quality 88 "$t" 2>/dev/null || rm -f "$t"\n'
        + 'fi\n'
        + '[ -s "$t" ] || t=""\n'
        + 'echo "thumb $m $t"\n'
        + 'if [ "$have" != 1 ] || { [ "$known" != 0 ] && [ "$known" != "$m" ]; }; then\n'
        + '  command -v matugen >/dev/null || exit 0\n'
        + '  echo colors\n'
        + '  matugen image "$f" --show-source-colors -c "$cfg" 2>/dev/null\n'
        + 'fi\n'

    Process {
        id: worker

        property string path: ""

        stdout: StdioCollector {
            id: workOutput
        }
        onExited: {
            root.worked(worker.path, workOutput.text)
            worker.path = ""
            Qt.callLater(root.work)
            if (root.queue.length === 0) pruneTimer.restart()
        }
    }

    function worked(path, text) {
        const lines = text.split("\n")
        if (lines[0].trim() === "gone") {
            root.forget(path)
            return
        }
        const head = /^thumb (\d+) ?(.*)$/.exec(lines[0])
        if (!head || !root.images[path]) return
        const fields = { mtime: Number(head[1]), thumb: head[2].trim() }
        const at = lines.indexOf("colors")
        if (at >= 0) {
            const colors = []
            for (const line of lines.slice(at + 1)) {
                const hex = String(line).trim().replace(/^#/, "").toLowerCase()
                if (/^[0-9a-f]{6}$/.test(hex) && colors.indexOf("#" + hex) < 0) colors.push("#" + hex)
            }
            fields.colors = colors
        } else if (root.images[path].mtime !== 0 && root.images[path].mtime !== fields.mtime) {
            fields.colors = null
        }
        root.update(path, fields)
    }

    // Thumbnails of images forgotten (or done again) since: deleted, once
    // nothing's being worked on.
    Timer {
        id: pruneTimer

        interval: 5000
        onTriggered: {
            if (worker.running || pruner.running) return
            const kept = Object.keys(root.images).map(p => root.images[p].thumb)
                .filter(t => t !== "").map(t => Logic.baseName(t))
            pruner.command = ["sh", "-c",
                'cd "$1" 2>/dev/null || exit 0; shift; for f in *.jpg; do [ -e "$f" ] || continue; '
                + 'case " $* " in *" $f "*) ;; *) rm -f -- "$f" ;; esac; done',
                "sh", root.dir].concat(kept)
            pruner.running = true
        }
    }

    Process {
        id: pruner
    }
}
