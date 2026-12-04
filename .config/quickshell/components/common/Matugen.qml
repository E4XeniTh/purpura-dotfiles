pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// matugen, as the shell sees it (Settings > General > Style). matugen colors
// the terminal, fish and its prompt, mpv, Firefox (Pywalfox), btop and
// hyprtoolkit (Hyprland's own apps) from the accent - in Purpura's own style,
// the accent and its shades on black, or a whole Material palette in one of
// matugen's - and purpura.sh --recolor-live
// runs it (.config/purpura/matugen) whenever the accent changes. Here:
//
//  - the palette style it's run with, whether Firefox gets its colors
//    (through Pywalfox) and whether your own ~/.config/matugen/config.toml
//    runs too - kept in matugensettings.json, which purpura.sh reads; changing
//    one runs it again (Theme.recolorFiles());
//  - the palette it last wrote (~/.local/state/purpura/matugen/palette.json),
//    for the Style page to show;
//  - the accent from the wallpaper: the colors matugen finds in the main
//    monitor's (`matugen image --show-source-colors`), best first, for the
//    Style page to offer - and with Follow wallpaper color on, the best one
//    becomes the accent each time the wallpaper changes. What each monitor
//    shows comes from the wallpaper ($XDG_RUNTIME_DIR/purpura-wallpaper.json,
//    see wallpaper/shell.qml). A monitor showing Purpura's own wallpaper is
//    passed over: that's drawn in the accent already.
//
// shell.qml hands it the main monitor's name (primaryName), which also has it
// made at startup, so Follow wallpaper color works with Settings closed.
Singleton {
    id: root

    // ---------------- the palette style ----------------
    // Purpura's own - the accent and its shades on black, the default
    // (.config/purpura/matugen/purpura.toml) - then matugen's scheme types,
    // closest to the accent first.
    readonly property var types: [
        { value: "purpura", label: "Purpura" },
        { value: "scheme-fidelity", label: "Fidelity" },
        { value: "scheme-content", label: "Content" },
        { value: "scheme-tonal-spot", label: "Tonal Spot" },
        { value: "scheme-vibrant", label: "Vibrant" },
        { value: "scheme-expressive", label: "Expressive" },
        { value: "scheme-rainbow", label: "Rainbow" },
        { value: "scheme-fruit-salad", label: "Fruit Salad" },
        { value: "scheme-neutral", label: "Neutral" },
        { value: "scheme-monochrome", label: "Monochrome" }
    ]

    property string type: "purpura"
    property bool userConfig: true
    property bool followWallpaper: false
    // Firefox in the palette, through Pywalfox (purpura.sh's matugen_firefox).
    property bool firefox: true

    readonly property int typeIndex: Math.max(0, root.types.findIndex(t => t.value === root.type))

    function setType(value) {
        if (value === root.type || !root.types.some(t => t.value === value)) return
        root.type = value
        root.save()
        Theme.recolorFiles()
    }

    function setUserConfig(on) {
        if (on === root.userConfig) return
        root.userConfig = on
        root.save()
        Theme.recolorFiles()
    }

    function setFirefox(on) {
        if (on === root.firefox) return
        root.firefox = on
        root.save()
        // Turned off, Firefox keeps the colors it has.
        if (on) Theme.recolorFiles()
    }

    function setFollowWallpaper(on) {
        if (on === root.followWallpaper) return
        root.followWallpaper = on
        root.save()
        if (on) root.follow()
    }

    function save() {
        settingsFile.setText(JSON.stringify({
            type: root.type,
            userConfig: root.userConfig,
            followWallpaper: root.followWallpaper,
            firefox: root.firefox
        }, null, 2) + "\n")
    }

    FileView {
        id: settingsFile
        path: Quickshell.env("HOME") + "/.config/quickshell/matugensettings.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            let stored = null
            try {
                stored = JSON.parse(settingsFile.text())
            } catch (e) {
            }
            if (!stored || typeof stored !== "object") return
            if (root.types.some(t => t.value === stored.type)) root.type = stored.type
            if (typeof stored.userConfig === "boolean") root.userConfig = stored.userConfig
            if (typeof stored.followWallpaper === "boolean") root.followWallpaper = stored.followWallpaper
            if (typeof stored.firefox === "boolean") root.firefox = stored.firefox
        }
    }

    // ---------------- what's there ----------------
    // Whether matugen is installed, whether there's a browser Pywalfox can
    // theme - Firefox, Waterfox or LibreWolf, installed or as a Flatpak
    // (purpura.sh's PYWALFOX_BROWSERS) - and whether you've a matugen config
    // of your own - asked once, at startup.
    property bool available: false
    property bool hasBrowser: false
    property bool hasUserConfig: false

    Process {
        running: true
        command: ["sh", "-c",
            'command -v matugen >/dev/null && echo matugen; '
            + 'for b in firefox waterfox librewolf; do command -v "$b" >/dev/null && echo browser; done; '
            + 'for a in org.mozilla.firefox net.waterfox.waterfox io.gitlab.librewolf-community; do '
            + '[ -d "/var/lib/flatpak/app/$a" ] || [ -d "${XDG_DATA_HOME:-$HOME/.local/share}/flatpak/app/$a" ] && echo browser; done; '
            + '[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/matugen/config.toml" ] && echo user; true']
        stdout: StdioCollector {
            onStreamFinished: {
                const found = text.split("\n")
                root.hasUserConfig = found.includes("user")
                root.hasBrowser = found.includes("browser")
                root.available = found.includes("matugen")
            }
        }
    }

    // ---------------- the palette written ----------------
    // palette.json's "colors" and "terminal" maps, role -> "#rrggbb"; empty
    // until matugen's run once.
    property var roles: ({})
    property var terminal: ({})

    FileView {
        id: paletteFile
        path: Quickshell.env("HOME") + "/.local/state/purpura/matugen/palette.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const written = JSON.parse(paletteFile.text())
                root.roles = written.colors || {}
                root.terminal = written.terminal || {}
            } catch (e) {
            }
        }
    }

    // ---------------- the accent from the wallpaper ----------------
    // The main monitor's name, from shell.qml.
    property string primaryName: ""

    // What each monitor shows: name -> { file, mode }.
    property var shown: ({})
    // The image the followed monitor is holding back for its color (see
    // Theme.wallpaperFollowed): { monitor, file }, or null.
    property var pending: null

    FileView {
        id: shownFile
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/purpura-wallpaper.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const written = JSON.parse(shownFile.text())
                root.shown = (written && written.monitors) || {}
                root.pending = (written && written.pending) || null
            } catch (e) {
            }
            root.prepare()
        }
    }

    // The main monitor - or, while that shows Purpura's own, the first other
    // monitor (by name) that doesn't - and its image. "" with none.
    readonly property string wallpaperMonitor: {
        const usable = name => {
            const entry = root.shown[name]
            return entry && entry.mode !== "purpura" && typeof entry.file === "string" && entry.file !== ""
        }
        if (root.primaryName !== "" && usable(root.primaryName)) return root.primaryName
        return Object.keys(root.shown).sort().find(usable) || ""
    }
    readonly property string wallpaper: root.wallpaperMonitor !== "" ? root.shown[root.wallpaperMonitor].file : ""

    // The wallpaper holds that monitor's next image back for its color - the
    // main monitor's while nothing shows yet.
    Binding {
        target: Theme
        property: "wallpaperFollowed"
        value: root.available && root.followWallpaper
            ? (root.wallpaperMonitor !== "" ? root.wallpaperMonitor : root.primaryName) : ""
    }

    // The colors matugen finds in it, best first (at most 4), and the image
    // they're from - each as the accent it makes (wallpaperAccent()). Only
    // worked out while something wants them: the Style page (styleShown, set
    // while it's open) or Follow wallpaper color.
    property var wallpaperColors: []
    property string colorsFrom: ""
    property bool styleShown: false
    readonly property bool wanted: root.available && (root.styleShown || root.followWallpaper)
    readonly property bool finding: finder.running

    onWallpaperChanged: root.findColors()
    onWantedChanged: root.findColors()

    function findColors() {
        if (!root.wanted || root.wallpaper === root.colorsFrom) return
        if (root.wallpaper === "") {
            root.wallpaperColors = []
            root.colorsFrom = ""
            return
        }
        // Found before (WallpaperCache.qml keeps them): no need to ask again.
        const cached = WallpaperCache.colorsOf(root.wallpaper)
        if (cached) {
            root.wallpaperColors = root.accentsOf(cached)
            root.colorsFrom = root.wallpaper
            root.known[root.wallpaper] = root.wallpaperColors
            root.follow()
            return
        }
        // One at a time: a newer image waits for the one being read.
        if (finder.running) {
            finder.again = true
            return
        }
        finder.image = root.wallpaper
        finder.command = ["matugen", "image", root.wallpaper, "--show-source-colors",
            "-c", Quickshell.env("HOME") + "/.config/purpura/matugen/config.toml"]
        finder.running = true
    }

    Process {
        id: finder

        property string image: ""
        property bool again: false

        stdout: StdioCollector {
            onStreamFinished: {
                const raw = root.sourceColors(text)
                WallpaperCache.remember(finder.image, raw)
                root.wallpaperColors = root.accentsOf(raw)
                root.colorsFrom = finder.image
                root.known[finder.image] = root.wallpaperColors
                root.follow()
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim() !== "") console.warn("matugen image: " + text.trim())
        }
        onExited: {
            if (!finder.again) return
            finder.again = false
            Qt.callLater(root.findColors)
        }
    }

    // A color from the wallpaper as the accent: lightened to at least
    // wallpaperMinLightness (the Style page's Lightness), as a wallpaper's
    // colors are often too dark to read as one, and otherwise kept inside
    // the sliders' range, like a hex typed in. "" for a grey, which has no
    // hue to go on, or for anything that isn't a color.
    readonly property real wallpaperMinLightness: 0.65

    // matugen's lines as the colors it found, best first.
    function sourceColors(text) {
        const found = []
        for (const line of String(text).split("\n")) {
            const hex = Theme.normalize(line)
            if (hex !== "" && !found.includes(hex)) found.push(hex)
        }
        return found
    }

    // Those as accents (wallpaperAccent()), at most 4.
    function accentsOf(raw) {
        const found = []
        for (const c of raw || []) {
            const hex = root.wallpaperAccent(c)
            if (hex !== "" && !found.includes(hex)) found.push(hex)
        }
        return found.slice(0, 4)
    }

    function wallpaperAccent(hex) {
        if (hex === "") return ""
        const p = Theme.pickerOf(Qt.rgba(parseInt(hex.slice(1, 3), 16) / 255, parseInt(hex.slice(3, 5), 16) / 255,
                                         parseInt(hex.slice(5, 7), 16) / 255, 1))
        if (p.s <= 0.02) return ""
        const s = Math.max(Theme.minSaturation, Math.min(1, p.s))
        const l = Math.max(root.wallpaperMinLightness, Theme.minLightness, Math.min(Theme.maxLightness, p.l))
        return s === p.s && l === p.l ? hex : Theme.hexOf(Theme.pickerColor(p.h, s, l))
    }

    // ---------------- the next image ----------------
    // The colors of images already looked at, by file: a Dynamic wallpaper's
    // come round again.
    property var known: ({})
    property string preparing: ""

    // The followed monitor's holding its next image back: its colors, then
    // the accent and the image fading in together.
    function prepare() {
        const p = root.pending
        if (!root.followWallpaper || !p || typeof p.file !== "string" || p.file === "") return
        if (p.file === root.preparing) return
        if (!root.known[p.file] && WallpaperCache.colorsOf(p.file))
            root.known[p.file] = root.accentsOf(WallpaperCache.colorsOf(p.file))
        if (root.known[p.file]) {
            root.letGo(p.file, root.known[p.file])
            return
        }
        if (preparer.running) return
        root.preparing = p.file
        preparer.command = ["matugen", "image", p.file, "--show-source-colors",
            "-c", Quickshell.env("HOME") + "/.config/purpura/matugen/config.toml"]
        preparer.running = true
    }

    function letGo(file, colors) {
        root.wallpaperColors = colors
        root.colorsFrom = file
        if (colors.length > 0) Theme.set(colors[0])
        Theme.goWallpaper(file)
    }

    Process {
        id: preparer

        stdout: StdioCollector {
            onStreamFinished: {
                const file = root.preparing
                const raw = root.sourceColors(text)
                WallpaperCache.remember(file, raw)
                root.known[file] = root.accentsOf(raw)
                if (root.followWallpaper) root.letGo(file, root.known[file])
                else Theme.goWallpaper(file)
            }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim() !== "") console.warn("matugen image: " + text.trim())
        }
        onExited: {
            root.preparing = ""
            // A newer image may have come up meanwhile.
            Qt.callLater(root.prepare)
        }
    }

    // With Follow wallpaper color on, the best color in it is the accent. A
    // pick that's the accent already does nothing (Theme.set()).
    function follow() {
        if (!root.followWallpaper) return
        if (root.colorsFrom !== root.wallpaper) {
            root.findColors()
            return
        }
        if (root.wallpaperColors.length > 0) Theme.set(root.wallpaperColors[0])
    }
}
