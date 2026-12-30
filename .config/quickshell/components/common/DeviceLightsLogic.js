.pragma library

// Which keys have a shortcut, and the lights' colors, for DeviceLights.qml -
// apart from it so it can be tested on its own.

// The keycodes of the keys `binds` (`hyprctl binds -j`) are on. `keys` is the
// keyboard as ShortcutsKeyboard.js lays it out, `locked` the keysyms that are
// for holding down rather than binding. Media keys, which it doesn't have,
// aren't among them: bound to do what's printed on them, they're no shortcut.
function boundCodes(binds, keys, locked) {
    const codes = {}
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

// The hues in keycolors.json, by key: numbers from 0 up to 360, or "lighter".
function parseHues(text) {
    const hues = {}
    try {
        const stored = JSON.parse(text)
        for (const id in stored) {
            const hue = stored[id]
            if (hue === "lighter" || typeof hue === "number" && hue >= 0 && hue < 360) hues[id] = hue
        }
    } catch (e) {
    }
    return hues
}

// ---------------- META held ----------------
// The lighter shade of `hex` for a light: as bright as it goes, with about a
// third of white in it - less is hard to tell from `hex` itself, key by key. The
// screen's own (Theme.fgcolorlight) is half white, which is a light shade there
// but next to white on an LED: those light up in step with the numbers, where a
// screen shows the lower ones much darker. A key picked to be lighter is half
// white all the same: it's to stand out from the ones beside it.
var heldWhite = 0.35
var keyWhite = 0.5

function heldShade(hex, white = heldWhite) {
    const parts = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16))
    const max = Math.max.apply(null, parts)
    return "#" + parts.map(v => max === 0 ? 0 : v / max * 255).map(v =>
        ("0" + Math.round(v + (255 - v) * white).toString(16)).slice(-2)).join("")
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
