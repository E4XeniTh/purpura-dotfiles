import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../Config.js" as Config
import "../common"
import "controls"

// Settings > General > Style > Avatar: the image the lock screen, the
// dashboard and rofi show (Avatar.qml) - ~/.face, unless another is typed
// in - and how it follows the accent (AvatarImage.qml).
ColumnLayout {
    id: root

    property real uiScale: 1.0

    spacing: Config.scaled(10, root.uiScale)

    // The Style page's (StyleSettings.qml), so every box on it lines up.
    readonly property real labelWidth: Config.scaled(120, root.uiScale)

    SectionHeader {
        Layout.topMargin: Config.scaled(14, root.uiScale)
        uiScale: root.uiScale
        text: "Avatar"
    }

    // As the lock screen draws it.
    Rectangle {
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        Layout.preferredWidth: Config.scaled(96, root.uiScale)
        Layout.preferredHeight: Config.scaled(96, root.uiScale)
        color: "black"
        border.width: Config.scaled(2, root.uiScale)
        border.color: Theme.fgcolor

        AvatarImage {
            id: preview

            anchors {
                fill: parent
                margins: parent.border.width
            }
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.round(width * 2), Math.round(height * 2))
            smooth: true
        }

        Text {
            anchors.centerIn: parent
            width: parent.width - Config.scaled(12, root.uiScale)
            visible: preview.status === Image.Error
            text: Avatar.picked === "" ? "No ~/.face yet." : "This image can't be opened."
            wrapMode: Text.WordWrap
            horizontalAlignment: Text.AlignHCenter
            color: Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(12, root.uiScale)
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.scaled(8, root.uiScale)

        // Level with the box, when what's wrong with the path shows under it.
        Text {
            Layout.preferredWidth: root.labelWidth
            Layout.preferredHeight: Config.scaled(32, root.uiScale)
            Layout.alignment: Qt.AlignTop
            verticalAlignment: Text.AlignVCenter
            text: "Image:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        // Left blank, it's ~/.face again.
        PathField {
            Layout.fillWidth: true
            uiScale: root.uiScale
            value: Avatar.imagePath
            placeholder: "~/.face"
            kind: "file"
            wrongKindText: "That's a folder. The avatar is one image."
            onPicked: (path) => Avatar.setPath(path)
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Follow accent:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        DropdownBox {
            Layout.preferredWidth: Config.scaled(180, root.uiScale)
            uiScale: root.uiScale
            options: Avatar.modes.map(m => m.label)
            currentIndex: Avatar.modeIndex
            onActivated: (index) => Avatar.setMode(Avatar.modes[index].value)
        }

        Item { Layout.fillWidth: true }
    }
}
