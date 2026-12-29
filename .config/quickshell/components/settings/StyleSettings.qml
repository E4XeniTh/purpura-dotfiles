import QtQuick
import QtQuick.Layouts
import Quickshell
import "../../Config.js" as Config
import "../common"
import "controls"
import "../common/DeviceLightsLogic.js" as LightsLogic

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
// past where the sliders go is moved to the nearest color they reach. Up to
// three colors can be kept beside it, to come back to (AccentPresets.qml).
//
// From Wallpaper offers the colors matugen finds in the main monitor's
// wallpaper, and Follow wallpaper color takes the best of them each time it
// changes (common/Matugen.qml). Palette is the rest of the palette matugen
// works out from the accent - for the terminal, fish, mpv, Firefox, btop and
// hyprtoolkit - in the style picked there, and a look at it.
//
// Device lights follow the accent has Logitech devices' lights in it too
// (common/DeviceLights.qml), shown with any about. Enable color offsets brings
// up three sliders to make up for LEDs that show a color differently than the
// screen: how strong their red, green and blue are, each track showing what the
// devices are sent. They take it once a slider's let go. Off, the devices get
// the colors as they are, and the sliders are kept as they were.
//
// Wallpaper is WallpaperSettings.qml.
ColumnLayout {
    id: root

    property real uiScale: 1.0
    property bool active: false

    spacing: Config.scaled(10, root.uiScale)

    // Room for the page's longest label, Avatar's "Follow accent:" - the
    // Wallpaper and Avatar sections' are the same, so every box lines up.
    readonly property real labelWidth: Config.scaled(120, root.uiScale)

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

    // A color picked here: by the sliders, typed in, or a wallpaper's swatch.
    // A color of your own: the wallpaper's no longer followed.
    function pick(hex) {
        Matugen.setFollowWallpaper(false)
        Theme.set(hex)
    }

    // A monitor put back on the Purpura wallpaper, which is drawn in the
    // accent: the wallpaper's color no longer followed, and the accent the
    // first preset, if one's kept - as the wallpaper carousel does
    // (panels/WallpaperCarousel.qml).
    function backToPurpura() {
        Matugen.setFollowWallpaper(false)
        if (presets.presets.length > 0) Theme.set(presets.presets[0])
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

    // Whether there's a device to light is looked up while this is open.
    Binding {
        target: DeviceLights
        property: "styleShown"
        value: root.active
    }

    // Matugen works out the wallpaper's colors while this is open.
    Binding {
        target: Matugen
        property: "styleShown"
        value: root.active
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

        AccentPresets {
            id: presets

            uiScale: root.uiScale
            current: Theme.hexOf(Theme.picked)
            onChosen: (hex) => root.pick(hex)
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

    // ---------------- From Wallpaper ----------------
    // The colors matugen finds in the main monitor's wallpaper, best first -
    // not with Purpura's own wallpaper on it, which is drawn in the accent.
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Config.scaled(6, root.uiScale)
        visible: Matugen.available && Matugen.wallpaper !== ""
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Wallpaper:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        Repeater {
            model: Matugen.wallpaperColors

            Rectangle {
                id: swatch

                required property string modelData
                readonly property bool picked: modelData === Theme.hexOf(Theme.picked)

                Layout.preferredWidth: Config.scaled(32, root.uiScale)
                Layout.preferredHeight: Config.scaled(32, root.uiScale)
                color: Config.fillcolor
                border.width: Config.scaled(2, root.uiScale)
                border.color: swatch.picked ? Theme.fgcolorlight
                    : swatchMouse.containsMouse ? Theme.fgcolor : Theme.fgcolordark

                Rectangle {
                    anchors {
                        fill: parent
                        margins: Config.scaled(5, root.uiScale)
                    }
                    color: swatch.modelData
                }

                MouseArea {
                    id: swatchMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.pick(swatch.modelData)
                }
            }
        }

        Text {
            visible: Matugen.wallpaperColors.length === 0
            text: Matugen.finding ? "Looking..." : "No colors found"
            color: Theme.fgcolorhint
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(12, root.uiScale)
        }

        Item { Layout.fillWidth: true }
    }

    CheckRow {
        visible: Matugen.available
        uiScale: root.uiScale
        text: "Follow wallpaper color"
        checked: Matugen.followWallpaper
        onToggled: Matugen.setFollowWallpaper(!Matugen.followWallpaper)
    }

    // Logitech devices with lights, through Solaar (common/DeviceLights.qml).
    CheckRow {
        visible: DeviceLights.hasLights
        uiScale: root.uiScale
        text: "Device lights follow the accent"
        checked: DeviceLights.followTheme
        onToggled: DeviceLights.setFollowTheme(!DeviceLights.followTheme)
    }

    SettingHint {
        visible: DeviceLights.hasLights
        uiScale: root.uiScale
        text: DeviceLights.devices.map(d => d.name).join(", ") + ", through Solaar."
    }

    CheckRow {
        visible: DeviceLights.hasLights
        uiScale: root.uiScale
        text: "Enable color offsets"
        checked: DeviceLights.offsets
        onToggled: DeviceLights.setOffsets(!DeviceLights.offsets)
    }

    SettingHint {
        visible: DeviceLights.hasLights
        uiScale: root.uiScale
        text: "For LEDs that show the accent differently than the screen. Only the devices' lights change."
    }

    // The balance as it's drawn: a slider's own spot while it's dragged.
    property string balanceDragged: ""
    property int balanceDraggedTo: 0
    readonly property var lightBalance: {
        const balance = Object.assign({}, DeviceLights.balance)
        if (root.balanceDragged !== "") balance[root.balanceDragged] = root.balanceDraggedTo
        return balance
    }

    Repeater {
        model: LightsLogic.channels

        RowLayout {
            id: balanceRow

            required property string modelData
            readonly property int amount: root.lightBalance[balanceRow.modelData]

            Layout.fillWidth: true
            visible: DeviceLights.hasLights && DeviceLights.offsets
            spacing: Config.scaled(8, root.uiScale)

            Text {
                Layout.preferredWidth: root.labelWidth
                text: "Lights' " + balanceRow.modelData + ":"
                color: Theme.fgcolor
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
                font.bold: true
            }

            GradientSlider {
                Layout.preferredWidth: Config.scaled(320, root.uiScale)
                uiScale: root.uiScale
                segments: 12
                value: LightsLogic.balanceToSlider(balanceRow.amount)
                colorAt: t => {
                    const balance = Object.assign({}, root.lightBalance)
                    balance[balanceRow.modelData] = LightsLogic.sliderToBalance(t)
                    return LightsLogic.balanced(Theme.hexOf(Theme.primary), balance)
                }
                headColor: LightsLogic.balanced(Theme.hexOf(Theme.primary), root.lightBalance)
                onMoved: (v) => {
                    root.balanceDraggedTo = LightsLogic.sliderToBalance(v)
                    root.balanceDragged = balanceRow.modelData
                }
                onReleased: {
                    if (root.balanceDragged === "") return
                    DeviceLights.setBalance(root.lightBalance)
                    root.balanceDragged = ""
                }
            }

            Text {
                Layout.preferredWidth: Config.scaled(44, root.uiScale)
                text: (balanceRow.amount > 0 ? "+" : "") + balanceRow.amount + "%"
                color: Theme.fgcolor
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
                font.bold: true
            }

            Item { Layout.fillWidth: true }
        }
    }

    // ---------------- Palette ----------------
    // The rest of the palette, matugen's (.config/purpura/matugen): its
    // style, and what it came out as.
    SectionHeader {
        uiScale: root.uiScale
        text: "Palette"
    }

    RowLayout {
        Layout.fillWidth: true
        visible: Matugen.available
        spacing: Config.scaled(8, root.uiScale)

        Text {
            Layout.preferredWidth: root.labelWidth
            text: "Style:"
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        DropdownBox {
            Layout.preferredWidth: Config.scaled(160, root.uiScale)
            uiScale: root.uiScale
            options: Matugen.types.map(t => t.label)
            currentIndex: Matugen.typeIndex
            onActivated: (index) => Matugen.setType(Matugen.types[index].value)
        }

        Item { Layout.fillWidth: true }
    }

    // What it came out as: the accent's own roles, then the terminal's six.
    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: root.labelWidth + Config.scaled(8, root.uiScale)
        visible: Matugen.available && Object.keys(Matugen.roles).length > 0
        spacing: Config.scaled(4, root.uiScale)

        Repeater {
            model: ["primary", "primary_container", "secondary", "secondary_container", "tertiary",
                "tertiary_container", "surface_container_high", "outline"]
                .map(role => Matugen.roles[role])
                .concat(["red", "green", "yellow", "blue", "magenta", "cyan"].map(name => Matugen.terminal[name]))
                .filter(hex => !!hex)

            Rectangle {
                required property string modelData
                required property int index

                // A gap between the accent's roles and the terminal's.
                Layout.leftMargin: index === 8 ? Config.scaled(8, root.uiScale) : 0
                Layout.preferredWidth: Config.scaled(20, root.uiScale)
                Layout.preferredHeight: Config.scaled(20, root.uiScale)
                color: modelData
                border.width: Config.scaled(1, root.uiScale)
                border.color: Theme.fgcolordark
            }
        }

        Item { Layout.fillWidth: true }
    }

    SettingHint {
        visible: Matugen.available
        uiScale: root.uiScale
        indented: false
        text: "Colors the terminal, fish, mpv, Firefox, btop and hyprtoolkit from the accent."
    }

    // Only with a browser Pywalfox can theme.
    CheckRow {
        visible: Matugen.available && Matugen.hasBrowser
        uiScale: root.uiScale
        text: "Theme Firefox"
        checked: Matugen.firefox
        onToggled: Matugen.setFirefox(!Matugen.firefox)
    }

    SettingHint {
        visible: Matugen.available && Matugen.hasBrowser
        uiScale: root.uiScale
        text: "Needs the Pywalfox add-on: restart Firefox once, then press its \"Fetch Pywal colors\"."
    }

    CheckRow {
        visible: Matugen.available && Matugen.hasUserConfig
        uiScale: root.uiScale
        text: "Run my own matugen config too"
        checked: Matugen.userConfig
        onToggled: Matugen.setUserConfig(!Matugen.userConfig)
    }

    SettingHint {
        visible: !Matugen.available
        uiScale: root.uiScale
        indented: false
        text: "Needs matugen: ./purpura.sh --update adds it."
    }

    // ---------------- Wallpaper ----------------
    WallpaperSettings {
        Layout.fillWidth: true
        uiScale: root.uiScale
        active: root.active
        onPurpuraPicked: root.backToPurpura()
    }

    // ---------------- Avatar ----------------
    AvatarSettings {
        Layout.fillWidth: true
        uiScale: root.uiScale
    }
}
