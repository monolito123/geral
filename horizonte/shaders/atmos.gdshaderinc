// Shared by every material: one atmosphere, one sun, one set of mountain and cloud shadows.
global uniform vec3 sun_dir;                 // towards the main light (sun, or moon at night)
global uniform vec3 sun_az;                  // towards the sun, for the sky tables
global uniform vec4 atm;                     // haze, mist density, mist height scale, mist base
global uniform vec3 sun_rad;                 // radiance of a white surface facing the light
global uniform sampler2D sky_src : filter_linear, repeat_disable;
global uniform sampler2D horizon_a : filter_linear, repeat_disable;
global uniform sampler2D horizon_b : filter_linear, repeat_disable;
global uniform vec4 horizon_w;
global uniform sampler2D cloud_shadow : filter_linear_mipmap, repeat_enable;
global uniform vec4 cloud_off;               // xy drift, z coverage, w strength
const vec3 BETA_R = vec3(5.802e-6, 13.558e-6, 33.1e-6);
const float BETA_M = 4.44e-6;

vec2 sky_uv(vec3 d, float cam_h) {
	float hor = -sqrt(max(cam_h, 2.0) * 2.0 / 6360000.0);
	float el = asin(clamp(d.y, -1.0, 1.0)) - hor;
	float y = 0.5 + 0.5 * sign(el) * sqrt(min(abs(el) / (1.5707963 - sign(el) * hor), 1.0));
	vec2 a = normalize(d.xz + vec2(1e-5, 0.0)), b = normalize(sun_az.xz + vec2(1e-5, 0.0));
	return vec2(clamp(acos(clamp(dot(a, b), -1.0, 1.0)) / 3.14159265, 0.004, 0.996), clamp(y, 0.004, 0.996));
}
float path(float h0, float h1, float hs, float d) {
	float a = exp(-max(h0, 0.0) / hs), dh = h1 - h0;
	return abs(dh) < 2.0 ? a * d : d * hs * (a - exp(-max(h1, 0.0) / hs)) / dh;
}
// rgb = light scattered in, a = 1 - transmittance; tint corrects the surface colour for red-ward extinction
// light coming out of thick mist: scattered many times, so the glare around the sun is wide and soft
vec3 mist_light(vec3 J) { float g = dot(J, vec3(0.3, 0.6, 0.1)), m = 3.2 * dot(textureLod(sky_src, vec2(0.45, 0.66), 0.0).rgb, vec3(0.3, 0.6, 0.1)) + 1e-6; return mix(J, vec3(g) * vec3(1.02, 1.0, 0.98), 0.55) * m * (1.0 - exp(-g / m)) / max(g, 1e-6); }
vec4 aerial(vec3 cam, vec3 p, out vec3 tint) {
	vec3 v = p - cam; float d = length(v); vec3 dir = v / max(d, 0.01);
	vec3 tau = BETA_R * path(cam.y, p.y, 8000.0, d) + BETA_M * atm.x * path(cam.y, p.y, 1200.0, d);
	float mist = atm.y * path(cam.y - atm.w, p.y - atm.w, atm.z, d);
	vec3 T = exp(-tau - mist);
	vec3 J = textureLod(sky_src, sky_uv(vec3(dir.x, max(dir.y, -0.06), dir.z), cam.y), 0.0).rgb;
	vec3 L = J * (1.0 - exp(-tau)); if (mist > 1e-4) L = L * exp(-mist) + mist_light(textureLod(sky_src, sky_uv(vec3(dir.x, max(dir.y, 0.012), dir.z), cam.y), 0.0).rgb) * (1.0 - exp(-mist));      // mist glows like the sky just above the horizon
	float a = 1.0 - dot(T, vec3(0.3333));
	tint = T / max(1.0 - a, 1e-3);
	return vec4(L / max(a, 1e-4), a);
}
// how much of the sun disc clears the distant relief
float terrain_sun(vec2 wuv) {
	vec4 h = vec4(textureLod(horizon_a, wuv, 0.0).rgb, textureLod(horizon_b, wuv, 0.0).r);
	float t = dot(h * h, horizon_w) * 0.7853982;
	float e = asin(clamp(sun_dir.y, -1.0, 1.0));
	return smoothstep(-0.012, 0.012, e - t);
}
float clouds_sun(vec3 p) {
	vec2 q = p.xz + sun_dir.xz / max(sun_dir.y, 0.12) * (3600.0 - p.y);
	float c = textureLod(cloud_shadow, (q + cloud_off.xy) / 26000.0, 1.0).r * 0.72 + textureLod(cloud_shadow, (q + cloud_off.xy * 1.2) / 7300.0, 1.0).g * 0.28;
	return 1.0 - cloud_off.w * smoothstep(1.0 - cloud_off.z - 0.10, 1.0 - cloud_off.z + 0.16, c);
}
vec2 world_uv(vec2 xz) { return (xz / 8.0 + 2048.5) / 4096.0; }
