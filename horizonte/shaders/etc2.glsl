#[compute]
#version 450
// Packs square RGBA8 mip chains into ETC2 blocks while the world loads. mode 0: colour and alpha (ETC2 RGBA8), mode 1: two channels (EAC RG11).
layout(local_size_x = 64) in;
layout(std430, set = 0, binding = 0) restrict readonly buffer A { uint px[]; };
layout(std430, set = 0, binding = 1) restrict writeonly buffer O { uint bl[]; };
layout(push_constant, std430) uniform P { int n; int mode; int total; int pad; } p;
const ivec2 MOD[8] = ivec2[](ivec2(2, 8), ivec2(5, 17), ivec2(9, 29), ivec2(13, 42), ivec2(18, 60), ivec2(24, 80), ivec2(33, 106), ivec2(47, 183));
const int EAC[128] = int[](-3, -6, -9, -15, 2, 5, 8, 14, -3, -7, -10, -13, 2, 6, 9, 12, -2, -5, -8, -13, 1, 4, 7, 12, -2, -4, -6, -13, 1, 3, 5, 12,
	-3, -6, -8, -12, 2, 5, 7, 11, -3, -7, -9, -11, 2, 6, 8, 10, -4, -7, -8, -11, 3, 6, 7, 10, -3, -5, -8, -11, 2, 4, 7, 10,
	-2, -6, -8, -10, 1, 5, 7, 9, -2, -5, -8, -10, 1, 4, 7, 9, -2, -4, -8, -10, 1, 3, 7, 9, -2, -5, -7, -10, 1, 4, 6, 9,
	-3, -4, -7, -10, 2, 3, 6, 9, -1, -2, -3, -10, 0, 1, 2, 9, -4, -6, -8, -9, 3, 5, 7, 8, -3, -5, -7, -9, 2, 4, 6, 8);
const int PICK[6] = int[](0, 2, 5, 8, 12, 14);  // six of the sixteen tables are enough
uint raw[16];                                  // the sixteen pixels, column by column as the format counts them
uint swap(uint v) { return (v >> 24) | ((v >> 8) & 0xff00u) | ((v << 8) & 0xff0000u) | (v << 24); }
ivec3 col(int k) { uint v = raw[k]; return ivec3(v & 255u, (v >> 8) & 255u, (v >> 16) & 255u); }
bool second(int k, int flip) { return flip == 0 ? k >= 8 : (k & 3) >= 2; }
// best table for one half of the block: error, table, and the two selector bits of each pixel
void half_block(ivec3 base, bool part, int flip, out int err, out int tab, out uint sel) {
	err = 0x7fffffff; tab = 0; sel = 0u; int dev = 0; for (int k = 0; k < 16; k++) if (second(k, flip) == part) { ivec3 d = col(k) - base; dev = max(dev, abs((d.r * 3 + d.g * 6 + d.b) / 10)); }
	int t0 = 0; while (t0 < 7 && MOD[t0].y < dev) t0++;                  // only the tables whose reach fits
	for (int t = max(t0 - 2, 0); t <= t0; t++) {
		int e = 0; uint s = 0u;
		for (int k = 0; k < 16; k++) {
			if (second(k, flip) != part) continue;
			ivec3 c = col(k), d = c - base; int l = (d.r * 3 + d.g * 6 + d.b) / 10, a = abs(l); bool big = a * 2 > MOD[t].x + MOD[t].y; int m = big ? MOD[t].y : MOD[t].x; if (l < 0) m = -m;
			ivec3 q = clamp(base + m, ivec3(0), ivec3(255)) - c; e += q.r * q.r * 3 + q.g * q.g * 6 + q.b * q.b;
			if (big) s |= 1u << k; if (l < 0) s |= 65536u << k;
		}
		if (e < err) { err = e; tab = t; sel = s; }
	}
}
uvec2 colour() {
	int best = 0x7fffffff; uvec2 o = uvec2(0u);
	for (int flip = 0; flip < 2; flip++) {
		vec3 m0 = vec3(0.0), m1 = vec3(0.0); for (int k = 0; k < 16; k++) { if (second(k, flip)) m1 += vec3(col(k)); else m0 += vec3(col(k)); } m0 /= 8.0; m1 /= 8.0;
		ivec3 a = ivec3(m0 * 31.0 / 255.0 + 0.5), b = ivec3(m1 * 31.0 / 255.0 + 0.5), d = b - a; bool diff = all(greaterThanEqual(d, ivec3(-4))) && all(lessThanEqual(d, ivec3(3))); ivec3 A, B;
		if (diff) { A = (a << 3) | (a >> 2); B = (b << 3) | (b >> 2); } else { a = ivec3(m0 * 15.0 / 255.0 + 0.5); b = ivec3(m1 * 15.0 / 255.0 + 0.5); A = a * 17; B = b * 17; }
		int e0, e1, t0, t1; uint s0, s1; half_block(A, false, flip, e0, t0, s0); half_block(B, true, flip, e1, t1, s1);
		if (e0 + e1 < best) {
			best = e0 + e1; uint h = diff ? uint((a.r << 27) | ((d.r & 7) << 24) | (a.g << 19) | ((d.g & 7) << 16) | (a.b << 11) | ((d.b & 7) << 8)) : uint((a.r << 28) | (b.r << 24) | (a.g << 20) | (b.g << 16) | (a.b << 12) | (b.b << 8));
			o = uvec2(h | uint((t0 << 5) | (t1 << 2) | (diff ? 2 : 0) | flip), s0 | s1);
		}
	}
	return uvec2(swap(o.x), swap(o.y));
}
uvec2 single(int shift) {
	int v[16], mn = 255, mx = 0; for (int k = 0; k < 16; k++) { v[k] = int((raw[k] >> shift) & 255u); mn = min(mn, v[k]); mx = max(mx, v[k]); }
	int best = 0x7fffffff, bt = 13, bm = 1, bb = mn;
	for (int j = 0; j < 6; j++) {
		int t = PICK[j], lo = EAC[t * 8 + 3], hi = EAC[t * 8 + 7], m = clamp((mx - mn + (hi - lo) / 2) / (hi - lo), 1, 15); {
			int b = clamp((mn + mx - (lo + hi) * m + 1) / 2, 0, 255), e = 0;
			for (int k = 0; k < 16; k++) { int z = 65535; for (int i = 0; i < 8; i++) { int q = clamp(b + EAC[t * 8 + i] * m, 0, 255) - v[k]; z = min(z, q * q); } e += z; }
			if (e < best) { best = e; bt = t; bm = m; bb = b; }
		}
	}
	uint h = uint((bb << 24) | (bm << 20) | (bt << 16)), l = 0u;
	for (int k = 0; k < 16; k++) {
		int z = 65535; uint s = 0u; for (int i = 0; i < 8; i++) { int q = clamp(bb + EAC[bt * 8 + i] * bm, 0, 255) - v[k]; if (q * q < z) { z = q * q; s = uint(i); } }
		int pos = 45 - 3 * k; if (pos >= 32) h |= s << (pos - 32); else if (pos == 30) { h |= s >> 2; l |= s << 30; } else l |= s << pos;
	}
	return uvec2(swap(h), swap(l));
}
void main() {
	int id = int(gl_GlobalInvocationID.x), b = id, s = p.n, off = 0; if (id >= p.total) return;
	for (;;) { int w = (s + 3) / 4; if (b < w * w || s == 1) break; b -= w * w; off += s * s; s = max(s / 2, 1); }
	int w = (s + 3) / 4, bx = b % w, by = b / w;
	for (int x = 0; x < 4; x++) for (int y = 0; y < 4; y++) raw[x * 4 + y] = px[off + min(by * 4 + y, s - 1) * s + min(bx * 4 + x, s - 1)];
	uvec2 a = p.mode == 0 ? single(24) : single(0), c = p.mode == 0 ? colour() : single(8);
	bl[id * 4] = a.x; bl[id * 4 + 1] = a.y; bl[id * 4 + 2] = c.x; bl[id * 4 + 3] = c.y;
}
