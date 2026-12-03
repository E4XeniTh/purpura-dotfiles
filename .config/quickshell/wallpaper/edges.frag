#version 440

// The avatar's "Colorize edges" (Settings > General > Style > Avatar): its
// edges, drawn in the color picked on black. Each pixel's lightness becomes
// how sharply the picture's lightness (HSL's, over black) changes there - a
// Sobel filter, |x| + |y|, up to 1 - leveled to the color's (times it, so
// the sharpest edges are the color itself, not white), and it's given the
// color's HSL hue and saturation, the way Qt5Compat's Colorize gives them. purpura.sh does the
// same for rofi's copy with ImageMagick (avatar_for_rofi).
//
// Built into edges.frag.qsb by `make -C ~/.config/quickshell/helpers
// wallpaper`, with recolor.frag - purpura.sh --install does that. Until it
// is, the avatar's just colorized (wallpaper/Recolored.qml).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    // qt_Matrix and qt_Opacity: there for the default vertex shader.
    mat4 qt_Matrix;
    float qt_Opacity;
    float tintHue;
    float tintSaturation;
    // The most lightness an edge gets: the color's own.
    float maxLightness;
    // One pixel, in texture coordinates.
    vec2 texel;
};

layout(binding = 1) uniform sampler2D source;

// HSL lightness, over black: the texture's premultiplied already.
float lightnessAt(vec2 offset)
{
    vec3 c = texture(source, qt_TexCoord0 + offset * texel).rgb;
    return (max(c.r, max(c.g, c.b)) + min(c.r, min(c.g, c.b))) / 2.0;
}

float hueToIntensity(float v1, float v2, float h)
{
    h = fract(h);
    if (h < 1.0 / 6.0) return v1 + (v2 - v1) * 6.0 * h;
    if (h < 1.0 / 2.0) return v2;
    if (h < 2.0 / 3.0) return v1 + (v2 - v1) * 6.0 * (2.0 / 3.0 - h);
    return v1;
}

vec3 hslToRgb(float h, float s, float l)
{
    if (s < 1.0 / 256.0) return vec3(l);
    float v2 = l < 0.5 ? l * (1.0 + s) : (l + s) - s * l;
    float v1 = 2.0 * l - v2;
    return vec3(hueToIntensity(v1, v2, h + 1.0 / 3.0), hueToIntensity(v1, v2, h),
                hueToIntensity(v1, v2, h - 1.0 / 3.0));
}

void main()
{
    float tl = lightnessAt(vec2(-1.0, -1.0)), t = lightnessAt(vec2(0.0, -1.0)), tr = lightnessAt(vec2(1.0, -1.0));
    float l = lightnessAt(vec2(-1.0, 0.0)), r = lightnessAt(vec2(1.0, 0.0));
    float bl = lightnessAt(vec2(-1.0, 1.0)), b = lightnessAt(vec2(0.0, 1.0)), br = lightnessAt(vec2(1.0, 1.0));
    float x = (tr + 2.0 * r + br) - (tl + 2.0 * l + bl);
    float y = (bl + 2.0 * b + br) - (tl + 2.0 * t + tr);
    float edge = clamp(abs(x) + abs(y), 0.0, 1.0);
    fragColor = vec4(hslToRgb(tintHue, tintSaturation, edge * maxLightness), 1.0) * qt_Opacity;
}
