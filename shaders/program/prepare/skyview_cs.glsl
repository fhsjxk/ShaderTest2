// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/atmosphere/all.glsl"

uniform vec3 sunDirection;
uniform sampler2D sampler_transmit_lut;

// Lat-long sky-view LUT: 360° azimuth × (ground band + sky) elevation.
layout(rgba16f) uniform writeonly image2D img_skyview;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const ivec3 workGroups = ivec3({{IMG_SKYVIEW_SIZE_X}} / 8, {{IMG_SKYVIEW_SIZE_Y}} / 8, 1);
const ivec2 SKYVIEW_SIZE = ivec2({{IMG_SKYVIEW_SIZE_X}}, {{IMG_SKYVIEW_SIZE_Y}});

void main()
{
    ivec2 pixelCoordinate = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(pixelCoordinate, SKYVIEW_SIZE)))
    {
        return;
    }

    vec2 uv = (vec2(pixelCoordinate) + 0.5) / vec2(SKYVIEW_SIZE);

    vec3 rayDir = skyViewDirection(uv);

    vec34 inscatter = computeInscattering(sampler_transmit_lut, sunDirection, rayDir, MIN_ALTITUDE_KM);

    #ifdef ENABLE_SPECTRAL
    vec3 color = rgbFromSpectral(inscatter);
    #else
    vec3 color = inscatter.rgb;
    #endif

    vec34 trans = transmittanceFromLUT(sampler_transmit_lut, PLANET_RADIUS_KM + MIN_ALTITUDE_KM, clamp(rayDir.y, -1.0, 1.0));
    #ifdef ENABLE_SPECTRAL
    trans.rgb = rgbFromSpectral(trans) * 0.2;
    #endif

    color += sunDiscMask(dot(rayDir, normalize(sunDirection))) * SUN_DISC_RENDER_RADIANCE * trans.rgb;

    imageStore(img_skyview, pixelCoordinate, vec4(color, 1.0));
}
#endif
