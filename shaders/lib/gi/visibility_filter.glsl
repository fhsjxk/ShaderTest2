#ifndef GI_VISIBILITY_FILTER
#define GI_VISIBILITY_FILTER
#include "/lib/gi/visibility.glsl"

// One four-lane group for a block face, two for a non-axial receiver.
// All distances share the receiver cell's origin, even for adjacent cells.
struct GIVisibility
{
    uvec4 first;
    uvec4 second;
    vec4 firstWeight;
    vec4 secondWeight;
    vec3 local;
};

vec3 giInterpolationWeight(vec3 t)
{
    return t * t * t * (t * (6.0 * t - 15.0) + 10.0);
}

uint giNeighbour(ivec3 cell, ivec3 offset, vec3 local, vec3 normal)
{
    ivec3 neighbour = cell + offset;
    if (!insideGIGrid(neighbour)) return GI_SOLID;
    if (dot(vec3(offset) + 0.5 - local, normal) < -0.001) return GI_SOLID;
    uint bits = giGrid.distances[giCellIndex(neighbour)];
    if (bits == GI_SOLID || all(equal(offset, ivec3(0)))) return bits;

    // Translate both blocker faces into the same coordinate system.
    // An open direction must stay open, even when moving toward it.
    uvec3 pair = uvec3(bits) >> uvec3(0, 10, 20);
    uvec3 front = pair & GI_OPEN;
    uvec3 back = (pair >> 5) & GI_OPEN;
    front = mix(uvec3(ivec3(front) + offset), front, equal(front, uvec3(GI_OPEN)));
    back = mix(uvec3(ivec3(back) - offset), back, equal(back, uvec3(GI_OPEN)));
    pair = front | (back << 5);
    return pair.x | (pair.y << 10) | (pair.z << 20);
}

// Each bit labels a corner of the local 2x2x2 footprint. Only cross
// shared faces of valid air cells, never jump across a blocked diagonal.
uint giConnectedCorners(uint valid)
{
    if (valid == 0u) return 0u;
    uint reached = 1u << findLSB(valid);
    for (int i = 0; i < 3; ++i)
    {
        uint x = ((reached & 0x55u) << 1) | ((reached & 0xaau) >> 1);
        uint y = ((reached & 0x33u) << 2) | ((reached & 0xccu) >> 2);
        uint z = ((reached & 0x0fu) << 4) | ((reached & 0xf0u) >> 4);
        reached |= valid & (x | y | z);
    }
    return reached;
}

GIVisibility loadGIVisibility(vec3 cameraRelativePoint, vec3 normal)
{
    GIVisibility result = GIVisibility(uvec4(0), uvec4(0), vec4(0), vec4(0), vec3(0));
    vec3 point = cameraRelativePoint + cameraPositionFract;
    vec3 origin = floor(point + 0.04 * normal);
    ivec3 cell = ivec3(origin) + GI_GRID_SIZE / 2;
    if (!insideGIGrid(cell)) return result;
    result.local = point - origin;

    vec3 n = abs(normal);
    int axis = n.x > n.y ? 0 : 1;
    if (n.z > n[axis]) axis = 2;
    bool planar = n[axis] >= 0.99999;
    int a = (axis + 1) % 3;
    int b = (axis + 2) % 3;
    vec3 delta = result.local - 0.5;
    ivec3 stepA = ivec3(0), stepB = ivec3(0), stepC = ivec3(0);
    stepA[a] = delta[a] < 0.0 ? -1 : 1;
    stepB[b] = delta[b] < 0.0 ? -1 : 1;
    stepC[axis] = delta[axis] < 0.0 ? -1 : 1;
    vec3 t = giInterpolationWeight(abs(vec3(delta[a], delta[b], delta[axis])));
    if (planar) t.z = 0.0;
    vec4 w = vec4(1.0 - t.x, t.x, 1.0 - t.x, t.x)
           * vec4(1.0 - t.y, 1.0 - t.y, t.y, t.y);

    uint valid = 0u;
    for (int i = 0; i < 4; ++i)
    {
        ivec3 offset = stepA * (i & 1) + stepB * (i >> 1);
        result.first[i] = giNeighbour(cell, offset, result.local, normal);
        if (result.first[i] != GI_SOLID) valid |= 1u << i;
        if (!planar)
        {
            result.second[i] = giNeighbour(cell, offset + stepC, result.local, normal);
            if (result.second[i] != GI_SOLID) valid |= 16u << i;
        }
    }
    uint connected = valid == (planar ? 15u : 255u) ? valid : giConnectedCorners(valid);
    uvec4 lanes = uvec4(1, 2, 4, 8);
    vec4 first = w * (1.0 - t.z) * vec4(notEqual(lanes & connected, uvec4(0)));
    vec4 second = w * t.z * vec4(notEqual((lanes << 4) & connected, uvec4(0)));
    float total = dot(first + second, vec4(1));
    if (total <= EPS) return result;
    result.firstWeight = first / total;
    result.secondWeight = second / total;
    return result;
}

// Compare each distance before weighting. Interpolating an open sentinel
// with a nearby wall would turn partial occlusion into a distant blocker.
vec4 giCornerOcclusion(uvec4 bits, uvec3 shift, vec3 endpoint, vec3 angular)
{
    vec4 x = vec4((bits >> shift.x) & GI_OPEN);
    vec4 y = vec4((bits >> shift.y) & GI_OPEN);
    vec4 z = vec4((bits >> shift.z) & GI_OPEN);
    return angular.x * smoothstep(0.125, 0.625, endpoint.x - x)
         + angular.y * smoothstep(0.125, 0.625, endpoint.y - y)
         + angular.z * smoothstep(0.125, 0.625, endpoint.z - z);
}

float giVisibility(GIVisibility field, vec3 direction, float distanceM)
{
    bvec3 negative = lessThan(direction, vec3(0));
    uvec3 shift = uvec3(0, 10, 20) + uvec3(negative) * 5u;
    vec3 endpoint = abs(direction) * distanceM + mix(field.local, 1.0 - field.local, negative);
    // GI_OPEN is a sentinel, not an occluder at 31 m.
    endpoint = min(endpoint, vec3(float(GI_OPEN)));
    vec3 angular = direction * direction;
    float blocked = dot(field.firstWeight, giCornerOcclusion(field.first, shift, endpoint, angular));
    if (any(greaterThan(field.secondWeight, vec4(0))))
        blocked += dot(field.secondWeight, giCornerOcclusion(field.second, shift, endpoint, angular));
    return saturate(1.0 - blocked);
}
#endif
