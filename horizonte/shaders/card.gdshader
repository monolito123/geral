shader_type canvas_item;
uniform sampler2D pic : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 size = vec2(280.0, 260.0);
void fragment() {
	vec2 ts = vec2(textureSize(pic, 0)); float a = size.x / size.y, b = ts.x / ts.y; vec2 u = UV - 0.5; if (a > b) u.y *= b / a; else u.x *= a / b;
	vec3 c = texture(pic, u + 0.5).rgb; c *= mix(1.0, 0.16, smoothstep(0.45, 1.0, UV.y)); vec2 q = abs((UV - 0.5) * size) - size * 0.5 + 16.0; float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 16.0; COLOR = vec4(c, clamp(0.5 - d, 0.0, 1.0));
}
