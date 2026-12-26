shader_type spatial;
render_mode cull_disabled, unshaded, shadows_disabled;
// Shadows of balconies and fire escapes: the bars of the railing close by, farther away only the platform.
varying vec2 at; varying flat float rail;
void vertex() { VERTEX -= NORMAL * 0.004; at = UV2; rail = UV.y > 23.5 && UV.y < 24.5 ? UV.x : 0.0; if (rail > 0.0 && distance(MAIN_CAM_INV_VIEW_MATRIX[3].xyz, MODEL_MATRIX[3].xyz) > 18.0) VERTEX = vec3(0.0); }
void fragment() { if (rail > 0.0 && at.y > 0.10 && at.y < 1.0 && abs(fract(at.x / rail * 2.0) - 0.5) > 0.10) discard; ALBEDO = vec3(0.0); }
