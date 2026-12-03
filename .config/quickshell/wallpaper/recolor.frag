#version 440

// The Purpura wallpaper in the color picked (Settings > General > Style).
// ~/.config/hypr/wallpapers/default.png is in purpura's own purple, and each
// pixel of it moves the way that purple moves to the color picked, in OKLab:
// its hue turned by as much (hueTurn, radians), its colorfulness scaled by
// as much (chromaScale), and its lightness remapped with black, the purple's
// own lightness (fromLightness, which becomes toLightness) and white staying
// put. So the purple becomes exactly the color picked, a darker shade of it
// the same darker shade of that, and black stays black. WallpaperLogic.js's
// recolorOf() works the four out; Backdrop.qml hands them over as the color
// fades.
//
// Built into recolor.frag.qsb by `make -C ~/.config/quickshell/helpers
// wallpaper` (qsb, from qt6-shadertools) - purpura.sh --install does that.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    // qt_Matrix and qt_Opacity: there for the default vertex shader.
    mat4 qt_Matrix;
    float qt_Opacity;
    float fromLightness;
    float toLightness;
    float hueTurn;
    float chromaScale;
};

layout(binding = 1) uniform sampler2D source;

vec3 srgbToLinear(vec3 c)
{
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 linearToSrgb(vec3 c)
{
    c = clamp(c, 0.0, 1.0);
    // pow() of 0 kept out of it: mix() would carry a NaN from either side.
    return mix(c * 12.92, 1.055 * pow(max(c, vec3(0.000001)), vec3(1.0 / 2.4)) - 0.055,
               step(vec3(0.0031308), c));
}

vec3 toOklab(vec3 srgb)
{
    vec3 c = srgbToLinear(srgb);
    vec3 lms = vec3(dot(c, vec3(0.4122214708, 0.5363325363, 0.0514459929)),
                    dot(c, vec3(0.2119034982, 0.6806995451, 0.1073969566)),
                    dot(c, vec3(0.0883024619, 0.2817188376, 0.6299787005)));
    lms = pow(max(lms, vec3(0.000000001)), vec3(1.0 / 3.0));
    return vec3(dot(lms, vec3(0.2104542553, 0.7936177850, -0.0040720468)),
                dot(lms, vec3(1.9779984951, -2.4285922050, 0.4505937099)),
                dot(lms, vec3(0.0259040371, 0.7827717662, -0.8086757660)));
}

// Linear RGB, unclamped: outside 0-1 for a color sRGB doesn't have.
vec3 oklabToLinear(float L, vec2 ab)
{
    vec3 lms = vec3(L + dot(ab, vec2(0.3963377774, 0.2158037573)),
                    L + dot(ab, vec2(-0.1055613458, -0.0638541728)),
                    L + dot(ab, vec2(-0.0894841775, -1.2914855480)));
    lms = lms * lms * lms;
    return vec3(dot(lms, vec3(4.0767416621, -3.3077115913, 0.2309699292)),
                dot(lms, vec3(-1.2684380046, 2.6097574011, -0.3413193965)),
                dot(lms, vec3(-0.0041960863, -0.7034186147, 1.7076147010)));
}

bool inGamut(vec3 c)
{
    return all(greaterThanEqual(c, vec3(-0.0001))) && all(lessThanEqual(c, vec3(1.0001)));
}

void main()
{
    vec4 texel = texture(source, qt_TexCoord0);
    vec3 own = texel.a > 0.0 ? texel.rgb / texel.a : vec3(0.0);
    vec3 lab = toOklab(own);

    // Black, the purple and white stay put.
    float L = lab.x <= fromLightness
        ? lab.x * toLightness / max(fromLightness, 0.0001)
        : toLightness + (lab.x - fromLightness) * (1.0 - toLightness) / max(1.0 - fromLightness, 0.0001);

    float c = cos(hueTurn);
    float s = sin(hueTurn);
    vec2 ab = vec2(lab.y * c - lab.z * s, lab.y * s + lab.z * c) * chromaScale;

    // A color sRGB doesn't have: less colorful, at the same lightness and
    // hue, until it does.
    vec3 rgb = oklabToLinear(L, ab);
    if (!inGamut(rgb)) {
        float lo = 0.0;
        float hi = 1.0;
        for (int i = 0; i < 8; ++i) {
            float mid = (lo + hi) * 0.5;
            if (inGamut(oklabToLinear(L, ab * mid)))
                lo = mid;
            else
                hi = mid;
        }
        rgb = oklabToLinear(L, ab * lo);
    }

    // Under half a step of noise, so the shades the lightness stretched
    // don't band.
    float noise = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
    vec3 shown = clamp(linearToSrgb(rgb) + noise / 255.0, 0.0, 1.0);

    fragColor = vec4(shown * texel.a, texel.a) * qt_Opacity;
}
