#include "/lib/volume/reconstruction.glsl"
#ifdef TAA_ENABLED
#include "/lib/volume/history.glsl"
uniform sampler2D sampler_taa_even;
uniform sampler2D sampler_taa_odd;
#endif

layout({{RT_HDR_FORMAT}}) uniform image2D {{RT_HDR_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize({{RT_HDR_IMG}});
    if (any(greaterThanEqual(pixel,size))) return;
    #if TRANSPARENCY_VIEW > 0
    return;
    #endif
    vec2 uv = (vec2(pixel)+0.5)/vec2(size);
    VolumeEstimate estimate = reconstructVolume(pixel,uv,size);
    #ifdef TAA_ENABLED
    vec4 signal = accumulateVolume(uv,size,estimate);
    saveVolume(pixel,signal,estimate.guide);
    vec4 scene = (frameCounter & 1) == 0 ? texelFetch(sampler_taa_even,pixel,0)
                                         : texelFetch(sampler_taa_odd,pixel,0);
    #else
    vec4 signal = estimate.signal;
    vec4 scene = imageLoad({{RT_HDR_IMG}},pixel);
    #endif
    imageStore({{RT_HDR_IMG}},pixel,vec4(guardHalf(signal.rgb+signal.a*scene.rgb),scene.a));
}
