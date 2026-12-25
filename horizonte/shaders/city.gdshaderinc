// Hard surfaces of the built world: the shared material layers, city-wide sun shadows and sky occlusion, street lamps, reflections.
#include "atmos.gdshaderinc"
#include "light.gdshaderinc"
global uniform float wet;
global uniform float night;
global uniform sampler2D w_city : filter_linear_mipmap, repeat_disable;     // roof height above the street / 255, 2 m per texel
global uniform sampler2D w_detail : filter_linear_mipmap, repeat_enable;
uniform float SHADOW_END = 240.0;
uniform sampler2DArray c_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray c_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
const vec4 CITY = vec4(-3760.0, 9720.0, 3584.0, 2816.0);                     // corner and size of w_city
const float STREET = 9.25;
const vec3 LAMP = vec3(1.0, 0.62, 0.30) * 0.0062;
float h11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
float h21(vec2 p) { vec3 q = fract(vec3(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
vec4 mat_c(vec2 uv, float l) { return texture(c_alb, vec3(uv, l)); }
vec3 mat_n(vec2 uv, float l) { return texture(c_nrm, vec3(uv, l)).xyz * 2.0 - 1.0; }
vec2 city_uv(vec2 xz) { return (xz - CITY.xy) / CITY.zw; }
// sky seen from here, from the mean height of what stands around
float city_open(vec3 p) {
	vec2 u = city_uv(p.xz); if (any(lessThan(u, vec2(0.0))) || any(greaterThan(u, vec2(1.0)))) return 1.0;
	float y = p.y - STREET, a = textureLod(w_city, u, 3.5).r * 255.0, b = textureLod(w_city, u, 5.2).r * 255.0;
	return 1.0 - 0.42 * smoothstep(-2.0, 24.0, a - y) - 0.16 * smoothstep(0.0, 60.0, b * 1.6 - y);
}
// sun blocked by buildings beyond the reach of the shadow map
float city_sun(vec3 p, float from, int n) {
	vec2 u = city_uv(p.xz); if (any(lessThan(u, vec2(0.0))) || any(greaterThan(u, vec2(1.0))) || sun_dir.y < 0.01) return 1.0;
	float t = from, s = 1.0, k = pow(380.0 / from, 1.0 / float(n)); float y = p.y - STREET;
	for (int i = 0; i < n; i++) { float hh = y + t * sun_dir.y; if (hh > 250.0) break; float r = textureLod(w_city, u + sun_dir.xz * t / CITY.zw, 0.0).r * 255.0; s = min(s, 1.0 - smoothstep(-0.5, 2.0 + t * 0.02, r - hh)); t *= k; }
	return s;
}
vec3 sky_at(vec3 d, float h) { return textureLod(sky_src, sky_uv(d, h), 0.0).rgb; }
// what a pane mirrors: the sky above the opposite roofs, and the roofs below them
vec3 mirror(vec3 r, vec3 p, float open) {
	float az = atan(r.x, r.z), sil = mix(0.95, 0.06, open) * (0.55 + 0.5 * h11(floor(az * 9.0) + floor(p.y * 0.02))); vec3 s = sky_at(vec3(r.x, max(r.y, 0.02), r.z), p.y);
	float up = smoothstep(sil - 0.02, sil + 0.02, r.y); vec3 b = sky_at(vec3(0.0, 1.0, 0.0), p.y) * 0.20 + sun_rad * 0.05 * max(sun_dir.y, 0.0); return mix(b, s, up);
}
// normal map without stored tangents
vec3 bump(vec3 n, vec3 p, vec2 uv, vec3 t) {
	vec3 px = dFdx(p), py = dFdy(p); vec2 ux = dFdx(uv), uy = dFdy(uv); vec3 a = cross(py, n), b = cross(n, px), T = a * ux.x + b * uy.x, B = a * ux.y + b * uy.y; float m = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-12)); return normalize(T * m * t.x + B * m * t.y + n * max(t.z, 0.2));
}
float box1(float x, float hw, float f) { return clamp((hw - abs(x)) / max(f, 1e-4) + 0.5, 0.0, 1.0); }
