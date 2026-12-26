shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "flora.gdshaderinc"
#define OWN_LIGHT
#include "light.gdshaderinc"
#include "lamps.gdshaderinc"
// Twigs photographed from scanned trees (tools/veg/twigs.py). Each corner knows how much sky and how much sun, by direction, reaches it through the crown.
global uniform sampler2D w_control : filter_linear, repeat_disable;
uniform sampler2D alb : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D nrm : filter_linear_mipmap, repeat_disable;
uniform vec2 band = vec2(-10.0, 28.0);        // visible from .. to, metres from the camera
uniform float blend = 1.6;
uniform vec3 mean_col = vec3(0.045, 0.062, 0.028);
uniform float tint_k = 0.55;
uniform float leaf = 0.85;                    // light through a leaf, compared with light from it
uniform float sway_k = 1.0;
uniform float gloss = 1.0;                    // wax on the leaves
uniform float arid = 0.0;                      // conifers of dry land are grey-green, whatever the colour of the soil
uniform float reach = 7.0;                    // crown radius, for the wind
varying flat vec4 rot; varying flat vec3 tint; varying vec2 air; varying vec3 wn; varying vec3 wt; varying vec3 wb; varying vec3 vn; varying flat float leak; varying vec3 green;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz, cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz; vec2 x = normalize(MODEL_MATRIX[0].xz); float s = length(MODEL_MATRIX[0].xyz), d = distance(cam, o);
	vec3 sl = vec3(sun_dir.x * x.x + sun_dir.z * x.y, sun_dir.y, -sun_dir.x * x.y + sun_dir.z * x.x), dirv = vec3(UV2.x, COLOR.g, UV2.y) * 2.0 - 1.0;
	air = vec2(COLOR.r, clamp((COLOR.a - 0.25) * 2.0 + dot(dirv, sl), 0.0, 1.0));
	VERTEX += sway(o, VERTEX.y - o.y, min(length(VERTEX.xz - o.xz) / (reach * s), 1.2), COLOR.b + s) * sway_k;
	vec3 ctl = textureLod(w_control, world_uv(o.xz), 0.0).rgb; float sn = smoothstep(0.30, 0.85, ctl.r); rot = vec4(sn, 0.0, d, INSTANCE_CUSTOM.w); sunv = terrain_sun(world_uv(o.xz)) * clouds_sun(o);
	vec3 m = macro_at(o.xz, 1.0); tint = mix(vec3(1.0), clamp(m / mean_col, vec3(0.62), vec3(1.4)), tint_k * (1.0 - INSTANCE_CUSTOM.a)); tint = mix(tint, ARID, arid * smoothstep(0.2, 0.55, ctl.b)) * INSTANCE_CUSTOM.rgb;
	leak = INSTANCE_CUSTOM.a > 0.5 ? 0.10 : 0.34;      // sun that comes through the crowns of the neighbours
	wn = normalize(NORMAL); wt = normalize(TANGENT); wb = normalize(BINORMAL);
}
void fragment() {
	vec4 c = texture(alb, UV); float mip = max(textureQueryLod(alb, UV).x, 0.0);
	// far away single leaves are smaller than a pixel: each texel then stands or falls by its share of leaves, so that crowns stay airy
	float th = 0.42; if (mip > 1.0) { vec2 q = floor(UV * vec2(textureSize(alb, 0)) * exp2(-floor(mip))); th = mix(th, 0.08 + 0.74 * ign(q + floor(rot.z * 0.0)), smoothstep(1.0, 2.6, mip)); }
	if (c.a < th) discard;
	float g = ign(FRAGCOORD.xy); if (g < 1.0 - smoothstep(band.x, band.x + blend, rot.z) || g >= 1.0 - smoothstep(band.y, band.y + blend, rot.z)) discard;
	vec2 t = texture(nrm, UV).xy * 2.0 - 1.0; vec3 n = normalize(wn + (wt * t.x + wb * t.y) * 0.85);
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, cam = CAMERA_POSITION_WORLD, tt; vec4 ap = aerial(cam, p, tt); float sky = air.x, open = smoothstep(0.08, 0.40, sky);
	vec3 a = leafy(c.rgb * tint, 0.86) * 1.22; float sn = rot.x * smoothstep(0.02, 0.50, n.y + (c.g - 0.3) * 0.8) * open; a = mix(a, vec3(0.80, 0.85, 0.92), sn * 0.92);
	green = mix(vec3(0.84, 1.06, 0.58), vec3(1.0), smoothstep(0.10, 0.75, sky));      // inside a crown the light of the sky has already gone through leaves
	ALBEDO = a * tt * green; EMISSION = a * tt * (lamplight(p, -n) * (0.25 + 0.5 * sky) + through(sunv * (0.35 + 0.65 * air.y), sky) * 2.2 * (1.0 - sn)); METALLIC = 0.0;
	ROUGHNESS = mix(0.46, 0.72, min(mip * 0.35, 1.0)); SPECULAR = 0.26 * open * sky * gloss; f0_v = 0.038 * gloss * open * (1.0 - 0.6 * sn) / (1.0 + mip * 0.5); AO = 0.36 + 0.64 * sqrt(sky); AO_LIGHT_AFFECT = 0.0; trans_k = leaf * (1.0 - sn);
	vn = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); NORMAL = normalize((VIEW_MATRIX * vec4(n + vec3(0.0, 0.8, 0.0), 0.0)).xyz); FOG = ap;      // sky light reaches a leaf from both sides
}
void light() {
	vec3 irr = LIGHT_COLOR * (LIGHT_IS_DIRECTIONAL ? mix(ATTENUATION, 1.0, leak) * sunv * air.y : ATTENUATION); irr /= green; float nl = dot(vn, LIGHT), l = max(nl, 0.0), f = max(dot(-VIEW, LIGHT), 0.0); f *= f; f *= f;
	// sunlight that comes through a leaf is brighter and yellower than what the leaf throws back
	DIFFUSE_LIGHT += irr * (l + vec3(1.32, 1.24, 0.46) * trans_k * (0.62 * max(-nl, 0.0) + 0.08 + 0.75 * f)) * 0.31830989;
	if (l > 0.0) {
		vec3 h = normalize(VIEW + LIGHT); float nh = max(dot(vn, h), 0.0), a = ROUGHNESS * ROUGHNESS, k = a / (1.0 - nh * nh + nh * nh * a * a), u = 1.0 - max(dot(LIGHT, h), 0.0), u2 = u * u;
		SPECULAR_LIGHT += irr * green * l * k * k * 0.31830989 * 0.25 / max(mix(l * max(dot(vn, VIEW), 0.05), 1.0, a), 0.05) * f0_v * (1.0 + 12.0 * u2 * u2 * u);
	}
}
