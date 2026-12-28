#ifndef LIGHTING_SHADOW
#define LIGHTING_SHADOW
#include "/lib/universal/screen.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/lighting/shadow_filter.glsl"
#ifdef SHADOW_CONTACT
#include "/lib/lighting/contact_shadow.glsl"
#endif
// Stable interleaved gradient noise rotates the disc without another texture.
float shadowJitter(ivec2 pixel) {
    return fract(52.9829189*fract(dot(vec2(pixel)+0.5,vec2(0.06711056,0.00583715))));
}

// Outside the mapped region, sky access is the only available occlusion
// signal. Fade the last 10% to avoid a hard cutoff at the caster distance.
float directVisibility(vec3 viewPosition, vec3 worldNormal, float skylight, ivec2 pixel) {
    vec4 feet = gbufferModelViewInverse*vec4(viewPosition,1.0);
    vec4 clip = shadowProjection*(shadowModelView*feet);
    vec3 ndc = clip.xyz/clip.w;
    float extent = max(length(viewPosition)/shadowDistance,max(length(ndc.xy),abs(ndc.z)));
    float coverage = 1.0-smoothstep(0.9,1.0,extent);
    float noise = shadowJitter(pixel);
    float visibility = skylight;
    if (coverage > 0.0) {
        ShadowReceiver r = shadowReceiver(clip,worldNormal);
        float mapped = filteredShadow(r,2.0*PI*noise,frameBlock.directDirection.w);
        visibility = mix(skylight,mapped,coverage);
    }
#ifdef SHADOW_CONTACT
    if (visibility > 0.0) {
        mat3 toView = transpose(mat3(gbufferModelViewInverse));
        float contact = contactVisibility(viewPosition,toView*worldNormal,
                                          toView*frameBlock.directDirection.xyz,noise);
        visibility = min(visibility,contact);
    }
#endif
    return visibility;
}
#endif
