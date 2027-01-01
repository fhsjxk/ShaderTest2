#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/scattering.glsl"
uniform vec3 sunDirection;
uniform sampler2D sampler_transmit_lut;
layout(rgba16f) uniform writeonly image2D img_skyview;
#ifdef RSM_GI
layout(rgba16f) uniform writeonly image2D {{RT_PLANET_IMG}};
#endif
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = {{IMG_SKYVIEW_WORKGROUPS}};

void main()
{
    ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
    int layer = pixel.y / SKY_SIZE.y;
    float h = skyAltitudeKm(layer);
    // Diffuse lighting needs the camera layer even with a screen-space sky.
    vec2 uv = vec2(pixel % SKY_SIZE)/vec2(SKY_SIZE-1);
    vec3 sun = normalize(sunDirection);
    vec3 v = skyViewDirection(uv,sun,h);
    vec3 planet;
    vec3 light = skyRadiance(sampler_transmit_lut, sun, v, h, planet);
    #ifdef RSM_GI
    // Only the camera layer below its geometric horizon contributes ground to SH.
    int row = pixel.y - SKY_SIZE.y - SKY_SIZE.y / 2;
    if (row >= 0) imageStore({{RT_PLANET_IMG}}, ivec2(pixel.x, row), vec4(guardHalf(planet), 1));
    #endif
    imageStore(img_skyview,pixel,vec4(guardHalf(light),1));
}
