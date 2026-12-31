#ifndef VOLUME_LIGHTING
#define VOLUME_LIGHTING
#include "/lib/volume/path.glsl"
#include "/lib/atmosphere/phase.glsl"
#include "/lib/lighting/shadow_filter.glsl"
#include "/lib/atmosphere/aerial.glsl"
#include "/lib/water/optics.glsl"
#include "/lib/water/depth.glsl"
#include "/lib/lighting/sky_sh.glsl"
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/shadow.glsl"
#endif
uniform sampler2D {{RT_FROXEL}};

// One comparison at a point in the medium. No surface slope or PCSS.
float volumeVisibility(vec3 point)
{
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

#if VOLUME_FOG_STEPS > 0
#ifdef VOLUME_HEIGHT_FOG
#include "/lib/volume/height_fog.glsl"
#endif

// Share each shadow test between clear-air shafts and the local fog layer.
// Beyond the shadow range the remaining fog column is assumed unoccluded.
vec4 integrateAirLight(vec2 uv, vec3 ray, float endM, float jitter)
{
    vec4 result = vec4(0,0,0,1);
    bool daylight = frameBlock.sunDirection.y > 0.0;
    bool activeFog = false;
    #ifdef VOLUME_HEIGHT_FOG
    float altitudeM = eyeAltitude-float(ATM_SEA_LEVEL);
    float altitudeKm = altitudeM * ATM_KM_PER_BLOCK;
    float fogStrength = morningFogStrength * saturate(1.0 - altitudeKm / 50.0);
    if (fogStrength > 0.0)
    {
        result.a = fogTransmission(altitudeM,ray.y,endM,fogStrength);
        activeFog = result.a < 1.0;
    }
    float blockedFog = 0.0;
    float previousT = 1.0;
    #endif
    if ((!daylight && !activeFog) || endM <= 0.0) return result;

    vec2 interval = sceneAirInterval(sceneAltitudeKm(),ray.y);
    float ds = min(endM,shadowDistance) / float(VOLUME_FOG_STEPS);
    vec3 previous = vec3(0);
    #if defined(ATM_MS_SHADOW_AO) && defined(ATM_MULTISCATTERING)
    vec3 previousMultiple = vec3(0);
    #endif
    vec3 light = daylight ? frameBlock.sunDirection.xyz : frameBlock.directDirection.xyz;
    for (int i = 0; i < VOLUME_FOG_STEPS; ++i)
    {
        float edge = (float(i)+1.0)*ds;
        vec3 point = ray * ((float(i)+jitter)*ds);
        float geometryVisibility = volumeVisibility(point);
        float visible = geometryVisibility;
        #ifdef CLOUD_PROTOTYPE
        visible *= cloudShadow(point,light);
        #endif
        if (daylight)
        {
            AerialTransport air = sampleAerial({{RT_FROXEL}}, uv, interval, ray.y, edge * ATM_KM_PER_BLOCK);
            result.rgb -= (1.0 - visible) * max(air.single - previous, vec3(0));
            previous = air.single;
            #if defined(ATM_MS_SHADOW_AO) && defined(ATM_MULTISCATTERING)
            // Terrain shadow approximates local sky occlusion. Cloud shadow
            // affects the direct beam only. Each interval contributes once.
            float blocked = (1.0 - geometryVisibility) * (1.0 - ATM_MS_SHADOW_FACTOR);
            result.rgb -= blocked * max(air.multiple - previousMultiple, vec3(0));
            previousMultiple = air.multiple;
            #endif
        }
        #ifdef VOLUME_HEIGHT_FOG
        if (activeFog)
        {
            float nextT = fogTransmission(altitudeM,ray.y,edge,fogStrength);
            blockedFog += (1.0-visible)*max(previousT-nextT,0.0);
            previousT = nextT;
        }
        #endif
    }
    #ifdef VOLUME_HEIGHT_FOG
    if (activeFog)
        result.rgb = result.a*result.rgb + fogRadiance(ray,light,1.0-result.a,blockedFog);
    #endif
    return result;
}
#endif

// Analytic water absorption and out-scattering remain on the full-resolution
// path. This integral adds only the source term, in unexposed scene units.
vec3 waterSource(vec3 start, vec3 ray, float lengthM, float surfaceY,
                 vec3 tint, float jitter, out float centreM)
{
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
    float phase = hgPhase(-dot(ray,light),g);
    vec3 beamRGB = frameBlock.directIrradiance.rgb * phase * waterEntryTransmission(L);
    #ifdef CLOUD_PROTOTYPE
    beamRGB *= cloudShadow(start,L);
    #endif
    vec3 ambient = meanSkyRadiance();
    vec3 result = vec3(0);
    float total = 0.0;
    for (int i = 0; i < VOLUME_WATER_STEPS; ++i)
    {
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
