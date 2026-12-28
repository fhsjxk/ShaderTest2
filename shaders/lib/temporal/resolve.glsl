#ifndef TEMPORAL_RESOLVE
#define TEMPORAL_RESOLVE
#include "/lib/temporal/history.glsl"

// The jittered sample represents the output pixel's centre. Reconstruct a
// centre ray at its linear depth to get motion without the sampling offsets.
// A stationary camera therefore has zero velocity throughout the jitter cycle.
vec3 reprojectTerrain(vec2 uv, float depth) {
    vec3 ray = (gbufferProjectionInverse * vec4(uv*2.0-1.0,0.0,1.0)).xyz;
    vec3 current = ray * (depth / max(-ray.z,EPS));
    vec4 previous = frameBlock.previousViewFromView * vec4(current,1.0);
    vec4 clip = gbufferPreviousProjection * previous;
    if (clip.w <= 0.0 || abs(clip.z) >= clip.w) return vec3(0);
    return vec3(0.5 * (clip.xy / clip.w) + 0.5, -previous.z);
}

// Reject disoccluded pixels before filtering. A single interpolated depth
// could turn a foreground and background pair into a false match.
vec4 gatherHistory(vec3 previous, ivec2 size) {
    vec2 pos = previous.xy * vec2(size) - 0.5;
    vec2 f = fract(pos);
    vec3 sum = vec3(0);
    float weight = 0.0;
    float tolerance = max(0.025, previous.z * 0.008);
    for (int i=0; i<4; ++i) {
        ivec2 offset = ivec2(i&1, i>>1);
        ivec2 pixel = ivec2(floor(pos)) + offset;
        if (any(lessThan(pixel,ivec2(0))) || any(greaterThanEqual(pixel,size))) continue;
        vec4 h = previousTexel(pixel);
        if (h.a <= 0.0 || abs(h.a-previous.z) > tolerance) continue;
        if (any(isnan(h)) || any(isinf(h))) continue;
        vec2 w = mix(1.0-f,f,vec2(offset));
        sum += h.rgb * (w.x*w.y);
        weight += w.x*w.y;
    }
    return vec4(sum / max(weight,EPS),weight);
}

vec3 toYCoCg(vec3 rgb) {
    return vec3(dot(rgb,vec3(0.25,0.5,0.25)), 0.5*(rgb.r-rgb.b),
                0.5*rgb.g - 0.25*(rgb.r+rgb.b));
}

vec3 fromYCoCg(vec3 c) {
    return vec3(c.x-c.z+c.y,c.x+c.z,c.x-c.z-c.y);
}

// Clip toward the centre of the local colour box to preserve the direction
// of colour differences. Intersect the range with a variance bound so a
// bright outlier in a neighbouring pixel cannot keep a long highlight trail.
vec3 clipHistory(vec3 history, vec3 centre, ivec2 pixel, ivec2 size) {
    vec3 lo = centre, hi = centre;
    vec3 sum = centre, squareSum = centre*centre;
    for (int y=-1; y<=1; ++y) {
        for (int x=-1; x<=1; ++x) {
            if (x == 0 && y == 0) continue;
            ivec2 tap = clamp(pixel+ivec2(x,y),ivec2(0),size-1);
            vec3 c = toYCoCg(texelFetch({{RT_HDR}},tap,0).rgb);
            lo = min(lo,c);
            hi = max(hi,c);
            sum += c;
            squareSum += c*c;
        }
    }
    vec3 mean = sum / 9.0;
    vec3 sigma = sqrt(max(squareSum/9.0 - mean*mean,vec3(0)));
    lo = max(lo,mean-1.25*sigma);
    hi = min(hi,mean+1.25*sigma);
    vec3 mid = 0.5*(lo+hi);
    vec3 delta = history-mid;
    vec3 ratio = abs(delta) / max(0.5*(hi-lo),vec3(EPS));
    return mid + delta / max(1.0,max(ratio.x,max(ratio.y,ratio.z)));
}

vec3 resolveTerrain(ivec2 pixel, ivec2 size, vec4 current) {
    if (current.a <= 0.0 || frameBlock.temporal.z < 0.5) return current.rgb;
    vec2 uv = (vec2(pixel)+0.5)/vec2(size);
    vec3 previous = reprojectTerrain(uv,current.a);
    if (previous.z <= 0.0 || any(lessThan(previous.xy,vec2(0)))
                          || any(greaterThanEqual(previous.xy,vec2(1)))) return current.rgb;
    vec4 history = gatherHistory(previous,size);
    if (history.a < 0.25) return current.rgb;

    vec3 centre = toYCoCg(current.rgb);
    vec3 old = toYCoCg(history.rgb);
    vec3 clipped = clipHistory(old,centre,pixel,size);
    float change = abs(old.x-centre.x) / max(old.x+centre.x,EPS);
    float speed = length((previous.xy-uv)*vec2(size));
    float feedback = TAA_HISTORY_WEIGHT * history.a;
    feedback *= 1.0 - 0.8*smoothstep(0.2,0.85,change);
    feedback *= 1.0 - 0.5*smoothstep(1.0,24.0,speed);
    return mix(current.rgb,max(fromYCoCg(clipped),vec3(0)),feedback);
}
#endif
