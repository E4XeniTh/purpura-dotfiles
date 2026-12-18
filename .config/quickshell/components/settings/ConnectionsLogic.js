.pragma library

// Settings > Connections (NetworkSettings.qml), kept apart from it so it can
// be tested on its own: what state each node of the tree is in and what that
// looks like, what a right click does to it, when a battery counts as low,
// the tree's layout, the display names given to nodes, and the text parsing
// behind the details panel.

// ---------------- states ----------------
// on          a device that's enabled, or a node that's simply there (the host)
// connected   a live connection with nothing remembered about it
// saved       connected and remembered: disconnecting leaves it forgettable
// remembered  known but not connected - forgotten from the details panel
// found       in range, never connected (search lists only, not the tree)
// busy        connecting or disconnecting
// off         a disabled device, or a disconnected connection that can't be
//             forgotten (wired)
function wifiNetworkState(n) {
    if (n.changing) return "busy"
    if (n.connected) return n.known ? "saved" : "connected"
    return n.known ? "remembered" : "found"
}

function bluetoothDeviceState(d) {
    if (d.changing) return "busy"
    if (d.connected) return d.paired ? "saved" : "connected"
    return d.paired ? "remembered" : "found"
}

function wiredNetworkState(n) {
    if (n.changing) return "busy"
    return n.connected ? "connected" : "off"
}

function deviceState(enabled) {
    return enabled ? "on" : "off"
}

// Border colours: fgcolor, fgcolorlight or fgcolordark. What's off is dark,
// not red - red could be the highlight colour itself.
var colorRoles = { on: "normal", connected: "normal", busy: "normal", saved: "light", remembered: "dark", found: "dark", off: "dark" }

function colorRole(state) {
    return colorRoles[state] || "normal"
}

// What a right click does to a node; empty for nothing. Devices switch on and
// off; connections disconnect, and a wired one connects again. Something
// only remembered is left alone - it's forgotten from the details panel.
function rightClickAction(kind, state) {
    if (state === "busy") return ""
    switch (kind) {
    case "wifiDevice":
    case "wiredDevice":
    case "btAdapter":
    case "ztService":
        return state === "off" ? "enable" : "disable"
    case "wifiNetwork":
    case "btDevice":
        if (state === "connected" || state === "saved") return "disconnect"
        if (state === "remembered") return ""
        return "connect"
    case "wiredNetwork":
        return state === "off" ? "connect" : "disconnect"
    default:
        return ""
    }
}

// ---------------- battery ----------------
// A node with a battery has a segmented bar beside it, lit up to its charge -
// red when it's low and not charging.
var lowBattery = 0.11

function batteryLow(fraction, charging) {
    return fraction < lowBattery && !charging
}

// ---------------- the tree ----------------
// A directory tree: every node on a row of its own, top to bottom in order,
// each indented a step (`indent`) past its parent and hung off a line - down
// from under the parent (`trunkInset` in from its left edge), then across to
// the row. `root` is { key, children }; anything else on a node is carried
// over. Returns the placed nodes in order (with depth, row, x, y and their
// parent's key), the lines to draw (`to` is the row an arm leads to, empty
// for a parent's trunk), the deepest level, and the height of it all.
function layoutList(root, m) {
    const nodes = []
    const lines = []
    const pitch = m.rowHeight + m.rowGap
    let row = 0
    let deepest = 0

    function place(node, depth, parentKey) {
        const placed = Object.assign({}, node, {
            depth: depth,
            row: row,
            x: depth * m.indent,
            y: row * pitch,
            parentKey: parentKey
        })
        delete placed.children
        nodes.push(placed)
        row++
        deepest = Math.max(deepest, depth)

        const children = node.children || []
        if (children.length === 0) return placed
        const trunk = placed.x + m.trunkInset
        let lastMiddle = 0
        for (const c of children) {
            const child = place(c, depth + 1, node.key)
            lastMiddle = child.y + m.rowHeight / 2
            lines.push({ x1: trunk, y1: lastMiddle, x2: child.x, y2: lastMiddle, to: child.key })
        }
        lines.push({ x1: trunk, y1: placed.y + m.rowHeight, x2: trunk, y2: lastMiddle, to: "" })
        return placed
    }

    place(root, 0, "")
    return { nodes: nodes, lines: lines, depth: deepest, height: row * pitch - m.rowGap }
}

// Connected first, then the strongest signal, then by name.
function sortNetworks(list) {
    return list.slice().sort((a, b) =>
        (b.connected - a.connected) || (b.signal - a.signal) || a.name.localeCompare(b.name))
}

// Connected first, then by name.
function sortDevices(list) {
    return list.slice().sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name))
}

// ---------------- names ----------------
// A node's name here, never the system's: its own if it was given one.
function displayName(aliases, key, systemName) {
    const alias = aliases ? aliases[key] : ""
    return typeof alias === "string" && alias.length > 0 ? alias : systemName
}

// The aliases with `key` renamed to `name` - or back to the system's own name
// when that's blank or the same as it.
function withAlias(aliases, key, name, systemName) {
    const next = Object.assign({}, aliases)
    const trimmed = (name || "").trim()
    if (trimmed.length === 0 || trimmed === systemName) delete next[key]
    else next[key] = trimmed
    return next
}

// ---------------- details ----------------
// The details panel's one shell call prints each command's output after a
// "@@name" line; this splits it back up.
function sections(text) {
    const out = {}
    let current = ""
    for (const line of text.split("\n")) {
        const marker = line.match(/^@@(\w+)$/)
        if (marker) {
            current = marker[1]
            out[current] = []
        } else if (current) {
            out[current].push(line)
        }
    }
    for (const k in out) out[k] = out[k].join("\n").trim()
    return out
}

// nmcli -t puts several fields on a line split by ':', escaping ':' and '\'
// inside them with '\'.
function splitTerse(line) {
    const out = []
    let current = ""
    for (let i = 0; i < line.length; i++) {
        const c = line[i]
        if (c === "\\" && i + 1 < line.length) {
            current += line[++i]
        } else if (c === ":") {
            out.push(current)
            current = ""
        } else {
            current += c
        }
    }
    out.push(current)
    return out
}

// `nmcli -t -f IN-USE,BSSID,SSID,CHAN,FREQ,RATE,SIGNAL,SECURITY device wifi list`
function parseWifiList(text) {
    const out = []
    for (const line of text.split("\n")) {
        if (line.trim().length === 0) continue
        const f = splitTerse(line)
        if (f.length < 8) continue
        out.push({
            inUse: f[0].trim() === "*",
            bssid: f[1],
            ssid: f[2],
            channel: f[3],
            frequency: f[4],
            rate: f[5],
            signal: parseInt(f[6], 10) || 0,
            security: f[7].trim()
        })
    }
    return out
}

// `nmcli -t -f GENERAL.CONNECTION,IP4.GATEWAY,IP4.DNS,IP6.DNS device show X`:
// one "FIELD:value" a line, the value unescaped (IPv6 colons and all).
function parseDeviceShow(text) {
    const out = { connection: "", gateway: "", dns: [] }
    for (const line of text.split("\n")) {
        const colon = line.indexOf(":")
        if (colon === -1) continue
        const field = line.slice(0, colon)
        const value = line.slice(colon + 1).trim()
        if (value.length === 0 || value === "--") continue
        if (field === "GENERAL.CONNECTION") out.connection = value
        else if (field === "IP4.GATEWAY") out.gateway = value
        else if (/^IP[46]\.DNS/.test(field)) out.dns.push(value)
    }
    return out
}

// One link of `ip -j addr`: its name, MAC, MTU, state and global addresses.
function linkInfo(link) {
    const info = link.addr_info || []
    const addresses = family => info
        .filter(a => a.family === family && a.scope !== "link" && a.scope !== "host")
        .map(a => a.local + "/" + a.prefixlen)
    return {
        name: link.ifname || "",
        mac: link.address || "",
        mtu: link.mtu || 0,
        state: (link.operstate || "").toLowerCase(),
        ipv4: addresses("inet"),
        ipv6: addresses("inet6")
    }
}

// `ip -j addr show dev X`: that one link, or null.
function parseIpAddr(text) {
    let link
    try {
        link = JSON.parse(text)[0]
    } catch (e) {
        return null
    }
    return link ? linkInfo(link) : null
}

// `ip -j addr show`: every link that has an address to show.
function parseIpLinks(text) {
    let links
    try {
        links = JSON.parse(text)
    } catch (e) {
        return []
    }
    if (!Array.isArray(links)) return []
    return links.map(linkInfo).filter(l => l.ipv4.length > 0 || l.ipv6.length > 0)
}

// `ip -j route show default`: which interface each default route leaves by.
function parseDefaultRoutes(text) {
    let routes
    try {
        routes = JSON.parse(text)
    } catch (e) {
        return []
    }
    if (!Array.isArray(routes)) return []
    return routes.map(r => ({ dev: r.dev || "", gateway: r.gateway || "", metric: r.metric || 0 }))
        .sort((a, b) => a.metric - b.metric)
}

// Bytes a second between two samples of an interface's counters
// ({ rx, tx, at } with `at` in ms) - 0 across a counter reset.
function rates(previous, next) {
    if (!previous || !next) return { rx: 0, tx: 0 }
    const seconds = (next.at - previous.at) / 1000
    if (seconds <= 0) return { rx: 0, tx: 0 }
    return {
        rx: Math.max(0, next.rx - previous.rx) / seconds,
        tx: Math.max(0, next.tx - previous.tx) / seconds
    }
}

// The last `max` values, `value` added.
function pushHistory(history, value, max) {
    const next = history.concat([value])
    return next.length > max ? next.slice(next.length - max) : next
}

function formatBytes(n) {
    const units = ["B", "KB", "MB", "GB", "TB"]
    let i = 0
    while (n >= 1024 && i < units.length - 1) {
        n /= 1024
        i++
    }
    return (i === 0 ? Math.round(n) : n.toFixed(n < 10 ? 2 : n < 100 ? 1 : 0)) + " " + units[i]
}

function formatRate(bytesPerSecond) {
    return formatBytes(bytesPerSecond) + "/s"
}

// "2 h 05 min", "12 min", "45 s".
function formatDuration(seconds) {
    seconds = Math.max(0, Math.round(seconds))
    const days = Math.floor(seconds / 86400)
    const hours = Math.floor(seconds % 86400 / 3600)
    const minutes = Math.floor(seconds % 3600 / 60)
    if (days > 0) return days + " d " + hours + " h"
    if (hours > 0) return hours + " h " + String(minutes).padStart(2, "0") + " min"
    if (minutes > 0) return minutes + " min"
    return seconds + " s"
}

// 0 - 4 bars for a 0 - 1 signal.
function signalBars(strength) {
    if (strength <= 0) return 0
    return Math.max(1, Math.min(4, Math.ceil(strength * 4)))
}

// What `systemctl show -p LoadState,ActiveState zerotier-one.service` says.
function parseServiceState(text) {
    const out = { installed: false, active: false }
    for (const line of text.split("\n")) {
        const kv = line.match(/^(\w+)=(.*)$/)
        if (!kv) continue
        if (kv[1] === "LoadState") out.installed = kv[2] === "loaded"
        else if (kv[1] === "ActiveState") out.active = kv[2] === "active" || kv[2] === "activating"
    }
    return out
}

// ZeroTier's interfaces in plain `nmcli` output: un-indented "name: state"
// lines whose name is ZeroTier's own "zt" + an id. NetworkManager lists them
// whether or not it manages them - usually not.
function parseZerotierInterfaces(text) {
    const out = []
    for (const line of text.split("\n")) {
        if (/^\s/.test(line)) continue
        const separator = line.lastIndexOf(": ")
        if (separator === -1) continue
        const name = line.slice(0, separator).trim()
        const state = line.slice(separator + 2).trim()
        if (!/^zt[0-9a-z]+$/i.test(name)) continue
        out.push({ name: name, state: state })
    }
    return out
}

// What sort of Bluetooth device it is, from the icon name BlueZ gives it.
var bluetoothKinds = {
    "input-gaming": "game controller",
    "input-mouse": "mouse",
    "input-keyboard": "keyboard",
    "input-tablet": "tablet",
    "audio-headset": "headset",
    "audio-headphones": "headphones",
    "audio-card": "speaker",
    "audio-speakers": "speaker",
    "phone": "phone",
    "computer": "computer",
    "video-display": "display",
    "camera-photo": "camera",
    "printer": "printer",
    "network-wireless": "network"
}

function bluetoothKind(icon) {
    return bluetoothKinds[icon] || (icon ? icon.replace(/-/g, " ") : "")
}

// ---------------- icons ----------------
// The icon names a row tries, best first. The row tints its icon in the
// row's colour, so every symbolic name goes before any plain one: a plain
// icon tinted is just a silhouette.
//
// The first name for every kind is one Breeze (this setup's icon theme) has
// as -symbolic. Qt looks a missing name up again with its last part dropped
// ("input-gaming-symbolic", then "input-gaming") and so can land on a
// full-colour icon long before reaching a later, better name - tinted, a
// blob.
function themed(names) {
    const out = []
    for (const n of names) {
        if (out.indexOf(n + "-symbolic") === -1) out.push(n + "-symbolic")
    }
    for (const n of names) {
        if (out.indexOf(n) === -1) out.push(n)
    }
    return out
}

// Solaar's "Kind:" to an icon.
var solaarKindIcons = {
    mouse: "input-mouse",
    trackball: "input-mouse",
    touchpad: "input-touchpad",
    keyboard: "input-keyboard",
    numpad: "input-keyboard",
    headset: "audio-headset"
}

// BlueZ's device icons (freedesktop names) to ones Breeze has as symbolic.
var bluetoothIcons = {
    "input-gaming": "input-gamepad",
    "input-mouse": "input-mouse",
    "input-keyboard": "input-keyboard",
    "input-tablet": "input-tablet",
    "audio-headset": "audio-headset",
    "audio-headphones": "audio-headphones",
    "audio-card": "audio-speakers",
    "audio-speakers": "audio-speakers",
    "phone": "phone",
    "computer": "computer",
    "video-display": "monitor",
    "camera-photo": "camera-photo",
    "printer": "printer"
}

// A Wi-Fi signal (0 - 1) as the icon theme's bars.
function wifiSignalIcon(strength) {
    if (!(strength > 0)) return "network-wireless-signal-none"
    return "network-wireless-signal-" + (strength >= 0.75 ? "excellent" : strength >= 0.5 ? "good" : strength >= 0.25 ? "ok" : "weak")
}

// `info` carries what the icon depends on: laptop (host), kind (a Solaar
// device's), icon (a Bluetooth device's own, e.g. "input-gaming"), signal
// (a Wi-Fi network's), off (an adapter or device that's disabled), unplugged
// (an Ethernet port).
function nodeIcons(kind, info) {
    const i = info || {}
    switch (kind) {
    case "host":
        return themed(i.laptop ? ["computer-laptop", "computer"] : ["computer"])
    case "solaarHub":
        return themed(["input-mouse"])
    case "solaar":
        return themed([solaarKindIcons[String(i.kind || "").toLowerCase()] || "input-mouse", "input-mouse"])
    case "wifiDevice":
        return themed(i.off ? ["network-wireless-disconnected", "network-wireless"] : ["network-wireless"])
    case "wifiNetwork":
        return themed([wifiSignalIcon(i.signal), "network-wireless"])
    case "btAdapter":
        return themed(i.off ? ["preferences-system-bluetooth-inactive", "preferences-system-bluetooth"] : ["preferences-system-bluetooth"])
    case "btDevice":
        return themed((bluetoothIcons[i.icon] ? [bluetoothIcons[i.icon]] : []).concat(["preferences-system-bluetooth"]))
    case "ztService":
        return themed(["network-vpn"])
    case "ztNetwork":
        return themed(["network-workgroup", "network-vpn"])
    case "wiredDevice":
        return themed(i.off || i.unplugged ? ["network-wired-disconnected", "network-wired"] : ["network-wired"])
    case "wiredNetwork":
        return themed(i.off ? ["network-wired-disconnected", "network-wired"] : ["network-wired-activated", "network-wired"])
    default:
        return []
    }
}

// "5180 MHz" as "5 GHz" - Wi-Fi's bands by frequency.
function band(frequency) {
    const mhz = parseInt(frequency, 10)
    if (!(mhz > 0)) return ""
    if (mhz >= 5925) return "6 GHz"
    if (mhz >= 4900) return "5 GHz"
    return "2.4 GHz"
}

// ---------------- joining a Wi-Fi network ----------------
// What a network's security asks of whoever joins it, from nmcli's SECURITY
// column ("WPA2", "WPA1 WPA2", "WPA2 WPA3", "WPA3", "OWE", "WEP", "WPA2
// 802.1X", "" or "--" for none): open, owe (open but encrypted), psk (a
// WPA/WPA2 password - WPA2/WPA3 networks take it too), sae (WPA3 only), wep,
// or enterprise (a username or certificate: not joined from here).
function wifiSecurityKind(security) {
    const s = String(security || "").trim().toUpperCase()
    if (s.length === 0 || s === "--") return "open"
    if (s.indexOf("802.1X") !== -1) return "enterprise"
    if (/\bWPA[12]?\b/.test(s)) return "psk"
    if (s.indexOf("WPA3") !== -1) return "sae"
    if (s.indexOf("OWE") !== -1) return "owe"
    if (s.indexOf("WEP") !== -1) return "wep"
    return "psk"
}

// The same from Quickshell's own name for it (WifiSecurityType.toString), for
// a network nmcli's list hasn't caught up with yet.
function wifiSecurityKindFromName(name) {
    const s = String(name || "").toLowerCase()
    if (/eap|802|enterprise|leap|suite/.test(s)) return "enterprise"
    if (/sae|wpa3/.test(s)) return "sae"
    if (/psk|wpa/.test(s)) return "psk"
    if (/owe/.test(s)) return "owe"
    if (/wep/.test(s)) return "wep"
    if (/open|none/.test(s)) return "open"
    return "psk"
}

function wifiNeedsPassword(kind) {
    return kind === "psk" || kind === "sae" || kind === "wep"
}

// What helpers/wifi-join.sh printed, as something to show: { ok, message,
// askAgain } - askAgain when it's the password that was wrong.
function wifiJoinResult(output, networkName) {
    const lines = String(output || "").split("\n").map(l => l.trim()).filter(l => l.length > 0)
    const last = lines.length > 0 ? lines[lines.length - 1] : ""
    if (last === "ok") return { ok: true, message: "", askAgain: false }
    const text = last.replace(/^error\s*/, "").replace(/^Error:\s*/, "")
    const name = networkName || "the network"
    if (text === "password-length")
        return { ok: false, message: "A WPA password is 8 to 63 characters (or 64 hex digits).", askAgain: true }
    if (/secrets were required|no secrets|802-1x supplicant|psk: property is invalid|wep-key0: property is invalid|password|4-way handshake/i.test(text))
        return { ok: false, message: "Wrong password for " + name + ".", askAgain: true }
    if (/could not be found|not found|no network with ssid/i.test(text))
        return { ok: false, message: name + " isn't in range any more.", askAgain: false }
    if (/timeout|timed out/i.test(text))
        return { ok: false, message: "Joining " + name + " timed out.", askAgain: false }
    if (/not authorized|permission/i.test(text))
        return { ok: false, message: "NetworkManager didn't allow it: " + text, askAgain: false }
    return { ok: false, message: "Couldn't join " + name + (text.length > 0 ? ": " + text : "."), askAgain: false }
}

// ---------------- pairing a Bluetooth device ----------------
// A BlueZ error (helpers/bt_agent's "failed" event) as something to show.
var bluetoothErrors = {
    "org.bluez.Error.AuthenticationFailed": "the codes didn't match, or it was turned down",
    "org.bluez.Error.AuthenticationCanceled": "cancelled",
    "org.bluez.Error.AuthenticationRejected": "the device turned it down",
    "org.bluez.Error.AuthenticationTimeout": "nothing was answered in time",
    "org.bluez.Error.ConnectionAttemptFailed": "couldn't reach it - is it still in pairing mode?",
    "org.bluez.Error.InProgress": "it's already being paired",
    "org.bluez.Error.DoesNotExist": "it's gone - it may have left pairing mode",
    "org.freedesktop.DBus.Error.UnknownObject": "it's gone - it may have left pairing mode",
    "org.freedesktop.DBus.Error.NoReply": "it took too long to answer",
    "org.freedesktop.DBus.Error.ServiceUnknown": "Bluetooth isn't running"
}

function bluetoothError(error, message) {
    if (bluetoothErrors[error]) return bluetoothErrors[error]
    // BlueZ's own reasons for a failed connect.
    const m = String(message || "")
    if (/profile-unavailable/.test(m)) return "it has nothing this computer can connect to (fine for a phone)"
    if (/page-timeout|host-down/.test(m)) return "it didn't answer - is it on and close by?"
    if (/already-connected/.test(m)) return "it's already connected"
    return m.length > 0 ? m : String(error || "it failed")
}

// What a device asks to use (helpers/bt_agent's "service" question), by the
// profile's UUID.
var bluetoothServices = {
    "0000110a": "audio (playing to it)",
    "0000110b": "audio",
    "0000110c": "media controls",
    "0000110e": "media controls",
    "0000110d": "audio",
    "00001108": "a headset's controls",
    "00001112": "a headset's controls",
    "0000111e": "hands-free calling",
    "0000111f": "hands-free calling",
    "00001124": "input (keyboard, mouse or controller)",
    "00001812": "input (keyboard, mouse or controller)",
    "00001105": "sending files",
    "00001106": "file transfer",
    "0000112f": "the phone book",
    "00001132": "messages",
    "00001116": "network sharing",
    "00001115": "network sharing",
    "00001117": "network sharing"
}

function bluetoothServiceName(uuid) {
    const u = String(uuid || "").toLowerCase()
    return bluetoothServices[u.slice(0, 8)] || ("a service (" + u + ")")
}

// What the details panel asks while pairing (helpers/bt_agent): `kind` is
// "request" (a question to answer) or "display" (a code to type on the
// device), `item` the agent's event - its type, the device's name, and for a
// service its UUID, for a code being typed how many digits are in.
function bluetoothQuestion(kind, item) {
    const name = item.name || item.address || "The device"
    if (kind === "display") {
        if (item.type === "pin") return "Type this PIN on " + name + ":"
        const typed = parseInt(item.entered, 10) || 0
        return "Type this code on " + name + ", then press Enter there" + (typed > 0 ? " (" + typed + " typed so far):" : ":")
    }
    switch (item.type) {
    case "confirm":
        return "Pair with " + name + "? Only if it shows this same code:"
    case "authorize":
        return name + " wants to pair with this computer."
    case "service":
        return name + " wants to use " + bluetoothServiceName(item.uuid) + "."
    case "pin":
        return "Type the PIN for " + name + " - often 0000 or 1234, or the one in its manual."
    case "passkey":
        return "Type the 6-digit code " + name + " shows."
    default:
        return name + " is asking something this can't answer."
    }
}
