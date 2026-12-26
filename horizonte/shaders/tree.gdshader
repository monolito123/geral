shader_type spatial;
render_mode world_vertex_coords, cull_disabled, diffuse_lambert, specular_schlick_ggx;
#include "flora.gdshaderinc"
#include "light.gdshaderinc"
#include "lamps.gdshaderinc"
// Leaves and needles of near trees and bushes. Tile normals are stored in the plant's own space.
uniform sampler2D alb : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D nrm : filter_linear_mipmap, repeat_disable;
uniform bool has_n = true;
uniform vec2 band = vec2(-10.0, 28.0);        // visible from .. to, metres from the camera
uniform float blend = 1.6;
uniform vec3 mean_col = vec3(0.045, 0.062, 0.028);
uniform float tint_k = 0.55;
uniform float leaf = 0.55;
uniform float sway_k = 1.0;
uniform bool grow = false;                    // shrink away at the end of the band instead of dithering
varying flat vec4 rot; varying flat vec3 tint; varying float ao;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz, cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz; vec2 x = normalize(MODEL_MATRIX[0].xz); float s = length(MODEL_MATRIX[0].xyz), d = distance(cam, o);
	if (grow) VERTEX = o + (VERTEX - o) * (1.0 - smoothstep(band.y * 0.8, band.y, d));
	VERTEX += sway(o, VERTEX.y - o.y, COLOR.g * COLOR.a, COLOR.b + s) * sway_k;
	rot = vec4(x.x, x.y, d, INSTANCE_CUSTOM.w); ao = COLOR.r; sunv = terrain_sun(world_uv(o.xz)) * clouds_sun(o); trans_k = leaf;
	vec3 m = macro_at(o.xz, 1.0); tint = mix(vec3(1.0), clamp(m / mean_col, vec3(0.62), vec3(1.4)), tint_k * (1.0 - INSTANCE_CUSTOM.a)) * INSTANCE_CUSTOM.rgb;
	NORMAL = normalize(NORMAL);
}
void fragment() {
	vec4 c = texture(alb, UV); float mip = textureQueryLod(alb, UV).x;
	if (c.a * (1.0 + max(mip, 0.0) * 0.28) < 0.42) discard;
	if (!grow) { float g = ign(FRAGCOORD.xy); if (g < 1.0 - smoothstep(band.x, band.x + blend, rot.z) || g >= 1.0 - smoothstep(band.y, band.y + blend, rot.z)) discard; }
	vec3 n;
	if (has_n) { vec3 t = texture(nrm, UV).xyz * 2.0 - 1.0; n = normalize(vec3(t.x * rot.x - t.z * rot.y, t.y, t.x * rot.y + t.z * rot.x)); }
	else n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz) * (FRONT_FACING ? 1.0 : 1.0);
	vec3 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, cam = CAMERA_POSITION_WORLD, tt; vec4 ap = aerial(cam, p, tt);
	ALBEDO = leafy(c.rgb * tint, 0.74) * 0.92 * tt; EMISSION = ALBEDO * (lamplight(p, -n) * (0.25 + 0.5 * ao) + through(sunv, ao)); ROUGHNESS = 0.62; SPECULAR = 0.12 * ao; f0_v = 0.022 * ao; METALLIC = 0.0; AO = 0.30 + 0.70 * ao * sqrt(ao); AO_LIGHT_AFFECT = 0.55;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap;
}
