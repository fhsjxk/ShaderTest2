#ifndef DEFERRED_OPAQUE
#define DEFERRED_OPAQUE
#include "/lib/deferred/bindings.glsl"
#include "/lib/utility/projection.glsl"
#include "/lib/utility/color.glsl"
#include "/lib/water/medium.glsl"
uniform int isEyeInWater;
#ifdef RSM_GI
#include "/lib/gi/resolve.glsl"
#endif
#ifdef USE_GTAO
// Split the two read paths to fit both the 16-sampler and 8-image budgets
// with hardware PCSS and optional vertex lighting enabled together.
uniform int frameCounter;
uniform sampler2D sampler_gtao_even;
layout(rgba8) uniform readonly image2D img_gtao_odd;
#endif
#include "/lib/materials/gbuffer.glsl"
#include "/lib/materials/vanilla_material.glsl"
#include "/lib/lighting/surface.glsl"
#include "/lib/lighting/sky_sh.glsl"
#include "/lib/atmosphere/skyview.glsl"
#include "/lib/atmosphere/surface_path.glsl"

layout({{RT_ALBEDO_FORMAT}}) uniform readonly image2D {{RT_ALBEDO_IMG}};
layout({{RT_LIGHTMAP_FORMAT}}) uniform readonly image2D {{RT_LIGHTMAP_IMG}};
uniform sampler2D {{RT_FROXEL}};

#include "/lib/lighting/surface_light.glsl"
#ifdef USE_VERTEX_LIGHT_BUFFER
#include "/lib/lighting/vertex.glsl"
layout(rgba32ui) uniform readonly uimage2D colorimg15;
#endif

struct DeferredSurface
{
    SurfaceInputs lighting;
    vec3 geometricN;
    vec3 viewPosition;
    float skylight;
    vec3 skyNormal;
    float viewDistance;
    vec2 airUV;
    #ifdef USE_VERTEX_LIGHT_BUFFER
    bool hasVertexLight;
    uvec4 vertexLight;
    #endif
};

// G-buffer reads plus the geometry that both the shadow lookup and the fog need.
DeferredSurface readSurfaceInputs(ivec2 pixelCoordinate, vec2 uv, float depth, vec4 lightmap, out float historyDepth)
{
    DeferredSurface s;
    s.airUV = uv;

    vec3 srgb     = imageLoad({{RT_ALBEDO_IMG}},pixelCoordinate).rgb;
    vec4 normal   = texelFetch({{RT_NORMAL}}, pixelCoordinate, 0);
    bool distant = depth == 1.0;

    int id = decodeMaterialId(normal);
    bool accumulate = false;
    #ifdef TAA_ENABLED
    accumulate = !distant && usesTerrainHistory(id);
    if (accumulate) s.airUV += frameBlock.temporal.xy;
    #endif
    #ifdef DISTANT_HORIZONS
    if (distant)
    {
        // Same camera ray, different near/far planes. C2.a stores negative km.
        vec3 ray = viewRayVector(gbufferProjectionInverse,uv);
        s.viewPosition = normalize(ray)*(-1000.0*lightmap.a);
    }
    else
    #endif
    {
        s.viewPosition = reconstructViewPosition(gbufferProjectionInverse,s.airUV,depth);
    }
    historyDepth = accumulate ? clamp(-s.viewPosition.z,0.0,HALF_MAX) : 0.0;
    float water = !isOpaqueTerrain(id) ? 0.0 : clamp(lightmap.a, 0.0, 2.0);
    s.lighting.material = vanillaMaterial(srgb, id, water);
    s.lighting.N = decodeSurfaceNormal(normal);
    // Only horizontal pools perturb N. Shadow bias stays on the receiving plane.
    s.geometricN = water > 1.0 ? vec3(0, 1, 0) : s.lighting.N;
    s.lighting.V = normalize(mat3(gbufferModelViewInverse) * -s.viewPosition);
    if (isThinSheet(s.lighting.material) && dot(s.lighting.N, s.lighting.V) < 0.0)
    {
        s.lighting.N = -s.lighting.N;
        s.geometricN = s.lighting.N;
    }
    s.viewDistance = length(s.viewPosition);
    #ifdef USE_VERTEX_LIGHT_BUFFER
    bool available = !distant && isOpaqueTerrain(id) && all(equal(imageSize(colorimg15),textureSize(depthtex0,0)));
    s.vertexLight = available ? imageLoad(colorimg15,pixelCoordinate) : uvec4(0);
    s.hasVertexLight = (s.vertexLight.a & 0xffff0000u) == VERTEX_LIGHT_TAG;
    #endif
    #ifdef LIGHTING_INDIRECT_SPECULAR
    #ifdef VERTEX_ENV_HEIGHT
    if (!distant && isOpaqueTerrain(id)) s.lighting.environmentLayer = int(normal.a > 0.5);
    else
    #endif
    s.lighting.environmentLayer = nearestEnvironment(-s.lighting.V.y*s.viewDistance);
    #endif
    // Only indirect sky lighting sees the product of sky access and local AO.
    s.skylight = saturate(lightmap.g);
    float vanillaAO = mix(1.0, saturate(lightmap.b), VANILLA_AO_STRENGTH);
    // GBuffer sky access is already raised to 2.2. Keep raw light for shadows.
    float skyAccess = skyDiffuseWeight(s.skylight);
    s.lighting.skyVisibility = skyAccess * vanillaAO;
    #ifdef FAKE_GI_ENABLED
    s.lighting.vanillaSkyVisibility = s.lighting.skyVisibility;
    #endif
    #ifdef LIGHTING_INDIRECT_SPECULAR
    s.lighting.reflectionVisibility = skyReflectionWeight(s.skylight) * vanillaAO;
    #endif
    #ifdef RSM_GI
    s.lighting.bounce = vec3(0);
    if (!distant && s.viewDistance < shadowDistance)
        s.lighting.bounce = resolveRSM(pixelCoordinate, s.lighting.N, s.viewPosition);
    #endif
    s.lighting.blockLight = saturate(lightmap.r);
    s.lighting.skyIrradiance = vec3(0);
    if (s.lighting.skyVisibility > 0.0)
    {
        vec3 skyNormal = s.lighting.N;
        #ifdef USE_GTAO
        if (!distant)
        {
            vec4 ao = (frameCounter&1)==0 ? texelFetch(sampler_gtao_even,pixelCoordinate,0)
                                          : imageLoad(img_gtao_odd,pixelCoordinate);
            s.lighting.skyVisibility = skyAccess * combineSkyVisibility(vanillaAO, ao.a);
            if (ao.a < 1.0) skyNormal = normalize(ao.rgb*2.0-1.0);
        }
        #endif
        if (isThinSheet(s.lighting.material) && dot(skyNormal, s.lighting.N) < 0.0) skyNormal = -skyNormal;
        #ifdef VERTEX_SKY_DIFFUSE
        // Bent normals and puddle ripples require per-pixel evaluation.
        if (!isThinSheet(s.lighting.material) && s.hasVertexLight && all(equal(skyNormal,s.geometricN)))
        {
            vec3 sky = vec3(unpackHalf2x16(s.vertexLight.b),unpackHalf2x16(s.vertexLight.a).x);
            s.lighting.skyIrradiance = sky;
        }
        else
        #endif
        s.lighting.skyIrradiance = skyDiffuseIrradiance(skyNormal);
        if (isThinSheet(s.lighting.material))
        {
            // SH stores cosine irradiance, so retain the hemispheric split only.
            s.lighting.skyIrradiance = mix(s.lighting.skyIrradiance,
                                          skyDiffuseIrradiance(-skyNormal), s.lighting.material.transmission);
        }
        s.skyNormal = skyNormal;
    }
    return s;
}

// The camera beam may be below the horizon while a mountain is still lit.
// Reuse the extra-atmospheric ratio (including lunar phase) for both lights.
vec3 incidentIrradiance(const DeferredSurface s, vec3 L)
{
    #ifdef VERTEX_LIGHT_TRANSMISSION
    if (s.hasVertexLight)
        return SUN_IRRADIANCE * frameBlock.directIrradiance.w
             * projectLight(vec4(1)) * decodeTransmission(s.vertexLight.r);
    #endif
    return surfaceIrradiance(-s.lighting.V * s.viewDistance, L);
}

vec3 visibleBeam(const DeferredSurface s, ivec2 pixel, out float solarOcclusion)
{
    solarOcclusion = 0.0;
    vec3 L = frameBlock.directDirection.xyz;
    vec3 receiver = s.geometricN;
    if (isThinSheet(s.lighting.material))
    {
        if (dot(receiver, L) < 0.0) receiver = -receiver;
    }
    else if (dot(s.lighting.N, L) <= 0.0 || dot(receiver, L) <= 0.0) return vec3(0);
    return attenuateBeam(incidentIrradiance(s, L), s.viewPosition, receiver, s.skylight, pixel, solarOcclusion);
}

vec3 shadeOpaquePixel(ivec2 pixel, vec2 uv, float depth, vec4 lightmap, out float historyDepth, out vec4 opaque, out float directShare)
{
    DeferredSurface s = readSurfaceInputs(pixel,uv,depth,lightmap,historyDepth);
    float solarOcclusion;
    vec3 beamRGB = visibleBeam(s, pixel, solarOcclusion);
    if (s.lighting.skyVisibility > 0.0)
    {
        s.lighting.skyIrradiance = shadowedSkyIrradiance(s.lighting.skyIrradiance, s.skyNormal,
                                                       s.lighting.material.transmission, solarOcclusion);
    }
    SurfaceLighting lighting = shadeSurface(s.lighting, frameBlock.directDirection.xyz, beamRGB, sampler_skyview);
    vec3 color = lighting.direct + lighting.environment;
    // C20 approximates the submerged direct RGB fraction before aerial perspective.
    directShare = saturate(getBrightness(lighting.direct) / max(getBrightness(color), 1e-8));
    opaque = vec4(guardHalf(color),min(s.viewDistance,HALF_MAX));
    // No exit surface drawn: assume an uninterrupted underwater segment.
    if (isEyeInWater == 1)
        return waterSegment(vec3(0),-s.lighting.V,s.viewDistance,0.0,
                            waterAbsorption(DEFAULT_WATER_TINT),color,lighting.direct);
    bool hasVertexTransmission = false;
    vec3 transmission = vec3(1);
    #ifdef VERTEX_VIEW_TRANSMISSION
    hasVertexTransmission = s.hasVertexLight;
    if (hasVertexTransmission) transmission = decodeTransmission(s.vertexLight.g);
    #endif
    AerialTransport air = surfaceAirPath({{RT_FROXEL}}, s.airUV, -s.lighting.V, s.viewDistance,
                                          hasVertexTransmission, transmission);
    return applyAerialPerspective(air, color);
}
#endif
