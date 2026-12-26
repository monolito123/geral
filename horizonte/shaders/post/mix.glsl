#[vertex]
#version 450
layout(location = 0) out vec2 uv;
void main() { vec2 q = vec2(float((gl_VertexIndex << 1) & 2), float(gl_VertexIndex & 2)); uv = q; gl_Position = vec4(q * 2.0 - 1.0, 0.0, 1.0); }

#[fragment]
#version 450
// Puts the picture together: occlusion, light shafts, sharpening, vignette and grain. Colours are still linear and without exposure.
layout(location = 0) in vec2 uv;
layout(location = 0) out vec4 col;
layout(set = 0, binding = 0) uniform sampler2D src;
layout(set = 0, binding = 1) uniform sampler2D ao;
layout(set = 0, binding = 2) uniform sampler2D shaft;
layout(set = 0, binding = 3) uniform sampler2D depth;
layout(push_constant, std430) uniform P { vec2 size; vec2 sun; vec4 light; vec2 tanv; float n; float f; float amount; float sharp; float expo; float seed; float vig; float grain; float show; float copy; vec4 up; } p;      // up: the vertical in camera space, w: height of the camera above the water
float lum(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float hash(vec2 q) { vec3 a = fract(vec3(q.xyx) * 0.1031); a += dot(a, a.yzx + 33.33); return fract((a.x + a.y) * a.z); }
void main() {
	vec3 c = textureLod(src, uv, 0.0).rgb;
	if (p.copy == 1.0) { col = vec4(c, 1.0); return; }      // back into the picture
	bool blend = p.copy > 1.5;                              // light version: no copy of the picture, the result is blended over it (rgb + picture * alpha)
	vec2 e = 1.0 / p.size; float d = textureLod(depth, uv, 0.0).r, z = p.f * p.n / (p.n + d * (p.f - p.n));
	if (!blend) {      // contrast adaptive sharpening on a tone-mapped scale, so that highlights do not ring
	vec3 a = textureLod(src, uv + vec2(0.0, -e.y), 0.0).rgb, b = textureLod(src, uv + vec2(-e.x, 0.0), 0.0).rgb, g = textureLod(src, uv + vec2(e.x, 0.0), 0.0).rgb, h = textureLod(src, uv + vec2(0.0, e.y), 0.0).rgb;
	float k = p.expo * 0.6;
	float lc = lum(c) * k, la = lum(a) * k, lb = lum(b) * k, lg = lum(g) * k, lh = lum(h) * k; lc = lc / (1.0 + lc); la = la / (1.0 + la); lb = lb / (1.0 + lb); lg = lg / (1.0 + lg); lh = lh / (1.0 + lh);
	float mn = min(lc, min(min(la, lb), min(lg, lh))), mx = max(lc, max(max(la, lb), max(lg, lh))), am = sqrt(clamp(min(mn, 1.0 - mx) / max(mx, 1e-4), 0.0, 1.0)) * p.sharp, ls = clamp((lc + (la + lb + lg + lh) * -am * 0.2) / (1.0 - am * 0.8), mn * 0.7, min(mx * 1.2, 0.98));
	c *= clamp((ls / max(1.0 - ls, 0.02)) / max(lc / max(1.0 - lc, 0.02), 1e-4), 0.5, 1.8);
	} else c = vec3(1.0);
	// occlusion from the four nearest samples at the same depth; sunlit surfaces keep more of their light
	float dry = dot(p.up.xyz, vec3((uv * 2.0 - 1.0) * vec2(p.tanv.x, -p.tanv.y), -1.0)) * z + p.up.w; dry = smoothstep(-0.9, -0.1, dry);      // nothing under water darkens its surface
	if (d > 0.0 && dry > 0.0) {
		vec2 hs = vec2(textureSize(ao, 0)), q = uv * hs - 0.5, fr = fract(q); ivec2 i = ivec2(floor(q)), m = ivec2(hs) - 1; float zz = log2(1.0 + z) / 16.0, s = 0.0, w = 0.0;
		for (int y = 0; y < 2; y++) for (int x = 0; x < 2; x++) { vec4 t = texelFetch(ao, clamp(i + ivec2(x, y), ivec2(0), m), 0); float v = (x == 0 ? 1.0 - fr.x : fr.x) * (y == 0 ? 1.0 - fr.y : fr.y) * (max(1.0 - abs(t.y + t.z / 255.0 - zz) * 260.0, 0.0) + 0.002); s += t.x * v; w += v; }
		float o = s / max(w, 1e-6), li = blend ? 0.4 : smoothstep(0.25, 1.6, lum(c) * p.expo), far = exp(-z / 9000.0); o = mix(1.0, max(o * mix(o, 1.0, smoothstep(25.0, 90.0, z)), 0.2), p.amount * dry * far * mix(1.0, 0.45, li)); if (p.show > 0.5) { col = vec4(vec3(o) / max(p.expo, 1e-3), 1.0); return; }
		c *= mix(vec3(1.0), vec3(o * (1.06 - 0.06 * o), o, o), 1.0);
	}
	vec3 add = vec3(0.0);
	if (p.light.a > 0.0) {
		vec3 v = normalize(vec3((uv * 2.0 - 1.0) * vec2(p.tanv.x, -p.tanv.y), -1.0)), l = normalize(vec3((p.sun * 2.0 - 1.0) * vec2(p.tanv.x, -p.tanv.y), -1.0)); float m = max(dot(v, l), 0.0), ph = 0.55 * pow(m, 6.0) + 0.45 * pow(m, 40.0), th = d <= 0.0 ? 0.25 : 0.25 - 0.25 * exp(-z / 90.0);
		add = p.light.rgb * p.light.a * ph * th * textureLod(shaft, uv, 0.0).r;
	}
	vec2 w = (uv - 0.5) * vec2(1.0, 0.8); float g2 = (1.0 - p.vig * smoothstep(0.10, 0.62, dot(w, w) * 1.6)) * (1.0 + (hash(gl_FragCoord.xy + p.seed) + hash(gl_FragCoord.yx + p.seed * 1.7 + 11.0) - 1.0) * p.grain); if (!blend) c += add; c *= g2;
	col = blend ? vec4(add * g2, c.g) : vec4(max(c, vec3(0.0)), 1.0);
}
