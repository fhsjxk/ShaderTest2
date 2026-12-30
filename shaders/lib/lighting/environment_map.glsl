#ifndef LIGHTING_ENVIRONMENT_MAP
#define LIGHTING_ENVIRONMENT_MAP
#include "/lib/prelude.glsl"

// Artistic sky leak suppression. Input is interpolated (sky level / 15)^2.2,
// before vertex AO. Level 14 retains about 9%, level 13 less than 1%.
float skyReflectionWeight(float skylight)
{
    float x = saturate(skylight);
    x *= x;
    x *= x;
    x *= x;
    return x*x;
}

// +Y is up. The rotated upper diamond fills a square with four faces.
// Interior faces share edges. The outer ring extends the adjacent face.
vec2 octSign(vec2 p)
{
    return mix(vec2(-1),vec2(1),greaterThanEqual(p,vec2(0)));
}

vec2 environmentUV(vec3 dir, int layer)
{
    vec2 p = dir.xz/max(dot(abs(dir),vec3(1)),EPS);
    if (layer == 0) p = vec2(p.x+p.y,p.x-p.y);
    else if (dir.y < 0.0) p = (1.0-abs(p.yx))*octSign(p);
    return 0.5*p+0.5;
}

vec3 environmentDirection(ivec2 pixel, int side, int layer)
{
    // Mirror across a hemisphere boundary. On the full octahedron the
    // coordinate parallel to a crossed edge must also be reversed.
    ivec2 q = clamp(pixel,ivec2(1),ivec2(side-2));
    vec2 p = (vec2(q)-0.5)*(2.0/float(side-2))-1.0;
    if (layer == 0)
    {
        p = 0.5*vec2(p.x+p.y,p.x-p.y);
    }
    else
    {
        if (pixel.x != q.x) p.y = -p.y;
        if (pixel.y != q.y) p.x = -p.x;
    }
    float y = 1.0-abs(p.x)-abs(p.y);
    if (y < 0.0) p = (1.0-abs(p.yx))*octSign(p);
    return normalize(vec3(p.x,y,p.y));
}

vec2 environmentTexel(vec2 uv, int side, int row)
{
    return vec2(1,1+row)+uv*float(side-2);
}
#endif
