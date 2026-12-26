#[compute]
#version 450
// Averages the 4 x 4 pattern of the occlusion, without crossing edges in depth.
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0) uniform sampler2D src;
layout(rgba8, set = 0, binding = 1) uniform restrict writeonly image2D dst;
layout(push_constant, std430) uniform P { vec2 size; vec2 pad; } p;
float dep(vec4 t) { return t.y + t.z / 255.0; }
void main() {
	ivec2 id = ivec2(gl_GlobalInvocationID.xy); if (id.x >= int(p.size.x) || id.y >= int(p.size.y)) return;
	vec4 c = texelFetch(src, id, 0); float z = dep(c), s = 0.0, w = 0.0; ivec2 m = ivec2(p.size) - 1;
	for (int y = -2; y < 2; y++) for (int x = -2; x < 2; x++) { vec4 t = texelFetch(src, clamp(id + ivec2(x, y), ivec2(0), m), 0); float k = max(1.0 - abs(dep(t) - z) * 220.0, 0.0) + 1e-4; s += t.x * k; w += k; }
	imageStore(dst, id, vec4(s / w, c.yz, 0.0));
}
