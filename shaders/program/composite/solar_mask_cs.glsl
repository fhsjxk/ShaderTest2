#include "/lib/universal/buffers.glsl"
#include "/lib/post/solar_visibility.glsl"

layout({{RT_CELESTIAL_FORMAT}}) uniform writeonly image2D {{RT_CELESTIAL_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = ivec3(64, 64, 1);

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    vec2 p = (vec2(pixel)+0.5)/256.0-1.0;
    vec4 value = vec4(0);
    if (dot(p,p) < 1.0)
    {
        // Alpha counts the full disc, including occluded and offscreen texels.
        value = vec4(sampleSolarDisc(p),1.0);
    }
    imageStore({{RT_CELESTIAL_IMG}},pixel+ivec2(512,0),value);
}
