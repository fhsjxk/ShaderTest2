#ifndef GI_FAR_RSM
#define GI_FAR_RSM
#include "/lib/gi/probes.glsl"
#include "/lib/gi/rsm_sampling.glsl"

const int FAR_RSM_SAMPLES = 128;
const float FAR_RSM_RADIUS_M = 64.0;
const float FAR_RSM_REFLECTANCE = 0.25;

// Only probe updates walk the occupancy field. Leave the emitting cell out.
bool probeOccluded(vec3 start, vec3 direction, float distanceM)
{
    for (float t = 0.75; t < distanceM - 0.75; t += 0.875)
    {
        ivec3 cell = ivec3(floor(start + direction * t));
        if (!insideGIOccupancy(cell)) break;
        if (giOccupied(cell)) return true;
    }
    return false;
}

void integrateProbe(vec3 position, vec2 jitter, out vec3 positive, out vec3 negative)
{
    positive = negative = vec3(0);
    vec3 feet = position + gbufferModelViewInverse[3].xyz;
    vec3 receiver = (shadowProjection * (shadowModelView * vec4(feet, 1.0))).xyz;
    vec2 size = vec2(textureSize(shadowtex1, 0));
    RSMDisk disk = makeRSMDisk(jitter, FAR_RSM_RADIUS_M, 8.0, FAR_RSM_SAMPLES);
    for (int i = 0; i < FAR_RSM_SAMPLES; ++i)
    {
        vec3 point = nextRSMSample(disk);
        ivec2 texel;
        vec3 delta;
        if (!fetchRSM(receiver, point.xy, size, texel, delta)) continue;
        float d = length(delta);
        float weight = rsmFarWeight(d) * (1.0 - smoothstep(56.0, FAR_RSM_RADIUS_M, d));
        if (weight <= 0.0 || texelFetch(shadowcolor0, texel, 0).a < 0.5) continue;
        vec3 L = delta / d;
        vec3 n = decodeOctahedron(texelFetch(shadowcolor1, texel, 0).rg * 2.0 - 1.0);
        float emit = -dot(n, L);
        if (emit <= 0.0 || dot(n, frameBlock.directDirection.xyz) <= 0.0) continue;
        if (probeOccluded(position + cameraPositionFract, L, d)) continue;
        vec3 flux = L * (FAR_RSM_REFLECTANCE * point.z * emit * weight / (d * d));
        positive += max(flux, vec3(0));
        negative += max(-flux, vec3(0));
    }
}
#endif
