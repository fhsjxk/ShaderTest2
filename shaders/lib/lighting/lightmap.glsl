#ifndef LIGHTING_LIGHTMAP
#define LIGHTING_LIGHTMAP
#include "/lib/prelude.glsl"

// Interpolate block and sky light in the same encoded space as the G-buffer.
const float LIGHTMAP_EXPONENT = 2.2;

vec2 encodeLightLevels(vec2 normalizedLevels)
{
    return pow(clamp(normalizedLevels, 0.0, 1.0), vec2(LIGHTMAP_EXPONENT));
}

vec2 vanillaLightmap(vec2 coordinates)
{
    return encodeLightLevels(coordinates / 240.0);
}

vec2 distantLightmap(vec2 texelCenters)
{
    return encodeLightLevels((texelCenters * 16.0 - 0.5) / 15.0);
}

// Only diffuse sky uses the adjustable exponent. Shadows use encoded skylight.
float skyDiffuseWeight(float skylight)
{
    return pow(saturate(skylight), SKY_LIGHT_EXPONENT / LIGHTMAP_EXPONENT);
}
#endif
