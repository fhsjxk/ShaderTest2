#ifndef LIGHTING_FORWARD_LAYER
#define LIGHTING_FORWARD_LAYER
#include "/lib/lighting/lightmap.glsl"
#include "/lib/lighting/sky_sh.glsl"
#include "/lib/lighting/block_light.glsl"
#include "/lib/utility/color.glsl"
#include "/lib/atmosphere/surface_path.glsl"

#include "/lib/lighting/forward_bindings.glsl"

// Alpha blends this layer over a background that already contains air.
// Do not apply an air column to submerged eyes without an exit depth.
vec3 shadeForwardLayer(vec3 srgb, vec2 lightmap, vec3 sky, vec3 direct, vec3 offsetM)
{
    vec3 environment = skyDiffuseWeight(lightmap.y) * sky + vec3(blockIrradiance(lightmap.x));
    vec3 color = srgbToLinear(srgb) * INV_PI * (direct + environment);
    float distanceM = length(offsetM);
    if (isEyeInWater == 1 || distanceM <= EPS) return color;
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    AerialTransport air = surfaceAirPath({{RT_FROXEL}}, uv, offsetM / distanceM, distanceM);
    return applyAerialPerspective(air, color);
}
#endif
