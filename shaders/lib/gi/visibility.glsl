#ifndef GI_VISIBILITY
#define GI_VISIBILITY
#include "/lib/prelude.glsl"

#ifdef RSM_GI
// Both grids follow floor(cameraPosition). One cell is one world metre.
const ivec3 GI_OCCUPANCY_SIZE = ivec3(128, 64, 128);
const ivec3 GI_GRID_SIZE = ivec3(64, 32, 64);
const int GI_AXIS_WORDS = 32768;
const uint GI_OPEN = 31u;
const uint GI_SOLID = 1u << 30;

// Three bit strings per block allow constant-cost searches on all axes.
// std430: 3 * 32768 * 4 B at offset 0, then 131072 * 4 B at offset 393216.
layout(std430, binding = 4) buffer GIVisibilityBlock
{
    uint occupied[98304];
    uint distances[131072];
} giGrid;

uniform vec3 cameraPositionFract;

bool insideGIGrid(ivec3 cell)
{
    return all(greaterThanEqual(cell, ivec3(0))) && all(lessThan(cell, GI_GRID_SIZE));
}

int giCellIndex(ivec3 cell)
{
    return (cell.z * GI_GRID_SIZE.y + cell.y) * GI_GRID_SIZE.x + cell.x;
}

// Coordinates here are local to the full occupancy grid. X and Z lines
// span four words, Y spans two.
ivec3 giLineOffsets(ivec3 cell)
{
    return ivec3((cell.z * 64 + cell.y) * 4,
                 GI_AXIS_WORDS + (cell.z * 128 + cell.x) * 2,
                 2 * GI_AXIS_WORDS + (cell.y * 128 + cell.x) * 4);
}

// Relative cells are world block coordinates minus floor(cameraPosition).
bool insideGIOccupancy(ivec3 relativeCell)
{
    ivec3 cell = relativeCell + GI_OCCUPANCY_SIZE / 2;
    return all(greaterThanEqual(cell, ivec3(0))) && all(lessThan(cell, GI_OCCUPANCY_SIZE));
}

bool giOccupied(ivec3 relativeCell)
{
    if (!insideGIOccupancy(relativeCell)) return false;
    ivec3 cell = relativeCell + GI_OCCUPANCY_SIZE / 2;
    int index = giLineOffsets(cell).y + (cell.y >> 5);
    return (giGrid.occupied[index] & (1u << (cell.y & 31))) != 0u;
}

void recordGIBlock(vec3 cameraRelativeCenter)
{
    ivec3 relativeCell = ivec3(floor(cameraRelativeCenter + cameraPositionFract));
    if (!insideGIOccupancy(relativeCell)) return;
    ivec3 cell = relativeCell + GI_OCCUPANCY_SIZE / 2;
    ivec3 offsets = giLineOffsets(cell) + (cell >> 5);
    atomicOr(giGrid.occupied[offsets.x], 1u << (cell.x & 31));
    atomicOr(giGrid.occupied[offsets.y], 1u << (cell.y & 31));
    atomicOr(giGrid.occupied[offsets.z], 1u << (cell.z & 31));
}

// Exclude the current cell. The low five bits hold +axis distance, the
// next five hold -axis distance. An empty half-line saturates to GI_OPEN.
uint giAxisDistances(uvec2 words, int coord)
{
    int bit = coord & 31;
    uint here = 1u << bit;
    uint word = words[coord >> 5];
    uint lower = word & (here - 1u);
    uint upper = word & ~(here | (here - 1u));
    int back = lower != 0u ? bit - findMSB(lower) : int(GI_OPEN);
    int front = upper != 0u ? findLSB(upper) - bit : int(GI_OPEN);
    if (coord >= 32 && lower == 0u)
    {
        int hit = findMSB(words.x);
        if (hit >= 0) back = coord - hit;
    }
    if (coord < 32 && upper == 0u)
    {
        int hit = findLSB(words.y);
        if (hit >= 0) front = 32 + hit - coord;
    }
    return min(uint(front), GI_OPEN) | (min(uint(back), GI_OPEN) << 5);
}

uint buildGIDistances(ivec3 cell)
{
    // Crop to the original near volume. The middle 32 Y cells straddle
    // two words, while X and Z each occupy the middle two complete words.
    ivec3 offsets = giLineOffsets(cell + (GI_OCCUPANCY_SIZE - GI_GRID_SIZE) / 2);
    uint y = (giGrid.occupied[offsets.y] >> 16) | (giGrid.occupied[offsets.y + 1] << 16);
    // Bit 30 is free above the six 5-bit distances. No extra occupancy
    // fetch is needed when gathering the receiver's neighbours.
    if ((y & (1u << cell.y)) != 0u) return GI_SOLID;
    uvec2 x = uvec2(giGrid.occupied[offsets.x + 1], giGrid.occupied[offsets.x + 2]);
    uvec2 z = uvec2(giGrid.occupied[offsets.z + 1], giGrid.occupied[offsets.z + 2]);
    return giAxisDistances(x, cell.x)
         | (giAxisDistances(uvec2(y, 0u), cell.y) << 10)
         | (giAxisDistances(z, cell.z) << 20);
}

#endif
#endif
