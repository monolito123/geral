// The shape of rock faces: beds one above the other (hard ones stand out, soft ones lie back) and upright joints. The mesh (cliff.gdshader) and the shading use the same maths.
const vec3 BED_G = vec3(1.2, 0.35, 1.3), BED_R = vec3(2.6, 0.75, 1.8);       // metres in and out: thick beds, thin beds, joints; grey and red rock
float bed_h(float i) { return fract(i * 0.7548777 + fract(i * 0.5698403) * 3.7); }
vec3 beds(float y) {                         // how far out 0..1, its slope per bed, a random number of the bed
	float i = floor(y), a = bed_h(i), b = bed_h(i + 1.0), t = clamp((y - i) * 5.0 - 4.0, 0.0, 1.0), s = t * t * (3.0 - 2.0 * t);
	return vec3(mix(a, b, s), (b - a) * 30.0 * t * (1.0 - t), mix(fract(a * 7.31), fract(b * 7.31), s));
}
float bed_y(vec3 p, float red) { return p.y + (textureLod(w_detail, p.xz / 2048.0, 0.0).b - 0.5) * mix(34.0, 12.0, red) + dot(p.xz, mix(vec2(0.21, 0.13), vec2(0.010, -0.006), red)); }
float joint(vec3 p, float side, float lod, float bed) { // 0 in a crack, 1 beside it; most cracks end where a thick bed ends
	float o = bed_h(floor(bed)) * 0.13 + smoothstep(0.8, 1.0, bed - floor(bed)) * (bed_h(floor(bed) + 1.0) - bed_h(floor(bed))) * 0.13, y = p.y / 520.0;
	float a = textureLod(w_detail, vec2(p.z / 121.0 + o, y), lod).b, b = textureLod(w_detail, vec2(p.x / 121.0 + o, y + 0.5), lod).b, c = mix(b, a, side);
	return smoothstep(0.0, 0.09, abs(c - 0.5));
}
vec3 sides(vec3 n) { vec3 w = n * n; w *= w * w; return w / (w.x + w.y + w.z); }              // how much of each of the three projections
float steepness(vec3 n, float y, float far, float reach) { return smoothstep(0.24, 0.42, 1.0 - n.y) * smoothstep(0.6, 3.0, y) * (1.0 - smoothstep(reach * 0.72, reach * 0.96, far)); }
