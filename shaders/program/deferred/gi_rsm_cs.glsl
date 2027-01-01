#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef RSM_GI
uniform int frameCounter;
#include "/lib/gi/rsm.glsl"
#include "/lib/utility/projection.glsl"
#include "/lib/materials/gbuffer.glsl"
#include "/lib/materials/vanilla.glsl"
#include "/lib/gi/grid.glsl"
#ifdef RAIN_WETNESS
layout({{RT_LIGHTMAP_FORMAT}}) uniform readonly image2D {{RT_LIGHTMAP_IMG}};
#endif
#ifdef USE_RSM_TEMPORAL
#include "/lib/gi/history.glsl"
layout(rgba16f) uniform writeonly image2D {{RT_GI_REPROJECTED_IMG}};
#endif

layout(rgba16f) uniform writeonly image2D {{RT_HALF_IMG}};
const vec2 workGroupsRender = vec2({{RT_HALF_SIZE_X}}, {{RT_HALF_SIZE_Y}});

void main()
{
    ivec2 p = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize({{RT_HALF_IMG}});
    if (any(greaterThanEqual(p, size))) return;
    ivec2 full = textureSize(depthtex0, 0);
    ivec2 tap = halfGridTap(p, size, full, GI_GRID_PHASE);
    float depth = texelFetch(depthtex0, tap, 0).r;
    vec4 result = vec4(0);
    vec4 history = vec4(0);
    if (depth < 1.0)
    {
        vec4 packedN = texelFetch({{RT_NORMAL}}, tap, 0);
        int id = decodeMaterialId(packedN);
        bool stable = usesTerrainHistory(id);
        vec2 uv = giSampleUV(tap, full, stable);
        int sampleFrame = 0;
        #ifdef USE_RSM_TEMPORAL
        if (stable) sampleFrame = frameCounter;
        #endif
        vec3 view = reconstructViewPosition(gbufferProjectionInverse, uv, depth);
        vec3 point = mat3(gbufferModelViewInverse) * view;
        vec3 normal = decodeSurfaceNormal(packedN);
        if (id == MAT_GRASS_BLADE && dot(normal, point) > 0.0) normal = -normal;
        // Puddle ripples affect the receiving cosine, not the voxel filter plane.
        vec3 geometricNormal = normal;
        #ifdef RAIN_WETNESS
        if (isOpaqueTerrain(id) && imageLoad({{RT_LIGHTMAP_IMG}}, tap).a > 1.0)
            geometricNormal = vec3(0, 1, 0);
        #endif
        vec3 bounce = rsmIrradiance(point, normal, geometricNormal, p, sampleFrame);
        result = vec4(guardHalf(bounce), min(-view.z, HALF_MAX));
        #ifdef USE_RSM_TEMPORAL
        if (frameBlock.temporal.z > 0.5 && stable && result.a < shadowDistance)
            history = reprojectGI(view, normal, size, full, frameCounter);
        #endif
    }
    #ifdef USE_RSM_TEMPORAL
    imageStore({{RT_GI_REPROJECTED_IMG}}, p, history);
    #endif
    imageStore({{RT_HALF_IMG}}, p, result);
}
#else
const ivec3 workGroups = ivec3(1, 1, 1);

void main()
{
}
#endif
