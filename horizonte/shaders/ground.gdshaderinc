// The arrays of ground materials hold colour + height and the slope in two channels; cavity shade and roughness follow from the height.
const float G_ROUGH[9] = float[](0.88, 0.92, 0.80, 0.86, 0.62, 0.86, 0.90, 0.84, 0.86);
vec2 cavity(float h, int i) { return vec2(clamp(1.0 - max(0.47 - h, 0.0) * 1.9, 0.35, 1.0), clamp(G_ROUGH[i] + (h - 0.5) * 0.12, 0.0, 1.0)); }
