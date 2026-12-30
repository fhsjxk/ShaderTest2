#ifndef WATER_MEDIUM
#define WATER_MEDIUM
#include "/lib/water/optics.glsl"
#include "/lib/water/caustics.glsl"
#include "/lib/universal/buffers.glsl"

#include "/lib/water/depth.glsl"
vec3 waterSegment(vec3 start, vec3 ray, float metres, float surfaceY,
                  vec3 absorption, vec3 background, vec3 direct)
{
    if (metres <= 0.0) return background;
    vec3 L = frameBlock.directDirection.xyz;
    vec3 light = waterLightDirection(L);
    float entry = 1.0-waterFresnel(saturate(L.y),false);
    vec3 extinction = absorption+WATER_SCATTERING;
    vec3 endpoint = start+ray*metres;
    float depthM = waterDepthAt(endpoint,surfaceY);
    vec3 beamT = entry*exp(-extinction*(depthM/light.y));
    #ifdef WATER_CAUSTICS
    if (any(greaterThan(direct,vec3(0))))
        beamT *= bottomCaustic(endpoint,depthM,light);
    #endif
    return max(background-direct+direct*beamT,vec3(0))*exp(-extinction*metres);
}
#endif
