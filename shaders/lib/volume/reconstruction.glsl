#ifndef VOLUME_RECONSTRUCTION
#define VOLUME_RECONSTRUCTION
#include "/lib/volume/path.glsl"
uniform sampler2D {{RT_HALF}};
uniform sampler2D {{RT_VOLUME_GUIDE}};

struct VolumeEstimate
{
    vec4 signal;
    vec4 lower;
    vec4 upper;
    vec2 guide;
};

float boundaryConfidence(float expected, float actual)
{
    if (sign(expected) != sign(actual)) return 0.0;
    float difference = abs(expected-actual)/max(0.25,abs(expected));
    return 1.0-smoothstep(0.015,0.12,difference);
}

VolumeEstimate reconstructVolume(ivec2 pixel, vec2 uv, ivec2 full)
{
    float boundary = volumeBoundary(texelFetch(sampler_opaque,pixel,0).a,
                                    texelFetch({{RT_LIGHTMAP}},pixel,0).r);
    ivec2 size = textureSize({{RT_HALF}},0);
    vec2 pos = halfGridPosition(uv,size,full,frameCounter);
    vec2 f = fract(pos);
    vec4 sum = vec4(0);
    vec4 lo = vec4(HALF_MAX), hi = vec4(-HALF_MAX);
    float total = 0.0;
    float strongest = 0.0;
    float anchor = 0.0;
    for (int i=0; i<4; ++i)
    {
        ivec2 offset = ivec2(i&1,i>>1);
        ivec2 tap = clamp(ivec2(floor(pos))+offset,ivec2(0),size-1);
        vec2 guide = texelFetch({{RT_VOLUME_GUIDE}},tap,0).rg;
        vec2 w = mix(1.0-f,f,vec2(offset));
        float weight = w.x*w.y*boundaryConfidence(boundary,guide.x);
        if (weight <= 0.0) continue;
        vec4 sampleValue = texelFetch({{RT_HALF}},tap,0);
        lo = min(lo,sampleValue);
        hi = max(hi,sampleValue);
        sum += weight*sampleValue;
        total += weight;
        // Do not average distances across moving cloud and static fog.
        if (weight > strongest)
        {
            strongest = weight;
            anchor = guide.y;
        }
    }
    if (total <= EPS)
    {
        vec4 clear = vec4(0,0,0,1);
        return VolumeEstimate(clear,clear,clear,vec2(boundary,0));
    }
    return VolumeEstimate(sum/total,lo,hi,vec2(boundary,anchor));
}
#endif
