// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/atmosphere/geometry.glsl"

uniform sampler2D sampler_transmit_lut;
uniform vec3 sunDirection;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;


layout(rgba16f) uniform image2D img_sky;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2({{IMG_SKY_SIZE_X}}, {{IMG_SKY_SIZE_Y}});

#if SKY_TEST_MODEL == 1
#include "/lib/atmosphere/reference/bruneton2008.glsl"
#elif SKY_TEST_MODEL == 2
#include "/lib/atmosphere/reference/bruneton2017.glsl"
#else
#include "/lib/atmosphere/scattering.glsl"
#endif

void main()
{
    #if defined(ATM_SKYVIEW) && SKY_TEST_MODEL == 0
    if (cameraAltitudeKm() < ATMOSPHERE_THICKNESS_KM) return;
    #endif

    ivec2 skyRes = imageSize(img_sky);
    ivec2 pixelCoord = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(pixelCoord, skyRes)))
    {
        return;
    }

    vec2 uv = (vec2(pixelCoord) + 0.5) / vec2(skyRes);
    vec3 clipPos = vec3(uv * 2.0 - 1.0, 1.0);
    vec3 viewPos = (gbufferProjectionInverse * vec4(clipPos, 1.0)).xyz;
    vec3 viewRay = mat3(gbufferModelViewInverse) * viewPos;

    #if SKY_TEST_MODEL == 1
    // ══════ TEST ONLY ══════
    vec3 sky = bn08Inscattering(normalize(sunDirection), normalize(viewRay),
                                cameraAltitudeKm());
    #elif SKY_TEST_MODEL == 2
    // ══════ TEST ONLY ══════
    vec3 sky = bn17Inscattering(normalize(sunDirection), normalize(viewRay),
                                cameraAltitudeKm());
    #else
    vec3 sky = skyRadiance(sampler_transmit_lut, normalize(sunDirection),
                           normalize(viewRay), cameraAltitudeKm());
    #endif
    imageStore(img_sky, pixelCoord, vec4(guardHalf(sky), 1.0));
}
#endif
