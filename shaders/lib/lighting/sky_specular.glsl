#ifndef LIGHTING_SKY_SPECULAR
#define LIGHTING_SKY_SPECULAR
#include "/lib/atmosphere/skyview.glsl"

#ifdef TEMP_VOLUMETRIC_CLOUDS
#include "/lib/clouds/environment.glsl"
#endif

// Clear skies use solar symmetry. Cloudy skies require the full azimuth.
const int SPEC_LAYERS = 4;
const ivec2 SPEC_SIZE = ivec2({{IMG_SKY_SPECULAR_SIZE_X}}, {{IMG_SKY_SPECULAR_SIZE_Y}}/(2*SPEC_LAYERS));

// Quadratic spacing reserves a glossy endpoint for pools and metals.
float skyLayerRoughness(int layer) {
    float u = float(layer + 1) / float(SPEC_LAYERS);
    return u * u;
}

vec3 filteredSkyLayer(sampler2D atlas, vec2 uv, int layer) {
    vec2 tc = (uv*vec2(SPEC_SIZE-1)+0.5)/vec2(SPEC_SIZE);
    tc.y = (tc.y + float(layer))/float(2*SPEC_LAYERS);
    return textureLod(atlas,tc,0.0).rgb;
}

vec3 filteredSky(sampler2D atlas, sampler2D sky, vec3 R, vec3 sun, float roughness, int altitudeLayer) {
    int base = altitudeLayer * SPEC_LAYERS;
    float level = sqrt(saturate(roughness))*float(SPEC_LAYERS);
    #ifdef TEMP_VOLUMETRIC_CLOUDS
    vec2 uv = vec2(cloudLongitude(R),acos(clamp(R.y,-1.0,1.0))*INV_PI);
    // The prototype's smoothest opaque reflection is layer 0. Water uses
    // the unfiltered nearest altitude layer in the forward pass.
    level = max(level,1.0);
    #else
    float x = dot(R.xz,solarAxis(sun))/max(length(R.xz),EPS);
    vec2 uv = acos(clamp(vec2(x,R.y),-1.0,1.0))*INV_PI;
    #endif
    int hi = min(int(level),SPEC_LAYERS-1);
    #ifdef TEMP_VOLUMETRIC_CLOUDS
    vec3 a = filteredSkyLayer(atlas,uv,base+hi-1);
    #else
    vec3 a = hi == 0 ? sampleSkyViewLUT(sky,R,sun,skyAltitudeKm(altitudeLayer),altitudeLayer)
                     : filteredSkyLayer(atlas,uv,base+hi-1);
    #endif
    return mix(a,filteredSkyLayer(atlas,uv,base+hi),level-float(hi));
}
#endif
