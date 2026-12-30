import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "../../Config.js" as Config
import "../common"
import "controls"
import "ShortcutsMouse.js" as MouseLayout
import "ShortcutsKeyboard.js" as KeyboardLayout

// Settings > Shortcuts: a keyboard, one rectangle per key, and a mouse beside
// it, with its implicit size fitted around both for SettingsScreen.qml's
// floating window. The box under them picks which keyboard: a full-size one, or
// one of the smaller sizes they're sold in. Clicking a key or mouse button
// opens a panel listing its binds, each with edit and remove buttons, and a +
// button for adding a new one. The mouse has its buttons, wheel up and down,
// and Forward and Back on its left side; the + below its wheel opens a panel of
// the rest (a tilting wheel, extra buttons 6 - 16, the F13 - F24 keys some
// mice send), where pressing a button finds it too. See ShortcutsMouse.js.
// Add and Edit share one form, which changes nothing until it's saved, so
// cancelling or leaving the tab or the settings screen discards it.
//
// A key's border shows its state, across all modifiers: fgcolordark when
// unused, fgcolor when bound. Its label is in fgcolorlight when one of its binds
// has a description, which also shows in a hint while the key is hovered. Super,
// Shift, Ctrl, Alt and AltGr are for holding down rather than binding, so they
// ignore the mouse and are hatched like Project Mortar's OFFLINE sectors, its
// own look for "can't be picked".
//
// With Logitech compatibility on (Settings > General > Input), right-clicking
// one gives its border a color of its own, or fgcolorlight, instead
// (KeyColorPopup.qml), which its light on a Logitech keyboard has too while META
// is held (common/DeviceLights.qml). Dragged over others with the button down,
// they're all given it, once it's let go.
//
// The bound keys come from `hyprctl binds -j`, so binds written by hand in
// hyprland.lua show up too. What's changed here is saved to shortcuts.json
// (the source of truth for this tab) and turned into hypr/shortcuts.lua,
// which hyprland.lua loads after its own binds, so a change survives
// reloads and restarts. It's also applied right away through `hyprctl eval`
// rather than a reload, because a reload reverts runtime-only state such as
// the monitor layout. For the same reason hyprland.lua loads shortcuts.lua
// with dofile: Hyprland watches every file loaded with require and reloads
// the whole config whenever one is written.
//
// Removing or replacing a hyprland.lua bind can't edit that file, so the
// combo goes on shortcuts.json's `removed` list, which shortcuts.lua
// unbinds. Hyprland's hl.unbind is case-sensitive, so that list keeps each
// combo exactly as hyprctl reported it.
//
// Descriptions set in hyprland.lua (hl.bind's `description` option) are read
// from hyprctl. One edited here is kept in shortcuts.json by combo and wins
// over that, an empty one included, so a hyprland.lua bind can be changed
// without being rebound. Hyprland doesn't report a Lua bind's action in a form
// that can be written back, so the form fills it in from hyprland.lua's own
// hl.bind lines. Leaving it unchanged leaves the bind alone, options like
// `locked` included; changing it or the combo makes it one of this tab's binds,
// which don't carry those options.
//
// Passthrough (Hyprland's `non_consuming`, off unless ticked) lets the app get
// the key or button too, rather than the bind keeping it to itself. It's
// written out only for a bind that has it, so every other one's line in
// shortcuts.lua is what it always was. Hyprland can't change a bind it has, so
// ticking it on a hyprland.lua bind makes that bind again from here, with the
// same action and options. One that can't be copied whole (see copyOptions) is
// left alone, its box locked, as are Drag and Resize window: Hyprland passes on
// the press that starts a drag but never the release that ends it, which would
// leave the app with the button held down.
//
// A bind can be on a keycode rather than a keysym (code:52), to stay on one
// spot of the keyboard whatever the layout - the wallpaper carousel's is. It
// shows on that key, under the letter the layout drawn has there.
//
// The Global shortcuts action offers what apps have registered with Hyprland,
// from `hyprctl globalshortcuts -j`, so an app only shows up while it's running.
// The shell's own are left out, as they already have actions of their own.
Item {
    id: root

    // The most room this tab can take.
    property real panelWidth: 800
    property real maxHeight: 600
    property real uiScale: 1.0
    property bool active: false

    readonly property real keyboardMargin: Config.scaled(18, root.uiScale)
    readonly property real keyGap: Config.scaled(4, root.uiScale)
    // The row under the keys, and the space it leaves them.
    readonly property real sizeRowHeight: Config.scaled(28, root.uiScale)
    readonly property real sizeRowGap: Config.scaled(14, root.uiScale)
    // Every size's keys are as big as the full one's, which fills the room there
    // is, so a smaller keyboard is drawn smaller. Past a UI Scale of 100% those
    // get tight for their labels: there, a smaller one's grow into the room it
    // frees.
    readonly property real keyUnit: Math.min(root.unitFor(root.boardUnitsWide),
        Math.max(root.unitFor(KeyboardLayout.fullWidth), Config.scaled(55, root.uiScale)))

    // The biggest a key can be on a keyboard that many keys wide. None is taller
    // than the mouse.
    function unitFor(unitsWide) {
        return Math.min(
            (root.panelWidth - root.keyboardMargin * 2 + root.keyGap) / (unitsWide + root.mouseGap + MouseLayout.bodyWidth),
            (root.maxHeight - root.keyboardMargin * 2 - root.sizeRowGap - root.sizeRowHeight + root.keyGap) / MouseLayout.bodyHeight)
    }

    // A key's trailing gap is left off, so the last column and row end flush
    // and the margin is even all the way around. Beside a keyboard without a
    // function row, the mouse reaches down further than the row under the keys.
    implicitWidth: root.keyUnit * (root.mouseLeft + MouseLayout.bodyWidth) - root.keyGap + root.keyboardMargin * 2
    implicitHeight: Math.max(root.keyUnit * root.boardUnitsTall - root.keyGap + root.sizeRowGap + root.sizeRowHeight,
        root.keyUnit * MouseLayout.bodyHeight - root.keyGap) + root.keyboardMargin * 2

    // ---------------- size ----------------
    // Which keyboard is drawn, picked under it: one of KeyboardLayout.sizes, in
    // percent. Only what's drawn: a bind on a key a smaller one leaves out keeps
    // working, and shows again in a size that has it.
    property int keyboardSize: {
        try {
            const saved = JSON.parse(sizeFile.text()).size
            return KeyboardLayout.sizes.indexOf(saved) !== -1 ? saved : 100
        } catch (e) {
            return 100
        }
    }

    function setKeyboardSize(size) {
        root.keyboardSize = size
        sizeFile.setText(JSON.stringify({ size: size }, null, 2) + "\n")
    }

    // Not watched: this is the only writer.
    FileView {
        id: sizeFile
        path: Quickshell.env("HOME") + "/.config/quickshell/keyboardsettings.json"
        // Read before anything's drawn, or the full one would show first.
        blockLoading: true
        // Not there until a size is picked - that's 100%, not an error.
        printErrors: false
    }

    // ---------------- layout ----------------
    // An ISO board of the size picked, drawn in the layout Hyprland binds by
    // (see ShortcutsKeyboard.js): its keys' labels and keysyms come from that
    // layout's keymap once it's read. Until then, or without xkbcli, they're
    // Croatian QWERTZ's. Sizes and positions are in key units.
    readonly property var keys: KeyboardLayout.layout(root.keyboardSize, root.layoutSyms, root.keysymChars)
    readonly property real boardUnitsWide: Math.max.apply(null, root.keys.map(k => k.x + k.w))
    readonly property real boardUnitsTall: Math.max.apply(null, root.keys.map(k => k.y + k.h))
    // The mouse's body starts a key out from the keyboard, leaving room for the
    // side buttons sticking out of its left edge.
    readonly property real mouseGap: 1
    readonly property real mouseLeft: root.boardUnitsWide + root.mouseGap
    readonly property var lockedKeySyms: KeyboardLayout.lockedKeySyms

    // The drawn layout's keysyms by key name, and every keysym's character -
    // empty until read (keymapProcess, keysymsProcess).
    property var layoutSyms: ({})
    property var keysymChars: ({})

    // What a key goes by in a bind: its keysym, and its keycode (code:52),
    // which a bind made to stay on one spot of the keyboard uses.
    function keyIds(key) {
        return (key.more ? root.moreSyms : [key.sym].concat(key.code ? [key.code] : [])).map(s => s.toLowerCase())
    }

    // The mouse's parts, in the same units (`more` is its +), and what + offers.
    readonly property var mouseButtons: MouseLayout.layout(root.mouseLeft)
    readonly property var moreButtons: MouseLayout.moreButtons()
    readonly property var moreSyms: root.moreButtons.map(b => b.sym)
    readonly property var mouseNames: MouseLayout.namesBySym(root.mouseButtons.concat(root.moreButtons))
    // And a key bound by its keycode, by its label in the layout drawn.
    readonly property var comboNames: {
        const names = Object.assign({}, root.mouseNames)
        for (const k of root.keys) {
            if (k.code) names[k.code] = k.label
        }
        return names
    }

    // A combo as it's shown: mouse parts by name ("SUPER + Left button"), a
    // key bound by keycode by its label ("SUPER + code:52" is "SUPER + Y" on
    // QWERTZ, "SUPER + Z" on QWERTY).
    function prettyCombo(combo) {
        return MouseLayout.prettyCombo(combo, root.comboNames)
    }

    // Actions renamed since a bind of them could have been saved here: what that
    // bind's lua and label are now (see the store's loading below).
    readonly property var renamedActions: ({
        "hl.dsp.workspace.next_on_hovered()": { lua: "hl.dsp.workspace.next_on_hovered()", label: "Next unmanaged workspace" },
        "hl.dsp.workspace.new_on_hovered()": { lua: "hl.dsp.workspace.send_to_empty()", label: "Send window to empty workspace" }
    })

    // ---------------- actions offered for a new bind ----------------
    // `button` ones only for mouse buttons: they follow the mouse while it's held.
    readonly property var actions: [
        { label: "Run command", command: true },
        { label: "Close window", lua: "hl.dsp.window.close()" },
        { label: "Drag window", lua: "hl.dsp.window.drag()", button: true },
        { label: "Resize window", lua: "hl.dsp.window.resize()", button: true },
        { label: "Toggle floating", lua: "hl.dsp.window.float({ action = \"toggle\" })" },
        { label: "Maximize", lua: "hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\" })" },
        { label: "Fullscreen", lua: "hl.dsp.window.fullscreen({ mode = \"fullscreen\", action = \"toggle\" })" },
        { label: "Go to workspace", workspace: "hl.dsp.focus({ workspace = %1 })" },
        // workspace.lua's (see A workspace of its own there): the unmanaged workspaces
        // with windows of the monitor under the cursor (a new one when it has none);
        // and the focused window sent to an empty one on its monitor.
        { label: "Next unmanaged workspace", lua: "hl.dsp.workspace.next_on_hovered()" },
        { label: "Send window to empty workspace", lua: "hl.dsp.workspace.send_to_empty()" },
        { label: "Move window to workspace", workspace: "hl.dsp.window.move({ workspace = %1, follow = false })" },
        { label: "Lock screen", lua: "hl.dsp.global(\"quickshell:lockscreen\")" },
        { label: "Power menu", lua: "hl.dsp.global(\"quickshell:powermenu\")" },
        { label: "Clipboard", lua: "hl.dsp.global(\"quickshell:clipboard\")" },
        { label: "Notifications", lua: "hl.dsp.global(\"quickshell:notifications\")" },
        { label: "Dashboard", lua: "hl.dsp.global(\"quickshell:dashboard\")" },
        { label: "Settings", lua: "hl.dsp.global(\"quickshell:settingsscreen\")" },
        { label: "Screenshot", lua: "hl.dsp.global(\"quickshell:screenshot\")" },
        { label: "Dropdown console", lua: "hl.dsp.global(\"quickshell:dropdownconsole\")" },
        { label: "Manual dim", lua: "hl.dsp.global(\"quickshell:manualdim\")" },
        { label: "Next input language", lua: "hl.dsp.global(\"quickshell:inputlanguage\")" },
        // purpura.lua's: held, the wallpaper carousel (panels/WallpaperCarousel.qml).
        { label: "Wallpaper carousel", lua: "hl.dsp.wallpaper.carousel()" },
        { label: "Global shortcuts", global: true }
    ]
    readonly property bool selectedIsButton: !!root.selectedKey && MouseLayout.isButton(root.selectedKey.sym)
    readonly property var formActions: root.actions.filter(a => !a.button || root.selectedIsButton)
    readonly property var actionLabels: root.formActions.map(a => a.label)
    // The shell's workspaces stop at 5 (see WorkspaceRow.qml).
    readonly property var workspaceLabels: ["1", "2", "3", "4", "5"]
    readonly property var modifierNames: ["SUPER", "CTRL", "ALT", "SHIFT"]

    // ---------------- binds ----------------
    // { binds: [{ combo, key, label, lua, passthrough, options }], removed: [combo],
    //   descriptions: { comboKey: text } }
    // passthrough only when it's on, and options (hl.bind's others, by name) only
    // on a bind copied from hyprland.lua with some.
    property var store: ({ binds: [], removed: [], descriptions: {} })
    // Parsed `hyprctl binds -j`.
    property var liveBinds: []
    // Parsed `hyprctl globalshortcuts -j`: [{ name: "app:id", description }].
    property var liveGlobals: []
    // hyprland.lua's bind actions as Lua text, by comboKey, and the options each
    // was made with (see parseOptions).
    property var sourceActions: ({})
    property var sourceOptions: ({})
    property string applyError: ""

    function comboKey(combo) {
        const parts = combo.split("+").map(p => p.trim().toLowerCase())
        const key = parts.pop()
        return parts.sort().concat([key]).join("+")
    }

    // A combo's modifiers alone, as comboKey has them.
    function comboMods(combo) {
        return root.comboKey(combo).split("+").slice(0, -1).join("+")
    }

    function comboFromLive(bind) {
        const bits = [[64, "SUPER"], [4, "CTRL"], [8, "ALT"], [1, "SHIFT"], [2, "CAPS"], [16, "MOD2"], [32, "MOD3"], [128, "MOD5"]]
        const parts = bits.filter(b => bind.modmask & b[0]).map(b => b[1])
        parts.push(root.keyFromLive(bind))
        return parts.join(" + ")
    }

    // A bind's key as a combo has it: one bound by keycode as code:<n>.
    function keyFromLive(bind) {
        return bind.key || (bind.keycode ? "code:" + bind.keycode : "")
    }

    // The end of the call opened by text's first parenthesis, skipping
    // any inside strings.
    function callEnd(text) {
        let depth = 0
        let quote = ""
        for (let i = 0; i < text.length; i++) {
            const c = text[i]
            if (quote) {
                if (c === "\\") i++
                else if (c === quote) quote = ""
            } else if (c === "\"" || c === "'") {
                quote = c
            } else if (c === "(") {
                depth++
            } else if (c === ")" && --depth === 0) {
                return i + 1
            }
        }
        return -1
    }

    // Lua text with every string in it emptied, so what's inside one can't pass
    // for code.
    function withoutStrings(lua) {
        return lua.replace(/"(\\.|[^"\\])*"|'(\\.|[^'\\])*'/g, "\"\"")
    }

    // The options a hl.bind line ends with, `rest` being all of it after the
    // action: the names of those that are on, its description aside. Null when
    // there's more to them than that.
    function parseOptions(rest) {
        const table = root.withoutStrings(rest).match(/^\s*(?:,\s*\{([^{}]*)\}\s*)?\)\s*;?\s*(?:--.*)?$/)
        if (!table) return null
        const names = []
        for (const item of (table[1] || "").split(",")) {
            if (item.trim().length === 0) continue
            const option = item.match(/^\s*(\w+)\s*=\s*(true|false|"")\s*$/)
            if (!option) return null
            if (option[2] === "true") names.push(option[1])
        }
        return names
    }

    // Whether an action's Lua text means the same outside hyprland.lua: no
    // variable of that file's in it, only calls, strings, numbers and the like.
    function standsAlone(lua) {
        return !/[A-Za-z_]/.test(root.withoutStrings(lua).replace(/\bhl(\.\w+)+|\w+\s*=|\b(true|false|nil)\b/g, ""))
    }

    // Reads each single-line hl.bind, with plain string locals like mainMod
    // filled in: { actions, options }, both by comboKey. The first bind on a
    // combo wins, which for a press/release pair is the press.
    function parseSourceActions(text) {
        const locals = {}
        const found = {}
        const options = {}
        for (const line of text.split("\n")) {
            const local = line.match(/^\s*local\s+(\w+)\s*=\s*"([^"]*)"/)
            if (local) {
                locals[local[1]] = local[2]
                continue
            }
            const bind = line.match(/^\s*hl\.bind\((.*?),\s*(hl\.dsp\..*)$/)
            if (!bind) continue
            const end = root.callEnd(bind[2])
            if (end === -1) continue
            const combo = bind[1].split("..").map(part => {
                const piece = part.trim()
                return piece.startsWith("\"") ? piece.slice(1, -1) : (locals[piece] || "")
            }).join("")
            const id = root.comboKey(combo)
            if (found[id] !== undefined) continue
            found[id] = bind[2].slice(0, end).replace(/\((\w+)\)$/, (call, name) =>
                locals[name] !== undefined ? "(" + JSON.stringify(locals[name]) + ")" : call)
            options[id] = root.parseOptions(bind[2].slice(end))
        }
        // A hyprland.lua from before Next unmanaged workspace and Send window to
        // empty workspace has no binds for them, so workspace.lua makes them (see A
        // workspace of its own there): each on its own combo, unless something else
        // is bound there or that action is bound somewhere already - Send window to
        // empty workspace under its old name too (new_on_hovered(), New workspace's
        // from before, which makes the same now).
        const mod = locals.mainMod || "SUPER"
        const defaults = [
            { combo: mod + " + Tab", lua: ["hl.dsp.workspace.next_on_hovered()"] },
            { combo: mod + " + CTRL + Tab", lua: ["hl.dsp.workspace.send_to_empty()", "hl.dsp.workspace.new_on_hovered()"] },
            // And the wallpaper carousel, purpura.lua's the same way - on the key
            // right of the ISO key, by keycode, so on the same spot on any layout.
            { combo: mod + " + code:52", lua: ["hl.dsp.wallpaper.carousel()"], also: [mod + " + Y"] }
        ]
        const bound = Object.keys(found).map(id => found[id])
        for (const d of defaults) {
            const id = root.comboKey(d.combo)
            // `also`: where it was before, which purpura.lua leaves alone too.
            const taken = [d.combo].concat(d.also || []).some(c => found[root.comboKey(c)] !== undefined)
            if (taken || d.lua.some(lua => bound.indexOf(lua) !== -1)) continue
            found[id] = d.lua[0]
            options[id] = []
        }
        return { actions: found, options: options }
    }

    // The options to make a hyprland.lua bind again with, passthrough aside, or
    // null when a copy wouldn't be the same bind: its action or options can't be
    // read off its line, or there are more binds on its combo (a press and a
    // release, say), which unbinding it would take along.
    function copyOptions(bind) {
        const id = root.comboKey(bind.combo)
        const lua = root.sourceActions[id]
        if (!lua || !root.standsAlone(lua) || !root.sourceOptions[id]) return null
        const there = root.liveBinds.filter(b => !b.mouse && !b.catch_all && !b.submap && root.comboKey(root.comboFromLive(b)) === id)
        return there.length === 1 ? root.sourceOptions[id].filter(name => name !== "non_consuming") : null
    }

    function descriptionFromLive(bind) {
        return bind.has_description === false ? "" : (bind.description || "")
    }

    function labelFromLive(bind) {
        const dispatcher = bind.dispatcher || ""
        if (dispatcher.length === 0 || dispatcher.startsWith("__")) return "Set in hyprland.lua"
        return (dispatcher + " " + (bind.arg || "")).trim()
    }

    // Everything bound right now: this tab's own binds, then whatever else
    // Hyprland reports. Own binds stay listed even if hyprctl can't be read.
    readonly property var allBinds: {
        const notes = root.store.descriptions
        const own = root.store.binds.map(b => ({
            combo: b.combo,
            key: b.key,
            label: b.label,
            description: notes[root.comboKey(b.combo)] || "",
            passthrough: !!b.passthrough,
            own: true
        }))
        const seen = {}
        for (const b of own) seen[root.comboKey(b.combo)] = true

        // Several binds can share a combo - workspace.lua's drop binds share the
        // window drag's, and come first - so the first of them with a
        // description stands for the lot.
        const others = []
        const otherAt = {}
        for (const b of root.liveBinds) {
            const key = root.keyFromLive(b)
            if (!key || b.mouse || b.catch_all || b.submap) continue
            const combo = root.comboFromLive(b)
            const id = root.comboKey(combo)
            const entry = {
                combo: combo,
                key: key,
                label: root.labelFromLive(b),
                description: notes[id] !== undefined ? notes[id] : root.descriptionFromLive(b),
                passthrough: !!b.non_consuming,
                own: false
            }
            if (otherAt[id] !== undefined) {
                if (!others[otherAt[id]].description && entry.description) others[otherAt[id]] = entry
                continue
            }
            if (seen[id]) continue
            seen[id] = true
            otherAt[id] = others.length
            others.push(entry)
        }
        return own.concat(others)
    }

    readonly property var boundKeys: {
        const found = {}
        for (const b of root.allBinds) found[b.key.toLowerCase()] = true
        return found
    }

    readonly property var describedKeys: {
        const found = {}
        for (const b of root.allBinds) {
            if (b.description) found[b.key.toLowerCase()] = true
        }
        return found
    }

    // The key under the mouse and what its hint shows, one line per described
    // bind - for the mouse's +, those of everything it offers.
    property var hoveredKey: null
    readonly property var hoveredHintLines: {
        if (!root.hoveredKey) return []
        const syms = root.keyIds(root.hoveredKey)
        return root.allBinds
            .filter(b => b.description && syms.indexOf(b.key.toLowerCase()) !== -1)
            .map(b => root.prettyCombo(b.combo) + ": " + b.description)
    }

    // The keys whose color popup is open - or that are being dragged over for
    // it, till the right button's let go (selecting) - and the one it's opened
    // on, the last the mouse was on; none and null when closed.
    property var coloredKeys: []
    property var coloredKey: null
    property bool selecting: false
    readonly property var coloredIds: root.coloredKeys.map(key => root.colorId(key))
    // Where the mouse was last, on `keyboard`.
    property point selectedTo: Qt.point(0, 0)

    // What a key's color is kept under: its keycode, or the mouse button.
    function colorId(key) {
        return !key || key.more ? "" : key.code || key.sym
    }

    function startSelecting(key, at) {
        root.hoveredKey = null
        root.coloredKeys = [key]
        root.coloredKey = key
        root.selectedTo = at
        root.selecting = true
    }

    // Every key on the way there: a quick drag's told of only every so often.
    function selectTo(at) {
        const from = root.selectedTo
        const steps = Math.max(1, Math.ceil(Math.hypot(at.x - from.x, at.y - from.y) / (root.keyUnit / 6)))
        const keys = root.coloredKeys.slice()
        for (let i = 1; i <= steps; ++i) {
            const key = root.colorableAt(from.x + (at.x - from.x) * i / steps, from.y + (at.y - from.y) * i / steps)
            if (!key) continue
            root.coloredKey = key
            if (!keys.some(k => root.colorId(k) === root.colorId(key))) keys.push(key)
        }
        root.selectedTo = at
        if (keys.length !== root.coloredKeys.length) root.coloredKeys = keys
    }

    function stopSelecting() {
        if (!root.selecting) return
        root.selecting = false
        root.hoveredKey = null
        colorPopup.forceActiveFocus()
    }

    // The key at a point of `keyboard` that can have a color, or null.
    function colorableAt(x, y) {
        const unit = root.keyUnit
        const at = root.keys.concat(root.mouseButtons).filter(k => x >= k.x * unit && x < (k.x + k.w) * unit - root.keyGap
            && y >= k.y * unit && y < (k.y + k.h) * unit - root.keyGap).pop()
        return at && root.colorId(at) !== "" && root.lockedKeySyms.indexOf(at.sym) === -1 ? at : null
    }

    function closeColor() {
        root.selecting = false
        root.coloredKeys = []
        root.coloredKey = null
        root.forceActiveFocus()
    }

    // The key whose panel is open; null when closed.
    property var selectedKey: null
    // The mouse's more-buttons panel, open instead of a key's.
    property bool pickingButton: false
    readonly property var selectedBinds: root.selectedKey
        ? root.allBinds.filter(b => root.keyIds(root.selectedKey).indexOf(b.key.toLowerCase()) !== -1)
        : []

    // The bind form, hidden until + or a bind's Edit is clicked.
    property bool formOpen: false
    // The bind being edited, or null when adding a new one.
    property var editingBind: null
    property var formModifiers: ["SUPER"]
    property int formAction: 0
    property int formWorkspace: 0
    // The global shortcut picked or opened with. Empty means the list's first.
    property string formGlobal: ""
    // Includes the form's own, whose app may not be running right now.
    readonly property var globalNames: {
        const names = root.liveGlobals.map(g => g.name).filter(n => n && !n.startsWith("quickshell:"))
        if (root.formGlobal.length > 0 && names.indexOf(root.formGlobal) === -1) names.push(root.formGlobal)
        return names.sort()
    }
    readonly property int formGlobalIndex: Math.max(0, root.globalNames.indexOf(root.formGlobal))
    readonly property string formPickedGlobal: root.globalNames[root.formGlobalIndex] || ""
    readonly property var formActionEntry: root.formActions[root.formAction] || root.formActions[0]
    // The key as the bind being edited has it - by keycode, say - or else
    // the key's keysym.
    readonly property string formKey: root.editingBind ? root.editingBind.key : root.selectedKey ? root.selectedKey.sym : ""
    readonly property string formCombo: root.selectedKey ? root.modifierNames
        .filter(m => root.formModifiers.indexOf(m) !== -1)
        .concat([root.formKey])
        .join(" + ") : ""
    // A different bind already on the combo, which saving would replace -
    // the key's binds all being on this key, by keysym or keycode, one with
    // the same modifiers.
    readonly property var formConflict: root.selectedBinds.find(b =>
        root.comboMods(b.combo) === root.comboMods(root.formCombo) && !root.isEditing(b)) || null
    readonly property bool formCommandEmpty: !!root.formActionEntry.command && commandInput.text.trim().length === 0
    readonly property bool formGlobalEmpty: !!root.formActionEntry.global && root.formPickedGlobal.length === 0
    // What the form opened with, to tell whether the action was changed.
    property int formOriginalAction: 0
    property int formOriginalWorkspace: 0
    property string formOriginalGlobal: ""
    property string formOriginalCommand: ""
    // An action the form has no entry for, shown as its Lua text.
    property string formRawAction: ""
    readonly property bool formActionUnchanged: root.formAction === root.formOriginalAction
        && root.formWorkspace === root.formOriginalWorkspace
        && (!root.formActionEntry.global || root.formPickedGlobal === root.formOriginalGlobal)
        && (!root.formActionEntry.command || commandInput.text.trim() === root.formOriginalCommand)
    // Whether what's being edited still has the combo and action it opened with.
    readonly property bool formSameBind: !!root.editingBind && root.isEditing({ combo: root.formCombo }) && root.formActionUnchanged
    // Its passthrough box, and what that opened as.
    property bool formPassthrough: false
    property bool formOriginalPassthrough: false
    // Its other options, kept while it's the same bind - null for a hyprland.lua
    // one that can't be copied (see copyOptions).
    property var formOptions: []
    readonly property bool formUncopyable: root.formSameBind && root.formOptions === null
    readonly property bool formPassthroughUsable: !root.formActionEntry.button && !root.formUncopyable
    // As it'd be saved: with the box locked, what it was for the same bind, off
    // for any other.
    readonly property bool formPassthroughOn: root.formPassthroughUsable ? root.formPassthrough
        : root.formSameBind && root.formOriginalPassthrough
    readonly property bool formKeepsAction: root.formSameBind && !root.editingBind.own
        && root.formPassthroughOn === root.formOriginalPassthrough
    readonly property bool formNeedsModifier: !!root.selectedKey && MouseLayout.needsModifier(root.selectedKey.sym, root.formModifiers)
    readonly property bool formValid: root.formKeepsAction
        || (!root.formCommandEmpty && !root.formGlobalEmpty && !root.formNeedsModifier)

    function isEditing(bind) {
        return !!root.editingBind && root.comboKey(bind.combo) === root.comboKey(root.editingBind.combo)
    }

    function openKey(key) {
        root.closeForm()
        root.pickingButton = false
        root.selectedKey = key
    }

    function openPicker() {
        root.closeForm()
        root.selectedKey = null
        root.pickingButton = true
        morePanel.forceActiveFocus()
    }

    // A button pressed, a wheel turned or a key typed in the more-buttons
    // panel: its binds, wherever it's drawn. Nothing for what isn't anywhere.
    function pickSym(sym) {
        if (!sym) return
        const entry = root.mouseButtons.concat(root.moreButtons).find(b => b.sym === sym)
        if (entry) root.openKey(entry)
    }

    function resetForm() {
        root.formModifiers = ["SUPER"]
        root.formAction = 0
        root.formWorkspace = 0
        root.formGlobal = ""
        root.formOriginalAction = 0
        root.formOriginalWorkspace = 0
        root.formOriginalGlobal = ""
        root.formOriginalCommand = ""
        root.formRawAction = ""
        root.formPassthrough = false
        root.formOriginalPassthrough = false
        root.formOptions = []
        commandInput.text = ""
        descriptionInput.text = ""
    }

    function openForm() {
        root.resetForm()
        root.editingBind = null
        root.formOpen = true
        commandInput.focusInput()
    }

    // Fills the form from a bind: this tab's own binds keep their action in
    // the store, the rest are read from hyprland.lua.
    function editBind(bind) {
        root.resetForm()
        const parts = bind.combo.split("+").map(p => p.trim().toUpperCase())
        root.formModifiers = root.modifierNames.filter(m => parts.indexOf(m) !== -1)
        descriptionInput.text = bind.description

        const stored = root.store.binds.find(b => b.combo === bind.combo)
        const lua = stored ? stored.lua : root.sourceActions[root.comboKey(bind.combo)]
        if (lua) root.fillAction(lua)
        root.formOriginalAction = root.formAction
        root.formOriginalWorkspace = root.formWorkspace
        root.formOriginalGlobal = root.formGlobal
        root.formOriginalCommand = commandInput.text.trim()
        root.formPassthrough = bind.passthrough
        root.formOriginalPassthrough = bind.passthrough
        root.formOptions = stored ? stored.options || [] : root.copyOptions(bind)

        root.editingBind = bind
        root.formOpen = true
        descriptionInput.focusInput()
    }

    function fillAction(lua) {
        const command = lua.match(/^hl\.dsp\.exec_cmd\((".*")\)$/)
        if (command) {
            try {
                commandInput.text = JSON.parse(command[1])
                return
            } catch (e) {
                // A Lua escape JSON doesn't have: shown as Lua below.
            }
        }
        for (let i = 0; i < root.formActions.length; i++) {
            const action = root.formActions[i]
            if (action.lua === lua) {
                root.formAction = i
                return
            }
            if (!action.workspace) continue
            const workspace = root.workspaceLabels.findIndex(w => action.workspace.replace("%1", w) === lua)
            if (workspace !== -1) {
                root.formAction = i
                root.formWorkspace = workspace
                return
            }
        }
        const shortcut = lua.match(/^hl\.dsp\.global\("([^"]+)"\)$/)
        if (shortcut) {
            root.formAction = root.formActions.findIndex(a => a.global)
            root.formGlobal = shortcut[1]
            return
        }
        root.formRawAction = lua
        commandInput.text = lua
    }

    function closeForm() {
        root.formOpen = false
        root.editingBind = null
        panel.forceActiveFocus()
    }

    function closeKey() {
        root.formOpen = false
        root.editingBind = null
        root.selectedKey = null
        root.pickingButton = false
        root.forceActiveFocus()
    }

    function toggleModifier(name) {
        root.formModifiers = root.formModifiers.indexOf(name) === -1
            ? root.formModifiers.concat([name])
            : root.formModifiers.filter(m => m !== name)
    }

    // "com.discordapp.Discord:toggle-mute" reads as "Discord - " and then the
    // description the app registered, or failing that its id for the shortcut.
    function globalLabel(name) {
        const colon = name.indexOf(":")
        const app = colon > 0 ? name.slice(0, colon).split(".").pop() + " - " : ""
        const live = root.liveGlobals.find(g => g.name === name)
        return app + ((live && live.description) || name.slice(colon + 1))
    }

    // Double-quoted JSON strings are valid Lua strings once control
    // characters, whose \u escapes differ in Lua, are gone.
    function luaString(text) {
        return JSON.stringify(text.replace(/[\x00-\x1f\x7f]/g, ""))
    }

    function submitForm() {
        if (!root.formValid) return
        const description = descriptionInput.text.trim()
        if (root.formKeepsAction) {
            const descriptions = Object.assign({}, root.store.descriptions)
            descriptions[root.comboKey(root.formCombo)] = description
            root.saveStore(Object.assign({}, root.store, { descriptions: descriptions }))
            root.closeKey()
            return
        }
        const entry = root.formActionEntry
        let label = entry.label
        let lua = entry.lua
        if (entry.command) {
            const command = commandInput.text.trim()
            const raw = command === root.formRawAction
            label = raw ? command : "Run: " + command
            lua = raw ? command : "hl.dsp.exec_cmd(" + root.luaString(command) + ")"
        } else if (entry.workspace) {
            const workspace = root.workspaceLabels[root.formWorkspace]
            label = entry.label + " " + workspace
            lua = entry.workspace.replace("%1", workspace)
        } else if (entry.global) {
            label = root.globalLabel(root.formPickedGlobal)
            lua = "hl.dsp.global(" + root.luaString(root.formPickedGlobal) + ")"
        }
        const bind = { combo: root.formCombo, key: root.formKey, label: label, lua: lua }
        if (root.formPassthroughOn) bind.passthrough = true
        if (root.formSameBind && root.formOptions.length > 0) bind.options = root.formOptions
        root.addBind(bind, description, root.editingBind)
        root.closeKey()
    }

    // Saves a bind on its combo, taking the place of whatever's already there
    // (on the open key with the same modifiers, by keysym or keycode) and of
    // `original`, the bind being edited, if it was on another combo.
    function addBind(bind, description, original) {
        const combo = bind.combo
        const id = root.comboKey(combo)
        const replaced = root.allBinds.filter(b => root.comboKey(b.combo) === id
            || (original && b.combo === original.combo)
            || (root.selectedBinds.indexOf(b) !== -1 && root.comboMods(b.combo) === root.comboMods(combo)))
        const replacedIds = replaced.map(b => root.comboKey(b.combo))

        const removed = root.store.removed.slice()
        const descriptions = Object.assign({}, root.store.descriptions)
        for (const b of replaced) {
            if (!b.own && removed.indexOf(b.combo) === -1) removed.push(b.combo)
            delete descriptions[root.comboKey(b.combo)]
        }
        if (description.length > 0) descriptions[id] = description

        const binds = root.store.binds.filter(b => replacedIds.indexOf(root.comboKey(b.combo)) === -1)
        binds.push(bind)

        root.saveStore({ binds: binds, removed: removed, descriptions: descriptions })
        // The new combo is unbound too, though nothing's on it as far as this tab
        // knows: with an older hyprland.lua that still loads shortcuts.lua with
        // require, writing it makes Hyprland reload, and if that gets in ahead of
        // this eval the bind is already there. hl.bind would add a second one and
        // both would fire, so a toggle would undo itself.
        const unbinds = replaced.map(b => b.combo).concat([combo]).map(c => "hl.unbind(" + root.luaString(c) + ")")
        root.applyLive(unbinds.concat([root.bindLua(bind)]))
    }

    // One of this tab's binds as Lua: nothing after its action unless it has
    // options.
    function bindLua(bind) {
        const options = (bind.options || []).concat(bind.passthrough ? ["non_consuming"] : [])
        return "hl.bind(" + root.luaString(bind.combo) + ", " + bind.lua
            + (options.length > 0 ? ", { " + options.map(o => o + " = true").join(", ") + " }" : "") + ")"
    }

    function removeBind(bind) {
        const removed = root.store.removed.slice()
        if (!bind.own && removed.indexOf(bind.combo) === -1) removed.push(bind.combo)
        const binds = root.store.binds.filter(b => b.combo !== bind.combo)
        const descriptions = Object.assign({}, root.store.descriptions)
        delete descriptions[root.comboKey(bind.combo)]

        root.saveStore({ binds: binds, removed: removed, descriptions: descriptions })
        root.applyLive(["hl.unbind(" + root.luaString(bind.combo) + ")"])
        if (root.isEditing(bind)) root.closeForm()
    }

    function saveStore(next) {
        root.store = next
        storeFile.setText(JSON.stringify(next, null, 2) + "\n")

        const lines = ["-- Generated by Settings > Shortcuts from quickshell/shortcuts.json - edits here get overwritten."]
        for (const combo of next.removed) lines.push("hl.unbind(" + root.luaString(combo) + ")")
        for (const b of next.binds) lines.push(root.bindLua(b))
        luaFile.setText(lines.join("\n") + "\n")
    }

    function applyLive(statements) {
        root.applyQueue.push(statements.join("; "))
        root.applyNext()
    }

    // One at a time: restarting the Process would kill a running eval and
    // lose that change until the next reload.
    property var applyQueue: []

    function applyNext() {
        if (applyProcess.running || root.applyQueue.length === 0) return
        root.applyError = ""
        applyProcess.command = ["hyprctl", "eval", root.applyQueue.shift()]
        applyProcess.running = true
    }

    function refresh() {
        storeProcess.running = false
        storeProcess.running = true
        bindsProcess.running = false
        bindsProcess.running = true
        sourceProcess.running = false
        sourceProcess.running = true
        root.readLayout()
        root.refreshGlobals()
    }

    function refreshGlobals() {
        globalsProcess.running = false
        globalsProcess.running = true
    }

    onActiveChanged: {
        if (root.active) root.refresh()
        else {
            if (root.coloredKey) root.closeColor()
            if (root.selectedKey || root.pickingButton) root.closeKey()
        }
    }
    Component.onCompleted: {
        keysymsProcess.running = true
        root.refresh()
    }

    // Same `cat`-via-Process idiom as ShellSettings.qml: a missing file
    // (first run) is just empty stdout.
    Process {
        id: storeProcess
        command: ["cat", Quickshell.env("HOME") + "/.config/quickshell/shortcuts.json"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const parsed = JSON.parse(text)
                    const binds = parsed.binds || []
                    // Reserve workspace is gone from workspace.lua: a bind of it saved
                    // here would stop the rest of shortcuts.lua loading (workspace.lua
                    // takes it out of there too, as it loads), so it's dropped - and
                    // taken off at once, should it still be bound.
                    const kept = binds.filter(b => !(b && typeof b.lua === "string" && b.lua.indexOf("reserve_workspace") !== -1))
                    // Next and New workspace became Next unmanaged workspace and Send
                    // window to empty workspace (workspace.lua): a bind of either saved
                    // here is given the label it has now - and the new name, though the
                    // old one makes the same.
                    let relabelled = false
                    const binds2 = kept.map(b => {
                        const now = b && root.renamedActions[b.lua]
                        if (!now || (b.lua === now.lua && b.label === now.label)) return b
                        relabelled = true
                        return Object.assign({}, b, now)
                    })
                    root.store = { binds: binds2, removed: parsed.removed || [], descriptions: parsed.descriptions || {} }
                    if (kept.length !== binds.length || relabelled) root.saveStore(root.store)
                    if (kept.length !== binds.length) {
                        root.applyLive(binds.filter(b => kept.indexOf(b) === -1).map(b => "hl.unbind(" + root.luaString(b.combo) + ")"))
                    }
                } catch (e) {
                    root.store = { binds: [], removed: [], descriptions: {} }
                }
            }
        }
    }

    Process {
        id: bindsProcess
        command: ["hyprctl", "binds", "-j"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.liveBinds = JSON.parse(text)
                } catch (e) {
                    root.liveBinds = []
                }
            }
        }
    }

    Process {
        id: globalsProcess
        command: ["hyprctl", "globalshortcuts", "-j"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.liveGlobals = JSON.parse(text)
                } catch (e) {
                    root.liveGlobals = []
                }
            }
        }
    }

    Process {
        id: sourceProcess
        command: ["cat", Quickshell.env("HOME") + "/.config/hypr/hyprland.lua"]

        stdout: StdioCollector {
            onStreamFinished: {
                const source = root.parseSourceActions(text)
                root.sourceActions = source.actions
                root.sourceOptions = source.options
            }
        }
    }

    // The layout drawn: the main keyboard's in use with
    // input.resolve_binds_by_sym on, its first with it off (see
    // ShortcutsKeyboard.js). Read when the tab opens and, while it's open,
    // again on every language switch and config reload.
    property string keymapArgs: ""
    property var mainKeyboard: null
    property bool bindsBySym: false

    function readLayout() {
        bySymProcess.running = false
        bySymProcess.running = true
        devicesProcess.running = false
        devicesProcess.running = true
    }

    function drawLayout() {
        if (!root.mainKeyboard) return
        const layout = KeyboardLayout.bindLayout(root.mainKeyboard, root.bindsBySym)
        if (!layout.layout) return
        const args = JSON.stringify(layout)
        if (args === root.keymapArgs) return
        root.keymapArgs = args
        keymapProcess.running = false
        keymapProcess.command = KeyboardLayout.compileCommand(layout)
        keymapProcess.running = true
    }

    Process {
        id: devicesProcess
        command: ["hyprctl", "devices", "-j"]

        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const keyboards = JSON.parse(text).keyboards || []
                    root.mainKeyboard = keyboards.find(k => k.main) || keyboards[0] || null
                } catch (e) {
                    root.mainKeyboard = null
                }
                root.drawLayout()
            }
        }
    }

    Process {
        id: bySymProcess
        command: ["hyprctl", "getoption", "input:resolve_binds_by_sym", "-j"]

        stdout: StdioCollector {
            onStreamFinished: {
                let on = false
                try {
                    on = JSON.parse(text).bool === true
                } catch (e) {
                    on = false
                }
                if (on === root.bindsBySym) return
                root.bindsBySym = on
                root.drawLayout()
            }
        }
    }

    // A switch comes as one activelayout per keyboard: read once they're in.
    Timer {
        id: layoutTimer
        interval: 100
        onTriggered: root.readLayout()
    }

    Connections {
        target: Hyprland
        enabled: root.active

        function onRawEvent(event) {
            if (event.name === "activelayout" || event.name === "configreloaded") layoutTimer.restart()
        }
    }

    // Without xkbcli (libxkbcommon's), the keys stay as written above.
    Process {
        id: keymapProcess

        stdout: StdioCollector {
            onStreamFinished: {
                const syms = KeyboardLayout.parseKeymap(text)
                if (Object.keys(syms).length === 0) return
                if (JSON.stringify(syms) !== JSON.stringify(root.layoutSyms)) root.layoutSyms = syms
            }
        }
    }

    Process {
        id: keysymsProcess
        command: ["cat", "/usr/include/xkbcommon/xkbcommon-keysyms.h"]

        stdout: StdioCollector {
            onStreamFinished: root.keysymChars = KeyboardLayout.parseKeysymChars(text)
        }
    }

    // A rejected bind reports its reason on stdout, shown in place of the hint to
    // click a key.
    Process {
        id: applyProcess

        stdout: StdioCollector {
            onStreamFinished: {
                const output = text.trim()
                root.applyError = /error|fail|invalid|couldn't/i.test(output) ? output : ""
            }
        }

        onExited: {
            bindsProcess.running = false
            bindsProcess.running = true
            root.applyNext()
        }
    }

    FileView {
        id: storeFile
        path: Quickshell.env("HOME") + "/.config/quickshell/shortcuts.json"
        preload: false
    }

    FileView {
        id: luaFile
        path: Quickshell.env("HOME") + "/.config/hypr/shortcuts.lua"
        preload: false
    }

    // A bordered button, used for the panel's modifiers and actions, showing
    // `text` or a drawn `icon` ("pencil" or "trash"). Drawn rather than taken
    // from the icon theme, which doesn't have these under one name everywhere.
    component PanelButton: DashCard {
        id: button

        property string text: ""
        property string icon: ""
        property bool lit: false
        property bool enabled: true
        signal clicked()

        uiScale: root.uiScale
        implicitWidth: button.icon.length > 0 ? implicitHeight : Math.ceil(buttonLabel.implicitWidth) + Config.scaled(20, root.uiScale)
        implicitHeight: Config.scaled(32, root.uiScale)
        color: buttonMouse.containsMouse && button.enabled ? Theme.fgcolorhover : Config.fillcolor
        border.color: button.lit ? Theme.fgcolorlight : Theme.fgcolor
        opacity: button.enabled ? 1 : 0.5

        Text {
            id: buttonLabel
            anchors.centerIn: parent
            text: button.text
            color: button.border.color
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        Canvas {
            id: buttonIcon
            anchors.centerIn: parent
            visible: button.icon.length > 0
            width: Config.scaled(18, root.uiScale)
            height: width

            readonly property color stroke: button.border.color
            onStrokeChanged: requestPaint()
            onWidthChanged: requestPaint()

            // Drawn on a 16x16 grid.
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.scale(width / 16, height / 16)
                ctx.strokeStyle = buttonIcon.stroke
                ctx.lineWidth = 1.5
                ctx.beginPath()
                if (button.icon === "pencil") {
                    ctx.moveTo(2, 14)
                    ctx.lineTo(2.8, 10.2)
                    ctx.lineTo(10.5, 2.5)
                    ctx.lineTo(13.5, 5.5)
                    ctx.lineTo(5.8, 13.2)
                    ctx.closePath()
                    ctx.moveTo(8.8, 4.2)
                    ctx.lineTo(11.8, 7.2)
                } else if (button.icon === "trash") {
                    ctx.moveTo(2, 4)
                    ctx.lineTo(14, 4)
                    ctx.moveTo(6, 4)
                    ctx.lineTo(6, 1.8)
                    ctx.lineTo(10, 1.8)
                    ctx.lineTo(10, 4)
                    ctx.moveTo(3.5, 4)
                    ctx.lineTo(4.5, 14.5)
                    ctx.lineTo(11.5, 14.5)
                    ctx.lineTo(12.5, 4)
                    ctx.moveTo(6.5, 7)
                    ctx.lineTo(6.5, 12)
                    ctx.moveTo(9.5, 7)
                    ctx.lineTo(9.5, 12)
                }
                ctx.stroke()
            }
        }

        MouseArea {
            id: buttonMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: if (button.enabled) button.clicked()
        }
    }

    // A bordered single-line text field, used for the panel's inputs.
    component PanelInput: Rectangle {
        id: field

        property alias text: fieldInput.text
        property string placeholder: ""

        function focusInput() { fieldInput.forceActiveFocus() }

        height: Config.scaled(32, root.uiScale)
        color: Config.fillcolor
        border.width: Config.scaled(2, root.uiScale)
        border.color: fieldInput.activeFocus ? Theme.fgcolorlight : Theme.fgcolor

        TextInput {
            id: fieldInput
            anchors {
                fill: parent
                margins: Config.scaled(8, root.uiScale)
            }
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            selectByMouse: true
            clip: true
            activeFocusOnTab: true
            onAccepted: root.submitForm()

            Text {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: fieldInput.text.length === 0
                text: field.placeholder
                color: Theme.fgcolor
                opacity: 0.6
                font: fieldInput.font
            }
        }
    }

    // A locked key's hatching and dashed border, at Project Mortar's OFFLINE
    // sector proportions: lines 2.25 thick, 7 apart, dashes of 10 with gaps of 6.
    Component {
        id: lockedKeyShading

        Canvas {
            id: shading

            readonly property color ink: Theme.fgcolordark
            // Repainted as the highlight color fades (Settings > General > Shell).
            onInkChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                const scale = root.uiScale
                const inset = Config.scaled(2, scale) / 2
                ctx.reset()
                ctx.strokeStyle = shading.ink

                ctx.save()
                ctx.beginPath()
                ctx.rect(0, 0, width, height)
                ctx.clip()
                ctx.globalAlpha = 0.8
                ctx.lineWidth = 2.25 * scale
                ctx.beginPath()
                const step = 7 * scale * Math.SQRT2
                for (let x = -height; x < width; x += step) {
                    ctx.moveTo(x, height)
                    ctx.lineTo(x + height, 0)
                }
                ctx.stroke()
                ctx.restore()

                ctx.lineWidth = Config.scaled(2, scale)
                // Counted in line widths, so 10 and 6 at a 2px border.
                ctx.setLineDash([5, 3])
                ctx.strokeRect(inset, inset, width - inset * 2, height - inset * 2)
            }
        }
    }

    // A key on the keyboard, a part of the mouse or a button in the
    // more-buttons panel, placed and sized by whoever uses it: lit by what's
    // bound to it, and clicked to open its binds - the mouse's + opens the
    // more-buttons panel instead, lit by everything in it.
    component KeyCap: Rectangle {
        id: cap

        required property var modelData
        // Whether hovering shows the hint above it - the more-buttons panel's
        // have no room for one.
        property bool hints: true
        readonly property real labelWidth: capLabel.implicitWidth

        readonly property var syms: root.keyIds(cap.modelData)
        readonly property bool bound: cap.syms.some(s => !!root.boundKeys[s])
        readonly property bool described: cap.syms.some(s => !!root.describedKeys[s])
        readonly property bool selected: root.selectedKey === cap.modelData || (!!cap.modelData.more && root.pickingButton)
        readonly property bool locked: root.lockedKeySyms.indexOf(cap.modelData.sym) !== -1

        // Its own color, mid-drag included.
        readonly property string colorId: root.colorId(cap.modelData)
        readonly property bool coloring: cap.colorId !== "" && root.coloredIds.indexOf(cap.colorId) !== -1
        readonly property bool colored: DeviceLights.enabled && cap.colorId !== "" && DeviceLights.hasHue(cap.colorId)

        color: capMouse.containsMouse || cap.selected || cap.coloring ? Theme.fgcolorhover : Config.fillcolor
        border.width: cap.locked ? 0 : Config.scaled(2, root.uiScale)
        border.color: cap.coloring && colorPopup.dragHue >= 0 ? DeviceLights.hueColor(colorPopup.dragHue)
            : cap.colored ? DeviceLights.hueColor(DeviceLights.hues[cap.colorId])
            : DeviceLights.enabled && DeviceLights.isLighter(cap.colorId) ? Theme.fgcolorlight
            : cap.bound ? Theme.fgcolor : Theme.fgcolordark

        // On whole pixels: a Canvas blurs off them, where a Rectangle snaps.
        Loader {
            x: Math.round(cap.x) - cap.x
            y: Math.round(cap.y) - cap.y
            width: Math.round(cap.x + cap.width) - Math.round(cap.x)
            height: Math.round(cap.y + cap.height) - Math.round(cap.y)
            active: cap.locked
            sourceComponent: lockedKeyShading
        }

        // Keeps the label readable over the hatching.
        Rectangle {
            anchors.centerIn: parent
            visible: cap.locked
            width: capLabel.contentWidth + Config.scaled(8, root.uiScale)
            height: capLabel.contentHeight + Config.scaled(4, root.uiScale)
            color: "#000000"
        }

        Text {
            id: capLabel
            anchors {
                fill: parent
                margins: Config.scaled(cap.modelData.small ? 2 : 4, root.uiScale)
            }
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            // The mouse's small parts shrink their label to fit instead.
            fontSizeMode: cap.modelData.small ? Text.Fit : Text.FixedSize
            minimumPixelSize: Config.scaled(7, root.uiScale)
            text: cap.modelData.label
            color: cap.locked ? Theme.fgcolordark : cap.described ? Theme.fgcolorlight : Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
            font.bold: true
        }

        MouseArea {
            id: capMouse
            anchors.fill: parent
            enabled: !cap.locked
            hoverEnabled: true
            // In the more-buttons panel a right click is a button being picked.
            // Elsewhere it colors keys, with Logitech compatibility on.
            acceptedButtons: cap.hints && DeviceLights.enabled ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
            onPressed: (mouse) => {
                if (mouse.button === Qt.RightButton && cap.colorId !== "")
                    root.startSelecting(cap.modelData, capMouse.mapToItem(keyboard, mouse.x, mouse.y))
            }
            onPositionChanged: (mouse) => {
                if (root.selecting) root.selectTo(capMouse.mapToItem(keyboard, mouse.x, mouse.y))
            }
            onReleased: (mouse) => {
                if (mouse.button === Qt.RightButton) root.stopSelecting()
            }
            onCanceled: if (root.selecting) root.closeColor()
            onClicked: (mouse) => {
                if (mouse.button === Qt.RightButton || root.selecting) return
                if (cap.modelData.more) root.openPicker()
                else root.openKey(cap.modelData)
            }
            onContainsMouseChanged: {
                if (!cap.hints || root.coloredKey !== null) return
                if (containsMouse) root.hoveredKey = cap.modelData
                else if (root.hoveredKey === cap.modelData) root.hoveredKey = null
            }
        }
    }

    // ---------------- keyboard and mouse ----------------
    Item {
        id: keyboard

        anchors {
            fill: parent
            margins: root.keyboardMargin
        }

        readonly property real gap: root.keyGap
        // Keys are square.
        readonly property real unitWidth: root.keyUnit
        readonly property real unitHeight: root.keyUnit

        // The mouse's body, behind its buttons, in an unbound key's colour:
        // square shoulders, a round end. Open where the side buttons cover its
        // left edge, which would otherwise show through them.
        Canvas {
            id: mouseBody

            readonly property color ink: Theme.fgcolordark
            readonly property real line: Config.scaled(2, root.uiScale)
            readonly property real unit: keyboard.unitWidth

            x: Math.round(root.mouseLeft * keyboard.unitWidth)
            width: Math.round((root.mouseLeft + MouseLayout.bodyWidth) * keyboard.unitWidth - keyboard.gap) - x
            height: Math.round(MouseLayout.bodyHeight * keyboard.unitHeight - keyboard.gap)

            onInkChanged: requestPaint()
            onLineChanged: requestPaint()
            onUnitChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d")
                const half = mouseBody.line / 2
                const w = width - mouseBody.line
                const h = height - mouseBody.line
                const shoulder = Math.min(w / 2, MouseLayout.shoulder * mouseBody.unit)
                const end = w / 2
                const openFrom = MouseLayout.sideTop * mouseBody.unit - half
                const openTo = MouseLayout.sideBottom * mouseBody.unit - keyboard.gap - half
                ctx.reset()
                ctx.translate(half, half)
                ctx.strokeStyle = mouseBody.ink
                ctx.lineWidth = mouseBody.line
                ctx.beginPath()
                ctx.moveTo(0, openFrom)
                ctx.lineTo(0, shoulder)
                ctx.arc(shoulder, shoulder, shoulder, Math.PI, Math.PI * 1.5)
                ctx.lineTo(w - shoulder, 0)
                ctx.arc(w - shoulder, shoulder, shoulder, Math.PI * 1.5, Math.PI * 2)
                ctx.lineTo(w, h - end)
                ctx.arc(w / 2, h - end, end, 0, Math.PI)
                ctx.lineTo(0, openTo)
                ctx.stroke()
            }
        }

        Repeater {
            model: root.keys.concat(root.mouseButtons)

            delegate: KeyCap {
                x: modelData.x * keyboard.unitWidth
                y: modelData.y * keyboard.unitHeight
                width: modelData.w * keyboard.unitWidth - keyboard.gap
                height: modelData.h * keyboard.unitHeight - keyboard.gap
            }
        }

        // Which keyboard is drawn, under its keys.
        Row {
            id: sizeRow

            anchors {
                left: parent.left
                bottom: parent.bottom
            }
            height: root.sizeRowHeight
            spacing: Config.scaled(8, root.uiScale)

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Keyboard size:"
                color: Theme.fgcolor
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
                font.bold: true
            }

            DropdownBox {
                width: Config.scaled(120, root.uiScale)
                uiScale: root.uiScale
                options: KeyboardLayout.sizes.map(size => KeyboardLayout.sizeLabel(size))
                currentIndex: KeyboardLayout.sizes.indexOf(root.keyboardSize)
                onActivated: (index) => root.setKeyboardSize(KeyboardLayout.sizes[index])
            }

            // With a keyboard Solaar can light.
            CheckRow {
                anchors.verticalCenter: parent.verticalCenter
                visible: DeviceLights.hasKeyboard
                uiScale: root.uiScale
                text: "Light up while META is held"
                checked: DeviceLights.showShortcuts
                onToggled: DeviceLights.setShowShortcuts(!DeviceLights.showShortcuts)
            }
        }

        // In the empty corner above the numpad - or, on a keyboard without one,
        // beside the size, with room for two lines there too.
        Text {
            readonly property bool corner: root.keyboardSize === 100

            x: corner ? 18.5 * keyboard.unitWidth : sizeRow.width + Config.scaled(24, root.uiScale)
            y: corner ? 0 : sizeRow.y - root.sizeRowGap / 2
            width: root.boardUnitsWide * keyboard.unitWidth - keyboard.gap - x
            height: corner ? keyboard.unitHeight - keyboard.gap : sizeRow.height + root.sizeRowGap
            horizontalAlignment: corner ? Text.AlignHCenter : Text.AlignRight
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
            elide: Text.ElideRight
            text: root.applyError.length > 0 ? root.applyError
                : DeviceLights.enabled ? "Click a key to bind it, right click to color it (drag for several)"
                : "Click a key to bind it"
            color: root.applyError.length > 0 ? Config.fgcolorred : Theme.fgcolor
            font.family: Config.fontfamily
            font.pixelSize: Config.scaled(13, root.uiScale)
        }

        // Centered above the hovered key, kept inside the keyboard's width.
        DashCard {
            id: keyHint

            readonly property var key: root.hoveredKey
            readonly property real padding: Config.scaled(8, root.uiScale)

            visible: root.hoveredHintLines.length > 0 && root.selectedKey === null && !root.pickingButton
            uiScale: root.uiScale
            color: "#ee000000"
            width: hintText.width + keyHint.padding * 2
            height: hintText.implicitHeight + keyHint.padding * 2
            x: !key ? 0 : Math.max(0, Math.min(keyboard.width - width,
                key.x * keyboard.unitWidth + (key.w * keyboard.unitWidth - keyboard.gap - width) / 2))
            y: !key ? 0 : key.y * keyboard.unitHeight - height - keyboard.gap

            Text {
                id: hintText
                x: keyHint.padding
                y: keyHint.padding
                width: Math.min(implicitWidth, Config.scaled(420, root.uiScale))
                wrapMode: Text.Wrap
                text: root.hoveredHintLines.join("\n")
                color: Theme.fgcolor
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(13, root.uiScale)
            }
        }
    }

    Binding {
        target: DeviceLights
        property: "shortcutsShown"
        value: root.active
    }

    // ---------------- key color ----------------
    MouseArea {
        anchors.fill: parent
        visible: root.coloredKey !== null && !root.selecting
        acceptedButtons: Qt.AllButtons
        onPressed: root.closeColor()
    }

    // Centered on the key - the one it was let go on, of several - as far as the
    // page has room.
    KeyColorPopup {
        id: colorPopup

        readonly property var key: root.coloredKey
        readonly property real centerX: !key ? 0 : keyboard.x + key.x * keyboard.unitWidth + (key.w * keyboard.unitWidth - keyboard.gap) / 2
        readonly property real centerY: !key ? 0 : keyboard.y + key.y * keyboard.unitHeight + (key.h * keyboard.unitHeight - keyboard.gap) / 2

        visible: key !== null && !root.selecting
        uiScale: root.uiScale
        keyIds: root.coloredIds
        x: Math.round(Math.max(0, Math.min(root.width - width, centerX - width / 2)))
        y: Math.round(Math.max(0, Math.min(root.height - height, centerY - height / 2)))
        onClosed: root.closeColor()
    }

    // ---------------- key panel ----------------
    Rectangle {
        anchors.fill: parent
        visible: root.selectedKey !== null || root.pickingButton
        color: Qt.rgba(0, 0, 0, 0.55)

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeKey()
        }
    }

    DashCard {
        id: panel

        // Top-anchored: opening the form grows this downward, which would
        // otherwise slide the whole panel under the cursor.
        anchors {
            horizontalCenter: parent.horizontalCenter
            top: parent.top
            topMargin: root.keyboardMargin
        }

        visible: root.selectedKey !== null
        uiScale: root.uiScale
        color: "#ee000000"
        width: Config.scaled(560, root.uiScale)
        height: panelColumn.implicitHeight

        // Steps back one level, the same as Cancel.
        Keys.onEscapePressed: {
            if (root.formOpen) root.closeForm()
            else root.closeKey()
        }

        // Keeps a click on the panel's blank space from reaching the
        // dismissing backdrop behind it.
        MouseArea {
            anchors.fill: parent
        }

        Column {
            id: panelColumn

            width: parent.width
            padding: Config.scaled(16, root.uiScale)
            spacing: Config.scaled(12, root.uiScale)

            readonly property real innerWidth: width - padding * 2

            Text {
                text: !root.selectedKey ? ""
                    : root.selectedKey.mouse ? "Mouse: " + root.selectedKey.name
                    : "Key: " + root.selectedKey.label
                color: Theme.fgcolorlight
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(16, root.uiScale)
                font.bold: true
            }

            Repeater {
                model: root.selectedBinds

                delegate: Item {
                    id: bindRow

                    required property var modelData

                    width: panelColumn.innerWidth
                    height: rowButtons.height

                    // Lit while this bind is open in the form below.
                    Rectangle {
                        anchors {
                            fill: parent
                            margins: -Config.scaled(4, root.uiScale)
                        }
                        visible: root.isEditing(bindRow.modelData)
                        color: Theme.fgcolorhover
                    }

                    Text {
                        anchors {
                            left: parent.left
                            right: rowButtons.left
                            rightMargin: Config.scaled(10, root.uiScale)
                            verticalCenter: parent.verticalCenter
                        }
                        elide: Text.ElideRight
                        text: root.prettyCombo(bindRow.modelData.combo) + "  -  " + (bindRow.modelData.description || bindRow.modelData.label)
                        color: Theme.fgcolor
                        font.family: Config.fontfamily
                        font.pixelSize: Config.scaled(13, root.uiScale)
                    }

                    Row {
                        id: rowButtons
                        anchors.right: parent.right
                        spacing: Config.scaled(8, root.uiScale)

                        PanelButton {
                            icon: "pencil"
                            lit: root.isEditing(bindRow.modelData)
                            onClicked: root.editBind(bindRow.modelData)
                        }

                        PanelButton {
                            icon: "trash"
                            onClicked: root.removeBind(bindRow.modelData)
                        }
                    }
                }
            }

            // Same look as Project Mortar's add-ammo button.
            Rectangle {
                visible: !root.formOpen
                width: panelColumn.innerWidth
                height: Config.scaled(44, root.uiScale)
                color: addMouse.containsMouse ? addFill : "transparent"
                border.width: Config.scaled(2, root.uiScale)
                border.color: Theme.fgcolorlight

                readonly property color addFill: {
                    const c = Qt.color(Theme.fgcolorlight)
                    return Qt.rgba(c.r, c.g, c.b, 0.12)
                }

                Text {
                    anchors.centerIn: parent
                    text: "+"
                    color: Theme.fgcolorlight
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(24, root.uiScale)
                }

                MouseArea {
                    id: addMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: root.openForm()
                }
            }

            Column {
                visible: root.formOpen
                width: panelColumn.innerWidth
                spacing: panelColumn.spacing

                Rectangle {
                    visible: root.selectedBinds.length > 0
                    width: panelColumn.innerWidth
                    height: Config.scaled(2, root.uiScale)
                    color: Theme.fgcolor
                }

                Row {
                    spacing: Config.scaled(8, root.uiScale)

                    Repeater {
                        model: root.modifierNames

                        delegate: PanelButton {
                            required property string modelData

                            text: modelData
                            lit: root.formModifiers.indexOf(modelData) !== -1
                            onClicked: root.toggleModifier(modelData)
                        }
                    }
                }

                Text {
                    visible: root.formNeedsModifier
                    width: panelColumn.innerWidth
                    wrapMode: Text.Wrap
                    text: "Left click needs a modifier: on its own it would go off on every click, this screen's too."
                    color: Config.fgcolorred
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(13, root.uiScale)
                }

                Row {
                    spacing: Config.scaled(8, root.uiScale)

                    DropdownBox {
                        width: Config.scaled(280, root.uiScale)
                        uiScale: root.uiScale
                        options: root.actionLabels
                        currentIndex: root.formAction
                        onActivated: (index) => {
                            root.formAction = index
                            open = false
                            if (root.formActionEntry.global) root.refreshGlobals()
                            if (root.formActionEntry.command) commandInput.focusInput()
                            else panel.forceActiveFocus()
                        }
                    }

                    DropdownBox {
                        visible: !!root.formActionEntry.workspace
                        width: Config.scaled(80, root.uiScale)
                        uiScale: root.uiScale
                        options: root.workspaceLabels
                        currentIndex: root.formWorkspace
                        onActivated: (index) => {
                            root.formWorkspace = index
                            open = false
                        }
                    }
                }

                DropdownBox {
                    visible: !!root.formActionEntry.global
                    width: panelColumn.innerWidth
                    uiScale: root.uiScale
                    options: root.globalNames.length > 0
                        ? root.globalNames.map(name => root.globalLabel(name))
                        : ["Nothing registered - is the app running?"]
                    currentIndex: root.formGlobalIndex
                    onActivated: (index) => root.formGlobal = root.globalNames[index] || ""
                }

                PanelInput {
                    id: commandInput
                    visible: !!root.formActionEntry.command
                    width: panelColumn.innerWidth
                    placeholder: "Command to run"
                }

                PanelInput {
                    id: descriptionInput
                    width: panelColumn.innerWidth
                    placeholder: "Description"
                }

                ColumnLayout {
                    width: panelColumn.innerWidth
                    spacing: Config.scaled(4, root.uiScale)

                    CheckRow {
                        Layout.fillWidth: true
                        uiScale: root.uiScale
                        text: "Passthrough"
                        checked: root.formPassthroughOn
                        usable: root.formPassthroughUsable
                        onToggled: root.formPassthrough = !root.formPassthrough
                    }

                    SettingHint {
                        uiScale: root.uiScale
                        text: root.formActionEntry.button ? "Not for dragging or resizing: the app would see the button go down, but never come up."
                            : root.formUncopyable ? "Set in hyprland.lua in a way that can't be changed from here: add non_consuming = true to its options there."
                            : root.selectedIsButton ? "The app under the cursor gets the click too."
                            : root.selectedKey && root.selectedKey.mouse ? "The app under the cursor gets the scroll too."
                            : "The app you're in gets the key press too."
                    }
                }

                Item {
                    width: panelColumn.innerWidth
                    height: bindButton.height

                    Text {
                        anchors {
                            left: parent.left
                            right: buttonRow.left
                            rightMargin: Config.scaled(10, root.uiScale)
                            verticalCenter: parent.verticalCenter
                        }
                        elide: Text.ElideRight
                        text: root.prettyCombo(root.formCombo)
                        color: Theme.fgcolor
                        font.family: Config.fontfamily
                        font.pixelSize: Config.scaled(13, root.uiScale)
                    }

                    Row {
                        id: buttonRow
                        anchors.right: parent.right
                        spacing: Config.scaled(8, root.uiScale)

                        PanelButton {
                            text: "Cancel"
                            onClicked: root.closeForm()
                        }

                        PanelButton {
                            id: bindButton
                            // Saving onto a combo that's already taken swaps it out.
                            text: root.formConflict ? "Replace" : root.editingBind ? "Save" : "Bind"
                            lit: true
                            enabled: root.formValid
                            onClicked: root.submitForm()
                        }
                    }
                }
            }
        }
    }

    // ---------------- more mouse buttons ----------------
    // What the mouse's + opens: what the drawing has no room for, each
    // opening its binds like any key. Pressing a button in the box - or turning
    // the wheel, or an F13 - F24 key a mouse sends - finds it without knowing
    // its number; it can't find what the shell never gets, like a button
    // something else already takes.
    DashCard {
        id: morePanel

        anchors {
            horizontalCenter: parent.horizontalCenter
            top: parent.top
            topMargin: root.keyboardMargin
        }

        visible: root.pickingButton
        uiScale: root.uiScale
        color: "#ee000000"
        width: Config.scaled(560, root.uiScale)
        height: moreColumn.implicitHeight

        Keys.onEscapePressed: root.closeKey()
        Keys.onPressed: (event) => {
            const sym = MouseLayout.functionKeySym(event.key)
            if (sym.length === 0) return
            event.accepted = true
            root.pickSym(sym)
        }

        // Keeps a click on the panel's blank space from reaching the
        // dismissing backdrop behind it.
        MouseArea {
            anchors.fill: parent
        }

        Column {
            id: moreColumn

            width: parent.width
            padding: Config.scaled(16, root.uiScale)
            spacing: Config.scaled(12, root.uiScale)

            readonly property real innerWidth: width - padding * 2

            Text {
                text: "Mouse: more buttons"
                color: Theme.fgcolorlight
                font.family: Config.fontfamily
                font.pixelSize: Config.scaled(16, root.uiScale)
                font.bold: true
            }

            Rectangle {
                width: moreColumn.innerWidth
                height: Config.scaled(64, root.uiScale)
                color: captureMouse.containsMouse ? Theme.fgcolorhover : "transparent"
                border.width: Config.scaled(2, root.uiScale)
                border.color: Theme.fgcolorlight

                Text {
                    anchors {
                        fill: parent
                        margins: Config.scaled(8, root.uiScale)
                    }
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.Wrap
                    text: "Press the button here - or tilt the wheel"
                    color: Theme.fgcolorlight
                    font.family: Config.fontfamily
                    font.pixelSize: Config.scaled(13, root.uiScale)
                    font.bold: true
                }

                MouseArea {
                    id: captureMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.AllButtons
                    onPressed: (mouse) => root.pickSym(MouseLayout.pressedSym(mouse.button))
                    // With natural scrolling the delta is turned around;
                    // Hyprland names the wheel by which way it actually went.
                    onWheel: (wheel) => {
                        const turn = wheel.inverted ? -1 : 1
                        root.pickSym(MouseLayout.wheelSym(wheel.angleDelta.x * turn, wheel.angleDelta.y * turn))
                    }
                }
            }

            Repeater {
                model: MouseLayout.moreGroups

                delegate: Column {
                    id: moreGroup

                    required property int index
                    required property string modelData

                    width: moreColumn.innerWidth
                    spacing: Config.scaled(6, root.uiScale)

                    Text {
                        text: moreGroup.modelData
                        color: Theme.fgcolor
                        font.family: Config.fontfamily
                        font.pixelSize: Config.scaled(13, root.uiScale)
                    }

                    Flow {
                        width: moreGroup.width
                        spacing: Config.scaled(6, root.uiScale)

                        Repeater {
                            model: root.moreButtons.filter(b => b.group === moreGroup.index)

                            delegate: KeyCap {
                                hints: false
                                height: Config.scaled(36, root.uiScale)
                                width: Math.max(height, Math.ceil(labelWidth) + Config.scaled(16, root.uiScale))
                            }
                        }
                    }
                }
            }
        }
    }
}
