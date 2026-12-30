#ifndef UTILITY_PROJECTION
#define UTILITY_PROJECTION

// UV and window depth are in [0,1]. The caller owns jitter compensation.
vec3 reconstructViewPosition(mat4 inverseProjection, vec2 uv, float depth)
{
    vec4 p = inverseProjection * vec4(vec3(uv,depth)*2.0-1.0,1.0);
    return p.xyz/p.w;
}

// Perspective ray before normalization. NDC z=0 avoids the far-plane divide.
vec3 viewRayVector(mat4 inverseProjection, vec2 uv)
{
    return (inverseProjection * vec4(uv*2.0-1.0,0.0,1.0)).xyz;
}

vec3 worldRayDirection(mat4 inverseProjection, mat4 inverseView, vec2 uv)
{
    vec3 ray = (inverseProjection * vec4(uv*2.0-1.0,1.0,1.0)).xyz;
    return normalize(mat3(inverseView)*ray);
}
#endif
