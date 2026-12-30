// SHADER_FRAG
#ifdef SHADER_FRAG
#include "/lib/prelude.glsl"
#include "/lib/universal/buffers.glsl"

#include "/lib/post/scene.glsl"
#ifdef TAA_ENABLED
#include "/lib/post/sharpen.glsl"
#endif
#include "/lib/post/tonemap.glsl"
#include "/lib/post/bloom.glsl"
#include "/lib/post/lens.glsl"
#if TRANSPARENCY_VIEW > 0
#include "/lib/debug/depth_panels.glsl"
#endif
#ifdef TAA_ENABLED
#ifdef TAA_MOTION_VIEW
#include "/lib/debug/taa_motion.glsl"
#endif
#endif
uniform sampler2D {{RT_HALF}};
#include "/lib/utility/noise.glsl"
uniform sampler2D noisetex;
uniform sampler2D {{RT_GHOSTS}};

#ifdef DEBUG_VIEW
uniform sampler2D {{RT_ALBEDO}};
uniform sampler2D {{RT_NORMAL}};
uniform sampler2D {{RT_LIGHTMAP}};
#endif

in vec2 texcoord;
layout(location = 0) out vec4 color;

void main()
{
    #if TRANSPARENCY_VIEW > 0
    color = vec4(transparencyPanels(texcoord),1.0);
    return;
    #endif
    ivec2 pixelCoordinate = ivec2(gl_FragCoord.xy);

    #if defined(TAA_ENABLED) && defined(TAA_MOTION_VIEW)
    color = vec4(taaMotionView(pixelCoordinate),1.0);
    return;
    #endif

    vec3 scene = sceneTexel(pixelCoordinate);
    #ifdef TAA_ENABLED
    if (TAA_CAS > 0.0) scene = sharpenScene(pixelCoordinate, scene);
    #endif
    vec3 exposed = scene * exposureBlock.exposure;
    vec4 bloom = texture({{RT_HALF}}, texcoord);
    vec3 hdr = combineBloom(exposed, bloom);
    if (SUN_FLARE_GAIN > 0.0)
    {
        vec2 size = vec2(sceneSize());
        vec3 ghosts = textureLod({{RT_GHOSTS}},texcoord,0.0).rgb;
        hdr += (solarHalo(texcoord,size.x/size.y)+ghosts)*exposureBlock.exposure;
    }
    color.rgb = encodeSDR(hdr * lensTransmission(texcoord));

    // Dither once at the 8-bit SDR output boundary, after SDR encoding.
    float noise = noiseTexel(noisetex,pixelCoordinate);
    color.rgb = clamp(color.rgb + (noise - 0.5)/255.0, 0.0, 1.0);

    #ifdef DEBUG_VIEW
    vec2 viewCoordinate = fract(texcoord * 2.0);

    if (texcoord.x < 0.5 && texcoord.y >= 0.5)
    {
        color.rgb = encodeSDR(exposed);
    }
    else if (texcoord.x >= 0.5 && texcoord.y >= 0.5)
    {
        color.rgb = texture({{RT_ALBEDO}}, viewCoordinate).rgb;
    }
    else if (texcoord.x < 0.5 && texcoord.y < 0.5)
    {
        color.rgb = texture({{RT_NORMAL}}, viewCoordinate).rgb;
    }
    else
    {
        color.rgb = texture({{RT_LIGHTMAP}}, viewCoordinate).rgb;
    }

    // Dot in each quadrant centre so the split is easy to read.
    const float DOT_SIZE = 0.001;
    vec2 localCoordinate = fract(texcoord * 2.0) - 0.5;
    float dotMask = 1.0 - smoothstep(DOT_SIZE, DOT_SIZE + 0.001, length(localCoordinate));
    color.rgb = mix(color.rgb, vec3(1.0), dotMask);
    #endif

    color.a = 1.0;
}
#endif

// SHADER_VERT
#ifdef SHADER_VERT
out vec2 texcoord;

void main()
{
    gl_Position = gl_ProjectionMatrix * (gl_ModelViewMatrix * gl_Vertex);
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}
#endif
