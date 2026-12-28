#include "/lib/prelude.glsl"
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
#ifdef COMPUTE_STARS
#include "/lib/stars/bins.glsl"
const ivec3 workGroups = ivec3(64, 64, 1);
uniform sampler2D starDirectionTex;
uniform sampler2D starColorTex;
uniform mat4 gbufferModelView;
uniform mat4 gbufferProjection;
uniform vec3 sunDirection;
uniform float viewWidth;
uniform float viewHeight;

void main() {
    ivec2 uv = ivec2(gl_GlobalInvocationID.xy);
    vec4 color = texelFetch(starColorTex, uv, 0);
    if (color.a <= 0.0) return;

    vec3 dir = texelFetch(starDirectionTex, uv, 0).xyz;
    float angle = atan(-sunDirection.y, sunDirection.x) + radians(sunPathRotation);
    float c = cos(angle), s = sin(angle);
    dir.xy = mat2(c, -s, s, c) * dir.xy;
    vec4 clip = gbufferProjection * vec4(mat3(gbufferModelView) * dir, 0.0);
    if (clip.w <= 0.0) return;

    vec2 screen = vec2(viewWidth, viewHeight);
    vec2 center = (clip.xy / clip.w * 0.5 + 0.5) * screen;
    // Match the GS angular radius. Spread subpixel discs over a 1 px kernel.
    float px = 0.00075 * color.a * viewHeight * abs(gbufferProjection[1][1]) / clip.w;
    float radius = clamp(px, 1.0, 7.99);
    if (any(lessThan(center + radius, vec2(0))) || any(greaterThanEqual(center - radius, screen))) return;

    uint id = uint(uv.y * 512 + uv.x);
    float scale = min(px, radius) / radius;
    uint kernel = packHalf2x16(vec2(radius, scale * scale));
    bins.records[id] = uvec4(floatBitsToUint(center), kernel, packUnorm4x8(color));
    int tileSize = starTileSize(screen);
    ivec2 first = ivec2(max(center - radius, vec2(0))) / tileSize;
    ivec2 last = ivec2(min(center + radius, screen - 1.0)) / tileSize;
    for (int y = first.y; y <= last.y; ++y)
    for (int x = first.x; x <= last.x; ++x) {
        uint link = id * 4u + uint((y-first.y)*2 + x-first.x);
        bins.links[link] = atomicExchange(bins.heads[starTileIndex(ivec2(x,y))], link);
    }
}
#else
const ivec3 workGroups = ivec3(1, 1, 1);
void main() {}
#endif
