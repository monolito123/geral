// The arrays of ground materials hold colour + height and the slope in two channels; cavity shade and roughness follow from the height.
// 0 grass, 1 forest floor, 2 cliff, 3 scree, 4 snow, 5 sand, 6 red soil, 7 red rock, 8 crag, 9 gravel; from the air: 10 meadow, 11 crag, 13 desert, 14 dune, 15 snow; cliffs 48 m wide: 12 grey, 16 red
const int LAYERS = 17;
const float G_ROUGH[LAYERS] = float[](0.90, 0.93, 0.82, 0.86, 0.62, 0.88, 0.90, 0.84, 0.86, 0.92, 0.92, 0.88, 0.84, 0.90, 0.88, 0.62, 0.86);
vec2 cavity(float h, int i) { return vec2(clamp(1.0 - max(0.47 - h, 0.0) * 1.9, 0.35, 1.0), clamp(G_ROUGH[i] + (h - 0.5) * 0.12, 0.0, 1.0)); }
