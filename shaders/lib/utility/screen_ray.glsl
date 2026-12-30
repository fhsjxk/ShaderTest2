#ifndef UTILITY_SCREEN_RAY
#define UTILITY_SCREEN_RAY

// The rasterized origin is inside the OpenGL clip volume. Intersect its
// outgoing ray with all six planes before dividing by w, including near.
float screenRayExit(vec4 origin, vec4 direction, float limitM)
{
    vec3 positive = (origin.www-origin.xyz)/max(direction.xyz-direction.www,vec3(1e-12));
    vec3 negative = (origin.www+origin.xyz)/max(-direction.xyz-direction.www,vec3(1e-12));
    vec3 exitM = min(positive,negative);
    return min(limitM,min(exitM.x,min(exitM.y,exitM.z)));
}

// Pixel position, t/w and 1/w are affine along the projected segment.
// Recover distance in metres as z/w, even for a foreshortened ray.
vec4 screenRayPoint(vec4 clip, float t, vec2 size, vec2 jitterUV)
{
    float k = 1.0/clip.w;
    return vec4((clip.xy*(0.5*k)+0.5-jitterUV)*size,t*k,k);
}

#endif
