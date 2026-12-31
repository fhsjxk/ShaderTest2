# ShaderTest2 工程规范

适用于本仓库自有的 GLSL、Python、资源声明、数据和文档。新代码遵循下列规则。旧代码在相关改动中逐步对齐，保持改动范围可审查。Iris 接口、既有文件格式和第三方原始资料沿用其外部约定。

## 1. 决定代码放在哪里

| 位置 | 职责 | 例子 |
|---|---|---|
| 构建产物 `world0/` | 由构建脚本生成版本、阶段宏和入口引用 | `deferred2.csh` |
| `shaders/program/<阶段>/` | 声明阶段接口，决定线程范围、执行顺序和写入目标。每个文件必须定义入口并被构建映射使用 | [lighting_cs.glsl](../shaders/program/deferred/lighting_cs.glsl) |
| `shaders/lib/<领域>/` | 实现可单独解释的算法、数据结构、采样和资源适配。即便只有一个调用者，也放在相应领域 | [地表光照](../shaders/lib/lighting/surface.glsl)、[水体光学](../shaders/lib/water/optics.glsl) |
| `shaders/lib/deferred/` | 读取 GBuffer、重建位置，组织延迟路径需要的数据 | [opaque.glsl](../shaders/lib/deferred/opaque.glsl) |
| `shaders/lib/universal/`、`utility/` | 跨阶段共享的缓冲区契约、通用数学和单位换算 | [buffers.glsl](../shaders/lib/universal/buffers.glsl) |
| `tools/`、`docs/` | 离线生成与验证、实现说明与决策记录 | [静态检查](../tools/check_pack.py)、[管线](pipeline.md) |

程序目录对应 Iris 入口族，如 composite_a 和 composite1 分别对应 composite/volume_integrate_cs.glsl 与 composite/volume_resolve_cs.glsl。算法领域放在文件名前缀，库仍按领域组织。

依赖方向为生成入口 → 程序 → 领域模块 → 基础模块。禁止源码反向引用 `program/`，也禁止程序之间互相包含。每个库显式包含直接依赖，新库使用唯一的包含保护宏，避免循环引用和依赖包含顺序。优先用 `#include "/lib/..."`。

判断函数归属时看它需要什么数据。比如地表着色需要解码后的材质、法线、视线和光照，因此属于 `lib/lighting/`。读取深度、处理 TAA 偏移和解码附件属于 `lib/deferred/`。线程越界判断、分支调度和最终写回留在入口。只服务于线程组归约或阶段输出的小函数可就近保留。拆分源码不要求新增 GPU Pass。

新增算法前检查已有实现。相位函数归入 `lib/atmosphere/phase.glsl`，HG 的两个方向都从散射点向外，观察射线从相机指向场景时传入 `-dot(ray, light)`。各介质保留自己的波瓣参数和混合方式。sRGB 解码与 Rec.709 亮度使用 `lib/utility/color.glsl`，屏幕逆投影使用 `lib/utility/projection.glsl`，调用方负责抖动补偿。独立参考模型允许保留原公式以便对照。

## 2. 命名与格式

| 对象 | 约定 | 示例 |
|---|---|---|
| 自有目录、GLSL 文件、Python 模块与函数 | 小写下划线，名称表达用途 | `sky_specular.glsl`、`check_shader_structure` |
| 计算程序 | `<职责>_cs.glsl`，图形程序按用途命名，阶段通过现有宏区分 | `frame_constants_cs.glsl`、`water.glsl` |
| GLSL 结构体、缓冲块和 Python 类 | PascalCase | `SurfaceInputs`、`FrameBlock` |
| GLSL 函数、字段、变量 | lowerCamelCase，函数优先动词，布尔值表达可读条件 | `shadeSurface`、`viewDistance`、`isVisible` |
| 常量、开关和模板键 | 大写下划线，优先使用已有领域前缀 | `WATER_IOR`、`SHADOW_PCSS`、`RT_HDR` |
| 自定义可写图及其采样器 | 相同词干的 `img_*` 与 `sampler_*`，独立输入贴图以 `Tex` 结尾 | `img_skyview`、`sampler_skyview`、`moonNormalTex` |

遵循 [.editorconfig](../.editorconfig)，UTF-8、CRLF、四空格、文件末尾换行。GLSL 统一使用 Allman 风格。函数、结构体、接口块和控制流的左花括号独占下一行，与声明或控制语句对齐。右花括号后若有 else，另起一行。空函数也展开为两行花括号，二元运算与逗号留出空格。局部公式允许 `N`、`V`、`L`、`NoV`、`uv` 等通用记号。跨函数接口写清语义，如 `worldNormal`、`viewPosition`、`distanceKm`。避免用 `temp2`、`new`、`final2` 或无范围的 `common` 命名新模块。

## 3. 资源、配置与构建

- 在 build.py 的 RENDER_TARGETS 中显式指定固定槽号。C4 和 C22 已退役，C15 留给可选顶点光照。BLOOM_CHAIN 从 C3 起步，C5–C14 同时决定各层尺寸和入口读写顺序。
- 在 GBUFFER_VARIANTS 中明确指定 common、water、translucent 或新增源码名。缺少源码应直接报错。计算程序在 COMPUTE 中按 Iris 入口名映射到同族目录。

- `options.glsl` 管用户选项，默认值应出现在候选列表中。`settings.glsl` 放引擎设置。领域内固定参数留在其所属模块。外部接口命名保持兼容。
- 颜色附件在现有 RT 表中维护槽位与格式。自定义图像、贴图、SSBO 容量、混合和开关在 `shaders.properties` 中声明。共享缓冲布局只定义一次，校验偏移、步长和总字节数。
- Iris 提前解析的 `RENDERTARGETS`、格式、布局与调度声明，生成后必须符合对应解析器所需的字面量形式。普通条件编译使用 GLSL 宏。避免把 Iris 必须预先读取的值藏进宏或表达式。
- 新资源写明格式、尺寸、每通道含义、单位、生产者、消费者、清除与失效条件、可选路径和显存成本。说明读写是否跨帧、是否需要同步。禁止在同一绘制中采样当前写入的颜色目标。历史和快照必须有明确的有效期。
- 计算程序检查边界、非整倍数分辨率与空输入。工作组屏障必须能由组内所有线程一致到达。新增变体检查采样器及图像绑定预算，关闭功能时避免读取失效资源。
- `build.py` 负责复制、必要模板、入口映射、重复 Pass 和部署。新算法不放进构建器。Python 工具优先使用标准库与 `pathlib`，隔离导入和执行，显式指定文本编码。离线生成器说明输入、输出、依赖及复现方法。

## 4. 物理量、数据与近似

- 世界空间固定 1 方块 = 1 m。大气尺度仅作用于大气计算。接口区分世界、相机相对、视图、裁剪和纹理空间，明确方向正负和深度类型。
- 区分辐亮度、照度、透射率、光学厚度与有长度量纲的系数。场景线性值沿用 [单位定义](../shaders/lib/utility/units.glsl)，曝光和输出编码各应用一次。标明贴图是颜色、线性数据还是编码法线。
- 物理常量注明来源或推导。拟合参数标注输入数据、适用范围和误差。艺术补偿明确作用位置。查找表记录轴、映射、归一化、采样边界和生成工具。新数据附来源及可追溯版本，禁止凭猜测补全来源。
- 临时代码写清用途、已知局限和替换条件。参考模型独立放置。将暂时无法验证的行为列入实测清单，不能把静态编译通过写成画面、性能或物理正确性的证明。

## 5. 注释与交付

普通维护注释解释约束、公式和原因。个人笔记使用 `///`，保留已有 TODO、正文与重复项。完成后在相邻行标注已完成并更新 [笔记索引](shader-notes.md)。文档链接使用仓库相对路径。管线变化同步 [Pass 表](passes.md) 和 [实现说明](pipeline.md)，计划与实际状态分别维护。

改动完成后按顺序检查。

1. 用 `git diff --check` 查看格式问题，核对未跟踪文件和已有用户改动。
2. 日常运行 `python -B tools/check_pack.py --programs`，在临时目录构建，检查入口目录、程序引用、附件槽位、格式、尺寸及资源重名，再编译默认程序入口。需要核查变体、链接与实际活跃绑定时再运行 `python -B tools/check_pack.py`。两种模式均不要求单独编译库。
3. 运行 `python -B build.py` 更新本机光影包。报告检查、构建、部署各自的结果和未验证项。默认不启动游戏或生成安装包。

自动检查能识别目录、入口和引用关系。函数职责、物理假设、数据来源和性能取舍仍需人工审查。

## 宏与设置分组

- [options.glsl](../shaders/options.glsl) 使用大写领域前缀，整体开关用 TAA_ENABLED、GTAO_ENABLED，原型用 CLOUD_PROTOTYPE、WATER_WAVE_PROTOTYPE。细分功能采用领域加功能名，带单位的值标注 M、LUX 等后缀。
- [settings.glsl](../shaders/settings.glsl) 集中推导 USE_ 开关。Iris 内建量保留原拼写，SHADER_、GBUFFER_ 与 BLOOM_SRC 等入口标记由生成器写入。库保护宏按目录和文件名组织，遇到选项重名时增加用途限定。
- 在 [shaders.properties](../shaders/shaders.properties) 的对应 screen 分组中登记新公开选项。资源模板 RT_ 对应 colortex，IMG_ 对应自定义图像尺寸和调度。复用 C5 时使用 RT_HALF，新增读者必须核对 [Pass 表](passes.md) 中的覆盖时机。

### 旧设置迁移

旧配置文件中的以下键需要改名。未迁移的键会回到包内默认值。

| 旧名 | 新名 |
|---|---|
| ENABLE_SPECTRAL | ATM_SPECTRAL |
| MULTISCATTERING | ATM_MULTISCATTERING |
| ENABLE_TAA | TAA_ENABLED |
| ENABLE_GTAO | GTAO_ENABLED |
| GAMMA | TONEMAP_GAMMA |
| SKY_TEST_MODEL | ATM_TEST_MODEL |
| SKY_HUE_1D | ATM_HUE_1D |
| TEMP_VOLUMETRIC_CLOUDS | CLOUD_PROTOTYPE |
| TEMP_WATER_WAVES | WATER_WAVE_PROTOTYPE |
| GUARD_LEVEL | DEBUG_GUARD_LEVEL |
| FAKE_GI | FAKE_GI_ENABLED |
