// SHADER_COMP
#ifdef SHADER_COMP
#include "/lib/deferred/sky.glsl"
#include "/lib/deferred/opaque.glsl"

layout(rgba16f) uniform writeonly image2D img_opaque;
layout(r8) uniform writeonly image2D {{RT_DIRECT_SHARE_IMG}};
layout({{RT_HDR_FORMAT}}) uniform writeonly image2D {{RT_HDR_IMG}};
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

void main()
{
    ivec2 pixelCoordinate = ivec2(gl_GlobalInvocationID.xy);
    if (any(greaterThanEqual(pixelCoordinate, ivec2(viewWidth, viewHeight))))
    {
        return;
    }

    #if TRANSPARENCY_VIEW > 0
    // Start the diagnostic blend on black without allocating an extra target.
    imageStore({{RT_HDR_IMG}},pixelCoordinate,vec4(0));
    return;
    #endif
    vec2 uv = (vec2(pixelCoordinate) + 0.5) / vec2(viewWidth, viewHeight);
    float depth = texelFetch(depthtex0, pixelCoordinate, 0).r;
    vec2 clipXY = uv * 2.0 - 1.0;
    vec4 lightmap = vec4(0);
    #ifdef DISTANT_HORIZONS
    lightmap = imageLoad({{RT_LIGHTMAP_IMG}},pixelCoordinate);
    #else
    if (depth < 1.0) lightmap = imageLoad({{RT_LIGHTMAP_IMG}},pixelCoordinate);
    #endif
    bool sky = depth == 1.0 && lightmap.a >= 0.0;

    vec3 outColor;
    vec4 opaque;
    float directShare = 0.0;
    float historyDepth = 0.0;
    if (sky) {
        vec3 viewRay = mat3(gbufferModelViewInverse)
                     * (gbufferProjectionInverse * vec4(clipXY,1.0,1.0)).xyz;
        outColor = shadeSky(pixelCoordinate,uv,normalize(viewRay));
    } else {
        outColor = shadeOpaquePixel(pixelCoordinate,uv,depth,lightmap,historyDepth,opaque,directShare);
    }
    // Zero distance identifies sky. Keep the resolved sky for exit rays.
    if (sky) opaque = vec4(guardHalf(outColor),0.0);
    imageStore(img_opaque,pixelCoordinate,opaque);
    imageStore({{RT_DIRECT_SHARE_IMG}},pixelCoordinate,vec4(directShare));
    imageStore({{RT_HDR_IMG}},pixelCoordinate,vec4(guardHalf(outColor),historyDepth));
}
#endif

/// 注意很多值都可以从vs/ps等转移到cpu端计算的uniform比如sunDirection，尽量这么做以优化性能
/// 仓库里有两个iris文档，其中一个似乎较老，有不适用的，发现后记录下来
// 已完成：星表投影和分块累加均采用计算着色器。
/// 星星渲染实际早已实现，下一步迭代到对话中的优化方法渲染

// 已完成：静态地形的相机重投影与 TAA。
/// TODO: TAA，此处只是记录，不代表在这个pass中
// 已完成：只在无雪草方块顶面使用逆反射。
/// TODO: 草地（不是草本身，是草方块的草即草方块顶面）会有高光的backscatter，后期需要实现
/// TODO: 使用GS生成精灵来渲染的镜头光晕，这包含在那份对话中
// 已完成：按 Iris 日月方向实时计算月面光照。
/// TODO: 使用orennayar渲染的月亮，月亮贴图和法线贴图在资源中
// 已完成：积水表面按降雨强度播放雨滴法线序列。
/// TODO: 下雨的积水动画，法线贴图在资源中
/// TODO: shaders\textures\projects有各种设想
// 已完成，半分辨率 GTAO 与时域 Bent Normal 驱动天空漫射。
/// TODO: GTAO
/// TODO: 这些TODO不一定是对于这个文件的
/// TODO: 没有且不会有正经的光线追踪，但是会作为各类光线追踪模组的shaderpack发布
/// TODO: floodfill或其它算法再光线步进做的体素体积光，给光源用，太阳的用光线步进和shadowmap，体素信息要从shadow pass获取
// 已完成，见 program/volume 的半分辨率积分和时域重建。
/// TODO: 体积云之类的体积光照得半分辨率甚至更底，然后深度感知上采样，或者用可变速率渲染，需要taa
/// TODO: 延迟pass里的天空渲染也是在地平线处有Aliasing，可以使用可变速率渲染
/// TODO: 需要在某个文件中暴露各种噪声算法
/// TODO: 高频法线贴图导致bloom闪烁的可能，有现有解决方法（过滤？）
/// TODO: 可以提高skyview的分辨率，减低spp然后通过时域计算补充
/// TODO: 水：低画质用法线扰动，中画质波叠加，高画质FFT？
