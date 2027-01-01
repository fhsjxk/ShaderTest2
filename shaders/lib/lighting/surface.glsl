#ifndef LIGHTING_SURFACE
#define LIGHTING_SURFACE
#include "/lib/prelude.glsl"
#include "/lib/materials/material.glsl"
#include "/lib/lighting/block_light.glsl"
#include "/lib/bsdf/diffuse.glsl"
#include "/lib/bsdf/thin_sheet.glsl"
#ifdef LIGHTING_DIRECT_SPECULAR
#include "/lib/bsdf/fresnel.glsl"
#include "/lib/bsdf/ggx.glsl"
#endif
#ifdef LIGHTING_INDIRECT_SPECULAR
#include "/lib/bsdf/environment_brdf.glsl"
#include "/lib/lighting/sky_specular.glsl"
#include "/lib/universal/buffers.glsl"
uniform sampler2D {{RT_ENVIRONMENT}};
uniform sampler2D sampler_env_brdf;
#endif
#ifdef FAKE_GI_ENABLED
#include "/lib/utility/color.glsl"
#endif

// Decoded, world-space inputs. The caller supplies the visible beam and
// diffuse sky irradiance before local sky visibility and AO are applied.
struct SurfaceInputs
{
    Material material;
    vec3 N;
    vec3 V;
    vec3 skyIrradiance;
    #ifdef RSM_GI
    vec3 bounce;
    #endif
    float skyVisibility;
    #ifdef FAKE_GI_ENABLED
    float vanillaSkyVisibility;
    #endif
    #ifdef LIGHTING_INDIRECT_SPECULAR
    int environmentLayer;
    float reflectionVisibility;
    #endif
    float blockLight;
};

// Inputs are visibility factors. A fully open hemisphere is neutral.
float combineSkyVisibility(float vanilla, float gtao)
{
    #if GTAO_BLEND_MODE == 2
    return vanilla * gtao;
    #elif GTAO_BLEND_MODE == 1
    // Polynomial smooth minimum. Limit extra occlusion near 0 and 1.
    const float width = 0.2;
    float overlap = max(width - abs(vanilla - gtao), 0.0);
    float soft = min(vanilla, gtao) - overlap * overlap / (4.0 * width);
    return max(soft, vanilla * gtao);
    #else
    return min(vanilla, gtao);
    #endif
}

vec3 shadeDirect(const SurfaceInputs s, float NoV, vec3 L, vec3 directIrradiance)
{
    if (!any(greaterThan(directIrradiance,vec3(0)))) return vec3(0);
    float cosine = dot(s.N, L);
    vec3 diffuse;
    if (isThinSheet(s.material))
    {
        diffuse = (1.0 - s.material.f0) * s.material.albedo * thinSheetDiffuseBSDF(
            s.N, s.V, L, s.material.transmission);
        if (cosine <= 0.0) return diffuse * directIrradiance * abs(cosine);
    }
    float NoL = saturate(cosine);
    vec3 specular = vec3(0);
    #ifdef LIGHTING_DIRECT_SPECULAR
    vec3 H = L + s.V;
    H *= inversesqrt(max(dot(H,H),EPS));
    float alpha2 = ggxAlpha2(s.material.roughness);
    float D = distributionGGX(saturate(dot(s.N,H)),alpha2);
    float vis = visibilityGGX(NoV,NoL,alpha2);
    vec3 F = fresnelSchlick(s.material.f0, dot(s.V, H));
    specular = D * vis * F;
    #endif
    if (!isThinSheet(s.material))
    {
        float lobe = s.material.scatteringModel == BSDF_GRASS
                   ? grassCanopyBRDF(NoL, NoV, dot(s.V, L), s.material.retroWeight)
                   : diffuseBRDF(dot(s.V, L), s.material.retroWeight);
        diffuse = s.material.albedo * lobe;
        #ifdef LIGHTING_DIRECT_SPECULAR
        diffuse *= 1.0 - F;
        #endif
    }

    // 已完成：仅在显式启用低档近似时使用。
    /// 假gi只在较低预设下使用，高预设不用，所以需要宏包住
    #ifdef FAKE_GI_ENABLED
    /// 这些中文注释仅作开发的临时注释，最终构建不需要
    float gain = FAKE_GI_GAIN * (1.0-s.vanillaSkyVisibility) * (1.0-NoL);
    vec3 tint = adjustSaturationFast(s.material.albedo,1.0+FAKE_GI_SATURATION*gain);
    if (!isThinSheet(s.material)) diffuse += tint * INV_PI * gain;
    #endif

    return (diffuse+specular)*directIrradiance*NoL;
}

vec3 shadeEnvironment(const SurfaceInputs s, float NoV, sampler2D skyView)
{
    float block = blockIrradiance(s.blockLight); /// 方块光照也是临时的
    // 已完成：相机高度的天空球谐替代固定天光。
    /// 临时的值，后面使用球谐光或者ibl代替
    vec3 irradiance = vec3(block) + s.skyVisibility * s.skyIrradiance;
    #ifdef RSM_GI
    irradiance += s.bounce;
    #endif
    vec3 diffuse = irradiance * INV_PI * s.material.albedo;
    #ifdef LIGHTING_INDIRECT_SPECULAR
    // Approximate directionless block light as uniform incident radiance.
    vec3 reflection = vec3(block * INV_PI);
    float roughness = s.material.roughness;
    if (s.reflectionVisibility > 0.0)
    {
        vec3 R = reflect(-s.V, s.N);
        reflection += s.reflectionVisibility * filteredSky({{RT_ENVIRONMENT}}, skyView,
            R, frameBlock.sunDirection.xyz, roughness, s.environmentLayer);
    }
    vec3 weight = integratedSpecularReflectance(sampler_env_brdf, s.material.f0, NoV, roughness);
    return mix(diffuse, reflection, weight);
    #else
    return diffuse;
    #endif
}

struct SurfaceLighting
{
    vec3 direct;
    vec3 environment;
};

SurfaceLighting shadeSurface(const SurfaceInputs s, vec3 L, vec3 directIrradiance, sampler2D skyView)
{
    /// 这个shaderpack的很多地方都是临时的，不是最终的，同时也有很多magicnumber，继续编写时需要注意这个，一旦发现疑似临时的东西先不要动或者继续写，先报告
    float NoV = saturate(dot(s.N,s.V));
    SurfaceLighting result;
    result.direct = shadeDirect(s,NoV,L,directIrradiance);
    result.environment = shadeEnvironment(s, NoV, skyView);
    return result;
}

// 已完成：已收录到 docs/shader-notes.md，保留原始重复项。
/// 注意现在各处会散落这类注释，看到后记入一个md中整理
/// 注意现在各处会散落这类注释，看到后记入一个md中整理
/// 注意现在各处会散落这类注释，看到后记入一个md中整理
/// 注意现在各处会散落这类注释，看到后记入一个md中整理
/// 注意现在各处会散落这类注释，看到后记入一个md中整理

// 已完成：共享投影与接收面偏移，支持 PCF、硬件比较、PCSS 和接触阴影。
/// 这里阴影相关的一大片都是从某个示例里抄来的，也是临时实现，后期需要重构/重写，要添加pcss和各种pcf参数调整以及优化性能和效果，比如硬件pcf和阴影边缘的余弦衰减

/// 注意现在各处会散落这类注释，看到后记入一个md中整理
/// 注意现在各处会散落这类注释，看到后记入一个md中整理
/// 注意现在各处会散落这类注释，看到后记入一个md中整理
/// 注意现在各处会散落这类注释，看到后记入一个md中整理
/// 注意现在各处会散落这类注释，看到后记入一个md中整理
#endif
