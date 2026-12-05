--#######################################################################################
--## PURPURA: THE LIVE HIGHLIGHT COLOR                                                  #
--#######################################################################################
--
-- What a color picked in Settings > General > Style needs from Hyprland. purpura.lua
-- runs this file at every start and reload, and purpura.sh runs it again on its own
-- (hyprctl eval, passing it true) once it's changed what it reads - so it only ever sets
-- things, the same way each time. Each part runs on its own, as purpura.lua's do.

local onItsOwn = ... == true
local HOME = os.getenv("HOME")
local STATE = (os.getenv("XDG_STATE_HOME") or (HOME .. "/.local/state")) .. "/purpura"

local function part(name, fn)
    local ok, err = pcall(fn)
    if not ok then
        pcall(hl.notification.create, {
            text = "purpura-live.lua, " .. name .. ": " .. tostring(err),
            duration = 15000,
            icon = "error",
        })
    end
end

local function exists(path)
    local file = io.open(path, "r")
    if file then file:close() end
    return file ~= nil
end

local function contents(path)
    local file = io.open(path, "r")
    if not file then return nil end
    local text = file:read("*a")
    file:close()
    return text
end

-- Hyprland's borders in the color picked, without hyprland.lua being rewritten (which
-- would reload everything and put the monitors back to its own layout): purpura.sh
-- --recolor-live works them out from hyprland.lua's and keeps them here until purpura.sh
-- --install next recolors hyprland.lua itself, and drops the file.
part("border colors", function()
    local colors = loadfile(STATE .. "/hypr-borders.lua")
    if not colors then return end
    local col = colors()
    if type(col) == "table" then hl.config({ general = { col = col } }) end
end)

-- A maximized window's border is purpura's Hyprland plugin's - dashed, in the border's own
-- colors (purpura.lua, A maximized window's border, dashed) - so hyprland.lua's
-- "fullscreenrule", from before, which gave one a color of its own, is turned off: its
-- color faded in and out around the dashes as a window went in and out of maximized.
-- Only once hyprland.lua's rule is there: after the config's loaded, or at once when this
-- file's run on its own. Without one, the rule named here matches nothing either way.
part("maximized border", function()
    local function off()
        hl.window_rule({ name = "fullscreenrule", enabled = false })
    end
    if onItsOwn then
        off()
    else
        hl.on("config.reloaded", function()
            part("maximized border", off)
        end)
    end
end)

-- Qt apps follow the color through the purpura platform theme
-- (~/.config/quickshell/helpers/theme/qt), which is qt6ct with its palette recolored
-- live - so it takes qt6ct's place, from where it's built. Only once it's been built
-- (purpura.sh does it), and only for the Qt it was built for: it's built on Qt's private
-- API, which changes with every version, so after a Qt update it's plain qt6ct until
-- it's rebuilt. For apps started from here on; one already open keeps the theme it
-- started with.
local function majorMinor(version)
    local major, minor = tostring(version or ""):match("(%d+)%.(%d+)")
    return major and (major .. "." .. minor) or nil
end

part("Qt theme", function()
    local plugins = HOME .. "/.config/quickshell/helpers/theme/qt/plugins"
    if not exists(plugins .. "/platformthemes/libpurpura.so") then return end

    -- The Qt it was built for (written beside it by the build), against the one
    -- installed (Arch's qt6-base: its qconfig.pri). Either unknown: trust the build.
    local builtFor = majorMinor(contents(plugins .. "/qt-version"))
    local installed = majorMinor((contents("/usr/lib/qt6/mkspecs/qconfig.pri") or ""):match("QT_VERSION%s*=%s*([%d%.]+)"))
    if builtFor and installed and builtFor ~= installed then
        pcall(hl.notification.create, {
            text = "Qt was updated, so Qt apps don't follow the highlight color until the purpura Qt theme is rebuilt: make -C ~/.config/quickshell/helpers theme-qt",
            duration = 15000,
            icon = "warning",
        })
        return
    end

    local path = os.getenv("QT_PLUGIN_PATH") or ""
    if not (":" .. path .. ":"):find(":" .. plugins .. ":", 1, true) then
        hl.env("QT_PLUGIN_PATH", path == "" and plugins or plugins .. ":" .. path)
    end
    -- What it builds on: qt6ct, unless hyprland.lua asks for another one.
    local asked = os.getenv("QT_QPA_PLATFORMTHEME")
    if asked and asked ~= "" and asked ~= "purpura" then
        hl.env("PURPURA_QPA_BASE", asked)
    end
    hl.env("QT_QPA_PLATFORMTHEME", "purpura")
end)
