// purpura's Hyprland plugin: a maximized window's border, dashed - the highlight color
// (hyprland.lua's active border, which the shell keeps in the color picked, fading
// along), with a very dark shade of it between the dashes.
//
// Hyprland only draws a border solid or as a gradient, so this steps in where it draws
// one: for a maximized window (its internal fullscreen mode 1, as hyprland.lua's
// "fullscreenrule" matches it), the border's drawn twice instead of once - in the color
// where the dashes go, in the dark shade between them - each time by Hyprland's own
// border drawing, kept to its part by the damage it's handed. So it sits, fades in and
// out, moves with workspaces and rounds its corners as any border does. Every other
// window's border is left as it is.
//
// Built by purpura.sh against the Hyprland installed (make -C
// ~/.config/quickshell/helpers hypr-plugin) and loaded by ~/.config/hypr/purpura.lua -
// into that Hyprland only, as a plugin's tied to the very Hyprland it was built for.
// Without it, a maximized window has fullscreenrule's border: solid, the color made
// lighter and softer.

#define WLR_USE_UNSTABLE

#include <algorithm>
#include <cmath>
#include <stdexcept>
#include <string>
#include <vector>

#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/config/shared/complex/ComplexDataTypes.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/render/Context.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/pass/BorderPassElement.hpp>

namespace {
    // The dashes along each edge and the gaps between them, in logical pixels: the
    // shell's dashed boxes' 6 and 4 (components/common/DashedBorder.qml), twice the size
    // for a whole window. As there, each edge starts and ends on a dash, with the gaps
    // spread evenly between, so every corner's in the color.
    constexpr double DASH = 12;
    constexpr double GAP  = 8;

    // The very dark shade: the color at a fifth of its brightness, hue and saturation
    // kept - Qt.darker(color, 5), as the shell has it (Theme.fgcolorselected).
    constexpr double DARK = 0.2;

    HANDLE         g_handle = nullptr;
    CFunctionHook* g_hook   = nullptr;

    // Render::GL::CGLElementRenderer::draw for a border - what draws every border
    // Hyprland's render pass holds.
    using DrawBorderFn = void (*)(void*, Render::CRenderContext&, WP<CBorderPassElement>, const CRegion&);

    void notify(const std::string& text) {
        HyprlandAPI::addNotification(g_handle, "purpura's Hyprland plugin: " + text, CHyprColor{1.0, 0.2, 0.2, 1.0}, 15000);
    }

    bool maximized(const PHLWINDOWREF& ref) {
        const auto window = ref.lock();
        return window && Fullscreen::controller()->getFullscreenModes(window).internal == Fullscreen::FSMODE_MAXIMIZED;
    }

    // How many dashes go along an edge that long - one at each end at least - and where
    // the i-th of n starts (DashedBorder.qml's count() and start()).
    int dashCount(double length, double dash, double gap) {
        if (!(length > dash))
            return 1;
        return std::max(2, static_cast<int>(std::round((length - dash) / (dash + gap))) + 1);
    }

    double dashStart(int i, int n, double length, double dash) {
        return n > 1 ? i * (length - dash) / (n - 1) : 0;
    }

    // The dashes round a border whose outside is `outer`, `thickness` wide.
    CRegion dashesAround(const CBox& outer, double thickness, double dash, double gap) {
        CRegion    dashes;

        const int  across = dashCount(outer.w, dash, gap);
        const auto width  = std::min(dash, outer.w);
        for (int i = 0; i < across; ++i) {
            const double x = outer.x + std::round(dashStart(i, across, outer.w, dash));
            dashes.add(CBox{x, outer.y, width, thickness});
            dashes.add(CBox{x, outer.y + outer.h - thickness, width, thickness});
        }

        const int  down   = dashCount(outer.h, dash, gap);
        const auto height = std::min(dash, outer.h);
        for (int i = 0; i < down; ++i) {
            const double y = outer.y + std::round(dashStart(i, down, outer.h, dash));
            dashes.add(CBox{outer.x, y, thickness, height});
            dashes.add(CBox{outer.x + outer.w - thickness, y, thickness, height});
        }

        return dashes;
    }

    Config::CGradientValueData darkShadeOf(const Config::CGradientValueData& gradient) {
        std::vector<CHyprColor> colors;
        colors.reserve(gradient.m_colors.size());
        for (const auto& c : gradient.m_colors)
            colors.emplace_back(c.r * DARK, c.g * DARK, c.b * DARK, c.a);
        return Config::CGradientValueData(std::move(colors), gradient.m_angle);
    }

    // A maximized window's border, dashed. False when there's nothing to draw it with,
    // and Hyprland draws it as it would.
    bool drawDashed(Render::CRenderContext& ctx, const CBorderPassElement::SBorderData& data) {
        static auto PACTIVE = CConfigValue<Config::IComplexConfigValue>("general:col.active_border");

        const auto* const ACTIVE  = sc<Config::CGradientValueData*>(PACTIVE.ptr());
        const auto        MONITOR = ctx.m_data.pMonitor.lock();
        if (!ACTIVE || ACTIVE->m_colors.empty() || !MONITOR || data.borderSize < 1)
            return false;

        // Where Hyprland draws the border (CHyprOpenGLImpl::renderBorder): round the box,
        // in the same terms as the damage it draws within.
        CBox inner = data.box;
        ctx.m_data.renderModif.applyToBox(inner);
        const double scale     = ctx.m_data.renderModif.combinedScale();
        const double thickness = std::round(std::round(data.borderSize * MONITOR->m_scale) * scale);
        if (thickness < 1 || inner.w < 1 || inner.h < 1)
            return false;

        const CBox    outer = inner.copy().expand(thickness);
        const double  unit  = MONITOR->m_scale * scale;
        const CRegion dashes = dashesAround(outer, thickness, std::max(1.0, std::round(DASH * unit)), std::max(1.0, std::round(GAP * unit)));
        const CRegion gaps   = CRegion(outer).subtract(dashes);

        const Render::GL::CHyprOpenGLImpl::SBorderRenderData OPTIONS = {
            .round         = data.round,
            .roundingPower = data.roundingPower,
            .borderSize    = data.borderSize,
            .a             = data.a,
            .outerRound    = data.outerRound,
        };

        const CRegion DAMAGE = ctx.m_data.damage;

        ctx.m_data.damage = DAMAGE.copy().intersect(dashes);
        Render::GL::g_pHyprOpenGL->renderBorder(ctx, data.box, *ACTIVE, OPTIONS);

        ctx.m_data.damage = DAMAGE.copy().intersect(gaps);
        Render::GL::g_pHyprOpenGL->renderBorder(ctx, data.box, darkShadeOf(*ACTIVE), OPTIONS);

        ctx.m_data.damage = DAMAGE;
        return true;
    }

    void hkDrawBorder(void* self, Render::CRenderContext& ctx, WP<CBorderPassElement> element, const CRegion& damage) {
        if (element && maximized(element->m_data.window) && drawDashed(ctx, element->m_data))
            return;

        reinterpret_cast<DrawBorderFn>(g_hook->m_original)(self, ctx, element, damage);
    }
}

// Do NOT change this function.
APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    g_handle = handle;

    // purpura.lua only loads it into the Hyprland version it was built for, but a build
    // of the same version from other sources (hyprland-git) isn't the same Hyprland.
    if (std::string{__hyprland_api_get_hash()} != __hyprland_api_get_client_hash()) {
        notify("it was built for another Hyprland than this one, so maximized windows keep a solid border. After a Hyprland update, log out and back in; "
               "otherwise rebuild it: make -C ~/.config/quickshell/helpers hypr-plugin");
        throw std::runtime_error("[purpura] built for another Hyprland");
    }

    for (const auto& fn : HyprlandAPI::findFunctionsByName(handle, "18CGLElementRenderer4draw")) {
        if (!fn.signature.contains("18CBorderPassElement") && !fn.demangled.contains("CBorderPassElement"))
            continue;
        g_hook = HyprlandAPI::createFunctionHook(handle, fn.address, reinterpret_cast<const void*>(&hkDrawBorder));
        break;
    }

    if (!g_hook || !g_hook->hook()) {
        notify("this Hyprland draws borders some other way than it knows (or nm, from binutils, isn't installed), so maximized windows keep a solid border.");
        throw std::runtime_error("[purpura] border drawing not found");
    }

    return {"purpura", "A maximized window's border, dashed in the highlight color", "purpura-dotfiles", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    // Hyprland takes the hook out itself.
}
