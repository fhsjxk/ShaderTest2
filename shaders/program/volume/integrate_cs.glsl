#include "/lib/volume/integration.glsl"

layout(rgba16f) uniform writeonly image2D img_volume;
layout(rg16f) uniform writeonly image2D img_volume_guide;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2({{IMG_VOLUME_SIZE_X}}, {{IMG_VOLUME_SIZE_Y}});

void main() {
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    ivec2 size = imageSize(img_volume);
    if (any(greaterThanEqual(pixel,size))) return;
    #if TRANSPARENCY_VIEW > 0
    imageStore(img_volume,pixel,vec4(0,0,0,1));
    imageStore(img_volume_guide,pixel,vec4(0));
    #else
    ivec2 full = textureSize(sampler_opaque,0);
    vec2 samplePos = (vec2(pixel)+0.5)*vec2(full)/vec2(size) + volumeOffset();
    ivec2 tap = clamp(ivec2(samplePos),ivec2(0),full-1);
    vec2 uv = (vec2(tap)+0.5)/vec2(full);
    vec2 guide;
    vec4 signal = integrateVolume(tap,uv,volumeJitter(pixel),guide);
    imageStore(img_volume,pixel,clamp(signal,-HALF_MAX,HALF_MAX));
    imageStore(img_volume_guide,pixel,vec4(guide,0,0));
    #endif
}
