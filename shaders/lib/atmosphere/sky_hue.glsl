#ifndef ATMOSPHERE_SKY_HUE
#define ATMOSPHERE_SKY_HUE
#include "/lib/utility/color.glsl"
// SkyLab 256x1 R16F. Interpolate explicitly so the red seam is periodic
// independently of the custom texture's wrap and filter settings.
uniform sampler2D sunsetHueTex;

vec3 correctSkyHue(vec3 color)
{
    float hi = max(color.r, max(color.g, color.b));
    float lo = min(color.r, min(color.g, color.b));
    float span = hi - lo;
    if (span <= 0.0 || lo < 0.0) return color;
    float sector = hi == color.r ? (color.g - color.b) / span :
                   hi == color.g ? (color.b - color.r) / span + 2.0 :
                                   (color.r - color.g) / span + 4.0;
    float h = fract(sector / 6.0);
    float x = h * 256.0 - 0.5;
    int i = int(floor(x));
    h += mix(texelFetch(sunsetHueTex, ivec2(i & 255, 0), 0).r,
             texelFetch(sunsetHueTex, ivec2((i + 1) & 255, 0), 0).r, fract(x));
    vec3 ramp = abs(fract(h + vec3(0.0, 2.0/3.0, 1.0/3.0)) * 6.0 - 3.0);
    vec3 shifted = lo + span * clamp(ramp - 1.0, 0.0, 1.0);
    return shifted * (getBrightness(color) / max(getBrightness(shifted), 1e-20));
}
#endif
