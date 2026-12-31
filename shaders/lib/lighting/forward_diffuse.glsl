#ifndef LIGHTING_FORWARD_DIFFUSE
#define LIGHTING_FORWARD_DIFFUSE
#include "/lib/lighting/forward_layer.glsl"
#ifdef ATM_PER_PIXEL_LIGHT
uniform sampler2D sampler_transmit_lut;
#endif
// Do not sample the active depth attachment for contact shadows.
#define FORWARD_DEPTH_WRITE
#include "/lib/lighting/surface_light.glsl"
#undef FORWARD_DEPTH_WRITE

vec3 forwardDiffuse(vec3 srgb, vec3 n, vec2 lightmap, vec3 viewPosition, ivec2 pixel)
{
    vec3 offsetM = mat3(gbufferModelViewInverse) * viewPosition;
    vec3 L = frameBlock.directDirection.xyz;
    float cosine = saturate(dot(n, L));
    float solarOcclusion = 0.0;
    vec3 direct = vec3(0);
    if (cosine > 0.0)
    {
        vec3 incident = surfaceIrradiance(offsetM, L);
        direct = cosine * attenuateBeam(incident, viewPosition, n, lightmap.y, pixel, solarOcclusion);
    }
    vec3 sky = shadowedSkyIrradiance(skyDiffuseIrradiance(n), n, 0.0, solarOcclusion);
    return shadeForwardLayer(srgb, lightmap, sky, direct, offsetM);
}
#endif
