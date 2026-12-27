#!/usr/bin/env bash
# purpura-dotfiles installer: the packages it needs, the configs
# themselves, and a highlight color applied across them. On its own it only
# shows the help. --install does the work and is safe to re-run - e.g.
# `./purpura.sh --install --no-packages` just to switch to another color.
# `./purpura.sh --link` links the configs to this checkout instead.
set -euo pipefail

# Physical path: it's compared against realpath results below.
REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# The color every themed file in the repo is written in; installed copies
# are recolored from it.
BASE_COLOR=9600fa
STATE_FILE=${XDG_STATE_HOME:-$HOME/.local/state}/purpura/highlight
STATE_DIR=${STATE_FILE%/*}
RECOLOR=(python3 -I -B "$REPO/install/recolor.py")
# The color picked in the shell (Settings > General > Style), which the
# desktop follows live - see .config/quickshell/components/common/Theme.qml.
THEME_SETTINGS=$HOME/.config/quickshell/themesettings.json
# Hyprland's borders in a color picked there, until an install recolors
# hyprland.lua itself (handed to Hyprland by .config/hypr/purpura-live.lua).
HYPR_BORDERS=$STATE_DIR/hypr-borders.lua
# What carries a picked color to open apps, built from source by build_live_theme.
LIVE_THEME=$HOME/.config/quickshell/helpers/theme
# The rest of the palette, worked out from the color by matugen (apply_matugen).
MATUGEN_CONFIG=$HOME/.config/purpura/matugen/config.toml
# ...and for the Purpura palette style, the accent and its shades on black.
MATUGEN_PURPURA_CONFIG=$HOME/.config/purpura/matugen/purpura.toml
# Where purpura's matugen config writes what purpura hands out itself - always
# this path, as matugen's config can't read $XDG_STATE_HOME.
MATUGEN_OUT=$HOME/.local/state/purpura/matugen
# The palette style and the rest of Settings > General > Style's matugen settings.
MATUGEN_SETTINGS=$HOME/.config/quickshell/matugensettings.json
# The avatar picked in Settings > General > Style > Avatar, and how it
# follows the color (see refresh_avatar).
AVATAR_SETTINGS=$HOME/.config/quickshell/avatarsettings.json
# The avatar rofi shows: rofi/purpura.rasi's `face`, which can't follow
# XDG_STATE_HOME - so always here.
AVATAR=$HOME/.local/state/purpura/avatar

ASSUME_YES=0
INSTALL=0
INSTALL_PACKAGES=1
CORE_ONLY=0
TOGGLE_LINKS=0
LIVE_RECOLOR=0
AVATAR_ONLY=0
COLOR=""
NOCONFIRM=()
STAGE=""
SEEDED=()
# Files sync_stage wrote, and where it backs up the ones it replaces.
SYNCED=()
SYNC_BACKUP=""
DOTFILES_INSTALLED=0
CONFIGS_CHANGED=0
CLOSE_APPS=0
SHELL_STOPPED=0
APPS_RESTARTED=0
# --update's: Hyprland's config reloaded at the end (reload_hyprland).
RELOAD_HYPRLAND=0
HYPR_RELOADED=0
# The line in hyprland.lua that has Hyprland's monitors set by
# .config/hypr/monitordefault.lua (see move_monitors_out).
MONITORS_LINE='pcall(dofile, os.getenv("HOME") .. "/.config/hypr/monitordefault.lua")'

PRESETS=(
    "purple 9600fa"
    "red ff1f3d"
    "orange ff6a00"
    "yellow ffcc00"
    "green 00d062"
    "cyan 00c8ff"
    "blue 2f5bff"
    "pink ff2fa0"
    "white e6e6e6"
)

CORE_PACKAGES=(
    # compositor + session
    hyprland hyprpolkitagent hyprsunset hyprshutdown
    xdg-desktop-portal xdg-desktop-portal-hyprland
    # the shell (qt6-shadertools: qsb, which builds the Purpura wallpaper's
    # recolor)
    quickshell qt6-5compat qt6-shadertools kservice
    # audio, devices, network
    pipewire pipewire-pulse wireplumber libpulse libcava
    networkmanager bluez bluez-utils upower ddcutil playerctl
    # clipboard, screenshots, notifications
    wl-clipboard cliphist grim imagemagick libnotify
    # tools the shell and scripts call
    jq curl python xembedsniproxy
    # the palette worked out from the color (terminal, fish, mpv, Firefox...)
    matugen
    # terminal + GTK/Qt theming
    kitty qt6ct-kde breeze breeze-gtk breeze-icons kde-gtk-config
    papirus-icon-theme ttf-hack noto-fonts quintom-cursor-theme-git
    # building the lock screen / visualizer / live color helpers
    base-devel git pam cmake
)

# Packages whose program can also come from a bigger package that doesn't
# declare it - plasma-workspace ships its own xembedsniproxy - so pacman counts
# them as missing, and installing them then clashes over the file.
# package:program - skipped when the program is already there.
SHIPPED_ELSEWHERE=(
    "xembedsniproxy:xembedsniproxy"
)

# default (y/n) | question | packages
OPTIONAL_GROUPS=(
    "y|Apps the keybinds open: rofi, Dolphin|rofi dolphin"
    "y|fish shell + fastfetch (the terminal greeting)|fish fastfetch"
    "n|Solaar (Logitech mice/keyboards: battery list, sensitivity setting)|solaar"
)

# The browsers Pywalfox can theme: name | its program | its Flatpak | the
# folder in the home folder - the Flatpak's own (~/.var/app/<Flatpak>/) for
# the Flatpak - whose native-messaging-hosts/ it looks in. With any of them
# installed, Pywalfox is too, unasked (install_pywalfox), and set up for
# each (pywalfox_register). The shell looks for the same ones
# (.config/quickshell/components/common/Matugen.qml).
PYWALFOX_BROWSERS=(
    "Firefox|firefox|org.mozilla.firefox|.mozilla"
    "Waterfox|waterfox|net.waterfox.waterfox|.waterfox"
    "LibreWolf|librewolf|io.gitlab.librewolf-community|.librewolf"
)
PYWALFOX_ADDON=https://addons.mozilla.org/firefox/addon/pywalfox/

# What a color change stops besides windows, which often have none open:
# pgrep -x pattern : the command that brings it back, in autostart order.
# hyprsunset is respawned by qs, and an orphaned one would make that fail.
# The wallpaper's qs isn't stopped (see session_pids): it follows a new
# color by itself.
# Solaar is brought back by apply-peripherals.sh, if it's set to autostart.
SESSION_PROGRAMS=(
    "hyprpolkitagent:/usr/lib/hyprpolkitagent/hyprpolkitagent"
    "qs|quickshell:qs"
    "hyprsunset:"
    "solaar:"
    "rofi:"
    "zapzap:"
)

# ---------------- output ----------------
ACCENT="150;0;250"

say() { printf '\n\e[1;38;2;%sm::\e[0m \e[1m%s\e[0m\n' "$ACCENT" "$*"; }
info() { printf '   %s\n' "$*"; }
warn() { printf '\e[1;33m!!\e[0m %s\n' "$*" >&2; }
die() { printf '\e[1;31mxx\e[0m %s\n' "$*" >&2; exit 1; }

# ask QUESTION y|n - succeeds on yes; --yes takes the default.
ask() {
    local reply hint
    hint=$([[ $2 == y ]] && echo Y/n || echo y/N)
    if ((ASSUME_YES)); then
        [[ $2 == y ]]
        return
    fi
    read -r -p "   $1 [$hint] " reply || reply=""
    [[ ${reply:-$2} == [Yy]* ]]
}

usage() {
    cat <<EOF
Usage: ./purpura.sh --install [options]
       ./purpura.sh --update
       ./purpura.sh --link
       ./purpura.sh --recolor-live HEX

With none of them, it only shows this help.

--install installs purpura-dotfiles: the packages it needs (pacman + AUR),
its configs into ~/.config (mpv's too, though mpv itself isn't installed),
and a highlight color applied across them.
Anything it would overwrite is backed up first.

Changing the color here inside Hyprland closes everything that's open when
it finishes, so nothing stays in the old color. It warns and asks first.
Picking it in the shell instead (Settings > General > Style) closes
nothing: open apps fade to it along with the shell.

      --install      install; --color, --yes and --no-packages need it
  -c, --color HEX    highlight color, e.g. 00c8ff (skips the color menu)
  -y, --yes          don't ask anything, take the defaults
      --no-packages  skip installing packages, e.g. to just change color
      --update       what the shell's updater runs after pulling a new
                     version: --install --yes, keeping your color, and
                     only adding core packages that are missing (never
                     the optional apps); then, inside Hyprland, reloads
                     its config (hyprctl reload) - the monitors stay
                     where they are
      --link         link the configs to this checkout instead of installing
                     anything, so editing the repo edits the live config; if
                     anything is linked already, every link is replaced with
                     a real copy instead. fish and the GTK folders are
                     never linked, since they get rewritten as they're
                     used. Takes no other options
      --recolor-live HEX
                     what the shell runs right after a color's picked in
                     Settings > General > Style: recolors the configs apps
                     only read when they start (kitty, rofi, the GTK, Qt
                     and KDE colors, Hyprland's borders) from the version
                     installed, leaving the shell, the wallpaper and your
                     personal files alone, then has matugen work out the
                     rest of the palette (the terminal's 16 colors, fish,
                     mpv, Firefox, btop, hyprtoolkit). Takes no other
                     options
      --avatar       what the shell runs when the avatar's changed in
                     Settings > General > Style: has rofi show it, in the
                     color too if it's to be. Takes no other options
  -h, --help         show this help
EOF
}

parse_args() {
    local argc=$#
    while (($#)); do
        case $1 in
            -c | --color)
                (($# > 1)) || die "$1 needs a color"
                COLOR=$2
                shift
                ;;
            --color=*) COLOR=${1#*=} ;;
            --install) INSTALL=1 ;;
            --update)
                INSTALL=1
                ASSUME_YES=1
                CORE_ONLY=1
                RELOAD_HYPRLAND=1
                ;;
            -y | --yes) ASSUME_YES=1 ;;
            --no-packages) INSTALL_PACKAGES=0 ;;
            --link) TOGGLE_LINKS=1 ;;
            --recolor-live)
                (($# > 1)) || die "$1 needs a color"
                LIVE_RECOLOR=1
                COLOR=$2
                shift
                ;;
            --avatar) AVATAR_ONLY=1 ;;
            -h | --help)
                usage
                exit 0
                ;;
            *)
                usage >&2
                die "Unknown option: $1"
                ;;
        esac
        shift
    done
    if ((TOGGLE_LINKS && argc > 1)); then
        die "--link takes no other options."
    fi
    if ((LIVE_RECOLOR && argc > 2)); then
        die "--recolor-live takes a color and no other options."
    fi
    if ((AVATAR_ONLY && argc > 1)); then
        die "--avatar takes no other options."
    fi
    if ((!INSTALL && !TOGGLE_LINKS && !LIVE_RECOLOR && !AVATAR_ONLY)); then
        if ((argc == 0)); then
            usage
            exit 0
        fi
        usage >&2
        die "--color, --yes and --no-packages need --install."
    fi
    if ((ASSUME_YES)); then
        NOCONFIRM=(--noconfirm)
    fi
}

# ---------------- color ----------------
normalize_hex() {
    local hex=${1#\#}
    hex=${hex,,}
    [[ $hex =~ ^[0-9a-f]{6}$ ]] || return 1
    printf '%s' "$hex"
}

rgb_of() { printf '%d;%d;%d' "0x${1:0:2}" "0x${1:2:2}" "0x${1:4:2}"; }
swatch() { printf '\e[48;2;%sm      \e[0m' "$(rgb_of "$1")"; }

previous_color() {
    local hex=""
    if [[ -r $STATE_FILE ]]; then
        hex=$(normalize_hex "$(<"$STATE_FILE")") || hex=""
    fi
    printf '%s' "${hex:-$BASE_COLOR}"
}

# The color picked in the shell, which the desktop follows - or, with none
# picked there, the one installed last.
current_color() {
    local hex=""
    if [[ -r $THEME_SETTINGS ]]; then
        hex=$(sed -nE 's/.*"primary"[[:space:]]*:[[:space:]]*"#?([0-9a-fA-F]{6})".*/\1/p' "$THEME_SETTINGS" | head -n 1)
        hex=$(normalize_hex "$hex") || hex=""
    fi
    printf '%s' "${hex:-$(previous_color)}"
}

# The shell's color setting, with COLOR in it (and whatever else is there
# kept): the shell fades to it if it's running, and starts in it otherwise.
# Replaced in one go, as the shell writes it, so nothing reads half of it.
write_theme_settings() {
    local new=$THEME_SETTINGS.new
    [[ -d ${THEME_SETTINGS%/*} ]] || return 0
    [[ -f $THEME_SETTINGS && $(current_color) == "$COLOR" ]] && return 0
    if ! { command -v jq >/dev/null && [[ -s $THEME_SETTINGS ]] &&
        jq --arg c "#$COLOR" '.primary = $c' "$THEME_SETTINGS" >"$new" 2>/dev/null; }; then
        printf '{\n  "primary": "#%s"\n}\n' "$COLOR" >"$new"
    fi
    mv -f -- "$new" "$THEME_SETTINGS"
}

choose_color() {
    local current choice name hex i
    current=$(current_color)

    if [[ -n $COLOR ]]; then
        COLOR=$(normalize_hex "$COLOR") || die "--color wants a hex color like 00c8ff"
    elif ((ASSUME_YES)); then
        COLOR=$current
    else
        say "Highlight color"
        for i in "${!PRESETS[@]}"; do
            read -r name hex <<<"${PRESETS[i]}"
            printf '   %d) %s %-7s #%s%s\n' $((i + 1)) "$(swatch "$hex")" "$name" "$hex" \
                "$([[ $hex == "$current" ]] && echo "  (current)")"
        done
        info "c) a hex color of your own"
        while :; do
            read -r -p "   Pick one [Enter keeps #$current]: " choice || choice=""
            if [[ -z $choice ]]; then
                COLOR=$current
            elif [[ $choice == [cC] ]]; then
                read -r -p "   Hex color: " choice || choice=""
                COLOR=$(normalize_hex "$choice") || {
                    warn "Not a hex color like 00c8ff."
                    continue
                }
            elif [[ $choice =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= ${#PRESETS[@]})); then
                read -r name COLOR <<<"${PRESETS[choice - 1]}"
            elif ! COLOR=$(normalize_hex "$choice"); then
                warn "Pick a number from the list, c, or type a hex color."
                continue
            fi
            break
        done
    fi

    ACCENT=$(rgb_of "$COLOR")
    local r=$((16#${COLOR:0:2})) g=$((16#${COLOR:2:2})) b=$((16#${COLOR:4:2}))
    if (((2126 * r + 7152 * g + 722 * b) / 10000 < 40)); then
        warn "#$COLOR is very dark - it will be hard to see on the black UI."
    fi
    info "Highlight: $(swatch "$COLOR") #$COLOR"
}

# ---------------- packages ----------------
aur_helper() {
    local helper dir
    for helper in yay paru; do
        if command -v "$helper" >/dev/null; then
            printf '%s' "$helper"
            return
        fi
    done
    ask "Some packages are only in the AUR, which needs an AUR helper. Install yay?" y || return 1
    if ! command -v makepkg >/dev/null || ! command -v git >/dev/null; then
        warn "Installing yay needs base-devel and git."
        return 1
    fi
    # Called as `helper=$(aur_helper)` inside an if, where set -e is off:
    # every step is checked by hand.
    dir=$(mktemp -d) || return 1
    if ! git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$dir/yay-bin" >&2 ||
        ! (cd "$dir/yay-bin" && makepkg -si --noconfirm) >&2; then
        rm -rf "$dir"
        warn "Installing yay failed."
        return 1
    fi
    rm -rf "$dir"
    printf yay
}

install_packages() {
    command -v pacman >/dev/null || die "This installer is for Arch Linux and Arch-based distros (no pacman found). Use --no-packages to only install the configs."
    say "Packages"

    local -a wanted=("${CORE_PACKAGES[@]}") extra=() missing=() repo=() aur=() found=() unknown=()
    local group default question pkgs p helper
    if [[ -n $(ls -A /sys/class/backlight 2>/dev/null) ]]; then
        wanted+=(brightnessctl) # a built-in panel ddcutil can't reach
    fi
    # --update can't know which optional groups were turned down before, so
    # it leaves them all alone rather than install one by its default.
    if ((!CORE_ONLY)); then
        for group in "${OPTIONAL_GROUPS[@]}"; do
            IFS='|' read -r default question pkgs <<<"$group"
            # Only the ones off by default are asked about; the rest are
            # simply part of the install.
            if [[ $default == y ]] || ask "$question?" "$default"; then
                read -ra extra <<<"$pkgs"
                wanted+=("${extra[@]}")
            fi
        done
    fi

    # Pywalfox, for the browsers it themes, unless Theme Firefox is off
    # (Settings > General > Style > Palette) - with pipx, from PyPI, once
    # pipx is in (install_pywalfox). --update too: it's not one that's asked
    # about.
    local browsers pywalfox=0
    browsers=$(pywalfox_browsers | cut -d'|' -f1 | paste -sd, - | sed 's/,/, /g')
    if [[ -n $browsers && $(matugen_setting firefox true) == true ]]; then
        pywalfox_bin >/dev/null || info "$browsers found: Pywalfox comes along, so it follows the highlight color too."
        wanted+=(python-pipx)
        pywalfox=1
    fi

    local entry pkg prog
    for entry in "${SHIPPED_ELSEWHERE[@]}"; do
        pkg=${entry%%:*} prog=${entry#*:}
        if ! pacman -Qq -- "$pkg" &>/dev/null && command -v -- "$prog" >/dev/null; then
            info "$prog is already installed (by $(pacman -Qqo -- "$(command -v -- "$prog")" 2>/dev/null || echo "something else")), so the $pkg package is skipped."
            for p in "${!wanted[@]}"; do
                [[ ${wanted[p]} == "$pkg" ]] && unset 'wanted[p]'
            done
        fi
    done

    # Anything already satisfied - even by another package that provides
    # it, like quickshell-git - is left alone instead of swapped out.
    mapfile -t missing < <(pacman -T "${wanted[@]}" || true)
    for p in "${missing[@]}"; do
        if pacman -Si -- "$p" &>/dev/null; then
            repo+=("$p")
        else
            aur+=("$p")
        fi
    done

    if ((${#repo[@]})); then
        info "From the Arch repos: ${repo[*]}"
        # -Syu together with the install: syncing without upgrading is
        # the partial upgrade Arch doesn't support.
        sudo pacman -Syu --needed "${NOCONFIRM[@]}" -- "${repo[@]}"
    fi

    if ((${#aur[@]})); then
        if helper=$(aur_helper); then
            # Checked one by one: a single unknown name would otherwise
            # abort the whole AUR install.
            for p in "${aur[@]}"; do
                if "$helper" -Si "$p" &>/dev/null; then
                    found+=("$p")
                else
                    unknown+=("$p")
                fi
            done
            if ((${#found[@]})); then
                info "From the AUR: ${found[*]}"
                "$helper" -S --needed "${NOCONFIRM[@]}" "${found[@]}"
            fi
        else
            warn "Skipped the AUR packages: ${aur[*]}"
        fi
    fi
    if ((${#unknown[@]})); then
        warn "Couldn't find these in the repos or the AUR, skipped: ${unknown[*]}"
    fi
    if ((${#missing[@]} == 0)); then
        info "Everything's already installed."
    fi
    ((pywalfox)) && install_pywalfox
    return 0
}

# ---------------- dotfiles ----------------
# Everything is assembled in a staging copy first (examples seeded, paths
# fixed, colors applied), then synced into $HOME file by file - so only
# files that actually differ get touched, each backed up first.
stage_dotfiles() {
    local -a files=()
    local f target
    STAGE=$(mktemp -d)
    trap 'rm -rf "$STAGE"; start_shell' EXIT

    mapfile -d '' -t files < <(tracked_files)
    for f in "${files[@]}"; do
        [[ -f $REPO/$f ]] || continue
        if [[ $f == *.example ]]; then
            # Personal files: seeded from their .example once, then never
            # overwritten.
            target=${f%.example}
            [[ -e $HOME/$target ]] && continue
            SEEDED+=("$target")
        else
            target=$f
        fi
        mkdir -p -- "$STAGE/$(dirname -- "$target")"
        cp -p -- "$REPO/$f" "$STAGE/$target"
    done
    fix_home_paths
}

# Tracked files only: a checkout can also hold the gitignored personal
# files (hyprland.lua, monitors.json, built helpers...), and those must
# never overwrite the live ones.
tracked_files() {
    if git -C "$REPO" rev-parse --is-inside-work-tree &>/dev/null; then
        git -C "$REPO" ls-files -z -- .config .local
    else
        (cd "$REPO" && find .config .local -type f -print0)
    fi
}

# Configs that name their author's home directory.
fix_home_paths() {
    local f home_esc
    home_esc=$(printf '%s' "$HOME" | sed 's/[&#\\]/\\&/g')
    for f in .config/kitty/kitty.conf .config/qt6ct/qt6ct.conf .config/ZapZap/ZapZap.conf; do
        if [[ -f $STAGE/$f ]]; then
            sed -i -E "s#/home/[^/]+/#${home_esc}/#g" "$STAGE/$f"
        fi
    done
}

recolor_stage_text() {
    local -a staged=()
    local summary
    [[ $COLOR == "$BASE_COLOR" ]] && return
    mapfile -d '' -t staged < <(find "$STAGE" -type f ! -name '*.png' ! -name '*.gif' -print0)
    ((${#staged[@]})) || return 0
    summary=$("${RECOLOR[@]}" --from "$BASE_COLOR" --to "$COLOR" "${staged[@]}")
    info "Recolored $summary"
}

# An older hyprland.lua starts hyprpaper, whose place purpura's wallpaper
# took (~/.config/hypr/scripts/wallpaper.sh - Settings > General > Style >
# Wallpaper): that line starts the wallpaper instead. hyprland.lua being
# personal, it's the one thing changed in it.
move_off_hyprpaper() {
    local live=$HOME/.config/hypr/hyprland.lua staged=$STAGE/.config/hypr/hyprland.lua
    local pattern='hl\.exec_cmd\("hyprpaper"\)'
    if [[ -f $staged ]]; then
        grep -qE -- "$pattern" "$staged" || return 0
    else
        [[ -f $live ]] && grep -qE -- "$pattern" "$live" || return 0
        mkdir -p -- "$(dirname -- "$staged")"
        cp -p -- "$live" "$staged"
    fi
    sed -i -E 's#'"$pattern"'#hl.exec_cmd("~/.config/hypr/scripts/wallpaper.sh")#' "$staged"
    info "hyprland.lua starts purpura's wallpaper now, in hyprpaper's place."
}

# An older hyprland.lua sets the monitors itself, with one rule for them all
# (preferred mode, placed automatically) - and a reload, the updater's too,
# puts every monitor back to that rule, whatever layout Settings > Display
# set. monitordefault.lua has that rule now, and the layout Set Default saved
# on top of it, so a reload leaves the monitors where they are: the line that
# loads it takes the old rule's place. hyprland.lua being personal, that's
# the one thing changed in it. One linked to this checkout is changed where it
# is - it's yours (gitignored), not the repo's, and the stage can't reach it.
move_monitors_out() {
    local live=$HOME/.config/hypr/hyprland.lua staged=$STAGE/.config/hypr/hyprland.lua
    local rule='^([[:space:]]*)hl\.monitor\(\{[[:space:]]*output[[:space:]]*=[[:space:]]*""'
    local file backup
    if [[ -f $live && $(realpath -m -- "$live") == "$REPO"/* ]]; then
        file=$(realpath -- "$live")
    elif [[ -f $staged ]]; then
        file=$staged
    elif [[ -f $live ]]; then
        file=$live
    else
        return 0
    fi
    grep -qF -- 'monitordefault.lua' "$file" && return 0
    if ! grep -qE -- "$rule" "$file"; then
        info "hyprland.lua sets its monitors its own way, so a reload puts them back to that. For it to keep the layout Settings > Display saved instead, add this line where it sets them: $MONITORS_LINE"
        return 0
    fi
    if [[ $file == "$live" ]]; then
        mkdir -p -- "$(dirname -- "$staged")"
        cp -p -- "$live" "$staged"
        file=$staged
    elif [[ $file != "$staged" ]]; then
        backup=$HOME/.config/purpura-backups/$(date +%Y%m%d-%H%M%S)/.config/hypr
        mkdir -p -- "$backup"
        cp -p -- "$file" "$backup/hyprland.lua"
        info "Previous version of hyprland.lua: ${backup/#$HOME/\~}/hyprland.lua"
    fi
    sed -i -E "0,/${rule}/s#${rule}.*#\\1${MONITORS_LINE}#" -- "$file"
    info "hyprland.lua has its monitors set by monitordefault.lua now, so a reload keeps their layout."
}

# An older hyprland.lua binds the wallpaper carousel on META + Y - next to X
# on QWERTZ, but by T on QWERTY. It's on code:52 now, that key by keycode, so
# it's next to X on every layout (the same key as before on QWERTZ): that
# bind's moved there, the one thing changed in it. One linked to this checkout
# is changed where it is, as in move_monitors_out.
move_carousel_by_keycode() {
    local live=$HOME/.config/hypr/hyprland.lua staged=$STAGE/.config/hypr/hyprland.lua
    local pattern='(hl\.bind\(mainMod \.\. " \+ )Y(", hl\.dsp\.wallpaper\.carousel\(\))'
    local file backup
    if [[ -f $live && $(realpath -m -- "$live") == "$REPO"/* ]]; then
        file=$(realpath -- "$live")
    elif [[ -f $staged ]]; then
        file=$staged
    elif [[ -f $live ]]; then
        file=$live
    else
        return 0
    fi
    grep -qE -- "$pattern" "$file" || return 0
    if [[ $file == "$live" ]]; then
        mkdir -p -- "$(dirname -- "$staged")"
        cp -p -- "$live" "$staged"
        file=$staged
    elif [[ $file != "$staged" ]]; then
        backup=$HOME/.config/purpura-backups/$(date +%Y%m%d-%H%M%S)/.config/hypr
        mkdir -p -- "$backup"
        cp -p -- "$file" "$backup/hyprland.lua"
        info "Previous version of hyprland.lua: ${backup/#$HOME/\~}/hyprland.lua"
    fi
    sed -i -E 's#'"$pattern"'#\1code:52\2#' -- "$file"
    info "hyprland.lua binds the wallpaper carousel on the key next to X now, whatever the keyboard layout."
}

# hyprland.lua is personal, so its live copy is recolored from whatever
# color it has instead of being replaced. Read from the file itself: the
# state file also moves on when this one was left alone or edited by hand.
recolor_live_hyprland() {
    local live=$HOME/.config/hypr/hyprland.lua staged=$STAGE/.config/hypr/hyprland.lua previous
    [[ -f $live && ! -e $staged ]] || return 0
    previous=$(border_color "$live") || previous=$(previous_color)
    [[ $previous == "$COLOR" ]] && return 0
    mkdir -p -- "$(dirname -- "$staged")"
    cp -p -- "$live" "$staged"
    if ! "${RECOLOR[@]}" --from "$previous" --to "$COLOR" "$staged" >/dev/null; then
        rm -f -- "$staged"
        warn "Couldn't recolor ~/.config/hypr/hyprland.lua from #$previous - change its border colors by hand."
    fi
}

# The color a hyprland.lua's borders are in: its active_border's first.
border_color() {
    local hex
    hex=$(sed -nE 's/^[[:space:]]*active_border[^(]*\(([0-9a-fA-F]{6}).*/\1/p' "$1" 2>/dev/null | head -n 1)
    normalize_hex "$hex"
}

# Hyprland's borders as the hyprland.lua at HYPR has them, moved from its
# color to COLOR, kept for purpura-live.lua to hand Hyprland after every
# reload - for as long as hyprland.lua's in another color. None when it's
# in COLOR, or has no borders to move.
keep_hypr_borders() {
    local hypr=$1 from fields
    if ! from=$(border_color "$hypr") || [[ $from == "$COLOR" ]]; then
        rm -f -- "$HYPR_BORDERS"
        return 0
    fi
    if ! fields=$(python3 -I -B "$REPO/install/hypr-borders.py" --from "$from" --to "$COLOR" "$hypr") || [[ -z $fields ]]; then
        rm -f -- "$HYPR_BORDERS"
        warn "Couldn't work out Hyprland's borders in #$COLOR from ${hypr/#$HOME/\~} - they stay #$from until it's recolored."
        return 0
    fi
    mkdir -p -- "$STATE_DIR"
    printf -- "-- hyprland.lua's borders in #%s, from purpura.sh (see ~/.config/hypr/purpura-live.lua).\nreturn { %s }\n" \
        "$COLOR" "$fields" >"$HYPR_BORDERS"
}

# The borders Hyprland's running with made the ones it's to have: those
# kept for it (purpura-live.lua hands them over), or with none kept,
# hyprland.lua's own - it can still have a picked color's from before.
hand_hypr_borders() {
    local hypr=$HOME/.config/hypr/hyprland.lua from fields
    if [[ -f $HYPR_BORDERS ]]; then
        hyprland_live_eval
    elif [[ -f $hypr ]] && from=$(border_color "$hypr") &&
        fields=$(python3 -I -B "$REPO/install/hypr-borders.py" --from "$from" --to "$from" "$hypr") && [[ -n $fields ]]; then
        hyprland_eval "hl.config({ general = { col = { $fields } } })"
    fi
}

in_a_checkout() {
    local dir=$1
    while [[ $dir == /?* ]]; do
        [[ -f $dir/install/recolor.py ]] && return 0
        dir=${dir%/*}
    done
    return 1
}

# A directory like ~/.config/hypr symlinked into some other checkout of
# these dotfiles: writing through it would recolor that checkout. Swap the
# link for a real copy (personal gitignored files included) to install into.
detach_other_checkouts() {
    local rel=$1 path=$HOME part target tmp
    local -a parts=()
    IFS=/ read -ra parts <<<"${rel%/*}"
    for part in "${parts[@]}"; do
        path+=/$part
        [[ -L $path && -d $path ]] || continue
        target=$(realpath -- "$path")
        [[ $target != "$REPO" && $target != "$REPO"/* ]] && in_a_checkout "$target" || continue
        tmp=$path.purpura-new
        rm -rf -- "$tmp"
        cp -a -- "$target" "$tmp"
        rm -f -- "$path"
        mv -- "$tmp" "$path"
        info "${path/#$HOME/\~} linked to $target - it's a real copy now, that checkout is left as it was."
    done
}

# The stage's files, NUL-separated and sorted - but hyprland.lua last:
# Hyprland reloads the moment it changes, and that reload should find what it
# loads (monitordefault.lua, purpura.lua...) new already.
stage_files() {
    local rel last=""
    while IFS= read -r -d '' rel; do
        if [[ $rel == .config/hypr/hyprland.lua ]]; then
            last=$rel
        else
            printf '%s\0' "$rel"
        fi
    done < <(cd "$STAGE" && find . -type f -printf '%P\0' | sort -z)
    [[ -z $last ]] || printf '%s\0' "$last"
}

sync_stage() {
    local backup rel src dst added=0 updated=0 same=0 linked=0
    backup=${SYNC_BACKUP:-$HOME/.config/purpura-backups/$(date +%Y%m%d-%H%M%S)}
    while IFS= read -r -d '' rel; do
        src=$STAGE/$rel
        dst=$HOME/$rel
        detach_other_checkouts "$rel"
        # e.g. ~/.config/quickshell symlinked to this checkout: writing
        # there would edit the repo itself.
        if [[ $(realpath -m -- "$dst") == "$REPO"/* ]]; then
            linked=$((linked + 1))
            continue
        fi
        if [[ -e $dst || -L $dst ]]; then
            if cmp -s -- "$src" "$dst"; then
                same=$((same + 1))
                continue
            fi
            mkdir -p -- "$backup/$(dirname -- "$rel")"
            cp -pP -- "$dst" "$backup/$rel"
            # Replace a symlink rather than write through it.
            rm -f -- "$dst"
            updated=$((updated + 1))
        else
            added=$((added + 1))
        fi
        mkdir -p -- "$(dirname -- "$dst")"
        cp -p -- "$src" "$dst"
        SYNCED+=("$rel")
    done < <(stage_files)

    # The shell's own code is all the repo's, so anything in it the repo no
    # longer has - moved elsewhere or deleted - goes too (into the backup):
    # left behind, a moved file would clash with the one in its new place.
    # Only when the stage has the shell's code (--recolor-live's doesn't).
    local shell_code=$HOME/.config/quickshell/components removed=0
    if [[ -d $STAGE/.config/quickshell/components && -d $shell_code &&
        $(realpath -m -- "$shell_code") != "$REPO"/* ]]; then
        while IFS= read -r -d '' rel; do
            [[ -e $STAGE/.config/quickshell/components/$rel ]] && continue
            mkdir -p -- "$backup/.config/quickshell/components/$(dirname -- "$rel")"
            mv -- "$shell_code/$rel" "$backup/.config/quickshell/components/$rel"
            removed=$((removed + 1))
        done < <(cd "$shell_code" && find . \( -type f -o -type l \) -printf '%P\0')
        find "$shell_code" -mindepth 1 -type d -empty -delete
    fi

    info "$added added, $updated updated, $removed removed, $same already up to date."
    if ((added + updated + removed)); then
        CONFIGS_CHANGED=1
    fi
    if ((${#SEEDED[@]})); then
        info "Created from their .example (yours to edit, never overwritten): ${SEEDED[*]}"
    fi
    if ((updated + removed)); then
        info "Previous versions of the updated and removed files: ${backup/#$HOME/\~}"
    fi
    if ((linked)); then
        warn "$linked files link into this checkout, so they keep their current colors - recoloring them would edit the repo itself. To recolor them, run ./purpura.sh --link first: it replaces those links with real copies."
    fi
}

install_dotfiles() {
    say "Dotfiles"
    command -v python3 >/dev/null || die "Applying the color needs python3 (it's in the package list - run without --no-packages, or install python)."
    if ! ask "Install the configs into ~/.config? Files that change are backed up first." y; then
        info "Skipped."
        return
    fi
    stage_dotfiles
    recolor_stage_text
    recolor_live_hyprland
    move_off_hyprpaper
    move_monitors_out
    move_carousel_by_keycode
    apply_live_gtk "$STAGE"
    lock_recolor
    # Before hyprland.lua's replaced: Hyprland reloads the moment it is, and
    # reads these then.
    keep_hypr_borders "$( [[ -f $STAGE/.config/hypr/hyprland.lua ]] && echo "$STAGE" || echo "$HOME")/.config/hypr/hyprland.lua"
    stop_shell_for_update
    sync_stage
    mkdir -p -- "$STATE_DIR"
    printf '#%s\n' "$COLOR" >"$STATE_FILE"
    record_install
    write_theme_settings
    hand_hypr_borders
    poke_kde_colors
    set_gnome_interface
    apply_matugen
    refresh_avatar
    DOTFILES_INSTALLED=1
}

# Which checkout the configs came from, and at which commit - what the
# shell's updater compares against that checkout's upstream once "Follow
# Purpura versioning" is on (helpers/purpura-update.sh).
record_install() {
    local dir=${STATE_FILE%/*} commit
    mkdir -p -- "$dir"
    printf '%s\n' "$REPO" >"$dir/checkout"
    if commit=$(git -C "$REPO" rev-parse HEAD 2>/dev/null); then
        printf '%s\n' "$commit" >"$dir/commit"
    else
        rm -f -- "$dir/commit"
    fi
}

# ---------------- linking ----------------
# Gitignored files only exist on this machine: a fresh clone doesn't have them,
# and the repo's copy goes stale while the configs are real copies. So the live
# one moves into the repo, and whatever it replaces goes to the backup.
adopt_personal_files() {
    local item=$1 backup=$2 f
    while IFS= read -r -d '' f; do
        cmp -s -- "$HOME/$f" "$REPO/$f" && continue
        if [[ -e $REPO/$f ]]; then
            mkdir -p -- "$(dirname -- "$backup/repo/$f")"
            mv -- "$REPO/$f" "$backup/repo/$f"
        fi
        mkdir -p -- "$(dirname -- "$REPO/$f")"
        cp -p -- "$HOME/$f" "$REPO/$f"
    done < <(cd "$HOME" && find "$item" -type f -print0 | git -C "$REPO" check-ignore -z --stdin)
}

# Nothing live to adopt, e.g. a fresh clone: the same seeding as installing.
seed_personal_files() {
    local -a examples=()
    local f target
    mapfile -d '' -t examples < <(git -C "$REPO" ls-files -z -- '*.example')
    for f in "${examples[@]}"; do
        target=$REPO/${f%.example}
        if [[ ! -e $target ]]; then
            cp -p -- "$REPO/$f" "$target"
            info "Created ${f%.example} from its .example."
        fi
    done
}

warn_about_linked_configs() {
    local f color
    # stage_dotfiles rewrites these per machine, which a link can't do.
    for f in .config/kitty/kitty.conf .config/qt6ct/qt6ct.conf .config/ZapZap/ZapZap.conf; do
        if grep -E '/home/[^/]+/' "$REPO/$f" 2>/dev/null | grep -qv -- "$HOME/"; then
            warn "$f names another home directory - fix its paths by hand."
        fi
    done
    if [[ ! -x $REPO/.config/quickshell/helpers/auth ]]; then
        warn "The lock screen's helper isn't built, so it can't check your password: make -C ~/.config/quickshell/helpers"
    fi
    color=$(previous_color)
    if [[ $color != "$BASE_COLOR" ]]; then
        warn "Linked configs are the repo's own purple (#$BASE_COLOR), not your #$color. Restart your apps to see it."
    fi
}

link_configs() {
    local backup item dst
    local -a moved=()
    backup=$HOME/.config/purpura-backups/$(date +%Y%m%d-%H%M%S)
    say "Linking the configs to $REPO"
    for item in "$@"; do
        if [[ -e $HOME/$item ]]; then
            adopt_personal_files "$item" "$backup"
        fi
    done
    seed_personal_files
    for item in "$@"; do
        dst=$HOME/$item
        if [[ -e $dst ]]; then
            if diff -rq -- "$dst" "$REPO/$item" &>/dev/null; then
                rm -rf -- "$dst"
            else
                mkdir -p -- "$(dirname -- "$backup/$item")"
                mv -- "$dst" "$backup/$item"
                moved+=("$item")
            fi
        fi
        mkdir -p -- "$(dirname -- "$dst")"
        ln -s -- "$REPO/$item" "$dst"
    done
    info "$# configs linked."
    if ((${#moved[@]})); then
        info "Differed from the repo, so the live versions are in ${backup/#$HOME/\~}: ${moved[*]}"
    fi
    warn_about_linked_configs
}

unlink_configs() {
    local item dst target tmp count=0
    say "Unlinking the configs"
    for item in "$@"; do
        dst=$HOME/$item
        [[ -L $dst ]] || continue
        # A dangling link has nothing to copy, so it gets the repo's version.
        if [[ -e $dst ]]; then
            target=$(realpath -- "$dst")
        else
            target=$REPO/$item
        fi
        # All of it, not just what's tracked: personal files come along.
        tmp=$dst.purpura-new
        rm -rf -- "$tmp"
        cp -a -- "$target" "$tmp"
        rm -f -- "$dst"
        mv -- "$tmp" "$dst"
        count=$((count + 1))
    done
    info "$count links replaced with real copies."
}

# Configs other programs rewrite as they run, which through a link would keep
# changing the repo: fish its fish_variables, and KDE's GTK settings sync the
# GTK folders (cursor theme, window button assets). So they're never linked:
# a link from before this rule becomes a real copy, and a missing one gets one.
NEVER_LINKED=(.config/fish .config/gtk-3.0 .config/gtk-4.0)

ensure_real_copies() {
    local item dst
    local -a linked=()
    for item in "${NEVER_LINKED[@]}"; do
        dst=$HOME/$item
        if [[ -L $dst && $(realpath -m -- "$dst") == "$REPO/$item" ]]; then
            linked+=("$item")
        elif [[ ! -e $dst && ! -L $dst && -e $REPO/$item ]]; then
            mkdir -p -- "$(dirname -- "$dst")"
            cp -a -- "$REPO/$item" "$dst"
            info "Copied $item to ~/$item."
        fi
    done
    if ((${#linked[@]})); then
        unlink_configs "${linked[@]}"
    fi
}

# Whole directories under .config, but .local file by file: the directories
# there also hold things that aren't ours, like other color schemes.
toggle_links() {
    local item
    local -a items=() excludes=()
    ensure_real_copies
    for item in "${NEVER_LINKED[@]}"; do
        excludes+=(":(exclude)$item")
    done
    mapfile -d '' -t items < <(
        git -C "$REPO" ls-files -z -- .config "${excludes[@]}" | cut -z -d/ -f1,2 | sort -zu
        git -C "$REPO" ls-files -z -- .local
    )
    ((${#items[@]})) || die "No tracked configs found in $REPO - --link needs a git checkout."
    for item in "${items[@]}"; do
        if [[ -L $HOME/$item ]]; then
            unlink_configs "${items[@]}"
            record_install
            return
        fi
    done
    link_configs "${items[@]}"
    record_install
}

# ---------------- helpers ----------------
build_helpers() {
    local dir=$HOME/.config/quickshell/helpers pam=$HOME/.config/quickshell/pam.d/quickshell-auth
    say "Lock screen, visualizer, idle and Bluetooth helpers"
    # Built one at a time so a missing libcava only costs the visualizer.
    if make -C "$dir" auth >/dev/null; then
        info "Built helpers/auth (the lock screen's password check)."
    else
        warn "Building helpers/auth failed - without it the lock screen can't check your password. Fix the error above, then run: make -C ${dir/#$HOME/\~}"
    fi
    if make -C "$dir" cava_bridge >/dev/null; then
        info "Built helpers/cava_bridge (the dashboard's visualizer)."
    else
        warn "Building helpers/cava_bridge failed (needs libcava from the AUR) - the dashboard's visualizer stays empty until it builds: make -C ${dir/#$HOME/\~}"
    fi
    if make -C "$dir" idle_inhibit >/dev/null; then
        info "Built helpers/idle_inhibit (keeps auto-lock, auto-dim and auto-suspend off while a video plays)."
    else
        warn "Building helpers/idle_inhibit failed - apps that ask over D-Bus not to go idle (browsers playing a video) won't hold off auto-lock, auto-dim or auto-suspend until it builds: make -C ${dir/#$HOME/\~}"
    fi
    if make -C "$dir" bt_agent >/dev/null; then
        info "Built helpers/bt_agent (pairing Bluetooth devices from Settings > Connections)."
    else
        warn "Building helpers/bt_agent failed - Bluetooth devices that show or ask for a code can't be paired from Settings > Connections until it builds: make -C ${dir/#$HOME/\~} bt_agent"
    fi
    if ! cmp -s -- "$pam" /etc/pam.d/quickshell-auth; then
        info "Installing the lock screen's PAM config (needs sudo)."
        sudo install -Dm644 -- "$pam" /etc/pam.d/quickshell-auth
    fi
    if make -C "$dir" wallpaper >/dev/null; then
        info "Built the Purpura wallpaper's recolor and the avatar's Colorize edges."
    else
        warn "Building the Purpura wallpaper's recolor failed (it needs qsb, from qt6-shadertools) - until it builds, the Purpura wallpaper takes the color's hue but not its lightness, and the avatar's Colorize edges is only colorized: make -C ${dir/#$HOME/\~} wallpaper"
    fi
    build_hypr_plugin
    build_live_theme
}

# purpura's Hyprland plugin (helpers/hypr): a maximized window's border, dashed
# in the highlight color. Built for the Hyprland installed - only rebuilt when
# that's another one, or the plugin's changed - and loaded by purpura.lua at
# Hyprland's next start or reload (the --update's own, inside Hyprland).
build_hypr_plugin() {
    local dir=$HOME/.config/quickshell/helpers
    say "Hyprland plugin"
    if ! pkg-config --exists hyprland 2>/dev/null; then
        warn "Hyprland's headers aren't installed (they come with the hyprland package), so maximized windows keep a solid border - once they are: make -C ${dir/#$HOME/\~} hypr-plugin"
    elif make -C "$dir" hypr-plugin >/dev/null; then
        info "Built helpers/hypr/purpura.so (a maximized window's border, dashed)."
    else
        warn "Building purpura's Hyprland plugin failed - maximized windows keep a solid border until it builds: make -C ${dir/#$HOME/\~} hypr-plugin"
    fi
}

# ---------------- the live color ----------------
# A color picked in Settings > General > Style reaches open apps while the
# shell fades to it: purpura-themed (helpers/theme) serves it as the
# desktop's accent color - xdg-desktop-portal's "accent-color" setting -
# which GTK 4 follows, and a GTK 3 module and a Qt platform theme beside it
# take GTK 3 and Qt apps along. Each is built from source here and plugged
# in from where it's built. The configs apps only read when they start
# follow a moment later, through --recolor-live (recolor_live, below).
PORTAL_NAME=org.freedesktop.impl.portal.desktop.purpura

build_live_theme() {
    local dir=$HOME/.config/quickshell/helpers daemon=$LIVE_THEME/purpura-themed before
    say "Live color helpers"
    before=$(stat -c %Y -- "$daemon" 2>/dev/null || echo none)
    if make -C "$dir" theme-daemon >/dev/null; then
        info "Built helpers/theme/purpura-themed (hands a color picked in the shell to open apps)."
    else
        warn "Building helpers/theme/purpura-themed failed - open apps don't follow a color picked in Settings > General > Style until it builds: make -C ${dir/#$HOME/\~} theme-daemon"
    fi
    if pkg-config --exists gtk+-3.0 2>/dev/null; then
        if make -C "$dir" theme-gtk3 >/dev/null; then
            info "Built the GTK 3 module (GTK 3 apps follow it)."
        else
            warn "Building the GTK 3 module failed - GTK 3 apps keep the color they started in until it builds: make -C ${dir/#$HOME/\~} theme-gtk3"
        fi
    fi
    if ! command -v cmake >/dev/null; then
        warn "cmake isn't installed, so the Qt theme (Qt apps following it) isn't built - run without --no-packages, or install cmake, then: make -C ${dir/#$HOME/\~} theme-qt"
    elif make -C "$dir" theme-qt >/dev/null; then
        info "Built the Qt theme (Qt apps started from now on follow it)."
    else
        warn "Building the Qt theme failed - Qt apps keep the color they started in until it builds: make -C ${dir/#$HOME/\~} theme-qt"
    fi

    if [[ -x $daemon ]]; then
        setup_portal_backend
        # A new build replaces the one running; D-Bus starts it again on the
        # call below, as it does whenever it's first asked.
        if [[ $(stat -c %Y -- "$daemon") != "$before" ]]; then
            pkill -u "$EUID" -x purpura-themed 2>/dev/null || true
        fi
        read_live_accent "$PORTAL_NAME" org.freedesktop.impl.portal.Settings.Read >/dev/null || true
    fi
    apply_live_gtk "$HOME"
    hyprland_live_eval
}

# Writes TEXT (and a newline) to FILE when it doesn't hold that already;
# fails when there was nothing to write.
write_if_changed() {
    local file=$1 text=$2
    [[ -f $file && $(<"$file") == "$text" ]] && return 1
    mkdir -p -- "$(dirname -- "$file")"
    printf '%s\n' "$text" >"$file"
}

# Runs FILTER (a command and its arguments) over FILE, writing FILE back -
# in place - only when that changes it.
filter_file() {
    local file=$1 tmp
    shift
    tmp=$(mktemp) || return 1
    if "$@" <"$file" >"$tmp" && ! cmp -s -- "$tmp" "$file"; then
        cat -- "$tmp" >"$file"
    fi
    rm -f -- "$tmp"
}

# purpura-themed as where xdg-desktop-portal gets the desktop's settings
# from, ahead of the GTK portal: D-Bus starts it when it's first asked, and
# the portal takes the accent color from it. The portal's told when this
# changes anything.
setup_portal_backend() {
    local data=${XDG_DATA_HOME:-$HOME/.local/share} config=${XDG_CONFIG_HOME:-$HOME/.config}
    local conf system=/usr/share/xdg-desktop-portal/hyprland-portals.conf changed=0
    write_if_changed "$data/dbus-1/services/$PORTAL_NAME.service" "[D-BUS Service]
Name=$PORTAL_NAME
Exec=$LIVE_THEME/purpura-themed" && changed=1
    write_if_changed "$data/xdg-desktop-portal/portals/purpura.portal" "[portal]
DBusName=$PORTAL_NAME
Interfaces=org.freedesktop.impl.portal.Settings" && changed=1

    # The portal reads only the first hyprland-portals.conf it finds, so
    # yours starts as a copy of the system one (xdg-desktop-portal-
    # hyprland's) with purpura put first for the settings.
    conf=$config/xdg-desktop-portal/hyprland-portals.conf
    if [[ ! -f $conf ]]; then
        mkdir -p -- "${conf%/*}"
        if [[ -f $system ]]; then
            cp -- "$system" "$conf"
        else
            printf '[preferred]\ndefault=hyprland;gtk\n' >"$conf"
        fi
        changed=1
    fi
    local before
    before=$(<"$conf")
    filter_file "$conf" awk '
        function flush() { if (!done) print "org.freedesktop.impl.portal.Settings=purpura;gtk"; done = 1 }
        /^[[:space:]]*\[/ {
            if (inside) flush()
            inside = ($0 ~ /^[[:space:]]*\[preferred\][[:space:]]*$/)
            if (inside) seen = 1
            print; next
        }
        inside && /^[[:space:]]*org\.freedesktop\.impl\.portal\.Settings[[:space:]]*=/ {
            value = $0; sub(/^[^=]*=[[:space:]]*/, "", value)
            n = split(value, parts, ";"); out = "purpura"
            for (i = 1; i <= n; i++) {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", parts[i])
                if (parts[i] != "" && parts[i] != "purpura") out = out ";" parts[i]
            }
            print "org.freedesktop.impl.portal.Settings=" out; done = 1; next
        }
        { print }
        END {
            if (inside) flush()
            else if (!seen) { print "[preferred]"; print "org.freedesktop.impl.portal.Settings=purpura;gtk" }
        }'
    [[ $(<"$conf") == "$before" ]] || changed=1

    if ((changed)); then
        info "Set xdg-desktop-portal to take the accent color from purpura-themed (${conf/#$HOME/\~})."
        gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
            --method org.freedesktop.DBus.ReloadConfig >/dev/null 2>&1 || true
        systemctl --user try-restart xdg-desktop-portal.service >/dev/null 2>&1 || true
    fi
}

# The accent color DEST's METHOD (a Settings Read or ReadOne) answers with,
# as rrggbb.
read_live_accent() {
    local reply
    reply=$(gdbus call --session --timeout 10 --dest "$1" --object-path /org/freedesktop/portal/desktop \
        --method "$2" org.freedesktop.appearance accent-color 2>/dev/null) || return 1
    [[ $reply =~ \(([-+.0-9eE]+),\ ([-+.0-9eE]+),\ ([-+.0-9eE]+)\) ]] || return 1
    awk -v r="${BASH_REMATCH[1]}" -v g="${BASH_REMATCH[2]}" -v b="${BASH_REMATCH[3]}" 'BEGIN {
        if (r < 0 || r > 1 || g < 0 || g > 1 || b < 0 || b > 1) exit 1
        printf "%02x%02x%02x\n", r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5
    }'
}

# Whether apps get the accent color from purpura-themed: the portal answers
# with what it does (asked a few times, as they can differ by a frame while
# a color fades). With no session to ask - installing from a console - set
# up is taken for working.
portal_serves_accent() {
    local ours theirs try
    [[ -x $LIVE_THEME/purpura-themed ]] || return 1
    if ! have_session_bus; then
        [[ -f ${XDG_DATA_HOME:-$HOME/.local/share}/xdg-desktop-portal/portals/purpura.portal ]]
        return
    fi
    for ((try = 0; try < 5; try++)); do
        ours=$(read_live_accent "$PORTAL_NAME" org.freedesktop.impl.portal.Settings.Read) || return 1
        theirs=$(read_live_accent org.freedesktop.portal.Desktop org.freedesktop.portal.Settings.ReadOne) || return 1
        [[ $ours == "$theirs" ]] && return 0
        sleep 0.3
    done
    return 1
}

# Whether GTK 4 takes the desktop's accent color: 4.24 and later.
gtk4_follows_accent() {
    local version
    version=$(pkg-config --modversion gtk4 2>/dev/null) || version=$(pacman -Q gtk4 2>/dev/null) || return 1
    version=${version##* }  # pacman's "gtk4 1:4.24.1-1"
    version=${version#*:}
    version=${version%%-*}
    [[ $version =~ ^[0-9]+(\.[0-9]+)*$ ]] || return 1
    [[ $(printf '%s\n' 4.24 "$version" | sort -V | head -n 1) == 4.24 ]]
}

# gtk-modules in a GTK 3 settings.ini with MODULE (a path) last in it and any
# other build of ours taken out - or only taken out, for no MODULE.
set_gtk3_module() {
    filter_file "$1" awk -v mod="$2" '
        function flush() { if (!done && mod != "") print "gtk-modules=" mod; done = 1 }
        /^[[:space:]]*\[/ {
            if (inside) flush()
            inside = ($0 ~ /^[[:space:]]*\[Settings\][[:space:]]*$/)
            if (inside) seen = 1
            print; next
        }
        inside && /^[[:space:]]*gtk-modules[[:space:]]*=/ {
            value = $0; sub(/^[^=]*=[[:space:]]*/, "", value)
            n = split(value, parts, ":"); out = ""
            for (i = 1; i <= n; i++)
                if (parts[i] != "" && parts[i] !~ /libpurpura-gtk3-module\.so$/) out = out (out == "" ? "" : ":") parts[i]
            if (mod != "") out = out (out == "" ? "" : ":") mod
            if (out != "") print "gtk-modules=" out
            done = 1; next
        }
        { print }
        END {
            if (inside) flush()
            else if (!seen && mod != "") { print "[Settings]"; print "gtk-modules=" mod }
        }'
}

# The GTK settings the live color needs, made in ROOT: the stage, so the
# install brings them as they are already, and $HOME once they're built.
# GTK 3 loads the module from gtk-3.0/settings.ini; gtk-4.0/gtk.css has its
# @import of purpura-live.css only where GTK 4 gets the accent color from
# purpura-themed to fill it in - anywhere else, the colors it names would
# be missing.
apply_live_gtk() {
    local ini=$1/.config/gtk-3.0/settings.ini css=$1/.config/gtk-4.0/gtk.css module=""
    if [[ -f $LIVE_THEME/libpurpura-gtk3-module.so && -x $LIVE_THEME/purpura-themed ]]; then
        module=$LIVE_THEME/libpurpura-gtk3-module.so
    fi
    if [[ -f $ini && $(realpath -m -- "$ini") != "$REPO"/* ]]; then
        set_gtk3_module "$ini" "$module"
    fi
    [[ -f $css && $(realpath -m -- "$css") != "$REPO"/* ]] || return 0
    if gtk4_follows_accent && portal_serves_accent; then
        filter_file "$css" awk '
            { line[NR] = $0; if ($0 ~ /^@import .purpura-live\.css.;/) has = 1 }
            END {
                for (i = 1; i <= NR; i++) {
                    print line[i]
                    if (!has && line[i] ~ /^@import .colors\.css.;/) { print "@import '\''purpura-live.css'\'';"; has = 1 }
                }
            }'
    else
        filter_file "$css" sed "/^@import 'purpura-live\.css';/d"
    fi
}

# purpura-live.lua run in the Hyprland that's running (it runs at every
# start and reload): the borders kept for a color picked in the shell, and
# the Qt theme, once it's built, for apps started from here on.
hyprland_live_eval() {
    [[ -f $HOME/.config/hypr/purpura-live.lua ]] || return 0
    hyprland_eval "local live = loadfile(os.getenv('HOME') .. '/.config/hypr/purpura-live.lua'); if live then live(true) end"
}

# Lua run in the Hyprland that's running, if there is one.
hyprland_eval() {
    [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && command -v hyprctl >/dev/null || return 0
    hyprctl eval "$1" >/dev/null 2>&1 || warn "Hyprland didn't take: $1"
}

# Breeze draws focus and hover in kdeglobals' colors, which open Qt apps
# reread on this - once kdeglobals has the new ones.
poke_kde_colors() {
    local rel
    for rel in "${SYNCED[@]}"; do
        if [[ $rel == .config/kdeglobals || $rel == .local/share/color-schemes/* ]]; then
            gdbus emit --session --object-path /KGlobalSettings \
                --signal org.kde.KGlobalSettings.notifyChange 0 0 >/dev/null 2>&1 || true
            return 0
        fi
    done
}

# GTK on Wayland takes its theme, icons, cursor and font from GNOME's
# settings (org.gnome.desktop.interface) - Adwaita unless they're set - and
# not from gtk-3.0/settings.ini, so they're set to what settings.ini names.
# And the desktop's said to prefer dark there: the GTK portal hands that on
# as color-scheme, which Firefox (141 on) goes by over settings.ini's
# gtk-application-prefer-dark-theme, reading GNOME's unset "default" as
# light - its GTK dialogs (save, open, print) come up white. purpura-themed
# answers color-scheme too, ahead of the GTK portal; this is for when it
# isn't running, and for apps that read GNOME's settings themselves.
set_gnome_interface() {
    local schema=org.gnome.desktop.interface ini=$HOME/.config/gtk-3.0/settings.ini
    local keys pair key value want changed=()
    command -v gsettings >/dev/null || return 0
    keys=$(gsettings list-keys "$schema" 2>/dev/null) || return 0
    if ! have_session_bus; then
        info "No D-Bus session to set GNOME's interface settings in (GTK's theme on Wayland, and dark) - the next ./purpura.sh --update inside Hyprland does."
        return 0
    fi
    local pairs=(
        "gtk-theme=$(gtk_setting "$ini" gtk-theme-name)"
        "icon-theme=$(gtk_setting "$ini" gtk-icon-theme-name)"
        "cursor-theme=$(gtk_setting "$ini" gtk-cursor-theme-name)"
        "cursor-size=$(gtk_setting "$ini" gtk-cursor-theme-size)"
        "font-name=$(gtk_setting "$ini" gtk-font-name)"
        "color-scheme=prefer-dark"
    )
    for pair in "${pairs[@]}"; do
        key=${pair%%=*} value=${pair#*=}
        [[ -n $value ]] && grep -qxF -- "$key" <<<"$keys" || continue
        if [[ $key == cursor-size ]]; then
            want=$value
        else
            # As GVariant text, the way gsettings prints it.
            want=${value//\\/\\\\}
            want="'${want//\'/\\\'}'"
        fi
        [[ $(gsettings get "$schema" "$key" 2>/dev/null) == "$want" ]] && continue
        if gsettings set "$schema" "$key" "$want" 2>/dev/null; then
            changed+=("$key")
        else
            warn "Couldn't set GNOME's $key to $value (gsettings set $schema $key \"$want\")."
        fi
    done
    if ((${#changed[@]})); then
        info "Set GNOME's interface settings to purpura's (${changed[*]}) - GTK reads them on Wayland, and Firefox's dialogs go dark."
    fi
}

# KEY's value in a GTK settings.ini's [Settings], or nothing.
gtk_setting() {
    [[ -f $1 ]] || return 0
    awk -v key="$2" '
        /^[[:space:]]*\[/ { inside = ($0 ~ /^[[:space:]]*\[Settings\][[:space:]]*$/); next }
        inside {
            name = $0; sub(/[[:space:]]*=.*/, "", name); gsub(/^[[:space:]]+/, "", name)
            if (name == key && index($0, "=")) {
                value = substr($0, index($0, "=") + 1)
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
                print value; exit
            }
        }' "$1"
}

# Whether there's a D-Bus session to talk to - not when installing from a
# console.
have_session_bus() {
    gdbus call --session --timeout 3 --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.GetId >/dev/null 2>&1
}

# One recolor at a time: an install and --recolor-live, or two of those.
# Held until the script exits; waited for at most TIMEOUT seconds, if given.
lock_recolor() {
    command -v flock >/dev/null || return 0
    mkdir -p -- "$STATE_DIR"
    exec 9>"$STATE_DIR/recolor.lock"
    flock ${1:+-w "$1"} 9 || die "Another recolor (an install?) is still going - try again once it's done."
}

# What --recolor-live recolors: the version installed, so a color picked in
# the shell doesn't also bring in whatever the checkout's been pulled to
# since - the working tree while that's still at the commit installed (as
# --install took it, edits not committed yet included), else that commit.
# Only what the color's in - the files recolor.py recolors - and of that,
# not:
#  - the shell's own files: it's in the color already, and changing them
#    would reload it;
#  - personal files (from an .example): yours, and only seeded once;
#  - qt6ct's folder: every open Qt app reloads its theme when that changes,
#    and the colors aren't read from it (the palette is
#    ~/.local/share/color-schemes/PurpleBlack.colors) - --install brings it
#    along next time;
#  - the wallpapers: default.png stays in purpura's own color, and the
#    wallpaper recolors it as it's shown.
stage_for_live_recolor() {
    local commit="" head="" rel from_commit=0
    local -a files=() candidates=() keep=()
    if [[ -n ${STAGE:-} && -d $STAGE ]]; then
        rm -rf -- "$STAGE"
    fi
    STAGE=$(mktemp -d)
    trap 'rm -rf "$STAGE"' EXIT
    [[ -r $STATE_DIR/commit ]] && commit=$(<"$STATE_DIR/commit")
    head=$(git -C "$REPO" rev-parse HEAD 2>/dev/null) || head=""
    if [[ -n $commit && -n $head && $commit != "$head" ]] && git -C "$REPO" cat-file -e "$commit^{commit}" 2>/dev/null; then
        from_commit=1
        mapfile -d '' -t files < <(git -C "$REPO" ls-tree -r -z --name-only "$commit" -- .config .local)
    else
        mapfile -d '' -t files < <(tracked_files)
    fi
    for rel in "${files[@]}"; do
        case $rel in
            .config/quickshell/* | .config/qt6ct/* | *.example | .config/hypr/wallpapers/*) continue ;;
        esac
        ((from_commit)) || [[ -f $REPO/$rel ]] || continue
        candidates+=("$rel")
    done
    ((${#candidates[@]})) || return 0

    mapfile -d '' -t keep < <(cd "$REPO" && "${RECOLOR[@]}" --themed "${candidates[@]}")
    ((${#keep[@]})) || return 0

    if ((from_commit)); then
        git -C "$REPO" archive "$commit" -- "${keep[@]}" | tar -x -C "$STAGE"
    else
        printf '%s\0' "${keep[@]}" | tar -C "$REPO" --null -T - -cf - | tar -x -C "$STAGE"
    fi
    fix_home_paths
}

# --recolor-live COLOR: what the shell runs right after a color's picked in
# Settings > General > Style (components/common/Theme.qml), once the shell,
# Hyprland's borders and the open GTK and Qt apps have faded to it. Brings
# along what apps only read when they start - recolored from the version
# installed, the same way --install does it - and hands kitty and Breeze
# theirs. Hyprland's borders are worked out again from hyprland.lua as it is
# now (the shell runs this when that changes, too), kept for Hyprland's
# reloads and handed over. In the background: it asks nothing, warnings go
# to the shell's log, the rest to $STATE_DIR/recolor-live.log.
recolor_live() {
    local picked hypr=$HOME/.config/hypr/hyprland.lua
    COLOR=$(normalize_hex "$COLOR") || die "--recolor-live wants a hex color like 00c8ff"
    command -v python3 >/dev/null || die "Recoloring the configs needs python3."
    lock_recolor 600
    exec >"$STATE_DIR/recolor-live.log"
    printf '%s: --recolor-live %s\n' "$(date '+%F %T')" "#$COLOR"

    # A color picked since has its own run coming (or waiting here).
    picked=$(current_color)
    if [[ $picked != "$COLOR" ]]; then
        info "#$picked was picked since, so that one's run recolors."
        return 0
    fi

    if [[ -f $hypr ]]; then
        keep_hypr_borders "$hypr"
        hand_hypr_borders
    fi
    if [[ $(previous_color) == "$COLOR" ]]; then
        info "The configs are in #$COLOR already."
        # The palette style may be what changed (Settings > General > Style).
        apply_matugen
        return 0
    fi

    stage_for_live_recolor
    recolor_stage_text
    apply_live_gtk "$STAGE"
    SYNC_BACKUP=$HOME/.config/purpura-backups/last-color-change
    sync_stage
    printf '#%s\n' "$COLOR" >"$STATE_FILE"
    # Before kitty's told to reload, so it takes both at once.
    apply_matugen
    pkill -USR1 -u "$EUID" -x kitty || true
    poke_kde_colors
    refresh_avatar
    info "Done."
}

# ---------------- the avatar ----------------
# avatarsettings.json's KEY (written by the Style page), or DEFAULT.
avatar_setting() {
    local value=""
    if [[ -r $AVATAR_SETTINGS ]] && command -v jq >/dev/null; then
        value=$(jq -r --arg key "$1" 'if type == "object" and has($key) then .[$key] | tostring else empty end' \
            "$AVATAR_SETTINGS" 2>/dev/null) || value=""
    fi
    printf '%s' "${value:-$2}"
}

# How the avatar follows the color - Settings > General > Style > Avatar's
# "Follow accent": off, colorize, colorize-inverted, colorize-edges or
# shift-hue. Saved
# before there were these, it's recolor, which was shift-hue.
avatar_mode() {
    local mode
    mode=$(avatar_setting mode "")
    case $mode in
        off | colorize | colorize-inverted | colorize-edges | shift-hue) ;;
        *) if [[ $(avatar_setting recolor false) == true ]]; then mode=shift-hue; else mode=off; fi ;;
    esac
    printf '%s' "$mode"
}

# The avatar SRC as rofi draws it, written to $AVATAR.new with ImageMagick:
# cut to a little wider than rofi/purpura.rasi's picture (442 x 426), made
# twice that for a HiDPI screen - rofi scales it to the picture's height and
# repeats it to fill any room left, so this leaves none - and in COLOR the
# way MODE has it, as the shell's own avatars are (wallpaper/Recolored.qml),
# live:
# - colorize: every pixel given the color's HSL hue and saturation, keeping
#   its own lightness; colorize-inverted: light and dark swapped first;
#   colorize-edges: only its edges, on black - each pixel's lightness how
#   sharply the picture's lightness changes there (a Sobel filter, |x| +
#   |y|, as wallpaper/edges.frag has it), leveled to the color's: times
#   it, so the sharpest edges are the color itself, not white.
# - shift-hue: the hue and colorfulness moved from BASE_COLOR to COLOR, the
#   way the Purpura wallpaper's are.
avatar_for_rofi() {
    local src=$1 mode=$2 args hsl hue saturation lightness
    local color=()
    command -v magick >/dev/null || return
    case $mode in
        colorize | colorize-inverted)
            hsl=$("${RECOLOR[@]}" --to "$COLOR" --colorize 2>/dev/null) || return
            read -r hue saturation _ <<<"$hsl"
            if [[ $mode == colorize-inverted ]]; then
                color=(-channel RGB -negate +channel)
            fi
            color+=(-colorspace HSL -channel R -evaluate set "$hue%" -channel G -evaluate set "$saturation%"
                +channel -colorspace sRGB)
            ;;
        colorize-edges)
            hsl=$("${RECOLOR[@]}" --to "$COLOR" --colorize 2>/dev/null) || return
            read -r hue saturation lightness <<<"$hsl"
            # Lightness over black; each Sobel direction's half clamped, so
            # the four add up to |x| + |y| with or without HDRI.
            color=(-background black -alpha remove -alpha off -colorspace HSL -channel B -separate +channel
                -write mpr:light +delete
                '(' mpr:light -morphology Convolve Sobel:0 -clamp ')'
                '(' mpr:light -morphology Convolve Sobel:90 -clamp ')'
                '(' mpr:light -morphology Convolve Sobel:180 -clamp ')'
                '(' mpr:light -morphology Convolve Sobel:270 -clamp ')'
                -evaluate-sequence Add -clamp -evaluate multiply "$(awk -v l="$lightness" 'BEGIN { print l / 100 }')"
                -write mpr:edges +delete
                '(' mpr:edges -evaluate set "$hue%" ')' '(' mpr:edges -evaluate set "$saturation%" ')' mpr:edges
                -set colorspace HSL -combine -colorspace sRGB)
            ;;
        shift-hue)
            if [[ $COLOR != "$BASE_COLOR" ]]; then
                args=$("${RECOLOR[@]}" --from "$BASE_COLOR" --to "$COLOR" --modulate 2>/dev/null) || return
                color=(-modulate "$args")
            fi
            ;;
    esac
    magick "$src[0]" -resize '900x852^' -gravity center -extent 900x852 +repage "${color[@]}" \
        "PNG:$AVATAR.new" 2>/dev/null
}

# The avatar rofi shows ($AVATAR): the image picked in Settings > General >
# Style > Avatar, ~/.face by default - a copy cut to fit and following the
# color (avatar_for_rofi), or without ImageMagick, linked to as it is. Never
# fails the run.
refresh_avatar() {
    local src
    src=$(avatar_setting path "")
    [[ $src == /* ]] || src=$HOME/.face
    mkdir -p -- "${AVATAR%/*}"
    if [[ -r $src ]] && avatar_for_rofi "$src" "$(avatar_mode)"; then
        mv -f -- "$AVATAR.new" "$AVATAR"
    else
        rm -f -- "$AVATAR.new"
        ln -sfn -- "$src" "$AVATAR" || warn "Couldn't point rofi's avatar at ${src/#$HOME/\~}."
    fi
}

# ---------------- matugen ----------------
# The rest of the palette: matugen carries the color - in the Purpura style,
# the default, as shades of it on black (.config/purpura/matugen/purpura.toml);
# in any of matugen's own, as a whole Material palette worked out from it
# (config.toml) - on to what purpura's own recolor doesn't cover: kitty's 16
# colors, fish's syntax colors and the tide prompt, mpv's controls (uosc),
# Firefox (through Pywalfox), btop and hyprtoolkit (Hyprland's own apps, which
# read ~/.config/hypr/hyprtoolkit.conf again as matugen rewrites it). Here each
# gets its colors. Then your own
# ~/.config/matugen/config.toml, if you have one, runs with the same color, so
# whatever has a matugen template follows the color too. Run by --install and
# by every --recolor-live: after a color's picked, and after the palette style
# changes (Settings > General > Style), the color the same. Never fails the
# run: an app it couldn't do keeps the colors it has.
MATUGEN_TYPES=(purpura scheme-fidelity scheme-content scheme-tonal-spot scheme-expressive
    scheme-vibrant scheme-rainbow scheme-fruit-salad scheme-neutral scheme-monochrome)

# matugensettings.json's KEY (written by the Style page), or DEFAULT.
matugen_setting() {
    local value=""
    if [[ -r $MATUGEN_SETTINGS ]] && command -v jq >/dev/null; then
        value=$(jq -r --arg key "$1" 'if type == "object" and has($key) then .[$key] | tostring else empty end' \
            "$MATUGEN_SETTINGS" 2>/dev/null) || value=""
    fi
    printf '%s' "${value:-$2}"
}

# A file's checksum, or nothing for one that isn't there.
file_sum() {
    if [[ -f $1 ]]; then
        cksum <"$1"
    fi
}

apply_matugen() {
    local type config scheme out kitty=$HOME/.config/kitty/purpura-colors.conf kitty_before
    ensure_mpv_colors
    if ! command -v matugen >/dev/null; then
        info "matugen isn't installed, so the terminal, fish, mpv, Firefox, btop and hyprtoolkit keep the colors they have (it's in the package list - run without --no-packages, or install matugen)."
        return 0
    fi
    if [[ ! -f $MATUGEN_CONFIG ]]; then
        warn "${MATUGEN_CONFIG/#$HOME/\~} is missing, so the terminal, fish, mpv, Firefox, btop and hyprtoolkit keep the colors they have - ./purpura.sh --install brings it back."
        return 0
    fi
    type=$(matugen_setting type purpura)
    if [[ " ${MATUGEN_TYPES[*]} " != *" $type "* ]]; then
        warn "Unknown palette style \"$type\" in ${MATUGEN_SETTINGS/#$HOME/\~} - using Purpura's."
        type=purpura
    fi
    # The Purpura style is a config of its own, not one of matugen's styles -
    # which then makes no difference to it, nor to your own config's run.
    config=$MATUGEN_CONFIG scheme=$type
    if [[ $type == purpura ]]; then
        config=$MATUGEN_PURPURA_CONFIG scheme=scheme-fidelity
        if [[ ! -f $config ]]; then
            warn "${config/#$HOME/\~} is missing, so the terminal, fish, mpv, Firefox, btop and hyprtoolkit keep the colors they have - ./purpura.sh --install brings it back."
            return 0
        fi
    fi

    keep_old_hyprtoolkit
    kitty_before=$(file_sum "$kitty")
    # --continue-on-error: one template that fails leaves the others to go.
    if out=$(matugen color hex "#$COLOR" -c "$config" -m dark -t "$scheme" --continue-on-error 2>&1); then
        info "matugen: the #$COLOR palette ($type) for the terminal, fish, mpv, Firefox, btop and hyprtoolkit."
    else
        warn "matugen couldn't write the #$COLOR palette - the terminal, fish, mpv, Firefox, btop and hyprtoolkit keep the colors they have:"
        printf '%s\n' "$out" >&2
    fi

    if [[ $(file_sum "$kitty") != "$kitty_before" ]]; then
        pkill -USR1 -u "$EUID" -x kitty || true
    fi
    matugen_fish
    matugen_firefox
    matugen_btop
    matugen_user_config "$scheme"
}

# ~/.config/hypr/hyprtoolkit.conf was one of the configs, recolored like the
# rest, until matugen took it over: the one from before - edited, maybe - goes
# to the backups, once.
keep_old_hyprtoolkit() {
    local file=$HOME/.config/hypr/hyprtoolkit.conf stamp=$STATE_DIR/hyprtoolkit-from-matugen backup
    [[ -e $stamp ]] && return 0
    if [[ -f $file ]] && ! grep -q '^# Written by matugen' "$file"; then
        backup=$HOME/.config/purpura-backups/$(date +%Y%m%d-%H%M%S)/.config/hypr
        mkdir -p -- "$backup" && cp -p -- "$file" "$backup/" &&
            info "hyprtoolkit.conf comes from matugen now, in the palette - the one from before is in ${backup/#$HOME/\~}."
    fi
    mkdir -p -- "$STATE_DIR" && : >"$stamp"
}

# mpv.conf includes purpura-colors.conf, which matugen writes - but not
# without matugen, and mpv complains about a file it can't find.
ensure_mpv_colors() {
    local file=$HOME/.config/mpv/purpura-colors.conf
    [[ -f $HOME/.config/mpv/mpv.conf && ! -e $file ]] || return 0
    printf '%s\n' "# uosc's colors from purpura's accent, once matugen has written them (see mpv.conf)." >"$file"
}

# Universal variables, so every open fish takes them at once.
matugen_fish() {
    local file=$MATUGEN_OUT/fish-colors.fish
    [[ -f $file ]] && command -v fish >/dev/null || return 0
    if fish "$file" >/dev/null 2>&1; then
        info "fish: its syntax colors and the tide prompt (open terminals too)."
    else
        warn "fish couldn't take its colors from ${file/#$HOME/\~} - it keeps the ones it has."
    fi
}

# The PYWALFOX_BROWSERS found, one line each: name|installed (0/1)|Flatpak (0/1).
pywalfox_browsers() {
    local entry name program id folder native flatpak
    for entry in "${PYWALFOX_BROWSERS[@]}"; do
        IFS='|' read -r name program id folder <<<"$entry"
        native=0 flatpak=0
        command -v "$program" >/dev/null && native=1
        command -v flatpak >/dev/null && flatpak info "$id" >/dev/null 2>&1 && flatpak=1
        ((native || flatpak)) && printf '%s|%s|%s\n' "$name" "$native" "$flatpak"
    done
    return 0
}

# Pywalfox itself: pipx's, from PyPI (~/.local/bin, which needn't be on the
# PATH here), or else one installed some other way.
pywalfox_bin() {
    local bin=${PIPX_BIN_DIR:-$HOME/.local/bin}/pywalfox
    if [[ -x $bin ]]; then
        printf '%s' "$bin"
    else
        command -v pywalfox
    fi
}

# Pywalfox from PyPI with pipx - the AUR's python-pywalfox isn't kept up.
# Upgraded on every run, and put back together when it can't be (pipx's
# copies stop working when Arch moves to a new Python).
install_pywalfox() {
    local listed out
    if ! command -v pipx >/dev/null; then
        warn "pipx isn't installed, so Pywalfox isn't either - the browsers keep their colors."
        return 0
    fi
    listed=$(pipx list --short 2>/dev/null || true)
    if grep -q '^pywalfox ' <<<"$listed"; then
        pipx upgrade pywalfox >/dev/null 2>&1 || pipx reinstall pywalfox >/dev/null 2>&1 ||
            warn "Couldn't bring Pywalfox up to date (pipx upgrade pywalfox)."
    elif out=$(pipx install pywalfox 2>&1); then
        info "Pywalfox, from PyPI (pipx install pywalfox)."
    else
        warn "Couldn't install Pywalfox (pipx install pywalfox) - the browsers keep their colors:"
        printf '%s\n' "$out" >&2
        return 0
    fi
    if pacman -Qq python-pywalfox &>/dev/null; then
        info "Pywalfox comes from pipx now, so the AUR's python-pywalfox isn't needed: sudo pacman -Rns python-pywalfox"
    fi
}

# Writes $2 to the file $1 unless it holds it already: 0 if it was written.
put_if_changed() {
    [[ -f $1 && $(<"$1") == "$2" ]] && return 1
    mkdir -p -- "${1%/*}" && printf '%s\n' "$2" >"$1"
}

# Pywalfox's native messaging manifest, for the add-on, naming $1 to start.
pywalfox_manifest() {
    jq -n --arg path "$1" '{name: "pywalfox",
        description: "Automatically theme your browser using the colors generated by Pywal",
        path: $path, type: "stdio", allowed_extensions: ["pywalfox@frewacom.org"]}'
}

# The add-on talks to Pywalfox through a native messaging host: a manifest in
# the browser's native-messaging-hosts/ naming a program that runs
# `pywalfox start` - what `pywalfox install` sets up, written here instead
# so it's pipx's pywalfox, wherever that is, and for every browser found:
#  - Installed: ~/.mozilla, ~/.waterfox or ~/.librewolf, naming a script in
#    ~/.local/share/purpura.
#  - As a Flatpak, which can't start a program outside its sandbox, where
#    pywalfox is: the Flatpak's own folder (~/.var/app/<Flatpak>/), naming a
#    script there that has flatpak-spawn --host start it outside. And the
#    Flatpak is let talk to org.freedesktop.Flatpak, which that needs - as
#    Pywalfox's README sets it up. That lets the browser start any program
#    outside its sandbox, not just Pywalfox.
# Only what isn't set up already is touched; a browser that was has to be
# restarted once.
pywalfox_register() {
    local pywalfox host=${XDG_DATA_HOME:-$HOME/.local/share}/purpura/pywalfox-host
    local entry name program id folder native flatpak wrapper script permissions
    local -a fresh=()
    pywalfox=$(pywalfox_bin) || return 0
    while IFS='|' read -r name native flatpak; do
        [[ -n $name ]] || continue
        entry=$(printf '%s\n' "${PYWALFOX_BROWSERS[@]}" | grep -m1 "^$name|")
        IFS='|' read -r name program id folder <<<"$entry"
        if ((native)); then
            script=$(printf '%s\n' "#!/bin/sh" \
                "# Written by purpura.sh: Pywalfox's helper, for the browsers' add-on." \
                "exec $(printf '%q' "$pywalfox") start")
            put_if_changed "$host" "$script" && fresh+=("$name")
            chmod +x -- "$host"
            put_if_changed "$HOME/$folder/native-messaging-hosts/pywalfox.json" "$(pywalfox_manifest "$host")" &&
                fresh+=("$name")
        fi
        ((flatpak)) || continue
        wrapper=$HOME/.var/app/$id/pywalfox-host
        script=$(printf '%s\n' "#!/bin/sh" \
            "# Written by purpura.sh: Pywalfox's helper for $name's Flatpak, started" \
            "# outside its sandbox, where pywalfox and the colors are." \
            "exec flatpak-spawn --host $(printf '%q' "$pywalfox") start")
        put_if_changed "$wrapper" "$script" && fresh+=("$name (Flatpak)")
        chmod +x -- "$wrapper"
        put_if_changed "$HOME/.var/app/$id/$folder/native-messaging-hosts/pywalfox.json" "$(pywalfox_manifest "$wrapper")" &&
            fresh+=("$name (Flatpak)")
        # Read first: grep -q quitting early would fail the pipe (pipefail).
        permissions=$({ flatpak info --show-permissions "$id"; flatpak override --user --show "$id"; } 2>/dev/null || true)
        if ! grep -qx 'org.freedesktop.Flatpak=talk' <<<"$permissions"; then
            if flatpak override --user --talk-name=org.freedesktop.Flatpak "$id"; then
                fresh+=("$name (Flatpak)")
                info "Let $name's Flatpak start Pywalfox outside its sandbox (flatpak override --user --talk-name=org.freedesktop.Flatpak $id) - it can start other programs there too now."
            else
                warn "Couldn't let $name's Flatpak start Pywalfox outside its sandbox - it keeps its colors."
            fi
        fi
    done < <(pywalfox_browsers)
    ((${#fresh[@]})) || return 0
    local names which=it
    names=$(printf '%s\n' "${fresh[@]}" | awk '!seen[$0]++' | paste -sd, - | sed 's/,/, /g')
    [[ $names == *,* ]] && which=each
    info "Pywalfox is set up for $names: restart $which once, add the Pywalfox add-on if it isn't there ($PYWALFOX_ADDON), and press its \"Fetch Pywal colors\"."
}

# Pywalfox reads ~/.cache/wal/colors.json (pywal's), and `pywalfox update`
# has the add-on in every open browser fetch it again. With the browser
# closed, the add-on fetches it when it starts - once it's been fetched the
# first time ("Fetch Pywal colors" in the add-on, or the first update with
# the browser open). Not with Theme Firefox turned off (Settings > General >
# Style > Palette): the browsers keep the colors they have.
matugen_firefox() {
    local file=$MATUGEN_OUT/pywalfox.json wal=${XDG_CACHE_HOME:-$HOME/.cache}/wal/colors.json pywalfox
    [[ -f $file ]] && pywalfox=$(pywalfox_bin) || return 0
    [[ $(matugen_setting firefox true) == true ]] || return 0
    pywalfox_register
    mkdir -p -- "${wal%/*}"
    if ! cmp -s -- "$file" "$wal"; then
        cp -- "$file" "$wal"
        "$pywalfox" update >/dev/null 2>&1 || true
        info "Firefox: Pywalfox has the new colors."
    fi
}

# A theme for btop to pick, where btop's been set up.
matugen_btop() {
    local file=$MATUGEN_OUT/btop.theme themes=$HOME/.config/btop/themes
    [[ -f $file && -d $HOME/.config/btop ]] || return 0
    mkdir -p -- "$themes"
    cmp -s -- "$file" "$themes/purpura.theme" || cp -- "$file" "$themes/purpura.theme"
}

# Your own matugen config, with the same color and palette style - unless
# that's turned off in Settings > General > Style.
matugen_user_config() {
    local type=$1 config=${XDG_CONFIG_HOME:-$HOME/.config}/matugen/config.toml out
    [[ -f $config && $(matugen_setting userConfig true) == true ]] || return 0
    if out=$(matugen color hex "#$COLOR" -c "$config" -m dark -t "$type" --continue-on-error 2>&1); then
        info "matugen: your own ${config/#$HOME/\~} in #$COLOR too."
    else
        warn "Your own ${config/#$HOME/\~} didn't go through with #$COLOR:"
        printf '%s\n' "$out" >&2
    fi
}

# ---------------- the running shell ----------------
# Quickshell reloads the moment one of its files changes - here, the first of
# the many an install replaces, the rest still the old ones - and again for
# each after it. A reload like that hands the old windows to the half-new
# code, and it can bring the whole shell down (a crash in QWindow::setScreen),
# though everything's installed by then. So when an install changes the
# shell's files, the shell's stopped first - hyprsunset with it, which it
# respawns - and started again once everything's in place, through Hyprland,
# as at login. Not while the screen's locked: the lock is the shell's, and a
# session whose lock goes away stays locked with nothing to unlock it.
shell_pids() {
    session_pids 'qs|quickshell'
}

# What pgrep -x PATTERN finds, but the wallpaper: a qs of its own
# (~/.config/quickshell/wallpaper), which isn't the shell, never has to be
# stopped for a new color (it follows it, live), and would only leave the
# screen black meanwhile.
session_pids() {
    local pid
    local -a pids=()
    mapfile -t pids < <(pgrep -u "$EUID" -x "$1" || true)
    for pid in "${pids[@]}"; do
        is_wallpaper "$pid" || printf '%s\n' "$pid"
    done
}

is_wallpaper() {
    local cmd
    cmd=$(tr '\0' ' ' <"/proc/$1/cmdline" 2>/dev/null) || return 1
    [[ $cmd == *"/quickshell/wallpaper"* ]]
}

# The wallpaper doesn't reload itself as its files change - it would, halfway
# through an update - so one that's running is started again once they're all
# in place and its recolor's built, if any of it changed.
wallpaper_sum() {
    { cat -- "$HOME"/.config/quickshell/wallpaper/* 2>/dev/null || true; } | cksum
}

restart_wallpaper() {
    local pid out
    local -a pids=()
    [[ $(wallpaper_sum) != "$WALLPAPER_SUM" ]] || return 0
    [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && command -v hyprctl >/dev/null || return 0
    mapfile -t pids < <(pgrep -u "$EUID" -x 'qs|quickshell' || true)
    for pid in "${pids[@]}"; do
        if is_wallpaper "$pid"; then
            stop_pids "$pid"
        fi
    done
    out=$(hyprctl dispatch 'hl.dsp.exec_cmd("~/.config/hypr/scripts/wallpaper.sh")' 2>&1) || true
    [[ $out == *ok* ]] || warn "Couldn't start the wallpaper again (${out:-no answer from Hyprland}) - start it with: ~/.config/hypr/scripts/wallpaper.sh"
}

shell_locked() {
    [[ $(qs ipc call lockscreen isLocked 2>/dev/null) == true ]]
}

# Whether installing the stage changes any of the shell's own files: one
# that's new or different, or one the repo no longer has (see sync_stage).
# A file linked into this checkout has already changed with it.
stage_changes_shell() {
    local rel live=$HOME/.config/quickshell
    [[ -d $STAGE/.config/quickshell ]] || return 1
    while IFS= read -r -d '' rel; do
        [[ $(realpath -m -- "$HOME/$rel") == "$REPO"/* ]] && continue
        cmp -s -- "$STAGE/$rel" "$HOME/$rel" || return 0
    done < <(cd "$STAGE" && find .config/quickshell -type f -print0)
    if [[ -d $live/components && $(realpath -m -- "$live/components") != "$REPO"/* ]]; then
        while IFS= read -r -d '' rel; do
            [[ -e $STAGE/.config/quickshell/components/$rel ]] || return 0
        done < <(cd "$live/components" && find . \( -type f -o -type l \) -printf '%P\0')
    fi
    return 1
}

stop_shell_for_update() {
    local -a pids=()
    mapfile -t pids < <(shell_pids)
    ((${#pids[@]})) || return 0
    # Only when it can be brought back.
    [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && command -v hyprctl >/dev/null || return 0
    stage_changes_shell || return 0
    if shell_locked; then
        info "The screen is locked - carrying on once it's unlocked."
        while shell_locked; do sleep 5; done
    fi
    info "Stopping the shell while its files are replaced - it starts again at the end."
    mapfile -t -O "${#pids[@]}" pids < <(pgrep -u "$EUID" -x hyprsunset || true)
    SHELL_STOPPED=1
    stop_pids "${pids[@]}"
}

# The shell started again, if stop_shell_for_update stopped it and nothing
# else (restart_apps) has - and waited for, so whatever runs next (the
# updater's own check) finds it there.
start_shell() {
    local out try
    ((SHELL_STOPPED)) || return 0
    SHELL_STOPPED=0
    [[ -z $(shell_pids) ]] || return 0
    out=$(hyprctl dispatch 'hl.dsp.exec_cmd("qs")' 2>&1) || true
    if [[ $out != *ok* ]]; then
        warn "Couldn't start the shell again (${out:-no answer from Hyprland}) - start it with: qs"
        return 0
    fi
    for ((try = 0; try < 50; try++)); do
        [[ -n $(qs ipc call lockscreen isLocked 2>/dev/null) ]] && break
        sleep 0.2
    done
    info "The shell's running again."
}

# ---------------- open apps ----------------
# Apps read their theme when they start, so a new color only takes over
# completely once everything open has been restarted. The warning comes
# before any of the work, leaving time to save; the closing comes last.
warn_about_closing_apps() {
    [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && $COLOR != "$(current_color)" ]] || return 0
    command -v hyprctl >/dev/null || return 0
    say "Open apps"
    warn "Changing the color closes EVERYTHING that's open when the install finishes: every window on every workspace, browsers and games included. Anything unsaved is lost, so save your work now."
    info "This terminal stays open. The shell (qs), the polkit agent and Solaar restart by themselves, and the wallpaper changes color without restarting; everything else you reopen yourself."
    if ask "Close everything when the install finishes?" y; then
        CLOSE_APPS=1
    else
        info "Leaving them open - they keep the old color until restarted."
    fi
}

# Every open window's PID, except this terminal and Hyprland itself.
window_pids() {
    local pid=$$
    local -a spared=()
    while ((pid > 1)); do
        spared+=("$pid")
        pid=$(ps -o ppid= -p "$pid") || break
        pid=${pid//[^0-9]/}
    done
    mapfile -t -O "${#spared[@]}" spared < <(pgrep -u "$EUID" -x Hyprland)
    # X11 windows can report 0 or -1, which `kill` takes to mean every
    # process in the session.
    hyprctl -j clients | jq -r '.[].pid | select(. > 1)' | sort -un | while read -r pid; do
        [[ " ${spared[*]} " == *" $pid "* ]] || printf '%s\n' "$pid"
    done
}

# SIGTERM to let them exit cleanly, SIGKILL whatever's still up after 5s.
stop_pids() {
    local pid try
    local -a alive=("$@")
    ((${#alive[@]})) || return 0
    kill -TERM -- "${alive[@]}" 2>/dev/null || true
    for ((try = 0; try < 50; try++)); do
        set -- "${alive[@]}"
        alive=()
        for pid in "$@"; do
            if kill -0 -- "$pid" 2>/dev/null; then
                alive+=("$pid")
            fi
        done
        ((${#alive[@]})) || return 0
        sleep 0.1
    done
    kill -KILL -- "${alive[@]}" 2>/dev/null || true
}

restart_apps() {
    local entry pattern cmd out
    local -a pids=() found=()
    # The reload below reverts what these two replay: the mouse sensitivity,
    # and the monitor layout for a hyprland.lua that doesn't load
    # monitordefault.lua (apply-monitors.sh also sends each monitor home).
    local -a commands=("$HOME/.config/hypr/scripts/apply-monitors.sh" "$HOME/.config/hypr/scripts/apply-peripherals.sh")
    say "Closing everything open"
    if command -v jq >/dev/null; then
        mapfile -t pids < <(window_pids)
    else
        warn "jq isn't installed, so windows can't be listed - they stay open in the old color."
    fi
    for entry in "${SESSION_PROGRAMS[@]}"; do
        pattern=${entry%%:*}
        cmd=${entry#*:}
        mapfile -t found < <(session_pids "$pattern")
        ((${#found[@]})) || continue
        pids+=("${found[@]}")
        if [[ -n $cmd ]]; then
            commands+=("$cmd")
        fi
    done
    stop_pids "${pids[@]}"

    say "Restarting the session"
    hyprctl reload >/dev/null || warn "hyprctl reload failed - run it by hand for the new border color."
    # Through Hyprland, so they don't depend on this terminal staying open.
    for cmd in "${commands[@]}"; do
        out=$(hyprctl dispatch "hl.dsp.exec_cmd(\"$cmd\")" 2>&1) || true
        if [[ $out == *ok* ]]; then
            info "Started ${cmd/#$HOME/\~}"
        else
            warn "Couldn't start ${cmd/#$HOME/\~}: $out - run it by hand."
        fi
    done
    # kitty rereads its config on this, for the terminal that stayed open.
    pkill -USR1 -u "$EUID" -x kitty || true
    APPS_RESTARTED=1
}

# What --update (the updater) does last, inside Hyprland: its config
# reloaded, so it runs what the update brought - Hyprland reloads by itself
# only when hyprland.lua changes, not purpura.lua, workspace.lua and the rest
# it loads with loadfile/dofile. The monitors stay where they are
# (monitordefault.lua has the saved layout), the book of workspaces is
# remembered across it, and the shell puts back what it set at runtime (the
# mouse, the input languages, the borders) - or sets it as it starts, if it's
# stopped for the update just now.
reload_hyprland() {
    [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && command -v hyprctl >/dev/null || return 0
    say "Hyprland"
    if hyprctl reload >/dev/null; then
        HYPR_RELOADED=1
        info "Reloaded its config."
    else
        warn "hyprctl reload failed - run it by hand for the new config."
    fi
}

final_notes() {
    local svc
    say "Done"
    for svc in NetworkManager bluetooth; do
        if systemctl cat "$svc.service" &>/dev/null && ! systemctl is-active --quiet "$svc.service"; then
            info "$svc isn't running; the Connections tab needs it: sudo systemctl enable --now $svc"
        fi
    done
    if ((APPS_RESTARTED)); then
        info "Everything's now running in #$COLOR - reopen your apps whenever you're ready."
    else
        ((HYPR_RELOADED)) || info "Log into Hyprland, or if you're already in it run: hyprctl reload"
        info "Apps that were open keep their old colors until restarted."
    fi
}

main() {
    parse_args "$@"
    ((EUID != 0)) || die "Run this as your normal user, not root - it asks for sudo when it needs it."
    if ((TOGGLE_LINKS)); then
        toggle_links
        return
    fi
    if ((LIVE_RECOLOR)); then
        recolor_live
        return
    fi
    if ((AVATAR_ONLY)); then
        # In the color the configs are in - a recolor going on finishes first.
        lock_recolor 600
        COLOR=$(previous_color)
        refresh_avatar
        return
    fi
    choose_color
    warn_about_closing_apps
    if ((INSTALL_PACKAGES)); then
        install_packages
    fi
    WALLPAPER_SUM=$(wallpaper_sum)
    # Not `if install_dotfiles`: bash turns set -e off inside anything
    # run as an if condition.
    install_dotfiles
    if ((DOTFILES_INSTALLED)); then
        build_helpers
        restart_wallpaper
    fi
    if ((CLOSE_APPS && CONFIGS_CHANGED)); then
        restart_apps
    fi
    # Before the shell's started again, if it was stopped: it comes up on the
    # reloaded config.
    if ((RELOAD_HYPRLAND && DOTFILES_INSTALLED && !APPS_RESTARTED)); then
        reload_hyprland
    fi
    start_shell
    final_notes
}

main "$@"
