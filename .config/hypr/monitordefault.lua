--#######################################################################################
--## MONITORS                                                                           #
--##                                                                                    #
--## https://wiki.hypr.land/Configuring/Monitors/                                       #
--#######################################################################################
--
-- hyprland.lua's monitors, in a file of their own. hyprland.lua loads it with one line,
-- in its MONITORS section:
--
--     pcall(dofile, os.getenv("HOME") .. "/.config/hypr/monitordefault.lua")
--
-- Installed and updated with the dotfiles. It sets two things:
--  - every monitor Hyprland finds: its preferred mode, placed automatically, at scale 1;
--  - on top of that, the layout Settings > Display's Set Default saved
--    (~/.config/quickshell/monitors.json): each monitor there just as it was saved - on
--    or off, its mode, position, scale and rotation. Your layout's in that file, never
--    in this one, so an update never touches it.
--
-- With the saved layout in the config itself, Hyprland starts with it, and a reload
-- (`hyprctl reload`, which the updater runs once purpura's updated, or a change to
-- hyprland.lua) leaves the monitors where they are: each one's rule is what it was before
-- the reload, so Hyprland has nothing to change. With only the first of the two in the
-- config, as it used to be, a reload put every monitor back to it - mode, position and
-- scale - until the next login replayed the saved layout (scripts/apply-monitors.sh,
-- which still runs at login, for the workspaces pinned to each monitor). A layout only
-- Applied in Settings > Display, never Set Default, goes back to the saved one on a
-- reload, as it does at the next login.
--
-- dofile rather than require: Hyprland reloads its whole config whenever a file it
-- require'd changes. monitors.json is read, not loaded, so Set Default reloads nothing
-- either.
--
-- Rules of your own go in hyprland.lua, after the line that loads this file: for the
-- same output, the later rule wins.

-- What went wrong, as a notification - the rest still loads.
local function report(err)
    pcall(hl.notification.create, {
        text = "monitordefault.lua: " .. tostring(err),
        duration = 15000,
        icon = "error",
    })
end

-- Every monitor, but for what the saved layout says.
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

local SAVED = (os.getenv("HOME") or "") .. "/.config/quickshell/monitors.json"

-- Just enough JSON for what Settings > Display writes (JSON.stringify's).
local function decodeJson(text)
    local pos = 1
    local value

    local function fail(what)
        error(what .. " at character " .. pos, 0)
    end

    local function skipSpace()
        pos = text:find("[^ \t\r\n]", pos) or #text + 1
    end

    local ESCAPES = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

    local function str()
        local out = {}
        pos = pos + 1
        while true do
            local s, e, plain, stop = text:find('^([^"\\]*)(["\\])', pos)
            if not s then fail("a string that never ends") end
            out[#out + 1] = plain
            pos = e + 1
            if stop == '"' then return table.concat(out) end
            local esc = text:sub(pos, pos)
            if esc == "u" then
                -- JSON.stringify only escapes control characters this way.
                local code = tonumber(text:match("^%x%x%x%x", pos + 1) or "", 16)
                if not code then fail("a broken \\u escape") end
                out[#out + 1] = code < 128 and string.char(code) or "?"
                pos = pos + 5
            elseif ESCAPES[esc] then
                out[#out + 1] = ESCAPES[esc]
                pos = pos + 1
            else
                fail("a broken escape")
            end
        end
    end

    local function list(close, item)
        pos = pos + 1
        skipSpace()
        if text:sub(pos, pos) == close then
            pos = pos + 1
            return
        end
        while true do
            item()
            skipSpace()
            local c = text:sub(pos, pos)
            pos = pos + 1
            if c == close then return end
            if c ~= "," then fail("a missing comma") end
        end
    end

    function value()
        skipSpace()
        local c = text:sub(pos, pos)
        if c == "{" then
            local object = {}
            list("}", function()
                skipSpace()
                if text:sub(pos, pos) ~= '"' then fail("a missing name") end
                local key = str()
                skipSpace()
                if text:sub(pos, pos) ~= ":" then fail("a missing colon") end
                pos = pos + 1
                object[key] = value()
            end)
            return object
        elseif c == "[" then
            local array = {}
            list("]", function() array[#array + 1] = value() end)
            return array
        elseif c == '"' then
            return str()
        end
        if text:find("^true", pos) then
            pos = pos + 4
            return true
        elseif text:find("^false", pos) then
            pos = pos + 5
            return false
        elseif text:find("^null", pos) then
            pos = pos + 4
            return nil
        end
        local number = text:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
        if not number or not tonumber(number) then fail("something that isn't JSON") end
        pos = pos + #number
        return tonumber(number)
    end

    local result = value()
    skipSpace()
    if pos <= #text then fail("more after the end") end
    return result
end

-- The saved layout: each monitor's line, the very hl.monitor({ ... }) call Set Default
-- wrote for it (and apply-monitors.sh hands Hyprland at login) - run with nothing but
-- hl.monitor in reach. "__"-named entries aren't monitors (__primary: which one's the
-- primary). In name order, so the rules come out the same every time.
local ok, err = pcall(function()
    local file = io.open(SAVED, "r")
    if not file then return end
    local text = file:read("a") or ""
    file:close()
    if not text:find("%S") then return end

    local saved = decodeJson(text)
    if type(saved) ~= "table" then error("monitors.json isn't a JSON object", 0) end

    local names = {}
    for name, entry in pairs(saved) do
        if type(name) == "string" and name:sub(1, 2) ~= "__" and type(entry) == "table"
            and type(entry.line) == "string" then
            names[#names + 1] = name
        end
    end
    table.sort(names)

    local sandbox = { hl = { monitor = hl.monitor } }
    for _, name in ipairs(names) do
        local line = saved[name].line
        local rule = line:match("^%s*hl%.monitor%b()%s*$") and load(line, "=monitors.json", "t", sandbox)
        if rule then
            local ran, why = pcall(rule)
            if not ran then report(name .. ": " .. tostring(why)) end
        else
            report(name .. ": its saved line isn't an hl.monitor() rule")
        end
    end
end)
if not ok then report("monitors.json: " .. tostring(err)) end
