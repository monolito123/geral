#[compute]
#version 450
// Builds the two ground arrays from a photo and its height map: colour+height and normal+cavity.
layout(local_size_x = 16, local_size_y = 16, local_size_z = 1) in;
layout(std430, set = 0, binding = 0) restrict readonly buffer A { uint alb[]; };
layout(std430, set = 0, binding = 1) restrict readonly buffer H { uint hgt[]; };
layout(std430, set = 0, binding = 2) restrict writeonly buffer O { uint oa[]; };
layout(std430, set = 0, binding = 3) restrict writeonly buffer Q { uint on[]; };
layout(push_constant, std430) uniform P { int n; float bump; float rough; float pad; } p;
float g(int x, int y) { x = (x + p.n) & (p.n - 1); y = (y + p.n) & (p.n - 1); int i = y * p.n + x; return float((hgt[i >> 2] >> ((i & 3) * 8)) & 255u) / 255.0; }
float s(int x, int y) { return (g(x, y) * 4.0 + (g(x - 1, y) + g(x + 1, y) + g(x, y - 1) + g(x, y + 1)) * 2.0 + g(x - 1, y - 1) + g(x + 1, y - 1) + g(x - 1, y + 1) + g(x + 1, y + 1)) / 16.0; }
float b8(int i) { return float((hgt[i >> 2] >> ((i & 3) * 8)) & 255u) / 255.0; }
void main() {
	ivec2 c = ivec2(gl_GlobalInvocationID.xy); if (c.x >= p.n || c.y >= p.n) return; int i = c.y * p.n + c.x;
	float h = g(c.x, c.y);
	vec2 d = vec2(s(c.x - 1, c.y) - s(c.x + 1, c.y), s(c.x, c.y - 1) - s(c.x, c.y + 1)) * p.bump * float(p.n) * 0.5;
	vec3 v = normalize(vec3(d, 1.0));
	if (p.pad > 0.5) v.xy = vec2(b8(p.n * p.n + i), b8(2 * p.n * p.n + i)) * 2.0 - 1.0;      // slopes given as two more pictures
	float lo = 0.0; for (int k = 0; k < 8; k++) { float a = float(k) * 0.7853982; lo += s(c.x + int(round(cos(a) * 9.0)), c.y + int(round(sin(a) * 9.0))); } lo /= 8.0;
	float ao = clamp(1.0 - max(lo - h, 0.0) * 2.6, 0.25, 1.0);
	uvec4 u = uvec4(clamp(vec4(v.xy * 0.5 + 0.5, ao, p.rough + (h - 0.5) * 0.12), 0.0, 1.0) * 255.0 + 0.5);
	oa[i] = (alb[i] & 0x00ffffffu) | (uint(h * 255.0 + 0.5) << 24);
	on[i] = u.x | (u.y << 8) | (u.z << 16) | (u.w << 24);
}
