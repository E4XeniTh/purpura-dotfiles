import QtQuick
import "../../../Config.js" as Config
import "../../common"

// A slider whose track shows what it picks: colorAt(t) for t from 0 (left)
// to 1 (right), drawn as `segments` short gradients side by side, under a
// square head filled with the color picked (headColor). The track follows
// whatever colorAt reads, as a binding would. Controlled, like
// DeviceSlider: `value` (0-1) comes in, moved() and released() go out.
Item {
    id: root

    property real uiScale: 1.0
    property real value: 0
    property int segments: 12
    property var colorAt: t => "black"
    property color headColor: "black"

    signal moved(real newValue)
    // The press that drove moved() is over (let go, or the grab was lost).
    signal released()

    implicitHeight: Config.scaled(24, root.uiScale)

    readonly property real trackHeight: Config.scaled(16, root.uiScale)
    readonly property real headSize: Config.scaled(24, root.uiScale)
    readonly property real clampedValue: Math.max(0, Math.min(1, root.value))
    readonly property real border: Config.scaled(1, root.uiScale)

    Rectangle {
        id: track

        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: root.trackHeight
        color: Config.fillcolor
        border.width: root.border
        border.color: Theme.fgcolordark

        Item {
            id: strip

            anchors {
                fill: parent
                margins: track.border.width
            }

            Repeater {
                model: root.segments

                // Each runs from its own left edge to the next one's, one
                // pixel over it, so no seam shows between them.
                Rectangle {
                    id: segment

                    required property int index

                    // Not "left"/"right": Item has those (anchor lines), and
                    // Qt 6.12 won't let them be declared again.
                    readonly property real startX: Math.floor(strip.width * segment.index / root.segments)
                    readonly property real endX: Math.floor(strip.width * (segment.index + 1) / root.segments)

                    x: segment.startX
                    width: Math.min(strip.width - segment.startX, segment.endX - segment.startX + 1)
                    height: strip.height
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: root.colorAt(segment.index / root.segments) }
                        GradientStop { position: 1; color: root.colorAt((segment.index + 1) / root.segments) }
                    }
                }
            }
        }
    }

    Rectangle {
        id: head

        width: root.headSize
        height: root.headSize
        anchors.verticalCenter: track.verticalCenter
        x: Math.max(0, Math.min(root.width - width, root.width * root.clampedValue - width / 2))
        color: root.headColor
        border.width: Config.scaled(2, root.uiScale)
        border.color: headMouse.pressed || headMouse.containsMouse ? Theme.fgcolorlight : Theme.fgcolor

        // A dark ring inside the light one, so the head stands out from a
        // track of the same color.
        Rectangle {
            anchors {
                fill: parent
                margins: head.border.width
            }
            color: "transparent"
            border.width: root.border
            border.color: "black"
        }
    }

    MouseArea {
        id: headMouse

        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        preventStealing: true

        function updateFromMouse(mx) {
            root.moved(Math.max(0, Math.min(1, mx / root.width)))
        }

        onPressed: (mouse) => updateFromMouse(mouse.x)
        onPositionChanged: (mouse) => {
            if (pressed) updateFromMouse(mouse.x)
        }
        onReleased: root.released()
        onCanceled: root.released()
    }
}
