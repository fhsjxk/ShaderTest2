#ifndef GI_DENOISE
#define GI_DENOISE
#include "/lib/gi/grid.glsl"
#include "/lib/lighting/environment_map.glsl"
#include "/lib/materials/gbuffer.glsl"
#include "/lib/materials/vanilla.glsl"
#include "/lib/universal/screen.glsl"
uniform sampler2D {{RT_HALF}};
#ifdef USE_RSM_TEMPORAL
uniform sampler2D {{RT_GI_REPROJECTED}};
#endif

// Filter incident light, never the receiver's texture. Keep the history
// out of the spatial kernel so repeated frames do not diffuse across edges.
vec4 denoiseGI(ivec2 p, ivec2 size, out vec4 metadata)
{
    metadata = vec4(0);
    vec4 centre = texelFetch({{RT_HALF}}, p, 0);
    if (centre.a <= 0.0 || centre.a >= shadowDistance) return vec4(0);
    ivec2 full = textureSize(depthtex0, 0);
    ivec2 source = halfGridTap(p, size, full, GI_GRID_PHASE);
    vec4 packedN = texelFetch({{RT_NORMAL}}, source, 0);
    vec3 normal = decodeSurfaceNormal(packedN);
    bool stable = usesTerrainHistory(decodeMaterialId(packedN));
    vec3 position = giViewPosition(giSampleUV(source, full, stable), centre.a);
    vec3 viewNormal = transpose(mat3(gbufferModelViewInverse)) * normal;
    if (decodeMaterialId(packedN) == MAT_GRASS_BLADE && dot(viewNormal, position) > 0.0)
    {
        normal = -normal;
        viewNormal = -viewNormal;
    }
    vec3 sum = centre.rgb;
    vec3 second = centre.rgb * centre.rgb;
    float total = 1.0;
    for (int y = -1; y <= 1; ++y)
    {
        for (int x = -1; x <= 1; ++x)
        {
            if (x == 0 && y == 0) continue;
            ivec2 tap = p + ivec2(x, y);
            if (any(lessThan(tap, ivec2(0))) || any(greaterThanEqual(tap, size))) continue;
            vec4 gi = texelFetch({{RT_HALF}}, tap, 0);
            if (gi.a <= 0.0) continue;
            ivec2 pixel = halfGridTap(tap, size, full, GI_GRID_PHASE);
            vec4 neighbour = texelFetch({{RT_NORMAL}}, pixel, 0);
            int id = decodeMaterialId(neighbour);
            vec3 n = decodeSurfaceNormal(neighbour);
            if (id == MAT_GRASS_BLADE && dot(normal, n) < 0.0) n = -n;
            vec2 uv = giSampleUV(pixel, full, usesTerrainHistory(id));
            float w = giSpatialWeight(position, viewNormal, uv, gi.a);
            w *= (x * y == 0 ? 0.75 : 0.5) * smoothstep(0.75, 0.98, dot(normal, n));
            sum += gi.rgb * w;
            second += gi.rgb * gi.rgb * w;
            total += w;
        }
    }
    vec3 mean = sum / total;
    vec3 result = mean;
    #ifdef USE_RSM_TEMPORAL
    vec4 history = texelFetch({{RT_GI_REPROJECTED}}, p, 0);
    float age = stable ? min(history.a + 1.0, 32.0) : 0.0;
    metadata = vec4(environmentUV(normal, 1), age / 255.0, 0.0);
    if (age > 1.0)
    {
        vec3 sigma = sqrt(max(second / total - mean * mean, vec3(0)));
        // A sparse RSM can miss every emitter for a frame. Let an older
        // estimate decay instead of clipping it immediately to zero.
        vec3 radius = 2.0 * sigma + 0.15 * mean + 0.8 * abs(history.rgb - mean);
        vec3 old = clamp(history.rgb, mean - radius, mean + radius);
        result = mix(old, mean, 1.0 / age);
    }
    #endif
    return vec4(result, stable ? centre.a : -centre.a);
}
#endif
