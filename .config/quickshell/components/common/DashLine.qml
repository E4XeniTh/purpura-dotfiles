import QtQuick
import "../../Config.js" as Config

// A dashed line along its length: across, or down with vertical.
Item {
    id: dashes

    property bool vertical: false
    property color color: "white"
    property real uiScale: 1.0
    readonly property real dash: Config.scaled(6, dashes.uiScale)
    readonly property real gap: Config.scaled(5, dashes.uiScale)
    readonly property real length: dashes.vertical ? dashes.height : dashes.width

    clip: true

    Repeater {
        model: Math.max(0, Math.ceil(dashes.length / (dashes.dash + dashes.gap)))

        Rectangle {
            required property int index

            x: dashes.vertical ? 0 : index * (dashes.dash + dashes.gap)
            y: dashes.vertical ? index * (dashes.dash + dashes.gap) : 0
            width: dashes.vertical ? dashes.width : dashes.dash
            height: dashes.vertical ? dashes.dash : dashes.height
            color: dashes.color
        }
    }
}
