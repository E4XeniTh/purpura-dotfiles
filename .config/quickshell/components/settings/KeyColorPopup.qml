import QtQuick
import "../../Config.js" as Config
import "../common"
import "controls"

// A right-clicked key's color (ShortcutSettings.qml): Follow has it follow the
// theme, and the ring under it picks a hue of its own once that's off. Kept by
// DeviceLights.qml, which lights the key in it too.
DashCard {
    id: root

    // The key's name in DeviceLights.hues, "" while closed.
    property string keyId: ""
    readonly property bool follows: !DeviceLights.hasHue(root.keyId)
    readonly property real themeHue: Theme.pickerOf(Theme.picked).h
    // The hue the ring's being dragged to, -1 otherwise.
    property real dragHue: -1
    readonly property real hue: root.dragHue >= 0 ? root.dragHue : root.follows ? root.themeHue : DeviceLights.hues[root.keyId]

    readonly property real padding: Config.scaled(12, root.uiScale)

    signal closed()

    color: "#ee000000"
    width: ring.width + root.padding * 2
    height: column.height + root.padding * 2

    onKeyIdChanged: root.dragHue = -1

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

        CheckRow {
            uiScale: root.uiScale
            text: "Follow"
            checked: root.follows
            // Its own color starts out in the theme's hue.
            onToggled: DeviceLights.setHue(root.keyId, root.follows ? root.themeHue : null)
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
            hue: root.hue
            onMoved: (hue) => root.dragHue = hue
            onReleased: {
                if (root.dragHue >= 0) DeviceLights.setHue(root.keyId, root.dragHue)
                root.dragHue = -1
            }
        }
    }
}
