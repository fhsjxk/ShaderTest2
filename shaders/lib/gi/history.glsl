#ifndef GI_HISTORY
#define GI_HISTORY
#include "/lib/gi/grid.glsl"
#include "/lib/temporal/reprojection.glsl"
#include "/lib/lighting/environment_map.glsl"
#include "/lib/utility/sampling.glsl"
uniform sampler2D {{RT_GI_HISTORY}};
uniform sampler2D {{RT_GI_METADATA}};

// Perspective projection with an optional off-centre frustum. Reconstruct
// each previous sample at its stored linear depth, including the old FOV.
vec3 previousGIPosition(vec2 uv, float depth)
{
    vec2 scale = vec2(gbufferPreviousProjection[0].x, gbufferPreviousProjection[1].y);
    vec2 ray = (2.0 * uv - 1.0 + gbufferPreviousProjection[2].xy) / scale;
    return vec3(ray, -1.0) * depth;
}

vec4 reprojectGI(vec3 view, vec3 normal, ivec2 size, ivec2 full, int frame)
{
    vec4 previous = frameBlock.previousViewFromView * vec4(view, 1.0);
    vec4 clip = gbufferPreviousProjection * previous;
    if (clip.w <= 0.0 || abs(clip.z) >= clip.w) return vec4(0);
    vec2 jitter = vec2(0);
    #ifdef TAA_ENABLED
    jitter = haltonJitterUV(frame - 1, vec2(full));
    #endif
    vec2 uv = 0.5 * (clip.xy / clip.w) + 0.5 - jitter;
    if (!validTerrainProjection(vec3(uv, -previous.z))) return vec4(0);
    vec2 p = halfGridPosition(uv, size, full, GI_GRID_PHASE);
    vec3 viewNormal = transpose(mat3(gbufferModelViewInverse)) * normal;
    vec3 previousNormal = mat3(frameBlock.previousViewFromView) * viewNormal;
    vec3 sum = vec3(0);
    float weight = 0.0;
    float age = 0.0;
    for (int i = 0; i < 4; ++i)
    {
        ivec2 offset = ivec2(i & 1, i >> 1);
        ivec2 tap = ivec2(floor(p)) + offset;
        if (any(lessThan(tap, ivec2(0))) || any(greaterThanEqual(tap, size))) continue;
        vec4 meta = texelFetch({{RT_GI_METADATA}}, tap, 0);
        if (meta.b == 0.0 || int(round(meta.a * 255.0)) != ((frame - 1) & 255)) continue;
        vec3 oldNormal = decodeOctahedron(meta.rg * 2.0 - 1.0);
        float alignment = smoothstep(0.85, 0.99, dot(oldNormal, normal));
        if (alignment <= 0.0) continue;
        vec4 h = texelFetch({{RT_GI_HISTORY}}, tap, 0);
        if (h.a <= 0.0) continue;
        ivec2 source = halfGridTap(tap, size, full, GI_GRID_PHASE);
        vec2 sampleUV = (vec2(source) + 0.5) / vec2(full) + jitter;
        vec3 delta = previousGIPosition(sampleUV, h.a) - previous.xyz;
        float error = abs(dot(previousNormal, delta));
        vec2 w = mix(1.0 - fract(p), fract(p), vec2(offset));
        float k = w.x * w.y * alignment * giPlaneWeight(error, -previous.z);
        sum += k * h.rgb;
        weight += k;
        age += k * round(meta.b * 255.0);
    }
    // Missing taps shorten history rather than being counted as black light.
    return vec4(sum / max(weight, EPS), min(age, 31.0));
}
#endif
