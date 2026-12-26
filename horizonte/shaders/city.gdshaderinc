// Hard surfaces of the built world: the shared material layers, city-wide sun shadows and sky occlusion, street lamps, reflections.
#include "atmos.gdshaderinc"
#include "light.gdshaderinc"
#include "citysun.gdshaderinc"
global uniform float wet;
global uniform float night;
global uniform sampler2D w_detail : filter_linear_mipmap, repeat_enable;
uniform float SHADOW_END = 240.0;
uniform sampler2DArray c_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray c_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
const vec3 LAMP = vec3(1.0, 0.62, 0.30) * 0.0062;
float h11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
float h21(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
vec4 mat_c(vec2 uv, float l) { return texture(c_alb, vec3(uv, l)); }
vec3 mat_n(vec2 uv, float l) { return texture(c_nrm, vec3(uv, l)).xyz * 2.0 - 1.0; }
// sky seen from here, from the mean height of what stands around
float city_open(vec3 p) {
	vec2 u = city_uv(p.xz); if (any(lessThan(u, vec2(0.0))) || any(greaterThan(u, vec2(1.0)))) return 1.0;
	float y = p.y - STREET, a = textureLod(w_city, u, 3.5).r * 255.0, b = textureLod(w_city, u, 5.2).r * 255.0;
	return 1.0 - 0.42 * smoothstep(-2.0, 24.0, a - y) - 0.16 * smoothstep(0.0, 60.0, b * 1.6 - y);
}
vec3 sky_at(vec3 d, float h) { return textureLod(sky_src, sky_uv(d, h), 0.0).rgb; }
// what a pane mirrors: the house fronts across the street with the sky above them, or low woods in open country
// rgb: what stands across, a: how much of it is sky
vec4 across(vec3 r, vec3 p, float open) {
	vec3 lit = sky_at(vec3(0.0, 1.0, 0.0), p.y) * 0.42 + sun_rad * 0.07 * max(sun_dir.y, 0.0); bool ax = abs(r.x) > abs(r.z); vec3 h = p + r * (18.0 / max(ax ? abs(r.x) : abs(r.z), 0.05));
	float c = ax ? h.z : h.x, lot = floor(c / 14.0), sd = lot * 3.1 + floor((ax ? p.x : p.z) / 50.0) * 13.0 + (r.x + r.z > 0.0 ? 7.0 : 0.0), a = h11(sd), fr = c - lot * 14.0, in_city = smoothstep(1.0, 0.72, open), top = mix(1.5 + 3.0 * a, 13.0 + 34.0 * a * a, in_city), y = h.y - mix(p.y, STREET, step(0.01, in_city)), fd = min(fwidth(c), 0.5);
	float up = smoothstep(top - 0.3 - fd, top + 0.3 + fd, y); vec3 wall = mix(vec3(0.46, 0.38, 0.30), vec3(0.32, 0.33, 0.35), h11(sd * 1.7 + 2.0)) * (0.55 + 0.7 * h11(sd * 2.3 + 5.0)); vec2 g = fract(vec2(fr / 2.8, (y - 4.2) / 3.3)); float win = smoothstep(0.24, 0.27, g.x) * smoothstep(0.76, 0.73, g.x) * smoothstep(0.22, 0.25, g.y) * smoothstep(0.80, 0.77, g.y); if (y < 3.9) win = smoothstep(0.5, 0.9, y) * smoothstep(3.6, 3.3, y) * step(0.08, g.x) * step(g.x, 0.92);
	win = mix(win, 0.25, smoothstep(0.35, 1.2, fd)); vec3 b = mix(vec3(0.06, 0.08, 0.045), mix(wall, vec3(0.09, 0.11, 0.13), win), in_city); b = mix(vec3(0.11, 0.11, 0.115), b, smoothstep(-0.05, 0.05, y)); return vec4(b * lit, up);
}
vec3 mirror(vec3 r, vec3 p, float open) { vec4 m = across(r, p, open); return mix(m.rgb, sky_at(vec3(r.x, max(r.y, 0.02), r.z), p.y), m.a); }
// normal map without stored tangents
vec3 bump(vec3 n, vec3 p, vec2 uv, vec3 t) {
	vec3 px = dFdx(p), py = dFdy(p); vec2 ux = dFdx(uv), uy = dFdy(uv); vec3 a = cross(py, n), b = cross(n, px), T = a * ux.x + b * uy.x, B = a * ux.y + b * uy.y; float m = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-12)); return normalize(T * m * t.x + B * m * t.y + n * max(t.z, 0.2));
}
float box1(float x, float hw, float f) { return clamp((hw - abs(x)) / max(f, 1e-4) + 0.5, 0.0, 1.0); }
