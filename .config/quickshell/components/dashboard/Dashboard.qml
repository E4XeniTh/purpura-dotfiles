import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Io
import Quickshell.Hyprland
import Qt5Compat.GraphicalEffects
import QtQuick
import "../../Config.js" as Config
import "../common"
import "../power"
import "SolaarParse.js" as SolaarParse

// Dashboard dropdown, toggled from the avatar button in Bar.qml. Uses the
// same two-phase stretch-then-drop animation as Tray.qml's context menu.
// dashBox is fully opaque; each section inside sits in its own DashCard.
//
// Sizing rule: dashWidth/columnHeight scale with the screen, and every
// section within is a fraction of *available* space (container size minus
// its own padding/spacing), so fractions on the same axis always sum to
// 1.0 with no leftover/overflow. Everything else (fonts, icons, borders,
// spacing) scales with uiScale, the shell-wide per-screen factor
// (Config.uiScale, 1.0 at 1920x1080) - see dashWindow below.
Scope {
    id: root

    // Settings > General's global UI Scale (UiScale.qml), from shell.qml -
    // multiplied into every window's Config.uiScale below.
    property real shellScale: 1.0

    property bool open: false
    property var screen: null

    // Both this window and SettingsScreen.qml's are large-ish
    // WlrLayer.Overlay surfaces that visually collide if both are up at
    // once (SettingsScreen's own full-screen dim covers this one
    // entirely) - opening one now explicitly closes the other instead of
    // leaving that an unintentional z-order accident, matching the
    // Settings button's own existing root.close()-then-open pattern.
    // Guarded on root.open specifically (not settingsScreen.open) so
    // this can't ping-pong: SettingsScreen's own symmetric handler only
    // fires when ITS open flips true, and setting its open to false from
    // here never satisfies that guard.
    onOpenChanged: {
        if (root.open && root.settingsScreen) {
            root.settingsScreen.open = false
        }
    }

    // Set from shell.qml, so the power/settings buttons below can call
    // these directly instead of round-tripping through `qs ipc call` to
    // talk to another component in the very same process. Lock is
    // reached through PowerMenu now (see its own Lock Screen action),
    // not from here directly.
    property var powerMenu: null
    property var settingsScreen: null

    // Shared across every screen's dashWindow (see below) - each one is
    // its own instance of everything nested inside it, including its own
    // ScreenSettings, so state that needs to affect *other* screens
    // (identify overlays, which monitor is "primary") has to live up
    // here instead of on whichever ScreenSettings instance the user
    // actually clicked. Bar.qml reads primaryMonitor too (via the
    // `dashboard` instance shell.qml passes it), to decide which
    // screen's bar shows the tray.
    property bool identifying: false

    // What Settings > Display calls each monitor, for Identify's labels.
    AliasStore {
        id: monitorNames
        file: "monitoraliases.json"
    }

    property string primaryMonitor: "DP-1"

    // primaryMonitor defaults to a hardcoded output name until
    // savedPrimaryProcess below loads the one Set Default saved (the
    // "__primary" key in monitors.json, see ScreenSettings.qml's
    // setDefault()), so on a machine that's never had its primary
    // explicitly set and saved (double-click a display in Screen
    // Settings, then Set Default) it can
    // easily point at a name nothing is actually connected to - a
    // laptop with only eDP-1 is exactly this case, since "DP-1" doesn't
    // exist on it at all. Same "resolve to whichever screen is actually
    // there" fallback Bar.qml's own effectivePrimaryName already uses
    // for the bar's own visibility - BrightnessControl.qml reads this
    // instead of root.primaryMonitor directly for the same reason,
    // otherwise it silently targets a monitor that can never report
    // brightness support and just stays hidden forever on such a
    // machine.
    // The screen object for effectivePrimaryMonitor() - where META+D and the
    // dashboard IPC calls open the dashboard, as they carry no click position.
    function primaryScreen() {
        const name = root.effectivePrimaryMonitor()
        return Quickshell.screens.find(s => s.name === name) || Quickshell.screens[0]
    }

    function effectivePrimaryMonitor() {
        if (root.primaryMonitor && Quickshell.screens.some(s => s.name === root.primaryMonitor)) return root.primaryMonitor
        return Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""
    }

    // Same reasoning, for the currently-selected audio sink/source (see
    // AudioSettings.qml) - VolumeOsd.qml (instantiated separately in
    // shell.qml) needs to know which device was last explicitly picked
    // too, since Quickshell.Services.Pipewire's own defaultAudioSink
    // doesn't reliably update live after switching.
    property var audioSelectedSinkId: null
    property var audioSelectedSourceId: null

    // ---------------- Monitor brightness (DDC/CI + brightnessctl) ----------------
    // Lifted up here rather than living on each screen's own
    // ScreenSettings instance - brightness is a property of the
    // physical monitor, not of whichever screen's dashboard happens to
    // be open, and a single shared detection also means ddcutil/
    // brightnessctl only ever get probed once instead of once per
    // connected screen. ScreenSettings.qml reaches these through its own
    // dashboardRoot property (see how it's instantiated below).
    //
    // name -> I2C bus number, ddcutil-controllable monitors only (see
    // ddcDetectProcess below for how this is built).
    property var ddcBusNumbers: ({})
    // True if `brightnessctl -m` found a usable backlight device at all
    // - laptops report one for their internal panel, ddcutil can't see
    // it (no DDC/CI over eDP), desktops with no backlight device get
    // nothing here and brightnessctl is never used.
    property bool hasBrightnessctlDevice: false
    // 0-100, last known value per monitor name, from whichever of the
    // two backends actually controls it.
    property var liveBrightness: ({})
    // Staged edits - Screen Settings' per-card sliders write here,
    // read back through brightnessFor()/supportsBrightness() below, and
    // stay purely local until Apply actually flushes them. Deliberately
    // NOT shared with Bar.qml's BrightnessControl (see
    // barBrightnessOverride below) - it used to be, and dragging Screen
    // Settings' own slider made the bar widget immediately show the
    // not-yet-applied value as if it had already taken effect, even
    // though nothing had actually been sent to the monitor yet.
    property var pendingBrightness: ({})

    // BrightnessControl's own equivalent of pendingBrightness above -
    // kept entirely separate so dragging/scrolling the bar widget (which
    // debounces into a real apply a moment later, see applyBrightnessFor)
    // never gets confused with Screen Settings' still-unapplied staged
    // edits, and vice versa.
    property var barBrightnessOverride: ({})

    function barBrightnessFor(name) {
        if (root.barBrightnessOverride[name] !== undefined) return root.barBrightnessOverride[name]
        if (root.liveBrightness[name] !== undefined) return root.liveBrightness[name]
        return 50
    }

    function setBarBrightness(name, value) {
        const updated = Object.assign({}, root.barBrightnessOverride)
        updated[name] = value
        root.barBrightnessOverride = updated
    }

    // Whether the two detect Processes below have completed at least
    // once since the last detectBrightnessControllers() call - false
    // for the (usually brief, but real - ddcutil talks to actual I2C
    // hardware) window right after startup/a re-detect, during which
    // supportsBrightness() can't yet be trusted either way. Bar.qml's
    // BrightnessControl shows a "detecting..." placeholder instead of
    // hiding itself while this is false, rather than assuming
    // unsupported and popping in later.
    property bool ddcDetectDone: false
    property bool brightnessctlDetectDone: false
    readonly property bool brightnessDetectionDone: root.ddcDetectDone && root.brightnessctlDetectDone

    // eDP/LVDS/DSI are the standard Linux DRM connector types for a
    // laptop's own built-in panel (eDP by far the most common on modern
    // hardware, LVDS/DSI covering older/rarer ones) - external monitors
    // are never connected through any of these, only through cabled
    // types like DP-*/HDMI-A-*. This is the one case ddcutil
    // structurally can't reach at all (no DDC/CI channel over an
    // internal panel's connection the way there is over an external
    // monitor's cable), which is exactly the case brightnessctl exists
    // for - broadened from eDP-only, which still left some real laptop
    // panels unmatched.
    function controlsViaBrightnessctl(name) {
        return root.hasBrightnessctlDevice && /^(eDP|LVDS|DSI)/i.test(name)
    }

    function brightnessFor(name) {
        if (root.pendingBrightness[name] !== undefined) return root.pendingBrightness[name]
        if (root.liveBrightness[name] !== undefined) return root.liveBrightness[name]
        return 50
    }

    // brightnessctl checked first, ddcutil only as the fallback - a
    // monitor is either the laptop's own internal panel (brightnessctl,
    // never visible to ddcutil at all) or an external one (ddcutil,
    // never something brightnessctl's single backlight device
    // controls), so this is never actually ambiguous in practice, but
    // brightnessctl is the cheaper/more direct path when it does apply.
    function supportsBrightness(name) {
        return root.controlsViaBrightnessctl(name) || root.ddcBusNumbers[name] !== undefined
    }

    function setPendingBrightness(name, value) {
        const updated = Object.assign({}, root.pendingBrightness)
        updated[name] = value
        root.pendingBrightness = updated
    }

    function detectBrightnessControllers() {
        root.ddcDetectDone = false
        root.brightnessctlDetectDone = false
        ddcDetectProcess.running = false
        ddcDetectProcess.running = true
        brightnessctlDetectProcess.running = false
        brightnessctlDetectProcess.running = true
    }

    // Queried one at a time, not all in parallel - ddcutil talks to real
    // I2C hardware, and overlapping queries against the same/adjacent
    // buses are a common source of ddcutil timeouts/errors.
    property var brightnessQueryQueue: []

    function queueBrightnessQueries() {
        const names = new Set(Object.keys(root.ddcBusNumbers))
        if (root.hasBrightnessctlDevice) {
            for (const s of Quickshell.screens) {
                if (/^eDP/i.test(s.name)) names.add(s.name)
            }
        }
        root.brightnessQueryQueue = Array.from(names)
        root.runNextBrightnessQuery()
    }

    function runNextBrightnessQuery() {
        if (root.brightnessQueryQueue.length === 0) return
        const name = root.brightnessQueryQueue[0]
        if (root.controlsViaBrightnessctl(name)) {
            brightnessctlGetProcess.currentName = name
            brightnessctlGetProcess.running = false
            brightnessctlGetProcess.running = true
        } else {
            ddcGetProcess.currentName = name
            ddcGetProcess.command = ["ddcutil", "--bus", String(root.ddcBusNumbers[name]), "getvcp", "10", "--brief"]
            ddcGetProcess.running = false
            ddcGetProcess.running = true
        }
    }

    // Flushes whichever of pendingBrightness/barBrightnessOverride has a
    // staged value for each given monitor name (Bar.qml's debounced
    // widget calls this with a single name, reading from
    // barBrightnessOverride; Screen Settings' own Apply flushes every
    // monitor staged in pendingBrightness at once via applyBrightness()
    // below) - both are cleared for a name the moment it's actually
    // applied, since liveBrightness is the one shared, authoritative
    // value both consumers fall back to afterwards.
    function applyBrightnessFor(names) {
        const ddcCommands = []
        const updatedLive = Object.assign({}, root.liveBrightness)
        const updatedPending = Object.assign({}, root.pendingBrightness)
        const updatedBarOverride = Object.assign({}, root.barBrightnessOverride)

        for (const name of names) {
            const value = root.pendingBrightness[name] !== undefined
                ? root.pendingBrightness[name]
                : root.barBrightnessOverride[name]
            if (value === undefined) continue

            if (root.controlsViaBrightnessctl(name)) {
                brightnessctlSetProcess.command = ["brightnessctl", "set", value + "%"]
                brightnessctlSetProcess.running = false
                brightnessctlSetProcess.running = true
            } else if (root.ddcBusNumbers[name] !== undefined) {
                // --noverify skips ddcutil's default post-write readback
                // that confirms the value actually took - roughly halves
                // the round-trip, and we don't need it since the UI
                // already optimistically assumes success (liveBrightness
                // is updated below regardless).
                ddcCommands.push(`ddcutil --bus ${root.ddcBusNumbers[name]} --noverify setvcp 10 ${value}`)
            }

            updatedLive[name] = value
            delete updatedPending[name]
            delete updatedBarOverride[name]
        }

        root.liveBrightness = updatedLive
        root.pendingBrightness = updatedPending
        root.barBrightnessOverride = updatedBarOverride

        if (ddcCommands.length > 0) {
            ddcApplyProcess.command = ["sh", "-c", ddcCommands.join(" ; ")]
            ddcApplyProcess.running = false
            ddcApplyProcess.running = true
        }
    }

    // Screen Settings' own Apply button - flushes every monitor currently
    // staged in pendingBrightness at once.
    function applyBrightness() {
        root.applyBrightnessFor(Object.keys(root.pendingBrightness))
    }

    Process {
        id: ddcDetectProcess
        command: ["ddcutil", "detect"]

        // Not set from the stdout/stderr collectors below - if ddcutil
        // isn't installed at all, the process fails to even start and
        // Quickshell never touches either stdio parser at all (confirmed
        // in Quickshell's own Process::onErrorOccurred, which only emits
        // runningChanged() for QProcess::FailedToStart), which left this
        // permanently stuck undetected the first time this shipped.
        // running transitions back to false on every path - normal exit,
        // manual stop, or failed-to-start - so this is the one signal
        // that's actually guaranteed to fire.
        onRunningChanged: if (!running) root.ddcDetectDone = true

        stdout: StdioCollector {
            onStreamFinished: {
                // Each block (one per detected display) contains both an
                // "I2C bus: /dev/i2c-N" line and a "DRM connector:"/
                // "DRM_connector:" line (separator varies by ddcutil
                // version, confirmed live) - captures the bus number
                // when seen, then attaches it to the connector name once
                // that line follows. "Invalid display" blocks (a monitor
                // that doesn't support DDC/CI at all, e.g. a TV) are
                // skipped entirely rather than mapped, since ddcutil can
                // never actually talk to them anyway.
                const map = {}
                let currentBus = null
                let skipBlock = false
                for (const line of text.split("\n")) {
                    if (/^Invalid display/.test(line)) {
                        currentBus = null
                        skipBlock = true
                        continue
                    }
                    if (/^Display \d+/.test(line)) {
                        currentBus = null
                        skipBlock = false
                        continue
                    }
                    if (skipBlock) continue

                    const busMatch = line.match(/I2C bus:\s*\/dev\/i2c-(\d+)/)
                    if (busMatch) {
                        currentBus = parseInt(busMatch[1], 10)
                        continue
                    }
                    const connectorMatch = line.match(/DRM[ _]connector:\s*card\d+-(.+)$/)
                    if (connectorMatch && currentBus !== null) {
                        map[connectorMatch[1].trim()] = currentBus
                    }
                }
                root.ddcBusNumbers = map
                root.queueBrightnessQueries()
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.length > 0) {
                    console.warn("Dashboard: ddcutil detect error(s) (brightness sliders may not work):\n" + text)
                }
            }
        }
    }

    Process {
        id: ddcGetProcess
        property string currentName: ""
        command: ["true"]

        stdout: StdioCollector {
            onStreamFinished: {
                const match = text.match(/VCP\s+10\s+C\s+(\d+)/)
                if (match) {
                    const updated = Object.assign({}, root.liveBrightness)
                    updated[ddcGetProcess.currentName] = Math.max(0, Math.min(100, parseInt(match[1], 10)))
                    root.liveBrightness = updated
                }
                root.brightnessQueryQueue = root.brightnessQueryQueue.slice(1)
                root.runNextBrightnessQuery()
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.length > 0) {
                    console.warn("Dashboard: ddcutil getvcp error for " + ddcGetProcess.currentName + ":\n" + text)
                }
            }
        }
    }

    Process {
        id: ddcApplyProcess
        command: ["true"]

        stdout: StdioCollector {
            onStreamFinished: {
                if (text.length > 0) {
                    console.log("Dashboard: ddcutil setvcp reply:\n" + text)
                }
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.length > 0) {
                    console.warn("Dashboard: ddcutil setvcp error(s):\n" + text)
                }
            }
        }
    }

    // `brightnessctl -m` machine-readable output is
    // "<device>,<class>,<current>,<percent>%,<max>" - the percent field
    // is already computed for us, no raw/max division needed the way
    // ddcutil's getvcp reply requires.
    Process {
        id: brightnessctlDetectProcess
        command: ["brightnessctl", "-m"]

        // See ddcDetectProcess's identical onRunningChanged above - the
        // only signal actually guaranteed to fire if brightnessctl isn't
        // installed at all.
        onRunningChanged: if (!running) root.brightnessctlDetectDone = true

        stdout: StdioCollector {
            onStreamFinished: {
                root.hasBrightnessctlDevice = /^[^,]+,backlight,/m.test(text)
                root.queueBrightnessQueries()
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.length > 0) {
                    console.warn("Dashboard: brightnessctl detect error(s) (laptop panel brightness may not work):\n" + text)
                }
            }
        }
    }

    Process {
        id: brightnessctlGetProcess
        property string currentName: ""
        command: ["brightnessctl", "-m"]

        stdout: StdioCollector {
            onStreamFinished: {
                const match = text.match(/,backlight,\d+,(\d+)%,/)
                if (match) {
                    const updated = Object.assign({}, root.liveBrightness)
                    updated[brightnessctlGetProcess.currentName] = Math.max(0, Math.min(100, parseInt(match[1], 10)))
                    root.liveBrightness = updated
                }
                root.brightnessQueryQueue = root.brightnessQueryQueue.slice(1)
                root.runNextBrightnessQuery()
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.length > 0) {
                    console.warn("Dashboard: brightnessctl get error:\n" + text)
                }
            }
        }
    }

    Process {
        id: brightnessctlSetProcess
        command: ["true"]

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.length > 0) {
                    console.warn("Dashboard: brightnessctl set error(s):\n" + text)
                }
            }
        }
    }

    // ---------------- Solaar (Logitech Unifying/Bolt peripherals) ----------------
    // Lives up here rather than on Settings > Connections (NetworkSettings.qml)
    // - a full `solaar show` walks every HID++ feature on every paired
    // peripheral (seconds, not milliseconds), so one shared poll beats
    // one per page that shows the devices. Settings > Connections polls it
    // often while it's open (NetworkSettings.qml); otherwise it's asked once
    // as the shell starts and every 5 minutes while nothing's open (see
    // solaarBackgroundTimer), so Connections has the devices from the first
    // time it opens.
    //
    // refreshSolaar() is the single choke point Config.solaarEnabled
    // gates, so the `solaar` binary is never even invoked
    // once while integration is turned off, not just "run but ignored".
    property var solaarDevices: []
    // Whether a `solaar show` has finished since startup - or failed to
    // start at all (not installed), which is just as final.
    property bool solaarLoaded: false

    // How often Connections asks Solaar while it's open, in seconds - picked
    // in the Solaar entry's details, kept in solaarsettings.json.
    readonly property var solaarIntervals: [5, 10, 15, 30, 60]
    property int solaarIntervalWritten: 0
    readonly property int solaarInterval: {
        if (root.solaarIntervalWritten > 0) return root.solaarIntervalWritten
        try {
            const stored = JSON.parse(solaarSettingsFile.text()).interval
            if (root.solaarIntervals.indexOf(stored) !== -1) return stored
        } catch (e) {}
        return 15
    }

    function setSolaarInterval(seconds) {
        if (root.solaarIntervals.indexOf(seconds) === -1) return
        root.solaarIntervalWritten = seconds
        solaarSettingsFile.setText(JSON.stringify({ interval: seconds }, null, 2) + "\n")
    }

    FileView {
        id: solaarSettingsFile
        path: Quickshell.env("HOME") + "/.config/quickshell/solaarsettings.json"
        blockLoading: true
        // A fresh install has no file yet - that's just the default.
        printErrors: false
    }

    // Neither the dashboard nor Settings is open.
    readonly property bool nothingOpen: !root.open && !(root.settingsScreen && root.settingsScreen.open)

    Timer {
        id: solaarBackgroundTimer
        interval: 5 * 60 * 1000
        repeat: true
        running: root.nothingOpen
        onTriggered: root.refreshSolaar()
    }

    // The first ask, a little after the shell starts rather than in the
    // middle of everything else starting.
    Timer {
        interval: 10000
        running: true
        onTriggered: root.refreshSolaar()
    }

    function refreshSolaar() {
        if (!Config.solaarEnabled) return
        // Skip instead of killing-and-restarting if a poll is already
        // in flight - `solaar show` genuinely takes real seconds (it
        // reads every HID++ feature table live off each device), and
        // this is called every few seconds while Connections is open.
        // Restarting unconditionally meant reopening the panel a couple of times in a row could kill the
        // in-progress poll before it ever finished and produced a
        // result, over and over - which looked like Solaar devices
        // "never" showing up rather than just being slow.
        if (solaarProcess.running) return
        solaarProcess.running = true
    }

    // `solaar show`'s human-readable dump, read by SolaarParse.js (see there
    // for its format): each peripheral with a battery, plus its kind, serial,
    // firmware and the like for Settings > Connections. If solaar isn't
    // installed, this command fails and solaarDevices simply stays empty.
    Process {
        id: solaarProcess
        command: ["solaar", "show"]

        // After the devices are read (Quickshell ends the stream first), and
        // also when it couldn't start at all.
        onRunningChanged: if (!running) root.solaarLoaded = true

        stdout: StdioCollector {
            onStreamFinished: root.solaarDevices = SolaarParse.parse(text)
        }

        stderr: StdioCollector {
            onStreamFinished: {
                if (text.length > 0) {
                    console.warn("Dashboard: solaar show error(s):\n" + text)
                }
            }
        }
    }

    function close() {
        open = false
        screen = null
    }

    // ---------------- a power action waiting ----------------
    // The power menu's delayed action (components/power/PowerTimer.qml, set
    // by right-clicking a power menu button): shown in a small window under
    // the dashboard while it waits, as the dashboard finishes opening,
    // with an X that cancels it.
    readonly property var powerTimer: root.powerMenu ? root.powerMenu.timer : null
    readonly property bool powerTimerActive: !!root.powerTimer && root.powerTimer.active

    function toggle(screen_) {
        if (open && screen === screen_) {
            close()
        } else {
            open = true
            screen = screen_
        }
    }

    // Probes ddcutil/brightnessctl once, eagerly, rather than waiting
    // for a Screen Settings panel to open - Bar.qml's BrightnessControl
    // widget needs a live brightness reading from the moment the bar
    // itself appears.
    Component.onCompleted: {
        root.detectBrightnessControllers()
        savedPrimaryProcess.running = true
    }

    // Restores the primary monitor Set Default saved (monitors.json's
    // "__primary" key, see ScreenSettings.qml's setDefault()) - once, at
    // startup only. A double-click later in the session is live-only
    // until Set Default, same as every other Screen Settings edit, so
    // this never re-reads and overrides it. Missing file/key just
    // leaves the hardcoded default above in place.
    Process {
        id: savedPrimaryProcess
        command: ["cat", Quickshell.env("HOME") + "/.config/quickshell/monitors.json"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const saved = JSON.parse(text).__primary
                    if (typeof saved === "string" && saved !== "") root.primaryMonitor = saved
                } catch (e) {}
            }
        }
    }

    IpcHandler {
        target: "dashboard"

        // A keybind/IPC call carries no click position, so there's no
        // "which screen was clicked" the way there is from Bar.qml's
        // clock button - this just always targets the primary screen.
        function toggle(): void { root.toggle(root.primaryScreen()) }
        function show(): void {
            root.open = true
            root.screen = root.primaryScreen()
        }
        function hide(): void { root.close() }
    }

    GlobalShortcut {
        name: "dashboard"
        onPressed: {
            // Same "no click position, always the primary screen" logic
            // as IpcHandler's own toggle() above.
            root.toggle(root.primaryScreen())
        }
    }

    // Whether the focused window is in real fullscreen, and which monitor
    // it's on (system/FullscreenState.qml, from shell.qml - one check shared
    // with the bar, the notifications and the updater) - so dashWindow below
    // can ignore the bar's reserved exclusive zone (and sit flush at the true
    // top of that screen) while the bar itself is hidden behind a fullscreen
    // client anyway, rather than leaving a bar-height gap at the top for
    // nothing.
    property var fullscreenState: null
    readonly property bool activeIsFullscreen: !!root.fullscreenState && root.fullscreenState.activeIsFullscreen
    readonly property string fullscreenMonitorName: root.fullscreenState ? root.fullscreenState.monitorName : ""

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: dashWindow

            property var modelData
            screen: modelData

            // Everything sized in plain pixels below (fonts, icons,
            // borders, spacing) is written at its 1920x1080 value and
            // multiplied by this - the shell-wide per-screen scale, see
            // Config.uiScale.
            property real uiScale: Config.uiScale(modelData, root.shellScale)

            // Base size: 0.42/0.46 of a 1920x1080 screen (a little
            // taller than the 800x460 this was first tuned at), times
            // uiScale like everything inside it - so on any screen the
            // frame and its contents grow together, and a 21:9 screen
            // gets the same box rather than a stretched-wide one. 0.46
            // was bumped from 0.43 so the clock/Now Playing cards (and
            // the center column's system monitor filler, which absorbs
            // the rest) have more room before their own text stops
            // fitting. Weather/calendar were already the right size at
            // the old 0.43 base though, so they still size off
            // originalColumnHeight below - only clock (and the two
            // right-column cards, and the center filler) actually absorb
            // the extra room this bump adds.
            property real dashWidth: 1920 * 0.42 * uiScale
            property real columnHeight: 1080 * 0.46 * uiScale
            property real originalColumnHeight: 1080 * 0.43 * uiScale

            readonly property bool ignoresBarPadding: root.activeIsFullscreen && root.fullscreenMonitorName === modelData.name

            // Open here: every screen has its own dashboard, made once, but
            // only the one it's open on is shown - the system monitor and the
            // visualizer below run only then, not on every screen all along.
            readonly property bool shownHere: root.open && root.screen === modelData

            visible: dashWindow.shownHere

            WlrLayershell.namespace: "dashboard"
            WlrLayershell.layer: WlrLayer.Overlay

            // -1 (ignore every exclusive zone, including the bar's own
            // reservation) only while a fullscreen client is genuinely
            // occupying this exact screen - the bar is hidden behind it
            // either way, so there's nothing to leave a bar-height gap
            // for. 0 normally, same as always (pushed below the bar's
            // own reserved zone by the compositor, same as
            // Dashboard.qml's own topOffset elsewhere relies on).
            exclusiveZone: dashWindow.ignoresBarPadding ? -1 : 0

            // Anchoring only the top edge (no left/right) lets the
            // compositor center the window on that axis natively, instead
            // of us computing screen-width math.
            anchors {
                top: true
            }

            margins {
                // Bar's own top margin (10) + height (48) - border width
                // (2), so this window's top edge lands on the bar's bottom
                // border instead of leaving a gap or a seam. While
                // ignoresBarPadding, there's no auto-push to land on top
                // of, so this is measured from the true screen edge
                // instead - Bar's own top margin (10, scaled), so the
                // dashboard sits roughly where the bar's own top edge
                // would be rather than flush against the very corner.
                top: Config.scaled(dashWindow.ignoresBarPadding ? 10 : 4, dashWindow.uiScale)
            }

            implicitWidth: dashWidth
            implicitHeight: Math.max(dashContent.height, 1)

            color: "transparent"

            Rectangle {
                id: dashBox

                anchors.horizontalCenter: parent.horizontalCenter

                width: 0
                height: Config.scaled(2, dashWindow.uiScale)

                // Fully opaque - each section below sits on top of this in
                // its own DashCard.
                color: Config.fillcolor

                states: [

                    State {
                        name: "horizontal"

                        PropertyChanges {
                            target: dashBox

                            width: dashWidth
                            height: Config.scaled(2, dashWindow.uiScale)
                        }
                    },

                    State {
                        name: "open"

                        PropertyChanges {
                            target: dashBox

                            width: dashWidth
                            height: Math.max(dashContent.height, 1)
                        }
                    }

                ]

                transitions: [

                    Transition {

                        NumberAnimation {

                            properties: "width,height"

                            duration: 300

                            easing.type: Easing.OutCubic

                        }

                    }

                ]

                Item {
                    id: contentMask

                    anchors.fill: parent
                    clip: true

                    Row {
                        id: dashContent

                        width: dashWidth

                        topPadding: Config.scaled(16, dashWindow.uiScale)
                        bottomPadding: Config.scaled(16, dashWindow.uiScale)
                        leftPadding: Config.scaled(16, dashWindow.uiScale)
                        rightPadding: Config.scaled(16, dashWindow.uiScale)
                        spacing: Config.scaled(16, dashWindow.uiScale)

                        // Space actually left for the 3 columns once outer
                        // padding and the 2 inter-column gaps are removed.
                        // Column width fractions below sum to 1.0 against
                        // this, not against the raw dashWidth.
                        readonly property real availableWidth: width - leftPadding - rightPadding - 2 * spacing

                        // ---------------- LEFT COLUMN ----------------
                        Column {
                            id: leftColumn

                            width: dashContent.availableWidth * 0.35
                            height: columnHeight
                            spacing: Config.scaled(10, dashWindow.uiScale)

                            // top left: large numerical clock. Absorbs
                            // whatever's left of the (bumped) columnHeight
                            // after weather/calendar below take their
                            // fixed, pre-bump share - same "filler soaks
                            // up the extra room" pattern the center
                            // column's system monitor slot already uses,
                            // so the clock (not weather/calendar, which
                            // were already the right size) is what grows.
                            // Forward-references weatherCard/calendarCard,
                            // declared further down - property bindings
                            // resolve by id regardless of declaration
                            // order, so this doesn't need to move.
                            DashCard {
                                uiScale: dashWindow.uiScale
                                width: parent.width
                                height: columnHeight - weatherCard.height - calendarCard.height - 2 * parent.spacing

                                Clock {
                                    anchors.centerIn: parent
                                    font.family: Config.fontfamily
                                    font.pixelSize: Math.min(parent.height, parent.width) * 0.6
                                    color: Theme.fgcolor
                                }
                            }

                            // middle left: current weather (wttr.in, no API
                            // key needed - refreshes every 15 min). Weather
                            // itself handles its own click-to-toggle fade
                            // between current conditions and a 3-day
                            // forecast, no separate panel involved. Sized
                            // off originalColumnHeight (the pre-bump
                            // base), not columnHeight - this was already
                            // the right size, so it doesn't grow just
                            // because the clock above needs more room.
                            DashCard {
                                id: weatherCard
                                uiScale: dashWindow.uiScale
                                width: parent.width
                                height: (originalColumnHeight - 2 * parent.spacing) * 0.3

                                Weather {
                                    anchors.fill: parent
                                    uiScale: dashWindow.uiScale
                                }
                            }

                            // bottom left: calendar. Same originalColumnHeight
                            // basis as weather above.
                            DashCard {
                                id: calendarCard
                                uiScale: dashWindow.uiScale
                                width: parent.width
                                height: (originalColumnHeight - 2 * parent.spacing) * 0.5

                                Calendar {
                                    anchors.fill: parent
                                    anchors.margins: Config.scaled(8, dashWindow.uiScale)
                                    anchors.topMargin: Config.scaled(12, dashWindow.uiScale)
                                    uiScale: dashWindow.uiScale
                                    dashboardOpen: root.open
                                }
                            }
                        }

                        // --------------- CENTER COLUMN ----------------
                        Column {
                            id: centerColumn

                            width: dashContent.availableWidth * 0.30
                            height: columnHeight
                            spacing: Config.scaled(10, dashWindow.uiScale)
                            // Square, but never taller than its share of
                            // the column's height budget.

                            // top center: hostname/user greeting
                            DashCard {
                                id: greetingtext
                                uiScale: dashWindow.uiScale
                                width: parent.width
                                height: Config.scaled(32, dashWindow.uiScale)

                                property string hostname: ""

                                // One-shot, not periodic - the machine's
                                // hostname doesn't change at runtime.
                                Process {
                                    running: true
                                    command: ["hostnamectl", "hostname"]

                                    stdout: SplitParser {
                                        onRead: (line) => {
                                            if (line.trim().length > 0) {
                                                greetingtext.hostname = line.trim()
                                            }
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent

                                    text: Quickshell.env("USER") + "@" + (greetingtext.hostname.length > 0 ? greetingtext.hostname : "...")

                                    color: Theme.fgcolor
                                    font.family: Config.fontfamily
                                    font.pixelSize: Config.scaled(16, dashWindow.uiScale)

                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }

                            Rectangle {
                                id: avatarbox
                                width: parent.width
                                height: parent.width
                                color: "transparent"

                                DashCard {
                                    uiScale: dashWindow.uiScale
                                    anchors.centerIn: parent
                                    width: parent.width
                                    height: parent.height

                                    // The avatar (Settings > General >
                                    // Style > Avatar: ~/.face unless
                                    // another's picked), following the
                                    // accent the way it says.
                                    AvatarImage {
                                        anchors.fill: parent
                                        anchors.margins: Config.scaled(2, dashWindow.uiScale)

                                        // Decoded at twice the size it's
                                        // drawn at (for a HiDPI screen), not
                                        // the picture's own - a photo can be
                                        // thousands of pixels across - once
                                        // it has that size.
                                        sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
                                        source: width > 0 && height > 0 ? Avatar.imageUrl : ""
                                        asynchronous: true
                                        fillMode: Image.PreserveAspectCrop
                                        clip: true
                                    }
                                }
                            }

                            // CPU/GPU/VRAM/RAM usage meters. Absorbs
                            // whatever height the fixed-size siblings
                            // above/below don't use, same as the empty
                            // filler this replaced. Moved back here from
                            // the right column now that its compact
                            // label+tags-on-one-row layout comfortably
                            // fits this slot after all. Same lazy-Loader
                            // treatment as NowPlaying in the right column -
                            // a wrong shell-tool assumption in
                            // SystemMonitor.qml only blanks this card
                            // instead of breaking the whole shell.
                            DashCard {
                                uiScale: dashWindow.uiScale
                                width: parent.width
                                height: columnHeight - greetingtext.height - avatarbox.height - powerrow.height - parent.spacing * 3

                                Loader {
                                    id: systemMonitorLoader
                                    anchors.fill: parent
                                    anchors.margins: Config.scaled(12, dashWindow.uiScale)

                                    source: "SystemMonitor.qml"
                                }

                                Binding {
                                    target: systemMonitorLoader.item
                                    property: "uiScale"
                                    value: dashWindow.uiScale
                                    when: systemMonitorLoader.item !== null
                                }

                                // Its readings (each a process, twice a
                                // second) only while it's shown - kept,
                                // rather than unloaded, so it opens with the
                                // last of them rather than blank.
                                Binding {
                                    target: systemMonitorLoader.item
                                    property: "active"
                                    value: dashWindow.shownHere
                                    when: systemMonitorLoader.item !== null
                                }
                            }

                            // Power/Settings - two wide buttons, same
                            // style this row always used before Lock
                            // briefly lived here too (Lock is now the
                            // last option inside PowerMenu.qml instead).
                            // Settings dims every screen (like
                            // LockScreen) and opens the fullscreen tabbed
                            // Sound/Network/Bluetooth/Display screen -
                            // see SettingsScreen.qml.
                            Rectangle {
                                id: powerrow
                                width: parent.width
                                height: Config.scaled(48, dashWindow.uiScale)
                                color: "transparent"

                                Row {
                                    anchors.centerIn: parent
                                    spacing: powerrow.width / 11

                                    DashCard {
                                        uiScale: dashWindow.uiScale
                                        width: powerrow.width / 2.2
                                        height: powerrow.height
                                        color: mouseAreaPower.containsMouse ? Theme.fgcolorhover : Config.fillcolor

                                        IconImage {
                                            id: powerIcon
                                            // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                                            visible: false
                                            anchors.centerIn: parent
                                            implicitSize: Config.scaled(36, dashWindow.uiScale)
                                            source: Quickshell.iconPath("system-shutdown-symbolic")
                                        }

                                        ColorOverlay {
                                            anchors.fill: powerIcon
                                            source: powerIcon
                                            color: Theme.fgcolor
                                        }

                                        MouseArea {
                                            id: mouseAreaPower
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                root.close()
                                                if (root.powerMenu) {
                                                    root.powerMenu.open = true
                                                }
                                            }
                                        }
                                    }

                                    DashCard {
                                        uiScale: dashWindow.uiScale
                                        width: powerrow.width / 2.2
                                        height: powerrow.height
                                        color: mouseAreaSettings.containsMouse ? Theme.fgcolorhover : Config.fillcolor

                                        IconImage {
                                            id: settingsIcon
                                            // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                                            visible: false
                                            anchors.centerIn: parent
                                            implicitSize: Config.scaled(36, dashWindow.uiScale)
                                            source: Quickshell.iconPath("preferences-system-symbolic")
                                        }

                                        ColorOverlay {
                                            anchors.fill: settingsIcon
                                            source: settingsIcon
                                            color: Theme.fgcolor
                                        }

                                        MouseArea {
                                            id: mouseAreaSettings
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            onClicked: {
                                                root.close()
                                                if (root.settingsScreen) {
                                                    root.settingsScreen.open = true
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ---------------- RIGHT COLUMN ----------------
                        // Now playing (2/3) + Cava audio visualizer
                        // (1/3). System monitor moved out to the center
                        // column's filler slot - its compact label+tags-
                        // on-one-row layout fits there comfortably now,
                        // freeing this column back up for Cava.
                        Column {
                            id: rightColumn

                            width: dashContent.availableWidth * 0.35
                            height: columnHeight
                            spacing: Config.scaled(10, dashWindow.uiScale)

                            // Now playing. Loaded lazily by path (not
                            // instantiated directly) so a wrong MPRIS API
                            // guess only blanks this card instead of
                            // breaking the whole shell - verify this one
                            // live.
                            DashCard {
                                uiScale: dashWindow.uiScale
                                width: parent.width
                                height: (columnHeight - parent.spacing) * (2 / 3)

                                Loader {
                                    id: nowPlayingLoader
                                    anchors.fill: parent
                                    anchors.margins: Config.scaled(12, dashWindow.uiScale)

                                    source: "NowPlaying.qml"
                                }

                                // A one-time onLoaded assignment freezes at whatever
                                // uiScale happened to be when the Loader finished (which
                                // can be before dashWindow.uiScale settles to its final
                                // value) - a live Binding keeps it tracking afterwards.
                                Binding {
                                    target: nowPlayingLoader.item
                                    property: "uiScale"
                                    value: dashWindow.uiScale
                                    when: nowPlayingLoader.item !== null
                                }
                            }

                            // Audio visualizer (cava), same lazy-Loader
                            // treatment as NowPlaying above - a wrong
                            // cava/pipewire assumption only blanks this
                            // card instead of the whole shell. Loaded only
                            // while the dashboard's shown here: its helper
                            // sends ~86 frames a second, silence included,
                            // and one ran for every screen's dashboard all
                            // the time.
                            DashCard {
                                uiScale: dashWindow.uiScale
                                width: parent.width
                                height: (columnHeight - parent.spacing) * (1 / 3)

                                Loader {
                                    id: cavaLoader
                                    anchors.fill: parent
                                    anchors.margins: Config.scaled(10, dashWindow.uiScale)

                                    active: dashWindow.shownHere
                                    source: "Cava.qml"
                                }

                                Binding {
                                    target: cavaLoader.item
                                    property: "uiScale"
                                    value: dashWindow.uiScale
                                    when: cavaLoader.item !== null
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    anchors.fill: parent

                    color: "transparent"

                    border.width: Config.scaled(2, dashWindow.uiScale)
                    border.color: Theme.fgcolor

                    radius: 0

                    z: 10
                }
            }

            // Set once the opening below is nearly done (its width, then half
            // its height - see dashSettledTimer) - the waiting power action's
            // window waits for it.
            property bool nearlyOpen: false

            onVisibleChanged: {
                dashWindow.nearlyOpen = false
                dashSettledTimer.stop()
                if (visible) {
                    dashBox.width = 0
                    dashBox.height = Config.scaled(4, dashWindow.uiScale)

                    dashBox.state = "horizontal"
                    dashOpenTimer.start()
                }
            }

            Timer {
                id: dashOpenTimer

                // Must match the transition's duration above, so phase 1
                // (width) fully finishes before phase 2 (height) starts.
                interval: 300
                repeat: false

                onTriggered: {
                    dashBox.state = "open"
                    dashSettledTimer.start()
                }
            }

            // Half the height phase: its OutCubic easing has the box 7/8 open
            // by then, so the countdown's own opening (150ms + 150ms) has its
            // line drawn just as the dashboard finishes, rather than starting
            // after a still-looking last stretch.
            Timer {
                id: dashSettledTimer
                interval: 150
                repeat: false
                onTriggered: dashWindow.nearlyOpen = true
            }

            // Invisible, full-screen click catcher that closes the
            // dashboard on an outside click - including a click on another
            // window, not just bare desktop. Per the wlr-layer-shell spec,
            // Background/Bottom render below regular windows while
            // Top/Overlay render above them, so this has to sit on
            // WlrLayer.Top (same as Bar.qml's default) to actually see
            // clicks over a normal window - Bottom would only ever catch
            // clicks on bare desktop. It still sits below this window's own
            // WlrLayer.Overlay, so the dashboard itself is unaffected.
            PanelWindow {
                screen: modelData
                visible: root.open && root.screen === modelData

                WlrLayershell.namespace: "dashboard-catcher"
                WlrLayershell.layer: WlrLayer.Top

                exclusiveZone: -1

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }

                color: "transparent"

                MouseArea {
                    anchors.fill: parent
                    onClicked: root.close()
                }
            }

            // A waiting power action (see powerTimer), centred under the
            // dashboard and opening like it, twice as fast.
            PanelWindow {
                id: powerTimerWindow
                screen: modelData

                readonly property real uiScale: dashWindow.uiScale
                readonly property real boxWidth: Config.scaled(260, powerTimerWindow.uiScale)

                visible: root.open && root.screen === modelData && dashWindow.nearlyOpen && root.powerTimerActive

                WlrLayershell.namespace: "dashboard-powertimer"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                exclusiveZone: dashWindow.ignoresBarPadding ? -1 : 0

                anchors { top: true }
                margins {
                    top: Config.scaled(dashWindow.ignoresBarPadding ? 10 : 4, powerTimerWindow.uiScale)
                        + dashWindow.implicitHeight + Config.scaled(8, powerTimerWindow.uiScale)
                }

                implicitWidth: powerTimerWindow.boxWidth
                implicitHeight: Math.max(powerTimerCountdown.implicitHeight, 1)
                color: "transparent"

                Rectangle {
                    id: powerTimerBox
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 0
                    height: Config.scaled(2, powerTimerWindow.uiScale)
                    color: Config.fillcolor
                    border.width: Config.scaled(2, powerTimerWindow.uiScale)
                    border.color: Config.fgcolorred
                    clip: true

                    states: [
                        State {
                            name: "horizontal"
                            PropertyChanges { target: powerTimerBox; width: powerTimerWindow.boxWidth; height: Config.scaled(2, powerTimerWindow.uiScale) }
                        },
                        State {
                            name: "open"
                            PropertyChanges { target: powerTimerBox; width: powerTimerWindow.boxWidth; height: Math.max(powerTimerCountdown.implicitHeight, 1) }
                        }
                    ]
                    transitions: Transition {
                        NumberAnimation { properties: "width,height"; duration: 150; easing.type: Easing.OutCubic }
                    }

                    PowerTimerCountdown {
                        id: powerTimerCountdown
                        width: powerTimerWindow.boxWidth
                        timer: root.powerTimer
                        uiScale: powerTimerWindow.uiScale
                        closable: true
                    }
                }

                onVisibleChanged: {
                    if (!visible) return
                    powerTimerBox.state = ""
                    powerTimerBox.width = 0
                    powerTimerBox.height = Config.scaled(2, powerTimerWindow.uiScale)
                    powerTimerBox.state = "horizontal"
                    powerTimerOpenTimer.restart()
                }

                Timer {
                    id: powerTimerOpenTimer
                    interval: 150
                    onTriggered: powerTimerBox.state = "open"
                }
            }
        }
    }

    // Identify overlay for ScreenSettings' Identify button - a name
    // label on every screen at once, for 3 seconds. A genuinely separate
    // per-screen Variants (not nested inside the dashWindow one above),
    // driven by the shared root.identifying, so it isn't limited to
    // whichever single screen's dashWindow the user actually clicked
    // Identify from. Can only show on a screen this compositor is
    // actually driving, so a monitor currently deactivated in Screen
    // settings has nothing to show this on.
    //
    // A small centered DashCard-style box rather than a fullscreen
    // window - a fullscreen layer-shell surface occupies its full input
    // region even with nothing but a MouseArea-free Text inside, so it
    // was blocking clicks to everything underneath it for the whole 3
    // seconds. No anchors at all (not even one edge) so the compositor
    // centers it on both axes, same trick Dashboard/SettingsPanel use
    // for horizontal-only centering. Click-through on top of that
    // (mask: Region {}) - even this small a window still ate clicks
    // landing inside its own bounds otherwise, same fix as
    // WorkspaceOsd.qml/VolumeOsd.qml.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: identifyWindow

            property var modelData
            screen: modelData
            visible: root.identifying

            readonly property real uiScale: Config.uiScale(modelData, root.shellScale)

            WlrLayershell.namespace: "screen-identify"
            WlrLayershell.layer: WlrLayer.Overlay

            exclusiveZone: 0
            mask: Region {}

            implicitWidth: Config.scaled(320, identifyWindow.uiScale)
            implicitHeight: Config.scaled(160, identifyWindow.uiScale)

            color: "transparent"

            DashCard {
                id: identifyCard

                anchors.fill: parent
                uiScale: identifyWindow.uiScale

                readonly property string port: modelData ? modelData.name : ""
                readonly property string given: monitorNames.name(port, port)

                // The name it's been given in Settings > Display, with the
                // port under it - or just the port.
                Column {
                    anchors.centerIn: parent
                    width: parent.width - Config.scaled(24, identifyWindow.uiScale)
                    spacing: Config.scaled(4, identifyWindow.uiScale)

                    Text {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: identifyCard.given
                        textFormat: Text.PlainText
                        color: Theme.fgcolor
                        font.family: Config.fontfamily
                        font.pixelSize: Config.scaled(identifyCard.given !== identifyCard.port ? 36 : 48, identifyWindow.uiScale)
                        font.bold: true
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        visible: identifyCard.given !== identifyCard.port
                        horizontalAlignment: Text.AlignHCenter
                        text: identifyCard.port
                        color: Theme.fgcolorhint
                        font.family: Config.fontfamily
                        font.pixelSize: Config.scaled(20, identifyWindow.uiScale)
                        font.bold: true
                    }
                }
            }
        }
    }
}
