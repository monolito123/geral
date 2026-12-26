const vec3 LAWN = vec3(0.066, 0.104, 0.031);          // mown grass: parks, verges, airfields
// The drawn relief: Catmull-Rom over the 8 m heights plus a tileable 2 m detail. Same maths as World.height().
global uniform sampler2D w_height : filter_nearest, repeat_disable;
global uniform sampler2D w_veg : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_detail : filter_linear_mipmap_anisotropic, repeat_enable;
float hraw(ivec2 t) { vec2 v = texelFetch(w_height, clamp(t, ivec2(0), ivec2(4095)), 0).rg; return v.r * 255.0 + v.g * 65280.0; }
vec4 cr(float t) { float t2 = t * t, t3 = t2 * t; return vec4(-0.5 * t3 + t2 - 0.5 * t, 1.5 * t3 - 2.5 * t2 + 1.0, -1.5 * t3 + 2.0 * t2 + 0.5 * t, 0.5 * t3 - 0.5 * t2); }
float base_h(vec2 xz, bool fine) {
	vec2 g = xz / 8.0 + 2048.0; ivec2 i = ivec2(floor(g + 1e-3)); vec2 f = max(g - vec2(i), 0.0); float s;
	if (!fine) s = hraw(i);
	else {
		vec4 a = cr(f.x), b = cr(f.y); s = 0.0;
		for (int y = 0; y < 4; y++) { vec4 r = vec4(hraw(i + ivec2(-1, y - 1)), hraw(i + ivec2(0, y - 1)), hraw(i + ivec2(1, y - 1)), hraw(i + ivec2(2, y - 1))); s += dot(r, a) * b[y]; }
	}
	return s * (2816.0 / 65535.0) - 256.0;
}
float height_at(vec2 xz, bool fine, float dist) {
	float amp = textureLod(w_veg, world_uv(xz), 0.0).b * 2.2 * (1.0 - smoothstep(1500.0, 2600.0, dist));
	return base_h(xz, fine) + (texelFetch(w_detail, ivec2(floor(xz * 0.5 + 0.01)) & ivec2(127), 0).b * 2.0 - 1.0) * amp;
}
// cheap version for things far away
float coarse_h(vec2 xz) {
	vec2 g = xz / 8.0 + 2048.0; ivec2 i = ivec2(floor(g)); vec2 f = g - vec2(i);
	return mix(mix(hraw(i), hraw(i + ivec2(1, 0)), f.x), mix(hraw(i + ivec2(0, 1)), hraw(i + ivec2(1, 1)), f.x), f.y) * (2816.0 / 65535.0) - 256.0;
}
// how much snow a place gets: the map, and more of it higher up where it is not too steep
float snow_at(vec2 xz, float y, float slope, float map, float desert) { return clamp(map + smoothstep(780.0, 1500.0, y + (textureLod(w_detail, xz / 1210.0 + 0.37, 0.0).b - 0.5) * 420.0) * (0.75 - smoothstep(0.10, 0.34, slope) * 0.9) * (1.0 - desert), 0.0, 1.0); }
float white(vec3 c) { return smoothstep(0.38, 0.56, min(c.r, c.b * 1.12)); }          // snow in the satellite picture
