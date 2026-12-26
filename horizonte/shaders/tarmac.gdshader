shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_schlick_ggx;
#include "city.gdshaderinc"
// Runways, taxiways, aprons, car parks and quays, painted from their own coordinates.
// UV: metres across (from the centre line) and along (from the start). CUSTOM0: half width, length, type (0 runway, 1 taxiway, 3 apron, 4 car park, 5 quay), runway number at the start.
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
uniform float over = 0.0;                      // 1: tarmac_wet.gdshader mirrors on top
varying vec3 wp; varying vec2 u; varying flat vec4 K;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; u = UV; K = CUSTOM0; vec3 v = CAMERA_POSITION_WORLD - wp; float d = length(v); vec3 p = wp + v / d * min(max(d - 20.0, 0.0) * 0.003, 6.0); VERTEX = (inverse(MODEL_MATRIX) * vec4(p, 1.0)).xyz; }
float rect(vec2 p, vec2 c, vec2 h, vec2 f) { return box1(p.x - c.x, h.x, f.x) * box1(p.y - c.y, h.y, f.y); }
// numerals built from seven bars, 3 m wide and 9 m tall, p from the lower left corner
float digit(vec2 p, int n, vec2 f) {
	int s = n == 0 ? 119 : (n == 1 ? 36 : (n == 2 ? 93 : (n == 3 ? 109 : (n == 4 ? 46 : (n == 5 ? 107 : (n == 6 ? 123 : (n == 7 ? 37 : (n == 8 ? 127 : 111)))))))); float r = 0.0;     // bits: 0 top, 1 upper left, 2 upper right, 3 middle, 4 lower left, 5 lower right, 6 bottom
	if (n == 1) return rect(p, vec2(1.5, 4.5), vec2(0.45, 4.5), f);
	if ((s & 1) != 0) r = max(r, rect(p, vec2(1.5, 8.55), vec2(1.5, 0.45), f)); if ((s & 2) != 0) r = max(r, rect(p, vec2(0.45, 6.75), vec2(0.45, 2.25), f)); if ((s & 4) != 0) r = max(r, rect(p, vec2(2.55, 6.75), vec2(0.45, 2.25), f));
	if ((s & 8) != 0) r = max(r, rect(p, vec2(1.5, 4.5), vec2(1.5, 0.45), f)); if ((s & 16) != 0) r = max(r, rect(p, vec2(0.45, 2.25), vec2(0.45, 2.25), f)); if ((s & 32) != 0) r = max(r, rect(p, vec2(2.55, 2.25), vec2(0.45, 2.25), f)); if ((s & 64) != 0) r = max(r, rect(p, vec2(1.5, 0.45), vec2(1.5, 0.45), f)); return r;
}
void fragment() {
	vec2 f = max(fwidth(u), vec2(1e-3)); float dist = distance(CAMERA_POSITION_WORLD, wp), t = floor(K.z + 0.5); vec4 d1 = texture(w_detail, wp.xz / 53.0), d2 = texture(w_detail, wp.xz / 6.1); bool conc = t > 2.5 && t != 4.0; float l = conc ? 1.0 : 22.0; vec2 q = wp.xz / (conc ? 3.0 : 2.6);
	vec3 alb = mat_c(q, l).rgb * (conc ? vec3(0.95, 0.94, 0.90) : vec3(0.95, 0.96, 1.0)) * (0.72 + 0.46 * d1.r) * (0.90 + 0.2 * d2.g), tn = mat_n(q, l); float rough = 0.86, line = 0.0; vec3 paint = vec3(0.66, 0.66, 0.63); float worn = mix(0.60, 1.0, smoothstep(0.25, 0.6, d2.r * 0.6 + d1.g * 0.7));
	if (conc) { vec2 j = abs(fract(u / vec2(6.0, 6.0)) - 0.5) * 6.0; float joint = max(box1(3.0 - j.x, 0.03, f.x), box1(3.0 - j.y, 0.03, f.y)); alb *= (1.0 - 0.45 * joint) * (0.86 + 0.28 * h21(floor(u / 6.0) + K.x)); float oil = smoothstep(0.62, 0.80, texture(w_detail, wp.xz / 19.0).b) * smoothstep(0.45, 0.7, d2.b); alb *= 1.0 - 0.5 * oil; }
	else { float crack = smoothstep(0.03, 0.0, abs(d2.b - 0.5 + 0.1 * (d1.b - 0.5))) * smoothstep(0.5, 0.8, d1.g); alb *= 1.0 - 0.45 * crack; }
	if (t < 0.5) {
		float a = min(u.y, K.y - u.y); vec2 p = u.y < K.y * 0.5 ? u : vec2(-u.x, K.y - u.y); float w = K.x;
		line = max(line, box1(abs(u.x) - (w - 0.9), 0.45, f.x));                                                       // edges
		float n = w > 20.0 ? 6.0 : 4.0, pitch = (w - 3.0) / n, bx = (abs(p.x) - 1.5) / pitch; line = max(line, box1(p.y - 21.0, 15.0, f.y) * box1(fract(bx) * pitch - pitch * 0.5, pitch * 0.27, f.x) * step(0.0, bx) * step(bx, n));   // threshold
		int num = int(K.w + 0.5); if (u.y > K.y * 0.5) num = (num + 17) % 36 + 1; vec2 g = vec2(p.x, p.y - 46.0); g.y = g.y * 0.75; float dg = max(digit(g + vec2(3.7, 0.0), num / 10, f), digit(g - vec2(0.7, 0.0), num % 10, f)); line = max(line, dg);
		float dash = p.y - 70.0; line = max(line, box1(u.x, 0.45, f.x) * step(0.0, dash) * box1(mod(dash, 50.0) - 15.0, 15.0, f.y));       // centre line
		float aim = min(300.0, K.y * 0.22); line = max(line, box1(p.y - aim - 22.0, 22.0, f.y) * box1(abs(p.x) - w * 0.38, w * 0.13, f.x)); if (w > 20.0) for (int i = 1; i < 4; i++) { float z = aim + (i == 1 ? -150.0 : float(i - 1) * 150.0); line = max(line, box1(p.y - z - 11.0, 11.0, f.y) * box1(abs(abs(p.x) - w * 0.38) - (i == 3 ? 0.0 : 1.6), 0.9, f.x)); }
		float rub = exp(-pow((p.y - aim - 60.0) / 130.0, 2.0)) * exp(-pow((abs(p.x) - 3.0) / 3.4, 2.0)) * (0.55 + 0.6 * texture(w_detail, vec2(u.x / 2.3, u.y / 60.0)).r); alb *= 1.0 - 0.62 * clamp(rub, 0.0, 1.0); worn *= 1.0 - 0.45 * clamp(rub, 0.0, 1.0);
	} else if (t < 1.5) { paint = vec3(0.62, 0.40, 0.05); line = max(box1(u.x, 0.09, max(f.x, 0.03)) * min(1.0, 0.2 / f.x), box1(abs(abs(u.x) - K.x + 0.6) - 0.14, 0.07, f.x)); }
	else if (t == 3.0) { paint = vec3(0.62, 0.40, 0.05); line = box1(abs(u.x) - K.x * 0.45, 0.09, max(f.x, 0.03)) * min(1.0, 0.2 / f.x); }
	else if (t == 4.0) { float r = mod(u.x, 17.0); line = box1(mod(u.y, 2.7) - 1.35, 0.055, f.y) * max(box1(r - 2.6, 2.4, f.x), box1(r - 14.4, 2.4, f.x)); }
	else if (t == 5.0) { paint = vec3(0.62, 0.42, 0.06); line = box1(u.x + K.x - 1.0, 0.12, f.x); }
	alb = mix(alb, paint * (0.75 + 0.4 * d2.g), line * worn); rough = mix(rough, 0.55, line);
	float ed = smoothstep(0.7, 0.0, K.x - abs(u.x) + (d2.r - 0.5) * 0.8) * (t < 2.0 ? 1.0 : 0.0); alb = mix(alb, vec3(0.075, 0.072, 0.045) * (0.7 + 0.7 * d2.b), ed * 0.8);
	vec4 ctl = texture(w_control, world_uv(wp.xz)); float dry = smoothstep(0.2, 0.6, ctl.b); alb = mix(alb, vec3(0.40, 0.255, 0.145) * (0.8 + 0.4 * d2.r), dry * 0.45 * smoothstep(0.45, 0.75, d1.g + 0.3 * smoothstep(K.x * 0.5, K.x, abs(u.x)))); float sn = smoothstep(0.4, 0.8, ctl.r) * smoothstep(0.42, 0.7, d1.g + 0.25); alb = mix(alb, vec3(0.74, 0.78, 0.84), sn);
	vec3 n = vec3(0.0, 1.0, 0.0); float w = wet * (1.0 - sn), pud = w * smoothstep(0.52, 0.60, d1.r + 0.1 * d2.g); alb *= 1.0 - 0.4 * w; rough = mix(mix(rough, 0.32, w), 0.04, pud); tn.xy *= 1.0 - pud; n = normalize(n + vec3(tn.x, 0.0, -tn.y) * 0.8 * (1.0 - smoothstep(30.0, 90.0, dist)));
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); ALBEDO = alb * tt; ROUGHNESS = rough; SPECULAR = 0.42 * (1.0 - over * w); f0_v = 0.03; METALLIC = 0.0; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap; sunv = terrain_sun(world_uv(wp.xz)) * clouds_sun(wp); trans_k = 0.0;
}
