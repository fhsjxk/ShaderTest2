#ifndef POST_TONEMAP
#define POST_TONEMAP
#include "/lib/prelude.glsl"
#include "/lib/utility/color.glsl"

// ACES filmic approximation (Narkowicz fit).
vec3 aces(vec3 x)
{
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return saturate((x * (a * x + b)) / (x * (c * x + d) + e));
}

vec3 mine(vec3 x)
{
    const float a = 2.6;
    const float b = 0.7;
    const float c = 2.6;
    const float d = 0.7;
    const float e = 1.2;
    return saturate((x * (a * x + b)) / (x * (c * x + d) + e));
}

// GT7 (Gran Turismo 7): a rational shoulder that only starts compressing at 0.76,
// plus a highlight desaturation towards white. Below the shoulder the curve is
// linear, so mid-tones keep their contrast; the toe offset subtracts a small
// parabola under 0.08, which deepens the shadows.
vec3 gt7(vec3 c)
{
    const float startCompression = 0.8 - 0.04;   // 0.76
    const float desaturation     = 0.15;

    float x      = min(c.r, min(c.g, c.b));
    float offset = (x < 0.08) ? (x - 6.25 * x * x) : 0.04;
    c -= offset;

    float peak = max(c.r, max(c.g, c.b));
    if (peak < startCompression)
    {
        return c;
    }

    const float d = 1.0 - startCompression;
    float newPeak = 1.0 - d * d / (peak + d - startCompression);
    c *= newPeak / peak;

    float g = 1.0 - 1.0 / (desaturation * (peak - newPeak) + 1.0);
    return mix(c, vec3(newPeak), g);
}

// Linear to 0.75. The shoulder matches both value and slope at the join.
// One scale for all three channels preserves RGB ratios even in highlights.
vec3 neutralShoulder(vec3 c)
{
    const float knee = 0.75;
    float peak = max(c.r, max(c.g, c.b));
    if (peak <= knee) return c;
    float span = 1.0 - knee;
    float mapped = 1.0 - span * span / (span + peak - knee);
    return c * (mapped / peak);
}

vec3 encodeSDR(vec3 hdr)
{
    vec3 c = max(hdr, vec3(0.0));
    #if TONEMAP_OPERATOR == 4
    vec3 mapped = neutralShoulder(c);
    #elif TONEMAP_OPERATOR == 3
    vec3 mapped = gt7(c);
    #elif TONEMAP_OPERATOR == 2
    vec3 mapped = aces(c * 0.7);
    #elif TONEMAP_OPERATOR == 1
    vec3 mapped = mine(c);
    #elif TONEMAP_OPERATOR == 0
    vec3 mapped = c;
    #endif
    mapped = clamp(mapped, 0.0, 1.0);
    #ifdef TONEMAP_SRGB
    return linearToSrgb(mapped);
    #else
    return pow(mapped, vec3(1.0 / TONEMAP_GAMMA));
    #endif
}
#endif
