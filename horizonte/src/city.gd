class_name City
extends Node3D
## Streets, blocks and buildings from data/city: everything is instanced, and only what is near gets its mouldings.
const STREET := 9.25
const WALK := 0.15
const CH := 430.0
const OX := -3760.0
const OZ := 9720.0
const OLD := ["S1B1", "S1B2", "S1B3", "S1B4", "S2B1", "S2B2", "S2B3", "S3B1", "S4B1", "S5B1"]
var cells: PackedFloat32Array                   # x0 x1 z0 z1 hw[4] kind special outside-mask radius
var blds: PackedFloat32Array                    # x z w d h base style rot tint seed shape
var olds: PackedFloat32Array                    # type x z rot scale tint
var n_cells := 0
var dims := {}
var q := 2
var _chunks := []                               # {box, near: [MultiMeshInstance3D], far: [...], on}
var _old_near := []; var _old_far: ShaderMaterial; var _old_buf := []; var _old_at := Vector3(1e8, 0, 0); var _old_fwd := Vector3.ZERO
var _last := Vector3(1e9, 0, 0)
var _near := 260.0
var _old_r := 75.0
var st := Statics.new()
var _low: PackedByteArray                      # mean roof height, 32 m per value

static func inside(x: float, z: float) -> bool: return x > -3720.0 and x < -250.0 and z > 9760.0 and z < 12500.0

func setup(quality: int, flora: Flora = null) -> void:
	q = quality; _near = [130.0, 200.0, 300.0, 430.0][q]; _old_r = [34.0, 46.0, 62.0, 90.0][q]
	cells = World.bytes("res://data/city/cells.bin").to_float32_array(); blds = World.bytes("res://data/city/buildings.bin").to_float32_array(); olds = World.bytes("res://data/city/old.bin").to_float32_array(); n_cells = cells.size() / 12; dims = JSON.parse_string(FileAccess.get_file_as_string("res://data/city/old.json"))
	World._set_global(&"w_yards", World._tex(World.gray("res://data/city/yards.webp"))); World._set_global(&"w_lamp", ImageTexture.create_from_image(World.gray("res://data/city/lamps.webp"))); _roof_map(); _ground(); _buildings(); _old_town(); _collide()
	if flora: _trees(flora)

## heights of the roofs seen from above, for far shadows and sky occlusion
func _roof_map() -> void:
	var im := Image.create_empty(1792, 1408, false, Image.FORMAT_L8)
	for i in range(0, blds.size(), 11):
		var sw := int(blds[i + 7]) % 2 == 1; var w := blds[i + 3] if sw else blds[i + 2]; var d := blds[i + 2] if sw else blds[i + 3]; var h := minf((blds[i + 4] + blds[i + 5]) / 255.0, 1.0); _rect(im, blds[i] - w * 0.5, blds[i + 1] - d * 0.5, w, d, h)
	for i in range(0, olds.size(), 6):
		var t: Dictionary = dims[OLD[int(olds[i])]]; var b := _old_basis(i); var a := b * Vector3(t.lo[0], 0, t.lo[2]); var c := b * Vector3(t.hi[0], 0, 0); var x := olds[i + 1]; var z := olds[i + 2]; _rect(im, x + minf(a.x, c.x), z + minf(a.z, c.z), absf(a.x - c.x), absf(a.z - c.z), (t.hi[1] - 2.5) / 255.0)
	im.generate_mipmaps(); var o := im.get_mipmap_offset(4); _low = im.get_data().slice(o, o + 112 * 88); World._set_global(&"w_city", ImageTexture.create_from_image(im))

## 1 under an open sky, about 0.35 at the bottom of a street canyon
func openness(p: Vector3) -> float:
	var u := (p.x - OX) / 32.0 - 0.5; var v := (p.z - OZ) / 32.0 - 0.5
	if u < 0.0 or v < 0.0 or u >= 111.0 or v >= 87.0: return 1.0
	var i := int(u); var j := int(v); var f := u - i; var g := v - j; var h := lerpf(lerpf(_low[j * 112 + i], _low[j * 112 + i + 1], f), lerpf(_low[j * 112 + 112 + i], _low[j * 112 + 113 + i], f), g); return 1.0 - 0.65 * smoothstep(-2.0, 26.0, h - (p.y - STREET))

func _rect(im: Image, x: float, z: float, w: float, d: float, h: float) -> void:
	var a := roundi((x - OX) * 0.5); var b := roundi((z - OZ) * 0.5); im.fill_rect(Rect2i(a, b, maxi(roundi((x + w - OX) * 0.5) - a, 1), maxi(roundi((z + d - OZ) * 0.5) - b, 1)), Color(h, h, h))

func _old_basis(i: int) -> Basis: return Basis(Vector3.UP, olds[i + 3] * PI * 0.5) * Basis.from_scale(Vector3(olds[i + 4], 1, 1))

static func _outline(x0: float, x1: float, z0: float, z1: float, r: float, seg := 5) -> PackedVector2Array:
	var o := PackedVector2Array(); var c := [Vector2(x1 - r, z1 - r), Vector2(x0 + r, z1 - r), Vector2(x0 + r, z0 + r), Vector2(x1 - r, z0 + r)]
	for k in 4:
		for i in seg + 1: var a := (k + float(i) / seg) * PI * 0.5; o.append(c[k] + Vector2(cos(a), sin(a)) * r)
	return o

func _ground() -> void:
	var mt := Surf.mat("city_ground"); mt.set_shader_parameter("g_alb", World.ground.alb); mt.set_shader_parameter("g_nrm", World.ground.nrm); mt.set_shader_parameter("g_mean", World.ground.mean); mt.set_shader_parameter("covers", Tex.load2d("res://data/city/covers_a.ktx2", 0)); mt.set_shader_parameter("covers_n", Tex.load2d("res://data/city/covers_n.ktx2", 0)); Wet.pair(mt, "city_wet", q); var bs := {}
	for i in n_cells:
		var k := i * 12; var c := Vector4(cells[k], cells[k + 1], cells[k + 2], cells[k + 3]); var h := Vector4(cells[k + 4], cells[k + 5], cells[k + 6], cells[k + 7]); var kind := int(cells[k + 8]); var out := int(cells[k + 9]); var r := 2.2 if kind == 3 else 5.0; cells[k + 11] = r
		var key := Vector2i(floori((c.x - OX) / CH), floori((c.z - OZ) / CH)); if not bs.has(key): bs[key] = Surf.Builder.new()
		var b: Surf.Builder = bs[key]; var x0 := c.x - (h.x if out & 1 else 0.0); var x1 := c.y + (h.y if out & 2 else 0.0); var z0 := c.z - (h.z if out & 4 else 0.0); var z1 := c.w + (h.w if out & 8 else 0.0); var a0 := c.x + h.x; var a1 := c.y - h.y; var b0 := c.z + h.z; var b1 := c.w - h.w
		var lv := Vector4(kind, cells[k + 10], 0.0, r); var i0 := a0 + r; var i1 := a1 - r; var j0 := b0 + r; var j1 := b1 - r
		for s: Array in [[x0, x1, z0, j0], [x0, x1, j1, z1], [x0, i0, j0, j1], [i1, x1, j0, j1]]:
			var v := b.V.size()
			for p: Vector2 in [Vector2(s[0], s[2]), Vector2(s[1], s[2]), Vector2(s[1], s[3]), Vector2(s[0], s[3])]: b.vert(Vector3(p.x, STREET, p.y), Vector3.UP, c)
			b.more(h, lv, 4); b.quad(v, v + 1, v + 2, v + 3)
		var o := _outline(a0, a1, b0, b1, r); var n := o.size(); var v0 := b.V.size(); lv.z = 1.0; var park := kind == 4; var inn := _outline(a0 + 5.0, a1 - 5.0, b0 + 5.0, b1 - 5.0, 1.0) if park else PackedVector2Array()
		for p in o: b.vert(Vector3(p.x, STREET + WALK, p.y), Vector3.UP, c)
		if park:
			for p in inn: b.vert(Vector3(p.x, STREET + WALK, p.y), Vector3.UP, c)
			for j in n: b.quad(v0 + j, v0 + (j + 1) % n, v0 + n + (j + 1) % n, v0 + n + j)
			b.more(h, lv, n * 2)
		else:
			b.vert(Vector3((a0 + a1) * 0.5, STREET + WALK, (b0 + b1) * 0.5), Vector3.UP, c); b.more(h, lv, n + 1)
			for j in n: b.I.append_array([v0 + n, v0 + j, v0 + (j + 1) % n])
		lv.z = 2.0
		for lp: Array in ([[o, 1.0, -0.02], [inn, -1.0, -0.6]] if park else [[o, 1.0, -0.02]]):
			var L: PackedVector2Array = lp[0]
			for j in n:
				var p := L[j]; var e := L[(j + 1) % n]; var d := (e - p).normalized(); var nn: Vector3 = Vector3(d.y, 0, -d.x) * float(lp[1]); var v := b.V.size(); b.vert(Vector3(p.x, STREET + WALK, p.y), nn, c); b.vert(Vector3(e.x, STREET + WALK, e.y), nn, c); b.vert(Vector3(e.x, STREET + float(lp[2]), e.y), nn, c); b.vert(Vector3(p.x, STREET + lp[2], p.y), nn, c); b.more(h, lv, 4); b.quad(v, v + 1, v + 2, v + 3)
		for s: Array in [[1, Vector2(x0, z0), Vector2(x0, z1), Vector3.LEFT], [2, Vector2(x1, z0), Vector2(x1, z1), Vector3.RIGHT], [4, Vector2(x0, z0), Vector2(x1, z0), Vector3.FORWARD], [8, Vector2(x0, z1), Vector2(x1, z1), Vector3.BACK]]:
			if out & int(s[0]): var v := b.V.size(); var nn: Vector3 = (Vector3(s[3]) * 0.16 + Vector3.UP).normalized(); var of: Vector3 = Vector3(s[3]) * 2.6 - Vector3.UP * 0.42; b.vert(Vector3(s[1].x, STREET, s[1].y), nn, c); b.vert(Vector3(s[2].x, STREET, s[2].y), nn, c); b.vert(Vector3(s[2].x, STREET, s[2].y) + of, nn, c); b.vert(Vector3(s[1].x, STREET, s[1].y) + of, nn, c); b.more(h, lv, 4); b.quad(v, v + 1, v + 2, v + 3)
	for key: Vector2i in bs:
		var m := MeshInstance3D.new(); m.mesh = bs[key].commit(3, mt); m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; m.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(m)

# ---- shells: corners of the unit box plus offsets in metres ------------------------------------------------------
static func _wall(b: Surf.Builder, y0 := 0.0, y1 := 1.0, o0 := 0.0, o1 := 0.0, inset := 0.0, part := 0.0) -> void:
	for f: Array in [[Vector3.BACK, Vector3(-0.5, 0, 0.5), Vector3(0.5, 0, 0.5)], [Vector3.FORWARD, Vector3(0.5, 0, -0.5), Vector3(-0.5, 0, -0.5)], [Vector3.RIGHT, Vector3(0.5, 0, 0.5), Vector3(0.5, 0, -0.5)], [Vector3.LEFT, Vector3(-0.5, 0, -0.5), Vector3(-0.5, 0, 0.5)]]:
		var n: Vector3 = f[0]; var a: Vector3 = f[1]; var c: Vector3 = f[2]; var v := b.V.size(); var nn: Vector3 = n if part != 9.0 else -n
		var e := func(p: Vector3, o: float) -> Vector4: return Vector4(signf(p.x) * inset, o, signf(p.z) * inset, part)
		b.vert(a + Vector3.UP * y0, nn, e.call(a, o0)); b.vert(c + Vector3.UP * y0, nn, e.call(c, o0)); b.vert(c + Vector3.UP * y1, nn, e.call(c, o1)); b.vert(a + Vector3.UP * y1, nn, e.call(a, o1)); b.quad(v, v + 1, v + 2, v + 3, [a, c, c + Vector3.UP])

static func _ring(b: Surf.Builder, y: float, o0: float, o1: float, out: float, inn := 0.0, part := 2.0, face := 2.0) -> void:
	for f: Array in [[Vector3.BACK, Vector3(-0.5, 0, 0.5), Vector3(0.5, 0, 0.5)], [Vector3.FORWARD, Vector3(0.5, 0, -0.5), Vector3(-0.5, 0, -0.5)], [Vector3.RIGHT, Vector3(0.5, 0, 0.5), Vector3(0.5, 0, -0.5)], [Vector3.LEFT, Vector3(-0.5, 0, -0.5), Vector3(-0.5, 0, 0.5)]]:
		var n: Vector3 = f[0]; var a: Vector3 = f[1]; var c: Vector3 = f[2]; var up := Vector3.UP * y
		var o := func(p: Vector3, k: float, h: float) -> Vector4: return Vector4(signf(p.x) * k, h, signf(p.z) * k, part)
		for s: Array in [[n, out, o0, out, o1], [Vector3.UP, out, o1, inn, o1], [Vector3.DOWN, inn, o0, out, o0], [-n, inn, o1, inn, o1 - 1.3]]:
			if s[0] == -n and inn >= 0.0: continue
			var v := b.V.size(); for e: Array in [[a, 1, 2], [c, 1, 2], [c, 3, 4], [a, 3, 4]]: var g4: Vector4 = o.call(e[0], s[e[1]], s[e[2]]); g4.w = face if s[0] == n else part; b.vert(e[0] + up, s[0], g4)
			var w := []
			for j in 4: var p: Vector3 = (a if j == 0 or j == 3 else c) * 20.0; var g: float = s[1] if j < 2 else s[3]; w.append(p + Vector3(signf(p.x) * g, s[2] if j < 2 else s[4], signf(p.z) * g))
			b.quad(v, v + 1, v + 2, v + 3, w)

static func _boxat(b: Surf.Builder, at: Vector3, c: Vector3, h: Vector3, part: float, u2 := Vector2.ZERO) -> void:
	for f: Array in [[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD], [Vector3.BACK, Vector3.UP, Vector3.LEFT], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT], [Vector3.UP, Vector3.BACK, Vector3.RIGHT], [Vector3.DOWN, Vector3.BACK, Vector3.LEFT]]:
		var v := b.V.size(); var w := []
		for j: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]: var p: Vector3 = c + (f[0] + f[1] * j.y + f[2] * j.x) * h; w.append(p); b.vert(at, f[0], Vector4(p.x, p.y, p.z, part), u2)
		b.quad(v, v + 1, v + 2, v + 3, w)

static func _flat(b: Surf.Builder, o: float, inset := 0.0) -> void:
	var v := b.V.size(); for p: Vector3 in [Vector3(-0.5, 1, -0.5), Vector3(0.5, 1, -0.5), Vector3(0.5, 1, 0.5), Vector3(-0.5, 1, 0.5)]: b.vert(p, Vector3.UP, Vector4(signf(p.x) * inset, o, signf(p.z) * inset, 1.0))
	b.quad(v, v + 1, v + 2, v + 3)

## garage beside the house (gar: which side), a gable over the front, gutters and downpipes
static func _extras(b: Surf.Builder, gar: int, gable: bool) -> void:
	var face := func(at: Array, n: Vector3, part: float, ux := 0.0) -> void:
		var v := b.V.size(); var w := []
		for p: Array in at: b.vert(p[0], n, Vector4(p[1].x, p[1].y, p[1].z, part), Vector2(ux, 0)); w.append(p[0] * 10.0 + p[1])
		if at.size() == 4: b.quad(v, v + 1, v + 2, v + 3, w)
		else: b.I.append_array([v, v + 2, v + 1] if (w[1] - w[0]).cross(w[2] - w[0]).dot(n) > 0.0 else [v, v + 1, v + 2])
	for sz: float in [-1.0, 1.0]:                                              # gutters and downpipes
		var A := Vector3(-0.5, 1, 0.5 * sz); var B := Vector3(0.5, 1, 0.5 * sz); var z := 0.57 * sz; var y := -0.40
		face.call([[A, Vector3(-0.56, y, z + 0.12 * sz)], [B, Vector3(0.56, y, z + 0.12 * sz)], [B, Vector3(0.56, y + 0.12, z + 0.13 * sz)], [A, Vector3(-0.56, y + 0.12, z + 0.13 * sz)]], Vector3(0, 0, sz), 7.0); face.call([[A, Vector3(-0.56, y, z)], [B, Vector3(0.56, y, z)], [B, Vector3(0.56, y, z + 0.12 * sz)], [A, Vector3(-0.56, y, z + 0.12 * sz)]], Vector3.DOWN, 7.0)
		for sx: float in [-1.0, 1.0]:
			if sx == gar and sz > 0.0: continue
			var L := Vector3(0.5 * sx, 0, 0.5 * sz); var H := Vector3(0.5 * sx, 1, 0.5 * sz); var x := -0.16 * sx; var o := 0.04 * sz; var k := 0.09 * sz
			face.call([[L, Vector3(x - 0.045, 0.1, o + k)], [L, Vector3(x + 0.045, 0.1, o + k)], [H, Vector3(x + 0.045, -0.42, o + k)], [H, Vector3(x - 0.045, -0.42, o + k)]], Vector3(0, 0, sz), 7.0)
			for e: float in [-1.0, 1.0]: face.call([[L, Vector3(x + 0.045 * e, 0.1, 0)], [L, Vector3(x + 0.045 * e, 0.1, o + k)], [H, Vector3(x + 0.045 * e, -0.42, o + k)], [H, Vector3(x + 0.045 * e, -0.42, 0)]], Vector3(e, 0, 0), 7.0)
	if gar != 0:
		var at := Vector3(0.5 * gar, 0, 0.5); var x := 1.55 * gar; _boxat(b, at, Vector3(x, 1.16, -3.6), Vector3(1.55, 1.24, 2.8), 4.0); _boxat(b, at, Vector3(x, 1.08, -0.78), Vector3(1.25, 1.08, 0.035), 6.0)
		for z: float in [-0.8, -6.4]: face.call([[at, Vector3(x - 1.55, 2.4, z)], [at, Vector3(x + 1.55, 2.4, z)], [at, Vector3(x, 3.42, z)]], Vector3(0, 0, 1 if z > -2.0 else -1), 4.0)
		for e: float in [-1.0, 1.0]:
			var n := Vector3(0.55 * e, 0.835, 0); var q := [Vector3(x + 1.9 * e, 2.18, -0.45), Vector3(x + 1.9 * e, 2.18, -6.7), Vector3(x, 3.43, -6.7), Vector3(x, 3.43, -0.45)]
			for l: Array in [[0.14, n, 4.0], [0.0, -n, 2.0]]: face.call(q.map(func(v: Vector3) -> Array: return [at, v + Vector3(0, l[0], 0)]), l[1], l[2])
			face.call([[at, q[0]], [at, q[3]], [at, q[3] + Vector3(0, 0.14, 0)], [at, q[0] + Vector3(0, 0.14, 0)]], Vector3(0, 0, 1), 2.0); face.call([[at, q[0]], [at, q[1]], [at, q[1] + Vector3(0, 0.14, 0)], [at, q[0] + Vector3(0, 0.14, 0)]], Vector3(e, 0, 0), 2.0)
	if gable:
		var at := Vector3(-0.12, 1, 0.5); var g := 1.75; var h := 1.60; var back := -h / 0.72; face.call([[at, Vector3(-g, -0.02, 0.02)], [at, Vector3(g, -0.02, 0.02)], [at, Vector3(0, h, 0.02)]], Vector3(0, 0, 1), 4.0)
		for e: float in [-1.0, 1.0]:
			var n := Vector3(0.67 * e, 0.74, 0); var lo := Vector3((g + 0.38) * e, -0.36, 0.42); var hi := Vector3(0, h, 0.42); var bk := Vector3(0, h, back - 0.1); var up := Vector3(0, 0.17, 0)
			face.call([[at, lo + up], [at, hi + up], [at, bk + up]], n, 4.0); face.call([[at, lo], [at, hi], [at, bk]], -n, 2.0); face.call([[at, lo], [at, hi], [at, hi + up], [at, lo + up]], Vector3(0, 0, 1), 2.0)
		_boxat(b, at, Vector3(0, 0.55, 0.04), Vector3(0.36, 0.42, 0.03), 9.0)
		for f: Array in [[0.0, 1.0, 0.44, 0.05], [0.0, 0.1, 0.48, 0.06], [-0.40, 0.55, 0.05, 0.46], [0.40, 0.55, 0.05, 0.46], [0.0, 0.55, 0.02, 0.42], [0.0, 0.62, 0.36, 0.02]]: _boxat(b, at, Vector3(f[0], f[1], 0.07), Vector3(f[2], f[3], 0.035), 2.0)

static func shell(kind: int, near: bool, m: Material) -> ArrayMesh:
	var b := Surf.Builder.new()
	if kind > 5: _extras(b, [1, -1, 0, 1, -1][kind - 6], kind > 7)
	if kind == 3 or kind > 5:                                                          # house with a gabled roof
		_wall(b); var R := Vector2(1, 0)
		for sx: float in [-0.5, 0.5]:
			var v := b.V.size(); var n := Vector3(signf(sx), 0, 0); b.vert(Vector3(sx, 1, -0.5), n); b.vert(Vector3(sx, 1, 0.5), n); b.vert(Vector3(sx, 1, 0.0), n, Vector4.ZERO, R); b.I.append_array([v, v + 2, v + 1] if sx < 0.0 else [v, v + 1, v + 2])
		for sz: float in [-1.0, 1.0]:
			var n := Vector3(0, 1, 0.72 * sz).normalized(); var ov := 0.55; var dy := -ov * 0.72
			for lay: Array in ([[0.16, n, 4.0], [0.0, -n, 2.0]] if near else [[0.1, n, 4.0]]):
				var v := b.V.size(); var t: float = lay[0]; for p: Array in [[-0.5, 0.5, -ov], [0.5, 0.5, ov], [0.5, 0.0, ov], [-0.5, 0.0, -ov]]: b.vert(Vector3(p[0], 1, p[1] * sz), lay[1], Vector4(p[2], (dy if p[1] > 0.0 else 0.0) + t, ov * sz if p[1] > 0.0 else 0.0, lay[2]), R)
				var w := []; for p: Array in [[-0.5, 0.5], [0.5, 0.5], [0.5, 0.0], [-0.5, 0.0]]: w.append(Vector3(p[0] * 10.0, (1.0 - 2.0 * p[1]) * 3.6, p[1] * sz * 10.0))
				b.quad(v, v + 1, v + 2, v + 3, w)
			if near:                                                       # fascia board along the eaves
				var v := b.V.size(); var fz := Vector3(0, 0, sz); for p: Array in [[-0.5, -ov, 0.0], [0.5, ov, 0.0], [0.5, ov, 0.16], [-0.5, -ov, 0.16]]: b.vert(Vector3(p[0], 1, 0.5 * sz), fz, Vector4(p[1], dy + p[2], ov * sz, 2.0), R)
				b.quad(v, v + 1, v + 2, v + 3, [Vector3(-5, 0, 0), Vector3(5, 0, 0), Vector3(5, 1, 0)])
		if near:
			if kind == 3: _extras(b, 0, false)
			_boxat(b, Vector3(0.28, 1, 0.0), Vector3(0, 2.2, 0.9), Vector3(0.42, 2.4, 0.32), 2.0); _ring(b, 0.0, 0.0, 0.35, 0.05); _boxat(b, Vector3(0, 0, 0.5), Vector3(0.2, 0.12, 0.75), Vector3(1.3, 0.12, 0.75), 2.0); _boxat(b, Vector3(0, 0, 0.5), Vector3(0.2, 1.38, 0.03), Vector3(0.52, 1.08, 0.05), 5.0); _boxat(b, Vector3(0, 0, 0.5), Vector3(0.2, 2.72, 0.7), Vector3(1.4, 0.07, 0.8), 2.0)
			for sx: float in [-1.0, 1.0]: _boxat(b, Vector3(0, 0, 0.5), Vector3(0.2 + sx * 1.2, 1.45, 1.35), Vector3(0.06, 1.25, 0.06), 2.0)
	elif not near: _wall(b); _flat(b, 0.0)
	else:
		_wall(b, 0.0, 1.0); _flat(b, -0.9, -0.3); _ring(b, 0.0, 0.0, 0.5 if kind == 4 else 0.07, 0.05)
		if kind < 2: _ring(b, 0.0, 3.17, 3.99, 0.13, 0.0, 10.0, 8.0)                             # board over the shops
		if kind == 0: _ring(b, 1.0, -0.42, 0.06, 0.38, -0.3); _ring(b, 0.0, 4.02, 4.28, 0.16)
		else: _ring(b, 1.0, -0.25, 0.04, 0.06, -0.3)
		if kind == 4: _boxat(b, Vector3(-0.25, 0, 0.5), Vector3(0, 2.1, 0.02), Vector3(2.0, 2.1, 0.06), 3.0); _boxat(b, Vector3(0.05, 0, 0.5), Vector3(0, 2.1, 0.02), Vector3(2.0, 2.1, 0.06), 3.0); _boxat(b, Vector3(0.34, 0, 0.5), Vector3(0, 1.1, 0.02), Vector3(0.5, 1.1, 0.06), 3.0); for i in 4: _boxat(b, Vector3(-0.36 + i * 0.24, 1, 0.0), Vector3(0, -0.4, 0), Vector3(0.7, 0.7, 0.7), 3.0)
		elif kind == 2: _boxat(b, Vector3(0, 1, 0), Vector3(0, 1.2, 0), Vector3(6.0, 2.4, 5.0), 3.0); _boxat(b, Vector3(0.3, 1, 0.3), Vector3(0, 0.1, 0), Vector3(1.6, 1.1, 1.6), 3.0); _boxat(b, Vector3(-0.3, 1, -0.28), Vector3(0, 0.1, 0), Vector3(1.8, 1.0, 1.3), 3.0); _boxat(b, Vector3(0, 1, 0), Vector3(3.0, 8.0, 2.0), Vector3(0.09, 5.0, 0.09), 3.0)
		else: _boxat(b, Vector3(-0.22, 1, 0.12), Vector3(0, 0.45, 0), Vector3(1.6, 1.4, 2.1), 2.0); _boxat(b, Vector3(0.26, 1, -0.2), Vector3(0, -0.35, 0), Vector3(0.9, 0.6, 0.7), 3.0); _boxat(b, Vector3(0.14, 1, 0.24), Vector3(0, -0.45, 0), Vector3(0.6, 0.5, 0.6), 3.0); _boxat(b, Vector3(0.38, 1, 0.05), Vector3(0, 0.2, 0), Vector3(0.45, 1.2, 0.7), 2.0)
	return b.commit(1, m)

func _buildings() -> void:
	var mt := Surf.mat("facade"); mt.set_shader_parameter("detail_end", [70.0, 110.0, 170.0, 260.0][q]); var by := {}
	for i in range(0, blds.size(), 11):
		var key := Vector2i(floori((blds[i] - OX) / CH), floori((blds[i + 1] - OZ) / CH)); if not by.has(key): by[key] = {}
		var k := int(blds[i + 10]) % 16; if not by[key].has(k): by[key][k] = []
		by[key][k].append(i)
	var sh := {}
	for k in [0, 1, 2, 3, 4, 6, 7, 8, 9, 10]: sh[k] = [shell(k, true, mt), shell(k, false, mt) if k < 5 else null]
	for key: Vector2i in by:
		var c := {near = [], far = [], on = -1, box = AABB()}
		for lv in 2:
			var G := {}
			for k: int in by[key]: var kk := 3 if lv == 1 and k > 5 else k; if not G.has(kk): G[kk] = []; G[kk].append_array(by[key][k])
			for k: int in G:
				var L: Array = G[k]; var buf := PackedFloat32Array(); buf.resize(L.size() * 16); var o := 0; var box := AABB()
				for i: int in L:
					var B := Basis(Vector3.UP, blds[i + 7] * PI * 0.5) * Basis.from_scale(Vector3(blds[i + 2], blds[i + 4], blds[i + 3])); var p := Vector3(blds[i], STREET + WALK - 0.05 + blds[i + 5], blds[i + 1]); var fl := int(blds[i + 10]) / 16 + (4 if blds[i + 5] > 0.5 else 0)
					for r in 3: buf[o] = B.x[r]; buf[o + 1] = B.y[r]; buf[o + 2] = B.z[r]; buf[o + 3] = p[r]; o += 4
					buf[o] = blds[i + 6]; buf[o + 1] = blds[i + 8]; buf[o + 2] = blds[i + 9]; buf[o + 3] = fl; o += 4
					var bx := AABB(p - Vector3(blds[i + 2], 0, blds[i + 2]).max(Vector3(blds[i + 3], 0, blds[i + 3])) * 0.5, Vector3.ZERO); bx = bx.expand(p + Vector3(maxf(blds[i + 2], blds[i + 3]) * 0.5, blds[i + 4] + 14.0, maxf(blds[i + 2], blds[i + 3]) * 0.5)); box = bx if box.size == Vector3.ZERO else box.merge(bx)
				var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = sh[k][lv]; mm.instance_count = L.size(); mm.buffer = buf; var n := MultiMeshInstance3D.new(); n.multimesh = mm; n.custom_aabb = box.grow(4.0); n.visible = false; n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(n); (c.near if lv == 0 else c.far).append(n)
				c.box = box if c.box.size == Vector3.ZERO else c.box.merge(box)
		_chunks.append(c)

func _trees(flora: Flora) -> void:
	var t := World.bytes("res://data/city/trees.bin").to_float32_array(); var o := PackedFloat32Array()
	for i in range(0, t.size(), 5): var walk := int(t[i + 2]) != 7; o.append_array([t[i], (STREET + WALK - 0.06) if walk else World.height(t[i], t[i + 1]) - 0.1, t[i + 1], t[i + 2], t[i + 3], t[i + 4]])
	var g := World.bytes("res://data/city/gardens.bin").to_float32_array()       # garden trees of the towns
	for i in range(0, g.size(), 8): if g[i] > 19.5 and g[i] < 29.5: o.append_array([g[i + 1], g[i + 2] - 0.06, g[i + 3], g[i] - 20.0, g[i + 5], g[i + 4]])
	flora.plant(o, q)

func _old_town() -> void:
	var a := Surf.mat("old"); var f := Surf.mat("old_far"); var at := Tex.load2d("res://data/city/old.ktx2", 0); a.set_shader_parameter("atlas", at); f.set_shader_parameter("atlas", at); var ir := Surf.mat("iron"); ir.set_shader_parameter("iron", Tex.load2d("res://data/city/iron.ktx2", 0))
	var by := []; for t in OLD.size(): by.append(PackedFloat32Array())
	for i in range(0, olds.size(), 6):
		var p := Vector3(olds[i + 1], STREET + WALK - 0.03, olds[i + 2]); var B := _old_basis(i); by[int(olds[i])].append_array([B.x.x, B.y.x, B.z.x, p.x, B.x.y, B.y.y, B.z.y, p.y, B.x.z, B.y.z, B.z.z, p.z, olds[i + 5], fmod(p.x * 1.7 + p.z, 17.0), 0.0, 0.0])
	_old_far = f; f.set_shader_parameter("hide", _old_r); _old_buf = by
	for t in OLD.size():
		var m0: ArrayMesh = load("res://data/city/%s_0.res" % OLD[t]); var m1: ArrayMesh = load("res://data/city/%s_1.res" % OLD[t]); m1.surface_set_material(0, f)
		for s in m0.get_surface_count(): m0.surface_set_material(s, ir if m0.surface_get_name(s) == "iron" else a)
		for lv in 2:
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = [m0, m1][lv]; mm.instance_count = by[t].size() / 16 if lv == 1 else 48; mm.visible_instance_count = -1 if lv == 1 else 0; var n := MultiMeshInstance3D.new(); n.multimesh = mm; n.custom_aabb = AABB(Vector3(-3220, 8, 11680), Vector3(800, 32, 840)); n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(n)
			if lv == 1: mm.buffer = by[t]
			else: n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; _old_near.append(mm)

## detailed houses: within reach and not behind the viewer
func _old_update(cam: Vector3, fwd: Vector3) -> void:
	_old_far.set_shader_parameter("eye", cam)
	for t in OLD.size():
		var src: PackedFloat32Array = _old_buf[t]; var o := PackedFloat32Array(); var c := 0
		for i in range(0, src.size(), 16):
			var dx := src[i + 3] - cam.x; var dz := src[i + 11] - cam.z
			if dx * dx + dz * dz < _old_r * _old_r and (dx * fwd.x + dz * fwd.z > -26.0) and c < 48: o.append_array(src.slice(i, i + 16)); c += 1
		var mm: MultiMesh = _old_near[t]; mm.visible_instance_count = c; o.resize(48 * 16); mm.buffer = o

func update(cam: Vector3, fwd := Vector3.FORWARD) -> void:
	var near_old := cam.x > -3400.0 and cam.x < -2250.0 and cam.z > 11480.0 and cam.z < 12700.0 and cam.y < 260.0
	if near_old and (cam.distance_squared_to(_old_at) > 16.0 or fwd.dot(_old_fwd) < 0.985): _old_at = cam; _old_fwd = fwd; _old_update(cam, fwd)
	elif not near_old and _old_at.x < 1e8: _old_at = Vector3(1e9, 0, 0); _old_update(cam + Vector3(0, 1e5, 0) if false else Vector3(1e6, 0, 0), fwd)
	if cam.distance_squared_to(_last) < 49.0: return
	_last = cam
	for c: Dictionary in _chunks:
		var e: Vector3 = c.box.position + c.box.size; var d: float = (c.box.position - cam).max(cam - e).max(Vector3.ZERO).length(); var on := 1 if d < _near * (1.0 if c.on != 1 else 1.1) else 0
		if on != c.on:
			c.on = on; for n: MultiMeshInstance3D in c.near: n.visible = on == 1
			for n: MultiMeshInstance3D in c.far: n.visible = on == 0

# ---- collisions: one static body with a box for each building, pavement and street -------------------------------
func _boxshape(c: Vector3, h: Vector3, yaw := 0.0) -> void: st.box(Transform3D(Basis(Vector3.UP, yaw), c), h)

func _collide() -> void:
	for i in n_cells:
		var k := i * 12; var x0 := cells[k] - cells[k + 4]; var x1 := cells[k + 1] + cells[k + 5]; var z0 := cells[k + 2] - cells[k + 6]; var z1 := cells[k + 3] + cells[k + 7]; var a0 := cells[k] + cells[k + 4]; var a1 := cells[k + 1] - cells[k + 5]; var b0 := cells[k + 2] + cells[k + 6]; var b1 := cells[k + 3] - cells[k + 7]; var park := cells[k + 8] == 4.0
		if park:
			for r: PackedFloat32Array in [[x0, x1, z0, b0, 0.0], [x0, x1, b1, z1, 0.0], [x0, a0, b0, b1, 0.0], [a1, x1, b0, b1, 0.0], [a0, a1, b0, b0 + 5.0, WALK], [a0, a1, b1 - 5.0, b1, WALK], [a0, a0 + 5.0, b0, b1, WALK], [a1 - 5.0, a1, b0, b1, WALK]]: _boxshape(Vector3((r[0] + r[1]) * 0.5, STREET + r[4] - 1.0, (r[2] + r[3]) * 0.5), Vector3((r[1] - r[0]) * 0.5, 1.0, (r[3] - r[2]) * 0.5))
		else: _boxshape(Vector3((x0 + x1) * 0.5, STREET - 1.0, (z0 + z1) * 0.5), Vector3((x1 - x0) * 0.5, 1.0, (z1 - z0) * 0.5)); _boxshape(Vector3((a0 + a1) * 0.5, STREET + WALK - 0.5, (b0 + b1) * 0.5), Vector3((a1 - a0) * 0.5, 0.5, (b1 - b0) * 0.5))
		for d: Array in [[1, Vector3((x0 - 1.3), STREET - 0.31, (z0 + z1) * 0.5), Vector3((z1 - z0) * 0.5, 0.1, 1.33), -PI * 0.5], [2, Vector3(x1 + 1.3, STREET - 0.31, (z0 + z1) * 0.5), Vector3((z1 - z0) * 0.5, 0.1, 1.33), PI * 0.5], [4, Vector3((x0 + x1) * 0.5, STREET - 0.31, z0 - 1.3), Vector3((x1 - x0) * 0.5, 0.1, 1.33), PI], [8, Vector3((x0 + x1) * 0.5, STREET - 0.31, z1 + 1.3), Vector3((x1 - x0) * 0.5, 0.1, 1.33), 0.0]]:
			if int(cells[k + 9]) & int(d[0]): st.box(Transform3D(Basis(Vector3.UP, d[3]) * Basis(Vector3.RIGHT, 0.16), d[1]), d[2])
	for i in range(0, blds.size(), 11): _boxshape(Vector3(blds[i], STREET + blds[i + 5] + blds[i + 4] * 0.5 - 0.4, blds[i + 1]), Vector3(blds[i + 2], blds[i + 4], blds[i + 3]) * 0.5, blds[i + 7] * PI * 0.5)
	for i in range(0, olds.size(), 6):
		var n: String = OLD[int(olds[i])]; var t: Dictionary = dims[n]; var yaw := olds[i + 3] * PI * 0.5; var B := Basis(Vector3.UP, yaw); var s := olds[i + 4]; var at := Vector3(olds[i + 1], STREET, olds[i + 2]); var parts := [[t.lo[0], t.hi[0], 0.0, t.hi[1] - 2.0]]
		if n == "S2B1": parts = [[t.lo[0], 3.7, 0.0, 22.0], [3.7, 9.6, 6.6, 22.0], [9.6, t.hi[0], 0.0, 22.0]]
		for p: Array in parts: _boxshape(at + B * Vector3((p[0] + p[1]) * 0.5 * s, (p[2] + p[3]) * 0.5, t.lo[2] * 0.5), Vector3((p[1] - p[0]) * 0.5 * s, (p[3] - p[2]) * 0.5, -t.lo[2] * 0.5), yaw)
	st.enter(self)

func _exit_tree() -> void: st.free_all()
