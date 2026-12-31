# 从一个像素读懂 ShaderTest2

[渲染计划与设想追踪](rendering-tracker.md) · [工程规范与代码归属](coding-standards.md) · [工程重构进度](refactor-progress.md)

[逐个查看 64 个 Pass 的输入、处理、输出和对应源码](passes.md)

这是一个面向 Minecraft 主世界的 Iris 光影包。先看一块被太阳照亮、刚淋过雨的草方块。它的最终颜色由三个问题决定。

1. **光从哪里来？** 大气决定阳光到达地面时的颜色和强度，也决定从四周天空照来的光。阴影贴图和云影告诉我们直射光被挡住了多少。
2. **地面把多少光送向眼睛？** 草方块的颜色、法线、粗糙度和积水会改变反射。背对太阳时，草方块顶面还有一部分光会沿来路返回。
3. **途中发生了什么？** 地表光穿过空气后变弱，沿路又有阳光被散射进来。最后把这一帧和可信的上一帧合并，再曝光、生成 Bloom、映射到显示器。

## 一帧里的数据流

```text
加载或调整窗口 ── setup 初始化曝光、历史标记和镜面反射积分表

每帧的光照准备
  大气参数 → 透射率表 → 多重散射表 → 两张晴空环境图
                            ├→ 视锥内的空气透视网格
                            └→ 临时云环境 → 天空漫射、镜面环境、地面云影
  阴影绘制 → 从当前太阳或月亮方向看到的深度

屏幕里的物体
  不透明几何 → GBuffer → 延迟光照 → 空气透视 ─┐
  天空颜色 + 星点 + 日月盘 ─────────────────────┴→ 透明绘制（水面与玻璃）
                                                  ↓
  显示 ← 色调映射与 Bloom ← 测光与曝光 ← 体积合成 ← TAA 与半分辨率体积积分
```

这是数据依赖关系。Iris 按入口名安排实际绘制。下面按最常用的阅读顺序列出入口。

| 想看什么 | 从哪里读 | 关键数据 |
|---|---|---|
| 最终像素走哪条路 | [deferred2](../shaders/program/deferred/lighting_cs.glsl) | 深度为 1 走天空，其余走地表。写入线性 HDR 和不透明快照 |
| 草地、金属和积水从哪来 | [gbuffers_terrain](../shaders/program/gbuffers/common.glsl) 和 [材质表](../shaders/lib/materials/vanilla.glsl) | GBuffer 像一张每像素的材料清单。前三张颜色附件存底色、法线与类别、方块光与天空光、AO 和湿润度 |
| 草方块为什么亮 | [surface.glsl](../shaders/lib/lighting/surface.glsl) | 日月直射乘阴影，天空漫射来自球谐，镜面反射按粗糙度取预过滤天空。方块光独立计算 |
| 天空为什么有两张 | [prepare3](../shaders/program/prepare/skyview_cs.glsl) | 背景和天空球谐取相机层。水面、积水和金属反射按表面高度选择海平面或相机层。日月盘和星点在屏幕上单独画 |
| 远处为什么泛蓝 | [prepare4](../shaders/program/prepare/froxel_cs.glsl) 和 [空气透视采样](../shaders/lib/atmosphere/aerial.glsl) | 把视锥切成小体积单元，称为 Froxel。每条视线缓存 16 个距离上的累计单散射、多重散射和透射率 |
| 云如何影响地面和天空 | [prepare4_a](../shaders/program/prepare/cloud_environment_cs.glsl) 和 [composite_a](../shaders/program/composite/volume_integrate_cs.glsl) | 低频云供环境照明、反射和云影使用。屏幕云按当前视角单独积分 |
| 水底为什么随深度变色 | [水界面](../shaders/lib/water/surface.glsl) 和[水体光学](../shaders/lib/water/optics.glsl) | 由不透明地表与水面的距离差估算水程。按生物群系染色分别衰减三个颜色通道，再与反射合成 |
| 墙角的天光从哪里来 | [GTAO 与天空漫射](pipeline.md#gtao-与天空漫射) | 屏幕深度决定局部可见度和 Bent Normal，后者决定天空球谐的取样方向 |
| 镜头移动怎么处理 | [composite](../shaders/program/composite/taa_cs.glsl) | TAA 用相机变换找到上一帧的同一块静态地形。深度不符就舍弃历史。img_velocity 保存地形和可见水面的相机运动。实体、方块实体和手不参与 |
| 体积怎样合成 | [composite1](../shaders/program/composite/volume_resolve_cs.glsl) | 雾、水下入散射和临时云共用半分辨率积分，单独重投影和上采样。云补偿风移，水下使用 512² 俯视水深图 |
| 如何输出 | [后处理](../shaders/program/composite) | composite2、3 测光和适应，composite4 至 22 生成 Bloom，final 负责显示 |

### 三种多重散射分别管什么

- **气溶胶**用 COMPA 离线烘焙的 mine 配方。四档波瓣包含固定等效光程下气溶胶自身的多次散射。默认浓度 0.5 倍，取第一档波瓣。原始配方和贴图未改。
- **晴空大气**用 [prepare2](../shaders/program/prepare/multiscat_cs.glsl) 每帧计算 Hillaire 多重散射表。默认混合模式扣除纯气溶胶的反馈项，减少和离线波瓣重复计算的贡献。瑞利与臭氧数据来源见[大气说明](atmosphere.md)。
- **云内散射**目前是[临时原型](../shaders/lib/clouds/prototype.glsl)。用逐阶展宽的波瓣和不同光深衰减近似高阶贡献。正式厚云计划采用 HPVolumeCloud 的各向同性扩散近似，薄云边缘保留方向性。尚未接入 HP。

### 想改代码时

- 调参数先看 [options.glsl](../shaders/options.glsl)。大气倍率只影响大气空间，世界仍是 1 方块 1 m。云覆盖和云密度是两个独立参数。
- 找渲染步骤看 [program](../shaders/program)，找共享算法看 [lib](../shaders/lib)。[shaders.properties](../shaders/shaders.properties) 负责资源绑定与混合。
- [build.py](../build.py) 复制源文件、替换必要的资源字面量、生成 Iris 入口并安装。构建出的 world0 是入口集合，改动应放在源码中。
- [管线细节](pipeline.md) 记录当前行为。[重构计划](refactor-plan.md) 记录待做的事，包括透明层、水下、动态物体速度、正式云、DH 接缝和 Voxy。[开发笔记](shader-notes.md) 保留原始想法。

## 从入口找到实现

以延迟光照为例，按数据流读这三层。

1. [program/deferred/lighting_cs.glsl](../shaders/program/deferred/lighting_cs.glsl) 是 Iris 的 deferred2 入口。它按深度选择天空或地表，写入 HDR 和历史深度。
2. [lib/deferred/opaque.glsl](../shaders/lib/deferred/opaque.glsl) 从 GBuffer 重建地表，处理 TAA 偏移、顶点缓存、阴影和天空漫射，调用地表光照后合成空气透视。[天空分支](../shaders/lib/deferred/sky.glsl)单独处理天空、星点和日月盘。
3. [lib/lighting/surface.glsl](../shaders/lib/lighting/surface.glsl) 接收解码后的材质、世界空间方向和照明数据，计算直射与环境反射。修改材质的光照响应时，从这里开始，无需处理屏幕坐标或历史深度。
