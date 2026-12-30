#ifndef LIGHTING_SURFACE
#define LIGHTING_SURFACE
#include "/lib/prelude.glsl"
#include "/lib/lighting/material.glsl"
#include "/lib/lighting/block_light.glsl"
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/sky_specular.glsl"
#include "/lib/universal/buffers.glsl"
#ifdef FAKE_GI_ENABLED
#include "/lib/utility/color.glsl"
#endif

uniform sampler2D {{RT_SKY_SPECULAR}};
uniform sampler2D sampler_env_brdf;

// Decoded, world-space inputs. The caller supplies the visible beam and
// diffuse sky irradiance before local sky visibility and AO are applied.
struct SurfaceInputs
{
    Material material;
    vec3 N;
    vec3 V;
    vec3 skyIrradiance;
    int environmentLayer;
    float skyVisibility;
    float reflectionVisibility;
    float blockLight;
};

vec3 shadeDirect(const SurfaceInputs s, float NoV, vec3 L, vec3 directIrradiance)
{
    if (!any(greaterThan(directIrradiance,vec3(0)))) return vec3(0);
    float NoL = saturate(dot(s.N,L));
    vec3 H = L + s.V;
    H *= inversesqrt(max(dot(H,H),EPS));
    float alpha2 = ggxAlpha2(s.material.roughness);
    float D = distributionGGX(saturate(dot(s.N,H)),alpha2);
    float vis = visibilityGGX(NoV,NoL,alpha2);
    vec3 F = mix(s.material.f0,vec3(1),schlickWeight(dot(s.V,H)));
    float diffuseLobe = diffuseBRDF(dot(s.V,L),s.material.retroWeight);
    vec3 diffuse = (1.0-F)*s.material.albedo*diffuseLobe;
    vec3 specular = D*vis*F;

    // 已完成：仅在显式启用低档近似时使用。
    /// 假gi只在较低预设下使用，高预设不用，所以需要宏包住
    #ifdef FAKE_GI_ENABLED
    /// 这些中文注释仅作开发的临时注释，最终构建不需要
    float gain = FAKE_GI_GAIN * (1.0-s.skyVisibility) * (1.0-NoL);
    vec3 tint = adjustSaturationFast(s.material.albedo,1.0+FAKE_GI_SATURATION*gain);
    diffuse += tint * INV_PI * gain;
    #endif

    return (diffuse+specular)*directIrradiance*NoL;
}

vec3 shadeEnvironment(const SurfaceInputs s, float NoV, sampler2D skyView)
{
    if (s.skyVisibility <= 0.0 && s.blockLight <= 0.0) return vec3(0);

    // Approximate directionless block light as uniform incident radiance.
    // It reaches conductors via the same DFG term, independent of skylight.
    float block = blockIrradiance(s.blockLight); /// 方块光照也是临时的
    vec3 irradiance = vec3(block);
    vec3 reflection = vec3(block * INV_PI);
    float roughness = s.material.roughness;
    if (s.skyVisibility > 0.0)
    {
        // 已完成：相机高度的天空球谐替代固定天光。
        /// 临时的值，后面使用球谐光或者ibl代替
        irradiance += s.skyVisibility * s.skyIrradiance;
        vec3 R = reflect(-s.V,s.N);
        reflection += s.reflectionVisibility * filteredSky({{RT_SKY_SPECULAR}},skyView,
                                                     R,frameBlock.sunDirection.xyz,roughness,s.environmentLayer);
    }

    // DFG is sampled at texel centers. Clamp away from the texture wrap seam.
    vec2 border = 0.5/vec2(textureSize(sampler_env_brdf,0));
    vec2 uv = clamp(vec2(NoV,roughness),border,1.0-border);
    vec2 ab = textureLod(sampler_env_brdf,uv,0.0).rg;
    vec3 specularWeight = saturate(s.material.f0*ab.x + ab.y);
    vec3 diffuse = irradiance * INV_PI * s.material.albedo;
    return mix(diffuse,reflection,specularWeight);
}

vec3 shadeSurface(const SurfaceInputs s, vec3 L, vec3 directIrradiance,
                  sampler2D skyView, out vec3 direct)
{
    /// 这个shaderpack的很多地方都是临时的，不是最终的，同时也有很多magicnumber，继续编写时需要注意这个，一旦发现疑似临时的东西先不要动或者继续写，先报告
    float NoV = saturate(dot(s.N,s.V));
    direct = shadeDirect(s,NoV,L,directIrradiance);
    return direct + shadeEnvironment(s,NoV,skyView);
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
