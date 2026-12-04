import QtQuick
import Qt.labs.folderlistmodel
import "../../wallpaper/WallpaperLogic.js" as Logic

// One folder's images, by name, kept up to date: Qt's FolderListModel reads
// the folder in a thread of its own and has the kernel (inotify) tell it of
// every change, so an image added to it, removed or renamed is told of
// (listed) as it happens, rather than when the folder's next looked in.
// WallpaperCache.qml has one for each monitor's wallpaper folder, once
// `find` has found it there.
FolderListModel {
    id: watch

    // The folder, as a path.
    property string path: ""

    // Once it's been read, and after every change since: the images' names
    // (Logic.NAME_FILTERS's, in no particular order).
    signal listed(string folder, var names)

    folder: watch.path !== "" ? Logic.fileUrl(watch.path) : ""
    nameFilters: Logic.NAME_FILTERS
    caseSensitive: false
    showDirs: false
    sortField: FolderListModel.Unsorted

    // Changes one after another (a folder's worth copied in) are told of
    // once, a moment after the last.
    property Timer settle: Timer {
        interval: 30
        onTriggered: watch.report()
    }

    onStatusChanged: watch.settle.restart()
    onCountChanged: watch.settle.restart()
    onDataChanged: watch.settle.restart()
    onModelReset: watch.settle.restart()

    // A new one written in the last second - being copied in, maybe - is
    // held back till it's a second old, so a half-copied image is never
    // drawn (or made the wallpaper). One moved or downloaded in keeps the
    // time it was written, and is told of at once.
    readonly property int freshMs: 1000
    property var reported: ({})
    property Timer recheck: Timer {
        onTriggered: watch.report()
    }

    function report() {
        // Still reading it: told of once it's done.
        if (watch.status !== FolderListModel.Ready) return
        const now = Date.now()
        const names = []
        let wait = 0
        for (let i = 0; i < watch.count; i++) {
            // A folder that wasn't there as it was made has it read the
            // shell's working folder instead: not told of.
            if (Logic.parentOf(String(watch.get(i, "filePath"))) !== watch.path) return
            const name = String(watch.get(i, "fileName"))
            const modified = watch.get(i, "fileModified")
            const age = modified ? now - modified.getTime() : NaN
            if (!watch.reported[name] && age >= 0 && age < watch.freshMs) {
                wait = Math.max(wait, watch.freshMs - age)
                continue
            }
            names.push(name)
        }
        const reported = {}
        for (const name of names) reported[name] = true
        watch.reported = reported
        watch.listed(watch.path, names)
        if (wait > 0) {
            watch.recheck.interval = Math.ceil(wait) + 20
            watch.recheck.restart()
        }
    }
}
