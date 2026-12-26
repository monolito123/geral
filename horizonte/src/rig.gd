class_name Rig
extends RefCounted
## Movement data shared by everybody of one sex: 23 bones, clips as quaternions, forward kinematics, two-bone inverse kinematics.
const DIR := "res://data/ppl/"; const N := 23
enum { ROOT, PELVIS, SPINE, SPINE1, SPINE2, NECK, HEAD, L_CLAV, L_ARM, L_FORE, L_HAND, L_THIGH, L_CALF, L_FOOT, L_TOE, R_CLAV, R_ARM, R_FORE, R_HAND, R_THIGH, R_CALF, R_FOOT, R_TOE }
static var _all := {}
var parent := PackedInt32Array(); var rest: Array[Transform3D] = []; var bind: Array[Transform3D] = []; var inv: Array[Transform3D] = []; var clips := {}; var names: Array = []; var q := PackedVector4Array(); var root := PackedVector3Array()

static func of(sex: String) -> Rig:
	if not _all.has(sex): _all[sex] = Rig.new(sex)
	return _all[sex]

func _init(sex: String) -> void:
	var j: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "anim_%s.json" % sex)); var b := FileAccess.get_file_as_bytes(DIR + "anim_%s.bin" % sex); var frames := int(j.frames); clips = j.clips; names = clips.keys()
	for i in N:
		parent.append(int(j.parent[i])); var m: Array = j.rest[i]; var t := Transform3D(Basis(Vector3(m[0], m[4], m[8]), Vector3(m[1], m[5], m[9]), Vector3(m[2], m[6], m[10])), Vector3(m[3], m[7], m[11])); rest.append(t); bind.append(t if parent[i] < 0 else bind[parent[i]] * t); inv.append(bind[i].affine_inverse())
	q.resize(frames * N); root.resize(frames); var o := 0; var k := 1.0 / 32767.0
	for f in frames:
		for i in N: q[f * N + i] = Vector4(b.decode_s16(o) * k, b.decode_s16(o + 2) * k, b.decode_s16(o + 4) * k, b.decode_s16(o + 6) * k); o += 8
		root[f] = Vector3(b.decode_s16(o), b.decode_s16(o + 2), b.decode_s16(o + 4)) / 8192.0; o += 6

## local rotations and root position of a clip at a phase of 0..1, added with a weight
func sample(clip: String, phase: float, out: Array[Quaternion]) -> Vector3:
	var c: Dictionary = clips[clip]; var n := int(c.n); var x := fposmod(phase, 1.0) * n; var f0 := int(x) % n; var f1 := (f0 + 1) % n; var t := x - floorf(x); var a := (int(c.at) + f0) * N; var b := (int(c.at) + f1) * N
	for i in N: var p := q[a + i]; var r := q[b + i]; out[i] = Quaternion(p.x, p.y, p.z, p.w).slerp(Quaternion(r.x, r.y, r.z, r.w), t)
	return root[int(c.at) + f0].lerp(root[int(c.at) + f1], t)
func length(clip: String) -> float: return clips[clip].n / float(clips[clip].fps)

func fk(l: Array[Quaternion], at: Vector3, g: Array[Transform3D], from := 0, to := N) -> void:
	for i in range(from, to):
		if i == 0: g[0] = Transform3D(Basis(l[0]), at)
		else: g[i] = g[parent[i]] * Transform3D(Basis(l[i]), rest[i].origin)
## turns bone i and everything below it by a rotation given in body space
func bend(g: Array[Transform3D], i: int, r: Basis) -> void:
	var o := g[i].origin; g[i].basis = r * g[i].basis
	for k in range(i + 1, N):
		var p := k
		while p > i: p = parent[p]
		if p == i: g[k] = Transform3D(r * g[k].basis, o + r * (g[k].origin - o))
## moves the end of a limb (a → a+1 → a+2) to a point; the middle joint leans towards the pole
func reach(g: Array[Transform3D], a: int, target: Vector3, pole: Vector3, w := 1.0) -> void:
	var A := g[a].origin; var B := g[a + 1].origin; var C := g[a + 2].origin; var T := C.lerp(target, w); var l1 := A.distance_to(B); var l2 := B.distance_to(C); var d := T - A; var L := clampf(d.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.002); d = d.normalized(); var x := (l1 * l1 - l2 * l2 + L * L) / (2.0 * L); var h := sqrt(maxf(l1 * l1 - x * x, 0.0)); var side := pole - d * pole.dot(d)
	if side.length_squared() < 1e-6: side = B - A - d * (B - A).dot(d)
	var e := A + d * x + side.normalized() * h; bend(g, a, _arc(B - A, e - A)); bend(g, a + 1, _arc(g[a + 2].origin - g[a + 1].origin, A + d * L - g[a + 1].origin))
static func _arc(a: Vector3, b: Vector3) -> Basis:
	a = a.normalized(); b = b.normalized(); return Basis(Quaternion(a, b)) if a.dot(b) > -0.9999 else Basis.IDENTITY

func rows(g: Array[Transform3D], out: PackedVector4Array, o := 0) -> void:
	for i in N: var m := g[i] * inv[i]; var b := m.basis; out[o] = Vector4(b.x.x, b.y.x, b.z.x, m.origin.x); out[o + 1] = Vector4(b.x.y, b.y.y, b.z.y, m.origin.y); out[o + 2] = Vector4(b.x.z, b.y.z, b.z.z, m.origin.z); o += 3
## all frames as a texture for the crowd
func table() -> ImageTexture:
	var g: Array[Transform3D] = []; g.resize(N); var l: Array[Quaternion] = []; l.resize(N); var n := root.size(); var v := PackedVector4Array(); v.resize(n * N * 3)
	for f in n:
		for i in N: var p := q[f * N + i]; l[i] = Quaternion(p.x, p.y, p.z, p.w).normalized()
		fk(l, root[f], g); rows(g, v, f * N * 3)
	var im := Image.create_from_data(N * 3, n, false, Image.FORMAT_RGBAF, v.to_byte_array()); im.convert(Image.FORMAT_RGBAH); return ImageTexture.create_from_image(im)
func table_clips() -> PackedVector4Array:
	var a := PackedVector4Array()
	for k: String in names: a.append(Vector4(clips[k].at, clips[k].n, clips[k].fps, clips[k].speed))
	a.resize(12); return a
