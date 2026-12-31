#ifndef LIGHTING_SHADOW
#define LIGHTING_SHADOW
#include "/lib/universal/screen.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/lighting/shadow_filter.glsl"
#if defined(SHADOW_CONTACT) && !defined(FORWARD_DEPTH_WRITE)
#include "/lib/lighting/contact_shadow.glsl"
#endif
#include "/lib/utility/noise.glsl"
struct ShadowVisibility
{
    float direct;
    float mappedOcclusion;
};

// Outside the mapped region, sky access is the only available occlusion
// signal. Fade the last 10% to avoid a hard cutoff at the caster distance.
ShadowVisibility directVisibility(vec3 viewPosition, vec3 worldNormal, float skylight, ivec2 pixel)
{
    vec4 feet = gbufferModelViewInverse*vec4(viewPosition,1.0);
    vec4 clip = shadowProjection*(shadowModelView*feet);
    vec3 ndc = clip.xyz/clip.w;
    float extent = max(length(viewPosition)/shadowDistance,max(length(ndc.xy),abs(ndc.z)));
    float coverage = 1.0-smoothstep(0.9,1.0,extent);
    float noise = interleavedGradientNoise(vec2(pixel)+0.5);
    float mappedOcclusion = 0.0;
    float visibility = skylight;
    if (coverage > 0.0)
    {
        ShadowReceiver r = shadowReceiver(clip,worldNormal);
        float mapped = filteredShadow(r,2.0*PI*noise,frameBlock.directDirection.w);
        mappedOcclusion = coverage * (1.0 - mapped);
        visibility = mix(skylight,mapped,coverage);
    }
#if defined(SHADOW_CONTACT) && !defined(FORWARD_DEPTH_WRITE)
    if (visibility > 0.0)
    {
        mat3 toView = transpose(mat3(gbufferModelViewInverse));
        float contact = contactVisibility(viewPosition,toView*worldNormal,
                                          toView*frameBlock.directDirection.xyz,noise);
        visibility = min(visibility,contact);
    }
#endif
    return ShadowVisibility(visibility, mappedOcclusion);
}
#endif
