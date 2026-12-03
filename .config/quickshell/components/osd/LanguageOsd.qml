import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Qt5Compat.GraphicalEffects
import "../../Config.js" as Config
import "../common"

// Which input language is on, for a moment after the input language
// shortcut (META + -) - the same box as the volume and brightness OSDs,
// stacked with them by OsdHost.qml. InputDevices.qml calls show().
Scope {
    id: root

    // Only with more than one input language (shell.qml binds this to
    // InputDevices.qml) - with one, it never shows, not even in the OSD
    // settings' preview.
    property bool available: true
    onAvailableChanged: if (!root.available) root.shouldShowOsd = false

    property string language: ""
    property bool shouldShowOsd: false

    function show(name) {
        if (!root.available) return
        root.language = name
        root.shouldShowOsd = true
        hideTimer.restart()
    }

    Timer {
        id: hideTimer

        interval: 1500
        onTriggered: root.shouldShowOsd = false
    }

    // Its box - OsdHost.qml shows it, with the other OSDs, where Settings >
    // General > Shell > OSD says, and sets uiScale.
    property Component box: Rectangle {
        id: languageBox

        property real uiScale: 1.0
        // The border's own: the screen and shell scale without the OSD
        // size, so the size setting never changes it.
        property real borderScale: 1.0

        width: Config.scaled(500, languageBox.uiScale)
        height: Config.scaled(84, languageBox.uiScale)
        color: Config.fillcolor
        radius: 0
        border.width: Config.scaled(2, languageBox.borderScale)
        border.color: Theme.fgcolor

        RowLayout {
            anchors.fill: parent
            anchors.margins: Config.scaled(20, languageBox.uiScale)
            spacing: Config.scaled(16, languageBox.uiScale)

            Item {
                Layout.preferredWidth: Config.scaled(48, languageBox.uiScale)
                Layout.preferredHeight: Config.scaled(48, languageBox.uiScale)

                IconImage {
                    id: keyboardIcon
                    // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                    visible: false
                    anchors.fill: parent
                    source: Quickshell.iconPath("input-keyboard-symbolic", "preferences-desktop-keyboard")
                }

                ColorOverlay {
                    anchors.fill: keyboardIcon
                    source: keyboardIcon
                    color: Theme.fgcolor
                }
            }

            // Before the shortcut's first use (a settings preview), just
            // what it's for.
            Text {
                Layout.fillWidth: true
                text: root.language.length > 0 ? root.language : "Input language"
                color: Theme.fgcolor
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(24, languageBox.uiScale)
                font.bold: true
                elide: Text.ElideRight
            }
        }
    }
}
