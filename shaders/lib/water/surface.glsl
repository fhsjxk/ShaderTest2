#ifndef WATER_SURFACE
#define WATER_SURFACE
#include "/lib/water/medium.glsl"
#include "/lib/volume/interface.glsl"
#include "/lib/water/reflection.glsl"
#include "/lib/lighting/environment_map.glsl"
#ifdef WATER_WAVE_PROTOTYPE
#include "/lib/water/waves_prototype.glsl"
#endif
#include "/lib/atmosphere/aerial.glsl"

uniform sampler2D sampler_opaque;
uniform sampler2D {{RT_DIRECT_SHARE}};
uniform sampler2D {{RT_FROXEL}};
uniform int isEyeInWater;

AerialTransport waterAirPath(vec2 uv, vec3 ray, float metres)
{
    vec2 interval = sceneAirInterval(sceneAltitudeKm(),ray.y);
    return sampleAerial({{RT_FROXEL}},uv,interval,ray.y,metres*ATM_KM_PER_BLOCK);
}

// Remove the virtual air column between a submerged eye and the exit.
// A nearly opaque channel has no stable inverse.
vec3 beyondExit(vec4 background, vec2 uv, vec3 ray, float distanceM)
{
    if (background.a == 0.0) return background.rgb;
    AerialTransport nearAir = waterAirPath(uv,ray,distanceM);
    AerialTransport farAir = waterAirPath(uv,ray,max(background.a,distanceM));
    vec3 full = applyAerialPerspective(farAir,background.rgb);
    return max(full-nearAir.single-nearAir.multiple,vec3(0))/max(nearAir.transmission,vec3(1e-4));
}

vec3 shadeWater(ivec2 pixel, vec3 position, vec3 normal, vec3 tint, int layer, float skylight, out vec4 waterPath)
{
    vec4 background = texelFetch(sampler_opaque,pixel,0);
    vec2 uv = (vec2(pixel)+0.5)/vec2(textureSize(sampler_opaque,0));
    float distanceM = max(length(position),EPS);
    vec3 ray = position/distanceM;
    bool submerged = isEyeInWater == 1;
    vec3 geometricNormal = faceforward(normal,ray,normal);
    #ifdef WATER_WAVE_PROTOTYPE
    normal = prototypeWaveNormal(position,normal);
    #endif
    float F = waterFresnel(saturate(abs(dot(normal,ray))),submerged);
    waterPath = encodeWaterPath(distanceM, tint, 1.0 - F);
    vec3 reflected = reflect(ray,normal);
    // Normal-only waves have no displaced surface to intersect. Fold rays
    // that point through the interface back into the incident medium.
    reflected -= 2.0*min(dot(reflected,geometricNormal),0.0)*geometricNormal;
    vec3 absorption = waterAbsorption(tint);
    vec3 reflection = vec3(0);
    #ifdef WATER_SSR
    float confidence;
    vec4 hit = traceWaterReflection(sampler_opaque, position, reflected, confidence);
    if (confidence < 1.0 && !submerged)
    {
        reflection = skyReflectionWeight(skylight) * reflectedSky(reflected, layer);
    }
    if (confidence > 0.0)
    {
        vec3 radiance = submerged ? hit.rgb * waterTransmission(absorption, hit.a) : hit.rgb;
        reflection = mix(reflection, radiance, confidence);
    }
    #else
    if (!submerged) reflection = skyReflectionWeight(skylight) * reflectedSky(reflected, layer);
    #endif

    // Single continuous water segment, no displaced transmission UVs.
    if (submerged)
    {
        vec3 transmitted = F == 1.0 ? vec3(0) : beyondExit(background,uv,ray,distanceM);
        return waterSegment(vec3(0),ray,distanceM,position.y,absorption,
                            mix(transmitted,reflection,F),vec3(0));
    }
    // No bottom: use the optically thick limit.
    bool finiteBottom = background.a > 0.0;
    float pathM = finiteBottom ? max(background.a-distanceM,0.0) : HALF_MAX;
    vec3 surface = finiteBottom ? background.rgb : vec3(0);
    float share = texelFetch({{RT_DIRECT_SHARE}},pixel,0).r;
    vec3 bottom = waterSegment(position,ray,pathM,position.y,absorption,surface,
                               surface*share);
    return applyAerialPerspective(waterAirPath(uv,ray,distanceM),mix(bottom,reflection,F));
}
#endif
