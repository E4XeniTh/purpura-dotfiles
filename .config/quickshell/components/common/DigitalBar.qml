import QtQuick
import "../../Config.js" as Config

// Shared "digital"/segmented level bar - a row of lit/unlit blocks (a
// level-meter look) rather than a continuous slider track. Purely
// visual/read-only: VolumeControl.qml/BatteryControl.qml wrap this with
// their own MouseArea for drag/scroll since they're actual controls,
// but this component itself has no interaction.
//
// Two ways to size it: a fixed per-segment width (segmentWidth - the
// compact bar widgets in Bar.qml use this, a fixed pixel count
// regardless of container), or an explicit total width to fill
// (targetWidth >= 0 - Settings > Connections' battery bars use this
// instead, since they stretch to whatever room the pane leaves rather
// than being a fixed segment count of fixed-size blocks) - segmentWidth is derived from targetWidth instead whenever
// that's set.
Item {
    id: root

    property real uiScale: 1.0
    property real value: 0.0 // 0.0 - 1.0
    property int segmentCount: 14
    property real segmentWidth: Config.scaled(4, root.uiScale)
    property real segmentSpacing: Config.scaled(2, root.uiScale)
    property real barHeight: Config.scaled(16, root.uiScale)
    property color litColor: Theme.fgcolor
    property color unlitColor: Theme.fgcolordark
    property real targetWidth: -1
    // Muted: the blocks shrink to short dashes ("- - - -" for "||||"),
    // keeping their colors - so muting doesn't need a color of its own,
    // which could be the accent's.
    property bool dashed: false
    readonly property real dashHeight: Math.max(Math.round(Config.scaled(2, root.uiScale)), Math.round(root.barHeight / 5))

    readonly property real effectiveSegmentWidth: root.targetWidth >= 0
        ? Math.max(1, (root.targetWidth - (root.segmentCount - 1) * root.segmentSpacing) / root.segmentCount)
        : root.segmentWidth

    // Fixed/computed directly from the properties above rather than
    // measuring the Row/Repeater below - anchoring that Row to fill an
    // Item whose own size came *from* the Row would be a binding cycle.
    readonly property real totalWidth: root.targetWidth >= 0
        ? root.targetWidth
        : root.segmentCount * root.segmentWidth + (root.segmentCount - 1) * root.segmentSpacing
    readonly property int litSegments: Math.round(Math.max(0, Math.min(1, root.value)) * root.segmentCount)

    implicitWidth: root.totalWidth
    implicitHeight: root.barHeight

    Row {
        anchors.fill: parent
        spacing: root.segmentSpacing

        Repeater {
            model: root.segmentCount

            Rectangle {
                required property int index
                width: root.effectiveSegmentWidth
                height: root.dashed ? root.dashHeight : root.barHeight
                // The Row places them across; down, each is centered.
                y: Math.round((root.barHeight - height) / 2)
                radius: 0
                color: index < root.litSegments ? root.litColor : root.unlitColor

                Behavior on height {
                    NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                }
            }
        }
    }
}
