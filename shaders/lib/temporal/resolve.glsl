#ifndef TEMPORAL_RESOLVE
#define TEMPORAL_RESOLVE
#include "/lib/temporal/history.glsl"

#include "/lib/utility/projection.glsl"
uniform sampler2D {{RT_LIGHTMAP}};
uniform sampler2D depthtex0;

// C2 retains the water path under glass. Require matching visible depth.
// Negative view depth isolates water from both terrain and GTAO history.
float temporalDepth(ivec2 pixel, ivec2 size, float terrainDepth)
{
    if (terrainDepth > 0.0) return terrainDepth;
    float path = texelFetch({{RT_LIGHTMAP}}, pixel, 0).r;
    if (path >= 0.0) return 0.0;
    vec2 uv = (vec2(pixel) + 0.5) / vec2(size);
    vec3 view = reconstructViewPosition(gbufferProjectionInverse, uv, texelFetch(depthtex0, pixel, 0).r);
    return abs(length(view) + path) <= max(0.02, -path * 0.002) ? view.z : 0.0;
}

// Compression is only for neighbourhood statistics and clipping.
vec3 compressTemporal(vec3 c)
{
    c = max(c, vec3(0));
    return c / (1.0 + dot(c, vec3(0.25, 0.5, 0.25)));
}

vec4 cubicWeights(float t)
{
    float u = 1.0 - t;
    return vec4(-0.5 * t * u * u, u * (1.0 + t - 1.5 * t * t),
                t * (1.0 + u - 1.5 * u * u), -0.5 * u * t * t);
}

// Expand the five bilinear Catmull-Rom taps for nearest-only images.
// Reject depth per texel. Use positive weights alone along silhouettes.
vec4 gatherHistory(vec3 previous, ivec2 size)
{
    vec2 pos = previous.xy * vec2(size) - 0.5;
    vec2 f = fract(pos);
    ivec2 base = ivec2(floor(pos));
    vec4 wx = cubicWeights(f.x);
    vec4 wy = cubicWeights(f.y);
    vec4 core = vec4(0);
    vec4 lobes = vec4(0);
    vec3 coreMin = vec3(HALF_MAX);
    vec3 coreMax = vec3(0);
    float tolerance = max(0.025, abs(previous.z) * 0.008);
    for (int y = -1; y <= 2; ++y)
    {
        for (int x = -1; x <= 2; ++x)
        {
            float w = wx[x + 1] * wy[y + 1];
            if (abs(w) < 0.00001 || ((x < 0 || x > 1) && (y < 0 || y > 1))) continue;
            ivec2 tap = base + ivec2(x, y);
            if (any(lessThan(tap, ivec2(0))) || any(greaterThanEqual(tap, size))) continue;
            vec4 h = previousTexel(tap);
            if (h.a * previous.z <= 0.0 || abs(h.a - previous.z) > tolerance) continue;
            if (any(isnan(h)) || any(isinf(h))) continue;
            vec4 value = vec4(h.rgb, 1.0) * w;
            if (w > 0.0)
            {
                core += value;
                coreMin = min(coreMin, h.rgb);
                coreMax = max(coreMax, h.rgb);
            }
            else lobes += value;
        }
    }
    float coverage = core.a / ((wx.y + wx.z) * (wy.y + wy.z));
    vec4 total = coverage > 0.999 ? core + lobes : core;
    if (coverage < 0.25) return vec4(0);
    // Negative lobes must not ring above a glint or below its surroundings.
    return vec4(clamp(total.rgb / total.a, coreMin, coreMax), min(coverage, 1.0));
}

vec3 toYCoCg(vec3 rgb)
{
    return vec3(dot(rgb,vec3(0.25,0.5,0.25)), 0.5*(rgb.r-rgb.b),
                0.5*rgb.g - 0.25*(rgb.r+rgb.b));
}

vec3 fromYCoCg(vec3 c)
{
    return vec3(c.x-c.z+c.y,c.x+c.z,c.x-c.z-c.y);
}

// Clip toward the centre of the local colour box to preserve the direction
// of colour differences. Intersect the range with a variance bound so a
// bright outlier in a neighbouring pixel cannot keep a long highlight trail.
vec3 clipHistory(vec3 history, vec3 centre, ivec2 pixel, ivec2 size, float gamma)
{
    vec3 lo = centre, hi = centre;
    vec3 crossLo = centre, crossHi = centre;
    vec3 sum = centre, squareSum = centre*centre;
    for (int y=-1; y<=1; ++y)
    {
        for (int x=-1; x<=1; ++x)
        {
            if (x == 0 && y == 0) continue;
            ivec2 tap = clamp(pixel+ivec2(x,y),ivec2(0),size-1);
            vec3 c = toYCoCg(compressTemporal(texelFetch({{RT_HDR}}, tap, 0).rgb));
            if (x == 0 || y == 0)
            {
                crossLo = min(crossLo, c);
                crossHi = max(crossHi, c);
            }
            lo = min(lo,c);
            hi = max(hi,c);
            sum += c;
            squareSum += c*c;
        }
    }
    vec3 mean = sum / 9.0;
    vec3 sigma = sqrt(max(squareSum/9.0 - mean*mean,vec3(0)));
    // A stable subpixel highlight may be the only bright tap in the box.
    lo = min(centre, max(0.5 * (lo + crossLo), mean - gamma * sigma));
    hi = max(centre, min(0.5 * (hi + crossHi), mean + gamma * sigma));
    if (all(greaterThanEqual(history, lo)) && all(lessThanEqual(history, hi))) return history;
    vec3 mid = 0.5*(lo+hi);
    vec3 delta = history-mid;
    vec3 ratio = abs(delta) / max(0.5*(hi-lo),vec3(EPS));
    return clamp(mid + delta / max(1.0, max(ratio.x, max(ratio.y, ratio.z))), lo, hi);
}

vec3 resolveTemporal(ivec2 pixel, ivec2 size, vec4 current, out vec2 velocity)
{
    velocity = vec2(HALF_MAX);
    if (current.a == 0.0 || frameBlock.temporal.z < 0.5) return current.rgb;
    vec2 uv = (vec2(pixel) + 0.5) / vec2(size);
    float depth = abs(current.a);
    vec3 previous = reprojectTerrain(uv, depth);
    if (!validTerrainProjection(previous)) return current.rgb;
    velocity = (previous.xy - uv) * vec2(size);
    bool water = current.a < 0.0;
    if (water) previous.z = -previous.z;
    vec4 history = gatherHistory(previous, size);
    if (history.a < 0.25) return current.rgb;

    vec3 centre = toYCoCg(compressTemporal(current.rgb));
    vec3 old = toYCoCg(compressTemporal(history.rgb));
    float gamma = mix(0.75, 1.25, smoothstep(2.0, 48.0, depth));
    vec3 clipped = clipHistory(old, centre, pixel, size, gamma);
    float nowY = toYCoCg(current.rgb).x;
    float oldY = toYCoCg(history.rgb).x;
    float change = abs(oldY - nowY) / max(oldY + nowY, EPS);
    vec2 offset = abs(2.0 * fract(previous.xy * vec2(size)) - 1.0);
    float feedback = TAA_HISTORY_WEIGHT * history.a;
    feedback *= 1.0 - 0.25 * max(offset.x, offset.y);
    feedback *= 1.0 - 0.8 * smoothstep(0.2, 0.85, change);
    feedback *= 1.0 - 0.5 * smoothstep(1.0, 24.0, length(velocity));
    // Surface motion excludes the animated normal and reflected geometry.
    if (water) feedback = min(feedback, 0.65);
    // Keep a little smoothing on new glints. Reject vanished glints faster.
    // Thresholds are in unexposed scene units, independent of bloom settings.
    float highlight = smoothstep(1.0, 4.0, max(nowY, oldY));
    float reactive = highlight * smoothstep(0.35, 0.90, change);
    feedback *= 1.0 - reactive * (oldY > nowY ? 1.0 : 0.5);

    // Avoid an HDR round trip for in-bounds history, especially near Y = 1.
    vec3 linearHistory = history.rgb;
    if (any(notEqual(clipped, old)))
    {
        linearHistory = max(fromYCoCg(clipped), vec3(0)) / max(1.0 - clipped.x, 1.0 / HALF_MAX);
    }
    return mix(current.rgb, linearHistory, feedback);
}
#endif
