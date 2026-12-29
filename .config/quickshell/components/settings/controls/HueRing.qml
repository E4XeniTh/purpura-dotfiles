import QtQuick
import "../../../Config.js" as Config
import "../../common"

// Every hue on a ring, 0 at the top and on clockwise: click or drag along it to
// pick one. Controlled, like GradientSlider.qml: moved() while it's dragged and
// released() once it's let go; the caller sets `hue`. The middle takes no
// clicks. Dark, and out of the mouse's reach, while `usable` is false.
Item {
    id: root

    property real uiScale: 1.0
    property real hue: 0
    property bool usable: true
    property real band: Config.scaled(16, root.uiScale)
    // The color at a hue.
    property var colorAt: h => Theme.pickerColor(h, 1, Theme.minLightness)

    signal moved(real hue)
    signal released()

    implicitWidth: Config.scaled(140, root.uiScale)
    implicitHeight: root.implicitWidth

    readonly property real outer: Math.min(root.width, root.height) / 2

    Canvas {
        id: ring

        anchors.fill: parent
        opacity: root.usable ? 1 : 0.25
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            const ctx = getContext("2d")
            const steps = 120
            const step = Math.PI * 2 / steps
            ctx.reset()
            ctx.lineWidth = root.band
            for (let i = 0; i < steps; i++) {
                // Each a little into the next, or a seam shows between them.
                const from = i * step - Math.PI / 2
                ctx.strokeStyle = root.colorAt((i + 0.5) * 360 / steps)
                ctx.beginPath()
                ctx.arc(width / 2, height / 2, root.outer - root.band / 2, from, from + step * (i < steps - 1 ? 1.5 : 1))
                ctx.stroke()
            }
        }
    }

    // The hue picked, a mark across the ring.
    Item {
        anchors.centerIn: parent
        width: root.outer * 2
        height: width
        rotation: root.hue
        visible: root.usable

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: -Config.scaled(3, root.uiScale)
            width: Config.scaled(8, root.uiScale)
            height: root.band + Config.scaled(6, root.uiScale)
            color: root.colorAt(root.hue)
            border.width: Config.scaled(2, root.uiScale)
            border.color: "#ffffff"
            antialiasing: true
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.usable
        preventStealing: true

        function pick(mouse) {
            const angle = Math.atan2(mouse.x - width / 2, height / 2 - mouse.y) * 180 / Math.PI
            root.moved((angle + 360) % 360)
        }

        onPressed: (mouse) => {
            const from = Math.hypot(mouse.x - width / 2, mouse.y - height / 2)
            const slack = Config.scaled(4, root.uiScale)
            if (from < root.outer - root.band - slack || from > root.outer + slack) {
                mouse.accepted = false
                return
            }
            pick(mouse)
        }
        onPositionChanged: (mouse) => pick(mouse)
        onReleased: root.released()
        onCanceled: root.released()
    }
}
