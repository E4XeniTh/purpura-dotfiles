import QtQuick
import Qt5Compat.GraphicalEffects
import "WallpaperLogic.js" as Logic

// An image drawn in the accent color, one of three ways (`recolorMode`):
// - "shift-hue", the Purpura wallpaper's: moved from purpura's own purple
//   to `accent` (recolor.frag, built into `shader` - see there). Until
//   that's built, Qt5Compat's HueSaturation stands in: the hue turned and
//   the saturation scaled the same way, the lightness left as it is. The
//   wallpaper (Backdrop.qml) draws default.png with it, and Settings >
//   General > Style its preview.
// - "colorize": every pixel given the accent's hue and saturation, keeping
//   its own lightness (Qt5Compat's Colorize, like GIMP's) - for a picture
//   in any colors.
// - "colorize-inverted": the same with light and dark swapped first, so a
//   drawing's white background turns black.
// - "colorize-edges": only its edges, colorized on black and leveled - no
//   lighter than the accent itself, so the sharpest are the accent, not
//   white (edges.frag, built into `edgesShader`). Just colorized until
//   that's built.
// The avatar (components/common/AvatarImage.qml) can be any of them.
Image {
    id: root

    // "#rrggbb": the color picked, as the shell's drawn in it right now.
    property string accent: Logic.BASE_COLOR
    // Off draws the image as it is.
    property bool recolored: true
    property string recolorMode: "shift-hue"
    // recolor.frag.qsb's file:// URL, or "" while it isn't built.
    property string shader: ""
    // edges.frag.qsb's, the same.
    property string edgesShader: ""

    // A .qsb that's there but won't load (built by another Qt's qsb, say).
    property bool shaderFailed: false
    property bool edgesShaderFailed: false
    readonly property var recolor: Logic.recolorOf(root.accent)
    readonly property var colorizing: Logic.colorizeOf(root.accent)

    layer.enabled: root.recolored
    layer.effect: root.recolorMode === "colorize-edges" && root.edgesShader !== "" && !root.edgesShaderFailed
            ? edgesEffect
        : root.recolorMode === "colorize" || root.recolorMode === "colorize-edges" ? colorizeEffect
        : root.recolorMode === "colorize-inverted" ? colorizeInvertedEffect
        : root.shader !== "" && !root.shaderFailed ? recolorEffect : standIn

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

    Component {
        id: colorizeEffect

        Colorize {
            hue: root.colorizing.hue
            saturation: root.colorizing.saturation
            lightness: 0
        }
    }

    // Inverted (LevelAdjust, its output range turned round: every channel
    // 1 - itself, the alpha as it was), then colorized.
    Component {
        id: colorizeInvertedEffect

        Item {
            id: twoPasses

            // The layer's texture.
            property var source

            LevelAdjust {
                id: inverted

                anchors.fill: parent
                // Drawn only through the Colorize.
                visible: false
                source: twoPasses.source
                minimumOutput: Qt.rgba(1, 1, 1, 0)
                maximumOutput: Qt.rgba(0, 0, 0, 1)
            }

            Colorize {
                anchors.fill: parent
                source: inverted
                hue: root.colorizing.hue
                saturation: root.colorizing.saturation
                lightness: 0
            }
        }
    }

    Component {
        id: edgesEffect

        ShaderEffect {
            id: edges

            // The layer's texture.
            property var source
            property real tintHue: root.colorizing.hue
            property real tintSaturation: root.colorizing.saturation
            property real maxLightness: root.colorizing.lightness
            property point texel: Qt.point(1 / Math.max(1, edges.width), 1 / Math.max(1, edges.height))

            fragmentShader: root.edgesShader
            onStatusChanged: {
                if (edges.status !== ShaderEffect.Error) return
                console.warn("avatar: " + root.edgesShader + " didn't load (" + edges.log.trim()
                    + ") - it's only colorized until it's built again: make -C ~/.config/quickshell/helpers wallpaper")
                root.edgesShaderFailed = true
            }
        }
    }
}
