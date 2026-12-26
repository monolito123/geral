// Where plants stand: pure integer hashing of a world grid, so the GPU and src/flora.gd place exactly the same trees.
#include "atmos.gdshaderinc"
#include "relief.gdshaderinc"
global uniform sampler2D w_flora : filter_nearest, repeat_disable;
global uniform sampler2D w_macro_y : filter_linear_mipmap_anisotropic, repeat_disable;
global uniform sampler2D w_macro_c : filter_linear_mipmap, repeat_disable;
global uniform vec4 wind;                    // xz direction, strength, gust speed
global uniform float loop_time;
uint hash2(ivec2 c) { uint h = uint(c.x) * 0x9E3779B1u ^ uint(c.y) * 0x85EBCA77u; h ^= h >> 15u; h *= 0x2C1B3C6Du; h ^= h >> 12u; h *= 0x297A2D39u; h ^= h >> 15u; return h; }
int flora_at(vec2 xz, int ch) { ivec2 t = ivec2(floor((xz / 8.0 + 2048.5) * 0.5)); vec2 v = texelFetch(w_flora, clamp(t, ivec2(0), ivec2(2047)), 0).rg; return int((ch == 0 ? v.r : v.g) * 255.0 + 0.5); }
vec3 macro_at(vec2 xz, float lod) {
	vec2 u = world_uv(xz); float y = textureLod(w_macro_y, u, lod).r; vec3 c = textureLod(w_macro_c, u, max(lod - 1.0, 0.0)).rgb; float co = c.r - 0.502, cg = c.g - 0.502;
	return pow(clamp(vec3(y + co - cg, y + cg, y - co - cg), 0.0, 1.0), vec3(2.2));
}
const vec3 ARID = vec3(2.05, 1.85, 2.0);
// slow sway of the whole plant plus leaf flutter; k = how far out the branch is, ph = its phase. Loops with loop_time (120 s).
vec3 sway(vec3 base, float h, float k, float ph) {
	float t = loop_time * TAU / 120.0, w = wind.z, g = 0.6 + 0.4 * sin(t * 11.0 - dot(base.xz, wind.xy) * 0.021) ;
	float a = sin(t * 34.0 + base.x * 0.13 + base.z * 0.07), b = sin(t * 71.0 + ph * TAU + base.x), c = sin(t * 190.0 + ph * 37.0 + h * 3.0);
	float lean = w * g * h * h * 0.0011 * (1.0 + 0.55 * a); vec2 s = vec2(-wind.y, wind.x);
	return vec3(wind.x, 0.0, wind.y) * lean + (vec3(wind.x, 0.4, wind.y) * b + vec3(s.x, 0.7, s.y) * c * 0.35) * k * w * g * 0.055;
}
float ign(vec2 p) { return fract(52.9829189 * fract(dot(floor(p), vec2(0.06711056, 0.00583715)))); }
// leaves in the sun are a duller green than their scans
// sunlight that has gone through and between the leaves lights the shaded side of a crown
vec3 through(float s, float ao) { return sun_rad * vec3(0.92, 1.10, 0.55) * (s * max(sun_dir.y + 0.10, 0.0) * (0.022 + 0.026 * ao)); }
vec3 leafy(vec3 c, float k) { return mix(vec3(dot(c, vec3(0.28, 0.65, 0.07))), c, k); }
