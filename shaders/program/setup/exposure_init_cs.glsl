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
    frameBlock.lutUpdate = ivec4(0);
    frameBlock.lutMedium = vec4(0);
    #if defined(TAA_ENABLED) || defined(USE_RSM_TEMPORAL)
    frameBlock.historyState = ivec4(-1);
    frameBlock.temporal = vec4(0.0);
    frameBlock.sunDirection = vec4(0.0);
    #endif
}
#endif
