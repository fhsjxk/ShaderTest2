# ShaderTest2 每个 Pass 的输入、处理和输出

想跟着一个像素走，先读 [deferred2](../shaders/program/deferred/lighting_cs.glsl)。它决定这个像素是天空还是地表，把光照、空气和云合成到同一张 HDR 图。往前找光从哪里来，往后看画面怎样显示。

按当前 [build.py](../build.py) 的 world0 入口统计，**77 个着色器文件，按名称合并成 56 项**。其中 36 个计算入口，20 组图形程序各有顶点与片元阶段，星空另有一个几何阶段。下表单列 `_a` 计算入口，便于和文件名对照。几何程序按游戏提交的物体调用，同一程序一帧可以画很多批。下表描述源码数据流，实际绘制次数与透明层顺序需要抓帧确认。

```text
加载或重建资源   setup1、2
每帧             shadow → prepare1…8 → 不透明几何、天空星点
                                       ↓
                   deferred1、1_a → deferred2 → 透明绘制
                                                   ↓
屏幕 ← final ← composite3…21 ← composite1、2 ← composite
                Bloom            测光、曝光       TAA
```

## 读表时只需要记住这些名字

| 简写 | 实际资源 | 内容 |
|---|---|---|
| C0 | colortex0，RGBA8 | 顶点着色后的 sRGB 底色、纹理透明度 |
| C1 | colortex1，RGBA8 | 世界空间着色法线、材质类别 |
| C2 | colortex2，RGBA16F | 方块光、天空光、顶点 AO、地形水膜与积水 |
| G | C0、C1、C2 | 记录材质的三张图。游戏深度缓冲单独通过 depthtex0 读取 |
| C3 | colortex3，RGBA16F | 先放星点，再放线性 HDR 场景，透明阶段混入水面。延迟光照后 A 是可累积地形的正向视图深度，0 表示拒绝历史 |
| C4 | colortex4，RG16F | 宽高各为屏幕 1/32，保存对数亮度及中心权重 |
| C5…C14 | colortex5…14，RGBA16F | 从大到小的 10 层 Bloom |
| C15（可选） | colortex15，RGBA32UI | 地形顶点光照经插值后写入，deferred2 按像素读取。只开高度选择不需要 C15 |
| 场景 S | TAA 开启时的当帧历史图，关闭时的 C3 | 统一供测光、Bloom 首层和最终显示读取，颜色未曝光 |
| SSBO 0 / 1 / 2 | ExposureBlock / FrameBlock / StarBins | 曝光标量、照明与相机状态、可选星表分桶 |

自定义图像用短名表示。例如 `skyview` 写入时叫 `img_skyview`，读取时叫 `sampler_skyview`，两者指向同一份数据。资源尺寸和开关见 [shaders.properties](../shaders/shaders.properties) 与 [options.glsl](../shaders/options.glsl)。点击下表程序名可以打开实际源码。

## 1. 初始化与阴影

| 程序 | 输入 | 处理 | 输出 → 谁读 |
|---|---|---|---|
| [setup1](../shaders/program/setup/exposure_init_cs.glsl) | 曝光初值、TAA 开关 | 初始化曝光，标记历史无效 | SSBO 0 → 曝光和最终显示。SSBO 1 → prepare5 |
| [setup2](../shaders/program/setup/environment_brdf_cs.glsl) | 视角余弦、粗糙度、GGX 模型 | 每个坐标用 512 个方向积分，拆成两个菲涅耳系数 | env_brdf，128×128 RG16F → deferred2 的环境镜面反射 |
| [shadow](../shaders/program/shadow/shadow.glsl) | 投影物几何、光源视图与投影、gtexture 透明度 | 畸变投影，裁掉镂空纹理的透明部分，写阴影深度 | Iris 提供的 shadowtex1 不透明深度 → deferred2。当前不读取彩色阴影 |

## 2. 光照准备

**为什么有 `_a`？** 按 [Iris 计算调度说明](../IrisShaders/docs/src/content/docs/current/Reference/Shaders.Properties/ordering.mdx)，同一编号下的多个计算入口共享组末的内存屏障。prepare4 写空气网格，prepare4_a 写云环境和云影，两者互不读对方的结果。prepare5 才读取云环境。同样，deferred1 写备用天空，deferred1_a 写屏幕云，deferred2 才合成。单独给每项分配编号也可行，但需要顺延后续消费者，增加同步点。

这里计算能被许多像素复用的数据。太阳到大气采样点、天空到地表、地表到眼睛是三段不同的光程。

| 程序 | 输入 | 处理 | 输出 → 谁读 |
|---|---|---|---|
| [prepare1](../shaders/program/prepare/transmittance_lut_cs.glsl) | 高度、方向、瑞利、臭氧与 mine 的散射和吸收系数 | 每条射线沿大气积分 64 步光深，计算透射率 | transmit_lut，256×64 → 多散射、天空、空气透视、直射、云和水 |
| [prepare2](../shaders/program/prepare/multiscat_cs.glsl) | transmit_lut、介质剖面、海洋地面反照率 | Hillaire 多散射近似，分开计算完整介质与气溶胶反馈 | multiscat，32×64，上下各 32×32 → prepare3、4 和屏幕天空积分 |
| [prepare3](../shaders/program/prepare/skyview_cs.glsl) | 前两张表、气溶胶波瓣 phaseLutTex、太阳方向、相机海拔 | 积分两种观察高度的晴空，不画日盘、星点和云 | skyview，512×512，海平面与相机各占 256 行 → 云、背景、晴空照明与水面 |
| [prepare4](../shaders/program/prepare/froxel_cs.glsl) | 透射、多散射、相位表、视图和投影逆矩阵、太阳方向和海拔 | 沿每条视锥射线从入气点累计到地面或大气出口 | froxel，横向单次散射、多重散射、透射率三列，纵向 16 层 → deferred1_a、deferred2 |
| [prepare4_a](../shaders/program/prepare/cloud_environment_cs.glsl) | skyview、透射表、覆盖贴图、噪声、风场时间、天气、相机和主光方向 | 临时云原型。算低频含云环境，同时估算地面云影 | cloud_env，192×192 两层 → prepare5、8 和水。cloud_shadow，192×192 R16F → deferred2 |
| [prepare5](../shaders/program/prepare/frame_constants_cs.glsl) | 相机层含云环境、透射表、Iris 日月方向、相机前后帧与历史标记 | 将天空投影到 9 个球谐系数，选当前投影光，计算照度、角半径、TAA 抖动与历史有效性 | SSBO 1，共 288 字节 → 地形顶点、deferred2、composite |
| [prepare6](../shaders/program/prepare/star_clear_cs.glsl) | 星表分桶尺寸 | 仅 COMPUTE_STARS 开启时清空每个屏幕分块的链表头 | SSBO 2 的 heads → prepare7。关闭 COMPUTE_STARS 时空操作 |
| [prepare7](../shaders/program/prepare/star_project_cs.glsl) | 星方向和颜色表、太阳方向、相机矩阵、屏幕尺寸、清空后的 heads | 可选计算星空。投影星点，按覆盖范围建立分块索引 | SSBO 2 的 records、heads、links → deferred2。关闭 COMPUTE_STARS 时空操作 |
| [prepare8](../shaders/program/prepare/sky_specular_cs.glsl) | 海平面和相机两层含云环境或晴空 skyview、GGX 重要性采样 | 为不同粗糙度预过滤天空，每个方向取 64 个样本 | sky_specular，96×384，每个高度四层 96×48 → deferred2 |

关掉临时云后，prepare4_a 和 deferred1_a 只执行空工作组。prepare5、prepare8 和水面改读晴空表。当前云内的多次散射用展宽波瓣近似，正式厚云的 HPVolumeCloud 扩散方案尚未接入。

## 3. 几何程序

下表按用途分组。**通用输入**包括顶点位置、纹理坐标、顶点色、法线、原版光照坐标、变换矩阵和 gtexture。**通用写入**表示采样底色、按透明度裁切、变换法线、解码光照坐标和顶点 AO，写入 G。即使名字不同，大部分入口仍指向同一份 common.glsl。对应物体若没有提交这些顶点属性，实际效果需在游戏内核对。

| 程序 | 输入 | 处理 | 输出 |
|---|---|---|---|
| [gbuffers_basic](../shaders/program/gbuffers/common.glsl) | 基础几何 | 仍走通用写入，未分出无纹理路径 | G |
| [gbuffers_line](../shaders/program/gbuffers/common.glsl) | 线段几何 | 通用写入，未单独处理线条 | G |
| [gbuffers_textured](../shaders/program/gbuffers/common.glsl) | 带纹理几何 | 通用写入 | G |
| [gbuffers_textured_lit](../shaders/program/gbuffers/common.glsl) | 带纹理和光照坐标的几何 | 通用写入，照明留到 deferred2 | G |
| [gbuffers_skybasic](../shaders/program/gbuffers/skybasic.glsl) | 天空网格、星方向和颜色表、相机矩阵、太阳方向 | 默认由计算着色器绘制星点，此处不发射几何。关闭计算星空后启用 GS 对照 | C3 临时星点 → deferred2 的天空分支 |
| [gbuffers_skytextured](../shaders/program/gbuffers/common.glsl) | 原版天空纹理 | 配置关闭，共用片元路径也会丢弃 | 无 |
| [gbuffers_clouds](../shaders/program/gbuffers/common.glsl) | 原版云几何 | 配置关闭，体积云由其他入口生成 | 无 |
| [gbuffers_terrain](../shaders/program/gbuffers/common.glsl) | 通用输入、mc_Entity、SSBO 1、天空光、降雨与湿度、噪声和雨滴法线图集 | 分类方块，抖动静态地形，生成湿润与积水，扰动水洼法线 | G，额外写 C1.a 类别与可选选层位、C2.a 水量。顶点光照开启时另写 C15。场景深度供延迟阶段读取 |
| [gbuffers_damagedblock](../shaders/program/gbuffers/common.glsl) | 破坏裂纹几何与纹理 | 通用写入，无专用贴花合成 | G |
| [gbuffers_block](../shaders/program/gbuffers/common.glsl) | 方块实体几何 | 通用写入，未使用地形分类表 | G |
| [gbuffers_beaconbeam](../shaders/program/gbuffers/common.glsl) | 信标光柱 | 通用写入，未单独计算自发光 | G |
| [gbuffers_entities](../shaders/program/gbuffers/common.glsl) | 通用输入、entityColor | 混合实体受击等颜色后通用写入 | G，非静态地形 |
| [gbuffers_armor_glint](../shaders/program/gbuffers/common.glsl) | 装备闪光几何 | 通用写入，未实现独立闪光层 | G |
| [gbuffers_spidereyes](../shaders/program/gbuffers/common.glsl) | 眼睛纹理 | 通用写入，未单独计算自发光 | G |
| [gbuffers_hand](../shaders/program/gbuffers/common.glsl) | 第一人称手与物品 | 通用写入，不参与静态地形重投影 | G |
| [gbuffers_weather](../shaders/program/gbuffers/common.glsl) | 原版降水几何 | 配置关闭。地形湿润和雨滴仍读取天气信号 | 无 |
| [gbuffers_hand_water](../shaders/program/gbuffers/hand_water.glsl) | 透明手持物 | 正常路径丢弃片元，透明诊断模式绘制手持物几何 | 仅诊断时混入 C3 |
| [gbuffers_water](../shaders/program/gbuffers/water.glsl) | 透明地形 ID、染色、图集、光照、opaque 快照、Froxel、环境表 | **在 deferred2 后**按 ID 分流。水面计算 SSR、双向菲涅耳、分段空气透视。使用直射占比和焦散贴图计算水下解析消光和水底焦散。玻璃按贴图 alpha 混合 | 水面替换 C3.rgb，玻璃混入 C3.rgb，均清零 A 以拒绝历史 |

## 4. 屏幕天空、地表照明与合成

| 程序 | 输入 | 处理 | 输出 → 谁读 |
|---|---|---|---|
| [deferred1](../shaders/program/deferred/sky_cs.glsl) | 相机矩阵、太阳方向、海拔与大气表 | 默认在大气内启用 SkyView 时直接返回。进入太空、关闭 SkyView 或选参考模型时，沿屏幕射线算天空 | sky，宽高各 1/8 → deferred2 备用背景 |
| [deferred1_a](../shaders/program/deferred/clouds_cs.glsl) | depthtex0、相机矩阵、天气与噪声、透射率、skyview、froxel | 临时屏幕云。遇不透明表面停止步进，按代表距离计算被云替换部分的前景空气 | cloud_view，宽高各 1/3。RGB 为预乘云辐亮度，A 为云透射率 → deferred2 |
| [deferred2](../shaders/program/deferred/lighting_cs.glsl) | depthtex0、G、星点、天空与环境表、SSBO 1、阴影、空气透视、屏幕云 | 按深度选择下列分支，最后合成云 | C3，线性 HDR 和历史深度 → 透明绘制、TAA。img_opaque 保存地表原始光照与径向距离，或天空与零距离。img_direct_share 保存直射亮度占比 → 水面 |

**deferred2 内部的三步**共用一次计算调度。

1. **深度等于 1**。[天空分支](../shaders/lib/deferred/sky.glsl)取相机高度的 skyview 或备用 sky。默认 RGB 路径对天空做一维色相修正。星点取 C3 或 SSBO 2，按 moonPosition 定位月盘，实时读取 moon.png 和 moon_n.png，遮住背后的星点。星点和日月盘按方向乘空气透射率。
2. **深度小于 1**。[地表分支](../shaders/lib/deferred/opaque.glsl)还原位置并线性化底色，计算可见的直射光后调用[地表光照](../shaders/lib/lighting/surface.glsl)。日月直射使用 shadowtex1 和 cloud_shadow，环境漫射用球谐，镜面反射用 sky_specular 和 env_brdf，方块光单独计入。相机在水中时按连续水段计算水底焦散和解析消光，遇到出水界面由前向阶段重新合成。相机在空气中时使用 [Froxel](../shaders/lib/atmosphere/aerial.glsl) 合成空气透视。默认逐像素查地表入射透射率，出射透射率读取网格。
3. **两个分支都执行**。[屏幕云合成](../shaders/lib/clouds/composite.glsl)按深度筛选附近的云样本，计算 `云的预乘颜色 + 云透射率 × 背景`。关云或水下看不透明地表时跳过。之后才轮到上表的 gbuffers_water。

## 5. 时域与曝光

| 程序 | 输入 | 处理 | 输出 → 谁读 |
|---|---|---|---|
| [composite](../shaders/program/post/taa_cs.glsl) | 透明绘制后的 C3、SSBO 1、前一帧历史、投影矩阵和帧号 | 静态地形重投影，逐点检查历史深度，用当前 3×3 邻域限制历史颜色后混合。无效像素直接使用当前帧 | 偶数帧写 taa_even，奇数帧写 taa_odd，均全分辨率 RGBA16F。更新 SSBO 1 完成标记 → 场景 S 和下一帧 |
| [composite1](../shaders/program/post/exposure/measure_cs.glsl) | 场景 S | 每格取 4×4 个样本，逐个取 log₂ 后平均并计算中心权重 | C4.r 为对数亮度，C4.g 为权重 → composite2 |
| [composite2](../shaders/program/post/exposure/adapt_cs.glsl) | C4、旧曝光、帧间隔 | 对数域归约、限制自动增益并叠加 EV 补偿。强度为零时直接设置固定增益 | SSBO 0 更新为本帧曝光 → composite3、final 和下一帧 |

关闭 TAA 后 composite 只执行空工作组。[场景读取函数](../shaders/lib/post/scene.glsl)直接返回 C3，不再分配或读取两张历史图。测光只更新标量，不会把整张场景图改成已曝光颜色。

## 6. Bloom 与最终输出

`composite3` 到 `composite12` 共用一个向下采样程序，每级宽高减半。之后 9 级使用 3×3 帐篷滤波向上累加。`小图 + 原目标` 表示先放大小图，再加上目标中已有的内容。尺寸列表示输出宽高分别占屏幕的比例，目标缩到 1×1 时跳过写入。

| 程序 | 输入 | 处理 | 输出 | 尺寸 |
|---|---|---|---|---|
| [composite3](../shaders/program/post/bloom/downsample_cs.glsl) | 场景 S、SSBO 0 | 13 点降采样并应用曝光，默认保留全亮度 | C5 | 1/2 |
| [composite4](../shaders/program/post/bloom/downsample_cs.glsl) | C5 | 13 点降采样 | C6 | 1/4 |
| [composite5](../shaders/program/post/bloom/downsample_cs.glsl) | C6 | 13 点降采样 | C7 | 1/8 |
| [composite6](../shaders/program/post/bloom/downsample_cs.glsl) | C7 | 13 点降采样 | C8 | 1/16 |
| [composite7](../shaders/program/post/bloom/downsample_cs.glsl) | C8 | 13 点降采样 | C9 | 1/32 |
| [composite8](../shaders/program/post/bloom/downsample_cs.glsl) | C9 | 13 点降采样 | C10 | 1/64 |
| [composite9](../shaders/program/post/bloom/downsample_cs.glsl) | C10 | 13 点降采样 | C11 | 1/128 |
| [composite10](../shaders/program/post/bloom/downsample_cs.glsl) | C11 | 13 点降采样 | C12 | 1/256 |
| [composite11](../shaders/program/post/bloom/downsample_cs.glsl) | C12 | 13 点降采样 | C13 | 1/512 |
| [composite12](../shaders/program/post/bloom/downsample_cs.glsl) | C13 | 13 点降采样 | C14 | 1/1024 |
| [composite13](../shaders/program/post/bloom/upsample_cs.glsl) | C14 + 原 C13 | 上采样并累加 | C13 | 1/512 |
| [composite14](../shaders/program/post/bloom/upsample_cs.glsl) | C13 + 原 C12 | 上采样并累加 | C12 | 1/256 |
| [composite15](../shaders/program/post/bloom/upsample_cs.glsl) | C12 + 原 C11 | 上采样并累加 | C11 | 1/128 |
| [composite16](../shaders/program/post/bloom/upsample_cs.glsl) | C11 + 原 C10 | 上采样并累加 | C10 | 1/64 |
| [composite17](../shaders/program/post/bloom/upsample_cs.glsl) | C10 + 原 C9 | 上采样并累加 | C9 | 1/32 |
| [composite18](../shaders/program/post/bloom/upsample_cs.glsl) | C9 + 原 C8 | 上采样并累加 | C8 | 1/16 |
| [composite19](../shaders/program/post/bloom/upsample_cs.glsl) | C8 + 原 C7 | 上采样并累加 | C7 | 1/8 |
| [composite20](../shaders/program/post/bloom/upsample_cs.glsl) | C7 + 原 C6 | 上采样并累加 | C6 | 1/4 |
| [composite21](../shaders/program/post/bloom/upsample_cs.glsl) | C6 + 原 C5 | 上采样并累加 | C5 | 1/2 |
| [final](../shaders/program/post/final.glsl) | 场景 S、SSBO 0、C5、noisetex | 原场景乘曝光，与已曝光的 Bloom 合成，然后色调映射、Gamma、暗角和量化抖动 | 屏幕 SDR | 全尺寸 |

默认 `BLOOM_MODE = 0` 以混合权重合成整张图的模糊结果。模式 1 会在 composite3 先筛亮部，final 再加法合成。Bloom 已经用过曝光，final 不会再给它乘一次。色调映射默认 ACES 拟合，可选 GT7。打开 DEBUG_VIEW 可以看场景、底色、法线和光照数据四个象限。

## 想查某个效果时

- **天空明明有云，为什么倒影里细节不同？** 屏幕用 deferred1_a 的当前视角云。水面 SSR 未命中且相机在空气中时用 prepare4_a 的低频环境，地面积水用 prepare8 的预过滤环境，两者都在海平面和相机高度之间就近选层。
- **关闭原版天气绘制后，地面为什么仍然湿？** gbuffers_weather 控制雨雪几何，gbuffers_terrain 仍读取 wetness 与 rainStrength。
- **哪几步会改变整幅画面的亮度？** 先看 composite1、2 的测光和曝光，再看 composite3、final 的曝光使用与 Bloom 模式。只改日盘显示亮度不会直接改变地表入射光。

继续阅读 [项目导读](overview.md)、[管线参数与实现限制](pipeline.md)、[重构计划](refactor-plan.md)。
