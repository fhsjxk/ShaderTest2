#include "/lib/volume/integration.glsl"

layout(rgba16f) uniform writeonly image2D {{RT_HALF_IMG}};
layout(rg16f) uniform writeonly image2D {{RT_VOLUME_GUIDE_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2({{RT_HALF_SIZE_X}}, {{RT_HALF_SIZE_Y}});

void main() {
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize({{RT_HALF_IMG}});
    if (any(greaterThanEqual(pixel,size))) return;
    #if TRANSPARENCY_VIEW > 0
    imageStore({{RT_HALF_IMG}},pixel,vec4(0,0,0,1));
    imageStore({{RT_VOLUME_GUIDE_IMG}},pixel,vec4(0));
    #else
    ivec2 full = textureSize(sampler_opaque,0);
    ivec2 tap = halfGridTap(pixel,size,full,frameCounter);
    vec2 uv = (vec2(tap)+0.5)/vec2(full);
    vec2 guide;
    vec4 signal = integrateVolume(tap,uv,volumeJitter(pixel),guide);
    imageStore({{RT_HALF_IMG}},pixel,clamp(signal,-HALF_MAX,HALF_MAX));
    imageStore({{RT_VOLUME_GUIDE_IMG}},pixel,vec4(guide,0,0));
    #endif
}
