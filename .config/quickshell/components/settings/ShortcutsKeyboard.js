.pragma library

// The keyboard of Settings > Shortcuts (ShortcutSettings.qml), in the size
// picked there (see the drawing, at the end) and on whatever layout Hyprland
// binds by. With input.resolve_binds_by_sym on (as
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

// Those for holding down rather than binding.
var lockedKeySyms = ["Super_L", "Shift_L", "Shift_R", "Control_L", "Control_R", "Alt_L", "ISO_Level3_Shift"]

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

// ---------------- the drawing ----------------
// The sizes offered, in percent: the ones nearly every keyboard comes in.
// Makers differ a little in which keys they keep, so each is drawn with the
// ones most boards of its size have, where those have them:
//   100  every key.
//   96   the arrows and the numpad pushed up against the letters, the other
//        navigation keys on the function row. No Ins, Scroll Lock, Pause or
//        Menu.
//   80   100 without the numpad: a tenkeyless, or TKL.
//   75   96 without the numpad, some of its navigation keys in a column down
//        the right side.
//   65   75 without the function row, so Esc takes the key left of 1, and
//        without Print and End.
//   60   letters, digits and modifiers, and Esc left of 1 again.
var sizes = [100, 96, 80, 75, 65, 60]
// How wide 100 is, in key units.
var fullWidth = 22.5

function sizeLabel(size) {
    // 96 is only shown as 86%: it stays 96 in here and in people's saved settings.
    if (size === 96) return "86%"
    return size === 80 ? "80% (TKL)" : size + "%"
}

// Labels and keysyms by xkb's names, for the keys that move about with the size.
var navigationKeys = {
    PRSC: ["Print", "Print"], SCLK: ["Scroll", "Scroll_Lock"], PAUS: ["Pause", "Pause"],
    INS: ["Ins", "Insert"], HOME: ["Home", "Home"], PGUP: ["PgUp", "Page_Up"],
    DELE: ["Del", "Delete"], END: ["End", "End"], PGDN: ["PgDn", "Page_Down"],
    UP: ["↑", "Up"], LEFT: ["←", "Left"], DOWN: ["↓", "Down"], RGHT: ["→", "Right"]
}

// Every key of a board of that size: an ISO one, sizes and positions in key
// units. `layoutSyms` and `chars` are the drawn layout's keysyms and every
// keysym's character (parseKeymap, parseKeysymChars). Without them, the labels
// and keysyms are Croatian QWERTZ's, written below; a key whose keysym is the
// same there keeps its label from here (the ¸ printed on Croatian's grave key,
// say).
function layout(size, layoutSyms, chars) {
    const out = []

    // Lays a row out left to right. `names` are xkb's for its keys, one each,
    // in order. A number is a gap; a bare string is both label and keysym;
    // otherwise [label, sym, width, height].
    function row(startX, y, names, items) {
        const keyNames = names.split(" ")
        let x = startX
        for (const item of items) {
            if (typeof item === "number") {
                x += item
                continue
            }
            const k = typeof item === "string" ? [item, item] : item
            const w = k[2] || 1
            const name = keyNames.shift()
            let label = k[0]
            let sym = k[1]
            const live = followsLayout(name) ? layoutSyms[name] : undefined
            if (live && live.toLowerCase() !== sym.toLowerCase()) {
                sym = symForCombo(live)
                label = labelOf(live, chars)
            }
            out.push({ label: label, sym: sym, code: codeOf(name), x: x, y: y, w: w, h: k[3] || 1 })
            x += w
        }
    }

    function navigation(x, y, names) {
        row(x, y, names, names.split(" ").map(name => navigationKeys[name]))
    }

    const functionRow = size > 65
    const numpad = size === 100 || size === 96
    // The arrows tucked in under a shorter right Shift, rather than in a block
    // of their own.
    const tucked = size === 96 || size === 75 || size === 65
    const esc = ["Esc", "Escape"]
    // The number row's y, which the rows under it count from.
    const top = functionRow ? 1.25 : 0

    // Function row
    if (functionRow) {
        const gaps = !tucked ? [1, 0.5] : size === 75 ? [0.25, 0.25] : [0, 0]
        row(0, 0, "ESC FK01 FK02 FK03 FK04 FK05 FK06 FK07 FK08 FK09 FK10 FK11 FK12",
            [esc, gaps[0], "F1", "F2", "F3", "F4", gaps[1], "F5", "F6", "F7", "F8", gaps[1], "F9", "F10", "F11", "F12"])
    }

    // Main block
    row(0, top, (functionRow ? "TLDE" : "ESC") + " AE01 AE02 AE03 AE04 AE05 AE06 AE07 AE08 AE09 AE10 AE11 AE12 BKSP",
        [functionRow ? ["¸", "grave"] : esc, "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", ["'", "apostrophe"], ["+", "plus"], ["Backspace", "BackSpace", 2]])
    row(0, top + 1, "TAB AD01 AD02 AD03 AD04 AD05 AD06 AD07 AD08 AD09 AD10 AD11 AD12 RTRN",
        [["Tab", "Tab", 1.75], "Q", "W", "E", "R", "T", "Z", "U", "I", "O", "P", ["Š", "scaron"], ["Đ", "dstroke"], ["Enter", "Return", 1.25, 2]])
    row(0, top + 2, "CAPS AC01 AC02 AC03 AC04 AC05 AC06 AC07 AC08 AC09 AC10 AC11 BKSL",
        [["Caps", "Caps_Lock", 1.75], "A", "S", "D", "F", "G", "H", "J", "K", "L", ["Č", "ccaron"], ["Ć", "cacute"], ["Ž", "zcaron"]])
    row(0, top + 3, "LFSH LSGT AB01 AB02 AB03 AB04 AB05 AB06 AB07 AB08 AB09 AB10 RTSH",
        [["Shift", "Shift_L", 1.25], ["<", "less"], "Y", "X", "C", "V", "B", "N", "M", [",", "comma"], [".", "period"], ["-", "minus"], ["Shift", "Shift_R", tucked ? 1.75 : 2.75]])
    // The gap after AltGr is where a right Super or an Fn would be, neither one
    // for binding.
    row(0, top + 4, "LCTL LWIN LALT SPCE",
        [["Ctrl", "Control_L", 1.25], ["Super", "Super_L", 1.25], ["Alt", "Alt_L", 1.25], ["Space", "space", 6.25]])
    if (tucked) row(10, top + 4, "RALT RCTL", [["AltGr", "ISO_Level3_Shift"], 1, ["Ctrl", "Control_R"]])
    else row(10, top + 4, "RALT COMP RCTL", [["AltGr", "ISO_Level3_Shift", 1.25], 1.25, ["Menu", "Menu", 1.25], ["Ctrl", "Control_R", 1.25]])

    // Navigation keys
    if (tucked) {
        navigation(14, top + 3, "UP")
        navigation(13, top + 4, "LEFT DOWN RGHT")
    } else if (functionRow) {
        navigation(15.25, 0, "PRSC SCLK PAUS")
        navigation(15.25, 1.25, "INS HOME PGUP")
        navigation(15.25, 2.25, "DELE END PGDN")
        navigation(16.25, 4.25, "UP")
        navigation(15.25, 5.25, "LEFT DOWN RGHT")
    }
    if (size === 96) navigation(13, 0, "PRSC DELE HOME END PGUP PGDN")
    if (size === 75) navigation(14, 0, "PRSC DELE")
    const column = size === 75 ? ["HOME", "PGUP", "PGDN", "END"] : size === 65 ? ["DELE", "HOME", "PGUP", "PGDN"] : []
    column.forEach((name, i) => navigation(15, top + i, name))

    // Numpad. 96's → takes half the 0's place.
    if (numpad) {
        const left = tucked ? 15 : 18.5
        row(left, 1.25, "NMLK KPDV KPMU KPSU", [["Num", "Num_Lock"], ["/", "KP_Divide"], ["*", "KP_Multiply"], ["-", "KP_Subtract"]])
        row(left, 2.25, "KP7 KP8 KP9 KPAD", [["7", "KP_7"], ["8", "KP_8"], ["9", "KP_9"], ["+", "KP_Add", 1, 2]])
        row(left, 3.25, "KP4 KP5 KP6", [["4", "KP_4"], ["5", "KP_5"], ["6", "KP_6"]])
        row(left, 4.25, "KP1 KP2 KP3 KPEN", [["1", "KP_1"], ["2", "KP_2"], ["3", "KP_3"], ["Enter", "KP_Enter", 1, 2]])
        row(tucked ? left + 1 : left, 5.25, "KP0 KPDL", [["0", "KP_0", tucked ? 1 : 2], [",", "KP_Separator"]])
    }

    return out
}
