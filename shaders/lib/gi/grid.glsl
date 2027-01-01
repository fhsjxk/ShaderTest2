#ifndef GI_GRID
#define GI_GRID
#include "/lib/temporal/half_grid.glsl"
#include "/lib/universal/screen.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/utility/projection.glsl"

// Fixed bottom-corner sample in every 2x2 footprint. Only the light-space
// RSM pattern rotates, so a stationary surface retains a stable history tap.
const int GI_GRID_PHASE = 2;

vec2 giSampleUV(ivec2 pixel, ivec2 full, bool stable)
{
    vec2 uv = (vec2(pixel) + 0.5) / vec2(full);
    #ifdef TAA_ENABLED
    if (stable) uv += frameBlock.temporal.xy;
    #endif
    return uv;
}

vec3 giViewPosition(vec2 uv, float depth)
{
    vec3 ray = viewRayVector(gbufferProjectionInverse, uv);
    return ray * (depth / max(-ray.z, EPS));
}

// Allow for FP16 view-depth quantization without accepting the next block.
float giPlaneWeight(float planeDistanceM, float viewDepth)
{
    float tolerance = min(0.35, 0.04 + 0.0015 * viewDepth);
    return 1.0 - smoothstep(0.25 * tolerance, tolerance, abs(planeDistanceM));
}

// Position and normal are in view space. A grazing neighbour may be much
// farther along its ray and still lie exactly on the receiver's plane.
float giSpatialWeight(vec3 position, vec3 viewNormal, vec2 tapUV, float tapDepth)
{
    vec3 delta = giViewPosition(tapUV, tapDepth) - position;
    float plane = giPlaneWeight(dot(viewNormal, delta), -position.z);
    // Softly limit the span along the plane near a silhouette.
    float span = 0.5 + 0.025 * -position.z;
    return plane * (span * span) / (span * span + dot(delta, delta));
}
#endif
