#ifndef GI_RESOLVE
#define GI_RESOLVE
#include "/lib/gi/grid.glsl"
#include "/lib/materials/gbuffer.glsl"
#include "/lib/materials/vanilla.glsl"
#include "/lib/universal/screen.glsl"
uniform sampler2D {{RT_GI_HISTORY}};

// Reconstruct irradiance before applying the receiving material. Reject
// silhouettes and unrelated faces instead of borrowing light across a wall.
vec3 resolveRSM(ivec2 pixel, vec3 normal, vec3 position)
{
    ivec2 full = textureSize(depthtex0, 0);
    ivec2 size = textureSize({{RT_GI_HISTORY}}, 0);
    vec2 uv = (vec2(pixel) + 0.5) / vec2(full);
    vec3 viewNormal = transpose(mat3(gbufferModelViewInverse)) * normal;
    vec2 p = halfGridPosition(uv, size, full, GI_GRID_PHASE);
    vec2 f = fract(p);
    vec3 sum = vec3(0);
    float weight = 0.0;
    for (int i = 0; i < 4; ++i)
    {
        ivec2 offset = ivec2(i & 1, i >> 1);
        ivec2 tap = clamp(ivec2(floor(p)) + offset, ivec2(0), size - 1);
        vec4 gi = texelFetch({{RT_GI_HISTORY}}, tap, 0);
        if (gi.a == 0.0) continue;
        ivec2 source = halfGridTap(tap, size, full, GI_GRID_PHASE);
        vec4 packedN = texelFetch({{RT_NORMAL}}, source, 0);
        vec3 n = decodeSurfaceNormal(packedN);
        if (decodeMaterialId(packedN) == MAT_GRASS_BLADE && dot(normal, n) < 0.0) n = -n;
        vec2 w = mix(1.0 - f, f, vec2(offset));
        vec2 tapUV = giSampleUV(source, full, gi.a > 0.0);
        float k = w.x * w.y * smoothstep(0.7, 0.98, dot(normal, n));
        k *= giSpatialWeight(position, viewNormal, tapUV, abs(gi.a));
        sum += k * gi.rgb;
        weight += k;
    }
    return sum / max(weight, 0.01);
}
#endif
