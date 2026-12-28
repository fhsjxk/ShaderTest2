#ifndef POST_BLOOM
#define POST_BLOOM
#include "/lib/prelude.glsl"
#include "/lib/utility/color.glsl"

vec3 bloomTap(sampler2D source, vec2 texel, vec2 uv) {
    vec2 border = 0.5 * texel;
    return textureLod(source, clamp(uv, border, 1.0 - border), 0.0).rgb;
}

// Group weights sum to 1: centre 1/8, axis neighbours 1/16, corners 1/32.
vec3 downsample13(sampler2D source, vec2 uv, vec2 texel)
{
    vec3 a = bloomTap(source, texel, uv + texel * vec2(-1.0, -1.0));
    vec3 b = bloomTap(source, texel, uv + texel * vec2( 0.0, -1.0));
    vec3 c = bloomTap(source, texel, uv + texel * vec2( 1.0, -1.0));
    vec3 d = bloomTap(source, texel, uv + texel * vec2(-0.5, -0.5));
    vec3 e = bloomTap(source, texel, uv + texel * vec2( 0.5, -0.5));
    vec3 f = bloomTap(source, texel, uv + texel * vec2(-1.0,  0.0));
    vec3 g = bloomTap(source, texel, uv);
    vec3 h = bloomTap(source, texel, uv + texel * vec2( 1.0,  0.0));
    vec3 i = bloomTap(source, texel, uv + texel * vec2(-0.5,  0.5));
    vec3 j = bloomTap(source, texel, uv + texel * vec2( 0.5,  0.5));
    vec3 k = bloomTap(source, texel, uv + texel * vec2(-1.0,  1.0));
    vec3 l = bloomTap(source, texel, uv + texel * vec2( 0.0,  1.0));
    vec3 m = bloomTap(source, texel, uv + texel * vec2( 1.0,  1.0));

    vec3 result = g * 0.125;
    result += (a + c + k + m) * 0.03125;
    result += (b + f + h + l) * 0.0625;
    result += (d + e + i + j) * 0.125;
    return result;
}

// Apply the threshold once, in exposed linear space.
vec3 bloomPrefilter(vec3 color) {
    if (BLOOM_THRESHOLD <= 0.0) return color;
    float brightness = getBrightness(color);
    float width = BLOOM_THRESHOLD * BLOOM_THRESHOLD_SMOOTH;
    if (width <= 0.0) return color * step(BLOOM_THRESHOLD, brightness);
    return color * smoothstep(BLOOM_THRESHOLD - width, BLOOM_THRESHOLD, brightness);
}

vec3 combineBloom(vec3 exposed, vec4 pyramid) {
    #if BLOOM_MODE == 1
    return exposed + pyramid.rgb * (pyramid.a * BLOOM_STRENGTH);
    #else
    return mix(exposed, pyramid.rgb, saturate(BLOOM_STRENGTH));
    #endif
}

vec4 upsampleTent(sampler2D source, vec2 uv, vec2 texel) {
    // 3x3 tent: weights 1-2-1 per axis, normalised by 16. BLOOM_SPREAD widens
    // the taps so the cascade reaches far enough across the screen; the source
    // levels are already blurred, so the bilinear filter fills the gaps.
    vec4 sum = vec4(0.0);
    vec2 border = 0.5 / vec2(textureSize(source, 0));
    for (int y = -1; y <= 1; ++y)
    {
        for (int x = -1; x <= 1; ++x)
        {
            float wx = (x == 0) ? 2.0 : 1.0;
            float wy = (y == 0) ? 2.0 : 1.0;
            vec2 tap = clamp(uv + vec2(x, y) * texel, border, 1.0 - border);
            sum += textureLod(source, tap, 0.0) * wx * wy;
        }
    }

    return sum / 16.0;
}
#endif
