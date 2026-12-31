# R6 物理与精度复查

本记录针对当前工作区的源码静态复查，覆盖材质/BSDF、前向与延迟光照、水体、大气、时域累积、曝光后处理和资源精度。它描述公式及接口能支持的结论；没有把静态分析当成画面或数值验证。R6 后续验证状态由 `docs/refactor-progress.md` 维护。

## 已修复

- [units.glsl](../shaders/lib/utility/units.glsl) 的注释原先称 1 场景单位约为 20,000 cd/m²，与同文件的 `NITS_PER_UNIT = 5000.0` 不符。保留常量和标定，只更新注释为当前 5,000 cd/m²/单位，并说明 20,000 是旧标定。大气日照常量仍为 130,000 lux，换算后为 26 个归一化照度单位，仍须乘投影余弦与 BSDF 才能得到出射亮度（[constants.glsl](../shaders/lib/atmosphere/constants.glsl)）。

## 复查证据与影响

### 单位与能量分配

- [units.glsl](../shaders/lib/utility/units.glsl) 把亮度的 cd/m² 与照度的 lux 用同一 `NITS_PER_UNIT` 标度，注释给出的理由是 Lambertian `L = ρE/π`；[block_light.glsl](../shaders/lib/lighting/block_light.glsl) 用同一 lux 标度作为用户标定的块光输入。代码路径内部单位一致，但块光的 5000 lux 是标定旋钮，不是游戏光照的实测照度。
- [surface.glsl](../shaders/lib/lighting/surface.glsl) 的直接漫反射与 GGX 高光共用直接入射照度。启用直射高光时，普通表面漫反射乘 `1-F`，镜面项由 GGX 分布、Smith 可见度和 Schlick F 计算；间接路径从 DFG 表取 `F0*A+B`，用其在漫反射与镜面环境间分配权重。薄片直射漫射固定乘 1−F0，不能据此保证开启镜面后的掠射角能量守恒。两项镜面开关在 [options.glsl](../shaders/options.glsl) 默认关闭，未改默认值。
- 标准漫反射 `1/π` 与薄片分支的 `abs(NoL)` 投影因子相符。草叶薄片的透射权重、草冠余弦波瓣、背散射权重、材质粗糙度/孔隙率、湿润变暗与平滑均是艺术参数；这些参数不能据此解释为测得的叶片或方块 BSDF。`FAKE_GI_ENABLED` 是额外近似项，默认关闭。
- 前向半透明层在 [forward_layer.glsl](../shaders/lib/lighting/forward_layer.glsl) 用线性底色乘 `1/π`，再乘直射与天空/块光照度；透明层按 alpha 混合。水面与玻璃分别走水体和前向路径。[半透明实体和手持物](../shaders/lib/lighting/forward_diffuse.glsl)计算日月直射，只有玻璃及未分类透明地形采用零直射输入、保留天空与块光，这与既有设计说明一致，但不代表完整玻璃 BSDF。

### 水体与跨介质路径

- [water/optics.glsl](../shaders/lib/water/optics.glsl) 中 IOR 1.333 用精确非偏振介质 Fresnel；顶点水色按 8 m 参考距离反推 RGB 吸收系数，之后由 Beer–Lambert 指数外推。该色值是 vanilla 水色外观标定，并非吸收光谱数据；`WATER_SCATTERING = 0.045 m⁻¹` 也是可调参数。[pipeline.md](pipeline.md) 已说明这两类近似及路径单位。
- [water/medium.glsl](../shaders/lib/water/medium.glsl) 把水深除以折射光线竖直分量用于入射光程，视线消光则直接按米计；水面菲涅耳在空气/水两侧交换 IOR。检查到海平面平面假设和由 `water_depth` 贴图恢复局部水深，单位均为世界米，没有发现把 `ATM_SCALE` 乘进水程的错误。
- [deferred/opaque.glsl](../shaders/lib/deferred/opaque.glsl) 将直射亮度占总亮度的比例写到 C20 R8，水面据此只对水底直射份额应用焦散。该标量比例会丢失直射与间接光的 RGB 色差，现有 `pipeline.md` 已记录；8 位量化和强彩色光下误差仍需画面验证，暂不改变资源格式或算法。
- 水下 SSR 命中按水色吸收/散射衰减，水面空气侧反射按天空和环境表取值。`beyondExit` 通过对比近/远空气传输反解水下背景，遇近乎不透明通道有 `1e-4` 下限保护。该反解在强消光时会放大误差，且水面波原型没有位移几何；属于已知近似，未在静态复查中证实为可安全改正的错误。

### 大气与空气透视

- [atmosphere/constants.glsl](../shaders/lib/atmosphere/constants.glsl) 的世界换算为 `0.001 * ATM_SCALE` km/m；场景距离输入仍是米。大气半径、消光系数及 LUT 高度在大气坐标中计算。`surface_path.glsl` 先从米换到 km，再用 Froxel 累积散射和透射；顶点视线透射或逐像素透射只覆盖 transmission，不替换 Froxel 散射。
- [atmosphere/medium.glsl](../shaders/lib/atmosphere/medium.glsl) 将瑞利、气溶胶、臭氧消光与散射系数组合，分段传输用 `segmentWeight` 近似常源积分。光源方向到视线的相位函数由单独模块提供。COMPA aerosol 和 Hillaire 多重散射有重复反馈扣除模式，符合 overview 中的来源/近似说明；参数拟合的逐波段误差、COMPA 数据适用天气范围仍需和生成数据记录一起核对。
- Froxel 使用 RGBA16F 保存单次散射、多重散射和透射率。共享图集尺寸、边界 padding 和读取映射相互匹配。半精度对高辐亮度/高消光/极远路径的累积误差尚无定量上界；大气边缘和地平线仍应做高精度参考对比。

### 时域、曝光与精度

- [temporal/resolve.glsl](../shaders/lib/temporal/resolve.glsl) 先用带正亮度压缩的颜色做局部范围裁剪，再在未曝光场景值中混合；压缩逆变换对应 `x/(1+Y)` 的亮度映射。历史按深度符号区分地形/水面，并逐 tap 核对历史深度。未发现曝光被写入历史或被重复应用的问题。
- 水面只按相机运动重投影，不跟踪水波法线、反射物运动；水面反馈另有 0.65 上限。边缘、细高光和高速运动的重影仍需动态画面验证。FP16 历史颜色及深度、深度容差随距离增加带来的远景拒绝/误接收阈值应通过抓帧测量。
- [post/exposure.glsl](../shaders/lib/post/exposure.glsl) 对场景线性亮度求加权对数均值，参考值 0.1 scene units；`EXPOSURE_EV` 与适应增益在最终阶段只应用一次。Bloom 使用最终已曝光场景（见 [final.glsl](../shaders/program/final/final.glsl)）或按另一模式先提取阈值，保持曝光路径一致。测光的参考亮度、阈值、适应速率是观感设定，不是显示器标定。
- RGBA16F 场景与历史受半精度约 65,504 上限限制；[guards.glsl](../shaders/lib/utility/guards.glsl) 默认在写入边界夹到 65,000，保留 NaN 以暴露来源错误。夹值会让极端高光和超远距离失真但防止 Inf 污染后续通道。全屏 HDR 高亮、镜面开启、不同曝光范围组合应专门测量饱和比例。

## 需要实测的风险

- R6 涉及的水、天空和材质估值有意包含视觉标定。没有可靠的参考数据或目标画面时，不改这些常数或重写模型。
- Iris 实际透明排序、不同 GPU 半精度行为、光照积分误差、色彩闪烁/重影、焦散色偏和运行时带宽不能从源码单独确认。
- R8 C20 对 RGB 分量的压缩、基于半精度的距离存储、非常亮 HDR 的夹值是明确资源/精度折衷。若抓帧证明出现可见错误，再评估提升格式或改写编码的显存与带宽代价。

## 建议的后续静态/实测项目

1. 用 CPU 双精度参考对 GGX DFG（512 样本估计与 LUT 插值）、介质 Fresnel、薄片半球积分及草冠 BRDF 做角度/粗糙度扫描；镜面默认关闭时另测基础漫反射能量。
2. 对大气 LUT 与 Froxel，在地平线、海平面、晨昏、ATM_SCALE 极值和高海拔，用更高采样率/FP32 对比透射及 RGB 辐亮度误差；核对离线拟合数据来源和采样范围。
3. 用合成水槽验证法线两侧 Fresnel、不同水深/仰角的 Beer–Lambert 曲线、SSR 失败回退及 C20 焦散份额，特别检查空气透视反解在近乎不透明路径下的稳定性。
4. 对 TAA 高光、遮挡边缘、远距离深度和水面运动抓帧；记录 FP16 量化、历史拒绝率、重影范围和曝光变化时的稳定性。
5. 统计完整 HDR 帧中达到 65,000 guard 的像素比例，并分别检查曝光/ Bloom/镜面选项组合，确认是否需要更合适的编码或资源格式。

## 补充数值抽查

按源码公式以双精度对每个半球做 128 个余弦区间 × 256 个方位角的中点积分，计入投影余弦。观察余弦为 1、0.5、0.05 时，草叶薄片漫射波瓣的正反面积分均为 0.60 和 0.40。草方块草冠模型在逆反射权重 0.2 下分别为 0.293、0.486、0.526。这里未计入材质底色、菲涅耳与镜面项，不能推断完整材质的能量守恒。
