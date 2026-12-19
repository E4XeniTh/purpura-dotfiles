.pragma library

// The keyboard of Settings > Shortcuts (ShortcutSettings.qml) on whatever
// layout Hyprland binds by. With input.resolve_binds_by_sym on (as
// hyprland.lua.example has it), a bind's key is wherever the layout in use
// has its symbol, so that's the one drawn, again on every switch; with it off,
// Hyprland matches binds against the first of input.kb_layout's layouts
// whichever is in use, so that one. `xkbcli compile-keymap` gives each key's
// keysym in it, and xkbcommon's keysym header what character each keysym is.
//
// Keys are named as xkb names them (<AB01> is the one right of the ISO key,
// next to X on most layouts), and each has a keycode, xkb's (the evdev code +
// 8), the same whatever the layout. Hyprland binds a key by it as code:<n>,
// which is how a bind stays on one spot of the keyboard on every layout - the
// wallpaper carousel's, say, on code:52, Y on QWERTZ and Z on QWERTY.

// evdev's keycodes (xkb's evdev keycodes file), for the keys drawn.
const keycodes = {
    ESC: 9, FK01: 67, FK02: 68, FK03: 69, FK04: 70, FK05: 71, FK06: 72, FK07: 73, FK08: 74, FK09: 75, FK10: 76, FK11: 95, FK12: 96,
    TLDE: 49, AE01: 10, AE02: 11, AE03: 12, AE04: 13, AE05: 14, AE06: 15, AE07: 16, AE08: 17, AE09: 18, AE10: 19, AE11: 20, AE12: 21, BKSP: 22,
    TAB: 23, AD01: 24, AD02: 25, AD03: 26, AD04: 27, AD05: 28, AD06: 29, AD07: 30, AD08: 31, AD09: 32, AD10: 33, AD11: 34, AD12: 35, RTRN: 36,
    CAPS: 66, AC01: 38, AC02: 39, AC03: 40, AC04: 41, AC05: 42, AC06: 43, AC07: 44, AC08: 45, AC09: 46, AC10: 47, AC11: 48, BKSL: 51,
    LFSH: 50, LSGT: 94, AB01: 52, AB02: 53, AB03: 54, AB04: 55, AB05: 56, AB06: 57, AB07: 58, AB08: 59, AB09: 60, AB10: 61, RTSH: 62,
    LCTL: 37, LWIN: 133, LALT: 64, SPCE: 65, RALT: 108, COMP: 135, RCTL: 105,
    PRSC: 107, SCLK: 78, PAUS: 127, INS: 118, HOME: 110, PGUP: 112, DELE: 119, END: 115, PGDN: 117,
    UP: 111, LEFT: 113, DOWN: 116, RGHT: 114,
    NMLK: 77, KPDV: 106, KPMU: 63, KPSU: 82, KP7: 79, KP8: 80, KP9: 81, KPAD: 86,
    KP4: 83, KP5: 84, KP6: 85, KP1: 87, KP2: 88, KP3: 89, KPEN: 104, KP0: 90, KPDL: 91
}

// The keys whose symbol depends on the layout. The rest (Esc, F-keys, the
// arrows, the numpad's digits...) are the same on every one.
function followsLayout(name) {
    return /^(TLDE|AE\d\d|AD\d\d|AC\d\d|AB\d\d|BKSL|LSGT)$/.test(name)
}

// A combo's key, written as a keycode: "code:52".
function codeOf(name) {
    return keycodes[name] !== undefined ? "code:" + keycodes[name] : ""
}

// The layout Hyprland binds by on a keyboard as `hyprctl devices -j` reports
// it ("hr,us", variants ",dvorak"), with its options: what `xkbcli
// compile-keymap` takes. `bySym` is input.resolve_binds_by_sym: the one in
// use (active_layout_index) when it's on, the first when it's off.
function bindLayout(keyboard, bySym) {
    const index = bySym ? Math.max(0, Number(keyboard.active_layout_index) || 0) : 0
    const at = s => String(String(s || "").split(",")[index] || "").trim()
    const layout = at(keyboard.layout) || String(keyboard.layout || "").split(",")[0].trim()
    return { layout: layout, variant: at(keyboard.variant), options: String(keyboard.options || "") }
}

// The `xkbcli compile-keymap` that gives that layout's keymap.
function compileCommand(layout) {
    const command = ["xkbcli", "compile-keymap", "--layout", layout.layout]
    if (layout.variant) command.push("--variant", layout.variant)
    if (layout.options) command.push("--options", layout.options)
    return command
}

// Each key's first-level keysym, by its name, from `xkbcli compile-keymap`:
//   key <AB01> { [ y, Y ] };
//   key <AE01> { type= "...", symbols[1]= [ 1, exclam ] };
// An alias (<AC12> for <BKSL>, say) is found under the name it stands for.
function parseKeymap(text) {
    const aliases = {}
    const aliasRe = /alias\s*<(\w+)>\s*=\s*<(\w+)>\s*;/g
    let m
    while ((m = aliasRe.exec(text)) !== null) aliases[m[1]] = m[2]

    const syms = {}
    const keyRe = /key\s*<(\w+)>\s*\{([\s\S]*?)\}\s*;/g
    while ((m = keyRe.exec(text)) !== null) {
        const list = /symbols\[[^\]]*\]\s*=\s*\[\s*([^\],\s]+)/.exec(m[2])
            || /\[\s*([^\],\s]+)/.exec(m[2].replace(/\w+\[[^\]]*\]\s*=\s*\[[^\]]*\]/g, ""))
        if (!list || list[1] === "NoSymbol") continue
        syms[aliases[m[1]] || m[1]] = list[1]
    }
    return syms
}

// What each keysym types, by its name, from xkbcommon-keysyms.h:
//   #define XKB_KEY_scaron    0x01b9  /* U+0161 LATIN SMALL LETTER S WITH CARON */
// A keysym the header gives no U+ for is its own code point below 0x100, and
// 0x1000000 past it from 0x1000100 on (keysyms made from Unicode).
function parseKeysymChars(text) {
    const chars = {}
    const re = /^#define XKB_KEY_(\w+)\s+0x([0-9a-fA-F]+)(?:\s*\/\*[^*]*?U\+([0-9A-Fa-f]{4,6}))?/gm
    let m
    while ((m = re.exec(text)) !== null) {
        if (chars[m[1]] !== undefined) continue
        const value = parseInt(m[2], 16)
        let cp = m[3] ? parseInt(m[3], 16) : 0
        if (!cp && value >= 0x20 && value <= 0xff) cp = value
        if (!cp && value >= 0x1000100 && value <= 0x110ffff) cp = value - 0x1000000
        if (cp > 0x20) chars[m[1]] = String.fromCodePoint(cp)
    }
    return chars
}

// Dead keys type nothing on their own: shown as the accent they put on.
const deadAccents = {
    dead_grave: "`", dead_acute: "´", dead_circumflex: "^", dead_tilde: "~", dead_macron: "¯",
    dead_breve: "˘", dead_abovedot: "˙", dead_diaeresis: "¨", dead_abovering: "°", dead_doubleacute: "˝",
    dead_caron: "ˇ", dead_cedilla: "¸", dead_ogonek: "˛"
}

// A keysym as a key's label: the character it types, a letter in capitals.
function labelOf(sym, chars) {
    const char = deadAccents[sym] || chars[sym] || (/^U([0-9A-Fa-f]{4,6})$/.test(sym) ? String.fromCodePoint(parseInt(sym.slice(1), 16)) : "")
    if (char) return char.toUpperCase().length === 1 ? char.toUpperCase() : char
    return sym.length <= 3 ? sym.toUpperCase() : sym
}

// A keysym as it's written in a combo: a single letter in capitals, as
// hyprland.lua has them ("SUPER + Y").
function symForCombo(sym) {
    return /^[a-z]$/.test(sym) ? sym.toUpperCase() : sym
}
