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

// ---------------- balance ----------------
// How much stronger or weaker each of the lights' red, green and blue is made,
// in percent: LEDs rarely show a color as a screen does. From half (-50) to
// double (100), 0 as it is.
var channels = ["red", "green", "blue"]
var minBalance = -50
var maxBalance = 100

function parseBalance(stored) {
    const balance = {}
    for (const channel of channels) {
        const value = stored ? stored[channel] : 0
        balance[channel] = typeof value === "number" && isFinite(value)
            ? Math.round(Math.max(minBalance, Math.min(maxBalance, value))) : 0
    }
    return balance
}

// "#rrggbb" with the balance put on it. Should one go past what there is, all
// three come down with it - the color stays the one meant, only dimmer.
function balanced(hex, balance) {
    const parts = channels.map((channel, i) => parseInt(hex.slice(1 + i * 2, 3 + i * 2), 16) * (1 + balance[channel] / 100))
    const over = Math.max(1, Math.max.apply(null, parts) / 255)
    return "#" + parts.map(v => ("0" + Math.round(v / over).toString(16)).slice(-2)).join("")
}

// Where a percentage is on its slider (0-1), and back in steps of 5: half,
// as it is, and double are the left end, the middle and the right end.
function balanceToSlider(percent) {
    return (Math.log2(1 + percent / 100) + 1) / 2
}

function sliderToBalance(t) {
    return Math.round((Math.pow(2, t * 2 - 1) - 1) * 20) * 5
}
