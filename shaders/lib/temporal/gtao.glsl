#ifndef TEMPORAL_GTAO
#define TEMPORAL_GTAO
#include "/lib/temporal/history.glsl"
#include "/lib/utility/projection.glsl"
#include "/lib/temporal/half_grid.glsl"
#include "/lib/materials/gbuffer.glsl"
#include "/lib/materials/vanilla.glsl"
uniform sampler2D depthtex0;
uniform sampler2D {{RT_NORMAL}};
uniform sampler2D {{RT_HALF}};
layout(rgba8) uniform image2D img_gtao_even;
layout(rgba8) uniform image2D img_gtao_odd;

// RGB is a unit world-space bent normal, A is diffuse accessibility.
// The matching previous linear depth is already in terrain TAA history.
vec4 gtaoHistory(vec3 previous, ivec2 size, vec3 normal, vec4 current, vec2 range)
{
    if (previous.z <= 0.0 || any(lessThan(previous.xy,vec2(0))) ||
        any(greaterThanEqual(previous.xy,vec2(1)))) return current;
    vec2 p = previous.xy*vec2(size)-0.5;
    float total = 0.0;
    vec4 sum = vec4(0);
    for (int i=0; i<4; ++i)
    {
        ivec2 offset = ivec2(i&1,i>>1);
        ivec2 tap = ivec2(floor(p))+offset;
        if (any(lessThan(tap,ivec2(0))) || any(greaterThanEqual(tap,size))) continue;
        float z = previousTexel(tap).a;
        if (z <= 0.0 || abs(z-previous.z)>max(0.025,0.008*previous.z)) continue;
        vec4 h = (frameCounter&1)==0 ? imageLoad(img_gtao_odd,tap) : imageLoad(img_gtao_even,tap);
        h.xyz = h.xyz*2.0-1.0;
        vec2 w = mix(1.0-fract(p),fract(p),vec2(offset));
        float weight = w.x*w.y*smoothstep(0.25,0.75,dot(normal,h.xyz));
        sum += weight*h;
        total += weight;
    }
    if (total <= EPS) return current;
    vec4 history = sum/total;
    float trust = 1.0-smoothstep(0.15,0.5,abs(history.a-current.a));
    history.a = clamp(history.a,range.x-0.06,range.y+0.06);
    return mix(current,history,GTAO_HISTORY_WEIGHT*total*trust);
}

vec4 resolveGTAO(ivec2 pixel, ivec2 size)
{
    float depth = texelFetch(depthtex0,pixel,0).r;
    if (depth >= 1.0) return vec4(0,0,0,1);
    vec4 data = texelFetch({{RT_NORMAL}},pixel,0);
    vec3 normal = decodeSurfaceNormal(data);
    vec2 uv = (vec2(pixel)+0.5)/vec2(size);
    float z = -reconstructViewPosition(gbufferProjectionInverse,uv,depth).z;
    ivec2 halfSize = textureSize({{RT_HALF}},0);
    vec2 p = halfGridPosition(uv,halfSize,size,frameCounter);
    float total = 0.0;
    vec4 sum = vec4(0);
    vec2 range = vec2(1,0);
    for (int i=0; i<4; ++i)
    {
        ivec2 offset = ivec2(i&1,i>>1);
        ivec2 tap = clamp(ivec2(floor(p))+offset,ivec2(0),halfSize-1);
        vec4 h = texelFetch({{RT_HALF}},tap,0);
        float error = abs(h.w-z)/max(0.025,0.015*z);
        if (h.w <= 0.0 || error >= 2.0) continue;
        ivec2 source = halfGridTap(tap,halfSize,size,frameCounter);
        vec3 n = decodeSurfaceNormal(texelFetch({{RT_NORMAL}},source,0));
        vec2 w = mix(1.0-fract(p),fract(p),vec2(offset));
        float weight = w.x*w.y*(1.0-smoothstep(0.2,2.0,error))*smoothstep(0.6,0.95,dot(normal,n));
        if (weight <= 0.0) continue;
        float access = clamp(length(h.xyz),0.001,1.0);
        sum += weight*vec4(h.xyz/access,access);
        total += weight;
        range = vec2(min(range.x,access),max(range.y,access));
    }
    vec4 result = total>EPS ? sum/total : vec4(normal,1);
    if (total>EPS && frameBlock.temporal.z>0.5 && usesTerrainHistory(decodeMaterialId(data)))
        result = gtaoHistory(reprojectTerrain(uv,z),size,normal,result,range);
    vec3 bent = dot(result.xyz,normal)>EPS ? normalize(result.xyz) : normal;
    return vec4(0.5*bent+0.5,result.a);
}
#endif
