// ═══ Surface path ════════════════════════════════════════════

// Everything the surface shader needs, gathered once so the shading function
// takes a single argument instead of ten.
struct SurfaceInputs
{
    vec3  albedo;
    vec3  N;
    vec3  V;
    vec3  sunIrradiance;   // RGB, already attenuated by the atmosphere
    float NdotL;
    vec3 shadow;
    float skyVisibility;
    float blockLight;
    float viewDistance;    // euclidean, in blocks
};

// G-buffer reads plus the geometry that both the shadow lookup and the fog need.
SurfaceInputs readSurfaceInputs(ivec2 pixelCoordinate, vec2 uv, vec2 clipXY, float depth)
{
    SurfaceInputs s;

    s.albedo = texelFetch({{RT_ALBEDO}}, pixelCoordinate, 0).rgb;
    vec4 normal   = texelFetch({{RT_NORMAL}}, pixelCoordinate, 0);
    vec4 lightmap = texelFetch({{RT_LIGHTMAP}}, pixelCoordinate, 0);

    /// 注意现在各处会散落这类注释，看到后记入一个md中整理
    /// 注意现在各处会散落这类注释，看到后记入一个md中整理
    /// 注意现在各处会散落这类注释，看到后记入一个md中整理
    /// 注意现在各处会散落这类注释，看到后记入一个md中整理
    /// 注意现在各处会散落这类注释，看到后记入一个md中整理

    /// 这里阴影相关的一大片都是从某个示例里抄来的，也是临时实现，后期需要重构/重写，要添加pcss和各种pcf参数调整以及优化性能和效果，比如硬件pcf和阴影边缘的余弦衰减

    /// 注意现在各处会散落这类注释，看到后记入一个md中整理
    /// 注意现在各处会散落这类注释，看到后记入一个md中整理
    /// 注意现在各处会散落这类注释，看到后记入一个md中整理
    /// 注意现在各处会散落这类注释，看到后记入一个md中整理
    /// 注意现在各处会散落这类注释，看到后记入一个md中整理

    vec3 NDCPosition = vec3(clipXY, depth * 2.0 - 1.0);
    vec3 viewPosition = projectAndDivide(gbufferProjectionInverse, NDCPosition);
    vec3 feetPlayerPosition = (gbufferModelViewInverse * vec4(viewPosition, 1.0)).xyz;
    vec3 shadowViewPosition = (shadowModelView * vec4(feetPlayerPosition, 1.0)).xyz;
    vec4 shadowClipPosition = shadowProjection * vec4(shadowViewPosition, 1.0);

    vec3 shadow = getSoftShadow(shadowtex0, shadowtex1, shadowcolor0, noisetex,
                                shadowClipPosition, uv, vec2(viewWidth, viewHeight));

    s.N = normalize(normal.xyz * 2.0 - 1.0);
    s.V = mat3(gbufferModelViewInverse) * normalize(-viewPosition);
    s.viewDistance = length(viewPosition);

    // normal.a holds N.L against the sun as computed in the vertex stage; the
    // shadow map only removes light, so it can lower but not raise that value.
    s.NdotL = max(normal.a, 0.0);
    s.shadow = clamp(shadow, 0.0, 1.0);

    // Lightmap .g is skylight, .b is ambient occlusion, .r is block light.
    s.skyVisibility = lightmap.g * lightmap.b;
    s.blockLight = lightmap.r;

    return s;
}

// Direct sun plus ambient, in colour units.
vec3 shadeSurface(const SurfaceInputs s)
{
    vec3 L = frameBlock.sunDirection.xyz;

    // Apply projected area once to both lobes, preserving coloured transmission.
    vec3 direct = s.sunIrradiance * s.shadow * s.NdotL;
    vec3 specular = specularBRDF(s.N, s.V, L, SURFACE_ROUGHNESS, SURFACE_F0, SURFACE_F90)
                  * direct;

    // ── Fake GI (medium quality tier) ───────────────────────
    // A real GI solution would add light bounced off nearby surfaces. This stands
    // in for it using the cheapest available signal: how much sky and sun the
    // surface is missing. Higher quality tiers replace this with a physical
    // solution, so the whole approximation is confined to this block.
    float missingLight = (1.0 - s.skyVisibility) * (1.0 - s.NdotL) * dot(s.shadow, vec3(1.0 / 3.0));
    /// 这些中文注释仅作开发的临时注释，最终不需要
    float fakeGI = 1.0 + FAKE_GI_GAIN * missingLight; /// 假gi只在较低预设下使用，高预设不用，所以需要宏包住

    // The bounce light carries the colour of its surroundings, which reads as a
    // small saturation lift where the fake GI term is strongest.
    float fakeGISaturation = max(1.0 + FAKE_GI_SATURATION * (fakeGI - 1.0), EPS);
    vec3 surfaceAlbedo = adjustSaturationFast(s.albedo, fakeGISaturation);

    vec3 skyIrradiance   = vec3(nitsToUnits(SKY_ILLUMINANCE_LUX)) * s.skyVisibility * vec3(0.4, 0.6, 1.0); /// 临时的值，后面使用球谐光或者ibl代替
    vec3 blockIrradiance = vec3(nitsToUnits(BLOCK_LIGHT_ILLUMINANCE_LUX)) * s.blockLight; /// 方块光照也是临时的

    /// 这个shaderpack的很多地方都是临时的，不是最终的，同时也有很多magicnumber，继续编写时需要注意这个，一旦发现疑似临时的东西先不要动或者继续写，先报告

    // Lambertian diffuse: L = albedo/pi * E * cos(theta).
    vec3 diffuse = s.albedo * INV_PI * direct * fakeGI;
    vec3 ambient = surfaceAlbedo * INV_PI * (skyIrradiance + blockIrradiance);

    return diffuse + specular + ambient;
}
