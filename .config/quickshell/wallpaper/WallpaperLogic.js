.pragma library

// What each monitor's wallpaper is, as kept in
// ~/.config/quickshell/wallpapers.json - the wallpaper (shell.qml here) draws
// it, Settings > General > Style > Wallpaper sets it:
//
//   { "monitors": { "DP-1": { "mode": "static", "image": "/home/me/a.png", ... },
//                   "*": { ... } } }
//
// One entry per monitor, by its connector name, with "*" for any monitor
// that has none of its own. An entry:
//   { mode: "purpura" (the wallpaper purpura comes with, in the color
//            picked) | "static" (one image) | "dynamic" (a folder's images,
//            taking turns),
//     folder: the wallpaper folder, static's and dynamic's both - static
//            picks one of its images, dynamic takes turns with them; a
//            static image's own folder, for an entry from before it was,
//     image: static's image,
//     excluded (the folder's images left out, by file name),
//     interval (seconds), shuffle: dynamic's,
//     first, firstAt: dynamic's image to show next, by file name - the
//            wallpaper carousel (META + the key next to X) picks one this way - once for
//            each firstAt (when it was picked, in ms),
//     fit: "fill" | "fit" | "stretch" - static's and dynamic's }
// Every field stays when the mode changes, so going back to one finds it
// as it was left.

var MODES = [
    { value: "purpura", label: "Purpura" },
    { value: "static", label: "Static" },
    { value: "dynamic", label: "Dynamic" }
]

var FITS = [
    { value: "fill", label: "Fill the screen" },
    { value: "fit", label: "Show all of it" },
    { value: "stretch", label: "Stretch to fit" }
]

// The image files it shows, as FolderListModel's nameFilters (matched
// without regard to case).
var NAME_FILTERS = ["*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp"]

// Dynamic's delay between images, in seconds.
var MIN_INTERVAL = 5
var MAX_INTERVAL = 24 * 3600
var DEFAULT_INTERVAL = 10 * 60

var UNITS = [
    { value: 1, label: "seconds" },
    { value: 60, label: "minutes" },
    { value: 3600, label: "hours" }
]

// The color ~/.config/hypr/wallpapers/default.png is in: purpura's own
// purple (purpura.sh's BASE_COLOR).
var BASE_COLOR = "#9600fa"

function indexIn(list, value) {
    const i = list.findIndex(o => o.value === value)
    return i < 0 ? 0 : i
}

function isImage(name) {
    return typeof name === "string" && /\.(png|jpe?g|webp|bmp)$/i.test(name)
}

function clampInterval(n) {
    const v = Math.round(Number(n))
    if (!isFinite(v) || v <= 0) return DEFAULT_INTERVAL
    return Math.max(MIN_INTERVAL, Math.min(MAX_INTERVAL, v))
}

function normalizeEntry(raw) {
    const e = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : {}
    const image = typeof e.image === "string" ? e.image : ""
    const folder = typeof e.folder === "string" ? e.folder.replace(/(.)\/+$/, "$1") : ""
    return {
        mode: MODES.some(m => m.value === e.mode) ? e.mode : "purpura",
        image: image,
        folder: folder !== "" ? folder : image.startsWith("/") ? parentOf(image) : "",
        excluded: Array.isArray(e.excluded) ? e.excluded.filter(n => typeof n === "string") : [],
        interval: clampInterval(e.interval),
        shuffle: e.shuffle !== false,
        first: typeof e.first === "string" ? e.first : "",
        firstAt: Number(e.firstAt) > 0 ? Math.round(Number(e.firstAt)) : 0,
        fit: FITS.some(f => f.value === e.fit) ? e.fit : "fill"
    }
}

// wallpapers.json's text as { monitors: { name: entry } } - empty for no
// file, or one that isn't this.
function parse(text) {
    let stored = null
    try {
        stored = JSON.parse(text)
    } catch (e) {
    }
    const monitors = {}
    const raw = stored && typeof stored === "object" && stored.monitors
    if (raw && typeof raw === "object" && !Array.isArray(raw)) {
        for (const name of Object.keys(raw)) {
            if (name.length > 0) monitors[name] = normalizeEntry(raw[name])
        }
    }
    return { monitors: monitors }
}

function stringify(settings) {
    return JSON.stringify({ monitors: settings.monitors }, null, 2) + "\n"
}

// What monitor `name` shows: its own entry, else every monitor's ("*"),
// else the Purpura wallpaper.
function entryFor(settings, name) {
    const monitors = settings && settings.monitors || {}
    return monitors[name] || monitors["*"] || normalizeEntry({})
}

function hasOwn(settings, name) {
    return !!(settings && settings.monitors && settings.monitors[name])
}

// settings with monitor `name`'s entry changed by `fields`, starting from
// what it shows now.
function withEntry(settings, name, fields) {
    const monitors = Object.assign({}, settings.monitors)
    monitors[name] = normalizeEntry(Object.assign({}, entryFor(settings, name), fields))
    return { monitors: monitors }
}

// settings with every monitor named - and any other, from now on ("*") -
// showing `entry`.
function everywhere(settings, names, entry) {
    const monitors = {}
    const copy = normalizeEntry(entry)
    for (const name of names.concat(["*"])) monitors[name] = normalizeEntry(copy)
    return { monitors: monitors }
}

// ---------------- paths ----------------
// A file:// URL for an absolute path - each part escaped, so a name with a
// space, # or ? in it still loads.
function fileUrl(path) {
    if (typeof path !== "string" || path.length === 0) return ""
    return "file://" + path.split("/").map(encodeURIComponent).join("/")
}

function baseName(path) {
    const parts = String(path || "").split("/").filter(p => p.length > 0)
    return parts.length ? parts[parts.length - 1] : "/"
}

function parentOf(path) {
    const cut = String(path || "").replace(/\/+$/, "").lastIndexOf("/")
    return cut <= 0 ? "/" : path.slice(0, cut)
}

function joinPath(dir, name) {
    return (dir === "/" ? "" : String(dir).replace(/\/+$/, "")) + "/" + name
}

// "~/Pictures" for a path under the home folder, to show.
function tildePath(path, home) {
    if (home && (path === home || String(path).startsWith(home + "/"))) return "~" + path.slice(home.length)
    return path
}

// The absolute path meant by one typed or pasted in: quotes round it and a
// file:// in front taken off, ~ and $HOME the home folder, and one that
// doesn't start at / taken from the home folder. "." and ".." are worked
// out, and extra slashes dropped. "" for nothing typed.
function expandPath(text, home) {
    let p = String(text || "").trim()
    const quoted = p.match(/^(['"])(.*)\1$/)
    if (quoted) p = quoted[2].trim()
    if (/^file:\/\//i.test(p)) {
        p = p.replace(/^file:\/\/(localhost)?/i, "")
        try {
            p = decodeURIComponent(p)
        } catch (e) {
        }
    }
    if (p === "") return ""
    const homeAt = p.match(/^(~|\$HOME|\$\{HOME\})(\/|$)/)
    if (homeAt) p = home + "/" + p.slice(homeAt[0].length)
    else if (!p.startsWith("/")) p = home + "/" + p
    const parts = []
    for (const part of p.split("/")) {
        if (part === "" || part === ".") continue
        if (part === "..") parts.pop()
        else parts.push(part)
    }
    return "/" + parts.join("/")
}

// ---------------- dynamic ----------------
// Names in the order a file manager lists them: case aside, and numbers by
// their value ("2.png" before "10.png").
function naturalCompare(a, b) {
    const split = s => String(s).toLowerCase().match(/\d+|\D+/g) || []
    const x = split(a), y = split(b)
    for (let i = 0; i < Math.min(x.length, y.length); ++i) {
        if (x[i] === y[i]) continue
        const digits = /^\d/.test(x[i]) && /^\d/.test(y[i])
        if (digits && Number(x[i]) !== Number(y[i])) return Number(x[i]) - Number(y[i])
        return x[i] < y[i] ? -1 : 1
    }
    if (x.length !== y.length) return x.length - y.length
    return a < b ? -1 : a > b ? 1 : 0
}

function sortNames(names) {
    return names.slice().sort(naturalCompare)
}

// The folder's images it takes turns with, in name order: those not left
// out - or all of them, should every one be. Hidden files aren't counted.
function chosen(names, excluded) {
    const images = sortNames(names.filter(n => isImage(n) && n.charAt(0) !== "."))
    const kept = images.filter(n => excluded.indexOf(n) < 0)
    return kept.length > 0 ? kept : images
}

// Brings `model` (a ListModel) in line with `rows` (objects with its roles),
// matching them by their `key`: the rows gone are taken out and the new ones
// put in where they go, the rest left be - so a view keeps those delegates,
// and the place it's scrolled to, rather than making every one again. Should
// the ones that stay have come in another order, it's all put in again.
function syncModel(model, rows, key) {
    const wanted = {}
    for (const r of rows) wanted[r[key]] = true
    for (let i = model.count - 1; i >= 0; i--) {
        if (!wanted[model.get(i)[key]]) model.remove(i)
    }
    const kept = []
    const have = {}
    for (let i = 0; i < model.count; i++) {
        const k = model.get(i)[key]
        kept.push(k)
        have[k] = true
    }
    const order = rows.filter(r => have[r[key]])
    if (order.length !== kept.length || order.some((r, i) => r[key] !== kept[i])) {
        model.clear()
        for (const r of rows) model.append(r)
        return
    }
    for (let i = 0; i < rows.length; i++) {
        if (i < model.count && model.get(i)[key] === rows[i][key]) continue
        model.insert(i, rows[i])
    }
}

// A new order for `names`: shuffled, or as they are, with `notFirst` (the
// image showing now) never coming straight back.
function order(names, shuffle, notFirst) {
    const list = names.slice()
    if (shuffle) {
        for (let i = list.length - 1; i > 0; --i) {
            const j = Math.floor(Math.random() * (i + 1))
            const t = list[i]
            list[i] = list[j]
            list[j] = t
        }
        if (list.length > 1 && list[0] === notFirst) {
            const t = list[0]
            list[0] = list[1]
            list[1] = t
        }
    }
    return list
}

// The delay as a count of the largest unit that divides it.
function splitInterval(seconds) {
    const s = clampInterval(seconds)
    for (let i = UNITS.length - 1; i >= 0; --i) {
        if (s % UNITS[i].value === 0) return { count: s / UNITS[i].value, unit: i }
    }
    return { count: s, unit: 0 }
}

function joinInterval(count, unitIndex) {
    const unit = UNITS[Math.max(0, Math.min(UNITS.length - 1, unitIndex))].value
    return clampInterval(Math.max(1, Math.round(Number(count) || 1)) * unit)
}

function describeInterval(seconds) {
    const split = splitInterval(seconds)
    const unit = UNITS[split.unit].label
    return split.count === 1 ? "every " + unit.slice(0, -1) : "every " + split.count + " " + unit
}

// One line on what a monitor shows, for the monitor list.
function summary(entry, home) {
    if (entry.mode === "static")
        return entry.image ? baseName(entry.image) : "No image picked yet"
    if (entry.mode === "dynamic")
        return entry.folder ? tildePath(entry.folder, home) + ", " + describeInterval(entry.interval) : "No folder picked yet"
    return "The default wallpaper, in the color picked"
}

// ---------------- hyprpaper ----------------
// hyprpaper.conf's wallpapers - the `wallpaper { monitor = ... path = ... }`
// blocks of hyprpaper 0.8 on, or the older `wallpaper = monitor,path` lines
// - as wallpapers.json's monitors, for the first start after hyprpaper. The
// one purpura came with (particles.png, now default.png) is the Purpura
// wallpaper. null when there's nothing but that.
function fromHyprpaper(text, home) {
    const found = []
    let block = null
    for (const rawLine of String(text || "").split("\n")) {
        const line = rawLine.replace(/#.*$/, "").trim()
        if (line.length === 0) continue
        if (/^wallpaper\s*\{$/.test(line)) {
            block = {}
            continue
        }
        if (block !== null) {
            if (line === "}") {
                found.push({ monitor: block.monitor || "", path: block.path || "", fit: block.fit_mode || "" })
                block = null
                continue
            }
            const kv = /^([a-z_]+)\s*=\s*(.*)$/.exec(line)
            if (kv) block[kv[1]] = kv[2].trim()
            continue
        }
        const old = /^wallpaper\s*=\s*([^,]*),\s*(.*)$/.exec(line)
        if (old) {
            const fitted = /^(contain|cover|tile|fill):(.*)$/.exec(old[2].trim())
            found.push({
                monitor: old[1].trim(),
                path: fitted ? fitted[2] : old[2].trim(),
                fit: fitted ? fitted[1] : ""
            })
        }
    }

    const monitors = {}
    let custom = false
    for (const w of found) {
        if (w.path.length === 0) continue
        const path = w.path.replace(/^~(?=\/|$)/, home).replace(/^\$HOME(?=\/|$)/, home)
        const name = w.monitor.length > 0 ? w.monitor : "*"
        if (/\/\.config\/hypr\/wallpapers\/(particles|default)\.png$/.test(path)) {
            monitors[name] = normalizeEntry({ mode: "purpura" })
            continue
        }
        custom = true
        monitors[name] = normalizeEntry({
            mode: "static",
            image: path,
            fit: w.fit === "contain" ? "fit" : w.fit === "fill" ? "stretch" : "fill"
        })
    }
    return custom ? { monitors: monitors } : null
}

// ---------------- color ----------------
// The Purpura wallpaper's recolor (recolor.frag): default.png is in
// BASE_COLOR, and every pixel of it moves the way that moves to the color
// picked, in OKLab - hue turned, colorfulness scaled, lightness remapped
// with black, BASE_COLOR itself and white staying put. So BASE_COLOR
// becomes the color picked, and a darker shade of it the same darker shade
// of that.
function srgbToLinear(v) {
    return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
}

function linearToSrgb(v) {
    const c = v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055
    return Math.max(0, Math.min(1, c))
}

// [r, g, b] (0-1) for "#rrggbb", or null.
function rgbOf(hex) {
    const m = /^#?([0-9a-fA-F]{6})$/.exec(String(hex || "").trim())
    if (!m) return null
    return [0, 2, 4].map(i => parseInt(m[1].slice(i, i + 2), 16) / 255)
}

function hexOf(rgb) {
    return "#" + rgb.map(v => ("0" + Math.round(Math.max(0, Math.min(1, v)) * 255).toString(16)).slice(-2)).join("")
}

function toOklab(rgb) {
    const r = srgbToLinear(rgb[0]), g = srgbToLinear(rgb[1]), b = srgbToLinear(rgb[2])
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    return [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
}

function fromOklab(lab) {
    const l = Math.pow(lab[0] + 0.3963377774 * lab[1] + 0.2158037573 * lab[2], 3)
    const m = Math.pow(lab[0] - 0.1055613458 * lab[1] - 0.0638541728 * lab[2], 3)
    const s = Math.pow(lab[0] - 0.0894841775 * lab[1] - 1.2914855480 * lab[2], 3)
    return [linearToSrgb(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
            linearToSrgb(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
            linearToSrgb(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)]
}

// The color t of the way from `from` to `to` (both "#rrggbb"), mixed in
// OKLab - as the shell's Theme.qml fades between two.
function mix(from, to, t) {
    const a = toOklab(rgbOf(from) || [0, 0, 0]), b = toOklab(rgbOf(to) || [0, 0, 0])
    return hexOf(fromOklab([0, 1, 2].map(i => a[i] + (b[i] - a[i]) * t)))
}

// HSL hue (degrees) and saturation, for the stand-in effect.
function toHsl(rgb) {
    const max = Math.max(rgb[0], rgb[1], rgb[2]), min = Math.min(rgb[0], rgb[1], rgb[2])
    const l = (max + min) / 2
    if (max === min) return [0, 0, l]
    const d = max - min
    const s = l <= 0.5 ? d / (max + min) : d / (2 - max - min)
    let h
    if (max === rgb[0]) h = ((rgb[1] - rgb[2]) / d) % 6
    else if (max === rgb[1]) h = (rgb[2] - rgb[0]) / d + 2
    else h = (rgb[0] - rgb[1]) / d + 4
    return [(h * 60 + 360) % 360, s, l]
}

// What recolor.frag takes to move BASE_COLOR to `to` ("#rrggbb"), and what
// Qt5Compat's HueSaturation, standing in for it while it isn't built, does
// of the same (hue turned and saturation scaled, in HSL).
function recolorOf(to) {
    const target = rgbOf(to) || rgbOf(BASE_COLOR)
    const a = toOklab(rgbOf(BASE_COLOR)), b = toOklab(target)
    const fromChroma = Math.hypot(a[1], a[2]), toChroma = Math.hypot(b[1], b[2])
    const hsl = toHsl(rgbOf(BASE_COLOR)), targetHsl = toHsl(target)
    const turn = ((targetHsl[0] - hsl[0] + 540) % 360) - 180
    return {
        fromLightness: a[0],
        toLightness: b[0],
        hueTurn: toChroma > 0.0001 ? Math.atan2(b[2], b[1]) - Math.atan2(a[2], a[1]) : 0,
        chromaScale: toChroma / fromChroma,
        hue: turn / 360,
        saturation: Math.max(-1, Math.min(1, targetHsl[1] / hsl[1] - 1))
    }
}

// What Qt5Compat's Colorize takes to draw an image in `to` ("#rrggbb"): its
// HSL hue (0-1) and saturation, which every pixel's given, keeping its own
// lightness - or leveled, that times `to`'s lightness, so white becomes `to`
// itself. purpura.sh colorizes rofi's avatar the same way
// (recolor.py --colorize).
function colorizeOf(to) {
    const hsl = toHsl(rgbOf(to) || rgbOf(BASE_COLOR))
    return { hue: hsl[0] / 360, saturation: hsl[1], lightness: hsl[2] }
}
