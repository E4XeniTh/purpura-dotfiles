import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../Config.js" as Config
import "../common"

// Settings > General > Style > Accent Color's presets, right of the Accent
// label: up to three colors kept to come back to, then a + in a dashed box
// that keeps the color picked now - the + moving along, and gone once
// there are three. A click on one picks it, a right click lets it go. Kept
// in accentpresets.json.
RowLayout {
    id: root

    property real uiScale: 1.0
    // "#rrggbb": the color picked now, which + keeps.
    property string current: ""

    signal chosen(string hex)

    readonly property int maxPresets: 3
    // "#rrggbb" each, oldest first.
    property var presets: []

    readonly property real boxSize: Config.scaled(44, root.uiScale)

    spacing: Config.scaled(8, root.uiScale)

    function keep() {
        if (root.current === "" || root.presets.length >= root.maxPresets || root.presets.includes(root.current))
            return
        root.save(root.presets.concat([root.current]))
    }

    function letGo(index) {
        root.save(root.presets.filter((hex, i) => i !== index))
    }

    function save(list) {
        root.presets = list
        presetsFile.setText(JSON.stringify({ presets: list }, null, 2) + "\n")
    }

    Repeater {
        model: root.presets

        // Drawn as the Accent color's own box is.
        Rectangle {
            id: preset

            required property string modelData
            required property int index

            Layout.preferredWidth: root.boxSize
            Layout.preferredHeight: root.boxSize
            color: Config.fillcolor
            border.width: Config.scaled(2, root.uiScale)
            border.color: presetMouse.containsMouse || preset.modelData === root.current
                ? Theme.fgcolorlight : Theme.fgcolor

            Rectangle {
                anchors {
                    fill: parent
                    margins: Config.scaled(5, root.uiScale)
                }
                color: preset.modelData
            }

            MouseArea {
                id: presetMouse

                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: (mouse) => {
                    if (mouse.button === Qt.RightButton) root.letGo(preset.index)
                    else root.chosen(preset.modelData)
                }
            }
        }
    }

    // A plus in a dashed box.
    Rectangle {
        id: plus

        readonly property color tint: addMouse.containsMouse ? Theme.fgcolorlight : Theme.fgcolor
        readonly property real thickness: Config.scaled(2, root.uiScale)

        visible: root.presets.length < root.maxPresets
        Layout.preferredWidth: root.boxSize
        Layout.preferredHeight: root.boxSize
        color: addMouse.containsMouse ? Theme.fgcolorhover : "transparent"

        DashedBorder {
            color: plus.tint
            thickness: plus.thickness
            dash: Config.scaled(6, root.uiScale)
            gap: Config.scaled(4, root.uiScale)
        }

        // Drawn rather than a glyph, so it can't fall back to a missing
        // character in the shell font - and sits dead center.
        Rectangle {
            anchors.centerIn: parent
            width: Config.scaled(16, root.uiScale)
            height: plus.thickness
            color: plus.tint
        }

        Rectangle {
            anchors.centerIn: parent
            width: plus.thickness
            height: Config.scaled(16, root.uiScale)
            color: plus.tint
        }

        MouseArea {
            id: addMouse

            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.keep()
        }
    }

    FileView {
        id: presetsFile

        path: Quickshell.env("HOME") + "/.config/quickshell/accentpresets.json"
        // None yet is none kept.
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            let stored = null
            try {
                stored = JSON.parse(presetsFile.text())
            } catch (e) {
            }
            const list = stored && Array.isArray(stored.presets) ? stored.presets : []
            root.presets = list
                .map(hex => Theme.normalize(hex))
                .filter((hex, i, all) => hex !== "" && all.indexOf(hex) === i)
                .slice(0, root.maxPresets)
        }
    }
}
