#ifndef GI_RSM_SAMPLING
#define GI_RSM_SAMPLING
#include "/lib/universal/screen.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/lighting/shadow_projection.glsl"
#include "/lib/lighting/environment_map.glsl"
#include "/lib/utility/noise.glsl"
#include "/lib/utility/sampling.glsl"
uniform sampler2D shadowtex1;
uniform sampler2D stbnTex;
uniform sampler2D shadowcolor0;
uniform sampler2D shadowcolor1;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform mat4 shadowProjectionInverse;

// The shadow projection is orthographic. Sample in light-plane metres and
// invert the radial warp at the actual texel centre before measuring distance.
vec3 rsmOffsetM(ivec2 texel, vec2 texelSize, float depth, vec3 receiverNdc)
{
    vec2 warped = (vec2(texel) + 0.5) * (2.0 * texelSize) - 1.0;
    float divisor = 1.0 - (1.0 - SHADOW_CENTER_SCALE) * length(warped);
    vec2 plane = warped * (SHADOW_CENTER_SCALE / max(divisor, EPS));
    vec3 delta = vec3(plane, depth * 2.0 - 1.0) - receiverNdc;
    return transpose(mat3(shadowModelView)) * (mat3(shadowProjectionInverse) * delta);
}

float rsmFarWeight(float distanceM)
{
    return smoothstep(8.0, 12.0, distanceM);
}

struct RSMDisk
{
    vec2 axis;
    float area;
    float core2;
    float logStep;
};

RSMDisk makeRSMDisk(vec2 jitter, float radius, float core, int count)
{
    float angle = 2.0 * PI * jitter.x;
    float core2 = core * core;
    float stepLog = log(1.0 + radius * radius / core2) / float(count);
    return RSMDisk(vec2(cos(angle), sin(angle)), core2 * exp(stepLog * jitter.y), core2, stepLog);
}

// Log-area stratification. Projected area cancels the incidence cosine,
// and the inverse PDF's pi cancels the Lambertian normalization.
vec3 nextRSMSample(inout RSMDisk disk)
{
    const vec2 turn = vec2(cos(GOLDEN_ANGLE), sin(GOLDEN_ANGLE));
    vec2 offset = disk.axis * sqrt(max(disk.area - disk.core2, 0.0));
    float weight = disk.logStep * disk.area;
    disk.area *= exp(disk.logStep);
    disk.axis = mat2(turn, -turn.y, turn.x) * disk.axis;
    return vec3(offset, weight);
}

bool fetchRSM(vec3 receiver, vec2 offset, vec2 size, out ivec2 texel, out vec3 delta)
{
    vec2 plane = receiver.xy + mat2(shadowProjection) * offset;
    if (dot(plane, plane) >= 1.0) return false;
    vec2 uv = 0.5 + 0.5 * plane / shadowDivisor(plane);
    texel = ivec2(min(uv * size, size - 1.0));
    float depth = texelFetch(shadowtex1, texel, 0).r;
    if (depth >= 1.0) return false;
    delta = rsmOffsetM(texel, 1.0 / size, depth, receiver);
    return true;
}
#endif
