import QtQuick
import "../../../Config.js" as Config
import "../../common"

// A bordered text button, the Display tab's Apply/Set Default look: `lit`
// for one that's on, `danger` for one that forgets or removes something, and
// dark and unclickable while disabled (Item's own `enabled`). `pending` for one
// picked that can't take effect yet: lit, its border dashed.
DashCard {
    id: root

    property string text: ""
    property bool lit: false
    property bool danger: false
    property bool pending: false

    signal clicked()

    implicitWidth: Math.max(Config.scaled(72, root.uiScale), Math.ceil(label.implicitWidth) + Config.scaled(24, root.uiScale))
    implicitHeight: Config.scaled(32, root.uiScale)
    color: buttonMouse.containsMouse ? Theme.fgcolorhover : Config.fillcolor
    border.color: !root.enabled ? Theme.fgcolordark
        : root.danger ? Config.fgcolorred
        : root.lit || root.pending ? Theme.fgcolorlight
        : Theme.fgcolor
    // Pending: the border's drawn dashed instead (below).
    readonly property real edge: Config.scaled(2, root.uiScale)
    border.width: root.pending ? 0 : root.edge

    Item {
        anchors.fill: parent
        visible: root.pending

        DashLine {
            width: parent.width
            height: root.edge
            color: root.border.color
            uiScale: root.uiScale
        }
        DashLine {
            y: parent.height - root.edge
            width: parent.width
            height: root.edge
            color: root.border.color
            uiScale: root.uiScale
        }
        DashLine {
            width: root.edge
            height: parent.height
            vertical: true
            color: root.border.color
            uiScale: root.uiScale
        }
        DashLine {
            x: parent.width - root.edge
            width: root.edge
            height: parent.height
            vertical: true
            color: root.border.color
            uiScale: root.uiScale
        }
    }

    Text {
        id: label
        anchors.centerIn: parent
        text: root.text
        color: root.border.color
        font.family: Config.fontfamily
        font.pixelSize: Config.scaled(13, root.uiScale)
        font.bold: root.lit || root.pending
    }

    MouseArea {
        id: buttonMouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.clicked()
    }
}
