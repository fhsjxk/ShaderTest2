// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/prelude.glsl"
#include "/lib/universal/buffers.glsl"
#include "/lib/lighting/brdf.glsl"
#include "/lib/lighting/tuning.glsl"
#include "/lib/utility/color.glsl"
#include "/lib/lighting/shadow.glsl"
#include "/lib/atmosphere/all.glsl"

uniform sampler2D depthtex0;
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
uniform sampler2D noisetex;
uniform sampler2D {{RT_ALBEDO}};
uniform sampler2D {{RT_NORMAL}};
uniform sampler2D {{RT_LIGHTMAP}};
uniform sampler2D {{RT_HDR}};
uniform sampler2D sampler_sky;
uniform sampler2D sampler_froxel;
uniform sampler2D sampler_transmit_lut;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;
uniform float viewWidth;
uniform float viewHeight;

/// 注意很多值都可以从vs/ps等转移到cpu端计算的uniform比如sunDirection，尽量这么做以优化性能
/// 仓库里有两个iris文档，其中一个似乎较老，有不适用的，发现后记录下来
/// 星星渲染实际早已实现，下一步迭代到对话中的优化方法渲染

/// TODO: TAA，此处只是记录，不代表在这个pass中
/// TODO: 草地（不是草本身，是草方块的草即草方块顶面）会有高光的backscatter，后期需要实现
/// TODO: 使用GS生成精灵来渲染的镜头光晕，这包含在那份对话中
/// TODO: 使用orennayar渲染的月亮，月亮贴图和法线贴图在资源中
/// TODO: 下雨的积水动画，法线贴图在资源中
/// TODO: shaders\textures\projects有各种设想
/// TODO: GTAO
/// TODO: 这些TODO不一定是对于这个文件的
/// TODO: 没有且不会有正经的光线追踪，但是会作为各类光线追踪模组的shaderpack发布
/// TODO: floodfill或其它算法再光线步进做的体素体积光，给光源用，太阳的用光线步进和shadowmap，体素信息要从shadow pass获取
/// TODO: 体积云之类的体积光照得半分辨率甚至更底，然后深度感知上采样，或者用可变速率渲染，需要taa
/// TODO: 延迟pass里的天空渲染也是在地平线处有Aliasing，可以使用可变速率渲染
/// TODO: 需要在某个文件中暴露各种噪声算法
/// TODO: 高频法线贴图导致bloom闪烁的可能，有现有解决方法（过滤？）
/// TODO: 可以提高skyview的分辨率，减低spp然后通过时域计算补充
/// TODO: 水：低画质用法线扰动，中画质波叠加，高画质FFT？


layout({{RT_HDR_FORMAT}}) uniform writeonly image2D {{RT_HDR_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

// prepare5 provides frame-wide solar irradiance and direction.
#include "/program/deferred/sky.glsl"
#include "/program/deferred/surface.glsl"

// ═══ Entry point ═════════════════════════════════════════════

// Routes each pixel to the sky or the surface path and applies aerial
// perspective to the latter. All the work lives in the functions above.
void main()
{
    ivec2 pixelCoordinate = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(pixelCoordinate, ivec2(viewWidth, viewHeight))))
    {
        return;
    }

    vec2 uv = (vec2(pixelCoordinate) + 0.5) / vec2(viewWidth, viewHeight);
    float depth = texelFetch(depthtex0, pixelCoordinate, 0).r;
    vec2 clipXY = uv * 2.0 - 1.0;

    float eyeRadius = cameraRadiusKm();

    // ═══ Sky pixels ═════════════════════════════════════════════
    // The sky path integrates the atmosphere to infinity and returns, so the
    // surface path never sees a sky pixel.
    if (depth == 1.0)
    {
        vec3 viewRay = mat3(gbufferModelViewInverse)
                     * (gbufferProjectionInverse * vec4(clipXY, 1.0, 1.0)).xyz;
        imageStore({{RT_HDR_IMG}}, pixelCoordinate,
                   vec4(shadeSky(pixelCoordinate, uv, normalize(viewRay), eyeRadius), 1.0));
        return;
    }

    // ═══ Surface pixels ═════════════════════════════════════════
    SurfaceInputs surface = readSurfaceInputs(pixelCoordinate, uv, clipXY, depth);
    surface.sunIrradiance = frameBlock.sunIrradiance.rgb;
    vec3 outColor = shadeSurface(surface);

    // ═══ Aerial perspective ═════════════════════════════════════
    // Only surfaces get fog. Sky pixels already integrate the whole atmosphere
    // to infinity through IMG_SKY, so fogging them again would count the same
    // air twice; what they see is a different ray segment, not a double count.
    outColor = applyAerialPerspective(sampler_froxel, outColor, uv,
                                      surface.viewDistance);

    // Nothing non-finite may reach RT_HDR: one NaN poisons the exposure measure
    // (log2 of it) and bloom turns it into a full-brightness dot, because min()
    // returns the *other* operand for a NaN on some drivers. Guarded per
    // GUARD_LEVEL -- the half-float ceiling is clamped, NaN is left to show.
    outColor = guardHalf(outColor);

    imageStore({{RT_HDR_IMG}}, pixelCoordinate, vec4(outColor, 1.0));
}
#endif
