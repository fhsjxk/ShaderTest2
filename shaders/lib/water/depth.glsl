#ifndef WATER_DEPTH
#define WATER_DEPTH
// Orthographic view from above, in eye-relative world metres. A zero
// texel means no surface. The offset preserves ordering for atomicMax.
const float WATER_HEIGHT_OFFSET = 4096.0;

vec2 waterMapPosition(vec3 point)
{
    return vec2(point.x,-point.z) / shadowDistance;
}

#ifdef WRITE_WATER_DEPTH
layout(r32ui) uniform uimage2D img_water_depth;

void recordWaterSurface(vec3 point)
{
    vec2 uv = waterMapPosition(point)*0.5+0.5;
    if (any(lessThan(uv,vec2(0))) || any(greaterThanEqual(uv,vec2(1)))) return;
    ivec2 cell = ivec2(uv*vec2(imageSize(img_water_depth)));
    imageAtomicMax(img_water_depth,cell,floatBitsToUint(max(0.0,point.y+WATER_HEIGHT_OFFSET)));
}
#else
layout(r32ui) uniform readonly uimage2D img_water_depth;

float waterDepthAt(vec3 point, float fallbackY)
{
    vec2 uv = waterMapPosition(point)*0.5+0.5;
    if (all(greaterThanEqual(uv,vec2(0))) && all(lessThan(uv,vec2(1))))
    {
        ivec2 cell = ivec2(uv*vec2(imageSize(img_water_depth)));
        uint encoded = imageLoad(img_water_depth,cell).r;
        float height = uintBitsToFloat(encoded)-WATER_HEIGHT_OFFSET;
        if (encoded != 0u && height >= point.y) return height-point.y;
    }
    return max(fallbackY-point.y,0.0);
}
#endif
#endif
