import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../Config.js" as Config
import "../common"
import "controls"

// Settings > General > Style: the color the desktop is drawn in, and the
// wallpaper.
//
// Accent Color picks it by hue, saturation and lightness (Theme.qml's
// perceptual ones - see pickerColor() there), each slider's track showing
// the colors it moves through. The shell follows a slider as it's dragged
// (Theme.preview()), and the color's saved - the rest of the desktop fading
// to it - once it's let go (Theme.set()). Lightness and saturation stop
// short of black, white and grey, where the shell's text and highlights
// would stop reading.
//
// Wallpaper is WallpaperSettings.qml.
ColumnLayout {
    id: root

    property real uiScale: 1.0
    property bool active: false

    spacing: Config.scaled(10, root.uiScale)

    readonly property real labelWidth: Config.scaled(96, root.uiScale)

    // ---------------- the color picked ----------------
    // Where the sliders are: the color picked, unless one's being dragged -
    // then the slider's own spot, which the color's 8-bit hex can only come
    // close to.
    property real pickH: 0
    property real pickS: 1
    property real pickL: 0.6
    property bool dragging: false

    readonly property color shown: Theme.pickerColor(root.pickH, root.pickS, root.pickL)

    function clamp(v, lo, hi) {
        return Math.max(lo, Math.min(hi, v))
    }

    function sync() {
        if (root.dragging) return
        const p = Theme.pickerOf(Theme.picked)
        // A grey has no hue of its own: the sliders keep the one they had.
        if (p.s > 0.02) root.pickH = p.h
        root.pickS = root.clamp(p.s, Theme.minSaturation, 1)
        root.pickL = root.clamp(p.l, Theme.minLightness, Theme.maxLightness)
    }

    Component.onCompleted: root.sync()
    onActiveChanged: if (root.active) root.sync()

    Connections {
        target: Theme

        function onPickedChanged() {
            root.sync()
        }
    }

    function moved() {
        root.dragging = true
        Theme.preview(Theme.hexOf(root.shown))
    }

    function released() {
        if (!root.dragging) return
        Theme.set(Theme.hexOf(root.shown))
        root.dragging = false
    }

    // ---------------- Accent Color ----------------
    SectionHeader {
        Layout.topMargin: Config.scaled(8, root.uiScale)
        uiScale: root.uiScale
        text: "Accent Color"
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.scaled(12, root.uiScale)

        Rectangle {
            Layout.preferredWidth: Config.scaled(44, root.uiScale)
            Layout.preferredHeight: Config.scaled(44, root.uiScale)
            color: Config.fillcolor
            border.width: Config.scaled(2, root.uiScale)
            border.color: Theme.fgcolorlight

            Rectangle {
                anchors {
                    fill: parent
                    margins: Config.scaled(5, root.uiScale)
                }
                color: root.shown
            }
        }

        ColumnLayout {
            spacing: Config.scaled(2, root.uiScale)

            Text {
                text: "Accent"
                color: Theme.fgcolor
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(14, root.uiScale)
                font.bold: true
            }

            // The hex, to note down or copy - selectable, not typed into.
            TextEdit {
                text: Theme.hexOf(root.shown)
                readOnly: true
                selectByMouse: true
                color: Theme.fgcolorhint
                selectionColor: Theme.fgcolorhover
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(12, root.uiScale)
            }
        }

        Item { Layout.fillWidth: true }
    }

    // Hue: all the way round, at the saturation and lightness picked.
    RowLayout {
        Layout.fillWidth: true
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Hue:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        GradientSlider {
            Layout.preferredWidth: Config.scaled(320, root.uiScale)
            uiScale: root.uiScale
            segments: 36
            value: root.pickH / 360
            colorAt: t => Theme.pickerColor(t * 360, root.pickS, root.pickL)
            headColor: root.shown
            onMoved: (v) => {
                root.pickH = Math.min(359.9, v * 360)
                root.moved()
            }
            onReleased: root.released()
        }

        Text {
            Layout.preferredWidth: Config.scaled(44, root.uiScale)
            text: Math.round(root.pickH) % 360 + "°"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        Item { Layout.fillWidth: true }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Saturation:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        GradientSlider {
            Layout.preferredWidth: Config.scaled(320, root.uiScale)
            uiScale: root.uiScale
            segments: 12
            value: (root.pickS - Theme.minSaturation) / (1 - Theme.minSaturation)
            colorAt: t => Theme.pickerColor(root.pickH, Theme.minSaturation + t * (1 - Theme.minSaturation), root.pickL)
            headColor: root.shown
            onMoved: (v) => {
                root.pickS = Theme.minSaturation + v * (1 - Theme.minSaturation)
                root.moved()
            }
            onReleased: root.released()
        }

        Text {
            Layout.preferredWidth: Config.scaled(44, root.uiScale)
            text: Math.round(root.pickS * 100) + "%"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        Item { Layout.fillWidth: true }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Lightness:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        GradientSlider {
            Layout.preferredWidth: Config.scaled(320, root.uiScale)
            uiScale: root.uiScale
            segments: 12
            value: (root.pickL - Theme.minLightness) / (Theme.maxLightness - Theme.minLightness)
            colorAt: t => Theme.pickerColor(root.pickH, root.pickS, Theme.minLightness + t * (Theme.maxLightness - Theme.minLightness))
            headColor: root.shown
            onMoved: (v) => {
                root.pickL = Theme.minLightness + v * (Theme.maxLightness - Theme.minLightness)
                root.moved()
            }
            onReleased: root.released()
        }

        Text {
            Layout.preferredWidth: Config.scaled(44, root.uiScale)
            text: Math.round(root.pickL * 100) + "%"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        Item { Layout.fillWidth: true }
    }

    SettingHint {
        uiScale: root.uiScale
        indented: false
        text: "The color the shell is drawn in, and the Purpura wallpaper with it. Open GTK and Qt apps fade along once a slider's let go; kitty, Hyprland's borders and rofi switch over a few seconds after."
    }

    // ---------------- Wallpaper ----------------
    WallpaperSettings {
        Layout.fillWidth: true
        uiScale: root.uiScale
        active: root.active
    }
}
