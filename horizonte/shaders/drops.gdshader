shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Rain on the windows of cars, aircraft and ships: beads that gather, drops that run off or are driven back by the wind, a film of water, and the clean fan behind the wiper.
// Every drop is a small lens: it shows the picture behind it upside down (src/vehicle.gd puts LENS in from quality 2).
//LENS
#include "city.gdshaderinc"
varying vec3 wp; varying vec3 lp; varying vec3 ln;
#ifdef PLANE
uniform vec3 paint1; uniform vec3 paint2; varying float kind;
#include "plane.gdshaderinc"
#endif
#ifdef LENS
uniform sampler2D scr : hint_screen_texture, filter_linear_mipmap, repeat_disable;
#endif
uniform float rain = 1.0;
uniform float wind = 0.0;                      // -1 drops run down, +1 they are driven back
uniform float fast = 0.10;                     // how fast they run, m/s
uniform vec3 pin; uniform vec4 fan = vec4(0.0, 1.6, 0.2, 1.3);        // wiper: pin; angle at rest, sweep, nearest and farthest reach
uniform float bridge = 0.0;                    // 1: the five front panes of the ship, each with an upright blade on a swinging arm (src/ship.gd)
uniform vec2 beat = vec2(0.0, 0.0);            // phase 0..1 and length of one stroke there and back, 0 without a wiper
void vertex() { lp = VERTEX; ln = NORMAL; wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
// seconds since the blade came by; a long time where it never does
float since(vec3 p) {
	if (beat.y <= 0.0) return 60.0;
	if (bridge > 0.5) {
		float ax = abs(p.x), c = ax < 0.55 ? 0.0 : (ax < 1.60 ? 1.075 : 2.145), x = (p.x - c * sign(p.x)) / 0.66; if (abs(ln.z) < 0.6 || ax > 2.69 || abs(x) > 0.682) return 60.0;
		float an = asin(x), s = (p.y - 5.38) / 0.947; if (abs(s - 1.288 + 0.66 * cos(an)) > 0.42) return 60.0; float f = acos(clamp(-an / 0.7505, -1.0, 1.0)) / TAU; return min(fract(beat.x - f), fract(beat.x - 1.0 + f)) * beat.y;
	} vec2 q = p.xz - pin.xz; float r = length(q), a = atan(q.y, q.x) - fan.x; if (r < fan.z || r > fan.w || a < 0.0 || a > fan.y) return 60.0;
	float f = acos(clamp(1.0 - 2.0 * a / fan.y, -1.0, 1.0)) / TAU; return min(fract(beat.x - f), fract(beat.x - 1.0 + f)) * beat.y;
}
vec3 seed(vec2 c, float k) { uvec2 u = uvec2(ivec2(c) + 4096); uint h = pcg(u.x * 7919u + pcg(u.y * 104729u + uint(k))); return vec3(rnd(h, 1u), rnd(h, 2u), rnd(h, 3u)); }
void fragment() {
#ifdef PLANE
	if (pane(lp) > -0.004) discard;
#endif
	// a runs across the pane, b up it
	vec3 g = abs(ln); vec2 q; if (g.x > 0.75) q = vec2(lp.z, lp.y); else if (g.y > 0.30) q = g.z > g.x * 0.8 ? vec2(lp.x, -lp.z * sign(ln.z)) : vec2(lp.z, -lp.x * sign(ln.x)); else q = vec2(lp.x, lp.y);
	vec2 dx = dFdx(q), dy = dFdy(q); float px = max(length(dx), length(dy)), det = dx.x * dy.y - dx.y * dy.x; if (abs(det) < 1e-12) discard; mat2 inv = mat2(vec2(dy.y, -dx.y), vec2(-dy.x, dx.x)) / det;      // from metres on the glass to pixels
	float t = since(lp), mask = 0.0, dir = wind > 0.0 ? 1.0 : -1.0, go = fast * dir; vec2 at = vec2(0.0);
	// beads: two sizes, each grows, stays, and is taken by its neighbours
	for (int k = 0; k < 3; k++) {
		float w = k == 0 ? 0.021 : (k == 1 ? 0.012 : 0.0065); vec2 c = floor(q / w + float(k) * 0.37), f = q / w + float(k) * 0.37 - c; vec3 s = seed(c, float(k) + 1.0); float life = 5.0 + 14.0 * s.z, ph = fract(TIME / life + s.x * 7.0), n = floor(TIME / life + s.x * 7.0); vec3 s2 = seed(c + n * 17.0, float(k) + 11.0);
		if (s2.z > (0.30 + 0.45 * rain) * (k == 2 ? 1.15 : 1.0)) continue; float born = s2.x * s2.x * 3.2, r = (0.18 + 0.24 * s.y) * smoothstep(0.0, 0.10, ph) * (1.0 - smoothstep(0.94, 1.0, ph)) * smoothstep(0.0, 0.5, t - born); if (r < 0.03) continue;
		vec2 o = vec2(r) + 0.02 + (1.0 - 2.0 * r - 0.04) * s2.xy, d = (f - o) / r; d.y *= d.y * dir < 0.0 ? 0.80 : 1.0; d += (vec2(sin(d.y * 2.3 + s.x * 9.0), cos(d.x * 2.1 + s.y * 9.0))) * 0.10; float e = length(d), m = smoothstep(1.0, 1.0 - clamp(1.6 * px / (r * w), 0.12, 1.0), e) * smoothstep(0.30, 1.25, r * w / px);
		if (m > mask) { mask = m; at = d; }
	}
	// runners, each with a wet track behind it
	float w = 0.052, ci = floor(q.x / w), track = 0.0; vec3 s = seed(vec2(ci, 3.0), 5.0); float sp = go * (0.6 + 1.4 * s.x), L = 0.8 + 0.9 * s.y, tt = TIME + s.z * 40.0, run = tt * sp + 0.018 * sin(tt * abs(sp) * 23.0 + s.x * 9.0), n = floor((q.y - run) / L), b = (q.y - run) - n * L; vec3 s3 = seed(vec2(ci, n), 7.0);
	if (s3.z < 0.25 + 0.6 * rain && t > 0.9) {
		float cx = 0.25 + 0.5 * s3.x + 0.10 * sin(q.y * 31.0 + s3.y * 6.0) + 0.05 * sin(q.y * 83.0 + s3.x * 6.0), x = (q.x / w - ci - cx) * w, y = b - L * 0.5, back = -y * dir, r = 0.0030 + 0.0016 * s3.y; vec2 d = vec2(x / r, y / (r * (back > 0.0 ? 1.9 : 1.15))); float m = smoothstep(1.0, 1.0 - clamp(1.6 * px / r, 0.15, 1.0), length(d)) * clamp(r / px, 0.0, 1.0); if (m > mask) { mask = m; at = d; }
		track = back > 0.0 ? smoothstep(r * 0.85, r * 0.3, abs(x)) * smoothstep(L * 0.42, 0.0, back) * 0.55 * clamp(r / px, 0.0, 1.0) : 0.0;
	}
	vec4 nz = texture(w_detail, q * 2.7 + vec2(0.0, TIME * go * 0.15)); float film = (0.10 + 0.34 * rain) * smoothstep(0.0, 3.5, t) * (0.6 + 0.8 * nz.r); film = max(film, 0.30 * exp(-t * 6.0)); film = max(film, track);
	vec3 V = normalize(wp - CAMERA_POSITION_WORLD), low; vec3 lens;
#ifdef LENS
	vec2 to = inv * at; to = length(to) > 1e-6 ? normalize(to) : vec2(0.0); float e = min(length(at), 1.0); vec2 u = mix(vec2(0.5), SCREEN_UV, 0.55) - vec2(to.x * VIEWPORT_SIZE.y / VIEWPORT_SIZE.x, to.y) * asin(e) * 0.27;
	lens = textureLod(scr, clamp(u, vec2(0.02), vec2(0.98)), 4.2).rgb; low = textureLod(scr, SCREEN_UV + (nz.rg - 0.5) * 0.045 * (0.4 + film) + to * 0.0, 2.4).rgb;
#else
	vec3 up = sky_at(normalize(vec3(V.x, 0.35, V.z)), wp.y); float e = min(length(at), 1.0), h = clamp(0.5 - at.y * dir * -0.6, 0.0, 1.0); lens = mix(up * 0.95, up * 0.16, smoothstep(0.35, 0.75, 1.0 - h)); low = up * 0.55; film *= 0.5;
#endif
	lens *= mix(1.08, 0.42, smoothstep(0.62, 1.0, e)); lens += sky_at(vec3(-V.x, 0.6, -V.z), wp.y) * 0.10 * smoothstep(0.35, 0.1, distance(at, vec2(-0.35, -0.45 * dir)));
	float a = 1.0 - (1.0 - mask) * (1.0 - film); if (a < 0.004) discard; ALBEDO = mix(low, lens, mask / max(a, 1e-3)); ALPHA = a;
}
