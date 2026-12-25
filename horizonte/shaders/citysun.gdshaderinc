// The roof map of the city: long-range building shadows for everything beyond the shadow map.
global uniform sampler2D w_city : filter_linear_mipmap, repeat_disable;     // roof height above the street / 255, 2 m per texel
const vec4 CITY = vec4(-3760.0, 9720.0, 3584.0, 2816.0);                     // corner and size of w_city
const float STREET = 9.25;
vec2 city_uv(vec2 xz) { return (xz - CITY.xy) / CITY.zw; }
// sun blocked by buildings beyond the reach of the shadow map
float city_sun(vec3 p, float from, int n) {
	vec2 u = city_uv(p.xz); if (any(lessThan(u, vec2(0.0))) || any(greaterThan(u, vec2(1.0))) || sun_dir.y < 0.01) return 1.0;
	float t = from, s = 1.0, k = pow(380.0 / from, 1.0 / float(n)); float y = p.y - STREET;
	for (int i = 0; i < n; i++) { float hh = y + t * sun_dir.y; if (hh > 250.0) break; float r = textureLod(w_city, u + sun_dir.xz * t / CITY.zw, 0.0).r * 255.0; s = min(s, 1.0 - smoothstep(-0.5, 2.0 + t * 0.02, r - hh)); t *= k; }
	return s;
}
