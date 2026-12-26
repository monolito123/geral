shader_type spatial;
render_mode blend_mix, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;
// Rain and snowflakes in a box that wraps around the viewer, a second, wider box for the rain farther off, and drops bursting on the ground.
// One quad per drop: VERTEX.xy corner, VERTEX.z and UV2 three random numbers.
#include "atmos.gdshaderinc"
#include "lamps.gdshaderinc"
global uniform sampler2D w_height : filter_nearest, repeat_disable;
uniform vec3 eye; uniform vec3 fall = vec3(0.0, -8.5, 0.0); uniform vec3 moved; uniform vec3 speed; uniform float snow = 0.0; uniform float amount = 1.0; uniform float box = 16.0;
uniform mat4 hold = mat4(1.0); uniform vec3 hold_a = vec3(0.0); uniform vec3 hold_b = vec3(0.0);      // the cabin one sits in stays dry
varying float k; varying vec3 lit; varying float burst;
float hraw(ivec2 t) { vec2 v = texelFetch(w_height, clamp(t, ivec2(0), ivec2(4095)), 0).rg; return v.r * 255.0 + v.g * 65280.0; }
float ground(vec2 xz) { if (xz.x > -3704.0 && xz.x < -264.0 && xz.y > 9776.0 && xz.y < 12496.0) return 9.33; vec2 g = xz / 8.0 + 2048.0; ivec2 i = ivec2(floor(g)); vec2 f = g - vec2(i); return mix(mix(hraw(i), hraw(i + ivec2(1, 0)), f.x), mix(hraw(i + ivec2(0, 1)), hraw(i + ivec2(1, 1)), f.x), f.y) * (2816.0 / 65535.0) - 256.0; }
void vertex() {
	vec3 s = vec3(VERTEX.z, UV2), w; float cls = fract(s.z * 57.31); burst = 0.0;
	if (cls > 0.70 && snow < 0.5) {
		float tm = TIME * 2.6 + s.y * 37.0, n = floor(tm), ph = (tm - n) * 2.4; vec2 h = fract(vec2(s.x, s.z) * 91.7 + n * vec2(0.7548, 0.5698)), c = mod(h * 24.0 - eye.xz, 24.0) - 12.0; w = vec3(eye.x + c.x, 0.0, eye.z + c.y); w.y = ground(w.xz) + 0.004;
		vec3 v = w - eye, side = normalize(cross(v, vec3(0.0, 1.0, 0.0)) + 1e-5); float d = length(v), g = sqrt(min(ph, 1.0)); w += side * VERTEX.x * (0.008 + 0.024 * g) * (0.6 + 0.8 * s.x) + vec3(0.0, (VERTEX.y * 0.5 + 0.5) * (0.012 + 0.036 * g) * (0.5 + s.x), 0.0); burst = 1.0; k = step(ph, 1.0) * (1.0 - ph * ph) * step(s.y, amount) * smoothstep(12.0, 7.0, d) * smoothstep(0.8, 1.6, d);
	} else {
		// flakes: the boxes stand in front of the viewer, so that most of them are seen; the wide one fills the distance
		bool sn = snow > 0.5, wide = cls < (sn ? 0.62 : 0.34); float bx = wide ? (sn ? 34.0 : 40.0) : (sn ? 11.0 : box), sz = mix(0.8, 1.25, fract(s.x * 91.7)); vec3 ctr = sn ? eye - INV_VIEW_MATRIX[2].xyz * bx * 0.36 : eye, c = mod(s * bx + moved * sz - ctr, bx) - bx * 0.5; float e = length(c); if (sn) c += vec3(sin(TIME * 1.3 + s.y * 40.0), 0.6 * sin(TIME * 0.9 + s.x * 40.0), cos(TIME * 1.1 + s.z * 40.0)) * 0.24;
		w = ctr + c; vec3 v = w - eye, V = normalize(v + 1e-4), rel = fall * sz - speed, ax = normalize(rel), side = normalize(cross(V, ax) + 1e-5); float d = length(v), L = length(rel) * (wide ? 0.022 : 0.0115), W = wide ? d * 0.00060 : max(0.0016, d * 0.00055); k = step(s.y, amount) * (wide ? (sn ? 1.0 : 0.75) * smoothstep(6.0, 9.0, d) : smoothstep(0.35, 1.2, d)) * smoothstep(bx * 0.5, bx * 0.36, e);
		if (sn) { float r = 0.006 + 0.008 * s.y * s.y; W = max(r, d * 2.1 / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y)); L = W + length(rel) * 0.006; ax = cross(side, V); k *= mix(1.0, r / W, 0.35); }
		w += side * VERTEX.x * W + ax * VERTEX.y * L;
	}
	{ vec3 h = (hold * vec4(w, 1.0)).xyz; if (all(greaterThan(h, hold_a)) && all(lessThan(h, hold_b))) k = 0.0; }
	vec3 V = normalize(w - eye); vec3 up = textureLod(sky_src, sky_uv(vec3(V.x, max(V.y, 0.15), V.z), 10.0), 0.0).rgb; lit = (up * 0.9 + sun_rad * 0.10) * mix(1.15, 1.6, snow) + 0.00006 + LAMP * night * 2.4 * lamp_pool(w.xz) * step(w.y, 22.0); VERTEX = (VIEW_MATRIX * vec4(w, 1.0)).xyz; if (k < 0.01) VERTEX = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0; float a = snow > 0.5 ? smoothstep(1.0, 0.2, dot(p, p)) * 0.85 : (1.0 - p.x * p.x) * (1.0 - p.y * p.y) * 0.40;
	if (burst > 0.5) { float h = 1.0 - UV.y, x = p.x * (1.15 + 0.5 * h); a = (exp(-9.0 * x * x) * (1.0 - h) * (1.0 - h) + exp(-3.0 * x * x - 60.0 * h * h) * 0.8) * 0.50 * smoothstep(1.0, 0.8, abs(p.x)); }
	ALBEDO = lit; ALPHA = min(a, 1.0) * k;
}
