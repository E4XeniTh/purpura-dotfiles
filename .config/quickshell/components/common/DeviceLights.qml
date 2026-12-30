pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../../Config.js" as Config
import "../settings/ShortcutsKeyboard.js" as KeyboardLayout
import "DeviceLightsLogic.js" as Logic

// The lights of Logitech devices, through Solaar: in the accent (Settings >
// General > Style), and, while META is held, on a keyboard only the keys that
// have a shortcut (Settings > Shortcuts), the rest of the devices in a lighter
// shade. Both are off until turned on, and kept in devicelightssettings.json.
//
// helpers/solaar-lights.py does the talking to the devices and stays running
// while either is on - starting Solaar takes too long to wait for on a key
// press - or while a page with one of the switches is open, to know whether
// there's anything to switch. What it's sent is always all of what's wanted
// (see push()), so a restart picks up where the last one was.
//
// META going down and up comes from purpura.lua (META, HELD there). While the
// wallpaper carousel's open - on META too - every light's in the accent to come
// as it's swapped through (coming), the whole keyboard's included.
//
// Each key can have a hue of its own too, or the accent's lighter shade, picked
// on Settings > Shortcuts and kept in keycolors.json: its border's color there,
// and its light's here.
//
// All of it's there only with Solaar installed and Settings > General > Input's
// "Logitech compatibility (Solaar)" ticked (enabled): otherwise the lights are
// left alone, the keys' borders are their usual ones and they can't be colored
// - what's picked is still kept, for when it's ticked again.
Singleton {
    id: root

    // ---------------- Logitech compatibility ----------------
    property bool solaarInstalled: false
    readonly property bool solaarStartup: {
        try {
            return JSON.parse(peripheralsFile.text()).solaarStartupEnabled !== false
        } catch (e) {
            // No file yet: the setting's default, on.
            return true
        }
    }
    readonly property bool enabled: Config.solaarEnabled && root.solaarInstalled && root.solaarStartup

    // Written by ShellSettings.qml.
    FileView {
        id: peripheralsFile
        path: Quickshell.env("HOME") + "/.config/quickshell/peripheralsettings.json"
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }

    // As the shell starts, and again each time Settings opens: Solaar
    // installed since is found without restarting it.
    function lookForSolaar() {
        solaarCheck.running = false
        solaarCheck.running = true
    }

    Process {
        id: solaarCheck
        running: true
        command: ["sh", "-c", "command -v solaar"]
        onExited: (code) => {
            if (code === 0 && !root.solaarInstalled) root.missing = false
            root.solaarInstalled = code === 0
        }
    }

    onEnabledChanged: {
        if (!root.enabled) root.letGo()
        else if (root.showShortcuts) root.readLayout()
    }

    // ---------------- settings ----------------
    property bool followTheme: false
    property bool showShortcuts: false
    // How much stronger or weaker the lights' red, green and blue are than the
    // colors here, in percent (see DeviceLightsLogic.js): { red, green, blue }.
    // Only with offsets on; they're kept while it's off.
    property bool offsets: false
    property var balance: Logic.parseBalance(null)

    function setFollowTheme(on) {
        root.followTheme = on
        root.save()
    }

    function setShowShortcuts(on) {
        root.showShortcuts = on
        root.save()
    }

    function setOffsets(on) {
        root.offsets = on
        root.save()
    }

    function setBalance(balance) {
        root.balance = Logic.parseBalance(balance)
        root.save()
    }

    function save() {
        settingsFile.setText(JSON.stringify({
            followTheme: root.followTheme,
            showShortcuts: root.showShortcuts,
            offsets: root.offsets,
            balance: root.balance
        }, null, 2) + "\n")
    }

    FileView {
        id: settingsFile
        path: Quickshell.env("HOME") + "/.config/quickshell/devicelightssettings.json"
        blockLoading: true
        // Not there until something's switched on.
        printErrors: false
        onLoaded: {
            try {
                const stored = JSON.parse(settingsFile.text())
                root.followTheme = stored.followTheme === true
                root.showShortcuts = stored.showShortcuts === true
                root.balance = Logic.parseBalance(stored.balance)
                // Saved before there was a switch for them: on if there are any.
                root.offsets = stored.offsets === undefined
                    ? Logic.channels.some(channel => root.balance[channel] !== 0) : stored.offsets === true
            } catch (e) {
            }
        }
    }

    // ---------------- each key's color ----------------
    // Hues by key: its keycode ("code:38"), so it's the same key on any layout
    // and keyboard size, or a mouse button's name ("mouse:272"). None for one
    // that follows the theme, or "lighter" for one that does in its lighter shade.
    property var hues: ({})

    function hasHue(id) {
        return typeof root.hues[id] === "number"
    }

    function isLighter(id) {
        return root.hues[id] === "lighter"
    }

    // As colorful and as dark as the accent can be picked.
    function hueColor(hue) {
        return Theme.pickerColor(hue, 1, Theme.minLightness)
    }

    // One hue for all of them; null has them follow the theme, "lighter" in its
    // lighter shade.
    function setHues(ids, hue) {
        const hues = Object.assign({}, root.hues)
        for (const id of ids) {
            if (hue === null) delete hues[id]
            else if (hue === "lighter") hues[id] = hue
            else hues[id] = Math.round(((hue % 360) + 360) % 360 * 10) / 10 % 360
        }
        root.hues = hues
        huesFile.setText(JSON.stringify(hues, null, 2) + "\n")
    }

    FileView {
        id: huesFile
        path: Quickshell.env("HOME") + "/.config/quickshell/keycolors.json"
        blockLoading: true
        printErrors: false
        onLoaded: root.hues = Logic.parseHues(huesFile.text())
    }

    // ---------------- the helper ----------------
    // Whether the pages with the switches are open (they set these).
    property bool styleShown: false
    property bool shortcutsShown: false
    // Over the lock screen, META held shows nothing.
    property bool locked: false

    // What was found: [{ name, kind, perKey }].
    property var devices: []
    readonly property bool hasLights: root.enabled && root.devices.length > 0
    readonly property bool hasKeyboard: root.enabled && root.devices.some(d => d.kind === "keyboard")
    // Solaar's library can't be used: not tried again until Solaar's looked
    // for again and found where it wasn't.
    property bool missing: false
    // Down after it went away by itself, until the retry.
    property bool resting: false

    readonly property bool wanted: root.enabled && !root.missing
        && (root.followTheme || root.showShortcuts || root.styleShown || root.shortcutsShown)

    Process {
        id: helper
        running: root.wanted && !root.resting
        command: ["python3", "-B", Quickshell.env("HOME") + "/.config/quickshell/helpers/solaar-lights.py"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: (line) => {
                try {
                    const found = JSON.parse(line).devices
                    if (Array.isArray(found)) root.devices = found
                } catch (e) {
                }
            }
        }
        onStarted: {
            root.sent = ""
            root.push()
        }
        onExited: (code) => {
            if (code === 3) root.missing = true
            else if (root.wanted) root.resting = true
        }
    }

    Timer {
        interval: 5000
        running: root.resting
        onTriggered: root.resting = false
    }

    property string sent: ""

    // Colors go out with the balance on them, if it's on.
    function push() {
        if (!helper.running) return
        const light = hex => root.offsets ? Logic.balanced(hex, root.balance) : hex
        const color = root.ahead !== "" ? root.ahead : root.settledColor
        const state = { theme: root.followTheme && color !== "" ? light(color) : null, held: root.held }
        if (state.theme !== null && color !== root.settledColor) state.passing = true
        if (root.held) {
            const accent = color !== "" ? color : Theme.hexOf(Theme.picked)
            state.shade = light(Logic.heldShade(accent))
            state.keys = {}
            const lighter = light(Logic.heldShade(accent, Logic.keyWhite))
            for (const code of Logic.boundCodes(root.binds, root.keys, KeyboardLayout.lockedKeySyms)) {
                const id = "code:" + code
                state.keys[code] = root.hasHue(id) ? light(Theme.hexOf(root.hueColor(root.hues[id])))
                    : root.isLighter(id) ? lighter : light(accent)
            }
        }
        const line = JSON.stringify(state)
        if (line === root.sent) return
        root.sent = line
        helper.write(line + "\n")
    }

    onFollowThemeChanged: root.push()
    onBalanceChanged: root.push()
    onOffsetsChanged: root.push()

    // ---------------- the theme ----------------
    // The accent once it's picked and faded to, not each step of the way. Empty
    // for the first moment, while the one saved may not have been read yet -
    // or the devices would start out in the installed one.
    property string settledColor: ""
    readonly property string pickedColor: Theme.savedHex !== "" ? Theme.savedHex : Theme.hexOf(Theme.installed)
    onPickedColorChanged: settleTimer.restart()
    Component.onCompleted: settleTimer.start()

    Timer {
        id: settleTimer
        interval: Theme.fadeMs
        onTriggered: {
            if (root.settledColor === root.pickedColor) return
            root.settledColor = root.pickedColor
            if (root.coming === "" && root.ahead === root.settledColor) root.ahead = ""
            root.push()
        }
    }

    // The accent to come while the wallpaper carousel's open
    // (WallpaperCarousel.qml sets it), "" while it isn't.
    property string coming: ""
    // That, which the lights are in at once instead of the settled one - and
    // stay in once it's closed, until that's caught up: a wallpaper only just
    // swapped to sets the accent a moment after.
    property string ahead: ""

    onComingChanged: {
        if (root.coming !== "") {
            aheadTimer.stop()
            // The shortcuts' lights are for the next time META's pressed: it
            // may be let go a little after the carousel's closed.
            holdTimer.stop()
            const lit = root.held
            root.held = false
            root.ahead = root.coming
            if (lit) root.push()
        } else if (root.ahead === root.settledColor) {
            root.ahead = ""
        } else {
            aheadTimer.restart()
        }
    }

    // It never came.
    Timer {
        id: aheadTimer
        interval: 5000
        onTriggered: root.ahead = ""
    }

    // At once, then as fast as the devices take them.
    onAheadChanged: {
        if (paceTimer.running) {
            paceTimer.again = true
        } else {
            root.push()
            paceTimer.restart()
        }
    }

    Timer {
        id: paceTimer
        property bool again: false
        interval: 50
        onTriggered: {
            if (!paceTimer.again) return
            paceTimer.again = false
            root.push()
            paceTimer.restart()
        }
    }

    // ---------------- META held ----------------
    property bool held: false
    property var binds: []

    function letGo() {
        holdTimer.stop()
        if (!root.held) return
        root.held = false
        root.push()
    }

    onLockedChanged: if (root.locked) root.letGo()
    onShowShortcutsChanged: {
        if (root.showShortcuts) root.readLayout()
        else root.letGo()
    }

    // The binds are read again each time, while the timer runs: whatever's
    // bound by then.
    function press() {
        if (!root.enabled || !root.showShortcuts || root.locked || root.coming !== "") return
        bindsProcess.running = true
        holdTimer.restart()
    }

    // Long enough that a combo typed quickly doesn't flash.
    Timer {
        id: holdTimer
        interval: 150
        onTriggered: {
            root.held = true
            root.push()
        }
    }

    // A release gone astray (the session switched away, say).
    Timer {
        interval: 120000
        running: root.held
        onTriggered: root.letGo()
    }

    Process {
        id: bindsProcess
        command: ["hyprctl", "binds", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.binds = JSON.parse(text)
                } catch (e) {
                    return
                }
                // Slower than the timer: put right.
                if (root.held) root.push()
            }
        }
    }

    Connections {
        target: Hyprland

        function onRawEvent(event) {
            if (event.name === "custom") {
                const data = String(event.data)
                if (data === "purpura-meta,down") root.press()
                else if (data === "purpura-meta,up") root.letGo()
            } else if (root.showShortcuts && (event.name === "activelayout" || event.name === "configreloaded")) {
                layoutTimer.restart()
            }
        }
    }

    // ---------------- which key a bind is on ----------------
    // By the layout Hyprland binds by, as ShortcutSettings.qml reads it for the
    // keyboard it draws (see ShortcutsKeyboard.js).
    property var layoutSyms: ({})
    readonly property var keys: KeyboardLayout.layout(100, root.layoutSyms, ({}))
    property string keymapArgs: ""

    function readLayout() {
        if (!root.enabled) return
        layoutProcess.running = false
        layoutProcess.running = true
    }

    Timer {
        id: layoutTimer
        interval: 100
        onTriggered: root.readLayout()
    }

    Process {
        id: layoutProcess
        command: ["sh", "-c", "hyprctl getoption input:resolve_binds_by_sym -j; printf '\\n\\036\\n'; hyprctl devices -j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parts = text.split("\x1e")
                    const keyboards = JSON.parse(parts[1]).keyboards || []
                    const layout = KeyboardLayout.bindLayout(keyboards.find(k => k.main) || keyboards[0],
                        JSON.parse(parts[0]).bool === true)
                    const args = JSON.stringify(layout)
                    if (!layout.layout || args === root.keymapArgs) return
                    root.keymapArgs = args
                    keymapProcess.running = false
                    keymapProcess.command = KeyboardLayout.compileCommand(layout)
                    keymapProcess.running = true
                } catch (e) {
                }
            }
        }
    }

    Process {
        id: keymapProcess
        stdout: StdioCollector {
            onStreamFinished: {
                const syms = KeyboardLayout.parseKeymap(text)
                if (Object.keys(syms).length > 0) root.layoutSyms = syms
            }
        }
    }
}
