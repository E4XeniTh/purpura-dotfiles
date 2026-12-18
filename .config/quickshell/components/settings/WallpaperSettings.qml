import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../Config.js" as Config
import "../../wallpaper/WallpaperLogic.js" as Logic
import "../common"
import "controls"

// Settings > General > Style > Wallpaper: what each monitor shows, kept in
// wallpapers.json. The wallpaper (~/.config/quickshell/wallpaper, a
// Quickshell instance of its own) watches that, and fades over to each
// change as it's saved.
//
// Purpura is the default: the wallpaper purpura comes with, drawn in the
// accent color above - put back on it, the accent's the first preset
// (purpuraPicked); off it, Follow wallpaper color's turned on. Static and
// Dynamic are your own, from one wallpaper folder (a path typed in,
// PathField.qml) whose images show under it with either: Static shows the
// one clicked; Dynamic takes turns with them, each ticked to be one of them
// or not. The wallpaper carousel (META + the key next to X) goes through the same folder's
// images. Each monitor keeps its own, and keeps everything it was set to:
// going back to Dynamic finds the images picked from the folder as they
// were left. Static or Dynamic picked without a folder that has images in
// it (none typed in, gone, empty) waits, its button dashed, Purpura still
// lit and still showing, till there's one.
ColumnLayout {
    id: root

    property real uiScale: 1.0
    property bool active: false

    // A monitor's just been put back on Purpura, from Static or Dynamic: the
    // Style page makes the accent its first preset (StyleSettings.qml).
    signal purpuraPicked()

    spacing: Config.scaled(10, root.uiScale)

    readonly property string home: Quickshell.env("HOME")
    // The Style page's (StyleSettings.qml), so every box on it lines up.
    readonly property real labelWidth: Config.scaled(120, root.uiScale)

    onActiveChanged: {
        if (!root.active) return
        storeFile.reload()
        WallpaperCache.refreshFolders()
    }

    // ---------------- wallpapers.json ----------------
    FileView {
        id: storeFile

        path: root.home + "/.config/quickshell/wallpapers.json"
        blockLoading: true
        watchChanges: true
        // No file yet is every monitor on the Purpura wallpaper.
        printErrors: false
        onFileChanged: reload()
    }

    readonly property var stored: Logic.parse(storeFile.text())
    // What a change just saved, until the file reads back: the write happens
    // in the background, and the change should show at once.
    property var written: null
    onStoredChanged: root.written = null
    readonly property var wallpapers: root.written !== null ? root.written : root.stored

    function save(next) {
        root.written = next
        storeFile.setText(Logic.stringify(next))
    }

    function change(fields) {
        if (root.monitor === "") return
        root.save(Logic.withEntry(root.wallpapers, root.monitor, fields))
    }

    // ---------------- the monitor ----------------
    // Display's names for them (middle-click a card there), by port.
    AliasStore {
        id: monitorNames
        file: "monitoraliases.json"
    }

    readonly property var monitorList: Quickshell.screens.map(s => s.name)
    property string pickedMonitor: ""
    readonly property string monitor: root.monitorList.indexOf(root.pickedMonitor) >= 0
        ? root.pickedMonitor
        : (root.monitorList.length > 0 ? root.monitorList[0] : "")
    readonly property var monitorScreen: Quickshell.screens.find(s => s.name === root.monitor) || null
    readonly property real aspect: root.monitorScreen && root.monitorScreen.width > 0
        ? root.monitorScreen.height / root.monitorScreen.width : 9 / 16

    readonly property var entry: Logic.entryFor(root.wallpapers, root.monitor)
    onMonitorChanged: {
        folderField.reset()
        root.waited = false
    }

    // Static and Dynamic need a folder with images in it: picked without one
    // (none set, gone, or empty), the wallpaper stays Purpura's - the button
    // picked dashed, Purpura's lit - till there's one. Not looked in yet,
    // it's taken to be fine.
    readonly property var modeFolderImages: root.entry.folder !== "" ? WallpaperCache.folders[root.entry.folder] : []
    readonly property bool folderUsable: root.modeFolderImages === undefined || root.modeFolderImages.length > 0
    readonly property string inEffect: root.entry.mode !== "purpura" && !root.folderUsable ? "purpura" : root.entry.mode

    // A folder with images in it, at last: off Purpura for real, the accent
    // following the wallpaper again.
    onInEffectChanged: {
        if (root.waited && root.inEffect !== "purpura" && Matugen.available) Matugen.setFollowWallpaper(true)
        root.waited = false
    }
    property bool waited: false

    function pickMode(mode) {
        const was = root.inEffect
        root.change({ mode: mode })
        if (mode === "purpura" && was !== "purpura") root.purpuraPicked()
        // Off Purpura, the accent follows the wallpaper again, as with the
        // wallpaper carousel - once it's really off it.
        if (mode !== "purpura" && was === "purpura") {
            if (root.inEffect !== "purpura") {
                if (Matugen.available) Matugen.setFollowWallpaper(true)
            } else {
                root.waited = true
            }
        }
        if (mode === "purpura") root.waited = false
        // No folder yet: straight to typing it in.
        if (mode !== "purpura" && root.entry.folder === "") Qt.callLater(() => folderField.focusInput())
    }

    // ---------------- the wallpaper folder ----------------
    // Static's and Dynamic's. The images in it, by name, as WallpaperCache
    // has them: it watches the folder, so an image added to it, removed or
    // renamed shows here at once.
    readonly property string shownFolder: root.entry.mode !== "purpura" ? root.entry.folder : ""
    readonly property var listedImages: root.shownFolder !== "" ? WallpaperCache.folders[root.shownFolder] : undefined
    readonly property var folderImages: root.listedImages !== undefined ? root.listedImages : []
    // The folder they're of, once it's been looked in.
    readonly property string listedFolder: root.listedImages !== undefined ? root.shownFolder : ""
    readonly property var pickedImages: root.folderImages.filter(n => root.entry.excluded.indexOf(n) < 0)

    // The grid's, changed a row at a time (Logic.syncModel()): an image
    // added or removed leaves the other tiles, and where it's scrolled to,
    // be.
    ListModel {
        id: imageModel
    }

    function syncImages() {
        Logic.syncModel(imageModel, root.folderImages.map(n => ({ name: n })), "name")
    }

    onFolderImagesChanged: root.syncImages()
    Component.onCompleted: root.syncImages()
    // Another folder's, from the top.
    onShownFolderChanged: imageGrid.positionViewAtBeginning()

    // Left out, or put back - the last one picked always stays.
    function toggleImage(name) {
        const excluded = root.entry.excluded
        if (excluded.indexOf(name) >= 0) {
            root.change({ excluded: excluded.filter(n => n !== name) })
        } else if (root.pickedImages.length > 1) {
            root.change({ excluded: excluded.concat([name]) })
        }
    }

    // ---------------- Wallpaper ----------------
    SectionHeader {
        Layout.topMargin: Config.scaled(14, root.uiScale)
        uiScale: root.uiScale
        text: "Wallpaper"
    }

    // Which monitor: only with more than one.
    RowLayout {
        Layout.fillWidth: true
        visible: root.monitorList.length > 1
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Monitor:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        Repeater {
            model: Quickshell.screens

            ActionButton {
                required property var modelData

                uiScale: root.uiScale
                text: monitorNames.name(modelData.name, modelData.name)
                lit: modelData.name === root.monitor
                onClicked: root.pickedMonitor = modelData.name
            }
        }

        Item { Layout.fillWidth: true }
    }

    // The three kinds: purpura's own first, as the default, then - a gap
    // apart - yours.
    RowLayout {
        Layout.fillWidth: true
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Shows:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        ActionButton {
            uiScale: root.uiScale
            text: "Purpura"
            lit: root.inEffect === "purpura"
            onClicked: root.pickMode("purpura")
        }

        Text {
            Layout.leftMargin: Config.scaled(18, root.uiScale)
            text: "Custom:"
            color: Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(12, root.uiScale)
        }

        ActionButton {
            uiScale: root.uiScale
            text: "Static"
            lit: root.inEffect === "static"
            pending: root.entry.mode === "static" && root.inEffect !== "static"
            onClicked: root.pickMode("static")
        }

        ActionButton {
            uiScale: root.uiScale
            text: "Dynamic"
            lit: root.inEffect === "dynamic"
            pending: root.entry.mode === "dynamic" && root.inEffect !== "dynamic"
            onClicked: root.pickMode("dynamic")
        }

        Item { Layout.fillWidth: true }
    }

    // ---------------- Static: how it looks ----------------
    Rectangle {
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        Layout.preferredWidth: Config.scaled(320, root.uiScale)
        Layout.preferredHeight: Math.round(Config.scaled(320, root.uiScale) * root.aspect)
        visible: root.entry.mode === "static"
        color: "black"
        border.width: Config.scaled(2, root.uiScale)
        border.color: Theme.fgcolor

        Image {
            id: staticPreview

            anchors {
                fill: parent
                margins: parent.border.width
            }
            source: root.entry.mode === "static" ? Logic.fileUrl(root.entry.image) : ""
            asynchronous: true
            fillMode: root.entry.fit === "fit" ? Image.PreserveAspectFit
                : root.entry.fit === "stretch" ? Image.Stretch
                : Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.round(width * 2), Math.round(height * 2))
            smooth: true
        }

        Text {
            anchors.centerIn: parent
            width: parent.width - Config.scaled(24, root.uiScale)
            visible: root.entry.image === "" || staticPreview.status === Image.Error
            text: root.entry.image === ""
                ? (root.entry.folder === "" ? "No image yet: type in the folder it's in below, then click it."
                    : "No image yet: click one of the folder's below.")
                : "This image can't be opened."
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            color: Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(12, root.uiScale)
        }
    }

    // ---------------- Static / Dynamic: the folder ----------------
    RowLayout {
        Layout.fillWidth: true
        visible: root.entry.mode !== "purpura"
        spacing: Config.scaled(8, root.uiScale)

        // Level with the box, when what's wrong with the path shows under it.
        Text {
            Layout.preferredWidth: root.labelWidth
            Layout.preferredHeight: Config.scaled(32, root.uiScale)
            Layout.alignment: Qt.AlignTop
            verticalAlignment: Text.AlignVCenter
            text: "Folder:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        PathField {
            id: folderField

            Layout.fillWidth: true
            uiScale: root.uiScale
            value: root.entry.folder
            placeholder: "~/Pictures/Wallpapers"
            kind: "folder"
            wrongKindText: "That's one image: type the folder it's in, then click it below."
            onPicked: (path) => root.change({ folder: path, excluded: [] })
        }
    }

    // The folder's images. Static: click one to show it. Dynamic: click one
    // to leave it out of the turns, or put it back.
    ColumnLayout {
        id: folderList

        readonly property bool isStatic: root.entry.mode === "static"

        Layout.fillWidth: true
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        visible: root.entry.mode !== "purpura" && root.entry.folder !== ""
        spacing: Config.scaled(6, root.uiScale)

        readonly property real tileWidth: Config.scaled(112, root.uiScale)
        readonly property real tileHeight: Math.round(Config.scaled(112, root.uiScale) * 9 / 16)
        readonly property real gap: Config.scaled(6, root.uiScale)

        RowLayout {
            Layout.fillWidth: true
            spacing: Config.scaled(8, root.uiScale)

            Text {
                Layout.fillWidth: true
                text: root.listedFolder !== root.entry.folder ? "Looking in the folder..."
                    : root.folderImages.length === 0 ? "There are no images in this folder."
                    : folderList.isStatic
                        ? (root.folderImages.length === 1 ? "1 image" : root.folderImages.length + " images")
                            + ": click one to show it."
                    : root.pickedImages.length + " of " + root.folderImages.length + " images picked."
                wrapMode: Text.WordWrap
                color: Theme.fgcolorhint
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(12, root.uiScale)
            }

            ActionButton {
                uiScale: root.uiScale
                text: "Pick All"
                visible: !folderList.isStatic
                enabled: root.pickedImages.length < root.folderImages.length
                onClicked: root.change({ excluded: [] })
            }
        }

        Item {
            id: gridBox

            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(3, Math.ceil(root.folderImages.length / Math.max(1, Math.floor(imageGrid.width / imageGrid.cellWidth))))
                * imageGrid.cellHeight
            visible: root.folderImages.length > 0

            GridView {
                id: imageGrid

                anchors {
                    fill: parent
                    rightMargin: Config.scaled(16, root.uiScale)
                }
                clip: true
                cellWidth: folderList.tileWidth + folderList.gap
                cellHeight: folderList.tileHeight + folderList.gap
                boundsBehavior: Flickable.StopAtBounds
                model: imageModel

                delegate: Item {
                    id: tile

                    required property string name
                    readonly property string path: Logic.joinPath(root.entry.folder, tile.name)
                    // Static: the one shown. Dynamic: one of those taking turns.
                    readonly property bool picked: folderList.isStatic ? root.entry.image === tile.path
                        : root.entry.excluded.indexOf(tile.name) < 0

                    width: folderList.tileWidth
                    height: folderList.tileHeight

                    Image {
                        anchors {
                            fill: parent
                            margins: Config.scaled(3, root.uiScale)
                        }
                        source: Logic.fileUrl(tile.path)
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(Math.round(width * 2), Math.round(height * 2))
                        smooth: true
                        // Dynamic's left out, dimmed.
                        opacity: tile.picked || folderList.isStatic ? 1 : 0.3
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: Config.scaled(2, root.uiScale)
                        border.color: tile.picked ? Theme.fgcolorlight
                            : tileMouse.containsMouse ? Theme.fgcolor : Theme.fgcolordark
                    }

                    // Dynamic's: every one has its box, ticked while it's
                    // picked.
                    CheckSquare {
                        visible: !folderList.isStatic
                        anchors {
                            top: parent.top
                            right: parent.right
                            margins: Config.scaled(6, root.uiScale)
                        }
                        width: Config.scaled(16, root.uiScale)
                        height: width
                        uiScale: root.uiScale
                        checked: tile.picked
                        hovered: tileMouse.containsMouse
                        tint: tile.picked ? Theme.fgcolorlight : Theme.fgcolor
                    }

                    MouseArea {
                        id: tileMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (folderList.isStatic) root.change({ image: tile.path })
                            else root.toggleImage(tile.name)
                        }
                    }
                }
            }

            ScrollStrip {
                flickable: imageGrid
                uiScale: root.uiScale
                anchors {
                    right: parent.right
                    top: parent.top
                    bottom: parent.bottom
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.entry.mode === "dynamic"
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Next every:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        NumberBox {
            uiScale: root.uiScale
            value: Logic.splitInterval(root.entry.interval).count
            onCommitted: (value) => root.change({
                interval: Logic.joinInterval(value, Logic.splitInterval(root.entry.interval).unit)
            })
        }

        DropdownBox {
            Layout.preferredWidth: Config.scaled(110, root.uiScale)
            uiScale: root.uiScale
            options: Logic.UNITS.map(u => u.label)
            currentIndex: Logic.splitInterval(root.entry.interval).unit
            onActivated: (index) => root.change({
                interval: Logic.joinInterval(Logic.splitInterval(root.entry.interval).count, index)
            })
        }

        CheckRow {
            Layout.leftMargin: Config.scaled(16, root.uiScale)
            uiScale: root.uiScale
            text: "Shuffle"
            checked: root.entry.shuffle
            onToggled: root.change({ shuffle: !root.entry.shuffle })
        }
    }

    // ---------------- Static / Dynamic: fit ----------------
    RowLayout {
        Layout.fillWidth: true
        visible: root.entry.mode !== "purpura"
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Fit:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        DropdownBox {
            Layout.preferredWidth: Config.scaled(160, root.uiScale)
            uiScale: root.uiScale
            options: Logic.FITS.map(f => f.label)
            currentIndex: Logic.indexIn(Logic.FITS, root.entry.fit)
            onActivated: (index) => root.change({ fit: Logic.FITS[index].value })
        }

        Item { Layout.fillWidth: true }
    }

    // ---------------- every monitor ----------------
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Config.scaled(4, root.uiScale)
        visible: root.monitorList.length > 1
        spacing: Config.scaled(8, root.uiScale)

        ActionButton {
            uiScale: root.uiScale
            text: "Use on Every Monitor"
            onClicked: root.save(Logic.everywhere(root.wallpapers, root.monitorList, root.entry))
        }
    }
}
