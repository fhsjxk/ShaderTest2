#include "/lib/atmosphere/lut_integration.glsl"
#include "/lib/atmosphere/lut_update.glsl"
uniform sampler2D sampler_transmit_lut;
layout(rgba16f) uniform writeonly image2D img_multiscat;
layout(local_size_x = 32, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(32, 32, 1);

shared ScatterIntegral partial[32];

void main()
{
    #ifdef ATM_MULTISCATTERING
    // One group owns both layers of one texel. All lanes take the same exit.
    ivec2 pixel = ivec2(gl_WorkGroupID.xy);
    ivec2 range = lutPhases(true);
    int phase = (pixel.x & 1) + 2*(pixel.y & 1);
    if (phase < range.x || phase >= range.y) return;

    const ivec2 size = ivec2({{IMG_MULTISCAT_SIZE_X}}, {{IMG_MULTISCAT_SIZE_Y}}/2);
    vec2 uv = vec2(pixel)/vec2(size-1);
    int lane = int(gl_LocalInvocationIndex);
    partial[lane] = integrateScatterDirection(sampler_transmit_lut, uv, lane);
    barrier();
    for (int stride = 16; stride > 0; stride >>= 1)
    {
        if (lane < stride)
        {
            partial[lane].L  += partial[lane+stride].L;
            partial[lane].F  += partial[lane+stride].F;
            partial[lane].La += partial[lane+stride].La;
            partial[lane].Fa += partial[lane+stride].Fa;
        }
        barrier();
    }
    if (lane != 0) return;

    // Half the original directions and half the denominator floor.
    ScatterIntegral sum = partial[0];
    imageStore(img_multiscat,pixel,sum.L/max(vec4(0.0005),32.0-sum.F));
    imageStore(img_multiscat,pixel+ivec2(0,size.y),sum.La/max(vec4(0.0005),32.0-sum.Fa));
    #endif
}
