// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/atmosphere/geometry.glsl"
#include "/lib/utility/projection.glsl"

uniform sampler2D sampler_transmit_lut;
uniform vec3 sunDirection;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;


layout(rgba16f) uniform image2D {{RT_SKY_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2({{RT_SKY_SIZE_X}}, {{RT_SKY_SIZE_Y}});

#if ATM_TEST_MODEL == 1
#include "/lib/atmosphere/reference/bruneton2008.glsl"
#elif ATM_TEST_MODEL == 2
#include "/lib/atmosphere/reference/bruneton2017.glsl"
#else
#include "/lib/atmosphere/scattering.glsl"
#endif

void main()
{
    #if defined(ATM_SKYVIEW) && ATM_TEST_MODEL == 0
    if (cameraAltitudeKm() < ATMOSPHERE_THICKNESS_KM) return;
    #endif

    ivec2 skyRes = imageSize({{RT_SKY_IMG}});
    ivec2 pixelCoord = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(pixelCoord, skyRes)))
    {
        return;
    }

    vec2 uv = (vec2(pixelCoord) + 0.5) / vec2(skyRes);
    vec3 viewRay = worldRayDirection(gbufferProjectionInverse,gbufferModelViewInverse,uv);

    #if ATM_TEST_MODEL == 1
    // ══════ TEST ONLY ══════
    vec3 sky = bn08Inscattering(normalize(sunDirection), viewRay,
                                cameraAltitudeKm());
    #elif ATM_TEST_MODEL == 2
    // ══════ TEST ONLY ══════
    vec3 sky = bn17Inscattering(normalize(sunDirection), viewRay,
                                cameraAltitudeKm());
    #else
    vec3 sky = skyRadiance(sampler_transmit_lut, normalize(sunDirection),
                           viewRay, cameraAltitudeKm());
    #endif
    imageStore({{RT_SKY_IMG}}, pixelCoord, vec4(guardHalf(sky), 1.0));
}
#endif
