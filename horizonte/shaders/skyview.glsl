#[compute]
#version 450
// Sky-view tables after Hillaire (2020). rad = radiance of the whole path, src = mean source function of the air within some thirty kilometres,
// used for aerial perspective: L(d) = src * (1 - T(d)).
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict writeonly image2D rad_img;
layout(rgba16f, set = 0, binding = 1) uniform restrict writeonly image2D src_img;
layout(set = 0, binding = 2) uniform sampler2D trans_lut;
layout(set = 0, binding = 3) uniform sampler2D ms_lut;
layout(push_constant, std430) uniform P { vec4 sun; vec4 a; vec4 deck; } p;   // sun.xyz direction, sun.w camera height km; a.x energy, a.y haze, a.z moon energy, a.w share of closed clouds; deck: their radiance from below, storm

const float RG = 6360.0, RT = 6460.0, PI = 3.14159265;
const vec3 RAY = vec3(5.802e-3, 13.558e-3, 33.1e-3), OZO = vec3(0.650e-3, 1.881e-3, 0.085e-3);
const float MIE_S = 3.996e-3, MIE_E = 4.44e-3;

vec2 luv(float h, float mu) { return vec2(0.5 + 0.5 * sign(mu) * sqrt(abs(mu)), sqrt(clamp(h, 0.0, 100.0) / 100.0)); }
vec3 trans(float h, float mu) { vec2 u = luv(h, mu); return textureLod(trans_lut, u * vec2(255.0 / 256.0, 63.0 / 64.0) + vec2(0.5 / 256.0, 0.5 / 64.0), 0.0).rgb; }
vec3 multi(float h, float mu) { vec2 u = luv(h, mu); return textureLod(ms_lut, u * (31.0 / 32.0) + 0.5 / 32.0, 0.0).rgb; }
float ray_ph(float c) { return 3.0 / (16.0 * PI) * (1.0 + c * c); }
float mie_ph(float c) { const float g = 0.8, g2 = g * g; return 3.0 / (8.0 * PI) * (1.0 - g2) * (1.0 + c * c) / ((2.0 + g2) * pow(1.0 + g2 - 2.0 * g * c, 1.5)); }

void main() {
	ivec2 sz = imageSize(rad_img), id = ivec2(gl_GlobalInvocationID.xy);
	if (id.x >= sz.x || id.y >= sz.y) return;
	vec2 uv = (vec2(id) + 0.5) / vec2(sz);
	float az = uv.x * PI, y = uv.y * 2.0 - 1.0;
	float h0 = max(p.sun.w, 0.002), r0 = RG + h0;
	float hor = -acos(RG / r0);                                   // true horizon dips as the camera climbs
	float el = y >= 0.0 ? hor + y * y * (PI * 0.5 - hor) : hor - y * y * (PI * 0.5 + hor);
	vec3 s = p.sun.xyz; float sl = length(s.xz);
	vec3 sd = vec3(sl, s.y, 0.0);
	vec3 d = vec3(cos(el) * cos(az), sin(el), cos(el) * sin(az));
	float b = r0 * d.y, disc = b * b - r0 * r0 + RG * RG;
	bool hit = y < 0.0;
	float dist = hit ? max(-b - sqrt(max(disc, 0.0)), 0.01) : -b + sqrt(b * b - r0 * r0 + RT * RT);
	float c = dot(d, sd), pr = ray_ph(c), pm = mie_ph(c), pr2 = ray_ph(-c), pm2 = mie_ph(-c);
	vec3 L = vec3(0.0), T = vec3(1.0), Ln = vec3(0.0), Dn = vec3(1e-6); float t = 0.0; const int N = 28;
	for (int i = 0; i < N; i++) {
		float k = (float(i) + 1.0) / float(N), t1 = dist * k * k, dt = t1 - t, tm = t + dt * 0.5; t = t1;
		vec3 q = vec3(d.x * tm, r0 + d.y * tm, d.z * tm); float r = length(q), h = max(r - RG, 0.0);
		float mu = dot(q, sd) / r;
		float dr = exp(-h / 8.0), dm = exp(-h / 1.2) * p.a.y, doz = max(0.0, 1.0 - abs(h - 25.0) / 15.0);
		vec3 sr = RAY * dr; float sm = MIE_S * dm; vec3 ext = sr + MIE_E * dm + OZO * doz;
		vec3 st = exp(-ext * dt);
		float shadow = smoothstep(-0.012, 0.004, mu + sqrt(max(0.0, 1.0 - (RG / r) * (RG / r))));
		vec3 S = p.a.x * (shadow * trans(h, mu) * (sr * pr + sm * pm) + multi(h, mu) * (sr + sm));
		S += p.a.z * trans(h, -mu) * step(0.0, -mu) * (sr * pr2 + sm * pm2) ;       // moonlight from the opposite side
		S += (sr + sm) * vec3(0.55, 0.75, 1.0) * 6.0e-5;                                   // airglow, so nights are never pure black
		vec3 g = T * (S - S * st) / max(ext, vec3(1e-7)); float near = exp(-tm / 30.0); L += g; Ln += g * near; Dn += (T - T * st) * near; T *= st;
	}
	// under closed clouds the air is lit by the grey deck: brighter towards the horizon and a little towards the sun
	vec3 G = p.deck.rgb * (0.82 + 0.45 * exp(-abs(el) * 5.0) * (0.4 + 0.6 * p.deck.w)) * (1.0 + 0.22 * max(c, 0.0) * max(c, 0.0)) * (hit ? 0.88 : 1.0);
	imageStore(rad_img, id, vec4(mix(L, G, p.a.w), dot(T, vec3(0.3333)) * (1.0 - p.a.w)));
	imageStore(src_img, id, vec4(mix(Ln / Dn, G, p.a.w), 1.0));
}
