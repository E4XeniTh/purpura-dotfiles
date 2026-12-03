import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../Config.js" as Config
import "../../wallpaper/WallpaperLogic.js" as Logic
import "../common"
import "controls"

// Settings > General > Style > Wallpaper's own file picker, opened in place
// of the button that asked for it: folders to go into, and the images in
// each, shown small. Picking an image (`picking: "image"`) is a click on it;
// picking a folder (`picking: "folder"`) is going into it and Use This
// Folder - its images shown, so you can tell it's the one. Only the image
// files the wallpaper takes are listed, and nothing hidden.
DashCard {
    id: root

    property string picking: "image"
    // Where it opens - the home folder, should that be gone.
    property string startFolder: ""

    signal picked(string path)
    signal canceled()

    readonly property string home: Quickshell.env("HOME")

    // The folder shown, and what's in it: { name, dir } - folders first.
    property string folder: ""
    property var entries: []
    property string error: ""

    readonly property int imageCount: root.entries.filter(e => !e.dir).length
    readonly property int folderCount: root.entries.length - root.imageCount

    readonly property real tileWidth: Config.scaled(128, root.uiScale)
    readonly property real thumbHeight: Config.scaled(72, root.uiScale)
    readonly property real tileHeight: root.thumbHeight + Config.scaled(26, root.uiScale)
    readonly property real gap: Config.scaled(6, root.uiScale)

    implicitHeight: content.implicitHeight + Config.scaled(20, root.uiScale)

    Component.onCompleted: root.open(root.startFolder !== "" ? root.startFolder : root.home, true)

    // ---------------- listing ----------------
    // One look at a time; a folder asked for meanwhile waits for it, and
    // only the last one asked for is looked at.
    property string pendingFolder: ""
    property bool pendingFirst: false

    function open(folder, first) {
        if (lister.running) {
            root.pendingFolder = folder
            root.pendingFirst = !!first
            return
        }
        lister.first = !!first
        lister.folder = folder
        lister.command = ["find", "-L", folder, "-mindepth", "1", "-maxdepth", "1",
                          "(", "-type", "d", "-o", "-type", "f", ")", "-printf", "%Y %f\\0"]
        lister.running = true
    }

    Process {
        id: lister

        property string folder: ""
        property bool first: false

        stdout: StdioCollector {
            id: listed
        }

        onExited: (exitCode) => {
            if (root.pendingFolder !== "") {
                const next = root.pendingFolder
                root.pendingFolder = ""
                root.open(next, root.pendingFirst)
                return
            }
            root.show(lister.folder, exitCode, listed.text, lister.first)
        }
    }

    function show(folder, exitCode, text, first) {
        const dirs = [], images = []
        for (const item of text.split("\0")) {
            if (item.length < 3) continue
            const type = item.charAt(0), name = item.slice(2)
            if (name.charAt(0) === ".") continue
            if (type === "d") dirs.push(name)
            else if (type === "f" && Logic.isImage(name)) images.push(name)
        }
        // Nothing at all, and find complained: the folder's gone, or can't be
        // read.
        const failed = exitCode !== 0 && dirs.length === 0 && images.length === 0
        if (failed && first && folder !== root.home) {
            root.open(root.home, false)
            return
        }
        root.folder = folder
        root.error = failed ? "Can't open " + Logic.tildePath(folder, root.home) + "." : ""
        root.entries = Logic.sortNames(dirs).map(n => ({ name: n, dir: true }))
            .concat(Logic.sortNames(images).map(n => ({ name: n, dir: false })))
        grid.contentY = 0
    }

    // ---------------- the view ----------------
    ColumnLayout {
        id: content

        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: Config.scaled(10, root.uiScale)
        }
        spacing: Config.scaled(8, root.uiScale)

        RowLayout {
            Layout.fillWidth: true
            spacing: Config.scaled(6, root.uiScale)

            ActionButton {
                uiScale: root.uiScale
                text: "Up"
                enabled: root.folder !== "/" && root.folder !== ""
                onClicked: root.open(Logic.parentOf(root.folder), false)
            }

            ActionButton {
                uiScale: root.uiScale
                text: "Home"
                onClicked: root.open(root.home, false)
            }

            ActionButton {
                uiScale: root.uiScale
                text: "Pictures"
                onClicked: root.open(Logic.joinPath(root.home, "Pictures"), false)
            }

            ActionButton {
                uiScale: root.uiScale
                text: "Wallpapers"
                onClicked: root.open(Logic.joinPath(root.home, ".config/hypr/wallpapers"), false)
            }

            Text {
                Layout.fillWidth: true
                Layout.leftMargin: Config.scaled(6, root.uiScale)
                text: Logic.tildePath(root.folder, root.home)
                elide: Text.ElideMiddle
                color: Theme.fgcolor
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
                font.bold: true
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: root.tileHeight * 2.5 + root.gap * 2

            GridView {
                id: grid

                anchors {
                    fill: parent
                    rightMargin: Config.scaled(16, root.uiScale)
                }
                clip: true
                cellWidth: root.tileWidth + root.gap
                cellHeight: root.tileHeight + root.gap
                boundsBehavior: Flickable.StopAtBounds
                model: root.entries

                delegate: Item {
                    id: tile

                    required property var modelData
                    readonly property string path: Logic.joinPath(root.folder, tile.modelData.name)
                    // Images only look on while a folder's being picked.
                    readonly property bool clickable: tile.modelData.dir || root.picking === "image"

                    width: root.tileWidth
                    height: root.tileHeight

                    Rectangle {
                        anchors.fill: parent
                        color: tileMouse.containsMouse && tile.clickable ? Theme.fgcolorhover : "transparent"
                        border.width: Config.scaled(2, root.uiScale)
                        border.color: tileMouse.containsMouse && tile.clickable ? Theme.fgcolor : "transparent"
                    }

                    Item {
                        id: thumb

                        anchors {
                            top: parent.top
                            left: parent.left
                            right: parent.right
                            margins: Config.scaled(4, root.uiScale)
                        }
                        height: root.thumbHeight - Config.scaled(4, root.uiScale)
                        opacity: tile.clickable ? 1 : 0.55

                        AppIcon {
                            anchors.centerIn: parent
                            visible: tile.modelData.dir
                            implicitSize: Config.scaled(44, root.uiScale)
                            icon: tile.modelData.dir ? Quickshell.iconPath("folder", "inode-directory") : ""
                        }

                        Image {
                            anchors.fill: parent
                            visible: !tile.modelData.dir
                            source: tile.modelData.dir ? "" : Logic.fileUrl(tile.path)
                            asynchronous: true
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(Math.round(width * 2), Math.round(height * 2))
                            smooth: true
                        }
                    }

                    Text {
                        anchors {
                            left: parent.left
                            right: parent.right
                            bottom: parent.bottom
                            margins: Config.scaled(4, root.uiScale)
                        }
                        text: tile.modelData.name
                        elide: Text.ElideMiddle
                        horizontalAlignment: Text.AlignHCenter
                        color: tile.clickable ? Theme.fgcolor : Theme.fgcolorhint
                        font.family: Config.fontfamily
                        font.pixelSize: Config.scaled(11, root.uiScale)
                    }

                    MouseArea {
                        id: tileMouse

                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: tile.clickable
                        cursorShape: tile.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (tile.modelData.dir) root.open(tile.path, false)
                            else root.picked(tile.path)
                        }
                    }
                }
            }

            ScrollStrip {
                flickable: grid
                uiScale: root.uiScale
                anchors {
                    right: parent.right
                    top: parent.top
                    bottom: parent.bottom
                }
            }

            Text {
                anchors.centerIn: parent
                visible: root.entries.length === 0
                text: root.error !== "" ? root.error
                    : root.folder === "" ? "Looking..."
                    : "No folders or images here."
                color: root.error !== "" ? Config.fgcolorred : Theme.fgcolorhint
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Config.scaled(8, root.uiScale)

            Text {
                Layout.fillWidth: true
                text: root.picking === "folder"
                    ? (root.imageCount === 1 ? "1 image here." : root.imageCount + " images here.")
                        + (root.imageCount === 0 ? " Go into the folder whose images you want." : "")
                    : "Click an image to use it."
                wrapMode: Text.WordWrap
                color: Theme.fgcolorhint
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(12, root.uiScale)
            }

            ActionButton {
                visible: root.picking === "folder"
                uiScale: root.uiScale
                text: "Use This Folder"
                lit: true
                enabled: root.imageCount > 0
                onClicked: root.picked(root.folder)
            }

            ActionButton {
                uiScale: root.uiScale
                text: "Cancel"
                onClicked: root.canceled()
            }
        }
    }
}
