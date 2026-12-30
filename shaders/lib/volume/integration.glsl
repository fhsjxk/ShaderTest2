#ifndef VOLUME_INTEGRATION
#define VOLUME_INTEGRATION
#include "/lib/volume/lighting.glsl"
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/prototype.glsl"
#endif

// RGB is a signed addition to the analytically transported scene.
// Alpha multiplies the scene. Guide.y is in decametres, negative for wind.
vec4 integrateVolume(ivec2 pixel, vec2 uv, float jitter, out vec2 guide)
{
    vec4 opaque = texelFetch(sampler_opaque, pixel, 0);
    vec3 path = texelFetch({{RT_LIGHTMAP}}, pixel, 0).rgb;
    float boundary = volumeBoundary(opaque.a, path.r);
    vec3 ray = normalize(mat3(gbufferModelViewInverse) * viewRay(uv));
    bool submerged = isEyeInWater == 1;
    bool hasWater = boundary < 0.0;
    float endM = boundary == 0.0 ? HALF_MAX : abs(boundary);
    float anchorM = 0.5 * min(endM, shadowDistance);
    vec4 value = vec4(0,0,0,1);
    vec4 water = hasWater ? decodeWaterPath(path.gb) : vec4(DEFAULT_WATER_TINT, 1.0);

    if (submerged || hasWater)
    {
        float startM = submerged ? 0.0 : endM;
        float waterM = submerged ? endM : (opaque.a > 0.0 ? max(opaque.a-startM,0.0) : HALF_MAX);
        float centreM;
        vec3 source = waterSource(ray*startM, ray, waterM, hasWater ? ray.y*endM : 0.0,
                                  water.rgb, jitter, centreM);
        if (!submerged)
        {
            vec2 interval = sceneAirInterval(sceneAltitudeKm(),ray.y);
            source *= water.a * sampleAerial({{RT_FROXEL}},uv,interval,ray.y,endM*ATM_KM_PER_BLOCK).transmission;
        }
        value.rgb = source;
        anchorM = startM + centreM;
    }

    // Sky has no half-float depth limit. Clouds can still shorten the path.
    float fogEnd = boundary == 0.0 ? 1e9 : endM;
    #ifdef CLOUD_PROTOTYPE
    // An underwater sky ray sees clouds through the transmitted part only.
    if (!submerged || (hasWater && opaque.a == 0.0 && water.a > 0.0))
    {
        float h = max(0.001,(eyeAltitude-float(ATM_SEA_LEVEL))*0.001);
        float limit = (boundary == 0.0 || submerged) ? CLOUD_RANGE : min(CLOUD_RANGE,0.001*endM);
        CloudLayer cloud = marchCloud(ray,h,limit,CLOUD_STEPS,jitter,true);
        float opacity = 1.0-cloud.transmittance;
        if (opacity > EPS)
        {
            vec2 interval = sceneAirInterval(sceneAltitudeKm(),ray.y);
            AerialTransport air = sampleAerial({{RT_FROXEL}},uv,interval,ray.y,cloud.distanceKm*ATM_SCALE);
            vec3 sky = opacity*(air.single+air.multiple)+air.transmission*cloud.radiance;
            if (submerged)
            {
                value.rgb += water.a * waterTransmission(waterAbsorption(water.rgb),endM)
                           * (sky - opacity*opaque.rgb);
            }
            else
            {
                value.rgb = sky + cloud.transmittance*value.rgb;
                value.a = cloud.transmittance;
                fogEnd = min(fogEnd,1000.0*cloud.distanceKm);
                if (opacity > 0.01) anchorM = -1000.0*cloud.distanceKm;
            }
        }
    }
    #endif
    #if VOLUME_FOG_STEPS > 0
    if (!submerged)
    {
        vec4 air = integrateAirLight(uv,ray,fogEnd,jitter);
        value.rgb = air.rgb + air.a*value.rgb;
        value.a *= air.a;
    }
    #endif
    guide = vec2(boundary,clamp(anchorM*0.1,-HALF_MAX,HALF_MAX));
    return value;
}
#endif
