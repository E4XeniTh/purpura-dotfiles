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
// would stop reading. Or click the hex under Accent and type one in: one
// past where the sliders go is moved to the nearest color they reach.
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
        root.hexNote = ""
        Theme.preview(Theme.hexOf(root.shown))
    }

    // A color picked here: by the sliders, or typed in.
    function pick(hex) {
        Theme.set(hex)
    }

    function released() {
        if (!root.dragging) return
        root.pick(Theme.hexOf(root.shown))
        root.dragging = false
    }

    // ---------------- a hex typed in ----------------
    // What became of the last one typed in, when it didn't go in as it was.
    property string hexNote: ""

    onShownChanged: {
        if (!hexInput.activeFocus) hexInput.text = Theme.hexOf(root.shown)
    }

    // #rrggbb or #rgb, with or without the #. One the sliders can't reach -
    // too dark, too light or too grey to read - goes in as the nearest
    // color they can.
    function typeHex(text) {
        let digits = String(text).trim().replace(/^#/, "").toLowerCase()
        if (/^[0-9a-f]{3}$/.test(digits)) digits = digits.split("").map(c => c + c).join("")
        if (!/^[0-9a-f]{6}$/.test(digits)) {
            root.hexNote = "That isn't a hex color."
            return
        }
        const typed = Qt.rgba(parseInt(digits.slice(0, 2), 16) / 255, parseInt(digits.slice(2, 4), 16) / 255,
                              parseInt(digits.slice(4, 6), 16) / 255, 1)
        const p = Theme.pickerOf(typed)
        const s = root.clamp(p.s, Theme.minSaturation, 1)
        const l = root.clamp(p.l, Theme.minLightness, Theme.maxLightness)
        const fits = s === p.s && l === p.l
        const hex = fits ? "#" + digits : Theme.hexOf(Theme.pickerColor(p.s > 0.02 ? p.h : root.pickH, s, l))
        root.hexNote = fits ? "" : "Adjusted to stay readable."
        hexInput.focus = false
        root.pick(hex)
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

            // The hex: click it to type one in. Enter takes it; Escape, or
            // clicking away, puts back the one picked.
            RowLayout {
                spacing: Config.scaled(8, root.uiScale)

                TextInput {
                    id: hexInput

                    Layout.preferredWidth: Config.scaled(64, root.uiScale)
                    text: Theme.hexOf(root.shown)
                    color: hexInput.activeFocus || hexHover.hovered ? Theme.fgcolor : Theme.fgcolorhint
                    selectionColor: Theme.fgcolor
                    selectedTextColor: "#000000"
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(12, root.uiScale)
                    selectByMouse: true
                    maximumLength: 16

                    onActiveFocusChanged: {
                        if (hexInput.activeFocus) {
                            root.hexNote = ""
                            // After the click that focused it has put the
                            // cursor down.
                            Qt.callLater(() => hexInput.selectAll())
                        } else {
                            hexInput.text = Theme.hexOf(root.shown)
                        }
                    }
                    onTextEdited: root.hexNote = ""
                    onAccepted: root.typeHex(hexInput.text)
                    Keys.onEscapePressed: hexInput.focus = false

                    HoverHandler {
                        id: hexHover
                    }

                    // Underlined while it's typed in.
                    Rectangle {
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.bottom
                        }
                        height: Config.scaled(1, root.uiScale)
                        visible: hexInput.activeFocus
                        color: Theme.fgcolorlight
                    }
                }

                Text {
                    visible: root.hexNote !== ""
                    text: root.hexNote
                    color: Theme.fgcolor
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(12, root.uiScale)
                }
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
