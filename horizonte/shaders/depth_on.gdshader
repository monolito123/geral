shader_type spatial;
render_mode unshaded, shadows_disabled;
// Never seen: a material that reads the depth makes the renderer keep it for the image effects (src/post.gd).
uniform sampler2D d : hint_depth_texture, filter_nearest, repeat_disable;
void fragment() { ALPHA = texture(d, SCREEN_UV).r; }
