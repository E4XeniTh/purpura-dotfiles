//@ pragma UseQApplication
// shell.qml
import Quickshell
// For Component.onCompleted and the Binding below.
import QtQuick
import "components/bar"
import "components/common"
import "components/dashboard"
import "components/lock"
import "components/osd"
import "components/panels"
import "components/power"
import "components/settings"
import "components/system"

Scope {
  // The wallpaper: its own Quickshell instance (wallpaper/shell.qml), so it
  // stays up while this one restarts - started here should it not be running
  // (hyprland.lua's autostart starts it at login too).
  Component.onCompleted: Quickshell.execDetached(["bash", Quickshell.env("HOME") + "/.config/hypr/scripts/wallpaper.sh"])

  // Settings > General's global UI Scale - every component below that sizes
  // itself gets its value as shellScale.
  UiScale { id: uiScaleSetting }
  EdgeGaps { id: edgeGaps }
  // Whether the focused window is in real fullscreen, and where - one check
  // for the bar, the dashboard, the notifications and the updater.
  FullscreenState { id: fullscreenState }

  PowerMenu { id: powerMenu; dashboard: dashboard; lockScreen: lockScreen; shellScale: uiScaleSetting.value }
  LockScreen {
    id: lockScreen
    dashboard: dashboard
    shellScale: uiScaleSetting.value
    showTime: idle.showTime
    showMedia: idle.showMedia
    idle: idle
  }
  // Settings > General > Power: auto-lock, auto-dim and auto-suspend.
  Idle { id: idle; lockScreen: lockScreen; shellScale: uiScaleSetting.value }
  SettingsScreen {
    id: settingsScreen
    dashboard: dashboard
    nightLight: nightLight
    dropdownConsole: dropdownConsole
    idle: idle
    edgeGaps: edgeGaps
    uiScaleSetting: uiScaleSetting
    shellScale: uiScaleSetting.value
  }
  NightLight { id: nightLight }
  // The bell's right click: muting notifications, and the sounds that come with
  // them.
  NotificationMute { id: notificationMute }
  // Settings > General > Input: mouse and input languages, and the input
  // language shortcut with its OSD.
  InputDevices { id: inputDevices; osd: languageOsd }
  Dashboard {
    id: dashboard
    powerMenu: powerMenu
    settingsScreen: settingsScreen
    fullscreenState: fullscreenState
    shellScale: uiScaleSetting.value
  }
  Notification { id: notification; mute: notificationMute; updater: updater; edgeGaps: edgeGaps; fullscreenState: fullscreenState; shellScale: uiScaleSetting.value }
  Updater { id: updater; notification: notification; edgeGaps: edgeGaps; fullscreenState: fullscreenState; shellScale: uiScaleSetting.value }
  Clipboard { id: clipboard; edgeGaps: edgeGaps; shellScale: uiScaleSetting.value }
  Screenshot { id: screenshot; shellScale: uiScaleSetting.value }

  DropdownConsole {
    id: dropdownConsole
    edgeGaps: edgeGaps
    screenName: mainBar.effectivePrimaryName
    barHidden: mainBar.hiddenOnPrimary
    shellScale: uiScaleSetting.value
  }

  Bar {
    id: mainBar
    edgeGaps: edgeGaps
    locked: lockScreen.locked
    powerMenuOpen: powerMenu.open
    settingsOpen: settingsScreen.open
    screenshotActive: screenshot.active
    dashboard: dashboard
    notification: notification
    notificationMute: notificationMute
    updater: updater
    fullscreenState: fullscreenState
    shellScale: uiScaleSetting.value
  }

  VolumeOsd {
    id: volumeOsd
    selectedSinkId: dashboard.audioSelectedSinkId
  }

  BrightnessOsd {
    id: brightnessOsd
    dashboard: dashboard
  }

  // Never with just one input language.
  LanguageOsd { id: languageOsd; available: inputDevices.multipleLanguages }

  // Shows the three above - size, place and stacking from Settings >
  // General > Shell > OSD - on the bar's monitor.
  OsdHost {
    shellScale: uiScaleSetting.value
    screenName: mainBar.effectivePrimaryName
    osds: [volumeOsd, brightnessOsd, languageOsd]
  }

  WorkspaceOsd { shellScale: uiScaleSetting.value }

  // META + the key next to X, held: the wallpapers the shell knows (WallpaperCache.qml), the
  // accent's sliders, and Adaptive color, Mode and Shuffle.
  WallpaperCarousel { shellScale: uiScaleSetting.value; locked: lockScreen.locked }

  // matugen (Settings > General > Style) takes the accent from the main
  // monitor's wallpaper - and with this, it's there from startup, so Follow the
  // wallpaper works with Settings closed.
  Binding {
    target: Matugen
    property: "primaryName"
    value: mainBar.effectivePrimaryName
  }

  // The lights of Logitech devices - and with this, they're there from startup.
  Binding {
    target: DeviceLights
    property: "locked"
    value: lockScreen.locked
  }

  FullscreenHintOsd { dashboard: dashboard; floatingWidgetOn: mainBar.floatingWidgetOn; shellScale: uiScaleSetting.value }
}
