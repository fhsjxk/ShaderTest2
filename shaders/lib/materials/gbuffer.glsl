#ifndef MATERIALS_GBUFFER
#define MATERIALS_GBUFFER

// RT_NORMAL is RGBA8. Reserve code 128 for exact zero on flat faces so a
// still pool does not tilt the reflection. IDs must be read without filtering.
vec4 encodeSurfaceNormal(vec3 normal, int id)
{
    return vec4(normal * 127.0 + 128.0, float(id)) / 255.0;
}

vec3 decodeSurfaceNormal(vec4 value)
{
    vec3 n = value.xyz * 255.0 - 128.0;
    return dot(n,n) > 0.5 ? normalize(n) : vec3(0, 1, 0);
}

int decodeMaterialId(vec4 value)
{
    int id = int(round(value.a * 255.0));
    #ifdef VERTEX_ENV_HEIGHT
    // High bit selects the camera environment. 255 remains non-terrain.
    if (id != 255) id &= 127;
    #endif
    return id;
}
#endif
