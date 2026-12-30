#ifndef VOLUME_HISTORY
#define VOLUME_HISTORY
#include "/lib/volume/reconstruction.glsl"
#include "/lib/clouds/wind.glsl"
uniform mat4 gbufferPreviousProjection;
uniform mat4 gbufferPreviousModelView;
uniform float frameTime;
layout(rgba16f) uniform image2D img_volume_even;
layout(rgba16f) uniform image2D img_volume_odd;
layout(rg16f) uniform image2D img_guide_even;
layout(rg16f) uniform image2D img_guide_odd;

void saveVolume(ivec2 pixel, vec4 signal, vec2 guide)
{
    if ((frameCounter & 1) == 0)
    {
        imageStore(img_volume_even,pixel,signal);
        imageStore(img_guide_even,pixel,vec4(guide,0,0));
    }
    else
    {
        imageStore(img_volume_odd,pixel,signal);
        imageStore(img_guide_odd,pixel,vec4(guide,0,0));
    }
}

vec4 accumulateVolume(vec2 uv, ivec2 size, VolumeEstimate current)
{
    vec2 guide = current.guide;
    if (frameBlock.temporal.z < 0.5 || guide.y == 0.0 || VOLUME_HISTORY_WEIGHT <= 0.0)
        return current.signal;

    vec3 ray = viewRay(uv);
    vec3 previous = (frameBlock.previousViewFromView * vec4(ray*abs(guide.y)*10.0,1.0)).xyz;
    if (guide.y < 0.0)
    {
        #if defined(CLOUD_PROTOTYPE) && defined(CLOUD_GAME_TIME)
        int ticks = frameBlock.cloudClock.y;
        // Reject stale cloud history on time commands and sleep skips.
        if (abs(ticks) > 20) return current.signal;
        float elapsed = float(ticks) / 20.0;
        #else
        float elapsed = frameTime;
        #endif
        previous -= gbufferPreviousModelView[0].xyz * (elapsed*CLOUD_WIND_MPS);
    }
    vec4 clip = gbufferPreviousProjection * vec4(previous,1.0);
    // The far clip plane applies to geometry, not to a cloud tens of km away.
    if (clip.w <= 0.0 || any(greaterThanEqual(abs(clip.xy),vec2(clip.w)))) return current.signal;
    vec2 pos = (0.5*clip.xy/clip.w+0.5)*vec2(size)-0.5;
    float boundary = guide.x;
    if (boundary != 0.0)
    {
        vec3 oldEnd = (frameBlock.previousViewFromView * vec4(ray*abs(boundary),1.0)).xyz;
        boundary = sign(boundary)*length(oldEnd);
    }
    float expected = length(previous)*0.1;
    vec4 sum = vec4(0);
    float total = 0.0;
    bool even = (frameCounter & 1) == 0;
    for (int i=0; i<4; ++i)
    {
        ivec2 offset = ivec2(i&1,i>>1);
        ivec2 tap = ivec2(floor(pos))+offset;
        if (any(lessThan(tap,ivec2(0))) || any(greaterThanEqual(tap,size))) continue;
        vec2 old = even ? imageLoad(img_guide_odd,tap).rg : imageLoad(img_guide_even,tap).rg;
        if (sign(old.y) != sign(guide.y)) continue;
        float error = abs(abs(old.y)-expected)/max(expected,0.1);
        vec2 w = mix(1.0-fract(pos),fract(pos),vec2(offset));
        float weight = w.x*w.y*boundaryConfidence(boundary,old.x)*(1.0-smoothstep(0.08,0.35,error));
        if (weight <= 0.0) continue;
        sum += weight*(even ? imageLoad(img_volume_odd,tap) : imageLoad(img_volume_even,tap));
        total += weight;
    }
    if (total <= EPS) return current.signal;
    vec4 history = sum/total;
    float trust = 1.0-smoothstep(0.08,0.4,abs(history.a-current.signal.a));
    vec4 margin = 0.1*abs(current.signal)+vec4(1e-6,1e-6,1e-6,0.015);
    history = clamp(history,current.lower-margin,current.upper+margin);
    return mix(current.signal,history,VOLUME_HISTORY_WEIGHT*total*trust);
}
#endif
