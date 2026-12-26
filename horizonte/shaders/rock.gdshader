shader_type spatial;
render_mode world_vertex_coords, cull_back, diffuse_lambert, specular_schlick_ggx;
#include "flora.gdshaderinc"
#include "light.gdshaderinc"
// Boulders and outcrops in the rock of the terrain itself, mapped from two sides, with moss or sand on top.
global uniform sampler2D w_control : filter_linear_mipmap, repeat_disable;
global uniform float wet;
uniform sampler2DArray g_alb : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray g_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
#include "ground.gdshaderinc"
uniform vec4 g_mean[16];
uniform vec2 band = vec2(-10.0, 170.0);
varying flat vec4 rock; varying flat vec3 col; varying flat vec3 topc; varying vec3 wp; varying float up; varying float ao;
void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz, cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz; float d = distance(cam, o); VERTEX = o + (VERTEX - o) * (1.0 - smoothstep(band.y * 0.85, band.y, d)); wp = VERTEX; up = VERTEX.y - o.y; ao = COLOR.r; NORMAL = normalize(NORMAL);
	vec2 u = world_uv(o.xz); vec4 ctl = textureLod(w_control, u, 0.0), veg = textureLod(w_veg, u, 0.0); float dry = smoothstep(0.2, 0.5, ctl.b); vec3 m = macro_at(o.xz, 1.0);
	int l = dry > 0.5 ? 7 : 2; col = (dry > 0.5 ? mix(vec3(0.30, 0.155, 0.090), m, 0.6) : vec3(0.150, 0.142, 0.130)) / g_mean[l].rgb * (0.82 + 0.4 * fract(o.x * 1.37)); topc = dry > 0.5 ? m * 1.1 : vec3(0.050, 0.068, 0.022); rock = vec4(float(l), g_mean[l].w * 2.6, dry > 0.5 ? 0.5 : (1.0 - smoothstep(1300.0, 1900.0, o.y)) * (0.35 + 0.65 * max(veg.r, veg.g)), 0.0);
	sunv = terrain_sun(u) * clouds_sun(o); trans_k = 0.0;
}
void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz), a = abs(n); vec3 q = wp * rock.y, dx = dFdx(q), dy = dFdy(q);
	// the two projections that matter most
	ivec3 mx = (a.x > a.y && a.x > a.z) ? ivec3(0, 1, 2) : ((a.y > a.z) ? ivec3(1, 2, 0) : ivec3(2, 0, 1)); vec2 u1 = mx.x == 0 ? q.zy : (mx.x == 1 ? q.xz : q.xy); vec2 x1 = mx.x == 0 ? dx.zy : (mx.x == 1 ? dx.xz : dx.xy), y1 = mx.x == 0 ? dy.zy : (mx.x == 1 ? dy.xz : dy.xy);
	int md = (a.x > a.y) != (a.x > a.z) ? 0 : ((a.y > a.x) != (a.y > a.z) ? 1 : 2); vec2 u2 = md == 0 ? q.zy : (md == 1 ? q.xz : q.xy); vec2 x2 = md == 0 ? dx.zy : (md == 1 ? dx.xz : dx.xy), y2 = md == 0 ? dy.zy : (md == 1 ? dy.xz : dy.xy);
	float am = max(a.x, max(a.y, a.z)), an = min(a.x, min(a.y, a.z)), ad = a.x + a.y + a.z - am - an; vec2 w = clamp((vec2(am, ad) - 0.5773) / (1.0 - 0.5773), 0.0, 1.0); w = pow(w, vec2(0.6)) + 1e-3; w /= w.x + w.y;
	vec4 c = textureGrad(g_alb, vec3(u1, rock.x), x1, y1) * w.x + textureGrad(g_alb, vec3(u2, rock.x), x2, y2) * w.y, t1 = textureGrad(g_nrm, vec3(u1, rock.x), x1, y1), t2 = textureGrad(g_nrm, vec3(u2, rock.x), x2, y2);
	vec2 b1 = t1.xy * 2.0 - 1.0, b2 = t2.xy * 2.0 - 1.0; vec3 dn = (mx.x == 0 ? vec3(0.0, b1.y, b1.x) : (mx.x == 1 ? vec3(b1.x, 0.0, b1.y) : vec3(b1.x, b1.y, 0.0))) * w.x + (md == 0 ? vec3(0.0, b2.y, b2.x) : (md == 1 ? vec3(b2.x, 0.0, b2.y) : vec3(b2.x, b2.y, 0.0))) * w.y;
	n = normalize(n + dn * 0.9); vec2 rm = cavity(c.a, int(rock.x + 0.5)); float moss = smoothstep(0.45, 0.85, n.y + (c.a - 0.5) * 0.7) * rock.z; vec3 alb = mix(c.rgb * col, topc * (0.6 + 0.8 * c.a), moss * 0.8);
	vec3 tt; vec4 ap = aerial(CAMERA_POSITION_WORLD, wp, tt); float foot = smoothstep(-0.1, 0.8, up); float wt = wet * 0.6; ALBEDO = alb * tt * (1.0 - 0.35 * wt); ROUGHNESS = mix(rm.y, 0.35, wt); SPECULAR = 0.35; f0_v = 0.03; METALLIC = 0.0; AO = rm.x * ao * mix(0.4, 1.0, foot); AO_LIGHT_AFFECT = 0.35; NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz); FOG = ap;
}
