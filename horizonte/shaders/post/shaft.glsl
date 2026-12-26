#[compute]
#version 450
// Light shafts at quarter size: from every pixel towards the sun, how much of the way is open sky.
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0) uniform sampler2D src;
layout(rgba8, set = 0, binding = 1) uniform restrict writeonly image2D dst;
layout(push_constant, std430) uniform P { vec2 size; vec2 sun; float first; float reach; float aspect; float pad; } p;
void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy); if (id.x >= int(p.size.x) || id.y >= int(p.size.y)) return;
	vec2 uv = (vec2(id) + 0.5) / p.size, d = p.sun - uv; float len = length(d * vec2(p.aspect, 1.0)); d *= min(1.0, p.reach / max(len, 1e-4)); const int N = 14;
	float j = fract(52.9829189 * fract(dot(vec2(id), vec2(0.06711056, 0.00583715)))), s = 0.0, w = 0.0;
	for (int i = 0; i < N; i++) {
		float k = (float(i) + j) / float(N); vec2 q = uv + d * (p.first > 0.5 ? k : k * 0.09); if (q.x < 0.0 || q.y < 0.0 || q.x > 1.0 || q.y > 1.0) { s += p.first > 0.5 ? 0.35 : 0.0; w += p.first > 0.5 ? 1.0 : 0.0; continue; }
		float t = textureLod(src, q, 0.0).r; s += p.first > 0.5 ? (t <= 0.0 ? 1.0 : 0.0) : t; w += 1.0;
	}
	imageStore(dst, id, vec4(s / max(w, 1.0)));
}
