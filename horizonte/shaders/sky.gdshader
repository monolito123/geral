shader_type sky;
#include "atmos.gdshaderinc"
uniform sampler2D sky_rad : filter_linear, repeat_disable;
uniform sampler2D cloud_a : filter_linear, repeat_disable;
uniform sampler2D cloud_b : filter_linear, repeat_disable;
uniform float cloud_mix = 1.0; uniform vec2 cloud_max = vec2(4.0);
uniform vec3 cam_a; uniform vec3 cam_b; uniform vec3 cam;
uniform vec3 sun_disc;                      // radiance of the disc after extinction
uniform vec3 moon_disc; uniform vec3 moon_dir = vec3(0.0, -1.0, 0.0);
uniform vec3 ground_rgb;                     // light coming back from the land, for reflections and ambient
uniform float cube_gain = 1.0; uniform float eye_gain = 1.0;      // the light map of the sky has only 10 bits: stored brighter in the dark, see src/sky.gd
uniform float stars = 0.0; uniform float star_turn = 0.0;

vec2 enc(vec3 d) { d.y = max(d.y, 0.0); vec2 p = d.xz / (abs(d.x) + d.y + abs(d.z)); return vec2(p.x + p.y, p.x - p.y) * 0.5 + 0.5; }
vec4 cloud(sampler2D t, vec3 d, vec3 c0, float mx) {
	float k = (4300.0 - cam.y) / max(d.y, 0.045);
	vec3 q = cam + d * k - c0;
	vec4 r = textureLod(t, enc(normalize(q)), 0.0); return vec4(r.rgb * r.rgb * mx, r.a);
}
float h31(vec3 p) { p = fract(p * vec3(443.897, 441.423, 437.195)); p += dot(p, p.yzx + 19.19); return fract((p.x + p.y) * p.z); }
vec3 starfield(vec3 d, float px) {
	vec3 q = vec3(d.x * cos(star_turn) - d.y * sin(star_turn), d.x * sin(star_turn) + d.y * cos(star_turn), d.z);
	vec3 col = vec3(0.0);
	for (int l = 0; l < 2; l++) {
		float s = l == 0 ? 90.0 : 190.0; vec3 g = q * s, c = floor(g); float r = h31(c + float(l) * 17.0);
		if (r > 0.965) {
			vec3 o = vec3(h31(c + 1.7), h31(c + 5.1), h31(c + 9.3)) * 0.6 + 0.2; vec3 e = normalize(c + o); float a = acos(clamp(dot(e, q), -1.0, 1.0));
			float m = 0.013 / pow(h31(c + 3.3) + 0.004, 0.83) * (l == 0 ? 1.0 : 0.4); float tw = 0.8 + 0.2 * sin(TIME * (3.0 + r * 9.0) + r * 900.0);
			col += mix(vec3(1.0, 0.82, 0.66), vec3(0.72, 0.83, 1.0), h31(c + 7.9)) * m * tw * exp(-a * a * px) * 0.034;
		}
	}
	float mw = dot(q, normalize(vec3(0.42, 0.28, 0.86))); float band = exp(-mw * mw * 26.0);
	vec2 u = q.xy * 1.7 + q.zx * 0.6; float n = textureLod(cloud_shadow, u * 0.35, 0.0).r * 0.6 + textureLod(cloud_shadow, u * 1.3, 0.0).g * 0.4;
	return col + vec3(0.75, 0.82, 1.0) * band * smoothstep(0.35, 0.85, n) * 0.0065;
}
void sky() {
	vec3 d = EYEDIR, fw = dFdx(d); float hor = -sqrt(max(cam.y, 2.0) * 2.0 / 6360000.0);
	vec4 r = textureLod(sky_rad, sky_uv(vec3(d.x, max(d.y, hor + 0.0006), d.z), cam.y), 0.0);
	vec3 L = r.rgb;
	if (AT_CUBEMAP_PASS) {
		if (d.y < 0.0) L = mix(L, ground_rgb, smoothstep(0.0, -0.12, d.y));
	} else {
		float c = dot(d, sun_az), sr = 0.00520;               // slightly larger than life, like most lenses render it
		float a = acos(clamp(c, -1.0, 1.0));
		if (d.y > hor) {
			float m = clamp(a / sr, 0.0, 1.0);
			L += sun_disc * smoothstep(1.0, 0.86, a / sr) * (0.4 + 0.6 * sqrt(1.0 - m * m));
			float ma = acos(clamp(dot(d, moon_dir), -1.0, 1.0));
			if (ma < 0.0075) {
				vec3 mx = normalize(cross(vec3(0.0, 1.0, 0.0), moon_dir)), my = cross(moon_dir, mx); vec2 q = vec2(dot(d, mx), dot(d, my)) / 0.0072;
				float n = textureLod(cloud_shadow, q * 0.10 + 0.31, 0.0).r; L += moon_disc * smoothstep(1.0, 0.93, length(q)) * (0.55 + 0.6 * smoothstep(0.3, 0.7, n));
			}
			if (stars > 0.0) L += starfield(d, min(0.9 / max(dot(fw, fw), 1e-9), 1.6e6)) * stars * r.a;
		}
	}
	if (d.y > 0.0) {
		vec4 cl = mix(cloud(cloud_a, d, cam_a, cloud_max.x), cloud(cloud_b, d, cam_b, cloud_max.y), cloud_mix);
		L = L * cl.a + cl.rgb;
	}
	if (atm.y > 0.0) {      // the mist of the valley, the same sum as in aerial()
		float mi = exp(-atm.y * atm.z * exp(-max(cam.y - atm.w, 0.0) / atm.z) / max(d.y, 0.002)); vec3 J = textureLod(sky_src, sky_uv(vec3(d.x, max(d.y, -0.06), d.z), cam.y), 0.0).rgb; L = mix(mist_light(J), L, mi);
	}
	COLOR = L * (AT_CUBEMAP_PASS ? cube_gain : eye_gain);
}
