#ifndef WATER_REFLECTION
#define WATER_REFLECTION
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/transmittance.glsl"
#include "/lib/atmosphere/sun_disc.glsl"
#include "/lib/celestial/lunar_disc.glsl"
#ifdef CLOUD_PROTOTYPE
#include "/lib/clouds/environment.glsl"
uniform sampler2D {{RT_CLOUD_ENV}};
#else
uniform sampler2D sampler_skyview;
#endif
uniform sampler2D sampler_transmit_lut;
#include "/lib/universal/buffers.glsl"

vec3 reflectedSky(vec3 ray, int layer)
{
    if (ray.y < 0.0) layer = 1;
    vec3 sun = frameBlock.sunDirection.xyz;
    float h = layer == 0 ? MIN_ALTITUDE_KM : frameBlock.sunDirection.w;
    #ifdef CLOUD_PROTOTYPE
    vec4 env = cloudEnvironment({{RT_CLOUD_ENV}},ray,layer);
    #else
    vec4 env = vec4(sampleSkyViewLUT(sampler_skyview,ray,sun,h,layer),1);
    #endif
    vec4 trans = beam(sampler_transmit_lut,h,ray.y);
    vec3 moon = frameBlock.moonDirection.xyz;
    vec3 discs = visibleSunDisc(ray,sun,trans)+lunarBackground(ray,moon,trans,vec3(0));
    return env.rgb + env.a*discs;
}

#ifdef WATER_SSR
#include "/lib/utility/screen_ray.glsl"
#ifdef TAA_ENABLED
#include "/lib/utility/noise.glsl"
#include "/lib/utility/sampling.glsl"
uniform int frameCounter;
#endif
uniform mat4 gbufferModelView;
uniform mat4 gbufferProjection;

// Never interpolate foreground and background ranges at a silhouette.
vec4 waterReflectionTap(sampler2D scene, vec2 pixel, ivec2 size)
{
    return texelFetch(scene,clamp(ivec2(pixel),ivec2(0),size-1),0);
}

// Bounded screen-space DDA. Short rays take one tap per major-axis pixel.
vec4 traceWaterReflection(sampler2D scene, vec3 origin, vec3 ray, out float confidence)
{
    confidence = 0.0;
    const float biasM = 0.02;
    const float rangeM = 32.0;
    const int maxSteps = 24;
    mat3 toView = mat3(gbufferModelView);
    vec4 start = gbufferProjection*vec4(toView*origin,1.0);
    vec4 direction = gbufferProjection*vec4(toView*ray,0.0);
    float endM = screenRayExit(start,direction,rangeM);
    if (endM <= biasM) return vec4(0);

    ivec2 size = textureSize(scene,0);
    vec2 jitter = vec2(0);
    #ifdef TAA_ENABLED
    jitter = frameBlock.temporal.xy;
    #endif
    vec4 first = screenRayPoint(start+direction*biasM,biasM,vec2(size),jitter);
    vec4 last = screenRayPoint(start+direction*endM,endM,vec2(size),jitter);
    vec2 span = abs(last.xy-first.xy);
    int steps = clamp(int(max(span.x,span.y)),1,maxSteps);
    vec4 stride = (last-first)/float(steps);
    float phase = 0.0;
    #ifdef TAA_ENABLED
    if (frameBlock.temporal.z > 0.5 && max(span.x, span.y) > float(maxSteps))
    {
        float seed = interleavedGradientNoise(gl_FragCoord.xy);
        phase = temporalSequence(seed, frameCounter).x - 0.5;
    }
    #endif
    float t = biasM;
    bool inFront = true;
    for (int i=1; i<=steps; ++i)
    {
        float lo = t;
        vec4 samplePoint = i == steps ? last : first + (float(i) + phase) * stride;
        t = samplePoint.z/samplePoint.w;
        vec4 hit = waterReflectionTap(scene,samplePoint.xy,size);
        vec3 point = origin+ray*t;
        if (hit.a <= 0.0 || dot(point,point) < hit.a*hit.a)
        {
            inFront = true;
            continue;
        }
        if (!inFront) continue;
        inFront = false;
        float hi = t;
        float intervalM = hi - lo;
        vec2 hitPixel = samplePoint.xy;
        // Refine in metres. Even one projected pixel can span many metres
        // when the reflection is nearly parallel to the camera ray.
        for (int j=0; j<5 && hi-lo>0.025; ++j)
        {
            float mid = (lo+hi)*0.5;
            vec2 pixel = screenRayPoint(start+direction*mid,mid,vec2(size),jitter).xy;
            vec4 sampleHit = waterReflectionTap(scene,pixel,size);
            vec3 midPoint = origin+ray*mid;
            if (sampleHit.a > 0.0 && dot(midPoint,midPoint) >= sampleHit.a*sampleHit.a)
            {
                hi = mid;
                hit = sampleHit;
                hitPixel = pixel;
            }
            else
            {
                lo = mid;
            }
        }
        // A silhouette can also change the sign without intersecting the ray.
        float tolerance = min(0.5, 0.03 + 0.002 * hit.a + 0.04 * intervalM + (hi - lo));
        float residual = length(origin + ray * hi) - hit.a;
        if (residual > tolerance) continue;
        vec2 uv = hitPixel / vec2(size);
        vec2 edge = min(uv, 1.0 - uv);
        confidence = smoothstep(0.0, 0.035, min(edge.x, edge.y))
                   * (1.0 - smoothstep(0.6 * tolerance, tolerance, residual));
        return vec4(hit.rgb, hi);
    }
    return vec4(0);
}
#endif
#endif
