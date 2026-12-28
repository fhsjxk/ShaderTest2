# 主世界渲染管线

[逐个查看 56 个 Pass 的输入、处理、输出和对应源码](passes.md)

第一次阅读建议先看[从一个像素读懂 ShaderTest2](overview.md)。本文记录当前代码。设计目标见[目标架构](rendering-architecture.md)，后续任务见[重构计划](refactor-plan.md)。实际的资源声明在 [shaders.properties](../shaders/shaders.properties)，入口映射和颜色附件表在 [build.py](../build.py)。

## 天空如何照亮地表

| 阶段 | 写入 | 谁读取它 |
| --- | --- | --- |
| setup2 | 128 × 128 RG16F，GGX 方向反射率的两个积分项。加载或调整分辨率时生成 | deferred2 按视角和感知粗糙度读取 |
| prepare1、2 | 透射率和多重散射表 | 天空、空气透视、太阳直射 |
| prepare3 | 512 × 512 RGBA16F。前 256 行是海平面，后 256 行是相机高度。两层都不含日盘、星点和显示修色 | 镜面反射按海拔选层。球谐漫射和默认屏幕天空取相机层 |
| prepare4 | 屏幕视锥中的单散射、多重散射与透射率 | deferred2 在地表光照后合成空气透视 |
| prepare4_a | 临时云原型。两层低频含云环境与地面云影 | prepare5、prepare8、水面和地表直射 |
| prepare5 | SSBO 1 的前三个 vec4 保存当前主光照度、主光方向与阴影角半径正切、太阳方向，随后九个 vec4 保存天空球谐系数。前 192 字节是光照，后 96 字节是时域相机状态 | deferred2 用主光计算直射，用世界空间法线重建漫射照度 |
| prepare6、7 | 计算星表的分块链表 | 仅屏幕星点 |
| prepare8 | 96 × 384 RGBA16F，两个高度各四层 96 × 48 的 GGX 预过滤天空，对应感知粗糙度 0.0625、0.25、0.5625、1 | 地表镜面反射。按平方分层，采样时开平方还原层坐标。晴空保留粗糙度 0 的端点 |
| deferred1、2 | 屏幕天空回退图和线性 HDR | 后续透明绘制及可选 TAA |
| composite | 透明绘制后执行地形 TAA | 当帧地形结果 → composite1，前帧留作重投影 |
| composite_a | 在半分辨率积分雾、水下介质、临时云 | 辐亮度差值、透射率和距离 → composite1 |
| composite1 | 全分辨率重建，体积历史单独重投影，与场景合成 | C3 → composite2 测光、composite4 的首层 Bloom、final |

除 setup2 外，光照表每帧更新。TAA 在光照与透明合成之后才读取历史颜色。关闭屏幕天空 LUT 只切换背景算法。相机层仍须生成，否则反射和漫射会读到过期数据。

[球谐投影](../shaders/program/prepare/frame_constants_cs.glsl)用一个工作组。128 个方位各沿极角取 64 个样本，在几何地平线处分段。积分权重取每个角域的立体角，避免直接平均非均匀的 SkyView 纹素。归约后乘以实球谐基的归一化系数与余弦核，保留 0 至 2 阶。结果已经包含投影余弦，Lambert 着色只需乘反照率再除以 π。系数可为负，重建后才截去负值。

[地表着色](../shaders/lib/lighting/surface.glsl)将直射、环境、方块光分开。直射的 GGX 与镜面环境积分共用同一粗糙度定义和 Smith 遮蔽项。天空光等级乘顶点 AO 调制环境项。方块光按各向均匀的入射场近似，辐亮度取方块照度除以 π，使用同一张 GGX 方向反射率表。这样室内金属也能反射方块光，天空可见度只作用于天光。日盘显示补偿和一维色相修正均不参与环境照明。

## 计算阶段选项

反射比较表面到海平面和相机的垂直距离。海平面 64、相机 100 时，表面 Y ≤ 82 选海平面层，高于 82 选相机层。相机在海平面以下时比较方向自动反转。两层等距时取海平面，跨过分界时可能出现跳变。球谐漫射仍由相机层积分。

四项在 [options.glsl](../shaders/options.glsl) 中默认关闭，均可独立选择。

| 开关 | 关闭时 | 开启时 |
|---|---|---|
| VERTEX_LIGHT_TRANSMISSION | 按 ATM_PER_PIXEL_LIGHT 选择表面查表或相机近似 | 地形顶点计算入射光透射，阴影和 BRDF 仍逐像素 |
| VERTEX_VIEW_TRANSMISSION | 按 ATM_PER_PIXEL_VIEW 选择逐像素积分或 Froxel | 地形顶点积分出射透射，散射仍来自 Froxel |
| VERTEX_SKY_DIFFUSE | 用着色法线逐像素重建天空漫射照度 | 地形顶点按法线求球谐，涟漪扰动处回退到逐像素 |
| VERTEX_ENV_HEIGHT | 按像素高度比较 | 地形和前向水面在顶点算垂直距离平方之差的一半，插值后按符号选层，避免对离散编号插值 |

前三项任一开启时，[地形阶段](../shaders/lib/lighting/vertex.glsl)在片元插值完成后写入 C15。前两通道分别存压缩的入射和视线透射率，后两通道保存半精度 RGB 漫射照度。单张 4K RGBA32UI 约 126.6 MiB，实际分配还取决于 Iris。高度选层单独使用 C1.a 的最高位，255 仍表示非地形。顶点很密、遮挡多或三角形很大时应分别比较 GPU 时间与插值误差。

**镜面环境为何用两张表？** prepare8 生成的 sky_specular 回答某方向、某粗糙度能看到什么颜色。setup2 的 env_brdf 用 128 × 128 个视角和粗糙度组合、每格 512 个方向，预积分 GGX 响应。deferred2 取出 A、B，用 `clamp(F0 × A + B, 0, 1)` 在漫射与镜面间分配权重。64 KiB 的 RG16F 表与天气、太阳位置无关。该分离近似会损失部分掠射角下的方向细节。

## 静态地形的时域抗锯齿

`ENABLE_TAA` 默认开启，`TAA_HISTORY_WEIGHT` 默认 0.88，表示上一帧的最大混合权重。当前只对有可靠相机运动的静态地形执行亚像素采样和历史累积。

1. [setup1](../shaders/program/setup/exposure_init_cs.glsl) 将历史标记为无效。[prepare5](../shaders/lib/temporal/camera.glsl) 计算八帧零均值抖动和当前视图到上一帧视图的变换。相机位置的整数与小数部分分别求差。FrameBlock 的第 192、256、272 字节分别开始存放变换矩阵、上一帧完成标记与尺寸模式、抖动与有效性等参数。
2. [地形顶点阶段](../shaders/program/gbuffers/common.glsl)在裁剪空间减去采样偏移，[地表重建](../shaders/lib/deferred/opaque.glsl)时补回。colortex3 的 RGB 保存未曝光的线性场景颜色，A 保存以米为单位的正向视图深度。天空、已分类植被、实体和手等写入零深度，前向水面通过独立 alpha 混合把深度清零。
3. [时域重建](../shaders/lib/temporal/resolve.glsl)在无抖动的像素中心计算上一帧 UV，二者的差就是相机运动，无需另存速度图。历史双线性过滤前逐个检验四个邻点的深度，排除出屏、深度不匹配及不参与累积的样本。当前帧 3 × 3 邻域提供 YCoCg 范围和方差，镜头运动与亮度突变会降低历史权重。
4. [composite](../shaders/program/post/taa_cs.glsl)按帧号奇偶只读上一张、只写当前张，并更新完成标记。两张全分辨率 RGBA16F 自定义图像各保存 RGB 与当前深度，跨帧保留，4K 合计约 126.6 MiB。关闭 TAA 时不分配地形和体积历史，取消时域抖动，composite 仅保留一个空工作组。composite1 在同一像素直接读写 C3。

历史在首帧、帧号不连续、窗口尺寸或视角模式变化、眼部介质变化、明显变焦或转向、跨帧位移达到 8 m、日照或降雨突变时丢弃。当前只生成主世界入口，重新执行 setup1 会清除有效标记。实体、手、植被、水和远景的独立速度仍需后续实现。云使用独立于地形的体积历史，地形上的云影与湿地高光按亮度变化调低历史权重。

## 原版地表与降雨

GBuffer 和阴影共用[材质裁剪](../shaders/lib/materials/cutout.glsl)，按作者经验值丢弃纹理 alpha 小于 0.52 的片元。顶点 alpha 表示 AO，不参与裁剪。普通材质与水的折射率各自由材质库和水体光学库定义。[方块光](../shaders/lib/lighting/block_light.glsl)统一换算照度，最高亮度的 20 lux 为经验标定。

[方块映射](../shaders/block.properties)给常见原版地形分配 11 个类别。[地形顶点阶段](../shaders/program/gbuffers/common.glsl)读取 [mc_Entity.x](../IrisShaders/docs/src/content/docs/current/Reference/Attributes/mc_Entity.mdx)，把无雪草方块的侧面和底部归到土壤。分类经 flat 插值传给片元。未列出的地形使用 0，实体、手持等非地形使用 255。

| 附件 | RGB | A |
| --- | --- | --- |
| colortex0，RGBA8 | 带顶点色的原版 sRGB | 原始纹理透明度 |
| colortex1，RGBA8 | 世界空间着色法线，128 对应精确的零 | 类别与可选环境层标记，必须按像素读取 |
| colortex2，RGBA16F | 方块光、天空光、顶点 AO | 地形的 0 到 1 表示由干到全湿，1 到 2 表示全湿之后的积水覆盖。非地形忽略此通道 |

- [材质表](../shaders/lib/materials/vanilla.glsl)中的粗糙度、吸水和积水倾向为经验初值。铁、金、铜块用线性纹理色近似导体 F0，关闭漫反射。其他类别按介电材质处理。未分类地形能变湿，不能形成水洼。
- [草地逆反射](../shaders/lib/lighting/brdf.glsl)在光源和观察方向重合时最强。仅无雪草方块顶面参与，默认把直射漫反射的 8% 分给归一化余弦幂波瓣。调低 `GRASS_RETRO_WEIGHT` 可减弱效果，设为 0 关闭。
- [降雨](../shaders/lib/materials/rain.glsl)只作用于原版地形。相机所在生物群系的 [biome_precipitation](../IrisShaders/docs/src/content/docs/current/Reference/Uniforms/biome.mdx) 为雨时，按天空光、表面朝向与 Iris 的 wetness 估算湿润度。天空光是露天程度的近似，屋檐、透明屋顶与生物群系边界处可能失准。
- 水膜使多孔材质变暗，降低 GGX 粗糙度。水和积水共用折射率 1.333。积水只出现在能蓄水的水平顶面，按世界坐标噪声生成，反射来自预过滤天空。当前用一个 GGX 波瓣近似湿表面，未计算真实排水和附近建筑的镜像。
- [雨滴法线图集](../shaders/textures/rain_ripples_n.png)为 8 × 8 帧，每帧 128 × 128。默认按 16 帧每秒循环，插值相邻帧并叠加旋转错相的第二组。涟漪强度跟随 rainStrength，按像素覆盖范围淡出。阴影偏移使用几何法线，避免随涟漪摆动。
- `RAIN_WETNESS` 控制整条降雨材质路径，`PUDDLE_COVERAGE` 默认 0.5，设为 0 只保留湿润。`RAIN_RIPPLES` 可单独关闭动画。地形片元负责采样雨滴和噪声，延迟光照无需增加采样器。

## 日月阴影

Iris 的 [shadowLightPosition](../IrisShaders/docs/src/content/docs/current/Reference/Uniforms/world.mdx) 决定当前唯一的投影光。太阳方向仍单独驱动大气和日盘。夜间直射按[月球参考数据](https://nssdc.gsfc.nasa.gov/planetary/factsheet/moonfact.html)的几何反照率、半径和平均距离估算，再乘日月夹角对应的解析 Lambert 球相位因子与大气透射。满月时大气外约 0.32 lux。

[月面着色](../shaders/lib/celestial/lunar_surface.glsl)按 sRGB 解码漫反射，根据球面坐标和原始法线图的通道中位数拟合物体空间法线。Oren–Nayar 的均方根坡度暂取 30°。更换贴图需重新核对编码。

[天空分支](../shaders/lib/deferred/sky.glsl)把 Iris 的 moonPosition 从视空间转到世界空间，仅月盘内的像素读取原始两张贴图。将月面法线变换到世界空间，直接以太阳方向和观察方向计算 Oren–Nayar。月盘遮挡星点并经过大气和云，水面环境回退使用同一函数。日月方向相反时接近满月，不用游戏月相编号。没有月相贴图缓存。为控制采样器数量，deferred2 通过只读 imageLoad 读取反照率和 Lightmap。

[写入](../shaders/program/shadow/shadow.glsl)与[读取](../shaders/lib/lighting/shadow_filter.glsl)共用正交投影畸变，保留线性深度。原版裁切使用与 GBuffer 相同的纹理 alpha 阈值。当前只读 [shadowtex1](../IrisShaders/docs/src/content/docs/current/Reference/Buffers/shadowtex.mdx) 的不透明与裁切深度。透明物体的彩色透射留给后续，方块光不投影。

| 选项 | 默认值和用途 |
| --- | --- |
| `shadowMapResolution`、`shadowDistance` | 2048，160 方块。最后 10% 向原版天空光可见性过渡 |
| `SHADOW_PCF_SAMPLES`、`SHADOW_BIAS_SCALE` | 12 次成对圆盘采样。用投影局部导数把世界长度换成纹理足迹，按接收面深度斜率校正每个采样点，偏移倍率为 1 |
| `SUN_DISC_RADIUS_SCALE`、`SHADOW_ANGLE_SCALE` | 都为 1。前者只调可见日盘，后者只调日月阴影。滤波保留最小抗锯齿足迹 |
| `SHADOW_PCF_DISTANCE`、`SHADOW_PCSS` | 普通 PCF 假设遮挡物与接收面间隔 16 m。可选 PCSS 搜索 9 个深度样本，用估计间距乘光源角半径正切得到半影半径 |
| `SHADOW_HARDWARE_PCF` | 默认关闭。Iris 支持独立比较采样器时可用 shadowtex1HW，不支持时回退到手动比较。PCSS 始终用原始深度搜索 |
| `SHADOW_CONTACT`、`SHADOW_CONTACT_LENGTH` | 默认关闭。向光源方向在屏幕深度上走 8 步，默认 0.75 m。越界和背景不计遮挡 |

## 共享体积路径

1. 水面在 deferred2 用完 Lightmap 后复用 C2。R 存负的界面距离（米），GB 各打包两个 5 位值，合计记录染色 RGB 和菲涅耳透射比例。玻璃保留原 RGB。没有水面时按 opaque 的径向距离区分地形和天空。
2. [composite_a](../shaders/program/volume/integrate_cs.glsl) 每个 2×2 区域选一条射线，四帧轮换采样位置。[积分](../shaders/lib/volume/integration.glsl)只从 Froxel 单次散射中扣除阴影挡住的部分，默认 6 步，设 VOLUME_FOG_STEPS 为 0 可关闭。水下默认 8 步，补入散射，保留全分辨率解析消光。云仍用临时原型。三个介质共用一次调度，按各自有效区间积分。
3. volume 的 RGBA16F 保存有符号辐亮度增量和场景乘数。volume_guide 的 RG16F 保存有符号界面距离和以 10 m 为单位的代表距离，后者负号标记云平流。两张半分辨率图在 4K 合计 23.7 MiB。
4. [composite1](../shaders/program/volume/resolve_cs.glsl) 用界面类型和距离筛选四个邻点。没有相容样本时保留原场景。[历史重投影](../shaders/lib/volume/history.glsl)复用 prepare5 的相机失效判定，按代表点回投，云额外扣除风移。逐点拒绝越界、介质改变和距离不符的历史，再按透射变化和当前邻域限制历史，VOLUME_HISTORY_WEIGHT 默认上限 0.85。
5. 两组全分辨率 RGBA16F 和 RG16F 历史按帧奇偶交换，4K 合计约 189.8 MiB。关闭 TAA 时只做空间重建。最终 C3.rgb = 增量 + 场景乘数 × 场景颜色，保留 C3.a。屏幕云不进入地形历史。

当前每条射线只有一个重投影代表点。云雾重叠、细枝、水线、快速横移和进出水时的拖影仍需游戏内检查。近景雾只修正现有大气的直射遮挡，尚未加入独立局部密度场或体素。

## 体积云（临时原型）

`TEMP_VOLUMETRIC_CLOUDS` 默认开启。关闭后两个新增计算入口只执行空工作组，下游切回晴空路径。代码集中在 [clouds](../shaders/lib/clouds) 下，可单独替换。

- [密度与积分](../shaders/lib/clouds/prototype.glsl)使用现有 cloud_coverage.png、分层三维噪声和风场。单层球壳默认从海平面以上 1350 m 延伸到 2950 m，仅半径随大气倍率变化。默认 `CLOUD_COVERAGE` 为 0.4，`CLOUD_DENSITY` 恢复为 1.0。前者控制天气场阈值，后者只缩放消光。降雨仍会增加云量。
- 覆盖率按现有贴图和密度公式静态估算。晴天在 65.536 km 周期内均匀抽取 65,536 个位置，垂直穿过云层取 40 个中点，按云柱不透明度超过 50% 统计。上版参数 0.5 / 0.75 得到约 68.2%，当前参数得到约 33.1%。这项估算只代表水平投影下的面积，实际屏幕占比还受朝向、海拔和天气影响。
- [环境路径](../shaders/program/prepare/cloud_environment_cs.glsl)每帧写入两层 192 × 96 的全方位环境，供球谐、GGX、水面使用。云影另用一张 192 × 192 的 R16F 近似地面透射图，覆盖相机周围 4 km 宽的区域。
- [屏幕路径](../shaders/program/volume/integrate_cs.glsl)按宽高各半、默认 40 步独立积分，在空气中遇水面或不透明几何截断。按云的光学权重估算代表距离，从 Froxel 读取前景空气。按深度重建后同时遮挡背景、星点和日盘。
- 原型只积分最近一段云壳，最远 768 km。使用简化的多阶散射和单一代表深度。厚云扩散、多层、雷暴、闪电、完整云隙光及透明物体的精确排序仍未实现。细枝、地平线和穿云时的噪声需留待实测。

## 单段静水与玻璃

默认开启 [TEMP_WATER_WAVES 临时原型](../shaders/lib/water/waves_prototype.glsl)。16 组 Gerstner 波按深水色散传播，波长约 0.24–7.5 m。只扰动近水平水面的菲涅耳与反射法线，远处按像素覆盖范围淡出短波。水面几何、水深图、透射采样位置和焦散仍沿用静水路径。关闭该选项恢复平面法线。

[deferred2](../shaders/program/deferred/lighting_cs.glsl) 每帧覆盖全分辨率 img_opaque（RGBA16F，3840×2160 约 63.3 MiB）。RGB 存地表在空气透视与云合成前的直接和间接光，A 存相机到表面的径向米数。天空存未叠加屏幕云的天空，距离记为零。前向水面和共享体积路径读取快照，不跨帧复用，无需清除。透明诊断开启时不读写此图。

[透明地形入口](../shaders/program/gbuffers/water.glsl) 将水与玻璃分开。玻璃及其他透明地形使用贴图透明度、顶点染色、球谐天光与方块光，不偏移采样。水面直接写合成结果，两个分支都清除历史深度。

- [水体光学](../shaders/lib/water/optics.glsl)用折射率 1.333 计算非偏振菲涅耳反射率和水下全反射。将顶点染色近似为 WATER_TINT_DISTANCE 米后的 RGB 透射率，默认 8 m。按 Beer–Lambert 定律外推吸收，散射另计。这是外观标定，未使用实测水体光谱。水程不乘大气倍率。
- [介质区间](../shaders/lib/water/surface.glsl)假设视线只穿过一个界面。水上用地表距离减水面距离，空气只算到水面。没有水底时取深水吸收极限。水下无出口时按默认水色衰减到地表。有出口时按界面染色衰减到出口，外侧地表用累计 Froxel 差求剩余空气贡献，天空沿用完整天空近似。
- [反射](../shaders/lib/water/reflection.glsl)默认开启 WATER_SSR，最多步进 24 次。水上未命中时回退到最近高度的天空环境。水下未命中时缺少水底辐亮度，按零处理，全反射区域可能偏黑。反射段仅按水程计算消光，尚未补反射段的空气透视和水下入散射。
- 当前不偏移透射方向。缺少第二个水界面时，瀑布、空气洞穴和多层水可能高估水程。已在水面前绘制的玻璃无法进入不透明快照，可能被水面覆盖。前景云与水面的分段遮挡也仍待处理。保留诊断视图以核对真实绘制顺序。

### 水下解析消光与折射焦散

[水下介质](../shaders/lib/water/medium.glsl)由两个入口共享。相机在水中时 deferred2 先按眼睛到地表的水程计算消光。前向水面看到出口时替换该像素。相机在空气中时只在前向阶段计算界面到水底的消光。

- [水深图](../shaders/lib/water/depth.glsl)复用 shadow 提交的水几何。按相机相对世界坐标沿 −Y 正交投影，只向独立的 512×512 R32UI 图写最高水面，随后丢弃片元以保护主阴影。Iris 每帧清零，水面高度加 4096 m 后按正浮点位序取原子最大值。默认覆盖 320×320 m，每格 0.625 m，额外占用 1 MiB。
- 水底与水下积分点查询同一张图。局部水深为水面高度减采样点高度，沿折射光线的水程为该深度除以折射方向的竖直分量。Beer–Lambert 消光使用水程，焦散投影和淡出使用同一水深。视线消光仍用相机射线的实际分段长度。WATER_SCATTERING 默认 0.045 m⁻¹。
- 水深图只记录已提交的最上层水面，假设局部平坦。阳光斜穿岸边、上下重叠水体和阴影剔除会产生误差。越界或无有效样本时回退到可见水面高度，无界面时用眼睛高度作下界。
- [水底折射焦散](../shaders/lib/water/caustics.glsl)由 WATER_CAUSTICS 控制。在世界空间滚动浅水和深水贴图，用红通道均值归一化，深度增加时淡出。硬件 PCSS 下 deferred2 改用浅水图两次，控制采样器数。关闭后仍保留消光。此路径不驱动水面几何或法线，未使用体素。
- img_direct_share 为全分辨率 R8，4K 约 7.9 MiB。deferred2 每帧覆盖，天空为零，不使用历史。水下相机直接取得地表直射 RGB。水上相机通过这张图近似分离水底直射贡献，避免让纯环境光区域出现焦散。直射与间接光颜色不同时有色差。诊断模式跳过读写。

## 透明界面诊断

在 [options.glsl](../shaders/options.glsl) 中设置 TRANSPARENCY_VIEW。0 恢复正常渲染。1 显示最后通过测试的界面。2 以 0.5 的透明度依次混合，越晚绘制的颜色占比越高。相同颜色的多层界面无法仅凭颜色还原顺序。此模式优先于 DEBUG_VIEW。

deferred2 将 C3 清为黑色，水和透明手持物在原有绘制位置写入[诊断颜色](../shaders/lib/debug/transparency.glsl)。[final 四分屏](../shaders/lib/debug/depth_panels.glsl)直接读取 C3 和三张深度图，跳过曝光、历史和色调映射。深度按视空间轴向距离显示，近亮远暗，背景黑色。

| 左侧 | 右侧 |
|---|---|
| 蓝色为水，黄色为玻璃，红色为透明手持物，品红为其他透明地形。背面亮度为正面的 35% | depthtex0，包含写入深度的透明几何 |
| depthtex1，排除透明几何 | depthtex2，同时排除手持物 |

建议对照池塘见底、水下仰视、多层玻璃和隔玻璃看水。移动手持物比较下方两图。翻过水面时观察蓝色是否变暗或消失。诊断记录几何覆盖，不采样贴图透明度。被剔除的背面无法显示，三张图也不能当作三个连续的水面交点。当前保留前向水面基线。

## 数据归属与近似

| 修改目标 | 代码入口 | 当前依据或限制 |
| --- | --- | --- |
| 天空介质 | [大气数据](atmosphere.md) | COMPA 的 mine、ARPC、SkyLab。大气地面反照率只留海洋，地形本身仍用材质颜色 |
| 原版材质 | [material.glsl](../shaders/lib/lighting/material.glsl)、[vanilla.glsl](../shaders/lib/materials/vanilla.glsl) | RGBA8 保存带顶点色的 sRGB，读取时线性化。无材质属性时采用相对折射率 1.5、粗糙度 0.75 的介电近似 |
| 局部照明 | [GBuffer](../shaders/program/gbuffers/common.glsl)、[阴影](../shaders/lib/lighting/shadow.glsl) | Lightmap 的 2.2 次幂、满级方块光 20 lux 仍是临时标定。Fake GI 仅在显式开启时参与 |
| 日盘和显示 | [sun_disc.glsl](../shaders/lib/atmosphere/sun_disc.glsl)、[曝光](../shaders/lib/post/exposure.glsl)、[最终显示](../shaders/program/post/final.glsl) | 太阳照度 130,000 lux。日盘按角半径和临边昏暗归一，显示乘 1/8。量化抖动只加在 SDR 输出 |

## 星点与曝光

CS [星点合成](../shaders/lib/stars/resolve.glsl)将亚像素光通量双线性分配给四个相邻像素，按原衰减核的单位面积积分 0.392π 标定。半径从 1 到 1.5 像素时平滑切换至圆盘。星表颜色与峰值亮度仍沿用原标定。

[曝光](../shaders/lib/post/exposure.glsl)在每个测光格中逐样本计算 log₂ 亮度，归约时按到屏幕中心的距离加权。参考亮度为 0.1 场景单位。EXPOSURE_CENTER_FALLOFF 设为 0 时均匀测光。EXPOSURE_ADAPT_STRENGTH 控制自动补偿比例，EXPOSURE_MIN 和 EXPOSURE_MAX 限制自动增益，在此基础上加 EXPOSURE_EV 档补偿。明暗共用 EXPOSURE_ADAPT_RATE，单位为每秒。强度为 0 时跳过测光，固定增益为 2 的 EXPOSURE_EV 次方。

### 高光、Bloom 与镜头

[Bloom](../shaders/lib/post/bloom.glsl)在曝光后的线性空间计算。C5 至 C14 的 RGB 为模糊均值，A 为有效层数。每次上采样用 n/(n+1) 混入来自下一级的 n 层均值，单像素层的权重为零。避免了多层直接相加使半精度溢出的情况。模式 0 保留默认强度 0.03，均匀区域不随层数增亮。模式 1 使用阈值和软过渡，低于过渡区贡献为零，最后按层数恢复加法增益。

SUN_FLARE_GAIN 默认为零。开启后 composite3 在整张日盘上分布 256 个等面积样本。[可见性](../shaders/lib/post/solar_visibility.glsl)将出屏和被深度遮挡的样本计为零，其他样本乘大气与可选云透射，再除以完整样本数。SSBO 0 为 16 字节，第一个 float 记录曝光，其余三个记录日盘平均 RGB 透射。setup1 清零透射，开启时每帧更新，固定曝光也有效。未写深度的透明物体不参与几何遮挡。

[最终镜头效果](../shaders/lib/post/lens.glsl)根据太阳投影位置生成光晕和两个内部反射斑，仅由太阳驱动，轮廓与颜色为艺术近似。复用 final 全屏阶段，无独立几何精灵。暗角在线性空间应用，默认关闭。[色调映射](../shaders/lib/post/tonemap.glsl)保留 ACES 和 GT7，并提供模式 2。最大通道不超过 0.75 时保持线性，更亮时按相同比例压缩三个通道，最后统一编码 SDR 并抖动。

## 资源与检查

默认分配 15 个颜色附件。0 至 2 为原版反照率、世界法线和 Lightmap，3 为 HDR，4 为曝光测量，5 至 14 为 Bloom。C15 留给可选的地形顶点光照，LabPBR 后续另行分配。重排槽位时应完整重建，不能混用旧入口。

Froxel 图集宽高分别为屏幕的 0.154、0.83 倍。生产和采样共用整数分块，横向 3 列，纵向 16 层，每块留一圈边界。每轴 0.054 的调度比例覆盖单块宽高。有效积分范围从入气点到地面或出气点。切片规则见[大气说明](atmosphere.md)。尚无沿途可见性场，空气多重散射保持原值，地表天空光只用于局部照明。晴空下半球只含大气贡献，未加入附近地形反弹。

日常使用 `python -B tools/check_pack.py --programs` 编译默认入口。完整模式 `python -B tools/check_pack.py` 可在临时目录检查生成入口、图形阶段链接、方块分类、雨滴图集、干燥与静水分支、时域开关和历史图像绑定、SSBO 布局、纹理读写和调度范围。该检查不启动游戏，不能判断驱动同步、画面和性能。
