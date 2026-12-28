#ifndef LUNAR_SURFACE
#define LUNAR_SURFACE
#include "/lib/celestial/moon.glsl"
uniform sampler2D moonAlbedoTex;
uniform sampler2D moonNormalTex;

// The supplied object-space normal map is non-linear. Median channel codes
// measured against the projected sphere at component steps of 0.1.
float lunarComponent(float code) {
    const float knots[21] = float[21](0,6,19,34,51,67,83,99,112,125,137,
                                      147,157,165,173,180,186,192,197,202,206);
    int lo = 0, hi = 20;
    while (hi-lo > 1) {
        int mid = (lo+hi)/2;
        if (code < knots[mid]) hi = mid;
        else lo = mid;
    }
    return (float(lo)+saturate((code-knots[lo])/(knots[hi]-knots[lo])))*0.1-1.0;
}

// Simplified Oren-Nayar. The tangent-plane projection cancels the
// sine factors in the relative azimuth term.
vec3 lunarSurface(vec2 p, mat3 discToWorld, vec3 V, vec3 sun) {
    vec2 uv = vec2(p.x,-p.y)*0.5+0.5;
    vec3 c = textureLod(moonNormalTex,uv,0.0).rgb*255.0;
    vec3 localN = vec3(lunarComponent(c.r),lunarComponent(c.g),lunarComponent(c.b));
    vec3 N = normalize(discToWorld*localN);
    float nl = dot(N,sun);
    float nv = dot(N,V);
    if (nl <= 0.0 || nv <= 0.0) return vec3(0);
    const float variance = (PI/6.0)*(PI/6.0);
    const float A = 1.0-0.5*variance/(variance+0.33);
    const float B = 0.45*variance/(variance+0.09);
    float projected = max(dot(sun,V)-nl*nv,0.0);
    float diffuse = nl*(A+B*projected/max(nl,nv))*INV_PI;
    vec3 srgb = textureLod(moonAlbedoTex,uv,0.0).rgb;
    vec3 albedo = mix(pow((srgb+0.055)/1.055,vec3(2.4)),srgb/12.92,lessThanEqual(srgb,vec3(0.04045)));
    // Mean linear Y of the supplied disc. At opposition the projected
    // mean of the Oren-Nayar angular factor is 2A/3 + B/2.
    const float meanY = 0.2967;
    return albedo*diffuse*(MOON_ALBEDO/(meanY*(2.0*A/3.0+0.5*B)));
}

// Intersect the view ray with the projected disc. Only covered pixels
// sample the two source maps. Dark terrain still occludes background stars.
vec3 lunarBackground(vec3 ray, vec3 moon, vec3 sun, vec4 trans, vec3 background) {
    if (dot(ray,moon) <= 0.0) return background;
    vec3 offset = cross(ray,moon)/MOON_SIN_RADIUS;
    if (dot(offset,offset) >= 1.0) return background;
    float tilt = radians(sunPathRotation);
    vec3 pole = vec3(0,-sin(tilt),cos(tilt));
    vec3 right = normalize(cross(moon,pole));
    vec3 up = cross(right,moon);
    vec2 p = vec2(dot(ray,right),dot(ray,up))/MOON_SIN_RADIUS;
    vec3 disc = lunarSurface(p,mat3(right,up,-moon),-ray,sun);
    return disc*SUN_IRRADIANCE*projectLight(trans);
}
#endif
