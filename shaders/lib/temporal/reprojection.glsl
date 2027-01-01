#ifndef TEMPORAL_REPROJECTION
#define TEMPORAL_REPROJECTION
#include "/lib/universal/buffers.glsl"
#include "/lib/utility/projection.glsl"
#ifndef UNIVERSAL_SCREEN
uniform mat4 gbufferProjectionInverse;
#endif
uniform mat4 gbufferPreviousProjection;

// The jittered sample represents the output pixel's centre. Reconstruct a
// centre ray at its linear depth to get motion without the sampling offsets.
// With a fixed pose and FOV, jitter alone produces zero velocity.
vec3 reprojectTerrain(vec2 uv, float depth)
{
    vec3 ray = viewRayVector(gbufferProjectionInverse,uv);
    vec3 current = ray * (depth / max(-ray.z,EPS));
    vec4 previous = frameBlock.previousViewFromView * vec4(current,1.0);
    vec4 clip = gbufferPreviousProjection * previous;
    if (clip.w <= 0.0 || abs(clip.z) >= clip.w) return vec3(0);
    return vec3(0.5 * (clip.xy / clip.w) + 0.5, -previous.z);
}

bool validTerrainProjection(vec3 previous)
{
    return previous.z > 0.0 && all(greaterThanEqual(previous.xy,vec2(0)))
                            && all(lessThan(previous.xy,vec2(1)));
}
#endif
