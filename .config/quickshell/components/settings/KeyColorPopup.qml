import QtQuick
import "../../Config.js" as Config
import "../common"
import "controls"

// The color of the keys right-clicked or dragged over (ShortcutSettings.qml):
// Follow has them follow the theme - in its lighter shade with the box beside
// it ticked, which is there only then, in that shade - and the ring under it
// picks a hue of their own once that's off. Keys in different ones each have theirs marked on the
// ring - the theme's, for those that follow it - till one's picked for them
// all. Kept by DeviceLights.qml, which lights the keys in it too.
DashCard {
    id: root

    // The keys' names in DeviceLights.hues, none while closed.
    property var keyIds: []
    readonly property bool follows: root.keyIds.every(id => !DeviceLights.hasHue(id))
    readonly property bool lighter: root.keyIds.every(id => DeviceLights.isLighter(id))
    readonly property real themeHue: Theme.pickerOf(Theme.picked).h
    // The hue the ring's being dragged to, -1 otherwise.
    property real dragHue: -1
    // The hues they have, each once.
    readonly property var hues: root.dragHue >= 0 ? [root.dragHue]
        : [...new Set(root.keyIds.map(id => DeviceLights.hasHue(id) ? DeviceLights.hues[id] : root.themeHue))]

    readonly property real padding: Config.scaled(12, root.uiScale)

    signal closed()

    color: "#ee000000"
    width: ring.width + root.padding * 2
    height: column.height + root.padding * 2

    onKeyIdsChanged: root.dragHue = -1

    Keys.onEscapePressed: root.closed()

    // Clicks on it that hit nothing don't close it.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }

    Column {
        id: column

        x: root.padding
        y: root.padding
        spacing: root.padding

        Item {
            width: ring.width
            height: followRow.height

            CheckRow {
                id: followRow

                uiScale: root.uiScale
                text: "Follow"
                checked: root.follows
                // A color of their own starts out in the theme's hue.
                onToggled: DeviceLights.setHues(root.keyIds, root.follows ? root.themeHue : null)
            }

            CheckSquare {
                anchors {
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                }
                width: Config.scaled(20, root.uiScale)
                height: width
                visible: root.follows
                uiScale: root.uiScale
                checked: root.lighter
                tint: Theme.fgcolorlight
                hovered: lighterMouse.containsMouse

                MouseArea {
                    id: lighterMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: DeviceLights.setHues(root.keyIds, root.lighter ? null : "lighter")
                }
            }
        }

        Rectangle {
            width: ring.width
            height: Config.scaled(2, root.uiScale)
            color: Theme.fgcolordark
        }

        HueRing {
            id: ring

            uiScale: root.uiScale
            usable: !root.follows
            hues: root.hues
            onMoved: (hue) => root.dragHue = hue
            onReleased: {
                if (root.dragHue >= 0) DeviceLights.setHues(root.keyIds, root.dragHue)
                root.dragHue = -1
            }
        }
    }
}
