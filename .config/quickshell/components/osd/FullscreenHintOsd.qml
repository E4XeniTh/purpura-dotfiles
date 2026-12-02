import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import "../../Config.js" as Config
import "../common"

// Brief "META + D toggles Dashboard" reminder, shown when the active window
// on the main monitor just entered GENUINE internal fullscreen (META+F11,
// or the app's own - one opening that way gets a workspace of its own, see
// workspace.lua) - the bar (and its dashboard-opening clock button) sits
// behind a fullscreen window there, so this is the one nudge that it's
// still reachable via keybind. Only there: the dashboard only ever opens on
// the main monitor, and the bar's only there, so fullscreen anywhere else
// hides nothing of either.
//
// It sits at the top of the screen, where Bar.qml's floating copy of the
// workspace widget comes up while META's held - and while that's up there,
// it glides down out of its way, just below it, and back up once it's gone.
// So an app going fullscreen by itself has the hint at the top, and META +
// F11 has it below the widget its META brought up.
//
// There's no dedicated reactive "fullscreen" property on Quickshell's
// Hyprland toplevel type (HyprlandToplevel only exposes title/
// activated/urgent/workspace/monitor as live bindable properties - its
// lastIpcObject is a one-shot snapshot, not something that updates on
// its own), so this taps the same raw IPC event stream WorkspaceOsd.qml
// already listens to, filtered down to Hyprland's own documented
// "fullscreen>>0/1" event. That event alone isn't trustworthy enough to
// gate showing on directly, though - reported live as also firing for
// META+W's plain floating toggle, nothing to do with fullscreen at
// all - so every "fullscreen>>1" is treated as just a prompt to go
// re-check the real state via `hyprctl activewindow -j`'s
// fullscreenClient field (see fullscreenCheckProcess below), the same
// 0=none/1=maximized/2=fullscreen/3=both bitmask this repo's own
// fullscreen-tearing window rule in hyprland.lua already relies on -
// only a genuine 2 (real fullscreen, not maximized) actually shows the
// hint.
Scope {
    id: root

    // Settings > General's global UI Scale (UiScale.qml), from shell.qml -
    // multiplied into every window's Config.uiScale below.
    property real shellScale: 1.0

    // Fed in from shell.qml - watched below so the hint disappears the
    // instant Dashboard actually opens instead of leaving it sitting on
    // screen for however long was left on hideTimer, e.g. someone
    // opening Dashboard well before the 2s auto-hide would otherwise
    // fire.
    property var dashboard: null

    // Bar.qml's floatingWidgetOn, from shell.qml: the monitor whose floating
    // workspace widget is up, or "".
    property string floatingWidgetOn: ""

    // The main monitor - Dashboard's primaryMonitor while it's connected,
    // otherwise the first screen, as Bar.qml and LockScreen.qml go by.
    readonly property string effectivePrimaryName: {
        const preferred = root.dashboard ? root.dashboard.primaryMonitor : ""
        if (preferred && Quickshell.screens.some(s => s.name === preferred)) return preferred
        return Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""
    }

    // Settings > General > Shell's "Show fullscreen hint" (ShellSettings.qml),
    // watched the same way WorkspaceOsd.qml watches its own Bar setting.
    FileView {
        id: barSettingsFile
        path: Quickshell.env("HOME") + "/.config/quickshell/barsettings.json"
        watchChanges: true
        onFileChanged: reload()
    }

    readonly property var barSettingsStore: {
        try {
            return JSON.parse(barSettingsFile.text())
        } catch (e) {
            return {}
        }
    }
    readonly property bool showFullscreenHint: root.barSettingsStore.showFullscreenHint !== false

    property string hintMonitorName: ""
    property int showToken: 0
    property int hideToken: 0

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "fullscreen") return
            if (event.data === "1") {
                if (root.showFullscreenHint) fullscreenCheckProcess.running = true
            } else if (event.data === "0") {
                // Exiting fullscreen (any window, any monitor) hides
                // immediately rather than leaving the hint to linger
                // for whatever's left of hideTimer - there's nothing
                // fullscreen left for it to be a reminder about.
                root.hideToken++
            }
        }
    }

    Process {
        id: fullscreenCheckProcess
        command: ["hyprctl", "activewindow", "-j"]

        stdout: StdioCollector {
            id: fullscreenCheckCollector
            onStreamFinished: {
                let parsed = null
                try {
                    parsed = JSON.parse(fullscreenCheckCollector.text)
                } catch (e) {
                    parsed = null
                }
                if (!parsed || parsed.fullscreenClient !== 2) return

                // The window's own monitor, as Hyprland says - else the one
                // Quickshell has for the active window. Only the main one.
                const mon = Hyprland.monitors.values.find(m => m.id === parsed.monitor)
                    || (Hyprland.activeToplevel && Hyprland.activeToplevel.monitor)
                if (!mon || mon.name !== root.effectivePrimaryName) return
                root.hintMonitorName = mon.name
                root.showToken++
            }
        }
    }

    Connections {
        target: root.dashboard
        function onOpenChanged() {
            if (root.dashboard.open) root.hideToken++
        }
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: hintWindow

            property var modelData
            screen: modelData

            // The shell-wide per-screen scale (see Config.uiScale).
            readonly property real uiScale: Config.uiScale(modelData, root.shellScale)

            property bool shouldShow: false

            Connections {
                target: root
                function onShowTokenChanged() {
                    if (root.hintMonitorName !== modelData.name) return
                    hintWindow.shouldShow = true
                    hideTimer.restart()
                }
                function onHideTokenChanged() {
                    hintWindow.shouldShow = false
                    hideTimer.stop()
                }
            }

            Timer {
                id: hideTimer
                interval: 2000
                repeat: false
                onTriggered: hintWindow.shouldShow = false
            }

            visible: hintWindow.shouldShow

            WlrLayershell.namespace: "fullscreen-hint-osd"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            // Top-anchored only (no left/right) - centers horizontally
            // the same way VolumeOsd/WorkspaceOsd do with no explicit
            // horizontal anchor of their own. Its spot is the floating
            // workspace widget's (Bar.qml's dragBar): as tall as the bar,
            // its top gap down from the top of the screen. While that widget's
            // up on this monitor, the hint glides down to the same gap below
            // it - drawn here, in a window tall enough for both spots, rather
            // than by moving the window, which wouldn't glide.
            //
            // exclusiveZone: -1 (not 0) - 0 only means "I don't reserve
            // space myself", it does NOT opt out of being pushed by
            // OTHER surfaces' reserved zones. Bar.qml reserves its own
            // height along the top edge, so at 0 this was still getting
            // shoved down below it. -1 ignores every exclusive zone
            // entirely and just overlays at the requested margin,
            // same as Screenshot.qml's own overlay.
            readonly property real topGap: Config.scaled(10, hintWindow.uiScale)
            readonly property real rowHeight: Config.scaled(Config.barheight, hintWindow.uiScale)
            readonly property bool belowWidget: root.floatingWidgetOn === modelData.name

            anchors.top: true
            margins.top: hintWindow.topGap
            exclusiveZone: -1
            color: "transparent"

            // Purely informational - never wants mouse input, same
            // reasoning as WorkspaceOsd's own click-through mask.
            mask: Region {}

            implicitWidth: hintText.implicitWidth + Config.scaled(32, hintWindow.uiScale)
            implicitHeight: 2 * hintWindow.rowHeight + hintWindow.topGap

            Rectangle {
                width: parent.width
                height: hintWindow.rowHeight
                y: hintWindow.belowWidget ? hintWindow.rowHeight + hintWindow.topGap : 0

                // Quick, and only while it's on screen: one coming up goes
                // straight to where it belongs.
                Behavior on y {
                    enabled: hintWindow.shouldShow
                    NumberAnimation {
                        duration: 140
                        easing.type: Easing.OutCubic
                    }
                }

                color: Config.fillcolor
                border.width: Config.scaled(2, hintWindow.uiScale)
                border.color: Theme.fgcolor
                radius: 0

                Text {
                    id: hintText
                    anchors.centerIn: parent
                    text: "[META + D] Toggle Dashboard"
                    color: Theme.fgcolor
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(26, hintWindow.uiScale)
                    font.bold: true
                }
            }
        }
    }
}
