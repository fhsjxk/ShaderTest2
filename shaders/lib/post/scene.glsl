#ifndef POST_SCENE
#define POST_SCENE
#include "/lib/prelude.glsl"

// composite1 writes the resolved scene, including volume transport.
uniform sampler2D {{RT_HDR}};

ivec2 sceneSize()
{
    return textureSize({{RT_HDR}}, 0);
}
vec3 sceneTexel(ivec2 pixel)
{
    return texelFetch({{RT_HDR}}, pixel, 0).rgb;
}
vec3 sampleScene(vec2 uv)
{
    vec2 border = 0.5 / vec2(sceneSize());
    return textureLod({{RT_HDR}}, clamp(uv, border, 1.0 - border), 0.0).rgb;
}
#endif
