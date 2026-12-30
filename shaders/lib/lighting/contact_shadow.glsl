#ifndef LIGHTING_CONTACT_SHADOW
#define LIGHTING_CONTACT_SHADOW
#include "/lib/universal/screen.glsl"
#include "/lib/utility/projection.glsl"
#include "/lib/universal/buffers.glsl"
#ifdef TAA_ENABLED
#include "/lib/materials/gbuffer.glsl"
#include "/lib/materials/vanilla.glsl"
#endif
uniform mat4 gbufferProjection;

// A short segment towards the active light, in view-space metres. Unknown
// samples (off screen, behind the eye or sky) contribute no occlusion.
float contactVisibility(vec3 position, vec3 normal, vec3 light, float jitter)
{
    const int STEPS = 8;
    const float STEP_M = SHADOW_CONTACT_LENGTH/float(STEPS);
    ivec2 size = textureSize(depthtex0,0);
    for (int i=0; i<STEPS; ++i)
    {
        float distanceM = (float(i)+0.5+0.5*jitter)*STEP_M;
        vec3 point = position + light*distanceM;
        vec4 clip = gbufferProjection*vec4(point,1.0);
        if (clip.w <= 0.0 || any(greaterThanEqual(abs(clip.xyz),vec3(clip.w)))) break;
        vec2 uv = clip.xy/clip.w*0.5+0.5;
        #ifdef TAA_ENABLED
        uv -= frameBlock.temporal.xy;
        #endif
        ivec2 pixel = clamp(ivec2(uv*vec2(size)),ivec2(0),size-1);
        float z = texelFetch(depthtex0,pixel,0).r;
        if (z >= 1.0) continue;
        vec2 centre = (vec2(pixel)+0.5)/vec2(size);
        #ifdef TAA_ENABLED
        int id = decodeMaterialId(texelFetch({{RT_NORMAL}},pixel,0));
        if (usesTerrainHistory(id)) centre += frameBlock.temporal.xy;
        #endif
        vec3 surface = reconstructViewPosition(gbufferProjectionInverse,centre,z);
        float gap = surface.z-point.z;
        // Reject the receiver itself and large jumps at depth discontinuities.
        if (gap > 0.0 && gap < STEP_M && dot(normal,surface-position) > STEP_M*0.05)
        {
            return smoothstep(0.65,1.0,distanceM/SHADOW_CONTACT_LENGTH);
        }
    }
    return 1.0;
}
#endif
