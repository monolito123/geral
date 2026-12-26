#[compute]
#version 450
// Horizon based ambient occlusion at half size: how much of the hemisphere above a pixel is hidden by its surroundings.
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0) uniform sampler2D depth;
layout(rgba8, set = 0, binding = 1) uniform restrict writeonly image2D dst;
layout(push_constant, std430) uniform P { vec2 size; vec2 tanv; float n; float f; float px; float taps; } p;      // px: pixels per metre at a distance of one metre
const float PI = 3.14159265;
float lin(float d) { return p.f * p.n / (p.n + d * (p.f - p.n)); }
vec3 pos(vec2 uv) { float z = lin(textureLod(depth, uv, 0.0).r); return vec3((uv.x * 2.0 - 1.0) * p.tanv.x * z, (1.0 - uv.y * 2.0) * p.tanv.y * z, -z); }
void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy); if (id.x >= int(p.size.x) || id.y >= int(p.size.y)) return;
	vec2 e = 1.0 / p.size, uv = (vec2(id) + 0.5) * e; float raw = textureLod(depth, uv, 0.0).r;
	if (raw <= 0.0) { imageStore(dst, id, vec4(1.0)); return; }
	vec3 c = pos(uv), l = c - pos(uv - vec2(e.x, 0.0)), r = pos(uv + vec2(e.x, 0.0)) - c, t = c - pos(uv - vec2(0.0, e.y)), b = pos(uv + vec2(0.0, e.y)) - c;
	vec3 dx = abs(l.z) < abs(r.z) ? l : r, dy = abs(t.z) < abs(b.z) ? t : b, V = normalize(-c), n = cross(dy, dx); n = dot(n, n) > 1e-16 ? normalize(n) : V; if (dot(n, V) < 0.0) n = -n;
	float z = -c.z, R = max(1.7, z * 0.075), rp = clamp(R * p.px / z, 3.0, 60.0), vis = 0.0; R = rp * z / p.px;
	int q = (id.x & 3) | ((id.y & 3) << 2); const float B[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	float rot = (B[q] + 0.5) / 16.0, jit = fract(rot * 5.0 + 0.31 * float((id.x + id.y) & 1)); int N = int(p.taps);
	for (int s = 0; s < 2; s++) {
		float a = (float(s) + rot) * PI * 0.5; vec2 d = vec2(cos(a), sin(a)); vec3 D = vec3(d.x, -d.y, 0.0), o = D - V * dot(D, V), ax = normalize(cross(D, V)), pn = n - ax * dot(n, ax); float ln = max(length(pn), 1e-4), cn = clamp(dot(pn, V) / ln, -1.0, 1.0), g = sign(dot(o, pn)) * acos(cn);
		float h1 = cos(min(g + PI * 0.5, PI)), h2 = cos(min(PI * 0.5 - g, PI));
		for (int i = 0; i < N; i++) {
			float k = (float(i) + 0.25 + jit * 0.75) / float(N); vec2 w = d * (1.0 + k * k * rp) * e; vec3 a1 = pos(uv + w) - c, a2 = pos(uv - w) - c; float l1 = length(a1), l2 = length(a2);
			h1 = max(h1, mix(h1, dot(a1, V) / max(l1, 1e-4), clamp(1.4 - 1.4 * l1 / R, 0.0, 1.0))); h2 = max(h2, mix(h2, dot(a2, V) / max(l2, 1e-4), clamp(1.4 - 1.4 * l2 / R, 0.0, 1.0)));
		}
		float H1 = acos(clamp(h1, -1.0, 1.0)), H2 = -acos(clamp(h2, -1.0, 1.0)), sg = sin(g); H1 = g + min(H1 - g, PI * 0.5); H2 = g + max(H2 - g, -PI * 0.5);
		vis += ln * 0.25 * ((cn - cos(2.0 * H1 - g) + 2.0 * H1 * sg) + (cn - cos(2.0 * H2 - g) + 2.0 * H2 * sg));
	}
	float zz = clamp(log2(1.0 + z) / 16.0, 0.0, 0.9999) * 255.0; imageStore(dst, id, vec4(clamp(vis * 0.5, 0.0, 1.0), floor(zz) / 255.0, fract(zz), 0.0));
}
