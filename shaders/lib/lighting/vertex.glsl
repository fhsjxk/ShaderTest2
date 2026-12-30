#ifndef LIGHTING_VERTEX
#define LIGHTING_VERTEX
#include "/lib/atmosphere/constants.glsl"

// C15.rg contain RGB transmission factors (three 10-bit channels each).
// Use sqrt(1-T) to preserve changes close to vacuum. C15.ba hold HDR SH
// irradiance in binary16. Interpolation takes place before encoding.
// The upper half of A is unused by SH. A cleared or missing attachment
// must never decode as valid transmission or sky irradiance.
const uint VERTEX_LIGHT_TAG = 0x56A10000u;

uint encodeTransmission(vec3 t)
{
    uvec3 q = uvec3(round(sqrt(1.0-saturate(t))*1023.0));
    return q.x | (q.y << 10) | (q.z << 20);
}

vec3 decodeTransmission(uint packedValue)
{
    vec3 q = vec3((uvec3(packedValue) >> uvec3(0,10,20)) & 1023u) / 1023.0;
    return 1.0 - q*q;
}

#ifdef GBUFFER_TERRAIN
#ifdef SHADER_VERT
out
#else
in
#endif
VertexLighting
{
    #ifdef VERTEX_LIGHT_TRANSMISSION
    vec3 light;
    #endif
    #ifdef VERTEX_VIEW_TRANSMISSION
    vec3 view;
    #endif
    #ifdef VERTEX_SKY_DIFFUSE
    vec3 sky;
    #endif
} vertexLighting;

#ifdef SHADER_VERT
#include "/lib/universal/buffers.glsl"
#ifdef VERTEX_LIGHT_TRANSMISSION
#include "/lib/atmosphere/transmittance.glsl"
uniform sampler2D sampler_transmit_lut;
#endif
#ifdef VERTEX_VIEW_TRANSMISSION
#include "/lib/atmosphere/optical_path.glsl"
#endif
#ifdef VERTEX_SKY_DIFFUSE
#include "/lib/lighting/sky_sh.glsl"
#endif
void evaluateVertexLighting(vec3 offsetM, vec3 normal)
{
    #ifdef VERTEX_LIGHT_TRANSMISSION
    vec3 beamRGB = surfaceBeam(sampler_transmit_lut,offsetM,frameBlock.directDirection.xyz);
    vertexLighting.light = beamRGB / projectLight(vec4(1));
    #endif
    #ifdef VERTEX_VIEW_TRANSMISSION
    float h = sceneAltitudeKm();
    float d = length(offsetM);
    vec3 ray = offsetM / max(d,EPS);
    vertexLighting.view = viewTransmission(h,ray,sceneAirInterval(h,ray.y),d*ATM_KM_PER_BLOCK);
    #endif
    #ifdef VERTEX_SKY_DIFFUSE
    vertexLighting.sky = skyDiffuseIrradiance(normal);
    #endif
}
#else
uvec4 packVertexLighting()
{
    uvec4 data = uvec4(0);
    #ifdef VERTEX_LIGHT_TRANSMISSION
    data.r = encodeTransmission(vertexLighting.light);
    #endif
    #ifdef VERTEX_VIEW_TRANSMISSION
    data.g = encodeTransmission(vertexLighting.view);
    #endif
    #ifdef VERTEX_SKY_DIFFUSE
    data.b = packHalf2x16(vertexLighting.sky.rg);
    data.a = packHalf2x16(vec2(vertexLighting.sky.b,0));
    #endif
    data.a |= VERTEX_LIGHT_TAG;
    return data;
}
#endif
#endif
#endif
