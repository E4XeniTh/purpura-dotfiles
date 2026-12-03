import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../Config.js" as Config
import "../../wallpaper"
import "../../wallpaper/WallpaperLogic.js" as Logic
import "../common"
import "controls"

// Settings > General > Style > Wallpaper: what each monitor shows, kept in
// wallpapers.json. The wallpaper (~/.config/quickshell/wallpaper, a
// Quickshell instance of its own) watches that, and fades over to each
// change as it's saved.
//
// Purpura is the default: the wallpaper purpura comes with, drawn in the
// accent color above. Static and Dynamic are your own: one image, or the
// images of a folder taking turns - picked through WallpaperBrowser.qml,
// which opens in place. Each monitor keeps its own, and keeps everything it
// was set to: going back to Dynamic finds the folder, and the images picked
// from it, as they were left.
ColumnLayout {
    id: root

    property real uiScale: 1.0
    property bool active: false

    spacing: Config.scaled(10, root.uiScale)

    readonly property string home: Quickshell.env("HOME")
    readonly property string defaultImage: root.home + "/.config/hypr/wallpapers/default.png"
    readonly property real labelWidth: Config.scaled(96, root.uiScale)

    onActiveChanged: {
        if (!root.active) return
        storeFile.reload()
        root.listImages()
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
    onMonitorChanged: root.browsing = ""

    // ---------------- picking files ----------------
    // "image" or "folder" while WallpaperBrowser's open for one.
    property string browsing: ""

    function browseStart() {
        const e = root.entry
        if (root.browsing === "folder" && e.folder !== "") return e.folder
        if (root.browsing === "image" && e.image !== "") return Logic.parentOf(e.image)
        if (e.folder !== "") return e.folder
        return Logic.joinPath(root.home, "Pictures")
    }

    function pickMode(mode) {
        root.browsing = ""
        root.change({ mode: mode })
        // Nothing to show yet: straight to picking it.
        if (mode === "static" && root.entry.image === "") root.browsing = "image"
        if (mode === "dynamic" && root.entry.folder === "") root.browsing = "folder"
    }

    // ---------------- Dynamic's folder ----------------
    // The image files in it, by name - looked at again whenever it changes,
    // and as this page opens.
    property var folderImages: []
    property string listedFolder: ""
    property bool relistPending: false
    readonly property var pickedImages: root.folderImages.filter(n => root.entry.excluded.indexOf(n) < 0)

    readonly property string dynamicFolder: root.entry.mode === "dynamic" ? root.entry.folder : ""
    onDynamicFolderChanged: root.listImages()
    Component.onCompleted: root.listImages()

    function listImages() {
        const folder = root.dynamicFolder
        if (folder === "") {
            root.folderImages = []
            root.listedFolder = ""
            return
        }
        if (imageLister.running) {
            root.relistPending = true
            return
        }
        imageLister.folder = folder
        imageLister.command = ["find", "-L", folder, "-mindepth", "1", "-maxdepth", "1", "-type", "f", "-printf", "%f\\0"]
        imageLister.running = true
    }

    Process {
        id: imageLister

        property string folder: ""

        stdout: StdioCollector {
            id: imageNames
        }

        onExited: {
            if (root.relistPending) {
                root.relistPending = false
                root.listImages()
                return
            }
            if (imageLister.folder !== root.dynamicFolder) return
            root.folderImages = Logic.chosen(imageNames.text.split("\0").filter(n => n.length > 0), [])
            root.listedFolder = imageLister.folder
        }
    }

    // Left out, or put back - the last one picked always stays.
    function toggleImage(name) {
        const excluded = root.entry.excluded
        if (excluded.indexOf(name) >= 0) {
            root.change({ excluded: excluded.filter(n => n !== name) })
        } else if (root.pickedImages.length > 1) {
            root.change({ excluded: excluded.concat([name]) })
        }
    }

    // recolor.frag built, for the Purpura preview (HueSaturation stands in
    // until it is - see Recolored.qml).
    FileView {
        id: shaderFile

        path: Quickshell.shellPath("wallpaper/recolor.frag.qsb")
        printErrors: false
    }

    readonly property string shader: shaderFile.loaded ? Logic.fileUrl(shaderFile.path) : ""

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

    // The three kinds: purpura's own first, as the default, then yours.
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
            lit: root.entry.mode === "purpura"
            onClicked: root.pickMode("purpura")
        }

        Tag {
            uiScale: root.uiScale
            label: "Default"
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
            lit: root.entry.mode === "static"
            onClicked: root.pickMode("static")
        }

        ActionButton {
            uiScale: root.uiScale
            text: "Dynamic"
            lit: root.entry.mode === "dynamic"
            onClicked: root.pickMode("dynamic")
        }

        Item { Layout.fillWidth: true }
    }

    SettingHint {
        Layout.topMargin: -Config.scaled(4, root.uiScale)
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        uiScale: root.uiScale
        indented: false
        text: root.entry.mode === "static" ? "One image of your own."
            : root.entry.mode === "dynamic" ? "Images of your own from a folder, taking turns."
            : "The wallpaper purpura comes with, drawn in the accent color above - it changes along with it."
    }

    // ---------------- Purpura / Static: how it looks ----------------
    Rectangle {
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        Layout.preferredWidth: Config.scaled(320, root.uiScale)
        Layout.preferredHeight: Math.round(Config.scaled(320, root.uiScale) * root.aspect)
        visible: root.entry.mode !== "dynamic"
        color: "black"
        border.width: Config.scaled(2, root.uiScale)
        border.color: Theme.fgcolor

        Recolored {
            anchors {
                fill: parent
                margins: parent.border.width
            }
            visible: root.entry.mode === "purpura"
            source: root.entry.mode === "purpura" ? Logic.fileUrl(root.defaultImage) : ""
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.round(width * 2), Math.round(height * 2))
            smooth: true
            accent: Theme.hexOf(Theme.primary)
            shader: root.shader
        }

        Image {
            id: staticPreview

            anchors {
                fill: parent
                margins: parent.border.width
            }
            visible: root.entry.mode === "static"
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
            visible: root.entry.mode === "static" && (root.entry.image === "" || staticPreview.status === Image.Error)
            text: root.entry.image === ""
                ? "No image picked yet - the Purpura wallpaper shows until one is."
                : "This image can't be opened - the Purpura wallpaper shows in its place."
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            color: Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(12, root.uiScale)
        }
    }

    // ---------------- Static ----------------
    RowLayout {
        Layout.fillWidth: true
        visible: root.entry.mode === "static"
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Image:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        Text {
            Layout.maximumWidth: Config.scaled(300, root.uiScale)
            text: root.entry.image !== "" ? Logic.tildePath(root.entry.image, root.home) : "None yet"
            elide: Text.ElideMiddle
            color: root.entry.image !== "" ? Theme.fgcolor : Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
        }

        ActionButton {
            uiScale: root.uiScale
            text: "Choose Image..."
            lit: root.browsing === "image"
            onClicked: root.browsing = root.browsing === "image" ? "" : "image"
        }

        Item { Layout.fillWidth: true }
    }

    // ---------------- Dynamic ----------------
    RowLayout {
        Layout.fillWidth: true
        visible: root.entry.mode === "dynamic"
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Folder:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        Text {
            Layout.maximumWidth: Config.scaled(300, root.uiScale)
            text: root.entry.folder !== "" ? Logic.tildePath(root.entry.folder, root.home) : "None yet"
            elide: Text.ElideMiddle
            color: root.entry.folder !== "" ? Theme.fgcolor : Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
        }

        ActionButton {
            uiScale: root.uiScale
            text: "Choose Folder..."
            lit: root.browsing === "folder"
            onClicked: root.browsing = root.browsing === "folder" ? "" : "folder"
        }

        Item { Layout.fillWidth: true }
    }

    // The browser, in place, for whichever button opened it.
    Loader {
        Layout.fillWidth: true
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        Layout.preferredHeight: item ? item.implicitHeight : 0
        active: root.browsing !== ""
        visible: active

        sourceComponent: WallpaperBrowser {
            uiScale: root.uiScale
            picking: root.browsing
            startFolder: root.browseStart()
            onCanceled: root.browsing = ""
            onPicked: (path) => {
                if (root.browsing === "image") root.change({ mode: "static", image: path })
                else root.change({ mode: "dynamic", folder: path, excluded: [] })
                root.browsing = ""
            }
        }
    }

    // The folder's images: click one to leave it out, or put it back.
    ColumnLayout {
        id: dynamicImages

        Layout.fillWidth: true
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        visible: root.entry.mode === "dynamic" && root.entry.folder !== "" && root.browsing === ""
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
                    : root.folderImages.length === 0 ? "There are no images in this folder - the Purpura wallpaper shows until there are."
                    : root.pickedImages.length + " of " + root.folderImages.length + " images picked. Click one to leave it out, or put it back."
                wrapMode: Text.WordWrap
                color: Theme.fgcolorhint
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(12, root.uiScale)
            }

            ActionButton {
                uiScale: root.uiScale
                text: "Pick All"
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
                cellWidth: dynamicImages.tileWidth + dynamicImages.gap
                cellHeight: dynamicImages.tileHeight + dynamicImages.gap
                boundsBehavior: Flickable.StopAtBounds
                model: root.folderImages

                delegate: Item {
                    id: tile

                    required property var modelData
                    readonly property bool picked: root.entry.excluded.indexOf(tile.modelData) < 0

                    width: dynamicImages.tileWidth
                    height: dynamicImages.tileHeight

                    Image {
                        anchors {
                            fill: parent
                            margins: Config.scaled(3, root.uiScale)
                        }
                        source: Logic.fileUrl(Logic.joinPath(root.entry.folder, tile.modelData))
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(Math.round(width * 2), Math.round(height * 2))
                        smooth: true
                        opacity: tile.picked ? 1 : 0.3
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: Config.scaled(2, root.uiScale)
                        border.color: tile.picked ? Theme.fgcolorlight
                            : tileMouse.containsMouse ? Theme.fgcolor : Theme.fgcolordark
                    }

                    // A tick on the ones picked.
                    Rectangle {
                        anchors {
                            top: parent.top
                            right: parent.right
                            margins: Config.scaled(6, root.uiScale)
                        }
                        visible: tile.picked
                        width: Config.scaled(16, root.uiScale)
                        height: width
                        color: Config.fillcolor
                        border.width: Config.scaled(2, root.uiScale)
                        border.color: Theme.fgcolorlight

                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.round(parent.width / 2)
                            height: width
                            color: Theme.fgcolorlight
                        }
                    }

                    MouseArea {
                        id: tileMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.toggleImage(tile.modelData)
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

    SettingHint {
        Layout.topMargin: -Config.scaled(6, root.uiScale)
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        visible: root.entry.mode === "dynamic"
        uiScale: root.uiScale
        indented: false
        text: "From " + Logic.MIN_INTERVAL + " seconds to a day. Shuffled, every image comes round once before any comes again; images added to the folder join in."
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

    SettingHint {
        Layout.topMargin: -Config.scaled(6, root.uiScale)
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        visible: root.entry.mode !== "purpura"
        uiScale: root.uiScale
        indented: false
        text: "Fill the screen crops what doesn't fit; Show all of it leaves black bars instead; Stretch to fit squeezes it."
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

        SettingHint {
            uiScale: root.uiScale
            indented: false
            text: "Gives every monitor - and any plugged in later - what " + monitorNames.name(root.monitor, root.monitor) + " shows."
        }
    }
}
