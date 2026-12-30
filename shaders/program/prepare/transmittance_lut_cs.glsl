#include "/lib/atmosphere/lut_integration.glsl"
#include "/lib/atmosphere/lut_update.glsl"
layout(rgba16f) uniform writeonly image2D img_transmit_lut;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = ivec3(16, 4, 1);

void main()
{
    ivec2 range = lutPhases(false);
    for (int phase = range.x; phase < range.y; ++phase)
    {
        ivec2 pixel = lutPixel(ivec2(gl_GlobalInvocationID.xy), phase);
        imageStore(img_transmit_lut, pixel, integrateTransmission(pixel));
    }
}
