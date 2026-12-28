# ShaderTest2 开发笔记

共 53 条，含 16 条 TODO。按源码位置收录，保留原文与重复项。完成状态单独标记。

## shaders/lib/atmosphere/constants.glsl

- [L1](../shaders/lib/atmosphere/constants.glsl#L1)　气溶胶常量最终为基准值，最终实际值会随天气变化，暂时不用动，这些值也需要暴露给用户调整
- [L2](../shaders/lib/atmosphere/constants.glsl#L2)　目前各种宏的命名比较乱，比如“ENABLE_SPECTRAL”和“PHYSICAL_PARAM”（不仅这个例子）命名规则不统一，需要调整这些，需要可以从命名看出属于哪个部分
- [L4](../shaders/lib/atmosphere/constants.glsl#L4) · 已完成　这是一个大气比例缩放，而非km每方块，每方块总是是1m，将其与FOG_DISTANCE_SCALE统一成一个参数

## shaders/lib/atmosphere/phase.glsl

- [L2](../shaders/lib/atmosphere/phase.glsl#L2) · 已完成　！！这玩意临时补偿多重散射用的，看到这里那么修正注释

## shaders/lib/atmosphere/scattering.glsl

- [L2](../shaders/lib/atmosphere/scattering.glsl#L2) · 已完成　vec34这个名字要改，因为目前这东西只根据ENABLE_SPECTRAL宏来决定是vec3还是vec4，没有通用性，但名字很像通用的东西，这就是一个临时遗留
- [L4](../shaders/lib/atmosphere/scattering.glsl#L4) · 已完成　下面一行代码实际比较hacky的视觉拟合，需要改，但效果是需要的，后期会使用sebh的多重散射lut方案或者预计算方案

## shaders/lib/lighting/surface.glsl

- [L41](../shaders/lib/lighting/surface.glsl#L41) · 已完成　假gi只在较低预设下使用，高预设不用，所以需要宏包住
- [L43](../shaders/lib/lighting/surface.glsl#L43)　这些中文注释仅作开发的临时注释，最终构建不需要
- [L57](../shaders/lib/lighting/surface.glsl#L57) · `block`　方块光照也是临时的
- [L63](../shaders/lib/lighting/surface.glsl#L63) · 已完成　临时的值，后面使用球谐光或者ibl代替
- [L81](../shaders/lib/lighting/surface.glsl#L81)　这个shaderpack的很多地方都是临时的，不是最终的，同时也有很多magicnumber，继续编写时需要注意这个，一旦发现疑似临时的东西先不要动或者继续写，先报告
- [L88](../shaders/lib/lighting/surface.glsl#L88) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L89](../shaders/lib/lighting/surface.glsl#L89) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L90](../shaders/lib/lighting/surface.glsl#L90) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L91](../shaders/lib/lighting/surface.glsl#L91) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L92](../shaders/lib/lighting/surface.glsl#L92) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L95](../shaders/lib/lighting/surface.glsl#L95) · 已完成　这里阴影相关的一大片都是从某个示例里抄来的，也是临时实现，后期需要重构/重写，要添加pcss和各种pcf参数调整以及优化性能和效果，比如硬件pcf和阴影边缘的余弦衰减
- [L97](../shaders/lib/lighting/surface.glsl#L97) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L98](../shaders/lib/lighting/surface.glsl#L98) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L99](../shaders/lib/lighting/surface.glsl#L99) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L100](../shaders/lib/lighting/surface.glsl#L100) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理
- [L101](../shaders/lib/lighting/surface.glsl#L101) · 已完成　注意现在各处会散落这类注释，看到后记入一个md中整理

## shaders/lib/lighting/tuning.glsl

- [L5](../shaders/lib/lighting/tuning.glsl#L5)　这些值最终应该暴露给用户调整，所以迁移到shaders/options.glsl中
- [L8](../shaders/lib/lighting/tuning.glsl#L8) · 已完成　临时
- [L14](../shaders/lib/lighting/tuning.glsl#L14) · `VANILLA_ROUGHNESS`　临时
- [L17](../shaders/lib/lighting/tuning.glsl#L17) · `VANILLA_F0`　临时
- [L19](../shaders/lib/lighting/tuning.glsl#L19) · 已完成　临时

## shaders/options.glsl

- [L58](../shaders/options.glsl#L58)　选项后面的[1.0 1.25 1.5 1.75 2.0 2.5 3.0 4.0]应该允许程序化生成，在构建脚本中添加这个功能，允许选项密度指数级/幂级分布，以及高斯分布、smoothstep分布等

## shaders/program/deferred/lighting_cs.glsl

- [L55](../shaders/program/deferred/lighting_cs.glsl#L55)　注意很多值都可以从vs/ps等转移到cpu端计算的uniform比如sunDirection，尽量这么做以优化性能
- [L56](../shaders/program/deferred/lighting_cs.glsl#L56)　仓库里有两个iris文档，其中一个似乎较老，有不适用的，发现后记录下来
- [L58](../shaders/program/deferred/lighting_cs.glsl#L58) · 已完成　星星渲染实际早已实现，下一步迭代到对话中的优化方法渲染
- [L61](../shaders/program/deferred/lighting_cs.glsl#L61) · 已完成　TODO: TAA，此处只是记录，不代表在这个pass中
- [L63](../shaders/program/deferred/lighting_cs.glsl#L63) · 已完成　TODO: 草地（不是草本身，是草方块的草即草方块顶面）会有高光的backscatter，后期需要实现
- [L64](../shaders/program/deferred/lighting_cs.glsl#L64)　TODO: 使用GS生成精灵来渲染的镜头光晕，这包含在那份对话中
- [L65](../shaders/program/deferred/lighting_cs.glsl#L65)　TODO: 使用orennayar渲染的月亮，月亮贴图和法线贴图在资源中
- [L67](../shaders/program/deferred/lighting_cs.glsl#L67) · 已完成　TODO: 下雨的积水动画，法线贴图在资源中
- [L68](../shaders/program/deferred/lighting_cs.glsl#L68)　TODO: shaders\textures\projects有各种设想
- [L69](../shaders/program/deferred/lighting_cs.glsl#L69)　TODO: GTAO
- [L70](../shaders/program/deferred/lighting_cs.glsl#L70)　TODO: 这些TODO不一定是对于这个文件的
- [L71](../shaders/program/deferred/lighting_cs.glsl#L71)　TODO: 没有且不会有正经的光线追踪，但是会作为各类光线追踪模组的shaderpack发布
- [L72](../shaders/program/deferred/lighting_cs.glsl#L72)　TODO: floodfill或其它算法再光线步进做的体素体积光，给光源用，太阳的用光线步进和shadowmap，体素信息要从shadow pass获取
- [L73](../shaders/program/deferred/lighting_cs.glsl#L73)　TODO: 体积云之类的体积光照得半分辨率甚至更底，然后深度感知上采样，或者用可变速率渲染，需要taa
- [L74](../shaders/program/deferred/lighting_cs.glsl#L74)　TODO: 延迟pass里的天空渲染也是在地平线处有Aliasing，可以使用可变速率渲染
- [L75](../shaders/program/deferred/lighting_cs.glsl#L75)　TODO: 需要在某个文件中暴露各种噪声算法
- [L76](../shaders/program/deferred/lighting_cs.glsl#L76)　TODO: 高频法线贴图导致bloom闪烁的可能，有现有解决方法（过滤？）
- [L77](../shaders/program/deferred/lighting_cs.glsl#L77)　TODO: 可以提高skyview的分辨率，减低spp然后通过时域计算补充
- [L78](../shaders/program/deferred/lighting_cs.glsl#L78)　TODO: 水：低画质用法线扰动，中画质波叠加，高画质FFT？

## shaders/program/gbuffers/common.glsl

- [L42](../shaders/program/gbuffers/common.glsl#L42)　非常多临时代码，所以在多次重构，这里部分是规范的部分是临时的
- [L45](../shaders/program/gbuffers/common.glsl#L45) · 已完成　顶线到像素的变量的这名字也是随便起的

## shaders/program/gbuffers/skybasic.glsl

- [L18](../shaders/program/gbuffers/skybasic.glsl#L18)　也是临时为了出效果的

## shaders/program/gbuffers/water.glsl

- [L28](../shaders/program/gbuffers/water.glsl#L28)　水实现完全是临时的，只是为了快速看到效果，需要完全重写
- [L29](../shaders/program/gbuffers/water.glsl#L29)　水有两个渲染思路，前向渲染和延迟渲染，延迟渲染可以添加多个深度缓冲区已记录水的深度（可能会有多层水）
- [L30](../shaders/program/gbuffers/water.glsl#L30)　使用波叠加还是法线扰动还是FFT？可以使用镶嵌着色器制作几何波浪？
