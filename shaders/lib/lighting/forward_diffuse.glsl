#ifndef LIGHTING_FORWARD_DIFFUSE
#define LIGHTING_FORWARD_DIFFUSE
#include "/lib/lighting/material.glsl"
#include "/lib/lighting/sky_sh.glsl"
#include "/lib/lighting/block_light.glsl"
// Do not sample the active depth attachment for contact shadows.
#define FORWARD_DEPTH_WRITE
#include "/lib/lighting/shadow.glsl"
#undef FORWARD_DEPTH_WRITE

vec3 forwardDiffuse(vec3 srgb, vec3 n, vec2 lightmap, vec3 viewPosition, ivec2 pixel) {
    vec3 E = lightmap.y*skyDiffuseIrradiance(n)+vec3(blockIrradiance(lightmap.x));
    float cosine = saturate(dot(n,frameBlock.directDirection.xyz));
    if (cosine > 0.0) {
        float visibility = directVisibility(viewPosition,n,lightmap.y,pixel);
        E += frameBlock.directIrradiance.rgb*(cosine*visibility);
    }
    return linearAlbedo(srgb)*INV_PI*E;
}
#endif
