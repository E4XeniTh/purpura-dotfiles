--#######################################################################################
--## PURPURA                                                                            #
--##                                                                                    #
--## The shell's side of Hyprland - what the shell needs from it, kept out of the       #
--## personal hyprland.lua so that one stays yours and this one stays current.          #
--#######################################################################################
--
-- Installed and updated with the dotfiles (~/.config/hypr/purpura.lua), along with
-- workspace.lua beside it, which this file runs: the workspaces and the bar's workspace
-- widget's side of things (see WORKSPACES AND THE WORKSPACE WIDGET below). hyprland.lua
-- runs this one with one line, at the start of its binds:
--
--     pcall(loadfile(os.getenv("HOME") .. "/.config/hypr/purpura.lua") or function() end, mainMod)
--
-- Before the binds, since Close Window works by replacing the action every close bind is
-- made from, a maximize bind is checked by No maximizing a window on its own here,
-- dropping a window on a workspace (workspace.lua) makes its binds along with every
-- "Drag window" bind made after it, and "Next unmanaged workspace" and "Send window to
-- empty workspace" are actions made there. (The mainMod handed over is only for the
-- default binds made there for a hyprland.lua without them - see A workspace of its own
-- in workspace.lua.) loadfile rather than require: Hyprland watches each file require
-- loads and reloads the whole config when one changes - an update of this file would put
-- the monitors back to hyprland.lua's MONITORS rule. And a missing or broken file leaves
-- hyprland.lua loading as if the line weren't there.
--
-- Each part below runs on its own: should one fail (a Hyprland update renaming
-- something it uses), a notification says which, and the rest still load.

local handedOver = ...
local mainMod = type(handedOver) == "string" and handedOver ~= "" and handedOver or "SUPER"

-- A notification of what failed, in which file (workspace.lua's too).
local function reporter(file)
    return function(name, err)
        pcall(hl.notification.create, {
            text = file .. ", " .. name .. ": " .. tostring(err),
            duration = 15000,
            icon = "error",
        })
    end
end
local report = reporter("purpura.lua")

local function part(name, fn)
    local ok, err = pcall(fn)
    if not ok then report(name, err) end
end

--#######################################################################################
--## WINDOWS UNDER THE MOUSE                                                            #
--#######################################################################################

-- Hyprland's objects (a workspace, a window, a monitor) are userdata, not tables -
-- both count.
local function isObject(v)
    local t = type(v)
    return t == "table" or t == "userdata"
end

local function pair(v, a, b)
    if type(v) ~= "table" then return 0, 0 end
    return v[a] or v[1] or 0, v[b] or v[2] or 0
end

local function contains(x, y, w, h, cursor)
    return cursor.x >= x and cursor.x < x + w and cursor.y >= y and cursor.y < y + h
end

-- xembedsniproxy's window, which holds X11 apps' tray icons and is never drawn (see
-- TRAY ICONS FROM X11 APPS): no window at all as far as this file and workspace.lua
-- go - not one under the mouse to close or pick up, nor one that keeps another
-- company on its workspace or the workspace from being empty.
local function unseen(window)
    return isObject(window) and window.class == "xembedsniproxy"
end

-- How many windows a workspace holds, an unseen one not counted.
local function windowCount(workspace)
    if not isObject(workspace) then return 0 end
    local n = workspace.windows or 0
    if n == 0 then return 0 end
    local ok, windows = pcall(hl.get_workspace_windows, tostring(workspace.id))
    if not ok or type(windows) ~= "table" then return n end
    for _, window in ipairs(windows) do
        if unseen(window) then n = n - 1 end
    end
    return math.max(n, 0)
end

-- Hyprland can't say which window is on top, so this goes by the order it draws them
-- in: a shown special workspace over the rest, pinned windows over the rest of theirs,
-- then - with a fullscreen or maximized window there - the floating windows it lets
-- over that window (any opened or focused since), then the window itself, then the
-- rest, floating over tiled; the most recently focused one among equals.
--
-- The fullscreen window has the "allowed over fullscreen" flag on too - Hyprland only
-- turns it off for the others on its workspace - so it doesn't count for that one. If
-- it did, a maximized window would win over a floating one drawn right on top of it,
-- and close instead.
local function windowUnderCursor(cursor)
    local best, bestRank, bestHistory
    for _, window in ipairs(hl.get_windows({ mapped = true })) do
        local workspace = window.workspace
        if window.visible ~= false and not window.hidden and not unseen(window) and workspace and workspace.visible then
            local x, y = pair(window.at, "x", "y")
            local w, h = pair(window.size, "x", "y")
            if contains(x, y, w, h, cursor) then
                local fullscreen = (window.fullscreen or 0) > 0
                local rank = 0
                if workspace.special then rank = rank + 16 end
                if window.pinned then rank = rank + 8 end
                if window.floating and window.allowed_over_fullscreen and not fullscreen then rank = rank + 4 end
                if fullscreen then rank = rank + 2 end
                if window.floating then rank = rank + 1 end
                local history = window.focus_history_id or math.huge
                if history < 0 then history = math.huge end
                if not best or rank > bestRank or (rank == bestRank and history < bestHistory) then
                    best, bestRank, bestHistory = window, rank, history
                end
            end
        end
    end
    return best
end

--#######################################################################################
--## CLOSE WINDOW                                                                       #
--#######################################################################################
-- Close Window closes whatever's under the mouse: the dropdown console if it's up and
-- the mouse is over it, a window drawn in the bar's workspace widget if the mouse is on
-- one there (workspace.lua says which - see widgetUnderCursor), otherwise the window
-- there, so a stray press can't close something the mouse isn't on. With nothing under
-- the mouse it does nothing - nor on the widget away from its windows. The
-- console isn't a window, so nothing else can reach it, and a program stuck in it can
-- leave no other way out. This wraps the action rather than one bind, so any key bound
-- to it counts, Settings > Shortcuts' included. kitty is stopped from here rather than
-- through the shell so that a stuck shell can't get in the way, with SIGKILL following
-- in case kitty is what's stuck. While the console slides in or out, kitty's surface
-- isn't always up, so the shell covers the console's area with an empty
-- "dropdownconsolesliding" surface, and a press there does nothing rather than close
-- the window underneath.
--
-- The pid check matters: it's -1 if Hyprland can't tell, and kill -9 -1 would stop
-- every process the user owns.

-- workspace.lua's, once it's loaded (it hands it over through closeOnWidget): with the
-- cursor on the workspace widget, true and the window drawn there under it, if any.
local widgetUnderCursor

part("Close Window", function()
    local closeWindow = hl.dsp.window.close
    hl.dsp.window.close = function(...)
        local close = closeWindow(...)
        -- A bind that names its own window keeps it.
        if select("#", ...) > 0 then return close end
        return function()
            local cursor = hl.get_cursor_pos()
            if not cursor then return end
            for _, layer in ipairs(hl.get_layers({ namespace = "dropdownconsole" })) do
                if layer.mapped and layer.pid > 0 and contains(layer.x, layer.y, layer.w, layer.h, cursor) then
                    hl.dispatch(hl.dsp.exec_cmd("kill " .. layer.pid .. "; sleep 1; kill -9 " .. layer.pid .. " 2>/dev/null"))
                    return
                end
            end
            for _, layer in ipairs(hl.get_layers({ namespace = "dropdownconsolesliding" })) do
                if layer.mapped and contains(layer.x, layer.y, layer.w, layer.h, cursor) then return end
            end
            if widgetUnderCursor then
                local ok, onWidget, drawn = pcall(widgetUnderCursor, cursor)
                if not ok then
                    report("Close Window", onWidget)
                elseif onWidget then
                    if drawn then hl.dispatch(closeWindow({ window = drawn })) end
                    return
                end
            end
            local window = windowUnderCursor(cursor)
            if window then hl.dispatch(closeWindow({ window = window })) end
        end
    end
end)

--#######################################################################################
--## WORKSPACES AND THE WORKSPACE WIDGET                                                #
--#######################################################################################
-- In workspace.lua, beside this file: a window dropped on a workspace in the bar's
-- workspace widget or grabbed from it, the book of every workspace, and the workspaces
-- of their own, with Next unmanaged workspace and Send window to empty workspace. Run
-- here, where it makes its binds and actions in time (see the top of this file) - with
-- loadfile, as this file is, so an update of it reloads nothing either - and handed what
-- the two share. Its parts run on their own, as these do; should the file be missing or
-- not load at all, a notification says so, and the rest of this file still loads.

part("workspace.lua", function()
    local info = debug and debug.getinfo and debug.getinfo(1, "S")
    local source = info and info.source or ""
    local dir = source:match("^@(.*/)[^/]*$") or ((os.getenv("HOME") or "") .. "/.config/hypr/")
    local chunk, err = loadfile(dir .. "workspace.lua")
    if not chunk then error(err, 0) end
    chunk({
        mainMod = mainMod,
        reporter = reporter,
        isObject = isObject,
        pair = pair,
        contains = contains,
        unseen = unseen,
        windowCount = windowCount,
        windowUnderCursor = windowUnderCursor,
        closeOnWidget = function(fn) widgetUnderCursor = fn end,
    })
end)

--#######################################################################################
--## NO MAXIMIZING A WINDOW ON ITS OWN                                                  #
--#######################################################################################
-- A window that's the only one on its workspace isn't let be maximized. A maximize bind
-- (one made with hl.dsp.window.fullscreen({ mode = "maximized" }), as
-- hyprland.lua.example's META + W and Settings > Shortcuts' Maximize are) does nothing
-- on one - fullscreen or not - though it still takes one that's maximized out of it. Maximized any other
-- way (the app itself asking, or a window rule, Settings > General > Windows'
-- "maximized" among them), it's taken back out a moment later; and one left on its
-- own while maximized, the others there closed or moved off, comes out of it too.
-- Fullscreen (the whole monitor) is left be, and so are special workspaces. A window
-- being picked up from the workspace widget is off its workspace for the moment (see
-- Grabbing), so nothing's looked at again till it's put down. An app that maximizes
-- itself again and again is let be after TRIES goes in TRIES_S seconds, rather than
-- fought.

part("no maximizing a window on its own", function()
    local NAME = "no maximizing a window on its own"
    local GRABBED = "purpura-grabbed" -- dropping a window on a workspace's: one picked up
    local RETRY_MS = 250
    local TRIES, TRIES_S = 3, 2

    local function alone(window)
        local workspace = isObject(window) and window.workspace
        return isObject(workspace) and not workspace.special and windowCount(workspace) == 1
    end

    -- The binds (see above): each maximize action as it's made, with what it was made
    -- with, so hl.bind can tell one.
    local maximizes = setmetatable({}, { __mode = "k" })
    local makeFullscreen = hl.dsp.window.fullscreen
    hl.dsp.window.fullscreen = function(opts, ...)
        local action = makeFullscreen(opts, ...)
        if action ~= nil and type(opts) == "table" and opts.mode == "maximized" and opts.action ~= "unset" then
            maximizes[action] = opts
        end
        return action
    end
    local bind = hl.bind
    hl.bind = function(keys, action, ...)
        local opts = action ~= nil and maximizes[action]
        if opts then
            local maximize = action
            action = function()
                local ok, err = pcall(function()
                    local window = type(opts.window) == "string" and hl.get_window(opts.window) or hl.get_active_window()
                    -- Fullscreen too: it'd go from that to maximized, alone.
                    if isObject(window) and (window.fullscreen or 0) ~= 1 and alone(window) then return end
                    hl.dispatch(maximize)
                end)
                if not ok then report(NAME, err) end
            end
        end
        return bind(keys, action, ...)
    end

    -- Every other way: looked at a moment after anything that could have changed it.
    local scheduled = false
    local tries = {} -- by address: { n, since } - how often it's been taken out lately

    local function grabbing(windows)
        for _, window in ipairs(windows) do
            for _, name in ipairs(window.tags or {}) do
                if name == GRABBED then return true end
            end
        end
        return false
    end

    local look
    local function soon(ms)
        if scheduled then return end
        scheduled = true
        hl.timer(function()
            scheduled = false
            local ok, err = pcall(look)
            if not ok then report(NAME, err) end
        end, { timeout = ms or 1, type = "oneshot" })
    end

    look = function()
        local windows = hl.get_windows({ mapped = true })
        if grabbing(windows) then return soon(RETRY_MS) end
        local now = os.time()
        for _, window in ipairs(windows) do
            if window.fullscreen == 1 and window.address and alone(window) then
                local t = tries[window.address]
                if not t or now - t.since > TRIES_S then t = { n = 0, since = now } end
                if t.n < TRIES then
                    t.n = t.n + 1
                    tries[window.address] = t
                    hl.dispatch(hl.dsp.window.fullscreen({
                        mode = "maximized", action = "unset", window = "address:" .. window.address,
                    }))
                end
            end
        end
    end

    for _, event in ipairs({ "window.open", "window.fullscreen", "window.move_to_workspace" }) do
        hl.on(event, function() soon() end)
    end
    hl.on("window.close", function(window)
        if isObject(window) and window.address then tries[window.address] = nil end
        soon()
    end)
end)

--#######################################################################################
--## HOW APPS OPEN                                                                      #
--#######################################################################################
-- Settings > General > Windows: for each app picked there, how its windows look as
-- they open - tiled, floating (at a size, centered), maximized or fullscreen; how
-- see-through; with which animation. The shell keeps them in
-- ~/.config/quickshell/windowrules.json and writes them out as hypr/windowrules.lua -
--     return { { app = "kitty", layout = "float", width = 1500, height = 760 }, ... }
-- - read here once the config has loaded (loadfile, not require: see the top of this
-- file). A change there is handed over at once, through hyprctl eval, as
-- purpura.windowRules({ ... }).
--
-- Each app gets a rule of its own, on its windows' initial class. Hyprland adds a
-- named rule's effects to those it has rather than replacing them, so each change
-- makes its rules afresh, under new names, and turns the last ones off. kitty's
-- floating window comes pre-included there: until the shell's rules take over, it's
-- hyprland.lua's own "kittyrule", turned off once they do - kitty's among them. With
-- no windowrules.lua yet, nothing here changes anything.

part("how apps open", function()
    local FILE = os.getenv("HOME") .. "/.config/hypr/windowrules.lua"
    local LAYOUTS = { tile = true, float = true, maximize = true, fullscreen = true }
    -- Pop in from further than hyprland.lua.example's own default does (87%), so
    -- it's something else.
    local ANIMATIONS = { popin = "popin 60%", slide = "slide", gnomed = "gnomed" }
    local made, generation = {}, 0

    -- The class as Hyprland matches it: the whole of it, as it is.
    local function wholly(app)
        return "^(" .. (app:gsub("[%^%$%(%)%.%[%]%*%+%?{}|\\]", "\\%0")) .. ")$"
    end

    local function effectsOf(entry)
        local rule = {}
        if LAYOUTS[entry.layout] then rule[entry.layout] = true end
        if entry.layout == "float" then
            local w, h = tonumber(entry.width), tonumber(entry.height)
            if w and h and w >= 100 and h >= 100 and w <= 16384 and h <= 16384 then
                rule.size = string.format("%d %d", math.floor(w), math.floor(h))
                rule.persistent_size = false
            end
            if entry.center == true then rule.center = true end
        end
        local opacity = tonumber(entry.opacity)
        if opacity and opacity >= 0.1 and opacity < 1 then rule.opacity = string.format("%.2f", opacity) end
        if entry.animation == "none" then
            rule.no_anim = true
        elseif ANIMATIONS[entry.animation] then
            rule.animation = ANIMATIONS[entry.animation]
        end
        return rule
    end

    local function apply(list)
        if type(list) ~= "table" then error("not a list of apps", 0) end
        generation = generation + 1
        local old = made
        made = {}
        for i, entry in ipairs(list) do
            if type(entry) == "table" and type(entry.app) == "string" and #entry.app <= 128
                and entry.app:match("^[%w%._%+%- ]+$") then
                local rule = effectsOf(entry)
                if next(rule) ~= nil then
                    rule.name = "purpura-app-" .. generation .. "-" .. i
                    rule.match = { initial_class = wholly(entry.app) }
                    local ok, result = pcall(hl.window_rule, rule)
                    if ok and result ~= nil then made[#made + 1] = result end
                end
            end
        end
        for _, rule in ipairs(old) do pcall(function() rule:set_enabled(false) end) end
        -- hyprland.lua's own rule for kitty, from before kitty's was the shell's.
        pcall(hl.window_rule, { name = "kittyrule", enabled = false })
    end

    purpura = purpura or {}
    function purpura.windowRules(list)
        apply(list)
    end

    hl.on("config.reloaded", function()
        local present = io.open(FILE, "r")
        if not present then return end
        present:close()
        local chunk, err = loadfile(FILE)
        if not chunk then return report("how apps open", err) end
        local ok, list = pcall(chunk)
        if ok then ok, err = pcall(apply, list) else err = list end
        if not ok then report("how apps open", err) end
    end)
end)

--#######################################################################################
--## THE WALLPAPER CAROUSEL                                                             #
--#######################################################################################
-- "Wallpaper carousel" (META + code:52 - the key right of the ISO key, Y on QWERTZ and Z
-- on QWERTY: bound by keycode, so it's next to X on any layout): held, the shell's carousel of wallpapers comes up on
-- the monitor under the cursor (components/panels/WallpaperCarousel.qml); let go, it
-- goes. It's hl.dsp.wallpaper.carousel(), so Settings > Shortcuts can put it on another
-- combo. Pressing it posts "purpura-carousel,open,<monitor>" on Hyprland's event socket
-- and switches to a submap of its own, where no other bind is - so the arrows go to
-- the carousel, which takes the keyboard, rather than to a bind of META + Up, say.
-- Letting go of the combo's key, or of every key of one of the modifiers it was pressed
-- with, posts "purpura-carousel,close" and leaves the submap.
--
-- Which keys are down comes from input.keyboard.key, as for the workspace widget (see
-- workspace.lua, Holding the modifier): every press and release, before any bind sees
-- it, so the release is never lost to one. The combo's key is whichever was pressed
-- last before the bind ran, so it's the right one wherever it's bound, and on any
-- keyboard layout. Escape leaves too, should a release ever go astray (the session
-- switched away, say), and so does any key let go once it's been up two minutes.
--
-- hyprland.lua.example binds it; a hyprland.lua from before doesn't, so it's bound here
-- once the config has loaded - on META + code:52, unless hyprland.lua or shortcuts.lua
-- bound that combo to something (or unbound it), or META + Y, where it was before, or
-- bound the carousel somewhere else. An older hyprland.lua's own META + Y bind of it
-- purpura.sh moves to code:52.

part("wallpaper carousel", function()
    local SUBMAP = "purpura-carousel"
    local HOLD_S = 120
    -- Each modifier's two keys, by keycode (xkb's, the evdev code + 8): left and right.
    local SIDES = { META = { 133, 134 }, ALT = { 64, 108 }, CTRL = { 37, 105 }, SHIFT = { 50, 62 } }
    local modOf = {}
    for name, codes in pairs(SIDES) do
        for _, code in ipairs(codes) do modOf[code] = name end
    end

    local down = {}     -- by keycode: held now
    local lastKey       -- the last key pressed that isn't a modifier
    local open = false
    local heldKey, heldMods, openedAt

    local function post(data)
        hl.dispatch(hl.dsp.event("purpura-carousel," .. data))
    end

    local close
    local hasSubmap = false
    if type(hl.define_submap) == "function" and type(hl.dsp.submap) == "function" then
        local ok, err = pcall(hl.define_submap, SUBMAP, function()
            hl.bind("escape", function() close() end, { ignore_mods = true })
        end)
        hasSubmap = ok
        if not ok then report("wallpaper carousel", err) end
    end

    close = function()
        if not open then return end
        open = false
        if hasSubmap then pcall(hl.dispatch, hl.dsp.submap("reset")) end
        post("close")
    end

    local function anyDown(name)
        for _, code in ipairs(SIDES[name]) do
            if down[code] then return true end
        end
        return false
    end

    local function openHere()
        heldKey = lastKey
        heldMods = {}
        for name in pairs(SIDES) do
            if anyDown(name) then heldMods[name] = true end
        end
        open, openedAt = true, os.time()
        if hasSubmap then pcall(hl.dispatch, hl.dsp.submap(SUBMAP)) end
        local monitor = hl.get_monitor_at_cursor()
        post("open," .. (isObject(monitor) and monitor.name or ""))
    end

    hl.on("input.keyboard.key", function(code, _, state)
        local ok, err = pcall(function()
            local isDown = state ~= 0 -- 0 is a release
            down[code] = isDown or nil
            if isDown then
                if not modOf[code] then lastKey = code end
                return
            end
            if not open then return end
            local mod = modOf[code]
            if code == heldKey or (mod and heldMods[mod] and not anyDown(mod))
                    or os.time() - openedAt > HOLD_S then
                close()
            end
        end)
        if not ok then report("wallpaper carousel", err) end
    end)

    if type(hl.dsp.wallpaper) ~= "table" then hl.dsp.wallpaper = {} end
    local made = setmetatable({}, { __mode = "k" }) -- every action carousel() has made
    hl.dsp.wallpaper.carousel = function()
        local action = function()
            -- Held, a key repeats: it's open already.
            if open then return end
            local ok, err = pcall(openHere)
            if not ok then report("wallpaper carousel", err) end
        end
        made[action] = true
        return action
    end

    -- The default bind, for a config with none (see above).
    local MODIFIERS = {
        SUPER = "SUPER", WIN = "SUPER", LOGO = "SUPER", MOD4 = "SUPER", META = "SUPER",
        CTRL = "CTRL", CONTROL = "CTRL", ALT = "ALT", MOD1 = "ALT", SHIFT = "SHIFT",
    }
    local function comboOf(keys)
        local mods, key = {}, ""
        for token in keys:gmatch("[^+]+") do
            local name = token:gsub("%s", ""):upper()
            if MODIFIERS[name] then mods[#mods + 1] = MODIFIERS[name] elseif name ~= "" then key = name end
        end
        table.sort(mods)
        return table.concat(mods, "+") .. "+" .. key
    end
    local DEFAULT_KEYS = mainMod .. " + code:52"
    local defaultCombos = { [comboOf(DEFAULT_KEYS)] = true, [comboOf(mainMod .. " + Y")] = true }
    local used, bound = false, false

    local bind = hl.bind
    hl.bind = function(keys, action, ...)
        if action ~= nil and made[action] then bound = true end
        if type(keys) == "string" and defaultCombos[comboOf(keys)] then used = true end
        return bind(keys, action, ...)
    end
    local unbind = hl.unbind
    if unbind then
        hl.unbind = function(keys, ...)
            if type(keys) == "string" and defaultCombos[comboOf(keys)] then used = true end
            return unbind(keys, ...)
        end
    end

    hl.on("config.reloaded", function()
        if used or bound then return end
        local ok, err = pcall(bind, DEFAULT_KEYS, hl.dsp.wallpaper.carousel(), { description = "Wallpaper carousel" })
        if not ok then report("wallpaper carousel", err) end
    end)
end)

--#######################################################################################
--## META, HELD                                                                         #
--#######################################################################################
-- Posts "purpura-meta,down" as META goes down and "purpura-meta,up" once neither of its
-- two keys is, on Hyprland's event socket: the shell lights the keys that have a shortcut
-- on a Logitech keyboard meanwhile, and a mouse or headset in a lighter shade
-- (components/common/DeviceLights.qml). From input.keyboard.key, like the carousel's.

part("META, held", function()
    local META = { [133] = true, [134] = true } -- by keycode: left and right
    local down = {}

    hl.on("input.keyboard.key", function(code, _, state)
        if not META[code] then return end
        local ok, err = pcall(function()
            local before = next(down) ~= nil
            down[code] = state ~= 0 or nil -- 0 is a release
            local now = next(down) ~= nil
            if now ~= before then
                hl.dispatch(hl.dsp.event("purpura-meta," .. (now and "down" or "up")))
            end
        end)
        if not ok then report("META, held", err) end
    end)
end)

--#######################################################################################
--## THE SHELL'S LAYERS                                                                 #
--#######################################################################################
-- The lock screen is a real session lock rather than a layer, so no rule here: its
-- blur is misc.session_lock_xray + session_lock_blur, which the shell turns on itself
-- (components/lock/LockScreen.qml).

part("layer rules", function()
    -- Blur behind the power menu and the Settings screen.
    hl.layer_rule({
        match = { namespace = "powermenu" },
        blur = true,
    })

    hl.layer_rule({
        match = { namespace = "settingsscreen" },
        blur = true,
    })

    -- The dropdown console's terminal: no fades, as it comes and goes with the panel
    -- around it (see components/panels/DropdownConsole.qml).
    hl.layer_rule({
        match   = { namespace = "dropdownconsole" },
        no_anim = true,
    })

    -- The wallpaper carousel fades and shrinks the wallpaper itself (see
    -- components/panels/WallpaperCarousel.qml): no fade of Hyprland's over that.
    hl.layer_rule({
        match   = { namespace = "purpura-carousel" },
        no_anim = true,
    })

    -- Nor of its stand-in for the wallpaper just picked, there at once under the
    -- windows as it closes, and gone without a trace once the wallpaper's the same.
    hl.layer_rule({
        match   = { namespace = "purpura-carousel-standin" },
        no_anim = true,
    })
end)

--#######################################################################################
--## TRAY ICONS FROM X11 APPS                                                           #
--#######################################################################################
-- Wine and Proton apps (Bottles', Steam's) and other X11 ones put their tray icons in
-- the old XEmbed tray, and xembedsniproxy (hyprland.lua starts it) hands each to the
-- bar's tray as an ordinary item. It holds the icons in a window of its own, which it
-- moves under the mouse to pass a click on (a right click too - see
-- components/bar/Tray.qml). KWin keeps that window out of sight; Hyprland draws it, a
-- black box on whichever workspace was on view when the app started. So: none of it
-- drawn, never focused, and floating so it takes no room from tiled windows - but left
-- wherever xembedsniproxy puts it, or the clicks miss the icon. Nor is it counted as a
-- window, here (unseen() above) or in the shell (components/common/HyprlandWindows.js):
-- its workspace still looks empty in the workspace widget, and is empty to Next
-- unmanaged workspace and the rest.

part("xembedsniproxy's window", function()
    hl.window_rule({
        name  = "xembedsniproxy-hidden",
        match = { class = "^(xembedsniproxy)$" },
        float            = true,
        opacity          = "0",
        border_size      = 0,
        no_blur          = true,
        no_shadow        = true,
        no_anim          = true,
        no_focus         = true,
        no_initial_focus = true,
    })
end)

--#######################################################################################
--## A MAXIMIZED WINDOW'S BORDER, DASHED                                                #
--#######################################################################################
-- A maximized window's border is dashed: the highlight color (hyprland.lua's active
-- border, as the shell keeps it), with a very dark shade of it between the dashes. Hyprland
-- can't dash a border, so purpura's Hyprland plugin draws it
-- (~/.config/quickshell/helpers/hypr) - loaded here at every start and reload, as
-- Hyprland unloads a plugin the config stops loading. A plugin's tied to the very Hyprland
-- it was built for, so only into the version it was built for (hyprland-version beside
-- it, the build's) - or one already in, kept: after a Hyprland update rebuilds it, the
-- Hyprland still running keeps the one it has till the next login. A rebuild of the
-- plugin itself is likewise only loaded at the next login. Without it (not built yet, or
-- not for this Hyprland), a maximized window's border is solid, as any other's.

part("dashed maximized border", function()
    local dir = os.getenv("HOME") .. "/.config/quickshell/helpers/hypr"
    local plugin = dir .. "/purpura.so"
    local present = io.open(plugin, "r")
    if not present then return end
    present:close()
    if not (hl.plugin and hl.plugin.load) then return end

    local loaded = false
    if hl.get_loaded_plugins then
        for _, p in ipairs(hl.get_loaded_plugins()) do
            if p.name == "purpura" then loaded = true end
        end
    end
    local stamp = io.open(dir .. "/hyprland-version", "r")
    local built = stamp and stamp:read("*l")
    if stamp then stamp:close() end
    local running = hl.version and hl.version()
    if not loaded and built and running and built ~= running then
        pcall(hl.notification.create, {
            text = "Maximized windows keep a solid border: purpura's Hyprland plugin was built for Hyprland "
                .. built .. ", and this is " .. running .. ". After a Hyprland update, log out and back in; "
                .. "otherwise rebuild it: make -C ~/.config/quickshell/helpers hypr-plugin, then hyprctl reload",
            duration = 15000,
            icon = "warning",
        })
        return
    end
    hl.plugin.load(plugin)
end)

--#######################################################################################
--## THE LIVE HIGHLIGHT COLOR                                                           #
--#######################################################################################
-- Hyprland's borders and the Qt apps' theme following a color picked in Settings >
-- General > Style - in purpura-live.lua beside this file, which purpura.sh also runs on
-- its own (hyprctl eval) once it's changed either, so it's kept apart from what can only
-- run once, like the binds above. Loaded the way this file is, for the same reason.
part("live highlight color", function()
    local path = os.getenv("HOME") .. "/.config/hypr/purpura-live.lua"
    local file = io.open(path, "r")
    if not file then return end
    file:close()
    assert(loadfile(path))()
end)
