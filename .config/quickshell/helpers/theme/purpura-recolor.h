/*
 * The color math every live-theme piece shares (purpura-themed, the GTK 3
 * module, the Qt platform theme), header-only so each builds on its own.
 *
 * purpura_recolor() is install/recolor.py's Recolor, for one color: a shade
 * of `source` (its hue within 40 degrees of it, and not a grey) moves the way
 * source moves to target - hue rotated by the same amount, saturation scaled
 * by the same factor, lightness remapped with 0, source's own lightness and 1
 * as fixed points. So source becomes exactly target, a shade like
 * Qt.darker(source, 2.5) stays that relative to it, near-black and near-white
 * tints stay near-black and near-white, and everything else (error reds,
 * neutral greys) is left alone - the same colors purpura.sh --install writes
 * into the configs, worked out live.
 *
 * purpura_mix_oklab() is the fade between two colors, the same as
 * Theme.qml's mixOklab(), with purpura_ease() its easing (Easing.InOutCubic).
 */
#ifndef PURPURA_RECOLOR_H
#define PURPURA_RECOLOR_H

#include <math.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#define PURPURA_HUE_WINDOW 40.0
#define PURPURA_MIN_SATURATION 0.15
#define PURPURA_MIN_CHROMA 8

/* 0-255 per channel, as the configs write them. */
typedef struct {
    int r, g, b;
} PurpuraRgb;

/* (No compound literals below: the Qt plugin includes this as C++.) */
static inline PurpuraRgb purpura_rgb(int r, int g, int b)
{
    PurpuraRgb c;
    c.r = r;
    c.g = g;
    c.b = b;
    return c;
}

static inline bool purpura_rgb_equal(PurpuraRgb a, PurpuraRgb b)
{
    return a.r == b.r && a.g == b.g && a.b == b.b;
}

static inline int purpura_hex_digit(char c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

/* "#rrggbb" or "rrggbb" (anything after the six digits is ignored). */
static inline bool purpura_parse_hex(const char *text, PurpuraRgb *out)
{
    int v[6];
    if (!text) return false;
    if (*text == '#') text++;
    for (int i = 0; i < 6; i++) {
        v[i] = purpura_hex_digit(text[i]);
        if (v[i] < 0) return false;
    }
    out->r = v[0] * 16 + v[1];
    out->g = v[2] * 16 + v[3];
    out->b = v[4] * 16 + v[5];
    return true;
}

/* Python's colorsys.rgb_to_hls / hls_to_rgb, hue in degrees. */
static inline void purpura_to_hsl(PurpuraRgb c, double *h, double *s, double *l)
{
    const double r = c.r / 255.0, g = c.g / 255.0, b = c.b / 255.0;
    const double maxc = fmax(r, fmax(g, b)), minc = fmin(r, fmin(g, b));
    const double sumc = maxc + minc, rangec = maxc - minc;
    double hue;
    *l = sumc / 2.0;
    if (minc == maxc) {
        *h = 0;
        *s = 0;
        return;
    }
    /* 2 - maxc - minc, not 2 - sumc: colorsys rounds it that way. */
    *s = *l <= 0.5 ? rangec / sumc : rangec / (2.0 - maxc - minc);
    const double rc = (maxc - r) / rangec, gc = (maxc - g) / rangec, bc = (maxc - b) / rangec;
    if (r == maxc)
        hue = bc - gc;
    else if (g == maxc)
        hue = 2.0 + rc - bc;
    else
        hue = 4.0 + gc - rc;
    hue = fmod(hue / 6.0, 1.0);
    if (hue < 0) hue += 1.0;
    *h = hue * 360.0;
}

static inline double purpura_hls_value(double m1, double m2, double hue)
{
    hue = fmod(hue, 1.0);
    if (hue < 0) hue += 1.0;
    if (hue < 1.0 / 6.0) return m1 + (m2 - m1) * hue * 6.0;
    if (hue < 0.5) return m2;
    if (hue < 2.0 / 3.0) return m1 + (m2 - m1) * (2.0 / 3.0 - hue) * 6.0;
    return m1;
}

/* Rounded half to even, as Python's round() - so these match recolor.py's
 * colors to the last digit. */
static inline int purpura_channel(double v)
{
    const double n = nearbyint(v * 255.0);
    return n < 0 ? 0 : n > 255 ? 255 : (int)n;
}

static inline PurpuraRgb purpura_from_hsl(double h, double s, double l)
{
    double r, g, b;
    h = fmod(h, 360.0);
    if (h < 0) h += 360.0;
    h /= 360.0;
    if (s == 0.0) {
        r = g = b = l;
    } else {
        const double m2 = l <= 0.5 ? l * (1.0 + s) : l + s - l * s;
        const double m1 = 2.0 * l - m2;
        r = purpura_hls_value(m1, m2, h + 1.0 / 3.0);
        g = purpura_hls_value(m1, m2, h);
        b = purpura_hls_value(m1, m2, h - 1.0 / 3.0);
    }
    return purpura_rgb(purpura_channel(r), purpura_channel(g), purpura_channel(b));
}

static inline int purpura_chroma(PurpuraRgb c)
{
    const int maxc = c.r > c.g ? (c.r > c.b ? c.r : c.b) : (c.g > c.b ? c.g : c.b);
    const int minc = c.r < c.g ? (c.r < c.b ? c.r : c.b) : (c.g < c.b ? c.g : c.b);
    return maxc - minc;
}

/* Whether source can be recolored from at all: a grey's shades can't be
 * told apart from the neutral greys (recolor.py refuses one too). */
static inline bool purpura_can_recolor_from(PurpuraRgb source)
{
    double h, s, l;
    purpura_to_hsl(source, &h, &s, &l);
    return s >= PURPURA_MIN_SATURATION && purpura_chroma(source) >= PURPURA_MIN_CHROMA;
}

static inline PurpuraRgb purpura_recolor(PurpuraRgb c, PurpuraRgb source, PurpuraRgb target)
{
    double sh, ss, sl, th, ts, tl, h, s, l;
    if (purpura_rgb_equal(c, source)) return target;
    if (!purpura_can_recolor_from(source)) return c;
    purpura_to_hsl(source, &sh, &ss, &sl);
    purpura_to_hsl(target, &th, &ts, &tl);
    purpura_to_hsl(c, &h, &s, &l);
    double d = fmod(fabs(h - sh), 360.0);
    if (d > 180.0) d = 360.0 - d;
    if (purpura_chroma(c) < PURPURA_MIN_CHROMA || s < PURPURA_MIN_SATURATION || d > PURPURA_HUE_WINDOW)
        return c;
    const double nl = l <= sl ? l * tl / sl : tl + (l - sl) * (1.0 - tl) / (1.0 - sl);
    return purpura_from_hsl(h + th - sh, fmin(1.0, s * ts / ss), nl);
}

/* ---------------- fading ---------------- */

/* Channels 0-1, unrounded: what's sent mid-fade. */
typedef struct {
    double r, g, b;
} PurpuraRgbF;

static inline PurpuraRgbF purpura_rgbf(double r, double g, double b)
{
    PurpuraRgbF c;
    c.r = r;
    c.g = g;
    c.b = b;
    return c;
}

static inline PurpuraRgbF purpura_to_float(PurpuraRgb c)
{
    return purpura_rgbf(c.r / 255.0, c.g / 255.0, c.b / 255.0);
}

static inline PurpuraRgb purpura_to_int(PurpuraRgbF c)
{
    return purpura_rgb(purpura_channel(c.r), purpura_channel(c.g), purpura_channel(c.b));
}

static inline double purpura_srgb_to_linear(double v)
{
    return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4);
}

static inline double purpura_linear_to_srgb(double v)
{
    const double c = v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055;
    return c < 0 ? 0 : c > 1 ? 1 : c;
}

static inline void purpura_to_oklab(PurpuraRgbF c, double lab[3])
{
    const double r = purpura_srgb_to_linear(c.r), g = purpura_srgb_to_linear(c.g), b = purpura_srgb_to_linear(c.b);
    const double l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const double m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const double s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    lab[0] = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
    lab[1] = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    lab[2] = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
}

static inline PurpuraRgbF purpura_from_oklab(const double lab[3])
{
    const double l = pow(lab[0] + 0.3963377774 * lab[1] + 0.2158037573 * lab[2], 3);
    const double m = pow(lab[0] - 0.1055613458 * lab[1] - 0.0638541728 * lab[2], 3);
    const double s = pow(lab[0] - 0.0894841775 * lab[1] - 1.2914855480 * lab[2], 3);
    return purpura_rgbf(purpura_linear_to_srgb(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
                        purpura_linear_to_srgb(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
                        purpura_linear_to_srgb(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s));
}

static inline PurpuraRgbF purpura_mix_oklab(PurpuraRgbF from, PurpuraRgbF to, double t)
{
    double a[3], b[3], mixed[3];
    purpura_to_oklab(from, a);
    purpura_to_oklab(to, b);
    for (int i = 0; i < 3; i++)
        mixed[i] = a[i] + (b[i] - a[i]) * t;
    return purpura_from_oklab(mixed);
}

/* Qt's Easing.InOutCubic. */
static inline double purpura_ease(double t)
{
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2;
}

#endif
