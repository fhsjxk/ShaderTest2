#ifndef ATMOSPHERE_SURFACE_PATH
#define ATMOSPHERE_SURFACE_PATH
#include "/lib/atmosphere/aerial.glsl"
#ifdef ATM_PER_PIXEL_VIEW
#include "/lib/atmosphere/optical_path.glsl"
#endif

// Camera-relative world ray, unit length. Scattering always comes from
// the Froxel atlas. Only opaque terrain can supply vertex transmission.
AerialTransport surfaceAirPath(sampler2D atlas, vec2 uv, vec3 ray, float metres,
                               bool hasVertexTransmission, vec3 vertexTransmission)
{
    float h = sceneAltitudeKm();
    float distanceKm = metres * ATM_KM_PER_BLOCK;
    vec2 interval = sceneAirInterval(h, ray.y);
    AerialTransport air = sampleAerial(atlas, uv, interval, ray.y, distanceKm);
    if (hasVertexTransmission) air.transmission = vertexTransmission;
    #ifdef ATM_PER_PIXEL_VIEW
    else air.transmission = viewTransmission(h, ray, interval, distanceKm);
    #endif
    return air;
}

AerialTransport surfaceAirPath(sampler2D atlas, vec2 uv, vec3 ray, float metres)
{
    return surfaceAirPath(atlas, uv, ray, metres, false, vec3(1));
}
#endif
