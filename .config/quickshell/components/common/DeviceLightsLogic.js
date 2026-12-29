.pragma library

// Which keys have a shortcut, for DeviceLights.qml - apart from it so it can be
// tested on its own.

// Media keys, which the keyboard in Settings > Shortcuts doesn't draw, by the
// name Hyprland binds them by: their keycodes.
var mediaCodes = {
    xf86audioplay: 172, xf86audiopause: 172, xf86audiomute: 121, xf86audionext: 171, xf86audioprev: 173
}

// The keycodes of the keys `binds` (`hyprctl binds -j`) are on. `keys` is the
// keyboard as ShortcutsKeyboard.js lays it out, `locked` the keysyms that are
// for holding down rather than binding.
function boundCodes(binds, keys, locked) {
    const codes = Object.assign({}, mediaCodes)
    const held = {}
    for (const key of keys) {
        const code = Number(String(key.code).replace("code:", ""))
        if (!code) continue
        if (locked.indexOf(key.sym) !== -1) held[code] = true
        else codes[key.sym.toLowerCase()] = code
    }
    const found = {}
    for (const bind of binds) {
        if (bind.mouse || bind.catch_all || bind.submap) continue
        const name = String(bind.key || "").toLowerCase()
        const byCode = /^code:(\d+)$/.exec(name)
        const code = byCode ? Number(byCode[1]) : name ? codes[name] : bind.keycode
        if (code && !held[code]) found[code] = true
    }
    return Object.keys(found).map(Number)
}

// The hues in keycolors.json: numbers from 0 up to 360, by key.
function parseHues(text) {
    const hues = {}
    try {
        const stored = JSON.parse(text)
        for (const id in stored) {
            const hue = stored[id]
            if (typeof hue === "number" && hue >= 0 && hue < 360) hues[id] = hue
        }
    } catch (e) {
    }
    return hues
}
