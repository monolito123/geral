shader_type canvas_item;
// The map: satellite colours, relief shading, water, roads. centre and span in metres; turn: heading at the top.
global uniform sampler2D w_macro_y : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_macro_c : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_normal : filter_linear_mipmap, repeat_disable;
global uniform sampler2D w_height : filter_nearest, repeat_disable;
global uniform sampler2D w_paved : filter_linear, repeat_disable;
uniform sampler2D plan : filter_linear_mipmap, repeat_disable, hint_default_transparent;   // the city, 2 m per texel
uniform vec2 centre = vec2(0.0);
uniform vec2 span = vec2(32000.0, 18000.0);
uniform float turn = 0.0;
uniform float round_ = 0.0;                    // 1: circular
uniform float edge = 0.0;                      // width of the bright rim, share of the radius
void fragment() {
	vec2 q = UV - 0.5; float c = cos(turn), s = sin(turn); vec2 p = q * span, w = centre + vec2(p.x * c - p.y * s, p.x * s + p.y * c), u = (w + 16384.0) / 32768.0; float inn = step(0.0, u.x) * step(u.x, 1.0) * step(0.0, u.y) * step(u.y, 1.0);
	float y = texture(w_macro_y, u).r; vec3 k = texture(w_macro_c, u).rgb; float co = k.r - 0.502, cg = k.g - 0.502, t = y - cg; vec3 col = clamp(vec3(t + co, y + cg, t - co), 0.0, 1.0);
	vec2 n = texture(w_normal, u).rg * 2.0 - 1.0; float sh = clamp(1.0 + (n.x * 0.8 + n.y * 0.8) * 0.9, 0.35, 1.7); vec2 hv = texture(w_height, u).rg; float h = (hv.r * 255.0 + hv.g * 65280.0) * 2816.0 / 65535.0 - 256.0; vec3 sea = mix(vec3(0.16, 0.34, 0.46), vec3(0.06, 0.15, 0.26), smoothstep(0.0, 40.0, -h)); col = pow(col, vec3(0.86)) * sh * 1.05;
	col = mix(sea, col, inn * smoothstep(-1.5, 0.5, h));
	float px = length(vec2(dFdx(w.x), dFdy(w.x))), pv = texture(w_paved, u).r * 32.0, r = clamp(px * 1.1, 0.6, 9.6); col = mix(col, vec3(0.93, 0.89, 0.80), (1.0 - smoothstep(r, r + min(px, 5.0), pv)) * inn * smoothstep(60.0, 30.0, px) * 0.92);
	vec4 pl = texture(plan, (w - vec2(-3760.0, 9720.0)) / vec2(3584.0, 2816.0)); vec2 ins = step(vec2(-3760.0, 9720.0), w) * step(w, vec2(-176.0, 12536.0)); col = mix(col, pl.rgb * 0.92, pl.a * ins.x * ins.y); COLOR = vec4(pow(col, vec3(2.2)), 1.0);
	if (round_ > 0.5) { float r = length(q) * 2.0, f = fwidth(r); COLOR.rgb = mix(COLOR.rgb, vec3(0.85), smoothstep(1.0 - edge - f, 1.0 - edge, r) * 0.8); COLOR.a = 1.0 - smoothstep(1.0 - f, 1.0, r); }
}
