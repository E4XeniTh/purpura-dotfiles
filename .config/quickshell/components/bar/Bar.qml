import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick
import Qt5Compat.GraphicalEffects
import "../../Config.js" as Config
import "../common"

Scope {
    id: root

    // Settings > General's global UI Scale (UiScale.qml), from shell.qml -
    // multiplied into every window's Config.uiScale below.
    property real shellScale: 1.0

    // PowerMenu/LockScreen are separate files with their own IpcHandler-
    // driven state now (no more shared *State.qml singleton to read), so
    // shell.qml passes these down from the actual PowerMenu/LockScreen
    // instances it creates.
    property bool locked: false
    property bool powerMenuOpen: false

    // Settings and the screenshot picker are open (SettingsScreen.qml's
    // open, Screenshot.qml's active), from shell.qml too. Neither hides the
    // bar, but the floating workspace widget keeps off the primary under
    // them, as under the lock screen and the power menu (dragBar's covered).
    property bool settingsOpen: false
    property bool screenshotActive: false

    // The monitor whose floating workspace widget is up (seen, not just put
    // on screen see-through), or "" - for FullscreenHintOsd.qml, which moves
    // down out of its way meanwhile. Set by each dragBar below; it's only ever
    // up on one monitor at a time, the cursor's.
    property string floatingWidgetOn: ""

    // Re-checks fullscreen state right as the bar is about to reappear -
    // nothing else re-triggers the check just because the lock screen
    // closed (no new "fullscreen" IPC event fires for a window that was
    // already fullscreen going into the lock), so without this the bar's
    // visible binding below could act on a stale activeIsFullscreen from
    // before the lock.
    onLockedChanged: {
        if (!root.locked && root.fullscreenState) root.fullscreenState.check()
    }

    // Dashboard/Notification instances, also passed down from shell.qml -
    // clicking their buttons below calls straight into these rather than
    // spawning a `qs ipc call` subprocess to talk to another component in
    // this very same process.
    property var dashboard: null
    property var notification: null
    property var updater: null

    // EdgeGaps.qml: Hyprland's edge padding, which the bar keeps to so that
    // its ends line up with windows.
    property var edgeGaps: null

    // General > Shell settings (ShellSettings.qml) - watched directly rather
    // than routed through Dashboard.qml's object tree, same convention
    // WorkspaceRow.qml/WorkspaceOsd.qml already use for their own Bar
    // settings (showSingleWorkspaceMonitors/showEmptyWidget/showEmptyOsd).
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

    readonly property bool showBrightnessControl: root.barSettingsStore.showBrightnessControl !== false
    readonly property bool showUpdater: root.barSettingsStore.showUpdater !== false

    // dashboard.primaryMonitor defaults to a hardcoded output name
    // ("DP-1") and isn't persisted to disk, so it can point at a screen
    // that doesn't exist at all on this machine/session (e.g. the same
    // config used on a laptop with only eDP-1) - without this, the bar
    // would then be invisible on every single screen. Falls back to
    // whatever screen shows up first instead of disappearing entirely.
    //
    // Compared by name, not object identity. A previous version of this
    // fallback compared modelData against Quickshell.screens[0] by
    // reference, and the bar started disappearing on every monitor
    // change instead of just when the real primary was missing - most
    // likely Quickshell.screens handing out fresh QtObjects whenever the
    // monitor set changes, making any previously-captured reference go
    // stale. `.name` is the only thing that's safe to compare here.
    readonly property bool primaryMonitorConnected: root.dashboard
        ? Quickshell.screens.some(s => s.name === root.dashboard.primaryMonitor)
        : true

    readonly property string effectivePrimaryName: root.primaryMonitorConnected
        ? (root.dashboard ? root.dashboard.primaryMonitor : "")
        : (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : "")

    // Whether the focused window is in real fullscreen, and which monitor
    // it's on (system/FullscreenState.qml, from shell.qml - one check shared
    // with the dashboard, the notifications and the updater). Normally
    // redundant - Hyprland's own layer stacking already visually occludes a
    // "top"-layer bar behind a genuine fullscreen client - but unlocking out
    // of LockScreen doesn't reliably restore that occlusion even when the
    // fullscreened app is still there, so the bar needs its own explicit
    // check rather than relying on the compositor to keep hiding it.
    property var fullscreenState: null
    readonly property bool activeIsFullscreen: !!root.fullscreenState && root.fullscreenState.activeIsFullscreen
    readonly property string fullscreenMonitorName: root.fullscreenState ? root.fullscreenState.monitorName : ""

    // Tells the dropdown console to close, as it can't show without the bar.
    readonly property bool hiddenOnPrimary: root.locked || root.powerMenuOpen
        || (root.activeIsFullscreen && root.fullscreenMonitorName === root.effectivePrimaryName)

    // Falls back to a sane default until hyprctl responds
    Variants {
        model: Quickshell.screens
        PanelWindow {
            // Double-click a display in Screen settings to mark it
            // primary - the whole bar (tray, clock, notification button)
            // only shows there, not just the tray. root.dashboard is the
            // actual Dashboard.qml instance (passed down from
            // shell.qml), whose primaryMonitor is itself shared across
            // every screen's dashWindow - see that file for why it has
            // to be.
            visible: !root.locked && !root.powerMenuOpen && !(root.activeIsFullscreen && root.fullscreenMonitorName === modelData.name) && (root.dashboard ? modelData.name === root.effectivePrimaryName : true)
            id: bar
            property var modelData
            screen: modelData

            // The shell-wide per-screen scale (see Config.uiScale), so
            // every element below tracks this screen's own resolution
            // instead of assuming a fixed one.
            readonly property real uiScale: Config.uiScale(modelData, root.shellScale)

            // Every button on the bar is this tall. Fixed rather than taken
            // from a label's height: that depends on the font, which qt6ct
            // (or any platform theme) can change for text with no family
            // of its own, like the clock's.
            readonly property real buttonHeight: Config.scaled(34, bar.uiScale)
            // How far the bar's first box (the tray) and last (the bell) sit
            // from its ends: as far as every button sits from its top and
            // bottom, so they're framed evenly.
            readonly property real edgeInset: (bar.implicitHeight - bar.buttonHeight) / 2

            // Explicit (every other panel in this shell sets one too) so
            // Screenshot.qml can find this exact surface via `hyprctl
            // layers -j` and make it right-click-selectable like a
            // window - it never shows up in `hyprctl clients -j` at all,
            // being a layer-shell surface rather than a toplevel window.
            WlrLayershell.namespace: "bar"

            anchors {
                top: true
                left: true
                right: true
            }
            margins {
                top: root.edgeGaps ? root.edgeGaps.top : 10
                left: root.edgeGaps ? root.edgeGaps.left : 10
                right: root.edgeGaps ? root.edgeGaps.right : 10
            }
            implicitHeight: Config.scaled(Config.barheight, bar.uiScale)
            // Transparent window; the visible bar is the Rectangle below.
            // This lets us draw a border without fighting the window's
            // own background compositing.
            color: "transparent"
            Rectangle {
                anchors.fill: parent
                color: Config.fillcolor
                radius: 0
                border.width: Config.scaled(2, bar.uiScale)
                border.color: Theme.fgcolor

                // Left-clicking anywhere on the bar closes an open tray
                // menu (or the volume widget's own playback-picker menu) -
                // a TapHandler rather than a MouseArea so it doesn't
                // compete with (or block) the clock/notification/tray/
                // volume sub-widgets' own MouseAreas for the click; it
                // just passively observes the same event they get, the
                // same coexistence pattern HoverHandler already uses
                // elsewhere in this shell. Right-clicks are left alone
                // entirely (TapHandler's own default acceptedButtons is
                // Qt.LeftButton only) specifically so right-clicking a
                // tray icon/the volume widget to OPEN its own menu can
                // never race this into closing that same menu right back.
                TapHandler {
                    onTapped: {
                        trayItem.closeMenu()
                        volumeControl.closeMenu()
                    }
                }

                Tray {
                    id: trayItem
                    uiScale: bar.uiScale
                    border.width: Config.scaled(2, bar.uiScale)
                    border.color: Theme.fgcolor
                    width: trayWidth < 16 ? 0 : trayWidth + Config.scaled(16, bar.uiScale)
                    implicitHeight: bar.buttonHeight
                    anchors.leftMargin: bar.edgeInset
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    screen: modelData
                    isPrimary: root.dashboard ? modelData.name === root.effectivePrimaryName : true
                }

                // See WorkspaceRow.qml - sits to the left of the clock
                // (the dashboard-open button), as tall as the bar's
                // buttons. rightMargin is the usual 10px inset plus 32px of
                // deliberate extra breathing room before the dashboard
                // button specifically.
                WorkspaceRow {
                    id: workspaceRow
                    uiScale: bar.uiScale
                    screenName: modelData ? modelData.name : ""
                    sendsDropTargets: bar.visible
                    height: bar.buttonHeight
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: clockCard.left
                    anchors.rightMargin: Config.scaled(10 + 32, bar.uiScale)
                }

                // Sits centered in the 42px gap above (10 base inset +
                // 32 deliberate breathing room) between workspaceRow and
                // the dashboard-open button - full bar height rather
                // than the shorter 60%-height ones WorkspaceRow.qml
                // draws between its own monitor groups, so this one
                // reads as a stronger divider between the two.
                Rectangle {
                    id: workspaceDashboardSeparator
                    width: Config.scaled(12, bar.uiScale)
                    height: Config.scaled(2, bar.uiScale)
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: clockCard.left
                    anchors.rightMargin: Config.scaled(15, bar.uiScale)
                    color: Theme.fgcolor
                }

                Rectangle {
                    id: clockCard
                    anchors.centerIn: parent
                    width: clock.implicitWidth + Config.scaled(16, bar.uiScale)
                    height: bar.buttonHeight
                    border.width: Config.scaled(2, bar.uiScale)
                    // Red while a power action waits to run (the power menu's
                    // timer, see components/power/PowerTimer.qml).
                    border.color: root.dashboard && root.dashboard.powerTimerActive ? Config.fgcolorred : Theme.fgcolor
                    color: clockmouseArea.containsMouse ? Theme.fgcolorhover : "transparent"
                    Clock {
                        id: clock
                        uiScale: bar.uiScale
                        anchors.centerIn: parent
                    }

                    MouseArea {
                        id: clockmouseArea
                        hoverEnabled: true
                        anchors.fill: parent
                        onClicked: {
                            if (root.dashboard) {
                                root.dashboard.toggle(modelData)
                            }
                        }
                    }

                    Rectangle {
                        id: workspaceDashboardSeparatorR
                        width: Config.scaled(12, bar.uiScale)
                        height: Config.scaled(2, bar.uiScale)
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: clockCard.right
                        anchors.leftMargin: Config.scaled(16, bar.uiScale)
                        color: Theme.fgcolor
                    }
                }

                VolumeControl {
                    id: volumeControl
                    uiScale: bar.uiScale
                    dashboard: root.dashboard
                    screen: modelData
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: clockCard.right
                    anchors.leftMargin: Config.scaled(10 + 32, bar.uiScale)
                }

                // Hides itself entirely (BrightnessControl.qml's own
                // visible/width/height) when the currently-targeted
                // monitor has no brightness control at all - nothing
                // here needs to react to that, the gap after
                // volumeControl just doesn't open up.
                BrightnessControl {
                    id: brightnessControl
                    uiScale: bar.uiScale
                    dashboard: root.dashboard
                    screen: modelData
                    showBrightnessControl: root.showBrightnessControl
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: volumeControl.right
                    anchors.leftMargin: Config.scaled(10, bar.uiScale)
                }

                // Hides itself entirely (BatteryControl.qml's own
                // visible/width/height) on a desktop with no real
                // system battery - nothing here needs to react to that,
                // the gap after brightnessControl just doesn't open up.
                BatteryControl {
                    id: batteryControl
                    uiScale: bar.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: brightnessControl.right
                    anchors.leftMargin: Config.scaled(10, bar.uiScale)
                }

                // Hides itself entirely when "Show Updater Widget" (Settings >
                // General > Updater) is off - same visible/width/height-to-0
                // convention BrightnessControl.qml/BatteryControl.qml use
                // for their own conditional hiding, just inlined here
                // rather than in a dedicated component since this button
                // has no hardware-detection logic of its own to justify
                // one.
                Rectangle {
                    id: updaterButton

                    visible: root.showUpdater
                    width: root.showUpdater ? bar.buttonHeight : 0
                    height: root.showUpdater ? bar.buttonHeight : 0

                    anchors {
                        right: notificationButton.left
                        verticalCenter: parent.verticalCenter
                        rightMargin: Config.scaled(10, bar.uiScale)
                    }

                    // fgcolorlight border/icon while updates are pending -
                    // packages, or purpura itself when it's followed - AND
                    // the Updater settings category's own "highlight"
                    // toggle is on - a plain fgcolor otherwise, same as
                    // every other bar widget's resting state.
                    readonly property bool highlighted: (root.updater ? root.updater.highlightOnUpdates && root.updater.totalUpdates > 0 : false)

                    border.width: Config.scaled(2, bar.uiScale)
                    border.color: updaterButton.highlighted ? Theme.fgcolorlight : Theme.fgcolor
                    color: updaterMouseArea.containsMouse ? Theme.fgcolorhover : "transparent"

                    MouseArea {
                        id: updaterMouseArea
                        hoverEnabled: true
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                if (root.updater) root.updater.runUpdate()
                                return
                            }
                            if (root.updater) root.updater.dropdownOpen = !root.updater.dropdownOpen
                        }
                    }

                    IconImage {
                        id: updaterIcon
                        // Drawn only by the ColorOverlay: shown too, its own color fringes it.
                        visible: false

                        anchors.fill: parent
                        anchors.margins: Config.scaled(3, bar.uiScale)
                        source: Quickshell.iconPath("system-software-update-symbolic")
                    }

                    ColorOverlay {
                        anchors.fill: updaterIcon
                        source: updaterIcon
                        color: updaterButton.highlighted ? Theme.fgcolorlight : Theme.fgcolor
                    }
                }

                Rectangle {
                    id: notificationButton

                    // Notifications switched off (right click): the bell
                    // struck through, and the border dashed - not red, which
                    // could be the highlight color itself.
                    readonly property bool muted: !!root.notification && root.notification.notificationsDisabled

                    anchors {
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        rightMargin: bar.edgeInset
                    }

                    border.width: notificationButton.muted ? 0 : Config.scaled(2, bar.uiScale)
                    border.color: Theme.fgcolor
                    width: bar.buttonHeight
                    height: bar.buttonHeight
                    color: notifmouseArea.containsMouse ? Theme.fgcolorhover : "transparent"

                    DashedBorder {
                        visible: notificationButton.muted
                        color: Theme.fgcolor
                        // As the workspace widget's dashed boxes.
                        thickness: Config.scaled(2, bar.uiScale)
                        dash: Config.scaled(6, bar.uiScale)
                        gap: Config.scaled(4, bar.uiScale)
                    }

                    MouseArea {
                        id: notifmouseArea
                        hoverEnabled: true
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: (mouse) => {
                            if (mouse.button === Qt.RightButton) {
                                if (root.notification) {
                                    root.notification.notificationsDisabled = !root.notification.notificationsDisabled
                                }
                                return
                            }
                            if (root.notification) {
                                root.notification.centerOpen = !root.notification.centerOpen
                            }
                        }
                    }

                    // The one bell, on or off: the icon theme's crossed-out
                    // bell sits elsewhere in its box than its plain one (one
                    // can come from Breeze's 16px set and the other from its
                    // 22px set, 1.5px apart here), so the bell jumped as it
                    // was switched. Off, the strike's drawn over it here
                    // instead, in a gap cut out of the bell.
                    readonly property string bellIcon: Quickshell.iconPath("notifications-symbolic")

                    // Where the theme draws the bell in its box, measured from
                    // the icon itself: not always the middle - Breeze's 22px
                    // bell sits a pixel right of and below it. The share of
                    // the box it's off by, 0 until measured.
                    Canvas {
                        id: bellProbe

                        property real offsetX: 0
                        property real offsetY: 0

                        width: 64
                        height: 64
                        // Never seen - only painted, to be read back.
                        opacity: 0
                        enabled: false

                        Component.onCompleted: bellProbe.loadImage(notificationButton.bellIcon)
                        onImageLoaded: bellProbe.requestPaint()
                        onAvailableChanged: if (bellProbe.available) bellProbe.requestPaint()

                        onPaint: {
                            const icon = notificationButton.bellIcon
                            if (!bellProbe.isImageLoaded(icon)) return
                            const ctx = bellProbe.getContext("2d")
                            ctx.clearRect(0, 0, bellProbe.width, bellProbe.height)
                            ctx.drawImage(icon, 0, 0, bellProbe.width, bellProbe.height)
                            const data = ctx.getImageData(0, 0, bellProbe.width, bellProbe.height).data
                            let left = bellProbe.width, right = -1, top = bellProbe.height, bottom = -1
                            for (let y = 0; y < bellProbe.height; ++y) {
                                for (let x = 0; x < bellProbe.width; ++x) {
                                    if (data[(y * bellProbe.width + x) * 4 + 3] < 128) continue
                                    left = Math.min(left, x)
                                    right = Math.max(right, x)
                                    top = Math.min(top, y)
                                    bottom = Math.max(bottom, y)
                                }
                            }
                            if (right < 0) return
                            bellProbe.offsetX = ((left + right + 1) / 2 - bellProbe.width / 2) / bellProbe.width
                            bellProbe.offsetY = ((top + bottom + 1) / 2 - bellProbe.height / 2) / bellProbe.height
                        }
                    }

                    IconImage {
                        id: notifIcon

                        // anchors.fill + margins (not centerIn +
                        // implicitSize) - those two sizes were each
                        // independently Config.scaled()/rounded, which
                        // can round to a gap that isn't evenly divisible
                        // by 2 at some uiScale values, landing the icon
                        // a pixel off-center on one side. Filling with a
                        // single shared margin computes the gap once, on
                        // all four sides at once, so it can't disagree
                        // with itself. The bell's then moved to the middle
                        // by whole pixels (bellProbe), and the margins with it.
                        readonly property real inset: Config.scaled(3, bar.uiScale)
                        readonly property real boxSize: bar.buttonHeight - 2 * notifIcon.inset
                        readonly property int shiftX: -Math.round(bellProbe.offsetX * notifIcon.boxSize)
                        readonly property int shiftY: -Math.round(bellProbe.offsetY * notifIcon.boxSize)

                        anchors.fill: parent
                        anchors.leftMargin: notifIcon.inset + notifIcon.shiftX
                        anchors.rightMargin: notifIcon.inset - notifIcon.shiftX
                        anchors.topMargin: notifIcon.inset + notifIcon.shiftY
                        anchors.bottomMargin: notifIcon.inset - notifIcon.shiftY
                        source: notificationButton.bellIcon
                        // Drawn through bellColored (and, off, bellCut) below.
                        visible: false
                    }

                    ColorOverlay {
                        id: bellColored

                        anchors.fill: notifIcon
                        source: notifIcon
                        color: Theme.fgcolor
                        visible: !notificationButton.muted || !bellCut.cuts
                    }

                    // The strike's lane, cut out of the bell while it's off:
                    // the strike and a gap either side of it.
                    Item {
                        id: strikeLane

                        anchors.fill: notifIcon
                        visible: false

                        Rectangle {
                            visible: notificationButton.muted
                            // On the button's middle, which the icon's moved off by its shift.
                            x: strikeLane.width / 2 - notifIcon.shiftX - width / 2
                            y: strikeLane.height / 2 - notifIcon.shiftY - height / 2
                            width: strike.width + 2 * strike.gap
                            height: strike.height + 2 * strike.gap
                            rotation: 45
                            antialiasing: true
                            color: "black"
                        }
                    }

                    OpacityMask {
                        id: bellCut

                        // Its `invert` (everything but the lane) is set once
                        // it's there rather than declared: a Qt5Compat without
                        // it then only loses the gap, not the whole bar.
                        property bool cuts: false

                        anchors.fill: notifIcon
                        visible: notificationButton.muted && bellCut.cuts
                        source: bellColored
                        maskSource: strikeLane

                        Component.onCompleted: {
                            if (!("invert" in bellCut)) return
                            bellCut.invert = true
                            bellCut.cuts = true
                        }
                    }

                    // Top left to bottom right, as icon themes strike theirs,
                    // as thick as the bell's own lines (a pixel in 22, which
                    // symbolic icons are drawn for) and a gap as wide each side.
                    Rectangle {
                        id: strike

                        readonly property real gap: strike.height

                        visible: notificationButton.muted
                        anchors.centerIn: parent
                        width: Math.round(notifIcon.boxSize * 0.75 * Math.SQRT2)
                        height: Math.max(1, Math.round(notifIcon.boxSize / 22))
                        rotation: 45
                        antialiasing: true
                        color: Theme.fgcolor
                    }
                }
            }

            // The dragged window's icon, right under the cursor (centred on it),
            // while the cursor's on the workspace widget on this screen - a box,
            // or a separator between monitors' boxes - where the window itself
            // turns invisible. The icon the workspace widget draws for
            // it (WorkspaceRow's iconSourceFor()), moving as workspace.lua
            // reports the cursor; this bar's row follows the drag even while
            // the bar's hidden. A strip across the top of the screen, over
            // everything (the floating widget below included) and taking no
            // clicks, rather than a window that moves - moving the icon in it
            // is just a redraw.
            PanelWindow {
                id: dragIcon
                screen: modelData

                readonly property real size: Config.scaled(32, bar.uiScale)

                visible: workspaceRow.windowDragging && workspaceRow.dragHere && workspaceRow.dragIconSource !== ""

                WlrLayershell.namespace: "dragicon"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                exclusiveZone: -1
                mask: Region {}

                anchors {
                    top: true
                    left: true
                    right: true
                }
                // Down to the lowest the icon goes: the cursor on the bottom
                // edge of the bar or of the floating widget.
                implicitHeight: Math.max(bar.margins.top, Config.scaled(10, bar.uiScale)) + bar.implicitHeight
                    + dragIcon.size / 2 + Config.scaled(4, bar.uiScale)
                color: "transparent"

                AppIcon {
                    x: workspaceRow.dragPointer.x - width / 2
                    y: workspaceRow.dragPointer.y - height / 2
                    implicitSize: dragIcon.size
                    icon: workspaceRow.dragIconSource
                }
            }

            // During a window drag, on a screen this bar isn't showing on (any
            // but the primary, or the primary while something fullscreen hides
            // it) - and only while the cursor's on that screen (workspace.lua
            // says which one it's on) - or while the drag's modifier is held
            // there (META, for META + LMB), so a window can be grabbed from it
            // before any drag: the same workspace widget, floating at
            // the top of the screen - over everything and reserving no room -
            // so the window can be dropped on a workspace there too. Its layer
            // is "bar-floating", which workspace.lua looks for along with "bar".
            PanelWindow {
                id: dragBar
                screen: modelData

                readonly property real pad: Config.scaled(8, bar.uiScale)
                readonly property real topGap: Config.scaled(10, bar.uiScale)
                // Where Hyprland puts it: centred along the top of the screen,
                // topGap down (as it places any layer anchored to the top alone).
                readonly property var expectedRect: modelData ? ({
                    x: Math.round(modelData.x + modelData.width / 2 - dragBar.implicitWidth / 2),
                    y: Math.round(modelData.y + dragBar.topGap),
                    w: dragBar.implicitWidth,
                    h: dragBar.implicitHeight
                }) : null

                // One of the shell's screens is open over this one: nothing of
                // it then, drawn or handed over to workspace.lua
                // (dragRow.withheld). That's
                //  - the dashboard, on its screen (the primary, as META + D
                //    opens it);
                //  - Settings, the power menu or the screenshot picker, on the
                //    primary, where their own box is - on the other screens
                //    they only dim, and a window there can still be dragged
                //    to a workspace;
                //  - the lock screen, on every screen: nothing can be dragged
                //    under it, and what's under it shows through.
                // The lock screen and the power menu hide the bar, as does
                // something fullscreen, so this would show over them on the
                // primary on META's press.
                readonly property bool covered: !!modelData && (root.locked
                    || (!!root.dashboard && root.dashboard.open && !!root.dashboard.screen
                        && root.dashboard.screen.name === modelData.name)
                    || (modelData.name === root.effectivePrimaryName
                        && (root.powerMenuOpen || root.settingsOpen || root.screenshotActive)))

                // Shown: during a drag with the cursor on this screen, or a
                // moment after the drag's modifier went down here.
                readonly property bool shown: !!modelData && !dragBar.covered
                    && ((dragRow.windowDragging && dragRow.dragMonitor === modelData.name)
                        || (dragRow.modMonitor === modelData.name && dragRow.modShown))

                // Up and seen here (root.floatingWidgetOn).
                readonly property bool seen: dragBar.visible && dragBar.shown
                onSeenChanged: {
                    if (!modelData) return
                    if (dragBar.seen) root.floatingWidgetOn = modelData.name
                    else if (root.floatingWidgetOn === modelData.name) root.floatingWidgetOn = ""
                }

                // On screen from the moment the modifier goes down - on every
                // screen without the bar, the cursor's or not - but see-through
                // and letting the mouse through until shown: by then, or by the
                // time the cursor's moved here, the window's been made, mapped
                // and laid out. workspace.lua grabs from it from the press on,
                // seen yet or not. Made only once it was to be shown, it came up
                // a moment after it was meant to, and a grab right away found
                // nothing.
                visible: !bar.visible && !!modelData && !dragBar.covered
                    && (dragBar.shown || dragRow.modMonitor !== "")

                WlrLayershell.namespace: "bar-floating"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                exclusiveZone: -1

                // Until shown, the mouse goes through it to what's below.
                mask: dragBar.shown ? null : noInput
                Region { id: noInput }

                anchors { top: true }
                margins { top: dragBar.topGap }

                // Laid out on screen now, in case that moved a box: sent
                // again only if it did.
                onVisibleChanged: if (visible) Qt.callLater(dragRow.refreshDropTargets)

                implicitWidth: dragRow.width + 2 * dragBar.pad
                implicitHeight: Config.scaled(Config.barheight, bar.uiScale)
                color: "transparent"

                // Everything it draws: see-through until shown, then faded in
                // (its window's been on screen all along, so Hyprland's own
                // fade for a new layer never plays).
                Item {
                    anchors.fill: parent
                    opacity: dragBar.shown ? 1 : 0

                    Behavior on opacity {
                        NumberAnimation { duration: 120 }
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Config.fillcolor
                        border.width: Config.scaled(2, bar.uiScale)
                        border.color: Theme.fgcolor
                    }

                    WorkspaceRow {
                        id: dragRow
                        // At a fixed spot rather than centred, so where its boxes
                        // are never waits on the window's size: a window that's
                        // just been made is 0 high for a moment, and centred in
                        // that, the boxes handed over put themselves half a row
                        // too high - a META + click right after META found no
                        // window in them. Placed as centring would, the odd
                        // pixel below.
                        x: dragBar.pad
                        y: Math.floor((dragBar.implicitHeight - dragRow.height) / 2)
                        uiScale: bar.uiScale
                        screenName: modelData ? modelData.name : ""
                        // Whenever the bar isn't on this screen - shown or not -
                        // so workspace.lua has its boxes before it appears. Until
                        // it's shown they're never matched (workspace.lua only
                        // looks at a shown "bar-floating" layer under the
                        // cursor), and the bar's own row sends in their place
                        // whenever the bar's on this screen.
                        sendsDropTargets: !bar.visible
                        withheld: dragBar.covered
                        // With where its window sits - for a META + click that
                        // comes before the window's up.
                        floatingRect: dragBar.expectedRect
                        height: bar.buttonHeight
                    }
                }
            }
        }
    }
}
