#include "/lib/prelude.glsl"

// SHADER_FRAG
#ifdef SHADER_FRAG
#include "/lib/materials/vanilla.glsl"
#if TRANSPARENCY_VIEW > 0
#include "/lib/debug/transparency.glsl"
#else
#include "/lib/water/surface.glsl"
#include "/lib/lighting/sky_sh.glsl"
#include "/lib/utility/color.glsl"
#include "/lib/lighting/block_light.glsl"
uniform sampler2D gtexture;
#endif

flat in int interfaceId;
in vec3 cameraToSurface;
in vec3 worldNormal;
in vec3 tint;
in vec2 textureUV;
in vec2 lightmap;
#ifdef VERTEX_ENV_HEIGHT
in float heightScore;
#endif

/* RENDERTARGETS: {{RT_HDR_SLOT}},{{RT_LIGHTMAP_SLOT}} */
layout(location = 1) out vec4 outWaterPath;
layout(location = 0) out vec4 outColor;

/// 水实现完全是临时的，只是为了快速看到效果，需要完全重写
/// 水有两个渲染思路，前向渲染和延迟渲染，延迟渲染可以添加多个深度缓冲区已记录水的深度（可能会有多层水）
/// 使用波叠加还是法线扰动还是FFT？可以使用镶嵌着色器制作几何波浪？

void main()
{
    // C2 is free after deferred2. Alpha zero keeps its RGB under glass.
    outWaterPath = vec4(0);
    #if TRANSPARENCY_VIEW > 0
    outColor = interfaceColor(interfaceId,gl_FrontFacing,false);
    #else
    vec3 N = normalize(worldNormal);
    if (interfaceId != MAT_WATER)
    {
        // Glass and unclassified translucent terrain use thin alpha layers.
        vec4 texel = texture(gtexture,textureUV);
        if (texel.a <= 0.0) discard;
        vec3 E = lightmap.y*skyDiffuseIrradiance(N)
               + vec3(blockIrradiance(lightmap.x));
        outColor = vec4(guardHalf(srgbToLinear(texel.rgb*tint)*INV_PI*E),texel.a);
        return;
    }
    #ifdef VERTEX_ENV_HEIGHT
    int layer = heightScore > 0.0 ? 1 : 0;
    #else
    int layer = nearestEnvironment(cameraToSurface.y);
    #endif
    vec3 water = shadeWater(ivec2(gl_FragCoord.xy),cameraToSurface,N,tint,layer,lightmap.y,outWaterPath);
    // Already includes transmitted opaque light. Do not blend it a second time.
    outColor = vec4(guardHalf(water),1.0);
    #endif
}
#endif

// SHADER_VERT
#ifdef SHADER_VERT
uniform mat4 gbufferModelViewInverse;
in vec2 mc_Entity;
flat out int interfaceId;
out vec3 cameraToSurface;
out vec3 worldNormal;
out vec3 tint;
out vec2 textureUV;
out vec2 lightmap;
#ifdef VERTEX_ENV_HEIGHT
#include "/lib/atmosphere/skyview.glsl"
out float heightScore;
#endif

void main()
{
    gl_Position = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
    interfaceId = int(mc_Entity.x);
    tint = gl_Color.rgb;
    textureUV = (gl_TextureMatrix[0]*gl_MultiTexCoord0).xy;
    lightmap = pow(clamp(gl_MultiTexCoord1.xy/240.0,0.0,1.0),vec2(2.2));
    cameraToSurface = mat3(gbufferModelViewInverse)*(gl_ModelViewMatrix*gl_Vertex).xyz;
    #ifdef VERTEX_ENV_HEIGHT
    heightScore = environmentHeightScore(cameraToSurface.y);
    #endif
    worldNormal = mat3(gbufferModelViewInverse)*(gl_NormalMatrix*gl_Normal);
}
#endif
