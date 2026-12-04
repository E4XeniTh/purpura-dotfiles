pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "../../Config.js" as Config

// The shell's highlight color, live: the color picker in Settings > General >
// Style sets it, and every shade below follows as it fades there. Import the
// folder ("../common", "../../common") and use Theme.fgcolor and friends
// wherever a color would have been Config.fgcolor.
//
// Config.js holds the color the configs were installed in (purpura.sh
// --install recolors it); a color picked here is kept in themesettings.json
// and takes over from it. Every shade is worked out from `primary` - the color
// as it's drawn right now, mid-fade included - so they all move together.
//
// The rest of the desktop follows the same color through
// helpers/purpura-themed, which watches themesettings.json too and fades the
// desktop's accent color (the "accent-color" setting GTK and the purpura Qt
// plugin follow) the same way, over the same time. Hyprland's borders fade
// from here, along with the shell (handBorders()). Once a fade's done,
// recolorFiles() rewrites the configs that are only read at startup (kitty,
// rofi, the GTK, Qt and KDE color files...) through purpura.sh
// --recolor-live, so they match too.
Singleton {
    id: root

    // ---------------- the color ----------------
    // The color Config.js (and everything else purpura.sh installed) is in.
    readonly property color installed: Config.fgcolor

    // The color picked, once it's been read: the installed one until then,
    // and with no themesettings.json.
    property color picked: root.installed

    // How long a change of color takes to fade, in ms - helpers/purpura-themed
    // reads the same value, so the desktop fades in step with the shell.
    readonly property int fadeMs: 500

    // The fade: from fadeFrom to picked, as fadeProgress goes 0 -> 1.
    property color fadeFrom: root.installed
    property real fadeProgress: 1
    readonly property color primary: root.fadeProgress >= 1
        ? root.picked
        : root.mixOklab(root.fadeFrom, root.picked, root.fadeProgress)

    NumberAnimation {
        id: fade
        target: root
        property: "fadeProgress"
        from: 0
        to: 1
        duration: root.fadeMs
        // purpura-themed eases the same way (see ease() there).
        easing.type: Easing.InOutCubic
        // Hyprland's borders get the last frame too.
        onStopped: if (root.bordersFollow && !bordersTimer.running) bordersTimer.start()
    }

    // ---------------- the shades ----------------
    // Ex-Config.js: what used to be fixed values there, now following primary.
    readonly property color fgcolor: root.primary
    // fgcolor at Config.js's fgfillcolor alpha.
    readonly property color installedFill: Config.fgfillcolor
    readonly property color fgfillcolor: Qt.rgba(root.primary.r, root.primary.g, root.primary.b, root.installedFill.a)
    readonly property color fgcolordark: root.darkOf(root.primary)
    readonly property color fgcolorlight: root.lightOf(root.primary)
    // Mildly dimmed fgcolorlight (not the harsh 2.5x of fgcolordark) - for
    // states that are still fgcolorlight-worthy but shouldn't compete with
    // something that's also currently active/selected.
    readonly property color fgcolordarklight: Qt.darker(root.fgcolorlight, 1.3)
    // The border Hyprland gives a maximized window (hyprland.lua's
    // "fullscreenrule", handed over from here as the color fades - see
    // handFullscreen()), and the workspace widget a box holding a maximized
    // or fullscreen one: primary, lighter and less saturated (softer()).
    readonly property color fgcolorfullscreen: root.softer(root.primary)
    readonly property color fgcolorhover: Qt.darker(root.fgfillcolor, 2.5)
    // The fill of what's picked where its border can be the dark shade
    // (Display's monitors): well below fgcolordark, and solid, so what's
    // behind can't lift it up to the border's color.
    readonly property color fgcolorselected: Qt.darker(root.primary, 5)
    // Small secondary text - setting hints, notes, placeholders: a soft,
    // lighter shade that stays readable at 11-13px, where fgcolordark (kept for
    // disabled things) all but disappears.
    readonly property color fgcolorhint: root.hintOf(root.primary)

    // Those shades of any color, for something drawn in a color of its own:
    // the wallpaper carousel's sliders and switches, in its frame's
    // (panels/WallpaperCarousel.qml).
    function lightOf(c) {
        return Qt.lighter(c, 1.55)
    }

    function darkOf(c) {
        return Qt.darker(c, 2.5)
    }

    function hintOf(c) {
        return Qt.darker(root.lightOf(c), 1.5)
    }

    // ---------------- picking ----------------
    // Settings > General > Style picks a color by hue, saturation and
    // lightness - perceptual ones, OKLab's: a lightness looks as light in one
    // hue as in the next, and saturation is how colorful the color is out of
    // the most sRGB has at that hue and lightness. Both stay where the color
    // reads on the shell's black, and dark text reads on it: never near-black,
    // near-white or grey (a grey has no hue to recolor anything from).
    readonly property real minLightness: 0.5
    readonly property real maxLightness: 0.9
    readonly property real minSaturation: 0.2

    // The most colorful sRGB has at lightness L and hue h (degrees), as OKLab
    // chroma.
    function maxChroma(L, h) {
        const rad = h * Math.PI / 180, ca = Math.cos(rad), sa = Math.sin(rad)
        let lo = 0, hi = 0.5
        for (let i = 0; i < 24; ++i) {
            const mid = (lo + hi) / 2
            const rgb = root.oklabToLinear(L, mid * ca, mid * sa)
            if (rgb.every(v => v >= -0.00001 && v <= 1.00001)) lo = mid
            else hi = mid
        }
        return lo
    }

    // The color at hue h (0-360), saturation s and lightness l (0-1).
    function pickerColor(h, s, l) {
        const rad = h * Math.PI / 180
        const c = Math.max(0, Math.min(1, s)) * root.maxChroma(l, h)
        return root.fromOklab(l, c * Math.cos(rad), c * Math.sin(rad), 1)
    }

    // A color's hue, saturation and lightness, as pickerColor() takes them.
    function pickerOf(color) {
        const lab = root.toOklab(color)
        const c = Math.sqrt(lab[1] * lab[1] + lab[2] * lab[2])
        const h = (Math.atan2(lab[2], lab[1]) * 180 / Math.PI + 360) % 360
        const max = root.maxChroma(lab[0], h)
        return { h: h, s: max > 0 ? Math.min(1, c / max) : 0, l: lab[0] }
    }

    // "#rrggbb" for a "#rrggbb" / "rrggbb" string, or "" for anything else.
    function normalize(text) {
        const hex = String(text || "").trim().replace(/^#/, "").toLowerCase()
        return /^[0-9a-f]{6}$/.test(hex) ? "#" + hex : ""
    }

    function hexOf(c) {
        const part = v => ("0" + Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16)).slice(-2)
        return "#" + part(c.r) + part(c.g) + part(c.b)
    }

    // What themesettings.json holds: the color set() last saved, or the one
    // read from it.
    property string savedHex: ""

    // Fades to a new color and saves it; the desktop follows. Returns false
    // for something that isn't a hex color.
    function set(text) {
        const hex = root.normalize(text)
        if (hex === "") return false
        if (hex !== root.hexOf(root.picked)) root.fadeTowards(hex)
        if (hex !== root.savedHex) {
            root.savedHex = hex
            settingsFile.setText(JSON.stringify({ primary: hex, fadeMs: root.fadeMs }, null, 2) + "\n")
            recolorTimer.restart()
        }
        return true
    }

    // The shell in a color at once, without saving it - the picker's, while
    // a slider's dragged - with Hyprland's borders following. set() saves it
    // (and the rest of the desktop follows) once it's let go.
    function preview(text) {
        const hex = root.normalize(text)
        if (hex === "" || hex === root.hexOf(root.picked)) return
        fade.stop()
        root.fadeFrom = hex
        root.picked = hex
        root.fadeProgress = 1
        root.bordersFollow = true
        if (!bordersTimer.running) bordersTimer.start()
        fullscreenTimer.restart()
    }

    function fadeTowards(hex) {
        root.fadeFrom = root.primary
        root.picked = hex
        root.bordersFollow = true
        fade.restart()
        fullscreenTimer.restart()
    }

    // Written by set() and by purpura.sh --install (with the color installed);
    // watched for the latter.
    FileView {
        id: settingsFile
        path: Quickshell.env("HOME") + "/.config/quickshell/themesettings.json"
        // Read before any window opens, so the shell comes up in the saved
        // color instead of fading to it.
        blockLoading: true
        // A fresh install has no file yet - that's just the installed color.
        printErrors: false
        watchChanges: true
        onFileChanged: reload()

        property bool firstLoad: true
        onLoaded: {
            let hex = ""
            try {
                const stored = JSON.parse(settingsFile.text())
                hex = root.normalize(stored && stored.primary)
            } catch (e) {
            }
            if (hex !== "") root.savedHex = hex
            // At startup, a picked color whose configs never got recolored
            // (the shell went away first) gets them now - purpura.sh does
            // nothing when they're in it already.
            if (settingsFile.firstLoad && hex !== "")
                recolorTimer.restart()
            if (hex === "" || hex === root.hexOf(root.picked)) {
                settingsFile.firstLoad = false
                return
            }
            if (settingsFile.firstLoad) {
                root.picked = hex
                root.fadeFrom = hex
                settingsFile.firstLoad = false
            } else {
                root.fadeTowards(hex)
            }
        }
    }

    // ---------------- Hyprland's borders ----------------
    // hyprland.lua's border colors (install/hypr-borders.py --as-is), moved
    // from the color they're in to primary and handed to Hyprland about 25
    // times a second while a fade runs (hyprctl eval: hyprland.lua isn't
    // rewritten, which would reload Hyprland and put the monitors back to its
    // layout). purpura.sh --recolor-live keeps the last ones for Hyprland's
    // reloads (~/.config/hypr/purpura-live.lua hands them over then).
    readonly property bool inHyprland: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    property string hyprBorders: ""
    property color hyprBordersColor: "black"
    property bool bordersFollow: false
    property string bordersPending: ""

    onPrimaryChanged: {
        if (root.bordersFollow && !bordersTimer.running) bordersTimer.start()
        root.handWallpaper()
    }

    Timer {
        id: bordersTimer
        interval: 40
        onTriggered: {
            // The last one's the color picked: the fade's over.
            if (root.fadeProgress >= 1) root.bordersFollow = false
            root.handBorders(root.primary)
        }
    }

    // hyprland.lua's border fields with every rgb()/rgba() color in them
    // moved to c, alpha kept.
    function bordersAt(c) {
        return root.hyprBorders.replace(/(rgba?\()([0-9a-fA-F]{6})([0-9a-fA-F]{2})?(\))/gi, (match, open, hex, alpha, close) => {
            const own = Qt.rgba(parseInt(hex.slice(0, 2), 16) / 255, parseInt(hex.slice(2, 4), 16) / 255,
                                parseInt(hex.slice(4, 6), 16) / 255, 1)
            return open + root.hexOf(root.recolor(own, root.hyprBordersColor, c)).slice(1) + (alpha || "") + close
        })
    }

    // One hyprctl at a time: one asked for meanwhile waits, and only the
    // latest one does.
    function handBorders(c) {
        if (!root.inHyprland || root.hyprBorders === "") return
        const lua = "hl.config({ general = { col = { " + root.bordersAt(c) + " } } })"
        if (bordersProcess.running) {
            root.bordersPending = lua
            return
        }
        root.runBorders(lua)
    }

    function runBorders(lua) {
        bordersProcess.command = ["hyprctl", "eval", lua]
        bordersProcess.running = true
    }

    Process {
        id: bordersProcess
        onExited: {
            const lua = root.bordersPending
            root.bordersPending = ""
            if (lua !== "") Qt.callLater(root.runBorders, lua)
        }
    }

    // The border hyprland.lua's "fullscreenrule" gives a maximized window, in
    // the color picked (fgcolorfullscreen's shade of it). Handed over once the
    // picking settles, not with every frame: Hyprland adds the color to the
    // rule's others rather than replacing it (see purpura.lua, How apps
    // open), so this keeps their number down - its own border fade carries
    // the window there, alongside the shell's. purpura-live.lua hands it over
    // again after each of Hyprland's reloads. Without a "fullscreenrule" in
    // hyprland.lua, the rule this names has nothing to match, and does
    // nothing.
    Timer {
        id: fullscreenTimer
        interval: 150
        onTriggered: root.handFullscreen(root.picked)
    }

    function handFullscreen(c) {
        if (!root.inHyprland) return
        const lua = 'hl.window_rule({ name = "fullscreenrule", border_color = "rgb('
            + root.hexOf(root.softer(c)).slice(1) + ')" })'
        if (fullscreenProcess.running) {
            root.fullscreenPending = lua
            return
        }
        root.runFullscreen(lua)
    }

    property string fullscreenPending: ""

    function runFullscreen(lua) {
        fullscreenProcess.command = ["hyprctl", "eval", lua]
        fullscreenProcess.running = true
    }

    Process {
        id: fullscreenProcess
        onExited: {
            const lua = root.fullscreenPending
            root.fullscreenPending = ""
            if (lua !== "") Qt.callLater(root.runFullscreen, lua)
        }
    }

    // Read at startup, and again whenever hyprland.lua changes.
    Process {
        id: bordersReader
        running: root.inHyprland
        command: ["sh", "-c",
            'state="${XDG_STATE_HOME:-$HOME/.local/state}/purpura"; '
            + 'dir=$(cat "$state/checkout" 2>/dev/null); '
            + '[ -n "$dir" ] && [ -f "$dir/install/hypr-borders.py" ] || exit 3; '
            + 'exec python3 -I -B "$dir/install/hypr-borders.py" --as-is "$HOME/.config/hypr/hyprland.lua"']
        stdout: StdioCollector {
            onStreamFinished: {
                const fields = text.trim()
                const first = /rgba?\(([0-9a-fA-F]{6})/i.exec(fields)
                root.hyprBorders = first ? fields : ""
                if (first) root.hyprBordersColor = "#" + first[1].toLowerCase()
            }
        }
    }

    FileView {
        path: root.inHyprland ? Quickshell.env("HOME") + "/.config/hypr/hyprland.lua" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload()
            if (!bordersReader.running) bordersReader.running = true
            // Hyprland's reloaded it, and handed itself the borders kept for
            // the color picked - worked out from the ones it had before.
            // purpura.sh works them out again (and hands them over).
            recolorTimer.restart()
        }
    }

    // ---------------- the wallpaper ----------------
    // The Purpura wallpaper (~/.config/quickshell/wallpaper, a Quickshell
    // instance of its own) is drawn in this color too: handed over the moment
    // it changes - every frame of a fade, every step of a slider's drag - on
    // the socket the wallpaper listens on. It reads themesettings.json itself
    // as it starts, so it's never behind.
    Socket {
        id: wallpaperLink

        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/purpura-wallpaper.sock"
        onConnectedChanged: if (wallpaperLink.connected) root.handWallpaper()
    }

    // The first try a moment after the shell's up (it starts the wallpaper
    // itself, see shell.qml), and again whenever there's a color to hand
    // over and no wallpaper to hand it to - it may have started since.
    Timer {
        id: wallpaperRetry

        interval: 2000
        running: true
        onTriggered: wallpaperLink.connected = true
    }

    function handWallpaper() {
        if (wallpaperLink.connected) {
            wallpaperLink.write(root.hexOf(root.primary) + "\n")
            wallpaperLink.write("follow " + root.wallpaperFollowed + "\n")
            wallpaperLink.flush()
        } else if (!wallpaperRetry.running) {
            wallpaperRetry.start()
        }
    }

    // Follow wallpaper color (Matugen.qml sets this): the monitor whose next
    // image the accent follows, "" for none. The wallpaper holds that
    // monitor's next image back, once it's loaded, until goWallpaper()
    // names it - the moment its color's been set here - so the image and
    // the accent fade together. It lets go on its own after a few seconds,
    // and forgets the monitor when this goes away.
    property string wallpaperFollowed: ""
    onWallpaperFollowedChanged: {
        if (!wallpaperLink.connected) return
        wallpaperLink.write("follow " + root.wallpaperFollowed + "\n")
        wallpaperLink.flush()
    }

    function goWallpaper(file) {
        if (!wallpaperLink.connected) return
        wallpaperLink.write("go " + file + "\n")
        wallpaperLink.flush()
    }

    // ---------------- icons ----------------
    // Icon themes like Breeze draw their one-color icons in the app's palette
    // (KDE's icon engine does, under qt6ct - which the purpura Qt theme builds
    // on), and the shell's palette follows the color picked, live. QML keeps
    // an image the way it first loaded it, though, so iconsRecolored() has
    // each AppIcon load its own again: a few times a second while the palette
    // fades, and once more after it's done.
    signal iconsRecolored()

    SystemPalette {
        id: appPalette
    }

    Connections {
        target: appPalette
        function onPaletteChanged() {
            if (!iconsTimer.running) iconsTimer.start()
        }
    }

    Timer {
        id: iconsTimer
        interval: 100
        onTriggered: root.iconsRecolored()
    }

    // ---------------- the configs read at startup ----------------
    // Right after a fade - and only the last of a quick run of picks, so
    // clicking through the swatches doesn't rewrite every config on each one.
    Timer {
        id: recolorTimer
        interval: root.fadeMs + 300
        onTriggered: root.recolorFiles()
    }

    // purpura.sh in the checkout the configs were installed from
    // (~/.local/state/purpura/checkout - see helpers/purpura-update.sh).
    function recolorFiles() {
        if (recolorProcess.running) {
            recolorTimer.restart()
            return
        }
        recolorProcess.command = ["sh", "-c",
            'state="${XDG_STATE_HOME:-$HOME/.local/state}/purpura"; '
            + 'dir=$(cat "$state/checkout" 2>/dev/null); '
            + '[ -n "$dir" ] && [ -x "$dir/purpura.sh" ] || exit 3; '
            + 'exec "$dir/purpura.sh" --recolor-live "$1"',
            "sh", root.hexOf(root.picked).slice(1)]
        recolorProcess.running = true
    }

    Process {
        id: recolorProcess
        stderr: StdioCollector {
            onStreamFinished: if (text.trim() !== "") console.warn("purpura.sh --recolor-live: " + text.trim())
        }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 3)
                console.warn("Theme: no purpura checkout recorded, so the configs read at startup keep their color")
        }
    }

    // ---------------- color math ----------------
    // Mixes two colors in OKLab, which keeps a fade between two bright hues
    // bright the whole way instead of passing through grey. purpura-themed
    // mixes the same way.
    function srgbToLinear(v) {
        return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
    }

    function linearToSrgb(v) {
        const c = v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055
        return Math.max(0, Math.min(1, c))
    }

    function toOklab(c) {
        const r = root.srgbToLinear(c.r), g = root.srgbToLinear(c.g), b = root.srgbToLinear(c.b)
        const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        return [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
    }

    // Linear RGB, unclamped: a color sRGB doesn't have goes outside 0-1.
    function oklabToLinear(L, a, b) {
        const l = Math.pow(L + 0.3963377774 * a + 0.2158037573 * b, 3)
        const m = Math.pow(L - 0.1055613458 * a - 0.0638541728 * b, 3)
        const s = Math.pow(L - 0.0894841775 * a - 1.2914855480 * b, 3)
        return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
                -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
                -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]
    }

    function fromOklab(L, a, b, alpha) {
        const rgb = root.oklabToLinear(L, a, b)
        return Qt.rgba(root.linearToSrgb(rgb[0]), root.linearToSrgb(rgb[1]), root.linearToSrgb(rgb[2]), alpha)
    }

    // c lighter and less saturated: 35% of the way to white in OKLab, at half
    // the colorfulness (less, if sRGB has no such color - so the hue stays
    // put). fgcolorfullscreen; ~/.config/hypr/purpura-live.lua works it out
    // the same way, step for step.
    function softer(c) {
        const lab = root.toOklab(c)
        const L = lab[0] + (1 - lab[0]) * 0.35
        for (let k = 0.5; k > 0.01; k *= 0.95) {
            const rgb = root.oklabToLinear(L, lab[1] * k, lab[2] * k)
            if (rgb.every(v => v >= -0.0001 && v <= 1.0001))
                return Qt.rgba(root.linearToSrgb(rgb[0]), root.linearToSrgb(rgb[1]), root.linearToSrgb(rgb[2]), c.a)
        }
        return root.fromOklab(L, 0, 0, c.a)
    }

    function mixOklab(from, to, t) {
        const a = root.toOklab(from), b = root.toOklab(to)
        return root.fromOklab(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t,
                              a[2] + (b[2] - a[2]) * t, from.a + (to.a - from.a) * t)
    }

    // install/recolor.py's recolor, for one color: a shade of `source` (its
    // hue within 40 degrees, and not a grey) moves the way source moves to
    // target - hue rotated, saturation scaled, lightness remapped with 0,
    // source's own lightness and 1 fixed. Anything else stays as it is.
    function toHsl(c) {
        const max = Math.max(c.r, c.g, c.b), min = Math.min(c.r, c.g, c.b)
        const l = (max + min) / 2
        if (max === min) return [0, 0, l]
        const d = max - min
        const s = l <= 0.5 ? d / (max + min) : d / (2 - max - min)
        let h
        if (max === c.r) h = ((c.g - c.b) / d) % 6
        else if (max === c.g) h = (c.b - c.r) / d + 2
        else h = (c.r - c.g) / d + 4
        return [((h * 60) + 360) % 360, s, l]
    }

    function fromHsl(h, s, l, alpha) {
        h = ((h % 360) + 360) % 360
        const c = (1 - Math.abs(2 * l - 1)) * s
        const x = c * (1 - Math.abs((h / 60) % 2 - 1))
        const m = l - c / 2
        let rgb
        if (h < 60) rgb = [c, x, 0]
        else if (h < 120) rgb = [x, c, 0]
        else if (h < 180) rgb = [0, c, x]
        else if (h < 240) rgb = [0, x, c]
        else if (h < 300) rgb = [x, 0, c]
        else rgb = [c, 0, x]
        return Qt.rgba(rgb[0] + m, rgb[1] + m, rgb[2] + m, alpha)
    }

    function chroma(c) {
        return (Math.max(c.r, c.g, c.b) - Math.min(c.r, c.g, c.b)) * 255
    }

    function recolor(color, source, target) {
        const src = root.toHsl(source), tgt = root.toHsl(target), own = root.toHsl(color)
        if (src[1] < 0.15 || root.chroma(source) < 8) return color
        if (root.hexOf(color) === root.hexOf(source))
            return Qt.rgba(target.r, target.g, target.b, color.a)
        const hueDistance = Math.min(Math.abs(own[0] - src[0]) % 360, 360 - Math.abs(own[0] - src[0]) % 360)
        if (root.chroma(color) < 8 || own[1] < 0.15 || hueDistance > 40) return color
        const l = own[2] <= src[2]
            ? own[2] * tgt[2] / src[2]
            : tgt[2] + (own[2] - src[2]) * (1 - tgt[2]) / (1 - src[2])
        return root.fromHsl(own[0] + tgt[0] - src[0], Math.min(1, own[1] * tgt[1] / src[1]), l, color.a)
    }
}
