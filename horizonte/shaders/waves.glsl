#[compute]
#version 450
// Sums a set of tileable, time-looping waves into a volume (x, z, time) with all its mip levels.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 4) in;
struct Wave { vec4 a; vec4 b; };                 // a: kx, kz, omega, phase   b: amplitude, k, unused, unused
layout(std430, set = 0, binding = 0) restrict readonly buffer W { Wave w[]; };
layout(std430, set = 0, binding = 1) restrict writeonly buffer D { uint disp[]; };      // RGBA16F: Dx, height, Dz, fold
layout(std430, set = 0, binding = 2) restrict writeonly buffer S { uint slope[]; };     // RG8 pairs
layout(push_constant, std430) uniform P { int n; int frames; int count; int ofs; float len; float period; float chop; float srange; } p;
void main() {
	ivec3 c = ivec3(gl_GlobalInvocationID); if (c.x >= p.n || c.y >= p.n || c.z >= p.frames) return;
	vec2 x = (vec2(c.xy) + 0.5) / float(p.n) * p.len; float t = (float(c.z) + 0.5) / float(p.frames) * p.period;
	float cut = 3.14159265 * float(p.n) / p.len, wcut = 3.14159265 * float(p.frames) / p.period;
	vec3 d = vec3(0.0); vec2 s = vec2(0.0); vec3 J = vec3(0.0);
	for (int i = 0; i < p.count; i++) {
		Wave v = w[i]; if (v.b.y > cut * 1.02 || v.a.z > wcut) continue;
		float f = dot(v.a.xy, x) - v.a.z * t + v.a.w, si = sin(f), co = cos(f), A = v.b.x * (1.0 - smoothstep(cut * 0.6, cut, v.b.y)); vec2 u = v.a.xy / v.b.y;
		d += vec3(-u.x * si * p.chop, co, -u.y * si * p.chop) * A; s += -v.a.xy * si * A;
		J += vec3(u.x * u.x, u.y * u.y, u.x * u.y) * (-v.b.y * co * A * p.chop);
	}
	float fold = (1.0 + J.x) * (1.0 + J.y) - J.z * J.z;
	int i = p.ofs + (c.z * p.n + c.y) * p.n + c.x;
	disp[i * 2] = packHalf2x16(d.xy); disp[i * 2 + 1] = packHalf2x16(vec2(d.z, fold));
	uvec2 q = uvec2(clamp(s / p.srange * 0.5 + 0.5, 0.0, 1.0) * 255.0 + 0.5);
	slope[i] = q.x | (q.y << 8);
}
