#ifndef DEFERRED_OPAQUE
#define DEFERRED_OPAQUE
#include "/lib/deferred/bindings.glsl"
#include "/lib/water/medium.glsl"
uniform int isEyeInWater;
#include "/lib/materials/gbuffer.glsl"
#include "/lib/lighting/surface.glsl"
#include "/lib/lighting/sky_sh.glsl"
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/transmittance.glsl"
#include "/lib/atmosphere/aerial.glsl"
#ifdef ATM_PER_PIXEL_VIEW
#include "/lib/atmosphere/optical_path.glsl"
#endif

uniform sampler2D depthtex0;
layout({{RT_ALBEDO_FORMAT}}) uniform readonly image2D {{RT_ALBEDO_IMG}};
uniform sampler2D {{RT_NORMAL}};
layout({{RT_LIGHTMAP_FORMAT}}) uniform readonly image2D {{RT_LIGHTMAP_IMG}};
uniform sampler2D sampler_froxel;

#include "/lib/lighting/shadow.glsl"
#ifdef TEMP_VOLUMETRIC_CLOUDS
#include "/lib/clouds/shadow.glsl"
#endif
#ifdef USE_VERTEX_LIGHT_BUFFER
#include "/lib/lighting/vertex.glsl"
layout(rgba32ui) uniform readonly uimage2D colorimg15;
#endif

struct DeferredSurface {
    SurfaceInputs lighting;
    vec3 geometricN;
    vec3 viewPosition;
    float skylight;
    float viewDistance;
    vec2 airUV;
    #ifdef USE_VERTEX_LIGHT_BUFFER
    bool terrain;
    uvec4 vertexLight;
    #endif
};

// G-buffer reads plus the geometry that both the shadow lookup and the fog need.
DeferredSurface readSurfaceInputs(ivec2 pixelCoordinate, vec2 uv, float depth, out float historyDepth)
{
    DeferredSurface s;
    s.airUV = uv;

    vec3 srgb     = imageLoad({{RT_ALBEDO_IMG}},pixelCoordinate).rgb;
    vec4 normal   = texelFetch({{RT_NORMAL}}, pixelCoordinate, 0);
    vec4 lightmap = imageLoad({{RT_LIGHTMAP_IMG}},pixelCoordinate);

    int id = decodeMaterialId(normal);
    bool accumulate = false;
    #ifdef ENABLE_TAA
    accumulate = usesTerrainHistory(id);
    if (accumulate) s.airUV += frameBlock.temporal.xy;
    #endif
    vec3 NDCPosition = vec3(s.airUV*2.0-1.0, depth * 2.0 - 1.0);
    vec4 view = gbufferProjectionInverse * vec4(NDCPosition,1.0);
    s.viewPosition = view.xyz / view.w;
    historyDepth = accumulate ? clamp(-s.viewPosition.z,0.0,HALF_MAX) : 0.0;
    float water = id == MAT_OTHER ? 0.0 : clamp(lightmap.a, 0.0, 2.0);
    s.lighting.material = vanillaMaterial(srgb, id, water);
    s.lighting.N = decodeSurfaceNormal(normal);
    // Only horizontal pools perturb N. Shadow bias stays on the receiving plane.
    s.geometricN = water > 1.0 ? vec3(0, 1, 0) : s.lighting.N;
    s.lighting.V = normalize(mat3(gbufferModelViewInverse) * -s.viewPosition);
    s.viewDistance = length(s.viewPosition);
    #ifdef USE_VERTEX_LIGHT_BUFFER
    s.terrain = id != MAT_OTHER;
    s.vertexLight = s.terrain ? imageLoad(colorimg15,pixelCoordinate) : uvec4(0);
    #endif
    #ifdef VERTEX_ENV_HEIGHT
    if (id != MAT_OTHER) s.lighting.environmentLayer = int(normal.a > 0.5);
    else
    #endif
    s.lighting.environmentLayer = nearestEnvironment(-s.lighting.V.y*s.viewDistance);
    // Only indirect sky lighting sees the product of sky access and local AO.
    s.skylight = saturate(lightmap.g);
    s.lighting.skyVisibility = s.skylight * saturate(lightmap.b);
    s.lighting.blockLight = saturate(lightmap.r);
    s.lighting.skyIrradiance = vec3(0);
    if (s.lighting.skyVisibility > 0.0) {
        #ifdef VERTEX_SKY_DIFFUSE
        // Preserve per-pixel ripple normals on standing water.
        if (s.terrain && all(equal(s.lighting.N,s.geometricN))) {
            vec3 sky = vec3(unpackHalf2x16(s.vertexLight.b),unpackHalf2x16(s.vertexLight.a).x);
            s.lighting.skyIrradiance = sky;
        } else
        #endif
        s.lighting.skyIrradiance = skyDiffuseIrradiance(s.lighting.N);
    }
    return s;
}

// The camera beam may be below the horizon while a mountain is still lit.
// Reuse the extra-atmospheric ratio (including lunar phase) for both lights.
vec3 incidentIrradiance(const DeferredSurface s, vec3 L) {
    #ifdef VERTEX_LIGHT_TRANSMISSION
    if (s.terrain)
        return SUN_IRRADIANCE * frameBlock.directIrradiance.w
             * projectLight(vec4(1)) * decodeTransmission(s.vertexLight.r);
    #endif
    #ifdef ATM_PER_PIXEL_LIGHT
    return SUN_IRRADIANCE * frameBlock.directIrradiance.w *
           surfaceBeam(sampler_transmit_lut,-s.lighting.V*s.viewDistance,L);
    #else
    return frameBlock.directIrradiance.rgb;
    #endif
}

vec3 visibleBeam(const DeferredSurface s, ivec2 pixel) {
    vec3 L = frameBlock.directDirection.xyz;
    float NoL = saturate(dot(s.lighting.N,L));
    if (NoL <= 0.0 || dot(s.geometricN,L) <= 0.0) return vec3(0);
    vec3 irradiance = incidentIrradiance(s,L);
    if (!any(greaterThan(irradiance,vec3(0)))) return vec3(0);

    float visibility = directVisibility(s.viewPosition,s.geometricN,s.skylight,pixel);
    #ifdef TEMP_VOLUMETRIC_CLOUDS
    visibility *= cloudShadow(mat3(gbufferModelViewInverse)*s.viewPosition,
                              frameBlock.directDirection.xyz);
    #endif
    return irradiance * visibility;
}

vec3 shadeOpaquePixel(ivec2 pixel, vec2 uv, float depth, out float historyDepth, out vec4 opaque, out float directShare) {
    DeferredSurface s = readSurfaceInputs(pixel,uv,depth,historyDepth);
    vec3 beamRGB = visibleBeam(s,pixel);
    vec3 direct;
    vec3 color = shadeSurface(s.lighting,frameBlock.directDirection.xyz,beamRGB,sampler_skyview,direct);
    const vec3 luma = vec3(0.2126,0.7152,0.0722);
    directShare = saturate(dot(direct,luma)/max(dot(color,luma),1e-8));
    opaque = vec4(guardHalf(color),min(s.viewDistance,HALF_MAX));
    // No exit surface drawn: assume an uninterrupted underwater segment.
    if (isEyeInWater == 1)
        return waterSegment(vec3(0),-s.lighting.V,s.viewDistance,0.0,
                            waterAbsorption(DEFAULT_WATER_TINT),color,direct);
    float h = cameraAltitudeKm();
    float distanceKm = s.viewDistance * ATM_KM_PER_BLOCK;
    vec3 ray = -s.lighting.V;
    vec2 interval = airInterval(h,ray.y);
    AerialTransport air = sampleAerial(sampler_froxel,s.airUV,interval,ray.y,distanceKm);
    #ifdef VERTEX_VIEW_TRANSMISSION
    if (s.terrain) {
        air.transmission = decodeTransmission(s.vertexLight.g);
        return applyAerialPerspective(air,color);
    }
    #endif
    #ifdef ATM_PER_PIXEL_VIEW
    air.transmission = viewTransmission(h,ray,interval,distanceKm);
    #endif
    return applyAerialPerspective(air,color);
}
#endif
