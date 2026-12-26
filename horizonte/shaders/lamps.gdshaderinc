// The warm light of the street lamps, for whatever stands in the streets of the city. The pools on the ground are drawn by city_ground.gdshader.
global uniform float night;
const vec3 LAMP = vec3(1.0, 0.62, 0.30) * 0.0062;
vec3 lamplight(vec3 p, vec3 n) {
	if (night < 0.01 || p.y > 20.0 || p.y < 5.0) return vec3(0.0);
	vec2 q = abs(p.xz - vec2(-1984.0, 11136.0)) - vec2(1720.0, 1360.0); float park = min(min(p.x + 2446.0, -1998.0 - p.x), min(p.z - 10382.0, 11122.0 - p.z));
	return LAMP * 2.7 * night * (0.64 + 0.36 * n.y) * (1.0 - smoothstep(-6.0, 6.0, max(q.x, q.y))) * (1.0 - smoothstep(13.0, 19.0, p.y)) * mix(1.0, 0.10, smoothstep(3.0, 16.0, park));
}
