#[compute]
#version 450
// 16-bit heights in, packed RG8 normals out (two texels per word).
layout(local_size_x = 32, local_size_y = 8, local_size_z = 1) in;
layout(std430, set = 0, binding = 0) restrict readonly buffer H { uint h[]; };
layout(std430, set = 0, binding = 1) restrict writeonly buffer O { uint o[]; };
layout(push_constant, std430) uniform P { int n; float scale; float cell; float pad; } p;
float g(int x, int y) { x = clamp(x, 0, p.n - 1); y = clamp(y, 0, p.n - 1); int i = y * p.n + x; uint w = h[i >> 1]; return float((i & 1) == 0 ? (w & 0xffffu) : (w >> 16)) * p.scale; }
uint nm(int x, int y) {
	vec3 v = normalize(vec3(g(x - 1, y) - g(x + 1, y), 2.0 * p.cell, g(x, y - 1) - g(x, y + 1)));
	uvec2 u = uvec2(clamp(v.xz * 0.5 + 0.5, 0.0, 1.0) * 255.0 + 0.5); return u.x | (u.y << 8);
}
void main() { int x = int(gl_GlobalInvocationID.x) * 2, y = int(gl_GlobalInvocationID.y); if (x >= p.n || y >= p.n) return; o[(y * p.n + x) >> 1] = nm(x, y) | (nm(x + 1, y) << 16); }
