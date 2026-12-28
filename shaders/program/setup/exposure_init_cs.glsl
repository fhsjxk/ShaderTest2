// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/prelude.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/post/exposure.glsl"

layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

void main()
{
    exposureBlock.exposure = exp2(EXPOSURE_EV);
    exposureBlock.flareR = 0.0;
    exposureBlock.flareG = 0.0;
    exposureBlock.flareB = 0.0;
    #ifdef ENABLE_TAA
    frameBlock.historyState = ivec4(-1);
    frameBlock.temporal = vec4(0.0);
    frameBlock.sunDirection = vec4(0.0);
    #endif
}
#endif
