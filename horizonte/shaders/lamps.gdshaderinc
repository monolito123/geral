// The warm light of the street lamps, for whatever stands in the streets of the city. The pools on the ground are drawn by city_ground.gdshader.
global uniform float night;
const vec3 LAMP = vec3(1.0, 0.62, 0.30) * 0.0062;
global uniform sampler2D w_lamp : filter_linear, repeat_disable;      // tools/city/lampmap.py
// light of the lamps at street level, 1 right under one; 0 outside the city
float lamp_pool(vec2 xz) { vec2 u = (xz - vec2(-3760.0, 9720.0)) / vec2(3584.0, 2816.0); vec2 e = min(u, 1.0 - u); return min(e.x, e.y) < 0.002 ? 0.0 : textureLod(w_lamp, u, 0.0).r * 2.0; }
vec3 lamplight(vec3 p, vec3 n) {
	if (night < 0.01 || p.y > 24.0 || p.y < 5.0) return vec3(0.0);
	float l = lamp_pool(p.xz + n.xz * 0.6); return LAMP * night * (0.12 * step(0.004, l) + 4.6 * l * (0.62 + 0.38 * n.y)) * (1.0 - smoothstep(14.0, 23.0, p.y));
}
