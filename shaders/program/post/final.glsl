// SHADER_FRAG
#ifdef SHADER_FRAG
#include "/lib/prelude.glsl"
#include "/lib/universal/buffers.glsl"

#include "/lib/post/scene.glsl"
#include "/lib/post/tonemap.glsl"
#include "/lib/post/bloom.glsl"
#include "/lib/post/lens.glsl"
#if TRANSPARENCY_VIEW > 0
#include "/lib/debug/depth_panels.glsl"
#endif
uniform sampler2D {{RT_BLOOM1}};
uniform sampler2D noisetex;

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

    vec3 exposed = sceneTexel(pixelCoordinate) * exposureBlock.exposure;
    vec4 bloom = texture({{RT_BLOOM1}}, texcoord);
    vec3 hdr = combineBloom(exposed, bloom);
    if (SUN_FLARE_GAIN > 0.0) {
        vec2 size = vec2(sceneSize());
        hdr += solarFlare(texcoord, size.x / size.y) * exposureBlock.exposure;
    }
    color.rgb = encodeSDR(hdr * lensTransmission(texcoord));

    // Dither once at the 8-bit SDR output boundary, after exposure and gamma.
    float noise = texelFetch(noisetex, pixelCoordinate % textureSize(noisetex,0), 0).r;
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
    gl_Position = ftransform();
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
}
#endif
