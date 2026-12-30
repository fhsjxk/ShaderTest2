#include "/lib/universal/buffers.glsl"
#include "/lib/celestial/lunar_surface.glsl"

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
        vec3 moon = frameBlock.moonDirection.xyz;
        mat3 basis = lunarBasis(moon);
        vec2 q = p*MOON_SIN_RADIUS;
        vec3 V = basis*vec3(-q,sqrt(1.0-dot(q,q)));
        vec3 surface = lunarSurface(p,basis,V,frameBlock.sunDirection.xyz);
        value = vec4(surface*SUN_IRRADIANCE,1.0);
    }
    imageStore({{RT_CELESTIAL_IMG}},pixel,value);
}
