import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "../common/HyprlandEvents.js" as HyprlandEvents

// Whether the focused window is in real fullscreen - the whole monitor
// (Hyprland's internal mode 2), not maximized - on a workspace its monitor is
// showing, and which monitor that is. The bar hides for it, and the
// dashboard, the notifications and the updater drop the bar's room while it's
// so. One check for all four (shell.qml hands this to each), rather than four
// of them, each asking hyprctl at every event Hyprland sends.
//
// Asked of hyprctl rather than taken from an event's own data: Quickshell's
// toplevels say nothing of fullscreen, and "fullscreen>>1" also comes for a
// window being maximized. And asked at every event that can change it, not
// just "fullscreen": switching workspaces (or the focus) away from a
// fullscreen window brings no "fullscreen" event of its own - that window's
// flag hasn't changed, only which workspace is shown - so going by those alone
// left a fullscreen app counted on a workspace switched away from it. The
// events HyprlandEvents.js calls quiet never change it - a title changing,
// above all, which some apps do many times a second. An event that comes while
// a check is out has it asked again once that's back, so the last of a burst
// always counts.
//
// The focused window alone isn't enough, though: switched from a fullscreen
// game's workspace to an empty-looking one, Hyprland can still hand back the
// game as the active window - nothing there takes the focus from it (an X11
// app's tray icons leave xembedsniproxy's window, which never takes the focus,
// on whichever workspace was on view when it started - see purpura.lua) - and
// the bar stayed hidden on a monitor showing nothing at all. So the monitors
// are asked too, in the same check, and the window only counts while its
// workspace is the one its monitor shows (or the special workspace open over
// it). The monitor's name comes from there as well, rather than from
// Quickshell's focused window, so both are from the same moment.
Scope {
    id: root

    property bool activeIsFullscreen: false
    property string monitorName: ""

    // HyprlandEvents.quiet()'s memory of the focused window.
    readonly property var seen: ({})
    property bool again: false

    function check() {
        if (checkProcess.running) {
            root.again = true
            return
        }
        checkProcess.running = true
    }

    // The monitor a fullscreen `win` (hyprctl activewindow -j) covers, from
    // `monitors` (hyprctl monitors -j): its own, while that's showing its
    // workspace - or null, for a window that isn't in real fullscreen, has no
    // workspace on screen, or isn't there at all ("{}" with nothing focused).
    function coveredMonitor(win, monitors) {
        if (!win || win.fullscreenClient !== 2 || !win.workspace || !Array.isArray(monitors)) return null
        const mon = monitors.find(m => m && m.id === win.monitor)
        if (!mon) return null
        const ws = win.workspace.id
        const shown = (mon.activeWorkspace && mon.activeWorkspace.id === ws)
            || (mon.specialWorkspace && mon.specialWorkspace.id === ws)
        return shown ? mon : null
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (HyprlandEvents.quiet(event, root.seen)) return
            root.check()
        }
    }

    Process {
        id: checkProcess
        // Both answers in one JSON object; a hyprctl that answers with
        // anything else fails the parse below, which counts as not fullscreen.
        command: ["sh", "-c",
            "printf '{\"window\":'; hyprctl activewindow -j; printf ',\"monitors\":'; hyprctl monitors -j; printf '}'"]

        onRunningChanged: {
            if (checkProcess.running || !root.again) return
            root.again = false
            Qt.callLater(root.check)
        }

        stdout: StdioCollector {
            id: collector
            onStreamFinished: {
                let parsed = null
                try {
                    parsed = JSON.parse(collector.text)
                } catch (e) {
                    parsed = null
                }
                const mon = parsed ? root.coveredMonitor(parsed.window, parsed.monitors) : null
                root.activeIsFullscreen = !!mon
                root.monitorName = mon ? String(mon.name || "") : ""
            }
        }
    }

    // A shell started (or reloaded) over a fullscreen window counts it from the
    // start, not from the next event.
    Component.onCompleted: root.check()
}
