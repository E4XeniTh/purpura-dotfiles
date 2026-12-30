# purpura-dotfiles

My personal, minimal Hyprland setup. The core of it is a Quickshell
desktop shell built from scratch — bar, dashboard, notification center,
lock screen, power menu — styled sharp-cornered, black, and purple, with
colors and shell-wide settings kept in one file (`Config.js`). Alongside
that is the Hyprland config itself and a handful of matching app configs
(terminal, shell, launcher, etc). Everything lives under `.config/`, laid
out to be copied straight into place.

## What's in here

| Component | What it does |
|---|---|
| **Bar** | Top bar: tray, clock (opens the dashboard), volume/brightness/battery widgets, notification icon (opens the notification center; right-clicking it mutes notifications, sounds included, and the bell shows crossed out in a dashed border until it's right-clicked again - see [Muted notifications](#muted-notifications)). Right-clicking the volume widget picks the playback device; right-clicking the brightness widget lists every monitor but the primary with a checkbox - click one to switch it on or off at once and close the menu (the same as switching it in Settings > Display and pressing Apply) - and opens the Display or Night Light settings |
| **Drag to a workspace** | Drag a window with META + left click (or wherever Drag window is bound in Settings > Shortcuts - all of this follows it) and let go on a workspace in the bar's workspace widget to send it there - while the cursor's on a workspace, that workspace lights up and the window turns invisible so the bar stays in view (it stays invisible on the separator between two monitors' workspaces too, with nothing lit), with its app's icon (the one the widget draws it with) right under the cursor instead and its miniature gone from its box (both come back when the cursor moves off), a floating window lands where it was on its own monitor before the drag, and letting go anywhere else is an ordinary drag. On monitors without the bar, the same workspace widget floats at the top of the screen while a drag is on and the cursor's on that monitor (reserving no room), to drop onto there too - and while META (Drag window's modifier) is held there, drag or not, so a window can be grabbed from it too - though never over one of the shell's own screens: not where the dashboard's open, not on the primary while the lock screen, Settings, the power menu or the screenshot picker is up (the lock screen and the power menu hide the bar there, as something fullscreen does, which would otherwise have it come up in the bar's place), and nowhere while the screen's locked. On the other monitors Settings, the power menu and the picker only dim, so it still comes up there. Wherever it's kept off, it isn't drawn, and nothing's dropped on it or grabbed from it. The windows drawn in the widget can be grabbed the same way, with META + left click and a move of the mouse: once it's moved a few pixels with the button down, the window comes off whichever workspace it's on, onto the workspace shown there, and is carried under the cursor from then on - onto another workspace to send it there, or out of the bar to put it down there, on whichever monitor that is (one that was tiled goes back into the tiling, and one that was fullscreen is fullscreen again when it's sent to a workspace). A META + left click on the widget let go without moving switches to that workspace, as a plain click does, the window there left untouched; one that misses every window drawn there - an empty workspace, the gap between two, the widget's edge - drags nothing, rather than the window under the widget. Close Window (META + Q, or wherever it's bound) aimed at a window drawn in the widget closes that window, whichever workspace it's on; anywhere else on the widget it closes nothing. On a monitor without the bar that's once the floating widget has come up there - pressed quicker than that, it closes the window under the cursor, as before. Comes with `hypr/workspace.lua` (see below) |
| **Workspaces** | One book of every workspace, kept by `hypr/workspace.lua` over Hyprland's own: each Hyprland workspace gets purpura's number - 1-5 for the ones Settings > Display pins to the monitors (META + 1-5 go to them), and from 6 up for every other, kept as long as it's there - and a type: pinned, spare (what a monitor none of 1-5 is on gets), fullscreen, new or other. The bar's workspace widget orders the workspaces by it, numbering the pinned ones only, and the workspace OSD, Settings > Display, Next unmanaged workspace and the workspaces of their own all go by it. Pins are Hyprland's own persistent workspaces on their monitors, each monitor's lowest its default, so Hyprland keeps them, makes one that's missing and brings them home when their monitor's back - and they survive `hyprctl reload`, as the book's remembered for the session (in `$XDG_RUNTIME_DIR`). Your own `hyprland.lua` rules for workspaces 1-5 (gaps, a layout) stay, as rules for one workspace merge |
| **Workspaces of their own** | With Create Workspace For Fullscreen Apps (Settings > General > Shell > Main Bar; off unless turned on), a fullscreen app opening - fullscreen as it opens, or within its first five seconds, as games do; maximized doesn't count, nor fullscreen by hand (META + F11, Settings > Shortcuts' Fullscreen) - is given an empty unmanaged workspace of its own on its monitor - one past 5, as Settings > Display only pins 1-5 to a monitor: the one that monitor's showing, when that's one of those and holds nothing else, or else a new one, numbered from 6. The app goes there, the monitor switches to it (the bar's workspace widget draws it there a moment later, however quickly it was moved, rather than left on the workspace it opened on), the workspace stays bound to that monitor, and the workspace OSD shows it there, only its corners marked, even with Show Workspace OSD on switch (Settings > General > Shell > Workspace OSD) turned off; with the setting off, the app stays where it opened. META + Tab (Next unmanaged workspace) goes through the unmanaged workspaces of the monitor under the cursor that have windows on them - every one but its pins, empty ones passed over - by number, as the widget has them left to right, round to the first after the last; only a monitor with no unmanaged workspace at all goes to a new, empty one, bound to it (one with only empty ones, to the first of those) - on a monitor other than the focused one, without moving the cursor or taking the focus. META + CTRL + Tab (Send window to empty workspace) sends the focused window to the first empty unmanaged workspace on its monitor, by number, or a new one there when there's none, and the view stays where it is; a window alone on an unmanaged workspace already stays put. As a monitor with more than one workspace switches, the workspace OSD shows every one of them - unmanaged ones too, with no number - one with a window in real fullscreen with only its corners marked (┌ ┐ └ ┘), one with a window maximized in the maximized border's two-tone dashes, and the border round the one it's on alike (corners on a fullscreen one, two-tone dashes on a maximized one), all in the usual colors; a monitor with just the one shows none. In the bar's workspace widget, a workspace with a window in real fullscreen - the whole monitor, not maximized - has only its corners marked (┌ ┐ └ ┘) (one with a window maximized, the maximized border's two-tone dashes - see **Dashed maximized border**), and a monitor's unmanaged workspaces show (with no number) whenever it has pinned ones of its own - on one with none pinned, with Show Single Workspace Monitors (Settings > General > Shell > Main Bar) off, only once it has two or more of them. An existing `hyprland.lua` gets the two binds from `hypr/workspace.lua` unless it or Settings > Shortcuts already has those keys bound (or unbound) |
| **How apps open** | Settings > General > Windows: pick an app - one that's open, or any other by its window class - and set how its windows look as they open: as it likes, tiled, floating (at a size, centered or not), maximized or fullscreen, how see-through, and the animation they come up with. kitty's floating window comes pre-included, at the size `hyprland.lua`'s `kittyrule` gives it. Each change applies at once, to windows opening from then on (opacity and animation to the ones open now too), and is kept in `~/.config/quickshell/windowrules.json` and `hypr/windowrules.lua`, which `hypr/purpura.lua` reads each time Hyprland loads its config. Once something's been changed there, the list takes over from `hyprland.lua`'s own `kittyrule` |
| **No maximizing alone** | A window that's the only one on its workspace can't be maximized: META + W (Toggle maximized - or wherever Settings > Shortcuts' Maximize is bound) does nothing on one, fullscreen or not, a maximize asked for any other way - the app itself, a window rule, Settings > General > Windows' maximized - is taken back out at once, and a maximized window left on its own (the others there closed or moved off) comes out of it too. Fullscreen isn't touched. Comes with `hypr/purpura.lua` |
| **Dashed maximized border** | A maximized window's border is dashed: the highlight color (`hyprland.lua`'s active border, which follows a color picked in Settings > General > Style as it fades) in dashes, with a very dark shade of it between them - each edge starting and ending on a dash, so every corner's in the color. Hyprland can't dash a border itself, so purpura's own Hyprland plugin draws it (`helpers/hypr`), built by `./purpura.sh` for the Hyprland installed and loaded by `hypr/purpura.lua` (see [Build the helper binaries](#build-the-helper-binaries)). Without it - not built yet, or Hyprland updated and not yet rebuilt - a maximized window's border is solid, as any other's. (`hyprland.lua`'s `fullscreenrule` from before, which gave one a lighter color of its own, is turned off by `hypr/purpura-live.lua`: its color blinked in and out as a window was maximized and back.) In the bar's workspace widget and the workspace OSD, a workspace with a window maximized has the same two-tone dashed border |
| **Dashboard** | Clock, weather, calendar, now-playing + media controls, quick settings (audio/network/bluetooth/screen/battery), power/lock. While a power action is set to run later (see Power menu), a small window under the dashboard shows which and the time left, with an X that cancels it |
| **Notification center** | Toast popups, plus a persistent (capped, newest-first) history panel |
| **Clipboard history** | cliphist-backed text/image history panel (META + V), with a full-content preview pane, click-to-copy, and right-click delete. Opens with the newest entry selected, so it works without the mouse: Up/Down (Page Up/Down, Home/End) choose, Enter copies, Delete removes, Esc closes |
| **Screenshot picker** | Custom region/window/monitor/all-monitors picker (META + X) - freezes the screen, dims it, and captures straight to the clipboard via grim |
| **Lock screen** | A real session lock - no keybind gets through but volume, brightness and media keys - over the blurred desktop, with the time above the password box and the dashboard's now-playing card beside it while something plays. Authenticates via PAM |
| **Auto-lock, dim and suspend** | Settings > General > Power: locks after a set time without input, then optionally dims the monitors (all together, or each after its own inactivity, naming the ones still active if you like) and suspends, counting down on the main monitor first. The dim covers everything, the settings screen and the lock screen included - but never a monitor showing something fullscreen (a video, a game) while the screen's unlocked, whether or not the app asks to keep the screen on |
| **Manual dim** | META + BackSpace dims every monitor but the one the mouse is on, each time it's pressed. A dimmed one wakes when the mouse moves onto it. An existing `hyprland.lua` needs the bind from the `.example` added by hand, or bind it in Settings > Shortcuts |
| **Night light** | Settings > General > Night Light: a warm tint over every screen, through hyprsunset, with a strength and a daily schedule that fades it in and out. Disable During Fullscreen (on unless turned off): while an app is fullscreen on any screen, the tint fades out as if switched off, and comes back once nothing is - the setting and the schedule stay as they are |
| **Highlight color** | Settings > General > Style > Accent Color: slide along the hue spectrum, then set how colorful and how light (never so grey, dark or pale that it stops reading on black), or click the hex under Accent and type one in, and keep up to three as presets beside it. The shell, Hyprland's borders and the Purpura wallpaper follow as you drag, and open GTK and Qt apps fade to it once you let go (see [The highlight color](#the-highlight-color)). Right after, the configs apps only read when they start (kitty, rofi...) are recolored too, without closing anything |
| **Device lights** | With Solaar, Logitech compatibility (Solaar) on (Settings > General > Input) and a Logitech device that has lights: **Device lights follow the accent** (Settings > General > Style) puts every one of them in the highlight color, and again each time it changes - in the wallpaper carousel, at once with each wallpaper swapped to or slider moved, the whole keyboard with them though META's held - an effect with a color of its own, like Breathe, stays, one without becomes a steady light, and one that's off stays off. **Light up while META is held** (under the keyboard in Settings > Shortcuts) has the keyboard light only the keys with a shortcut, each in its color (see **Shortcuts**: the highlight color, unless another's picked), while META's held; one without per-key lighting turns a lighter shade, and so do the mouse and headset - not a light that's off, or a mouse that's asleep. Both are off until ticked. LEDs rarely show a color as a screen does: **Enable color offsets**, under the first, brings up a slider each for the lights' red, green and blue, to make it weaker or stronger (-50% to +100%) in what the devices are sent, and nowhere else. The color's saved in Solaar, META's lights aren't. Solaar may not save the color for a headset that was off when Solaar started; it's lit all the same |
| **Wallpaper** | Settings > General > Style > Wallpaper, for each monitor: **Purpura**, the default - the wallpaper purpura comes with, in the highlight color and changing with it - or one of your own, from a wallpaper folder: **Static** (one of its images) or **Dynamic** (its images taking turns, every so many seconds, minutes or hours, shuffled or not). Drawn by purpura's own wallpaper, in place of hyprpaper (see [The wallpaper](#the-wallpaper)) |
| **Wallpaper carousel** | Hold META and the key next to X (Y on QWERTZ, Z on QWERTY - bound by keycode, so it's that key on any layout): the bar and windows fade out, and the wallpaper shrinks into a frame on the left, with the wallpaper folder's other images above and below it, and Mode, Adaptive color and the accent's sliders on the right; let go and it plays back the other way. Up/Down picks a wallpaper, Left/Right moves to the columns on the right, where Up/Down moves Mode, flips Adaptive color or moves a slider (see [The wallpaper carousel](#the-wallpaper-carousel)) |
| **Avatar** | Settings > General > Style > Avatar: the image the lock screen, the dashboard and rofi show, `~/.face` unless you type another path, optionally following the highlight color (see [The avatar](#the-avatar)) |
| **Mouse & input languages** | Settings > General > Input: mouse sensitivity and acceleration, and the keyboard languages you type in. With more than one, META + - switches to the next and shows which is on. Shortcuts Follow the Language (Hyprland's `resolve_binds_by_sym`, off by default) puts binds on the letter in the language in use, so META + Y is wherever Y is; off, they stay on the keys the first language has them on. **Logitech compatibility (Solaar)**, there with Solaar installed, runs it from login and turns on Device lights and the key colors in Settings > Shortcuts; off, they're left alone, with what's set for them kept. An install without Solaar saves it off, so it's unticked if Solaar comes later. Kept after Hyprland config reloads. An existing `hyprland.lua` needs the bind from the `.example` added by hand, or bind it in Settings > Shortcuts |
| **Shortcuts** | Settings tab with a clickable keyboard and mouse: bound keys and buttons are lit, and clicking one adds or removes its binds. **Keyboard size**, under them, draws the keyboard you have - 100, 86, 80 (TKL), 75, 65 or 60%, each with the keys most boards of that size have. Only the drawing changes: a bind on a key a smaller one leaves out keeps working, and shows again in a size that has it (kept in `keyboardsettings.json`). The mouse has left, right and middle click, the wheel's up and down, and Forward and Back on its side; the + below the wheel opens the rest (a tilting wheel, extra buttons 6 - 16 and the F13 - F24 keys many-button mice send), where pressing a button finds it too. Mouse buttons can also drag or resize windows; left click needs a modifier. With Logitech compatibility (Solaar) on, right-clicking a key or button gives its border a color of its own, by hue - or **Follow**, the highlight color, with a box beside it for a lighter shade of it - and holding the right button while dragging over others gives them all one, once it's let go (colors they had already are each marked on the ring till then) - which the key lights up in too while META is held (see Device lights; kept in `keycolors.json`, by key, so it stays on that one whatever the language or size). **Passthrough**, off unless ticked for a bind, lets the app get the key or button too, where a bind otherwise keeps it to itself (Hyprland's `non_consuming`) - push-to-talk on a button a game uses as well, say; not for dragging or resizing windows. The keyboard is drawn in the language Hyprland matches binds against - the first, or with Shortcuts Follow the Language on, the one in use, redrawn when you switch - so each key shows the letter it types (with `xkbcli`, from libxkbcommon; Croatian QWERTZ without it), and a bind made on a keycode (`code:52`) shows on that key. Saved to `hypr/shortcuts.lua`, which `hyprland.lua` loads with `dofile`. An existing `hyprland.lua` needs the `pcall(dofile, ...)` line from the `.example` added by hand, in place of an older `pcall(require, "shortcuts")`: Hyprland reloads its whole config whenever a file it `require`d changes, resetting the monitor layout on every save |
| **Display** | Settings tab with every monitor, laid out where it sits: resolution, refresh rate, scale, rotation, position and workspaces for the one picked, right click to switch one on or off, double click to make it primary. Middle click renames a display for the shell only - the bar's brightness menu, Identify and the dim screen's active monitors use the name too, and Hyprland still goes by the port. Apply tries a layout out; Set Default saves it (`~/.config/quickshell/monitors.json`), and `hypr/monitordefault.lua`, which `hyprland.lua` loads, hands it to Hyprland as its config loads - so Hyprland starts with it, and `hyprctl reload` (the updater's too) leaves the monitors where they are rather than putting them all back to their preferred mode, placed automatically. A layout only Applied goes back to the saved one on a reload, as at the next login |
| **Sound** | Settings tab with the playback and recording devices - right click makes one the default, scrolling changes its volume, middle click renames it for the shell only (the bar's volume menu uses the name too) - and a volume mixer for the apps playing |
| **Connections** | Settings tab with everything this computer connects through as a directory tree, an icon on every row: user@host branches into its devices (Solaar, Wi-Fi, Bluetooth, ZeroTier, Ethernet), each into what's connected through it (Logitech peripherals, remembered and connected Wi-Fi networks, paired Bluetooth devices, ZeroTier networks, the wired connection). Borders show the state - lit for connected, brighter for connected and remembered, dark for remembered or disabled - and anything with a battery (a laptop, a mouse, a controller) gets a segmented bar beside its row showing its charge, red when low. Left click shows its details on the right (addresses, signal, live traffic, a Wi-Fi network search to join, nearby Bluetooth devices to pair...). A new Wi-Fi network asks for its password (WPA/WPA2/WPA3 or WEP; open ones just join) and is remembered with it - a wrong one asks again and leaves nothing behind (`helpers/wifi-join.sh`, through nmcli; WPA Enterprise is left to nmtui). Pairing a Bluetooth device trusts and connects it too, and whatever it asks on the way - a code to compare with a phone's, one to type on a keyboard, a PIN - is asked at the top of the details panel, as is a phone pairing from its side (make this computer discoverable first); that's purpura's own pairing agent, `helpers/bt_agent`, built by `./purpura.sh` and run while the tab's open - without it, only devices that ask nothing pair, middle click renames it for the shell only, right click disables/disconnects it; one that's only remembered is forgotten from its details. Solaar is asked often while the tab is open, and otherwise once as the shell starts and every 5 minutes while neither the dashboard nor Settings is open, so its devices are there the first time the tab opens |
| **Power menu** | Shutdown / reboot / suspend / logout / lock. Right-click one to run it later (a hint in the screen's bottom right corner says so; not while one's already waiting): type a number, pick Hours or Minutes, Enter (Escape or a click outside backs out). While it waits, the menu shows the time left above the buttons, with an X to cancel, and its button in red |
| **Tray** | System tray with a themed right-click menu per item; middle click is the item's secondary action. An icon with no menu of its own - a Wine/Proton app's, through `xembedsniproxy` - opens the app's own menu on a right click (`helpers/tray-context-menu.sh`) |

Also included: the Hyprland config (`hypr/`), and configs for kitty,
fish, rofi, fastfetch, GTK, ZapZap, hyprpolkitagent's password dialog
(wider and shorter than its own, so more of its text fits) and mpv (with
the uosc, thumbfast, chapters and slicing scripts).

The shell (`.config/quickshell/`) is `shell.qml`, which puts it all
together, `Config.js` (colors, font, sizes), `helpers/` (the C helpers and
scripts) and `components/`, by area:

| Folder | What's in it |
|---|---|
| `bar/` | The bar and its widgets (tray, workspaces, volume/brightness/battery) |
| `dashboard/` | The dashboard and its cards (calendar, weather, now playing, visualizer, system monitor) |
| `settings/` | The settings screen and its tabs; `cards/` and `controls/` hold the pieces the tabs are built from |
| `panels/` | Notifications, clipboard, screenshot picker, updater, dropdown console |
| `osd/` | Volume, brightness and input language popups (placed, sized and stacked by `OsdHost.qml` - Settings > General > Shell > OSD), plus the workspace and fullscreen-hint ones |
| `lock/` | The lock screen |
| `power/` | Power menu, auto-lock, auto-dim and auto-suspend |
| `system/` | Shell-wide state with no UI of its own: UI scale, edge gaps, night light, input settings, muted notifications |
| `common/` | Pieces several areas share |

`./purpura.sh --install`/`--update` keeps `components/` exactly as the
repo has it: a file the repo no longer has (moved or deleted) is moved
into the backup folder, so don't keep files of your own in there.

No component has a `...State.qml` singleton - each keeps its own
open/closed state locally and exposes it through an `IpcHandler`, which
is also how cross-file control (a keybind, or one component nudging
another) works:

```bash
qs ipc call notificationpanel toggle   # show / hide also work
qs ipc call dashboard toggle           # opens on the primary screen
qs ipc call powermenu toggle
qs ipc call lockscreen lock            # lock only - no IPC unlock, see LockScreen.qml
qs ipc call trayMenu hide              # no toggle/show - see Tray.qml
qs ipc call clipboard toggle           # show / hide also work
qs ipc call screenshot show            # toggle / hide also work, see Screenshot.qml
qs ipc call updater check              # recheck now; toggle / show / hide work the dropdown
qs ipc call carousel toggle            # the wallpaper carousel, without holding its keys (Escape closes it)
```

## Install

On Arch Linux or an Arch-based distro:

```bash
git clone https://github.com/E4XeniTh/purpura-dotfiles
cd purpura-dotfiles
./purpura.sh --install
```

The installer:

- asks for a **highlight color** (purple by default; pick a preset or any
  hex - or the one picked in Settings > General > Style, which it offers
  as the current one) and applies it across the configs: the shell,
  Hyprland's borders, GTK, Qt (Breeze, through qt6ct), KDE apps, kitty,
  rofi, ZapZap and fastfetch's OS logo (the Purpura wallpaper follows the
  color by itself). The repo itself stays purple - only the installed copies
  are recolored (`install/recolor.py`)
- installs the packages listed below from the Arch repos and the AUR
  (offering to set up `yay` if you have no AUR helper): rofi, Dolphin, fish
  and fastfetch come along, and only Solaar is asked about first. With
  Firefox, Waterfox or LibreWolf about, installed or as a Flatpak, Pywalfox
  comes along too, from PyPI with pipx
- has matugen work out the rest of the palette from the color, for kitty's
  16 colors, fish, mpv, Firefox, btop and hyprtoolkit (see
  [The rest of the palette: matugen](#the-rest-of-the-palette-matugen))
- copies the configs into `~/.config`, backing up every file it changes
  to `~/.config/purpura-backups/<date>/` first - mpv's included, though
  mpv itself isn't installed
- creates `hyprland.lua` and `ZapZap.conf` from their `.example` once and
  never overwrites them after that (picking a new color only updates
  `hyprland.lua`'s border colors, an older `hyprland.lua` that starts
  hyprpaper gets that line pointed at purpura's wallpaper instead, and one
  that sets the monitors itself with one rule for them all gets that rule
  swapped for the line that loads `monitordefault.lua` - see **Display**
  under [What's in here](#whats-in-here))
- builds the helper binaries and installs the lock screen's PAM file, the
  wallpaper's recolor shader, purpura's Hyprland plugin (the dashed
  maximized border), and the live color's helpers
  (`helpers/theme`): it points D-Bus and xdg-desktop-portal at
  `purpura-themed` (see [The highlight color](#the-highlight-color)), and
  GTK 3 at its module
- stops hyprpaper and starts purpura's wallpaper in its place, carrying
  over what hyprpaper showed (see [The wallpaper](#the-wallpaper))
- if you changed the color from inside Hyprland, **closes everything that's
  open** when it finishes, so nothing stays in the old color. It warns and
  asks first, because anything unsaved is lost (`--yes` takes that as a yes).
  The terminal you ran it from stays open, the wallpaper stays up, and `qs`,
  the polkit agent and Solaar restart by themselves; other apps you reopen
  yourself.
  Picking the color in Settings > General > Style instead closes nothing

Re-run it whenever you like - e.g. `./purpura.sh --install --no-packages` to
switch to another color. `./purpura.sh` on its own installs nothing and only
shows the help, which lists the options (`--color HEX`, `--yes`,
`--no-packages`, `--update`, `--link`, and `--recolor-live HEX`, which the
shell runs itself).

### Staying up to date

Turn on **Follow Purpura versioning** in Settings > General > Updater, and the
updater keeps purpura itself current alongside your packages. A version is a
commit of the checkout you installed from: the installer records which
checkout and commit it installed (in `~/.local/state/purpura/`), and anything
newer on that checkout's upstream branch is an update.

- It's checked on the updater's own schedule (`git fetch`, never asking for
  credentials). With **Also notify on new version** under it on (off by
  default), you get a notification once per new version - clicking it opens
  the updater.
- The updater's dropdown shows purpura's state under the package list: how
  many new changes and the newest one's description, the installed and
  newest versions, and anything that would get in the way (local commits or
  changes in the checkout, no network). With the setting off, the dropdown
  has no purpura section at all.
- Right-clicking the updater button runs purpura's update just before the
  firmware updates: a fast-forward `git pull` of the checkout, then
  `./purpura.sh --update`, which installs the new configs and helpers, keeps
  your color, and only adds core packages that are
  missing (never the optional apps) - and then reloads Hyprland's config
  (`hyprctl reload`), so it runs the new `purpura.lua` and the rest of what
  `hyprland.lua` loads, which Hyprland doesn't reload by itself. The
  monitors stay where they are (see **Display** under [What's in here](#whats-in-here)).
- When an update (or a re-run of `--install`) changes the shell's own files,
  the shell is stopped while they're replaced and started again once
  everything's in place - with a linked checkout, around the `git pull`. Left
  running, Quickshell reloads at the first file that changes, the rest still
  the old ones, and again at each after it, and a reload like that can crash
  it outright (in `QWindow::setScreen`), though the update itself goes through.
  It's never stopped while the screen's locked, and an install that fails
  partway still starts it again.
- When an update changes the script WirePlumber runs for
  [muted notifications](#muted-notifications), WirePlumber is started again,
  and what's playing skips for a moment. That would disconnect Bluetooth audio,
  so with any connected the new script waits for your next login.

The dropdown itself says what's waiting in plain words: how many updates are
available (or that everything's up to date), when it last checked, with a
**Check now** button;
then a section each for system packages (Arch repositories and AUR), Flatpak
apps, purpura and firmware, each with its own **Update** button. System
packages and Flatpak apps start collapsed, showing just how many updates
they have - click one to slide it open onto its updates (name, where it's
from, old → new version); the dropdown grows with it, and a long list
scrolls, with a scroll bar you can drag. A check that couldn't run
says so in its section - pacman-contrib or yay not installed, no network -
rather than passing for "up to date". **Update all** at the bottom runs every
kind in turn, the same as right-clicking the updater button; it all happens
in a terminal window, where you confirm and type your password.

An install from before this needs one `./purpura.sh --install` (or `--link`)
so the checkout gets recorded; linked configs are found without it.

### Linked to the repo

To work on the configs, link them instead of copying them:

```bash
./purpura.sh --link
```

Everything the repo tracks except fish and the GTK folders gets linked into `~/.config` (and the
color scheme and WirePlumber's script into `~/.local/share`), so editing the repo edits
the live config. Run it again to undo: if anything is linked, every link is replaced
with a real copy instead.

- Your gitignored personal files (`hyprland.lua`, `monitors.json`...) move
  into the checkout, so don't delete it while linked.
- Other live files that differ from the repo are moved to
  `~/.config/purpura-backups/<date>/` first.
- Linked configs stay in the repo's purple: `purpura.sh` can't recolor them
  without editing the repo.
- WirePlumber's folder is linked file by file, so files of your own in it stay
  where they are.
- fish and `gtk-3.0`/`gtk-4.0` stay real copies, because they get rewritten
  as they're used: fish rewrites its own `fish_variables`, and KDE's GTK
  settings sync rewrites the GTK folders. Edits to the repo's copies need
  copying over by hand.
- Other apps that rewrite their own config now show up as changes in
  `git status`.

### By hand

```bash
cp -r .config/hypr .config/quickshell ~/.config/
```

Copy the rest (`fish`, `kitty`, `rofi`, `fastfetch`, `gtk-3.0`,
`gtk-4.0`, `qt6ct`, `kdeglobals`, `ZapZap`, `mpv`, `wireplumber`, and
`.local/share`'s `color-schemes` and `wireplumber` into `~/.local/share/`) too
if you want those as well. The two `wireplumber`s mute the sounds of
[muted notifications](#muted-notifications), from your next login on.
(`Kvantum` is the purple Kvantum theme Qt apps used before Breeze -
nothing uses it now.) A few of them name the author's home directory (`kitty.conf`,
`qt6ct.conf`, `ZapZap.conf`) - point those at yours.

`hyprland.lua` and `ZapZap/ZapZap.conf` are
gitignored - personal/machine-specific enough (keyboard layout, output
names, an account-tied WhatsApp session) that editing
them shouldn't turn into a pending diff, and pulling repo updates
shouldn't ever clobber them back to some default. Each has a tracked
`.example` twin instead - seed your real config from it once, on first
install only (`cp -n` no-ops if the real file already exists, so this
is safe to re-run):

```bash
cp -n .config/hypr/hyprland.lua.example ~/.config/hypr/hyprland.lua
cp -n .config/ZapZap/ZapZap.conf.example ~/.config/ZapZap/ZapZap.conf
```

## The highlight color

Settings > General > Style sets the highlight color live, under Accent
Color, on three sliders each drawn in the colors it would give: Hue, the
whole spectrum, then Saturation (how colorful, out of the most the screen can
show at that hue and lightness) and Lightness. They're OKLab's, so a
lightness looks as light in one hue as in the next, and they stop where the
color stops reading on the shell's black: never grey, near-black or
near-white. Or click the hex under Accent and type one in (`#rrggbb` or
`#rgb`, Enter to take it): one past where the sliders go is adjusted to the
nearest color they reach. The **+** in a dashed box right of it keeps the
color picked as a preset, up to three (`accentpresets.json`): click one to
go back to it, right click it to let it go. The shell, Hyprland's borders
and the Purpura wallpaper follow the sliders as they're dragged; once one's
let go, or a hex is typed in or a preset clicked, the color is saved
(`~/.config/quickshell/themesettings.json`) and the rest of the desktop
fades to it in half a second:

- **Hyprland's borders** fade along with the shell: it hands Hyprland
  `hyprland.lua`'s border colors moved to the color, frame by frame
  (`hyprctl eval` - `hyprland.lua` isn't rewritten, which would reload
  Hyprland and put the monitors back to its own layout). A maximized
  window's border is dashed in the active border's colors, with a very dark
  shade of them between, so it follows along too (see **Dashed maximized
  border** under [What's in here](#whats-in-here)).
- **The Purpura wallpaper** follows along with the shell too (see
  [The wallpaper](#the-wallpaper)).

- **GTK 4** apps (GTK 4.24 and later) follow the desktop's accent color,
  which `purpura-themed` (`helpers/theme`) serves through xdg-desktop-portal
  and fades in step with the shell. `gtk-4.0/gtk.css` imports
  `purpura-live.css`, which draws every color `colors.css` has in the
  accent color; the installer leaves that line out where GTK 4 can't fill
  it in (older GTK, or the portal not answering with `purpura-themed`'s
  color). libadwaita (GNOME) apps may round it to the nearest of their own
  accent colors where they draw it themselves.
- **GTK 3** apps follow through a GTK module (`gtk-3.0/settings.ini`'s
  `gtk-modules`), which moves the colors of `gtk-3.0`'s stylesheets to the
  accent color as it changes.
- **Qt** apps follow through the purpura Qt platform theme: qt6ct, with its
  palette moved to the accent color as it changes. `hypr/purpura-live.lua`
  has Hyprland start Qt apps with it (`QT_QPA_PLATFORMTHEME=purpura`) once
  it's built - for the Qt it was built for only, since it's built on Qt's
  private API: after a Qt update it's plain qt6ct, with a notification,
  until it's rebuilt - which the updater does right after the packages when
  Qt's among them (or `make theme-qt`, or `./purpura.sh --update`). Breeze
  draws focus and hover lines (and the scrollbar of the view that has
  focus) in KDE's color scheme's colors, which it reads once and keeps, so
  the theme points it at a recolored copy of that scheme
  (`$XDG_RUNTIME_DIR/purpura/`) as the color changes. A list without focus
  draws its selection in a dark shade of the color, so the text in it still
  reads.
- **Everything apps only read when they start** - kitty (reloaded), rofi,
  the GTK, Qt and KDE color files, ZapZap's theme and fastfetch's logo - is
  recolored right after the fade (only the last of a
  quick run of picks), by `./purpura.sh --recolor-live`: from the version
  installed, as `--install` would, but leaving the shell's own files,
  `qt6ct`'s folder, the wallpaper and your personal files alone. It also
  keeps Hyprland's borders in the new color in
  `~/.local/state/purpura/hypr-borders.lua`, which `purpura-live.lua` hands
  Hyprland after every reload, until the next `--install` recolors
  `hyprland.lua` itself (the shell works them out again when you edit
  `hyprland.lua`). Its log is `~/.local/state/purpura/recolor-live.log`;
  the files it replaces are backed up to
  `~/.config/purpura-backups/last-color-change/`.

Apps that were already open when the helpers were first installed, or when
Hyprland last started without them, keep the color they started in until
they're restarted - log out and back in once after the first install. Apps
that don't use GTK or Qt colors (browsers' pages, Electron apps) don't
follow at all, and sandboxed ones (Flatpak) only through the portal's
accent color, where they use it.

### The rest of the palette: matugen

Everything above keeps purpura's own look: black, and shades of the one
color. [matugen](https://github.com/InioX/matugen) carries the color on to
the apps below - every `--recolor-live` runs it, right after the configs
above, and so does `--install`. Its configs and templates are
`.config/purpura/matugen/`. With the **Purpura** palette style, the default
(`purpura.toml`), they keep that look too: the color and lighter and darker
shades of it on AMOLED black, kitty with its own theme and usual 16 colors,
Firefox's text in the color. Any other style (`config.toml`) has matugen
work out a whole Material palette from the color instead:

- **kitty's 16 colors** (`kitty/purpura-colors.conf`, which `kitty.conf`
  takes in after its own theme): red, green, yellow, blue, magenta and cyan
  nudged toward the color's hue - at most 15 degrees, so red stays red -
  with lighter shades of each as the bright ones. kitty.conf keeps purpura's
  own foreground, background, cursor and borders.
- **fish and its prompt**: fish's syntax colors and the tide prompt's, as
  universal variables, so every open fish takes them at once.
- **mpv's controls** (uosc): the timeline, buttons and menus in the color on
  black (`mpv/purpura-colors.conf`, which `mpv.conf` includes).
- **Firefox**, through [Pywalfox](https://github.com/Frewacom/pywalfox):
  matugen writes Pywalfox's colors (`~/.cache/wal/colors.json`) and
  `pywalfox update` has every open browser take them at once - toolbar and
  tabs in near-black shades of the color, the color itself for icons and
  highlights, a light shade of it for text. Waterfox and LibreWolf too.
  With any of them installed or as a Flatpak, the installer gets Pywalfox
  from PyPI (`pipx install pywalfox` - the AUR's `python-pywalfox` isn't
  kept up) and registers it with each, the way `pywalfox install` would.
  A Flatpak can't start Pywalfox from inside its sandbox, so it gets a
  script in its own folder (`~/.var/app/<Flatpak>/pywalfox-host`) that has
  `flatpak-spawn --host` start it outside, and is let talk to
  `org.freedesktop.Flatpak` for that (`flatpak override --user`), as
  Pywalfox's README has it - which lets the browser start other programs
  outside its sandbox too. Restart the browser once after, add the
  [Pywalfox add-on](https://addons.mozilla.org/firefox/addon/pywalfox/) and
  press its "Fetch Pywal colors". Which of the colors goes where is the
  add-on's own palette template, in its settings. **Theme Firefox**
  (Settings > General > Style > Palette, there with one of the browsers
  about) turns it off: the browsers then keep the colors they have, until
  the add-on's "Disable theme".
- **btop**: a `purpura` theme in `~/.config/btop/themes/`, once btop has a
  config folder - pick it in btop's options.
- **hyprtoolkit**, what Hyprland's own apps are drawn with - hyprland-guiutils'
  dialogs, hyprlauncher, hyprpwcenter, hyprshutdown: matugen writes
  `~/.config/hypr/hyprtoolkit.conf` in place, and they read it again as it
  changes - the windows they open from then on come up in the new colors.
  With the Purpura style the accent and its shades on black, as before; with
  the others the palette's colors (primary for the accent, its surfaces for
  the fields), still on black. Both have the shell's font at its size
  (Hack, 10pt), Breeze's dark icons and square corners. It's matugen's now,
  not one of the configs the installer copies: the one from before is kept
  in `~/.config/purpura-backups/` the first time.
- **Your own matugen config**: with a `~/.config/matugen/config.toml` of your
  own, it runs right after purpura's, with the same color and style - so
  any app you've a matugen template for follows the color too (Settings >
  General > Style > Palette can turn that off).

Settings > General > Style has matugen's side under the sliders:

- **Wallpaper**: the colors matugen finds in the main monitor's wallpaper,
  best first, each lightened to at least 65% Lightness, as a wallpaper's
  colors are often too dark for one - click one to make it the color. **Follow wallpaper color** does
  that by itself with the best one each time the wallpaper changes (a
  Dynamic wallpaper's next image, say). Not with Purpura's own wallpaper on
  the main monitor, which is drawn in the color already: then it's the next
  monitor that has an image of its own. Moving a slider or clicking a color
  turns Follow wallpaper color off. While it's on, the main monitor's next image
  waits once it's loaded until its color is worked out, then the image and
  the color fade in together.
- **Palette**: the style - Purpura (the default), the color on black as
  above; then matugen's own: Fidelity and Content stay
  closest to the color, Tonal Spot is Material You's calmer look, Vibrant,
  Expressive, Rainbow and Fruit Salad wander further in hue, Neutral and
  Monochrome go grey - and a row of what it came out as. Changing it runs
  matugen again at once, the color unchanged.

Its settings are kept in `~/.config/quickshell/matugensettings.json`; what it
writes for purpura to hand out, and the whole palette for scripts of your own
(`palette.json`), in `~/.local/state/purpura/matugen/`. Without matugen
installed, the apps above keep the colors they have; `--recolor-live`'s log
says so.

## The wallpaper

Settings > General > Style > Wallpaper sets what each monitor shows. With
more than one monitor, pick which at the top: each one remembers its own.

- **Purpura**, the default: the wallpaper purpura comes with
  (`hypr/wallpapers/default.png`), drawn in the highlight color and changing
  along with it. Putting a monitor back on it turns Follow wallpaper color
  off and makes the highlight color your first preset, if you've kept any;
  taking it off Purpura, for Static or Dynamic, turns Follow wallpaper color
  back on.
- **Static**, one image of your own: click it among the wallpaper folder's
  images, under the folder.
- **Dynamic**, the wallpaper folder's images taking turns. Setting the folder
  picks every image in it; click one to leave it out, or back in (the last
  one stays). They take turns every so many seconds, minutes or hours (5
  seconds to a day), shuffled so each comes round once before any comes
  again, or in name order. The folder's looked in again at each turn, so
  images added to it join in.

Both use the same wallpaper folder, its images shown under it either way
(`.png`, `.jpg`, `.webp` and `.bmp`), and the wallpaper carousel goes through
them too. Both lists follow the folder as it changes: an image added to it,
removed or renamed shows up or goes at once, even with the page or the
carousel open. Type or paste the folder's path and press Enter (`~` is your home
folder; quotes round it, or a `file://` in front, are fine). It has to be
there; if not, what's wrong shows under the box.

A custom one can fill the screen (cropping what doesn't fit), show all of the
image (black bars where it doesn't fill), or stretch to fit. **Use on Every
Monitor** gives every monitor, and any plugged in later, what the one picked
shows. An image that won't load (moved, deleted) is passed over for the
next, or for Purpura when nothing's left.

The wallpaper is a small Quickshell of its own (`quickshell/wallpaper/`, on
Hyprland's background layer) in place of hyprpaper, started by
`hypr/scripts/wallpaper.sh`: by `hyprland.lua` at login and by the shell as
it starts, and only ever once at a time. Apart from the shell, it stays up
while the shell restarts. It doesn't reload as its own files change;
`./purpura.sh --install`/`--update` restarts it when they have. What each
monitor shows is kept in `~/.config/quickshell/wallpapers.json`; the first
time it starts, it takes over what `hypr/hyprpaper.conf` showed. The image
each monitor has on screen, once it's faded in, is in
`$XDG_RUNTIME_DIR/purpura-wallpaper.json`, for anything that wants it.

The Purpura recolor works in OKLab, like the picker: each pixel's hue is
turned as far as the color's is from purpura's purple (`#9600fa`, which
`default.png` stays in), its colorfulness scaled by as much, and its
lightness moved as the color's is, black and white staying put, so the
picture's light and shade stay as they were (`wallpaper/recolor.frag`).
The shell hands the wallpaper each step of a fade, over
`$XDG_RUNTIME_DIR/purpura-wallpaper.sock`; without the shell, it fades to a
color saved in `themesettings.json` by itself. The shader is built at
install (`make wallpaper`, see below). Until it is, Qt5Compat's
HueSaturation stands in, which turns the hue and scales the colorfulness,
but leaves the lightness.

## The wallpaper carousel

Hold **META** and the key next to X - Y on QWERTZ, Z on QWERTY (Settings >
Shortcuts' "Wallpaper carousel") - and the
monitor the cursor's on turns into a wallpaper picker until you let go:

- The bar and the windows fade out, leaving the wallpaper, which shrinks
  into a frame on the left, a third of the screen's size, over black. Above
  and below it are the Mode's other wallpapers: with Mode on Static or
  Dynamic, every image in the monitor's wallpaper folder (the Style page's),
  in name order; with Mode on Purpura, only Purpura's own wallpaper.
- **Up / Down** slides the next one into the frame, which stays put, its
  border in that wallpaper's color with Adaptive color on (the highlight
  color it'll make), otherwise in the highlight color as it is. The sliders,
  the switches and the wallpaper's path under the frame are in the frame's
  color too, so they change with it at once instead of waiting for matugen
  to set the new highlight color, and so do the lights of Logitech devices (see
  **Device lights**). One that stays there for a moment is the
  monitor's wallpaper: a Static image, or with Mode on Dynamic, that image's
  folder taking turns from that image on, which gets a whole turn.
- **Left / Right** moves along the columns on the right, each named under
  it: first **Mode** - Purpura, Static, Dynamic, or Dynamic + Shuffle (the
  Style page's Mode and Shuffle in one) - then, with Static or Dynamic,
  **Adaptive color** (Follow wallpaper color), then the accent's sliders
  **Hue**, **Saturation** and **Lightness** (as on the Style page), which are
  there with Purpura (Adaptive color's place left empty), or with Adaptive
  color off. Columns fade in and out where they stand as
  they come and go. Small corner marks sit round whatever's picked - the
  frame or a column - and jump straight to the next. Up / Down moves Mode a place up or down, turns Adaptive
  color on (Up) or off (Down), and moves a slider at one steady speed while
  held. Left from the carousel goes round to the last column, and Right from
  there back to the carousel.
- With Dynamic, a repeat icon (a shuffle icon with Dynamic + Shuffle) sits
  under Mode's name, with the time left till the next wallpaper under it.
- Without a wallpaper folder set in Style settings (or with one that's gone or
  has no images), Mode stays on Purpura: the lower three quarters of its track
  are dashed, and trying to move it down says "Wallpaper path invalid/not set
  in style settings." at the bottom of the screen.
- The same goes for the Style page: Static or Dynamic picked there without a
  usable folder gets a dashed border while Purpura stays lit and on screen,
  and takes over once a folder with images is typed in. The carousel opens
  on Purpura then too.
- Mode back on Purpura turns Adaptive color off and makes the accent the
  first of the Style page's presets, if you've kept any; Mode off Purpura,
  onto Static or Dynamic, turns it back on.
- Letting go of META or Y plays it all back the other way: the wallpaper in
  the frame grows to fill the screen and the windows and bar fade back in -
  at once, even with a wallpaper picked a moment before, which the carousel
  draws under them until the wallpaper itself has faded it in.
  Escape, or a click, closes it too.

`hypr/purpura.lua` makes the bind, as `code:52`: that key by its keycode, so
it stays next to X whatever the keyboard layout (unless your config has it, or
META + Y, bound to something else, or the carousel bound somewhere else; an
existing `hyprland.lua`'s own META + Y bind of it is moved there by
`purpura.sh`) and holds a submap of
its own while it's open, so the arrows reach the carousel rather than
another bind.

The wallpapers it shows are cached in `~/.cache/purpura/wallpapers/`
(`$XDG_CACHE_HOME`): a thumbnail of each, made with ImageMagick, and the
colors matugen finds in it, which Follow wallpaper color uses too, rather
than asking matugen again for an image it's seen. Each monitor's wallpaper
folder is looked in as the shell starts and whenever it's changed, and
watched in between (Qt's `FolderListModel`, which inotify tells of each
change), so the carousel and the Style page's list follow it as it changes.
An image copied in shows a second after it lands, so a half-copied one is
never drawn; one moved or downloaded in shows at once. The images fill in in
the background; one that's gone is forgotten.

## The avatar

Settings > General > Style > Avatar sets the image the lock screen, the
dashboard and rofi show: `~/.face`, unless you type or paste the path to
another (left blank, it's `~/.face` again). **Follow accent** draws it in
the highlight color:

- **Colorize** gives every pixel the color's hue and saturation, keeping
  its own lightness, so a picture in any colors comes out in shades of it.
- **Colorize inverted** swaps light and dark first, so a drawing's white
  background turns black (and its black lines white).
- **Colorize edges** keeps only its edges, on black, colorized the same
  way and no lighter than the color itself: a drawing's lines, or a
  photo's outlines, glow in it. It
  needs `make wallpaper` (below); until then it's only colorized.
- **Shift hue** moves the hue the way the Purpura wallpaper's is, which
  suits an avatar in purpura's own purple.

The shell redraws it live, as the color fades. rofi reads
`~/.local/state/purpura/avatar` instead: a copy `./purpura.sh` makes with
ImageMagick, cut to the shape of rofi's picture so it fills it, and
following the color the same way (Shift hue: hue and colorfulness
only). It's redone after every color change, and by
`./purpura.sh --avatar`, which the shell runs when the avatar's changed.
Both settings are kept in `~/.config/quickshell/avatarsettings.json`.

## Muted notifications

Right-clicking the bell mutes notifications until it's right-clicked again,
through a restart or a new login too
(`~/.config/quickshell/notificationsettings.json`). No popups come up, though
the notification center still gets every one, and the sounds that come with
them are muted as well:

- What chat and mail apps play, whichever ones are installed: those whose
  `.desktop` file has `InstantMessaging`, `Chat`, `IRCClient` or `Email` among
  its `Categories`. Not calls, though, nor apps for meetings
  (`VideoConference`, `Telephony`). A ping can't be told from a voice message
  or a video the same app plays, so those are silent until you unmute.
- Any sound an app marks as a notification's, as most desktop beeps are.
- Whatever an app that follows the desktop's Do Not Disturb mutes by itself:
  `purpura-themed` tells apps through xdg-desktop-portal, as the
  `org.gnome.desktop.notifications` setting `show-banners`.

Music, videos and games stay audible - and so does a website's ping, which can't
be told from the rest the browser plays.

WirePlumber does the muting, with a script it loads
(`~/.local/share/wireplumber/scripts/purpura/notification-mute.lua`, through
`~/.config/wireplumber/wireplumber.conf.d/50-purpura.conf`). It plays those
sounds to an output nobody hears, rather than turning the app's volume off,
which WirePlumber would remember. Other apps list that output as **Muted
notifications**; it's never the default one.

## Build the helper binaries

A few small helpers need compiling locally - they're gitignored since
they're machine-specific. `purpura.sh` does this for you; by hand:

- **`auth`**: the lock screen checks your real login password through
  it, over PAM, so the shell process itself never touches `/etc/shadow`.
- **`cava_bridge`**: feeds the default sink's audio into `libcava` for
  the dashboard's visualizer - not something a prebuilt binary can cover
  since it's linked against a specific fork of `libcava`.
- **`idle_inhibit`**: answers apps that ask over D-Bus not to go idle
  (`org.freedesktop.ScreenSaver.Inhibit` - browsers playing a video, among
  others) and watches systemd idle inhibitor locks, so those hold off
  auto-lock, auto-dim and auto-suspend too. Hyprland only sees Wayland inhibitors by
  itself. The shell starts it and it keeps running across shell reloads.

- **`theme/`**: what carries a color picked in Settings > General > Style
  to open apps - `purpura-themed` (GLib), which also tells them when
  [notifications are muted](#muted-notifications), the GTK 3 module (GTK 3) and the
  Qt theme (`cmake`, and Qt's private headers, which Arch's `qt6-base`
  has). `make theme` builds all three; see
  [The highlight color](#the-highlight-color) for what plugs them in.
- **`hypr/`**: purpura's Hyprland plugin, `purpura.so` - a maximized
  window's border, dashed (see **Dashed maximized border** under
  [What's in here](#whats-in-here)). A Hyprland plugin is built against the
  headers of the very Hyprland it runs in (the `hyprland` package has them),
  so `make hypr-plugin`, apart from plain `make`, builds it for the one
  installed, and `hypr/purpura.lua` loads it only into that one: after a
  Hyprland update, until it's rebuilt and you've logged in again, maximized
  windows have the solid border. It steps in where Hyprland draws a border
  (`nm`, from `binutils`, finds where that is). A rebuild while Hyprland runs
  is loaded at the next login.
- **`wallpaper`**: the Purpura wallpaper's recolor shader and the
  avatar's Colorize edges, `quickshell/wallpaper/recolor.frag.qsb` and
  `edges.frag.qsb`, compiled by `qsb`
  (`qt6-shadertools`) - `make wallpaper`, apart from plain `make`. See
  [The wallpaper](#the-wallpaper).

```bash
cd ~/.config/quickshell/helpers
make
make wallpaper
make hypr-plugin
sudo cp ../pam.d/quickshell-auth /etc/pam.d/quickshell-auth
```

Re-run `make` after pulling changes to any of the helpers' sources (and
`make wallpaper` after one to `recolor.frag` or `edges.frag`) - and `make theme-qt` after a
Qt update, `make hypr-plugin` after a Hyprland update (`./purpura.sh --update` does all of
it, and the updater does `make theme-qt` and `make hypr-plugin` itself after a Qt or
Hyprland update).

## Dependencies and affected apps

Beyond a base Arch install (`purpura.sh` installs all of these - its
package lists are the exact set):

- `kitty`
- `hyprland`
- `quickshell` — built with Pipewire + SystemTray support
- `qt6-5compat`
- `qt6-shadertools` - `qsb`, which builds the wallpaper's recolor shader
- `qt6ct-kde` (AUR)
- `breeze` - the Qt style qt6ct sets (`qt6ct.conf`'s `style=Breeze`)
- `base-devel` (`gcc`, `make`)
- `cmake` - builds the Qt theme that has Qt apps follow a picked color
- `ttf-hack` — `Config.js`'s `fontfamily`
- `libcava` (AUR)
- `libpulse`
- `hyprshutdown`
- `hyprpolkitagent` (or another polkit authentication agent)
- `xdg-desktop-portal`
- `xdg-desktop-portal-hyprland`
- `pipewire`
- `pipewire-pulse` - the visualizer's `cava_bridge` reads audio through the PulseAudio API
- `wireplumber` - also runs the script that mutes the sounds of [muted notifications](#muted-notifications)
- `bluez` + `bluez-utils` - the Connections tab's Bluetooth adapters and devices
- `ddcutil` - Screen Settings' brightness sliders and Bar.qml's brightness widget use this for external DDC/CI monitors
- `brightnessctl` (optional) - used instead of `ddcutil` for a laptop's own built-in panel (`eDP-*`), which ddcutil can't reach at all; only needed if you actually have one
- `playerctl`
- `jq`
- `curl`
- `pam`
- `xembedsniproxy` (AUR) - (useful if you emulate windows applications through Wayland) - puts Wine/Proton apps' tray icons in the bar's tray. `hypr/purpura.lua` keeps the window it holds them in out of sight (Hyprland would draw it as a black box), and nothing in the shell counts it as a window - its workspace still looks, and is, empty. The shell registers its icons again as it starts (`helpers/tray-register-xembed.sh`): kded6, which KDE apps like Dolphin start, takes the tray over when the shell restarts, and xembedsniproxy doesn't notice
- `kservice` - `kbuildsycoca6`, run at login so KDE apps like Dolphin see installed apps
- `networkmanager` - provides `nmcli`, which the Connections tab also uses for addresses, DNS and the Wi-Fi access point's details, and to detect a ZeroTier interface (`Quickshell.Networking` never sees it directly); `iproute2`'s `ip` gives the addresses and routes
- `zerotier-one` (AUR, optional, not installed by `purpura.sh`) - only if you actually use ZeroTier; its `zt*` interface shows up via `nmcli` on its own, nothing here calls `zerotier-cli` (it needs root and isn't used). The Connections tab starts and stops `zerotier-one.service` through systemctl, which asks for your password
- `upower` - Battery Settings' system-battery row and Bar.qml's battery widget both read through `Quickshell.Services.UPower`, which needs the `upower` daemon running
- `cliphist` (AUR) + `wl-clipboard` - back the clipboard history panel (`components/panels/Clipboard.qml`, META + V); `wl-paste --watch cliphist store` (both `--type text` and `--type image`, see `hyprland.lua`'s autostart block) is what actually feeds cliphist's history, the panel itself only ever calls `cliphist list` / `decode` / `delete` / `wipe`
- `grim` - the custom screenshot picker (`components/panels/Screenshot.qml`, META + X) freezes every screen with it before the picker appears; every capture is then taken from those frozen frames, never the live screen, so the picker's own dim/selection border can't end up in the image. `wl-clipboard` above also covers the `wl-copy` the result goes into
- `imagemagick` - crops those frozen frames for region and window captures (`helpers/screenshot-crop.sh`); monitor and all-monitor captures copy a frozen frame as-is and don't need it
- `hyprsunset` - night light (Settings > General > Night Light); the shell starts and drives it itself, so don't autostart it separately
- `libnotify` - provides `notify-send`, which the screenshot picker calls after every successful capture ("Screenshot copied to clipboard"); routes through this shell's own `NotificationServer` (`components/panels/Notification.qml`) like any other app notification, no separate daemon needed
- `solaar` (optional) - lights Logitech devices (`helpers/solaar-lights.py`, through Solaar's own Python library), and the Connections tab's Logitech peripherals (battery, kind, receiver, firmware...) come from `solaar show`'s default text output (no stable JSON output as of writing, see `dashboard/SolaarParse.js`); skipped entirely if it's not installed
- An MPRIS-compatible media player (mpv with the mpris plugin, Spotify, etc.)
- `breeze-gtk`, `breeze-icons`, `kde-gtk-config`, `noto-fonts`, `quintom-cursor-theme-git` (AUR) - the GTK theme, icons, font, cursor and GTK modules `gtk-3.0/settings.ini` names
- `python` - `purpura.sh` uses it to apply the highlight color
- `matugen` - works out the rest of the palette from the highlight color: kitty's 16 colors, fish and its prompt, mpv's controls, Firefox (with Pywalfox), btop and hyprtoolkit (see [The rest of the palette: matugen](#the-rest-of-the-palette-matugen)); also finds the colors in the wallpaper for Settings > General > Style
- `python-pipx`, for [Pywalfox](https://pypi.org/project/pywalfox/) from PyPI - only with Firefox, Waterfox or LibreWolf about (installed or Flatpak): has them follow the highlight color, with the Pywalfox add-on
- A symbolic icon theme covering `weather-*`, `media-*`, `system-*`, `audio-volume-*`, `battery-000` through `battery-100` (in 10% increments, each with a `-charging` variant) (e.g. Papirus)

**Keybind-launched apps** (swap freely — their `hl.bind` lines in `hyprland.lua`):

- `dolphin`
- `rofi`
- `solaar` — only if you have Logitech Unifying peripherals

**Bundled personal configs** (only matter if you use them):
- `fish`
- `fastfetch`
- ZapZap (not installed by `purpura.sh`)
- mpv - uosc, thumbfast, chapters and slicing scripts (not installed by `purpura.sh`)

## Notes

- Colors, font family, and notification timeout live in `Config.js` (base
  of the quickshell config, imported as `Config` from any component). The
  font is the qt6ct preset's general font (Hack, 10pt), set for every bit of
  text, so the shell looks the same with or without qt6ct - change both
  together. `Config.js` holds the highlight the configs were installed in;
  pick another in Settings > General > Style to change it everywhere at
  once (kept in `~/.config/quickshell/themesettings.json`), or re-run
  `./purpura.sh --install --no-packages` (it remembers the color the
  configs are in, in `~/.local/state/purpura/highlight`).
- The whole shell scales with each screen's resolution: every size is
  written for 1920x1080 and grows or shrinks with the screen, so it
  takes up the same share of a 1440p or 4K screen (ultrawides scale by
  their height). This goes by the size after Hyprland's own monitor
  scale, so a 4K screen at scale 2 isn't scaled twice. To make the shell
  bigger or smaller on top of that, use the **UI Scale** slider at the
  bottom of Settings > General (50-150%, applied when you let go; saved to
  `~/.config/quickshell/uiscalesettings.json`).
- `Config.solaarEnabled` (default `true`) turns Solaar integration off
  entirely - `solaar show` is never invoked at all while it's `false`,
  not just run and ignored. Set it to `false` if solaar isn't installed
  or you just don't want it polled.
- `Config.hiddenTrayApps` (default `[]`) hides matching tray icons, e.g.
  `["solaar", "firefox"]` - matched case-insensitively as a substring
  against each item's own id/title, since apps aren't consistent about
  which of the two they actually set.
- Weather refreshes every 15 minutes via `wttr.in` — no API key needed.
- What's out of sight does nothing. Every screen has a dashboard of its own,
  but its system monitor (a process for each reading, twice a second) and
  its visualizer (~86 frames a second) only run on the one that's open. One
  check of whether the focused window is fullscreen serves the bar, the
  dashboard, the notifications and the updater, and a window's title
  changing - some apps do it many times a second - has the shell ask
  Hyprland nothing. Album covers, your avatar, and notification and
  clipboard images are decoded at the size they're shown (twice it, for
  HiDPI screens), not their own. Quickshell itself is best built with
  jemalloc (`ldd "$(command -v quickshell)" | grep jemalloc` says whether it
  is): without it the QML engine's memory fragments, which looks like a leak.
- The shell's own side of Hyprland lives in `hypr/purpura.lua` and
  `hypr/workspace.lua`, not in your `hyprland.lua`. `purpura.lua` has Close
  Window closing what's under the mouse (the dropdown console and the windows
  drawn in the workspace widget included), no
  maximizing a window that's alone on its workspace, the rules Settings >
  General > Windows makes, and the layer rules for the shell's panels.
  `workspace.lua` has the workspaces and the workspace widget's side:
  dropping a dragged window on a workspace in the bar and grabbing one from
  it (on whichever combo "Drag window" is bound to), the book of workspaces
  (Settings > Display's pins included), the Next unmanaged workspace and Send window to empty workspace
  actions, and a fullscreen app's workspace of its own (with Create
  Workspace For Fullscreen Apps on). Both are installed and updated with
  everything else; `hyprland.lua` runs `purpura.lua` with one line at the
  start of its binds, and `purpura.lua` runs `workspace.lua` from beside
  itself:
  `pcall(loadfile(os.getenv("HOME") .. "/.config/hypr/purpura.lua") or function() end, mainMod)`.
  An existing `hyprland.lua` needs that line added by hand, in place of the
  Close Window block (`pair`, `contains`, `windowUnderCursor` and the
  `hl.dsp.window.close` wrapper), the three drop binds on `mouse:272` and
  the `powermenu`, `settingsscreen` and `dropdownconsole` layer rules, if
  it has them. If one of their parts ever fails to load, or `workspace.lua`
  is missing, a notification says which, and the rest still loads.
- Monitor layout (resolution, position, scale, on/off, pinned
  workspaces) is set in Settings > Display, not hardcoded in
  `hyprland.lua` - that file only defines the primary display. Set
  Default saves it to `~/.config/quickshell/monitors.json` (gitignored -
  machine-specific), and `scripts/apply-monitors.sh` replays it on every
  login: the monitors first, then, once they've settled, the pins handed to
  `hypr/workspace.lua`'s book of workspaces, which has Hyprland keep each on
  its monitor and switches every monitor to its lowest pin, ending on the
  primary. Apply hands the book the pins the same way; it switches a monitor
  that isn't showing one of its own to its lowest (but not one showing an
  app's own workspace) and brings the windows along off a workspace no
  monitor has any more.
- The lock screen is a real session lock, so if the shell ever dies while
  it's up - or it won't take your password - the session stays locked.
  To get back in, switch to another TTY (Ctrl+Alt+F3), log in, and run
  `pkill -x 'qs|quickshell'; hyprctl --instance 0 eval 'hl.clear_crashed_lockscreen()'`,
  then switch back and start the shell again (`qs` in a terminal).
