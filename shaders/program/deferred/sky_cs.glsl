// ══════ TEST ONLY: reference model selection ══════
// Two self-contained brute-force reference models, used to validate the pack's own
// atmospheric model. Both are single scattering only and use no LUTs anywhere: the
// sun leg is a second, nested ray march. See lib/atmosphere/reference/.
//
//   0  production  computeInscattering()  (transmittance LUT, the shipping sky)
//   1  BN08        Bruneton & Neyret 2008  (physical set, no ozone)
//   2  BN17        Bruneton 2017           (Hillaire 2020's Earth parameters, ozone)
#define SKY_TEST_MODEL 0

// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/atmosphere/all.glsl"

uniform sampler2D depthtex0;
uniform sampler2D sampler_transmit_lut;
uniform vec3 sunDirection;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjectionInverse;
uniform float viewWidth;
uniform float viewHeight;

layout(rgba16f) uniform writeonly image2D img_sky;
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2({{IMG_SKY_SIZE_X}}, {{IMG_SKY_SIZE_Y}});

bool tileHasSky(ivec2 tileMin, ivec2 tileMax)
{
    for (int y = tileMin.y; y <= tileMax.y; y++)
    {
        for (int x = tileMin.x; x <= tileMax.x; x++)
        {
            float depth = texelFetch(depthtex0, ivec2(x, y), 0).r;
            if (depth >= 1.0)
            {
                return true;
            }
        }
    }

    return false;
}

#include "/lib/atmosphere/reference/bruneton2008.glsl"
#include "/lib/atmosphere/reference/bruneton2017.glsl"

void main()
{
    ivec2 fullRes = ivec2(viewWidth, viewHeight);
    ivec2 skyRes = max(ivec2(1), (fullRes + ivec2(7)) / 8);
    ivec2 pixelCoord = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(pixelCoord, skyRes)))
    {
        return;
    }

    ivec2 tileMin = pixelCoord * 8;
    ivec2 tileMax = min(tileMin + ivec2(7), fullRes - ivec2(1));

    if (!tileHasSky(tileMin, tileMax))
    {
        imageStore(img_sky, pixelCoord, vec4(0.0));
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
    vec34 sky = computeInscattering(sampler_transmit_lut, sunDirection, normalize(viewRay), cameraAltitudeKm());
    #ifdef ENABLE_SPECTRAL
    sky.rgb = rgbFromSpectral(sky);
    #endif
    #endif
    imageStore(img_sky, pixelCoord, vec4(sky.rgb, 1.0));
}
#endif
