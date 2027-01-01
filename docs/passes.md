# ShaderTest2 每个 Pass 的输入、处理和输出

想跟着一个像素走，先读 [deferred2](../shaders/program/deferred/lighting_cs.glsl)。它决定这个像素是天空还是地表，计算光照与空气透视，透明绘制后再由 composite1 合成体积效果。往前找光从哪里来，往后看画面怎样显示。

按当前 [build.py](../build.py) 的 world0 入口统计，**94 个着色器文件，按名称合并成 70 项**。其中 47 个计算入口，23 组图形程序各有顶点与片元阶段，composite23 另有几何阶段。下表单列 `_a` 计算入口，便于和文件名对照。几何程序按游戏提交的物体调用，同一程序一帧可以画很多批。下表描述源码数据流，实际绘制次数与透明层顺序需要抓帧确认。

```text
加载或重建资源   setup1、2
每帧             shadow → prepare1…9 → 不透明几何
                                       ↓
                   deferred → deferred1、1_a、1_b、1_c、1_d → deferred2 → 透明绘制
                                                   ↓
屏幕 ← final ← composite4…22 ← composite2、3 ← composite1 ← composite、composite_a
                Bloom            测光、曝光      体积重建       TAA、体积积分
```

## 读表时只需要记住这些名字

| 简写 | 实际资源 | 内容 |
|---|---|---|
| C0 | colortex0，RGBA8 | 顶点着色后的 sRGB 底色、纹理透明度 |
| C1 | colortex1，RGBA8 | 世界空间着色法线、材质类别 |
| C2 | colortex2，RGBA16F | 方块光、天空光、顶点 AO、地形水膜与积水。DH 用 A 的负值记录径向距离（km）。延迟光照后复用 RGB 记录水面路径 |
| G | C0、C1、C2 | 记录材质的三张图。游戏深度缓冲单独通过 depthtex0 读取 |
| C3 | colortex3，RGBA16F | 保存线性 HDR 场景，透明阶段混入水面。延迟光照后 A 为可累积地形正深度，0 表示拒绝历史 |
| C4、C22 | 空槽 | 保留其他附件编号 |
| C5…C14 | colortex5…14，RGBA16F | 10 层 Bloom。C5 此前依次保存 GTAO、RSM 间接照度和体积贡献，composite2_a 读取其透射率后才开始 Bloom |
| C15（可选） | colortex15，RGBA32UI | 地形顶点光照经插值后写入，deferred2 按像素读取。只开高度选择不需要 C15 |
| C16 | colortex16，RGBA16F，144 × 480 | 原始双高度环境供 SH、水面和 prepare8 读取，GGX 区供 deferred2 读取 |
| C17 | colortex17，R16F，192 × 192 | 云影，prepare4_a → deferred2 和 composite_a |
| C18 | colortex18，RG16F，宽高各半 | 体积距离，composite_a → composite1 |
| C19 | colortex19，RGBA16F，宽高各 1/4 | 屏幕天空回退，deferred1 → deferred2 |
| C20 | colortex20，R8，全分辨率 | 水底直射占比，deferred2 → gbuffers_water |
| C21 | colortex21，RGBA16F，0.154 × 0.83 倍屏幕尺寸 | 空气透视网格，prepare4 → 延迟光照、水面和体积积分 |
| velocity | img_velocity，RG16F，全尺寸 | 地形像素位移，composite → final 运动诊断 |
| C23 | colortex23，RGBA16F，宽高各半 | 太阳鬼影，composite23 → final |
| C24 | colortex24，RGBA16F，1024×512 | 左半月面辐亮度，右半太阳透射剪影 |
| 场景 S | 体积合成后的 C3 | 统一供测光、Bloom 首层和最终显示读取，颜色未曝光 |
| C25 | colortex25，RGBA16F，512×128 | prepare3 写相机层地平线以下的地球贡献，prepare5 仅在启用 RSM 时读取 |
| C26 | RGBA16F，半分辨率 | GI 历史 RGB 和有符号视深。负深度仅供当帧重建 |
| C27 | RGBA16F，半分辨率 | 重投影照度与有效历史长度，仅 GI 时域开启时使用 |
| C28 | RGBA8，半分辨率 | RG 世界法线八面体编码、B 历史长度、A 帧号低 8 位。仅 GI 时域开启时使用 |
| SSBO 4 | GIVisibilityBlock，896 KiB | begin 清占用位，shadow 标记方块，deferred1_b 写六向距离，deferred1_c 查询 |
| SSBO 5 | GIProbeBlock，256 KiB | RSM_FAR 六向归一化辐照度与历史，按世界格循环寻址 |
| SSBO 3 | MeteringBlock，1024 字节 | 128 组加权对数亮度和与权重和，逐帧覆盖 |
| SSBO 0 / 1 / 2 | ExposureBlock / FrameBlock / StarBins | 曝光、照明与相机状态、星表分桶 |

自定义图像用短名表示。例如 `skyview` 写入时叫 `img_skyview`，读取时叫 `sampler_skyview`，两者指向同一份数据。资源尺寸和开关见 [shaders.properties](../shaders/shaders.properties) 与 [options.glsl](../shaders/options.glsl)。点击下表程序名可以打开实际源码。

## 1. 初始化与阴影

| 程序 | 输入 | 处理 | 输出 → 谁读 |
|---|---|---|---|
| [setup1](../shaders/program/setup/exposure_init_cs.glsl) | 曝光初值、TAA 开关 | 初始化曝光，标记历史与大气表无效，不计算 LUT | SSBO 0 → 曝光和最终显示。SSBO 1 → prepare1、2、5 |
| [setup2](../shaders/program/setup/environment_brdf_cs.glsl) | 视角余弦、粗糙度、GGX 模型 | 每个坐标用 512 个方向积分，拆成两个菲涅耳系数 | env_brdf，128×128 RG16F → deferred2 的环境镜面反射 |
| [setup3](../shaders/program/setup/gi_probes_cs.glsl) | RSM_GI 与 RSM_FAR | 清空全部探针及历史 | SSBO 5 |
| [begin](../shaders/program/begin/gi_clear_cs.glsl) | RSM_GI | 每帧清空三轴占用位，距离区稍后完整覆盖 | SSBO 4 前 384 KiB |
| [shadow](../shaders/program/shadow/shadow.glsl) | 投影物几何、光源视图与投影、gtexture 透明度 | 畸变投影，裁掉镂空纹理的透明部分，写阴影深度。RSM 开启时标记体素，写 shadowcolor0 线性反照率与有效位、shadowcolor1 八面体法线 | Iris 提供的 shadowtex1 不透明深度 → deferred2。水面单独俯视投影写 water_depth → deferred2、gbuffers_water、composite_a |

## 2. 光照准备

**为什么有 _a？** [Iris 调度说明](../IrisShaders/docs/src/content/docs/current/Reference/Shaders.Properties/ordering.mdx)指出，默认各计算程序间都有屏障，开启并发后同组只在末尾同步。prepare4 与 prepare4_a 互不依赖，composite 与 composite_a 也互不依赖。消费两者结果的体积重建单独放在 composite1。

这里计算能被许多像素复用的数据。太阳到大气采样点、天空到地表、地表到眼睛是三段不同的光程。

| 程序 | 输入 | 处理 | 输出 → 谁读 |
|---|---|---|---|
| [prepare1](../shaders/program/prepare/transmittance_lut_cs.glsl) | 高度、方向、瑞利、臭氧与 mine 的散射和吸收系数 | 读 SSBO 1 选择更新相位，每条射线积分 64 步光深。首帧全量，变化时每帧 1/4 | transmit_lut，256×64 → 多散射、天空、空气透视、直射、云和水 |
| [prepare2](../shaders/program/prepare/multiscat_cs.glsl) | transmit_lut、介质剖面、海洋地面反照率 | 读 SSBO 1 选择相位，每组 32 条镜像代表射线并行归约，同步写完整介质与气溶胶反馈 | multiscat，32×64，上下各 32×32 → prepare3、4 和屏幕天空积分 |
| [prepare3](../shaders/program/prepare/skyview_cs.glsl) | 前两张表、气溶胶波瓣 phaseLutTex、太阳方向、相机海拔 | 积分两种观察高度的晴空，不画日盘、星点和云 | skyview，512×512，海平面与相机各占 256 行 → 云、背景、晴空照明与水面 |
| [prepare4](../shaders/program/prepare/froxel_cs.glsl) | 透射、多散射、相位表、视图和投影逆矩阵、太阳方向和海拔 | 沿视锥射线积分晴空大气，到海平面以下 5 km 或大气出口 | froxel，横向单次散射、多重散射、透射率三列，纵向 16 层 → composite_a、deferred2、水面 |
| [prepare4_a](../shaders/program/prepare/cloud_environment_cs.glsl) | skyview、透射表、覆盖贴图、噪声、风场时间、天气、相机和主光方向 | 临时云原型。算低频含云环境，同时估算地面云影 | C16 原始区，136×240，海平面 104² 上半球和相机 136² 全球 → prepare5、8 和水。C17，192×192 R16F → deferred2、composite_a |
| [prepare5](../shaders/program/prepare/frame_constants_cs.glsl) | 相机层含云环境、透射表、Iris 日月方向、相机前后帧与历史标记、可选游戏时间 | 将全天空及可选环日亮区各投影到 9 个 RGB 球谐系数，选当前投影光，计算照度、角半径、TAA 抖动与历史有效性 | SSBO 1，共 512 字节，含下一帧 LUT 调度、月亮方向、相机大气高度、太阳投影和云时钟 → 地形顶点、deferred、deferred1_a、deferred2、composite、composite_a、composite1、composite23、final |
| [prepare6](../shaders/program/prepare/star_clear_cs.glsl) | 星表分桶尺寸 | 清空每个屏幕分块的链表头 | SSBO 2 的 heads → prepare7 |
| [prepare7](../shaders/program/prepare/star_project_cs.glsl) | 星方向和颜色表、太阳方向、相机矩阵、屏幕尺寸、清空后的 heads | 投影星点，按覆盖范围建立分块索引 | SSBO 2 的 records、heads、links → deferred2 |
| [prepare8](../shaders/program/prepare/sky_specular_cs.glsl) | 海平面和相机两层含云环境或晴空 skyview、GGX 重要性采样 | 为不同粗糙度预过滤天空，每个方向取 64 个样本 | C16 预过滤区，144×240，海平面四层 48²，相机四层 72² → deferred2 |
| [prepare9](../shaders/program/prepare/moon_cs.glsl) | moon.png、moon_n.png、帧日月方向 | 逐帧计算 Oren–Nayar 月面光照 | C24 左半 → deferred2、水面 |

默认关闭环境镜面，setup2 和 prepare8 仅执行空工作组，C16 原始环境仍供球谐和水面使用。

关掉临时云后，prepare4_a 只执行空工作组，composite_a 保留雾和水下积分。prepare5、prepare8 和水面改读晴空表。当前云内的多次散射用展宽波瓣近似，正式厚云的 HPVolumeCloud 扩散方案尚未接入。

## 3. 几何程序

下表按用途分组。**通用输入**包括顶点位置、纹理坐标、顶点色、法线、原版光照坐标、变换矩阵和 gtexture。**通用写入**表示采样底色、按透明度裁切、变换法线、解码光照坐标和顶点 AO，写入 G。即使名字不同，大部分入口仍指向同一份 common.glsl。对应物体若没有提交这些顶点属性，实际效果需在游戏内核对。

| 程序 | 输入 | 处理 | 输出 |
|---|---|---|---|
| [dh_terrain](../shaders/program/dh/terrain.glsl) | DH 顶点色、分类、光照、法线和可选纹理 | 在原版地形前写远景，按分类复用原版材质 | G，C2.a 为负距离 |
| [gbuffers_basic](../shaders/program/gbuffers/common.glsl) | 基础几何 | 仍走通用写入，未分出无纹理路径 | G |
| [gbuffers_line](../shaders/program/gbuffers/common.glsl) | 线段几何 | 通用写入，未单独处理线条 | G |
| [gbuffers_textured](../shaders/program/gbuffers/common.glsl) | 带纹理几何 | 通用写入 | G |
| [gbuffers_textured_lit](../shaders/program/gbuffers/common.glsl) | 带纹理和光照坐标的几何 | 通用写入，照明留到 deferred2 | G |
| [gbuffers_skytextured](../shaders/program/gbuffers/common.glsl) | 原版天空纹理 | 配置关闭，共用片元路径也会丢弃 | 无 |
| [gbuffers_clouds](../shaders/program/gbuffers/common.glsl) | 原版云几何 | 配置关闭，体积云由其他入口生成 | 无 |
| [gbuffers_terrain](../shaders/program/gbuffers/common.glsl) | 通用输入、mc_Entity、SSBO 1、天空光、降雨与湿度、噪声和雨滴法线图集 | 分类方块，抖动静态地形，生成湿润与积水，扰动水洼法线 | G，额外写 C1.a 类别与可选选层位、C2.a 水量。顶点光照开启时另写 C15。场景深度供延迟阶段读取 |
| [gbuffers_damagedblock](../shaders/program/gbuffers/common.glsl) | 破坏裂纹几何与纹理 | 通用写入，无专用贴花合成 | G |
| [gbuffers_block](../shaders/program/gbuffers/common.glsl) | 方块实体几何 | 不参与 TAA | G |
| [gbuffers_beaconbeam](../shaders/program/gbuffers/common.glsl) | 信标光柱 | 通用写入，未单独计算自发光 | G |
| [gbuffers_entities](../shaders/program/gbuffers/common.glsl) | 通用输入、entityColor | 混合受击颜色，不参与 TAA | G，非静态地形 |
| [gbuffers_armor_glint](../shaders/program/gbuffers/common.glsl) | 装备闪光几何 | 通用写入，未实现独立闪光层 | G |
| [gbuffers_spidereyes](../shaders/program/gbuffers/common.glsl) | 眼睛纹理 | 通用写入，未单独计算自发光 | G |
| [gbuffers_hand](../shaders/program/gbuffers/common.glsl) | 第一人称手与物品 | 不参与 TAA | G |
| [gbuffers_weather](../shaders/program/gbuffers/common.glsl) | 原版降水几何 | 配置关闭。地形湿润和雨滴仍读取天气信号 | 无 |
| [gbuffers_entities_translucent](../shaders/program/gbuffers/translucent.glsl) | 玩家皮肤等半透明实体、entityColor、光照贴图、天空 SH、阴影、云影和 Froxel | 前向漫射、受击颜色和透明度 | 混入 C3，清除历史深度 |
| [gbuffers_block_translucent](../shaders/program/gbuffers/translucent.glsl) | 半透明方块实体、贴图和光照 | 前向漫射 | 混入 C3，清除历史深度 |
| [gbuffers_hand_water](../shaders/program/gbuffers/translucent.glsl) | 透明手持物和手部皮肤 | 前向漫射，诊断模式标红 | 混入 C3，清除历史深度 |
| [gbuffers_water](../shaders/program/gbuffers/water.glsl) | 透明地形 ID、染色、图集、光照、opaque 快照、Froxel、环境表 | **在 deferred2 后**按 ID 分流。水面计算 SSR、双向菲涅耳、分段空气透视。使用 water_depth、直射占比和焦散贴图计算水下解析消光和水底焦散。玻璃按天光指数和方块光着色，在空气中合成空气透视后按贴图 alpha 混合 | 水面替换 C3.rgb，玻璃混入 C3.rgb，均清零 A 以拒绝历史。水面同时写 C2.rgb → composite、composite_a、composite1 |

## 4. 屏幕天空、地表照明与合成

| 程序 | 输入 | 处理 | 输出 → 谁读 |
|---|---|---|---|
| [deferred](../shaders/program/deferred/gtao_cs.glsl) | depthtex0、C1、逆投影、帧号 | 每 2×2 像素选一条视线，在三个切面内搜索双侧地平线，积分可见度和方向 | C5，半分辨率 RGBA16F。RGB 为可见度乘世界空间 Bent Normal，A 为线性视深 → deferred1_a |
| [deferred_a](../shaders/program/deferred/gi_probes_cs.glsl) | SSBO 1/4/5、阴影深度与反射图、STBN、相机格坐标 | 更新八分之一探针，失效新进入和被占用的格 | SSBO 5 → deferred1_c |
| [deferred1](../shaders/program/deferred/sky_cs.glsl) | 相机矩阵、太阳方向、海拔与大气表 | 默认在大气内启用 SkyView 时直接返回。进入太空、关闭 SkyView 或选参考模型时，沿屏幕射线算天空 | sky，宽高各 1/4 → deferred2 备用背景 |
| [deferred1_a](../shaders/program/deferred/gtao_resolve_cs.glsl) | C5、depthtex0、C1、SSBO 1、上帧 GTAO 与地形 TAA 深度 | 深度与法线筛选，重投影静态地形，限制历史 | 全分辨率 gtao_even / gtao_odd，RGB 编码方向、A 存可见度 → deferred2 与下一帧 |
| [deferred1_b](../shaders/program/deferred/gi_visibility_cs.glsl) | SSBO 4 占用位 | 标记实体格，查找空气格六个方向的首个遮挡 | SSBO 4 后 512 KiB |
| [deferred1_c](../shaders/program/deferred/gi_rsm_cs.glsl) | depthtex0、C1、可选 C2 积水标记、shadowtex1、两张 shadowcolor、stbnTex、SSBO 1/4、可选 SSBO 5 和 C17 | 半分辨率积分日月一次漫反射，依据上一帧 C28 重投影 C26 | C5 原始照度和视深、C27 重投影结果 → deferred1_d |
| [deferred1_d](../shaders/program/deferred/gi_denoise_cs.glsl) | C5、C1、可选 C27 | 3×3 平面距离与法线加权，按有效帧数累积 | C26 → deferred2，C26 和可选 C28 → 下一帧 deferred1_c |
| [deferred2](../shaders/program/deferred/lighting_cs.glsl) | depthtex0、G、SSBO 2 星点、天空与环境表、SSBO 1、阴影、空气透视 | 按深度选择下列分支，开启 RSM 时按平面距离和法线重建 C26 | C3，线性 HDR 和历史深度 → 透明绘制、TAA。img_opaque 保存地表原始光照与径向距离，或天空与零距离。C20 保存直射亮度占比 → 水面 |

**deferred2 内部的三步**共用一次计算调度。

1. **原版深度等于 1 且无 DH 地形**。[天空分支](../shaders/lib/deferred/sky.glsl)取相机高度的 skyview 或备用 sky。默认 RGB 路径对天空做一维色相修正。星点取 SSBO 2，按 moonPosition 定位月盘，读取 C24 左半的已照明月盘，遮住背后的星点。星点和日月盘按方向乘空气透射率。
2. **原版深度小于 1 或存在 DH 地形**。[地表分支](../shaders/lib/deferred/opaque.glsl)还原位置并线性化底色，计算可见的直射光后调用[地表光照](../shaders/lib/lighting/surface.glsl)。日月直射使用 shadowtex1 和 C17，天空漫射按 GTAO 的 Bent Normal 求球谐，开启环境镜面后使用 sky_specular 和 env_brdf，方块光单独计入。水下按连续水段计算焦散和解析消光，出水界面由前向阶段重新合成。在空气中使用 [Froxel](../shaders/lib/atmosphere/aerial.glsl) 合成空气透视。
3. **两个分支都执行**。写入 C3 和不透明快照，随后由 gbuffers_water 绘制透明界面。屏幕云留给体积阶段。

## 5. 时域与曝光

| 程序 | 输入 | 处理 | 输出 → 谁读 |
|---|---|---|---|
| [composite](../shaders/program/composite/taa_cs.glsl) | 透明绘制后的 C3、C2.r、depthtex0、SSBO 1、前一帧历史、投影矩阵和帧号 | 地形与水面重投影，历史 A 为正地形视深、负水面视深或零（无效），输出 velocity，逐点检查历史深度，用当前 3×3 邻域限制历史颜色后混合。无效像素直接使用当前帧 | 偶数帧写 taa_even，奇数帧写 taa_odd，均全分辨率 RGBA16F。更新 SSBO 1 完成标记 → composite1 和下一帧 |
| [composite_a](../shaders/program/composite/volume_integrate_cs.glsl) | opaque、C2、water_depth、Froxel、阴影、天空、云场、SSBO 1 | 屏幕宽高各半，积分体积光、指数高度雾、水下入散射和临时云 | C5 存有符号 RGB 与背景透射率，C18 存界面和代表距离 → composite1 |
| [composite1](../shaders/program/composite/volume_resolve_cs.glsl) | 半分辨率结果、opaque、C2、当前 TAA 或 C3、前帧体积历史、相机矩阵 | 深度感知重建，按介质与云风速重投影，限制历史并合成 | 体积与距离历史按奇偶交替写入。C3 → 场景 S，详见[体积路径](pipeline.md#共享体积路径) |
| [composite2](../shaders/program/composite/exposure_measure_cs.glsl) | 场景 S | 每格取 4×4 个样本，逐个取 log₂ 后平均并计算中心权重 | SSBO 3 局部归约结果 → composite3 |
| [composite2_a](../shaders/program/composite/solar_mask_cs.glsl) | 太阳位置、投影、depthtex0、可选 DH opaque、透射表与可选 C5 | 将日盘投影到屏幕，按遮挡与透射生成剪影 | C24 右半 → composite23、final |
| [composite3](../shaders/program/composite/exposure_adapt_cs.glsl) | SSBO 3、旧曝光、帧间隔 | 对数域归约、限制自动增益并叠加 EV 补偿。强度为零时直接设置固定增益 | SSBO 0 更新曝光 → composite4、final 和下一帧 |

关闭 TAA 后 composite 只执行空工作组。[场景读取函数](../shaders/lib/post/scene.glsl)直接返回 C3，不再分配或读取两张历史图。测光只更新标量，不会把整张场景图改成已曝光颜色。

## 6. Bloom 与最终输出

`composite4` 到 `composite13` 共用一个向下采样程序，每级宽高减半。之后 9 级用 3×3 帐篷滤波放大小图，与目标原值按有效层数加权平均。RGB 保存已曝光的均值，A 保存层数。尺寸列为宽高占屏幕的比例。1×1 层写零权重。

| 程序 | 输入 | 处理 | 输出 | 尺寸 |
|---|---|---|---|---|
| [composite4](../shaders/program/composite/bloom_downsample_cs.glsl) | 场景 S、SSBO 0 | 13 点降采样并应用曝光，默认保留全亮度 | C5 | 1/2 |
| [composite5](../shaders/program/composite/bloom_downsample_cs.glsl) | C5 | 13 点降采样 | C6 | 1/4 |
| [composite6](../shaders/program/composite/bloom_downsample_cs.glsl) | C6 | 13 点降采样 | C7 | 1/8 |
| [composite7](../shaders/program/composite/bloom_downsample_cs.glsl) | C7 | 13 点降采样 | C8 | 1/16 |
| [composite8](../shaders/program/composite/bloom_downsample_cs.glsl) | C8 | 13 点降采样 | C9 | 1/32 |
| [composite9](../shaders/program/composite/bloom_downsample_cs.glsl) | C9 | 13 点降采样 | C10 | 1/64 |
| [composite10](../shaders/program/composite/bloom_downsample_cs.glsl) | C10 | 13 点降采样 | C11 | 1/128 |
| [composite11](../shaders/program/composite/bloom_downsample_cs.glsl) | C11 | 13 点降采样 | C12 | 1/256 |
| [composite12](../shaders/program/composite/bloom_downsample_cs.glsl) | C12 | 13 点降采样 | C13 | 1/512 |
| [composite13](../shaders/program/composite/bloom_downsample_cs.glsl) | C13 | 13 点降采样 | C14 | 1/1024 |
| [composite14](../shaders/program/composite/bloom_upsample_cs.glsl) | C14 + 原 C13 | 上采样并加权平均 | C13 | 1/512 |
| [composite15](../shaders/program/composite/bloom_upsample_cs.glsl) | C13 + 原 C12 | 上采样并加权平均 | C12 | 1/256 |
| [composite16](../shaders/program/composite/bloom_upsample_cs.glsl) | C12 + 原 C11 | 上采样并加权平均 | C11 | 1/128 |
| [composite17](../shaders/program/composite/bloom_upsample_cs.glsl) | C11 + 原 C10 | 上采样并加权平均 | C10 | 1/64 |
| [composite18](../shaders/program/composite/bloom_upsample_cs.glsl) | C10 + 原 C9 | 上采样并加权平均 | C9 | 1/32 |
| [composite19](../shaders/program/composite/bloom_upsample_cs.glsl) | C9 + 原 C8 | 上采样并加权平均 | C8 | 1/16 |
| [composite20](../shaders/program/composite/bloom_upsample_cs.glsl) | C8 + 原 C7 | 上采样并加权平均 | C7 | 1/8 |
| [composite21](../shaders/program/composite/bloom_upsample_cs.glsl) | C7 + 原 C6 | 上采样并加权平均 | C6 | 1/4 |
| [composite22](../shaders/program/composite/bloom_upsample_cs.glsl) | C6 + 原 C5 | 上采样并加权平均 | C5 | 1/2 |
| [composite23](../shaders/program/composite/ghosts.glsl) | C24 第 9 级右侧太阳透射、太阳位置、投影与宽高比 | GS 生成七枚鬼影精灵，RGB 加法混合 | C23 | 1/2 |
| [final](../shaders/program/final/final.glsl) | 场景 S、SSBO 0、C5、C23、C24、noisetex | 开启 TAA_MOTION_VIEW 时读取 velocity 显示运动。常规路径在 TAA 开启时可用 TAA_CAS 做对比度自适应锐化，再将场景乘曝光，合成 Bloom 和可选太阳光晕，按需施加暗角，再做色调映射、标准 sRGB 编码（关闭 TONEMAP_SRGB 时用 Gamma 2.2）和量化抖动 | 屏幕 SDR | 全尺寸 |

默认模式 0 用归一化 Bloom 与原图混合。模式 1 在 composite4 筛亮部，在 final 按层数还原总和并加到原图。两条路径只曝光一次。SDR 默认 ACES，可选 GT7 或保色高光压缩。太阳光晕和暗角默认关闭。

## 想查某个效果时

- **晨雾如何变化？** Iris 根据 worldTime 在 04:30 至 08:30 平滑调节 morningFogStrength，06:30 达峰。全局强度随相机相对海平面的大气高度（已乘 ATM_SCALE）从 0 km 的 100% 线性降至 10 km 的 0%，区间外保持端点值。[指数雾](../shaders/lib/volume/height_fog.glsl)沿大气球壳用 Chapman 近似积分，以海平面为基准，每升高 12 m 密度降到 1/e，海平面以下不再增加。峰值消光 0.005 m⁻¹ 与双 HG 波瓣均为艺术设定。仅在 VOLUME_FOG_STEPS > 0 且开启 VOLUME_HEIGHT_FOG 时生效，随体积光一起时域上采样。
- **云随什么时间移动？** CLOUDS 页的 CLOUD_GAME_TIME 默认关闭，云场、云影和含云环境使用 frameTimeCounter。开启后按 worldDay 和 worldTime 推进，每三个游戏日完成一个噪声周期，20 TPS 下风速与默认相同。prepare5 记录游戏刻差，composite1 据此重投影，跳变超过 20 刻时丢弃云历史。
- **天空明明有云，为什么倒影里细节不同？** 屏幕用 composite_a 的当前视角云。水面 SSR 未命中且相机在空气中时用 prepare4_a 的低频环境，地面积水用 prepare8 的预过滤环境，两者都在海平面和相机高度之间就近选层。
- **关闭原版天气绘制后，地面为什么仍然湿？** gbuffers_weather 控制雨雪几何，gbuffers_terrain 仍读取 wetness 与 rainStrength。
- **哪几步会改变整幅画面的亮度？** 先看 composite2、3 的测光和曝光，再看 composite4、final 的曝光使用与 Bloom 模式。只改日盘显示亮度不会直接改变地表入射光。

继续阅读 [项目导读](overview.md)、[管线参数与实现限制](pipeline.md)、[重构计划](refactor-plan.md)。
