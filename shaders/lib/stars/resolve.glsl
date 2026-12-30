#ifndef STARS_RESOLVE
#define STARS_RESOLVE
#include "/lib/stars/bins.glsl"

// Integral over a unit disc of 1-smoothstep(0.2,1,r).
// A bilinear splat sums to one at any subpixel position. Match its
// integrated energy to the resolved disc before blending the kernels.
float starWeight(vec2 delta, float radius)
{
    const float kernelArea = 3.14159265*0.392;
    vec2 tent = max(vec2(0),1.0-abs(delta));
    float unresolved = tent.x*tent.y*kernelArea*radius*radius;
    if (radius <= 1.0) return unresolved;
    float disc = 1.0-smoothstep(0.2,1.0,length(delta)/radius);
    return mix(unresolved,disc,smoothstep(1.0,1.5,radius));
}

vec3 resolveStars(ivec2 pixel, vec2 screen)
{
    int tile = starTileIndex(pixel / starTileSize(screen));
    vec3 sum = vec3(0);
    for (uint link = bins.heads[tile]; link != STAR_END; link = bins.links[link])
    {
        uvec4 record = bins.records[link >> 2u];
        vec2 delta = (vec2(pixel) + 0.5) - uintBitsToFloat(record.xy);
        vec2 kernel = unpackHalf2x16(record.z);
        float weight = starWeight(delta,kernel.x);
        sum += unpackUnorm4x8(record.w).rgb * (STAR_BRIGHTNESS * weight * kernel.y);
    }
    return sum;
}
#endif
