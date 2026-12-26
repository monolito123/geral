// Lighting shared by all opaque materials: Lambert or wrapped leaf diffuse, GGX, and the long-range sun visibility.
varying float sunv;                          // terrain and cloud shadow on the sun
varying float f0_v;                          // reflectance at normal incidence; SPECULAR_AMOUNT in light() belongs to the light, not the material
varying float trans_k;                       // light through leaves, 0 for solid things
#ifndef OWN_LIGHT
void light() {
	float v = LIGHT_IS_DIRECTIONAL ? sunv : 1.0;
	vec3 irr = LIGHT_COLOR * ATTENUATION * v;
	float nl = dot(NORMAL, LIGHT), l = max(nl, 0.0);
	DIFFUSE_LIGHT += irr * (l + trans_k * (0.55 * max(-nl, 0.0) + 0.45 * pow(max(dot(-VIEW, LIGHT), 0.0), 4.0))) * 0.31830989;
	if (l > 0.0) {
		vec3 h = normalize(VIEW + LIGHT); float nh = max(dot(NORMAL, h), 0.0), nv = max(dot(NORMAL, VIEW), 1e-3), a = max(ROUGHNESS * ROUGHNESS, 0.0036);
		float k = a / (1.0 - nh * nh + nh * nh * a * a), D = k * k * 0.31830989, V = 0.5 / mix(2.0 * l * nv, l + nv, a);
		vec3 F0 = mix(vec3(f0_v), ALBEDO, METALLIC); float u = 1.0 - max(dot(LIGHT, h), 0.0), u2 = u * u;
		SPECULAR_LIGHT += irr * l * D * V * (F0 + (min(50.0 * F0.g, 1.0) * (1.0 - 1.6 * trans_k) - F0) * u2 * u2 * u);
	}
}
#endif
