#ifndef LIGHTING_SKY_SPECULAR
#define LIGHTING_SKY_SPECULAR
#include "/lib/atmosphere/skyview.glsl"

#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/environment.glsl"
#endif

#include "/lib/lighting/environment_map.glsl"
const int SPEC_LAYERS = 4;
const ivec2 SPEC_SIZE = ivec2({{RT_SKY_SPECULAR_SIZE_X}}, {{RT_SKY_SPECULAR_SIZE_Y}});
const int SPEC_SEA_SIDE = SPEC_SIZE.y/SPEC_LAYERS-SPEC_SIZE.x;

// Quadratic spacing reserves a glossy endpoint for pools and metals.
float skyLayerRoughness(int layer) {
    float u = float(layer + 1) / float(SPEC_LAYERS);
    return u * u;
}

vec3 filteredSkyLayer(sampler2D atlas, vec2 uv, int layer) {
    int side = layer < SPEC_LAYERS ? SPEC_SEA_SIDE : SPEC_SIZE.x;
    int row = min(layer,SPEC_LAYERS)*SPEC_SEA_SIDE + max(layer-SPEC_LAYERS,0)*SPEC_SIZE.x;
    vec2 tc = environmentTexel(uv,side,row)/vec2(SPEC_SIZE);
    return textureLod(atlas,tc,0.0).rgb;
}

vec3 filteredSky(sampler2D atlas, sampler2D sky, vec3 R, vec3 sun, float roughness, int altitudeLayer) {
    if (R.y < 0.0) altitudeLayer = 1;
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
