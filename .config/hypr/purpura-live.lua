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

-- The border hyprland.lua's "fullscreenrule" gives a maximized window, in the color
-- picked: lighter and less saturated - 35% of the way to white in OKLab, at half the
-- colorfulness (less, if sRGB has no such color) - worked out step for step as the shell
-- does (Theme.softer() in ~/.config/quickshell/components/common/Theme.qml, which hands
-- it over itself as a color's picked). The color's the shell's (themesettings.json), or
-- the one installed. Hyprland adds it to the rule's colors rather than replacing them,
-- and the last one counts - so only once hyprland.lua's rule is there: after the config's
-- loaded, or at once when this file's run on its own. Without a "fullscreenrule"
-- in hyprland.lua, the rule named here has nothing to match, and does nothing.
local function softer(hex)
    local function toLinear(v)
        if v <= 0.04045 then return v / 12.92 end
        return ((v + 0.055) / 1.055) ^ 2.4
    end
    local function toSrgb(v)
        local c = v <= 0.0031308 and v * 12.92 or 1.055 * v ^ (1 / 2.4) - 0.055
        return math.max(0, math.min(1, c))
    end
    local function cbrt(v)
        return v < 0 and -((-v) ^ (1 / 3)) or v ^ (1 / 3)
    end
    local r = toLinear(tonumber(hex:sub(1, 2), 16) / 255)
    local g = toLinear(tonumber(hex:sub(3, 4), 16) / 255)
    local b = toLinear(tonumber(hex:sub(5, 6), 16) / 255)
    local l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    local m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    local s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    local L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    local A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    local B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    L = L + (1 - L) * 0.35

    local function linear(a, bb)
        local l3 = (L + 0.3963377774 * a + 0.2158037573 * bb) ^ 3
        local m3 = (L - 0.1055613458 * a - 0.0638541728 * bb) ^ 3
        local s3 = (L - 0.0894841775 * a - 1.2914855480 * bb) ^ 3
        return 4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
            -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
            -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3
    end
    local function inGamut(v)
        return v >= -0.0001 and v <= 1.0001
    end

    local lr, lg, lb
    local k = 0.5
    while k > 0.01 do
        lr, lg, lb = linear(A * k, B * k)
        if inGamut(lr) and inGamut(lg) and inGamut(lb) then break end
        lr = nil
        k = k * 0.95
    end
    if not lr then lr, lg, lb = linear(0, 0) end
    local function byte(v)
        return math.floor(toSrgb(v) * 255 + 0.5)
    end
    return string.format("%02X%02X%02X", byte(lr), byte(lg), byte(lb))
end

part("maximized border", function()
    local function picked()
        local settings = contents(HOME .. "/.config/quickshell/themesettings.json") or ""
        local hex = settings:match('"primary"%s*:%s*"#?(%x%x%x%x%x%x)"')
        if not hex then hex = (contents(STATE .. "/highlight") or ""):match("#?(%x%x%x%x%x%x)") end
        return hex
    end
    local function apply()
        local hex = picked()
        if hex then hl.window_rule({ name = "fullscreenrule", border_color = "rgb(" .. softer(hex) .. ")" }) end
    end
    if onItsOwn then
        apply()
    else
        hl.on("config.reloaded", function()
            part("maximized border", apply)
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
