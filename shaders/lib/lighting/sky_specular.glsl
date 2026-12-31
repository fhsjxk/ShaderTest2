#ifndef LIGHTING_SKY_SPECULAR
#define LIGHTING_SKY_SPECULAR
#include "/lib/atmosphere/skyview.glsl"

#include "/lib/lighting/environment_map.glsl"

// Four bordered squares per altitude, packed as two rows of two.
ivec2 specAtlasOrigin(int layer)
{
    bool cameraLayer = layer >= SPEC_LAYERS;
    int index = cameraLayer ? layer - SPEC_LAYERS : layer;
    int side = cameraLayer ? SPEC_CAMERA_SIDE : SPEC_SEA_SIDE;
    int baseY = ENVIRONMENT_RAW_ROWS + (cameraLayer ? 2 * SPEC_SEA_SIDE : 0);
    return ivec2((index % 2) * side, baseY + (index / 2) * side);
}

// Quadratic spacing reserves a glossy endpoint for pools and metals.
float skyLayerRoughness(int layer)
{
    float u = float(layer + 1) / float(SPEC_LAYERS);
    return u * u;
}

vec3 filteredSkyLayer(sampler2D atlas, vec2 uv, int layer)
{
    int side = layer < SPEC_LAYERS ? SPEC_SEA_SIDE : SPEC_CAMERA_SIDE;
    vec2 tc = (environmentTexel(uv,side,0) + vec2(specAtlasOrigin(layer)))/vec2(ENVIRONMENT_ATLAS_SIZE);
    return textureLod(atlas,tc,0.0).rgb;
}

vec3 filteredSky(sampler2D atlas, sampler2D sky, vec3 R, vec3 sun, float roughness, int altitudeLayer)
{
    altitudeLayer = reflectionLayer(R, altitudeLayer);
    vec2 uv = environmentUV(R,altitudeLayer);
    int base = altitudeLayer * SPEC_LAYERS;
    float level = sqrt(saturate(roughness))*float(SPEC_LAYERS);
    #ifdef CLOUD_PROTOTYPE
    // The prototype's smoothest opaque reflection is layer 0. Water uses
    // the unfiltered nearest altitude layer in the forward pass.
    level = max(level,1.0);
    #endif
    int hi = min(int(level),SPEC_LAYERS-1);
    #ifdef CLOUD_PROTOTYPE
    vec3 a = filteredSkyLayer(atlas,uv,base+hi-1);
    #else
    vec3 a = hi == 0 ? sampleSkyViewLUT(sky,R,sun,skyAltitudeKm(altitudeLayer),altitudeLayer)
                     : filteredSkyLayer(atlas,uv,base+hi-1);
    #endif
    return mix(a,filteredSkyLayer(atlas,uv,base+hi),level-float(hi));
}
#endif
