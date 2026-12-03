import QtQuick
import Quickshell.Widgets

// An icon from the icon theme that keeps up with the highlight color: an
// IconImage that loads its icon again - past QML's image cache - each time
// Theme.iconsRecolored() says the palette the theme draws its one-color icons
// in has moved on (see Theme.qml). For icons left in their own colors; one
// drawn over in a Theme color (ColorOverlay) can stay a plain IconImage.
IconImage {
    id: root

    // What to show: a Quickshell.iconPath() URL (image://icon/...).
    property string icon: ""

    source: root.icon
    Component.onCompleted: root.backer.cache = false

    Connections {
        target: Theme
        function onIconsRecolored() {
            if (root.icon === "") return
            root.source = ""
            root.source = Qt.binding(() => root.icon)
        }
    }
}
