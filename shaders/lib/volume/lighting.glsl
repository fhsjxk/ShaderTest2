#ifndef VOLUME_LIGHTING
#define VOLUME_LIGHTING
#include "/lib/volume/path.glsl"
#include "/lib/lighting/shadow_filter.glsl"
#include "/lib/atmosphere/aerial.glsl"
#include "/lib/water/optics.glsl"
#include "/lib/water/depth.glsl"
#include "/lib/lighting/sky_sh.glsl"
#ifdef TEMP_VOLUMETRIC_CLOUDS
#include "/lib/clouds/shadow.glsl"
#endif
uniform sampler2D sampler_froxel;

// One comparison at a point in the medium. No surface slope or PCSS.
float volumeVisibility(vec3 point) {
    vec3 feet = point + gbufferModelViewInverse[3].xyz;
    vec4 clip = shadowProjection * (shadowModelView * vec4(feet, 1.0));
    vec3 ndc = clip.xyz / clip.w;
    float extent = max(length(point) / shadowDistance, max(length(ndc.xy), abs(ndc.z)));
    if (extent >= 1.0) return 1.0;
    vec3 uvz = warpShadowClip(clip).xyz / clip.w * 0.5 + 0.5;
    #ifdef USE_SHADOW_COMPARISON
    float visible = textureLod(shadowtex1HW, uvz, 0.0);
    #else
    ivec2 size = textureSize(shadowtex1, 0);
    ivec2 tap = clamp(ivec2(uvz.xy * vec2(size)), ivec2(0), size - 1);
    float visible = step(uvz.z, texelFetch(shadowtex1, tap, 0).r);
    #endif
    return mix(visible, 1.0, smoothstep(0.9, 1.0, extent));
}

// Froxel single scattering is cumulative and already attenuated. Only
// subtract blocked contributions. No along-ray skylight data for multiple scattering.
vec3 fogCorrection(vec2 uv, vec3 ray, float endM, float jitter) {
    #if VOLUME_FOG_STEPS > 0
    if (frameBlock.sunDirection.y <= 0.0 || endM <= 0.0) return vec3(0);
    vec2 interval = airInterval(cameraAltitudeKm(), ray.y);
    float ds = min(endM, shadowDistance) / float(VOLUME_FOG_STEPS);
    vec3 previous = vec3(0);
    vec3 blocked = vec3(0);
    for (int i = 0; i < VOLUME_FOG_STEPS; ++i) {
        float edge = (float(i) + 1.0) * ds;
        vec3 next = sampleAerial(sampler_froxel, uv, interval, ray.y, edge * ATM_KM_PER_BLOCK).single;
        vec3 point = ray * ((float(i) + jitter) * ds);
        float visible = volumeVisibility(point);
        #ifdef TEMP_VOLUMETRIC_CLOUDS
        visible *= cloudShadow(point, frameBlock.sunDirection.xyz);
        #endif
        blocked += (1.0 - visible) * max(next - previous, vec3(0));
        previous = next;
    }
    return -blocked;
    #else
    return vec3(0);
    #endif
}

// Analytic water absorption and out-scattering remain on the full-resolution
// path. This integral adds only the source term, in unexposed scene units.
vec3 waterSource(vec3 start, vec3 ray, float lengthM, float surfaceY,
                 vec3 tint, float jitter, out float centreM) {
    centreM = 0.0;
    if (lengthM <= 0.0 || WATER_SCATTERING <= 0.0) return vec3(0);
    vec3 sigma = waterAbsorption(tint) + WATER_SCATTERING;
    float rangeM = min(lengthM, 6.0 / max(min(sigma.r, min(sigma.g, sigma.b)), EPS));
    float ds = rangeM / float(VOLUME_WATER_STEPS);
    vec3 stepT = exp(-sigma * ds);
    vec3 weight = WATER_SCATTERING * (1.0 - stepT) / max(sigma, vec3(EPS));
    vec3 L = frameBlock.directDirection.xyz;
    vec3 light = waterLightDirection(L);
    const float g = 0.65; // Approximate forward scattering, not a measured water profile.
    float q = max(1.0 + g*g - 2.0*g*dot(ray,light), EPS);
    float phase = (1.0-g*g) / (4.0*PI*q*sqrt(q));
    vec3 beamRGB = frameBlock.directIrradiance.rgb * phase * (1.0-waterFresnel(saturate(L.y), false));
    #ifdef TEMP_VOLUMETRIC_CLOUDS
    beamRGB *= cloudShadow(start,L);
    #endif
    vec3 ambient = skyDiffuseIrradiance(vec3(0,1,0)) * (0.5 * INV_PI);
    vec3 result = vec3(0);
    float total = 0.0;
    for (int i = 0; i < VOLUME_WATER_STEPS; ++i) {
        float t = (float(i) + jitter) * ds;
        vec3 point = start + ray*t;
        float depthM = waterDepthAt(point,surfaceY);
        vec3 source = ambient * exp(-sigma*depthM)
                    + beamRGB * volumeVisibility(point) * exp(-sigma*(depthM/light.y));
        result += weight * source;
        float mass = dot(weight,vec3(1));
        centreM += (float(i)+0.5)*ds*mass;
        total += mass;
        weight *= stepT;
    }
    centreM /= max(total, EPS);
    return result;
}
#endif
