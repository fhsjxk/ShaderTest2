# 主世界渲染管线

[逐个查看 58 个 Pass 的输入、处理、输出和对应源码](passes.md)

第一次阅读建议先看[从一个像素读懂 ShaderTest2](overview.md)。本文记录当前代码。设计目标见[目标架构](rendering-architecture.md)，后续任务见[重构计划](refactor-plan.md)。实际的资源声明在 [shaders.properties](../shaders/shaders.properties)，入口映射和颜色附件表在 [build.py](../build.py)。

## 天空如何照亮地表

| 阶段 | 写入 | 谁读取它 |
| --- | --- | --- |
| setup2 | 128 × 128 RG16F，GGX 方向反射率的两个积分项。加载或调整分辨率时生成 | deferred2 按视角和感知粗糙度读取 |
| prepare1、2 | 透射率和多重散射表 | 天空、空气透视、太阳直射 |
| prepare3 | 512 × 512 RGBA16F。前 256 行是海平面，后 256 行是相机高度。两层都不含日盘、星点和显示修色 | 镜面反射按海拔选层。球谐漫射和默认屏幕天空取相机层 |
| prepare4 | 屏幕视锥中的单散射、多重散射与透射率 | deferred2 在地表光照后合成空气透视 |
| prepare4_a | 临时云原型。两层低频含云环境与地面云影 | prepare5、prepare8、水面和地表直射 |
| prepare5 | SSBO 1 的前三个 vec4 保存当前主光照度、主光方向与阴影角半径正切、太阳方向，随后九个 vec4 保存天空球谐系数。前 192 字节是光照，接着 96 字节是时域相机状态，随后 32 字节是月亮方向、照度比和太阳投影，48 字节是云时钟与 LUT 调度。偏移 368 起为环日 SH 的 9 个 vec4，共 512 字节。太阳方向的 w 存相机大气高度（km） | deferred2 用主光计算直射，用世界空间法线重建漫射照度 |
| prepare6、7 | 计算星表的分块链表 | 仅屏幕星点 |
| prepare8 | C16 的后 240 行，海平面四层 48²、相机四层 72² 的 GGX 预过滤天空，对应感知粗糙度 0.0625、0.25、0.5625、1 | 地表镜面反射。按平方分层，采样时开平方还原层坐标。晴空保留粗糙度 0 的端点 |
| deferred、deferred1_a | 半分辨率 GTAO、全分辨率时域重建 | deferred2 的天空漫射方向和局部可见度 |
| deferred1、2 | 屏幕天空回退图和线性 HDR | 后续透明绘制及可选 TAA |
| composite | 透明绘制后执行 TAA 并写入 img_velocity 速度图 | 当帧抗锯齿结果 → composite1，前帧留作重投影 |
| composite_a | 在半分辨率积分雾、水下介质、临时云 | 辐亮度差值、透射率和距离 → composite1 |
| composite1 | 全分辨率重建，体积历史单独重投影，与场景合成 | C3 → composite2 测光、composite4 的首层 Bloom、final |

启用环境镜面时，setup2 在加载时积分，prepare8 每帧更新。TAA 在光照与透明合成之后才读取历史颜色。关闭屏幕天空 LUT 只切换背景算法。相机层仍须生成，否则反射和漫射会读到过期数据。

[球谐投影](../shaders/program/prepare/frame_constants_cs.glsl)用一个工作组。128 个方位各沿极角取 64 个样本，在几何地平线处分段。积分权重取每个角域的立体角，避免直接平均非均匀的 SkyView 纹素。归约后乘以实球谐基的归一化系数与余弦核，保留 0 至 2 阶。结果已经包含投影余弦，Lambert 着色只需乘反照率再除以 π。系数可为负，重建后才截去负值。

延迟地表、前向半透明实体与玻璃的天空漫射使用 SKY_LIGHT_EXPONENT（默认 3.0，原值 2.2），在已编码的天光上施加指数比。SKY_CIRCUMSOLAR_SH 默认开启，扣除被遮挡的环日贡献。SKY_SHADOW_MULTIPLIER 默认开启，开启后按几何阴影将剩余天空漫射乘以 1 到 SKY_SHADOW_FACTOR（默认 0.65）之间的系数。两个开关可独立使用或叠加。取有直射的向光面已有阴影贴图结果，沿覆盖范围渐退，排除接触阴影、云影和月影，太阳接近地平线时渐退。背光面与阴影范围外仍依赖天光和 AO。

SKY_CIRCUMSOLAR_SH 复用含云天空样本，取地平线上太阳周围 4° 内全部辐亮度，到 18° 平滑减到零。角度为经验近似，未单独提取气溶胶分量。prepare5 复用共享内存二次归约，关闭时不读写该组系数。deferred2 在有遮挡时沿同一漫射方向求环日照度，逐通道限制到全天空照度以内。

[地表着色](../shaders/lib/lighting/surface.glsl)将直射、环境、方块光分开。直射的 GGX 与镜面环境积分共用同一粗糙度定义和 Smith 遮蔽项。天空光等级乘顶点 AO 调制环境项。方块光按各向均匀的入射场近似，辐亮度取方块照度除以 π，使用同一张 GGX 方向反射率表。这样室内金属也能反射方块光，天空可见度只作用于天光。日盘显示补偿和一维色相修正均不参与环境照明。

## 计算阶段选项

反射比较表面到海平面和相机的垂直距离。海平面 64、相机 100 时，表面 Y ≤ 82 选海平面层，高于 82 选相机层。相机在海平面以下时比较方向自动反转。两层等距时取海平面，跨过分界时可能出现跳变。球谐漫射仍由相机层积分。

四项在 [options.glsl](../shaders/options.glsl) 中默认关闭，均可独立选择。

| 开关 | 关闭时 | 开启时 |
|---|---|---|
| VERTEX_LIGHT_TRANSMISSION | 按 ATM_PER_PIXEL_LIGHT 选择表面查表或相机近似 | 地形顶点计算入射光透射，阴影和 BRDF 仍逐像素 |
| VERTEX_VIEW_TRANSMISSION | 按 ATM_PER_PIXEL_VIEW 选择逐像素积分或 Froxel | 地形顶点积分出射透射，散射仍来自 Froxel |
| VERTEX_SKY_DIFFUSE | 用着色法线逐像素重建天空漫射照度 | 地形顶点按法线求球谐，涟漪扰动或 GTAO 改变方向时回退到逐像素 |
| VERTEX_ENV_HEIGHT | 按像素高度比较 | 地形和前向水面在顶点算垂直距离平方之差的一半，插值后按符号选层，避免对离散编号插值 |

前三项任一开启时，[地形阶段](../shaders/lib/lighting/vertex.glsl)在片元插值完成后写入 C15。前两通道分别存压缩的入射和视线透射率，后两通道保存半精度 RGB 漫射照度。A 的高 16 位标记有效数据。尺寸不符或标记缺失时沿用非顶点路径，C15 不占自定义图像名额。单张 4K RGBA32UI 约 126.6 MiB，实际分配还取决于 Iris。高度选层单独使用 C1.a 的最高位，255 仍表示非地形。顶点很密、遮挡多或三角形很大时应分别比较 GPU 时间与插值误差。

LIGHTING 菜单中的两个开关独立控制延迟地表，默认均关闭。`LIGHTING_DIRECT_SPECULAR` 启用日月 GGX 高光和对应的菲涅尔分配。`LIGHTING_INDIRECT_SPECULAR` 启用预过滤天空与方块光的镜面响应。水面反射和 SSR 独立运行。

**镜面环境为何用两张表？** prepare8 生成的 C16 预过滤区 回答某方向、某粗糙度能看到什么颜色。setup2 的 env_brdf 用 128 × 128 个视角和粗糙度组合、每格 512 个方向，预积分 GGX 响应。deferred2 取出 A、B，用 `clamp(F0 × A + B, 0, 1)` 在漫射与镜面间分配权重。64 KiB 的 RG16F 表与天气、太阳位置无关。该分离近似会损失部分掠射角下的方向细节。

## GTAO 与天空漫射

GTAO_ENABLED 默认开启，依赖 TAA_ENABLED。关闭任一选项后，两个计算入口只保留空工作组，不分配 GTAO 历史图像，天空漫射恢复原有法线与顶点 AO。

- [地平线积分](../shaders/lib/lighting/gtao.glsl)和体积积分共用四帧轮换的半分辨率采样位置。GTAO_RADIUS 默认 1.5 m。每个采样点取三个绕视线旋转的切面，每侧最多查询四次深度。按余弦权重积分可见弧及其方向矩，得到可见度和世界空间 Bent Normal。无有效遮挡时保持着色法线。
- [时域上采样](../shaders/lib/temporal/gtao.glsl)按视深和法线筛选四个邻点。静态地形沿用 TAA 相机回投和前帧线性深度，逐点检查深度、方向和可见度变化。GTAO_HISTORY_WEIGHT 默认上限 0.85。没有可靠速度的表面只做空间重建。4K 下半分辨率 RGBA16F 与两张全分辨率 RGBA8 合计约 79.1 MiB。
- [延迟光照](../shaders/lib/deferred/opaque.glsl)沿 Bent Normal 计算九项天空球谐，顶点可见度 V = mix(1, C2.b, VANILLA_AO_STRENGTH)，默认强度 0.5。天空漫射按 GTAO_BLEND_MODE 组合 V 与 GTAO 可见度 G，再乘天光等级。0 取最小值（原算法），1 用宽度 0.2 的平滑最小值且不低于 V × G，2 直接相乘。无 GTAO 时仅用 V。镜面环境只使用 V，直射、方块光和阴影偏移均沿用原路径。屏幕外和被前景完全挡住的几何无法参与地平线搜索。细枝、视野边缘和快速移动时仍需实测。

## 静态地形的时域抗锯齿

`TAA_ENABLED` 默认开启，`TAA_HISTORY_WEIGHT` 默认 0.88，表示上一帧的最大混合权重。覆盖静态地形和可见水面。

1. [setup1](../shaders/program/setup/exposure_init_cs.glsl) 将历史标记为无效。[prepare5](../shaders/lib/temporal/camera.glsl) 使用 Halton(2,3) 第 1–8 项减去周期均值 (57/128, 1/2)，计算八帧零均值抖动和当前视图到上一帧视图的变换。相机位置的整数与小数部分分别求差。仅改变 FOV 时保留历史。TAA、GTAO 和体积重建使用当前逆投影与上一帧投影逐像素重投影，扩展视野时越界区域使用当前帧。FrameBlock 的第 192、256、272 字节分别开始存放变换矩阵、上一帧完成标记与尺寸模式、抖动与有效性等参数。
2. [通用顶点阶段](../shaders/program/gbuffers/common.glsl)在裁剪空间减去采样偏移，[地表重建](../shaders/lib/deferred/opaque.glsl)时补回。colortex3 的 RGB 保存未曝光的线性场景颜色，A 保存地形正向视深（米）。实体、方块实体和手不抖动，历史深度为零。天空、已分类植被等写入零深度，前向水面清零 C3.a。composite 用 C2.r 的负径向距离与 depthtex0 核对可见水面，将负视深（米）写入历史 A，composite1 传递到 C3.a。水面不抖动几何，只按相机运动重投影，反馈上限 0.65，不追踪波纹和反射物自身运动。
3. [时域重建](../shaders/lib/temporal/resolve.glsl)在无抖动的像素中心计算上一帧 UV，地形直接使用矩阵重投影。最近邻 Image 手动展开五个双线性 Catmull-Rom 采样区，最多读 12 点。逐点检查符号和深度，中心覆盖不足时舍弃负瓣。历史采样和最终混合都在线性 HDR 中完成，负瓣过冲限制在有效中心样本范围内。参考 Brian Karis《High Quality Temporal Supersampling》第 20、32 页，仅在邻域统计和裁剪时按 YCoCg 的 1/(1+Y) 压缩。十字和 3×3 的范围取平均，按视深限制到 0.75–1.25σ，并保留中心像素。线性亮度变化较大时对高光加快响应，消失时比出现时更快拒绝历史。1–4 场景单位的过渡范围为经验值，与曝光及 Bloom 阈值独立。偏离纹素中心、运动和亮度突变降低反馈。final 的 TAA_CAS 默认 0.35，设 0 关闭，五点对比度自适应锐化不写入历史。
4. [composite](../shaders/program/composite/taa_cs.glsl)按帧号奇偶只读上一张、只写当前张，并更新完成标记。两张全分辨率 RGBA16F 自定义图像各保存 RGB 与当前深度，跨帧保留，4K 合计约 126.6 MiB。关闭 TAA 时不分配地形和体积历史，取消时域抖动，composite 仅保留一个空工作组。composite1 在同一像素直接读写 C3。

开启 TAA_ENABLED 与 [TAA_MOTION_VIEW](../shaders/lib/debug/taa_motion.glsl)，关闭透明诊断，在 RenderDoc 查看 final 输出。读取 img_velocity，RG 表示上一帧 UV 减当前 UV 的像素位移，向右和向上为正，解码为 (RG − 0.5) × 32，范围 ±16 px。静止为中灰，未参与、全局历史失效或投影出界为黑。该视图不显示逐样本深度拒绝结果。

composite 直接使用算出的运动，同时逐像素覆盖 img_velocity（RG16F，单张 4K 约 31.6 MiB）。RenderDoc 在此 dispatch 后查看 img_velocity，原始值单位为像素，未编码，双通道大于 64000 为无效。仅调试显示读取此图，不跨帧依赖。关闭 TAA 时不读写。

历史在首帧、帧号不连续、窗口尺寸或视角模式变化、眼部介质变化、明显变焦或转向、跨帧位移达到 8 m、日照或降雨突变时丢弃。当前只生成主世界入口，重新执行 setup1 会清除有效标记。实体、手、植被、水和远景的独立速度仍需后续实现。云使用独立于地形的体积历史，地形上的云影与湿地高光按亮度变化调低历史权重。

## 原版地表与降雨

GBuffer 和阴影共用[材质裁剪](../shaders/lib/materials/cutout.glsl)，按作者经验值丢弃纹理 alpha 小于 0.52 的片元。顶点 alpha 表示 AO，不参与裁剪。普通材质与水的折射率各自由材质库和水体光学库定义。[方块光](../shaders/lib/lighting/block_light.glsl)统一换算照度，满级默认 5000 lux 为经验标定。

[方块映射](../shaders/block.properties)给常见原版地形分配 12 个类别。[地形顶点阶段](../shaders/program/gbuffers/common.glsl)读取 [mc_Entity.x](../IrisShaders/docs/src/content/docs/current/Reference/Attributes/mc_Entity.mdx)，把无雪草方块的侧面和底部归到土壤。分类经 flat 插值传给片元。未列出的地形使用 0，非地形使用 255。

| 附件 | RGB | A |
| --- | --- | --- |
| colortex0，RGBA8 | 带顶点色的原版 sRGB | 原始纹理透明度 |
| colortex1，RGBA8 | 世界空间着色法线，128 对应精确的零 | 类别与可选环境层标记，必须按像素读取 |
| colortex2，RGBA16F | 方块光、天空光、顶点 AO | 地形的 0 到 1 表示由干到全湿，1 到 2 表示全湿之后的积水覆盖。非地形忽略此通道 |

- [材质表](../shaders/lib/materials/vanilla.glsl)中的粗糙度、吸水和积水倾向为经验初值。铁、金、铜块用线性纹理色近似导体 F0，关闭漫反射。其他类别按介电材质处理。未分类地形能变湿，不能形成水洼。
- 短草和高草独用 ID 14。薄片漫散射将扣除 F0 和材质吸收后的能量按 60% 反射、40% 透射分配。直射波瓣含切向方向项，半球余弦加权积分为零，强度是经验值。背光按向光侧偏移阴影接收点。天空 SH 用两侧照度近似，沿用同一遮蔽率。方块光无方向，视为双侧等照度。草叶不参与地形 TAA。
- [薄片散射](../shaders/lib/bsdf/thin_sheet.glsl)由材质的 scatteringModel 和 transmission 控制。草叶 ID 只参与材质构造，直射、天空和环日照度共用同一透射比例。
- [菲涅尔](../shaders/lib/bsdf/fresnel.glsl)提供介质法向反射率、Schlick 近似与非偏振介质界面反射率。水面及水下光路共用水体入射接口。直接光照与 [DFG 积分](../shaders/lib/bsdf/environment_brdf.glsl)共用 Schlick 权重和 [GGX](../shaders/lib/bsdf/ggx.glsl) 粗糙度映射，运行时环境反射使用 F0 × A + B。
- 草方块顶面和短草、高草在线性空间使用 GRASS_ALBEDO_SCALE 补偿反照率，默认 1.4，峰值限制为 1 并保持通道比例。这是艺术调节，并非实测数据。
- 草方块顶面的直接漫反射使用草冠波瓣。入射乘 1 - 0.5 × cos²，出射乘 1 - 0.2 × cos²，模拟竖直草叶投影面积。与现有逆反射混合后按最大值保守归一化，半球反射率不超过材质反照率。系数为经验近似，GTAO 和天空球谐仍用原有漫射近似。
- [草地逆反射](../shaders/lib/bsdf/diffuse.glsl)在光源和观察方向重合时最强。仅无雪草方块顶面参与，默认把直射漫反射的 8% 分给归一化余弦幂波瓣。调低 `GRASS_RETRO_WEIGHT` 可减弱效果，设为 0 关闭。
- [降雨](../shaders/lib/materials/rain.glsl)只作用于原版地形。相机所在生物群系的 [biome_precipitation](../IrisShaders/docs/src/content/docs/current/Reference/Uniforms/biome.mdx) 为雨时，按天空光、表面朝向与 Iris 的 wetness 估算湿润度。天空光是露天程度的近似，屋檐、透明屋顶与生物群系边界处可能失准。
- 水膜使多孔材质变暗，降低 GGX 粗糙度。水和积水共用折射率 1.333。积水只出现在能蓄水的水平顶面，按世界坐标噪声生成，反射来自预过滤天空。当前用一个 GGX 波瓣近似湿表面，未计算真实排水和附近建筑的镜像。
- [雨滴法线图集](../shaders/textures/rain_ripples_n.png)为 8 × 8 帧，每帧 128 × 128。默认按 16 帧每秒循环，插值相邻帧并叠加旋转错相的第二组。涟漪强度跟随 rainStrength，按像素覆盖范围淡出。阴影偏移使用几何法线，避免随涟漪摆动。
- `RAIN_WETNESS` 控制整条降雨材质路径，`PUDDLE_COVERAGE` 默认 0.5，设为 0 只保留湿润。`RAIN_RIPPLES` 可单独关闭动画。地形片元负责采样雨滴和噪声，延迟光照无需增加采样器。

## 日月阴影

Iris 的 [shadowLightPosition](../IrisShaders/docs/src/content/docs/current/Reference/Uniforms/world.mdx) 决定当前唯一的投影光。太阳方向仍单独驱动大气和日盘。夜间直射按[月球参考数据](https://nssdc.gsfc.nasa.gov/planetary/factsheet/moonfact.html)的几何反照率、半径和平均距离估算，再乘日月夹角对应的解析 Lambert 球相位因子与大气透射。满月时大气外约 0.32 lux。

[月面着色](../shaders/lib/celestial/lunar_surface.glsl)按 sRGB 解码漫反射，根据球面坐标和原始法线图的通道中位数拟合物体空间法线。Oren–Nayar 的均方根坡度暂取 30°。更换贴图需重新核对编码。

prepare9 每帧按 Iris 日月方向计算月面光照，将大气外线性辐亮度和覆盖率写入 C24 左半。日月方向相反时接近满月。[天空分支](../shaders/lib/deferred/sky.glsl)和水面按各自视线读取第 0 级并施加大气透射，暗月面仍遮住星点。

[写入](../shaders/program/shadow/shadow.glsl)与[读取](../shaders/lib/lighting/shadow_filter.glsl)共用正交投影畸变，保留线性深度。原版裁切使用与 GBuffer 相同的纹理 alpha 阈值。当前只读 [shadowtex1](../IrisShaders/docs/src/content/docs/current/Reference/Buffers/shadowtex.mdx) 的不透明与裁切深度。透明物体的彩色透射留给后续，方块光不投影。

| 选项 | 默认值和用途 |
| --- | --- |
| `shadowMapResolution`、`shadowDistance` | 2048，160 方块。最后 10% 向原版天空光可见性过渡 |
| `SHADOW_PCF_SAMPLES`、`SHADOW_BIAS_SCALE` | 12 次成对圆盘采样。用投影局部导数把世界长度换成纹理足迹，按接收面深度斜率校正每个采样点，偏移倍率为 1 |
| `SUN_DISC_RADIUS_SCALE`、`SHADOW_ANGLE_SCALE` | 都为 1。前者只调可见日盘，后者只调日月阴影。接触处最小滤波半径为 1.25 个纹素 |
| `SHADOW_PCF_DISTANCE`、`SHADOW_PCSS` | 普通 PCF 假设遮挡物与接收面间隔 16 m。可选 PCSS 搜索 9 个深度样本，用估计间距乘光源角半径正切得到半影半径。搜索与滤波共用向光源偏移的比较深度，额外偏移为局部纹素宽度的一半，乘偏移倍率前上限 4 cm |
| `SHADOW_HARDWARE_PCF` | 默认关闭。Iris 支持独立比较采样器时可用 shadowtex1HW，不支持时回退到手动比较。PCSS 始终用原始深度搜索 |
| `SHADOW_CONTACT`、`SHADOW_CONTACT_LENGTH` | 默认关闭。向光源方向在屏幕深度上走 8 步，默认 0.75 m。越界和背景不计遮挡 |

## 共享体积路径

1. 水面在 deferred2 用完 Lightmap 后复用 C2。R 存负的界面距离（米），GB 各打包两个 5 位值，合计记录染色 RGB 和菲涅耳透射比例。玻璃保留原 RGB。没有水面时按 opaque 的径向距离区分地形和天空。
2. [composite_a](../shaders/program/composite/volume_integrate_cs.glsl) 每个 2×2 区域选一条射线，四帧轮换采样位置。[积分](../shaders/lib/volume/integration.glsl)从晴空 Froxel 单次散射中扣除阴影，默认 6 步。ATM_MS_SHADOW_AO 默认开启，白天按每段几何阴影比例扣除部分 Froxel 多重散射增量。全阴影保留 ATM_MS_SHADOW_FACTOR（默认 0.75），云影不参与这项经验近似。需要开启大气多重散射与体积光。指数高度雾共用体积光阴影样本，使用球壳 Chapman 柱密度差计算透射，跨切点时分段。有效半径为行星半径除以 ATM_SCALE，标高与消光按世界米计。天空射线按无限远处理，地表仍受半精度距离限制。以帧直射与天空球谐近似入散射。超出阴影范围按无遮挡处理，雾作为前景层合成到地形、水面和天空，云按代表距离截断。VOLUME_FOG_STEPS 为 0 同时关闭体积光和高度雾，VOLUME_HEIGHT_FOG 可单独关闭高度雾。水下默认 8 步，补入散射，保留全分辨率解析消光。云仍用临时原型。三个介质共用一次调度，按各自有效区间积分。
3. volume 的 RGBA16F 保存有符号辐亮度增量和场景乘数。volume_guide 的 RG16F 保存有符号界面距离和以 10 m 为单位的代表距离，后者负号标记云平流。两张半分辨率图在 4K 合计 23.7 MiB。
4. [composite1](../shaders/program/composite/volume_resolve_cs.glsl) 用界面类型和距离筛选四个邻点。没有相容样本时保留原场景。[历史重投影](../shaders/lib/volume/history.glsl)复用 prepare5 的相机失效判定，按代表点回投，云额外扣除风移。逐点拒绝越界、介质改变和距离不符的历史，再按透射变化和当前邻域限制历史，VOLUME_HISTORY_WEIGHT 默认上限 0.85。
5. 两组全分辨率 RGBA16F 和 RG16F 历史按帧奇偶交换，4K 合计约 189.8 MiB。关闭 TAA 时只做空间重建。最终 C3.rgb = 增量 + 场景乘数 × 场景颜色，保留 C3.a。屏幕云不进入地形历史。

当前每条射线只有一个重投影代表点。云雾重叠、细枝、水线、快速横移和进出水时的拖影仍需游戏内检查。近景雾只修正现有大气的直射遮挡，尚未加入独立局部密度场或体素。

## 体积云（临时原型）

`CLOUD_PROTOTYPE` 默认开启。关闭后两个新增计算入口只执行空工作组，下游切回晴空路径。代码集中在 [clouds](../shaders/lib/clouds) 下，可单独替换。

- [密度与积分](../shaders/lib/clouds/prototype.glsl)使用现有 cloud_coverage.png、分层三维噪声和风场。单层球壳默认从海平面以上 1350 m 延伸到 2950 m，仅半径随大气倍率变化。默认 `CLOUD_COVERAGE` 为 0.4，`CLOUD_DENSITY` 恢复为 1.0。前者控制天气场阈值，后者只缩放消光。降雨仍会增加云量。
- 覆盖率按现有贴图和密度公式静态估算。晴天在 65.536 km 周期内均匀抽取 65,536 个位置，垂直穿过云层取 40 个中点，按云柱不透明度超过 50% 统计。上版参数 0.5 / 0.75 得到约 68.2%，当前参数得到约 33.1%。这项估算只代表水平投影下的面积，实际屏幕占比还受朝向、海拔和天气影响。
- [环境路径](../shaders/program/prepare/cloud_environment_cs.glsl)每帧写入 C16 左上方按纹素坐标从 (0,0) 开始的 136 × 240 原始区（海平面 104²、相机 136²），供球谐、GGX、水面使用。云影另用一张 192 × 192 的 R16F 近似地面透射图，覆盖相机周围 4 km 宽的区域。
- [环境映射](../shaders/lib/lighting/environment_map.glsl)以世界 +Y 为上。含云环境和 GGX 图都把海平面八面体的上四面旋转铺满正方形，相机保留八面。内部共边连续，每块外圈留 1 像素，海平面复制边缘，相机跨折缝反向取邻面。向下反射使用相机图。晴空 SkyView 单独保留太阳相对坐标和地平线加密。
- [屏幕路径](../shaders/program/composite/volume_integrate_cs.glsl)按宽高各半、默认 40 步独立积分，在空气中遇水面或不透明几何截断。按云的光学权重估算代表距离，从 Froxel 读取前景空气。按深度重建后同时遮挡背景、星点和日盘。
- 原型只积分最近一段云壳，最远 768 km。使用简化的多阶散射和单一代表深度。厚云扩散、多层、雷暴、闪电、完整云隙光及透明物体的精确排序仍未实现。细枝、地平线和穿云时的噪声需留待实测。

## 单段静水与玻璃

[前向透明层](../shaders/lib/lighting/forward_layer.glsl)在空气中先按片元距离合成空气透视，再按贴图 alpha 与已有背景混合。水下观察普通透明层缺少出口深度，跳过这层空气透视。玻璃保留环境漫射，半透明实体另算日月直射及云影。前向绘制不读当前深度做接触阴影。

[视线透射](../shaders/lib/atmosphere/surface_path.glsl)让水面、玻璃、半透明实体和延迟地表都响应 ATM_PER_PIXEL_VIEW。只有不透明地形能优先使用有效的顶点透射数据。水下出水时按同一规则计算近、远两个空气段，再剔除虚拟近段。

默认开启 [WATER_WAVE_PROTOTYPE 临时原型](../shaders/lib/water/waves_prototype.glsl)。16 组 Gerstner 波按深水色散传播，波长约 0.24–7.5 m。只扰动近水平水面的菲涅耳与反射法线，远处按像素覆盖范围淡出短波。水面几何、水深图、透射采样位置和焦散仍沿用静水路径。关闭该选项恢复平面法线。

[deferred2](../shaders/program/deferred/lighting_cs.glsl) 每帧覆盖全分辨率 img_opaque（RGBA16F，3840×2160 约 63.3 MiB）。RGB 存地表在空气透视与云合成前的直接和间接光，A 存相机到表面的径向米数。天空存未叠加屏幕云的天空，距离记为零。前向水面和共享体积路径读取快照，不跨帧复用，无需清除。透明诊断开启时不读写此图。

[透明地形入口](../shaders/program/gbuffers/water.glsl) 将水与玻璃分开。玻璃及其他透明地形使用贴图透明度、顶点染色、球谐天光与方块光，不偏移采样。水面直接写合成结果，两个分支都清除历史深度。

- [水体光学](../shaders/lib/water/optics.glsl)用折射率 1.333 计算非偏振菲涅耳反射率和水下全反射。将顶点染色近似为 WATER_TINT_DISTANCE 米后的 RGB 透射率，默认 8 m。按 Beer–Lambert 定律外推吸收，散射另计。这是外观标定，未使用实测水体光谱。水程不乘大气倍率。
- [介质区间](../shaders/lib/water/surface.glsl)假设视线只穿过一个界面。水上用地表距离减水面距离，空气只算到水面。没有水底时取深水吸收极限。水下无出口时按默认水色衰减到地表。有出口时按界面染色衰减到出口，外侧地表用累计 Froxel 差求剩余空气贡献，天空沿用完整天空近似。
- 地表镜面天空与水面回退反射使用插值后天光通道的 16 次方抑制室内漏光。均匀天光等级 15、14、13 分别保留约 100%、8.8%、0.65%。这是经验衰减，地表顶点 AO 另乘一次。SSR 命中、方块光、直射与天空漫射不使用该曲线。
- [反射](../shaders/lib/water/reflection.glsl)默认开启 WATER_SSR。水波按实际相位坐标过滤，反射方向限制在入射侧。[屏幕空间 DDA](../shaders/lib/utility/screen_ray.glsl)先将 32 m 射线裁到视锥内，沿屏幕主轴最多粗采样 24 次。历史可用时对长射线用 R1 抖动内部采样点，固定终点。线性插值 t/w 和 1/w 后相除，恢复以米计的射线距离，再与 opaque.a 的相机径向距离比较。每个从前向后的穿越区间最多二分 5 次，容差随粗步跨度变化，按残差和屏幕边缘 3.5% 范围渐退到回退颜色。长射线可能跳过薄物体。采样坐标按静态地形的 TAA 抖动补偿，未抖动的物体可能有亚像素偏差。水上未命中时回退到最近高度的天空环境。水下未命中时缺少水底辐亮度，按零处理，全反射区域可能偏黑。反射段仅按水程计算消光，尚未补反射段的空气透视和水下入散射。
- 当前不偏移透射方向。缺少第二个水界面时，瀑布、空气洞穴和多层水可能高估水程。已在水面前绘制的玻璃无法进入不透明快照，可能被水面覆盖。前景云与水面的分段遮挡也仍待处理。保留诊断视图以核对真实绘制顺序。

### 水下解析消光与折射焦散

[水下介质](../shaders/lib/water/medium.glsl)由两个入口共享。相机在水中时 deferred2 先按眼睛到地表的水程计算消光。前向水面看到出口时替换该像素。相机在空气中时只在前向阶段计算界面到水底的消光。

- [水深图](../shaders/lib/water/depth.glsl)复用 shadow 提交的水几何。按相机相对世界坐标沿 −Y 正交投影，只向独立的 512×512 R32UI 图写最高水面，随后丢弃片元以保护主阴影。Iris 每帧清零，水面高度加 4096 m 后按正浮点位序取原子最大值。默认覆盖 320×320 m，每格 0.625 m，额外占用 1 MiB。
- 水底与水下积分点查询同一张图。局部水深为水面高度减采样点高度，沿折射光线的水程为该深度除以折射方向的竖直分量。Beer–Lambert 消光使用水程，焦散投影和淡出使用同一水深。视线消光仍用相机射线的实际分段长度。WATER_SCATTERING 默认 0.045 m⁻¹。
- 水深图只记录已提交的最上层水面，假设局部平坦。阳光斜穿岸边、上下重叠水体和阴影剔除会产生误差。越界或无有效样本时回退到可见水面高度，无界面时用眼睛高度作下界。
- [水底折射焦散](../shaders/lib/water/caustics.glsl)由 WATER_CAUSTICS 控制。在世界空间滚动浅水和深水贴图，用红通道均值归一化，深度增加时淡出。硬件 PCSS 下 deferred2 改用浅水图两次，控制采样器数。关闭后仍保留消光。此路径不驱动水面几何或法线，未使用体素。
- C20 为全分辨率 R8，4K 约 7.9 MiB。deferred2 每帧覆盖，天空为零，不使用历史。水下相机直接取得地表直射 RGB。水上相机通过这张图近似分离水底直射贡献，避免让纯环境光区域出现焦散。直射与间接光颜色不同时有色差。诊断模式跳过读写。

## 透明界面诊断

在 [options.glsl](../shaders/options.glsl) 中设置 TRANSPARENCY_VIEW。0 恢复正常渲染。1 显示最后通过测试的界面。2 以 0.5 的透明度依次混合，越晚绘制的颜色占比越高。相同颜色的多层界面无法仅凭颜色还原顺序。此模式优先于 DEBUG_VIEW。

修复前的 26.3 抓帧 frame1494 中，事件 11802 已写完 C3，事件 11891 的玩家皮肤却仍写入 C0–C2。启用 separateEntityDraws 并为半透明实体、方块实体和手提供[前向入口](../shaders/program/gbuffers/translucent.glsl)。按贴图与顶点透明度混入 C3，覆盖处清除 TAA 深度。使用天空 SH、方块光和主光阴影的[漫射近似](../shaders/lib/lighting/forward_diffuse.glsl)，未加入镜面或接触阴影。不同 Iris 版本的实际排序仍需验证。

诊断时 deferred2 将 C3 清为黑色，水、半透明实体和透明手持物在原有绘制位置写入[诊断颜色](../shaders/lib/debug/transparency.glsl)。[final 四分屏](../shaders/lib/debug/depth_panels.glsl)直接读取 C3 和三张深度图，跳过曝光、历史和色调映射。深度按视空间轴向距离显示，近亮远暗，背景黑色。

| 左侧 | 右侧 |
|---|---|
| 蓝色为水，黄色为玻璃，红色为透明手持物，品红为半透明实体与其他透明地形。背面亮度为正面的 35% | depthtex0，包含写入深度的透明几何 |
| depthtex1，排除透明几何 | depthtex2，同时排除手持物 |

建议对照池塘见底、水下仰视、多层玻璃和隔玻璃看水。移动手持物比较下方两图。翻过水面时观察蓝色是否变暗或消失。诊断记录几何覆盖，不采样贴图透明度。被剔除的背面无法显示，三张图也不能当作三个连续的水面交点。当前保留前向水面基线。

## 数据归属与近似

| 修改目标 | 代码入口 | 当前依据或限制 |
| --- | --- | --- |
| 天空介质 | [大气数据](atmosphere.md) | COMPA 的 mine、ARPC、SkyLab。大气地面反照率只留海洋，地形本身仍用材质颜色 |
| 原版材质 | [材质参数](../shaders/lib/materials/material.glsl)、[原版材质构造](../shaders/lib/materials/vanilla_material.glsl)、[vanilla.glsl](../shaders/lib/materials/vanilla.glsl) | RGBA8 保存带顶点色的 sRGB，读取时线性化。无材质属性时采用相对折射率 1.5、粗糙度 0.75 的介电近似 |
| 局部照明 | [GBuffer](../shaders/program/gbuffers/common.glsl)、[阴影](../shaders/lib/lighting/shadow.glsl) | Lightmap 的 2.2 次幂、满级方块光 BLOCK_LIGHT_LUX 为经验标定。Fake GI 仅在显式开启时参与 |
| 日盘和显示 | [sun_disc.glsl](../shaders/lib/atmosphere/sun_disc.glsl)、[曝光](../shaders/lib/post/exposure.glsl)、[最终显示](../shaders/program/final/final.glsl) | 太阳照度 130,000 lux。日盘按角半径和临边昏暗归一，显示乘 1/8。量化抖动只加在 SDR 输出 |

[原始环境采样](../shaders/lib/lighting/raw_environment.glsl)在含云时读取 C16，晴空时读取 SkyView。prepare8 使用 prepare5 的帧常量选择太阳方向和相机高度。反射方向朝下时切换至相机层，海平面卷积自身仍将下半球视作黑色。

C16 为 144 × 480 RGBA16F，单张 540 KiB。prepare4_a 写行 0–239。prepare8 在含云模式只读取该区域，关闭云时读取晴空 SkyView。它将海平面和相机层分别按 2×2 排入行 240–335 和 336–479。各方块保留一圈出血，显式采样 LOD 0，不对整张图生成 Mipmap。计算阶段之间依赖 Iris 内存屏障，不翻转 C16。只读当帧已写区域，空白区域无需初始化。

## 星点与曝光

CS [星点合成](../shaders/lib/stars/resolve.glsl)将亚像素光通量双线性分配给四个相邻像素，按原衰减核的单位面积积分 0.392π 标定。半径从 1 到 1.5 像素时平滑切换至圆盘。星表颜色与峰值亮度仍沿用原标定。

[曝光](../shaders/lib/post/exposure.glsl)在每个测光格中逐样本计算 log₂ 亮度，归约时按到屏幕中心的距离加权。composite2 从场景尺寸除以 32 截断得到测光网格，每轴至少一格。16×8 个工作组跨步遍历，组内 64 线程归约。SSBO 3 每组写一个 FP32 vec2，分别存加权对数亮度和与权重和。composite3 用 128 线程归约全部结果。启用测光时逐帧覆盖，不跨帧读取，固定曝光时两端都跳过。参考亮度为 0.1 场景单位。EXPOSURE_CENTER_FALLOFF 设为 0 时均匀测光。EXPOSURE_ADAPT_STRENGTH 控制自动补偿比例，EXPOSURE_MIN 和 EXPOSURE_MAX 限制自动增益，在此基础上加 EXPOSURE_EV 档补偿。明暗共用 EXPOSURE_ADAPT_RATE，单位为每秒。强度为 0 时跳过测光，固定增益为 2 的 EXPOSURE_EV 次方。

### 高光、Bloom 与镜头

[Bloom](../shaders/lib/post/bloom.glsl)在曝光后的线性空间计算。C5 至 C14 的 RGB 为模糊均值，A 为有效层数。每次上采样用 n/(n+1) 混入来自下一级的 n 层均值，单像素层的权重为零。避免了多层直接相加使半精度溢出的情况。模式 0 保留默认强度 0.03，均匀区域不随层数增亮。模式 1 使用阈值和软过渡，低于过渡区贡献为零，最后按层数恢复加法增益。

composite2_a 将 C24 右半的 512×512 日盘坐标投到屏幕。[可见性](../shaders/lib/post/solar_visibility.glsl)将出屏和深度遮挡处的 RGB 置零，其余记录大气和可选云透射。A 记录完整圆盘区域，含被遮挡部分。未写深度的透明物不参与几何遮挡。composite23 请求 Iris 生成 mipmap，鬼影与 final 光晕读取第 9 级（2×1）右侧 RGB/A，得到以完整日盘为分母的平均透射。第 10 级会混入月面。SSBO 0 仅存曝光，保留 16 字节分配。

[最终镜头效果](../shaders/lib/post/lens.glsl)根据太阳投影位置生成光晕和七个内部反射斑，仅由太阳驱动，轮廓与颜色为艺术近似。[composite23](../shaders/program/composite/ghosts.glsl) 只让首个输入三角形生成七枚精灵，以 ONE ONE ZERO ONE 累加到每帧清黑的半分辨率 C23。final 将鬼影和连续光晕一起乘曝光后加入 HDR，不回送测光或 Bloom。暗角在线性空间应用，默认关闭。[色调映射](../shaders/lib/post/tonemap.glsl)保留 ACES 和 GT7，并提供模式 2。最大通道不超过 0.75 时保持线性，更亮时按相同比例压缩三个通道，最后统一编码 SDR 并抖动。

## 资源与检查

资源表使用 22 个常规颜色附件，另有可选 C15。0 至 2 为原版反照率、世界法线和 Lightmap，3 为 HDR，4 和 22 空置，5 至 14 为 Bloom。C15 留给可选的地形顶点光照，LabPBR 后续另行分配。[C16 至 C21](passes.md) 依次为环境图集、云影、体积距离、回退天空、直射占比、Froxel。C23 为鬼影，C24 为日月图集。重排槽位时应完整重建，不能混用旧入口。

本布局要求 Iris 1.10.5 或以上。[颜色附件](../IrisShaders/docs/src/content/docs/current/Reference/Buffers/colortex.mdx)有主副两份，默认逐帧清除。计算着色器通过 colorimgN 写入，各消费者通过 colortexN 读取，C16 至 C21 不用片元输出切换主副本。[自定义图像](../IrisShaders/docs/src/content/docs/current/Reference/Buffers/custom_images.mdx)最多 16 张，当前全部打开时使用 15 张。地形、GTAO、体积颜色和距离的历史各自保留两张不清除的图，显式按帧号交换。

Froxel 图集宽高分别为屏幕的 0.154、0.83 倍。生产和采样共用整数分块，横向 3 列，纵向 16 层，每块留一圈边界。每轴 0.054 的调度比例覆盖单块宽高。有效积分范围从入气点到地面或出气点。切片规则见[大气说明](atmosphere.md)。尚无沿途可见性场，空气多重散射保持原值，地表天空光只用于局部照明。晴空下半球只含大气贡献，未加入附近地形反弹。

日常使用 `python -B tools/check_pack.py --programs` 编译默认入口。完整模式 `python -B tools/check_pack.py` 可在临时目录检查生成入口、图形阶段链接、方块分类、雨滴图集、干燥与静水分支、时域开关和历史图像绑定、SSBO 布局、纹理读写和调度范围。该检查不启动游戏，不能判断驱动同步、画面和性能。

### 半分辨率复用与采样

C5（RT_HALF，RGBA16F）在同一帧内分四段使用。deferred 写 GTAO，deferred1_a 消费后即失效。开启 RSM 时 deferred1_c 写间接照度，deferred1_d 降噪后即失效。composite_a 写体积积分，composite1 重建，composite2_a 最后读取透射率。composite4 才能覆盖整张图作为 Bloom 首层。严禁提前覆盖或把 C5 当作跨帧历史。C5、C16、C17、C24 跳过逐帧清除，读取有效区域前由相应计算程序完整写入。C23 精灵只覆盖局部，必须清黑。

[噪声](../shaders/lib/utility/noise.glsl)集中提供交错梯度噪声、二维与三维值噪声和输出抖动取样。[采样序列](../shaders/lib/utility/sampling.glsl)集中提供 Halton、Hammersley、黄金角及时间序列。阴影使用像素中心，GTAO 使用半分辨率格点，体积使用整数像素位置。保留各自的采样坐标，避免引入共享可变随机状态。

RSM 独立使用 [STBN 图集](../shaders/textures/stbn.dat)。运行 `python -B tools/generate_stbn.py` 可离线生成，依赖 NumPy 与 SciPy，不参与常规构建。固定种子下分别优化各帧的空间低频和各像素的时间低频，每轮恢复均匀秩，角度通道额外优化正弦和余弦。两个通道独立生成，未联合优化二维投影。64 帧按行排成 8×8 格，每格 128²，整图 1024² RG8，占 2 MiB。以半分辨率整数坐标取样一次，R 旋转采样盘，G 偏移对数半径分层。静态地形开启 RSM_TEMPORAL 后按帧循环，其他情况固定第 0 帧。云、积水及最终输出继续使用 256² noise.png，保留原周期和插值。

原版普通材质默认粗糙度 0.75、IOR 1.5，按正入射 Fresnel 计算 F0，默认 0.04。湿润变暗、平滑程度、积水粗糙度和最高方块光照度为可调经验值。分类表与 0.52 裁剪阈值保留原值。

### DH 不透明地形

依据 [Iris 的 DH 接口](../IrisShaders/docs/src/content/docs/current/Reference/Mod%20Support/distant_horizons.mdx)，[dh_terrain](../shaders/program/dh/terrain.glsl) 先写 C0–C2。使用 DH 的投影矩阵栅格化，在片元中取视空间位置的长度，C2.a 保存负千米数。原版几何随后覆盖同像素的 GBuffer。deferred2 优先使用有效的原版深度，仅在深度为 1 且 C2.a 为负时沿相机射线重建远景位置。两套投影共用相机方向和视场，近远裁剪面可以不同。C2 每帧仍需清零。

[材质映射](../shaders/lib/materials/distant.glsl)按 DH 粗分类选择原版材质。金属统一近似为铁，发光体和熔岩取满级方块光。纹理接口不可用时沿用顶点色。远景使用逐像素照明，跳过地形 TAA、GTAO、C15 和积水。没有新增延迟阶段采样器或附件。

地表按实际距离采样 Froxel，img_opaque.a 将距离以米传给云雾重建和日盘可见度检查。该半精度快照上限为 65 km，超出后体积遮挡距离会截断。地面云影仍限于相机附近 4 km 宽的区域。暂不启用 dh_shadow，未实现专用 DH 水面和地形曲率。静态变体以测试声明模拟 Iris 注入，运行时需确认 DH 接缝、远山挡云及纹理采样。

## RSM 与方向性体素可见度

LIGHTING 菜单中的 RSM_GI 默认开启。关闭后恢复原 SkyView 地球项参与漫射球谐，允许原 Fake GI 选项生效。开启时 prepare3 将完整天空与去掉地球项的大气辐亮度之差写到 C25，prepare5 在投影相机层 SH 前扣除。晴空按 SkyView 的下半层坐标采样，含云时用低频云透射率估算保留比例，云边和地平线附近可能有残差。屏幕天空与反射仍使用完整环境。没有更改大气多重散射中的地面参数。

[阴影程序](../shaders/program/shadow/shadow.glsl)输出 RGBA8 线性漫反射率和 RG8 世界法线，按干燥材质近似。默认 2048² 时两张图合计 24 MiB，实际额外分配取决于 Iris。使用 reversed 裁剪，保留相机周围 64 m 的几何。按 at_midBlock 定位方块中心，跳过已分类的水、玻璃、草叶和树叶。未分类非整块可能遮挡过多，未提交的几何无法参与。

[可见度网格](../shaders/lib/gi/visibility.glsl)以相机所在方块为中心，每帧重建 128×64×128 个 1 m 占用单元。三轴位串共 384 KiB，中心 64×32×64 格另存近场距离，每格六个 5 位轴向距离打包为一个 uint，31 表示开放，位 30 标记实体格。SSBO 4 总大小为 896 KiB。

[方向可见度过滤](../shaders/lib/gi/visibility_filter.glsl)沿几何法线偏移 4 cm 选择接收格。轴对齐面只在切平面读取四格，积水用 C2 标记恢复 +Y，其他倾斜面读取八格。相对体素中心使用五次 Smootherstep。排除实体、越界和接收面背后的格子，在局部邻域内最多沿共享面扩展三步，剔除不连通的对角格，再归一化。接收点越界或无有效权重时回退开放。

距离只在 RSM 循环前读取一次并换算到同一原点。每个有效反射点先逐格比较六向距离，按方向分量平方合成遮挡，再按空间权重混合可见度，避免直接插值开放距离。斜墙、门窗、半砖及网格边界仍可能漏光。无逐像素体素步进。各阶段依赖 Iris 默认的计算调度屏障，不应开启并发计算。

[远场探针](../shaders/lib/gi/probes.glsl)由 LIGHTING 的 RSM_FAR 默认启用。SSBO 5 为 32×16×32 个间隔 4 m 的世界固定探针，每格六个半精度轴向辐照度与历史状态，共 256 KiB。setup3 清空，deferred_a 每帧轮换八组中的一组，每个有效探针用 128 个 STBN 扰动的 RSM 样本，沿反弹路径间隔 0.875 m 查询占用，越界按开放处理。滚动复用重叠格，新增格、实体格和日月切换清历史。最多按八次更新的权重平滑，关闭 RSM_TEMPORAL 时仍轮换更新，固定序列且不累积。

近场按实际三维反弹距离 d 乘 1−w，远场乘 w，其中 w = smoothstep(8 m, 12 m, d)，56–64 m 远场额外渐隐。两者估计同一次反弹。远场以中性反射率 0.25 近似发射面，只存单位直射照度下的响应。deferred1_c 剔除背侧、无效和中点遮挡探针，归一化三线性权重，按法线分量平方组合六向值。合并后统一应用直射照度和云影。探针与像素的积分原点不同，分权在同一距离上严格互补，空间插值仍有误差。冷启动最多八帧填满，薄墙、网格边缘、阴影图未覆盖区域可能漏光或偏暗。

[一次反弹](../shaders/lib/gi/rsm.glsl)在正交光源平面按米采样 12 m 圆盘，16 个对数分层黄金角样本，按阴影纹素中心反解畸变。光源入射余弦与投影面积变换抵消。使用相机直射照度和接收点云影近似局部光照，限制近场尖峰并在范围边缘渐隐。[重建](../shaders/lib/gi/resolve.glsl)按深度和法线筛选四邻域，入射照度只乘一次接收材质漫射响应，不再乘 GTAO。仅原版深度的延迟地表接收，DH、前向透明层及阴影距离外没有这项补光。GI 单独保存半分辨率的未曝光照度历史。需实测墙角漏光、低角度光噪点、镜头移动稳定性和阴影绘制开销。

LIGHTING 中的 RSM_TEMPORAL 默认开启，仅在 RSM_GI 开启时生效。它独立控制 STBN 的时间维度与 GI 历史复用。关闭全局 TAA 仍由 prepare5 维护相机变换和连续性标记，投影抖动为零。关闭 GI 时域时仅做空间滤波，全局 TAA 仍可处理最终合成画面。

[GI 重投影](../shaders/lib/gi/history.glsl)在 deferred1_c 使用相机变换和前帧投影，补偿两帧的投影抖动。对 C26 的四个历史候选逐个核对 C28 帧号、法线及历史长度，按实际采样位置还原各自的视空间坐标，以相对接收平面的垂距筛选。有效照度与置信度加权的历史长度写入 C27。deferred1_d 随后覆盖 C26 与 C28，依赖 Iris 默认计算屏障。

[GI 降噪](../shaders/lib/gi/denoise.glsl)在当前帧 3×3 邻域估计均值和方差，约束历史颜色。稳定地形历史长度从 1 增至 32，当前帧权重为长度的倒数。动态物体使用固定序列和空间滤波，历史长度为零。空间滤波与上采样共用[接收平面权重](../shaders/lib/gi/grid.glsl)，另按法线差和沿面距离衰减。细小几何仍可能漏采，光照突变时可能出现短暂残影。

C5、C26、C27、C28 均为宽高各半。C26–28 在 4K 下各取一份合计约 39.6 MiB，其中 C28 新增约 7.9 MiB。全分辨率 deferred2 仅重建间接照度并应用接收材质。
