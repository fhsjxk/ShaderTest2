// One head per tile, one projected record and four independent links per star.
// The disc diameter never exceeds a tile. No shared append counter or truncation.
const uint STAR_END = 0xffffffffu;
const int STAR_GRID = 512;
layout(std430, binding = 2) buffer StarBins {
    uint heads[262144];
    uvec4 records[262144]; // pixel center, half radius + flux scale, packed color
    uint links[1048576];
} bins;

int starTileSize(vec2 screen) {
    return max(16, int(ceil(max(screen.x, screen.y) / float(STAR_GRID))));
}

int starTileIndex(ivec2 tile) {
    return tile.y * STAR_GRID + tile.x;
}
