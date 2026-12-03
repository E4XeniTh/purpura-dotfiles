import QtQuick
import Qt5Compat.GraphicalEffects
import "WallpaperLogic.js" as Logic

// An image drawn the way the Purpura wallpaper is: moved from purpura's own
// purple to `accent` (recolor.frag, built into `shader` - see there). Until
// that's built, Qt5Compat's HueSaturation stands in: the hue turned and the
// saturation scaled the same way, the lightness left as it is. The wallpaper
// (Backdrop.qml) draws default.png with it, and Settings > General > Style
// its preview.
Image {
    id: root

    // "#rrggbb": the color picked, as the shell's drawn in it right now.
    property string accent: Logic.BASE_COLOR
    // Off draws the image as it is.
    property bool recolored: true
    // recolor.frag.qsb's file:// URL, or "" while it isn't built.
    property string shader: ""

    // A .qsb that's there but won't load (built by another Qt's qsb, say).
    property bool shaderFailed: false
    readonly property var recolor: Logic.recolorOf(root.accent)

    layer.enabled: root.recolored
    layer.effect: root.shader !== "" && !root.shaderFailed ? recolorEffect : standIn

    Component {
        id: recolorEffect

        ShaderEffect {
            id: effect

            // The layer's texture.
            property var source
            property real fromLightness: root.recolor.fromLightness
            property real toLightness: root.recolor.toLightness
            property real hueTurn: root.recolor.hueTurn
            property real chromaScale: root.recolor.chromaScale

            fragmentShader: root.shader
            onStatusChanged: {
                if (effect.status !== ShaderEffect.Error) return
                console.warn("wallpaper: " + root.shader + " didn't load (" + effect.log.trim()
                    + ") - HueSaturation stands in until it's built again: make -C ~/.config/quickshell/helpers wallpaper")
                root.shaderFailed = true
            }
        }
    }

    Component {
        id: standIn

        HueSaturation {
            hue: root.recolor.hue
            saturation: root.recolor.saturation
        }
    }
}
