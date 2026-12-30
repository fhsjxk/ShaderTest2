#ifndef LIGHTING_GTAO
#define LIGHTING_GTAO
#include "/lib/utility/sampling.glsl"
#include "/lib/utility/noise.glsl"
#include "/lib/universal/screen.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/materials/gbuffer.glsl"
#include "/lib/materials/vanilla.glsl"
uniform int frameCounter;

vec3 gtaoPosition(vec2 uv, float depth) {
    vec4 p = gbufferProjectionInverse*vec4(uv*2.0-1.0,depth*2.0-1.0,1.0);
    return p.xyz/p.w;
}

// Integrate dot(N,D) sin(theta) and its vector moment from 0 to theta.
// D = V cos(theta) + T sin(theta). Return (visibility, moment.V, moment.T).
vec3 gtaoArc(float angle, float nv, float nt) {
    float s = sin(angle), c = cos(angle);
    float ss = s*s, cc = c*c;
    return vec3(0.5*(nv*ss + nt*(angle-s*c)),
                (nv*(1.0-c*cc) + nt*s*ss)/3.0,
                (nv*s*ss + nt*(2.0-3.0*c+c*cc))/3.0);
}

// Search one side of a slice. A flat tangent plane leaves the arc intact.
float gtaoHorizon(ivec2 pixel, ivec2 size, vec2 offset, vec2 jitter,
                  vec3 point, vec3 V, vec3 N, float edge, float noise) {
    float horizon = edge;
    const int STEPS = 4;
    for (int i=0; i<STEPS; ++i) {
        float t = (float(i)+noise)/float(STEPS);
        ivec2 tap = pixel + ivec2(round(offset*t*t));
        if (all(equal(tap,pixel))) continue;
        if (any(lessThan(tap,ivec2(0))) || any(greaterThanEqual(tap,size))) break;
        float depth = texelFetch(depthtex0,tap,0).r;
        if (depth >= 1.0) continue;
        vec2 uv = (vec2(tap)+0.5)/vec2(size)+jitter;
        vec3 delta = gtaoPosition(uv,depth)-point;
        float d2 = dot(delta,delta);
        if (dot(delta,N) <= max(0.002,0.00005*-point.z)) continue;
        float falloff = 1.0-smoothstep(0.16,1.0,d2/(GTAO_RADIUS*GTAO_RADIUS));
        float cosine = dot(delta,V)*inversesqrt(max(d2,1e-10));
        horizon = max(horizon,mix(edge,cosine-0.015,falloff));
    }
    return horizon;
}

vec4 integrateGTAO(ivec2 pixel, ivec2 size) {
    float depth = texelFetch(depthtex0,pixel,0).r;
    if (depth >= 1.0) return vec4(0);
    vec4 packedN = texelFetch({{RT_NORMAL}},pixel,0);
    int id = decodeMaterialId(packedN);
    bool stable = usesTerrainHistory(id);
    vec2 jitter = stable ? frameBlock.temporal.xy : vec2(0);
    vec2 uv = (vec2(pixel)+0.5)/vec2(size)+jitter;
    vec3 point = gtaoPosition(uv,depth);
    vec3 V = normalize(-point);
    mat3 toWorld = mat3(gbufferModelViewInverse);
    vec3 worldN = decodeSurfaceNormal(packedN);
    vec3 N = transpose(toWorld)*worldN;
    float nv = dot(N,V);
    if (nv <= 0.001) return vec4(worldN,-point.z);

    vec3 X = normalize(cross(vec3(0,1,0),V));
    vec3 Y = cross(V,X);
    vec2 scale = 0.5*vec2(size)/vec2(gbufferProjectionInverse[0][0],gbufferProjectionInverse[1][1]);
    float seed = interleavedGradientNoise(vec2(pixel/2));
    vec2 sequence = temporalSequence(seed,stable ? frameCounter : 0);
    float rotation = sequence.x;
    float radial = sequence.y;
    const int SLICES = 3;
    float blocked = 0.0, total = 0.0;
    vec3 moment = vec3(0);
    for (int i=0; i<SLICES; ++i) {
        float phi = (float(i)+rotation)*PI/float(SLICES);
        vec3 axis = X*cos(phi)+Y*sin(phi);
        vec2 footprint = (axis.xy-axis.z*V.xy/V.z)*scale*(GTAO_RADIUS/-point.z);
        for (int side=-1; side<=1; side+=2) {
            vec3 T = axis*float(side);
            float nt = dot(N,T);
            float end = atan(nv,-nt);
            float edge = cos(end);
            vec3 arc = gtaoArc(end,nv,nt);
            total += arc.x;
            float h = gtaoHorizon(pixel,size,footprint*float(side),jitter,point,V,N,edge,radial);
            if (h <= edge) continue;
            vec3 loss = arc-gtaoArc(acos(clamp(h,-1.0,1.0)),nv,nt);
            blocked += loss.x;
            moment += loss.y*V+loss.z*T;
        }
    }
    // The unobstructed cosine-weighted mean direction is 2N/3. Subtract
    // only the blocked moment so an open plane keeps its exact normal.
    float visibility = saturate(1.0-blocked/max(total,EPS));
    vec3 bent = N*(2.0/3.0)-moment/max(total,EPS);
    vec3 direction = dot(bent,N)>0.001 ? normalize(toWorld*bent) : worldN;
    return vec4(direction*max(visibility,0.001),min(-point.z,HALF_MAX));
}
#endif
