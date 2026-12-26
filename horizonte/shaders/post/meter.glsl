#[compute]
#version 450
// Brightness of the picture in 32 x 18 fields, for the exposure.
layout(local_size_x = 8, local_size_y = 9) in;
layout(set = 0, binding = 0) uniform sampler2D src;
layout(std430, set = 0, binding = 1) restrict writeonly buffer O { float lum[576]; };
void main() {
	uvec2 id = gl_GlobalInvocationID.xy; float s = 0.0;
	for (int k = 0; k < 4; k++) { vec2 o = vec2(0.25) + 0.5 * vec2(float(k & 1), float(k >> 1)); vec3 c = min(textureLod(src, (vec2(id) + o) / vec2(32.0, 18.0), 0.0).rgb, vec3(1e4)); s += dot(max(c, vec3(0.0)), vec3(0.2126, 0.7152, 0.0722)); }
	lum[id.y * 32u + id.x] = (s == s) ? s * 0.25 : 0.0;
}
