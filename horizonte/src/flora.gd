class_name Flora
extends Node3D
## Trees. Placement is a pure function of the grid cell (see shaders/flora.gdshaderinc), so far impostors are placed by the GPU
## while a worker thread lists the few hundred trees close enough to deserve real geometry.

const CELL := 6.0
const BLOCK := 8                               # cells per cached block edge (48 m)
const KINDS := ["pine_b", "fir_a", "fir_s", "pine_s", "oak", "ash", "aspen", "palm", "joshua", "saguaro", "elm"]
const SIZE := [[0.95, 1.60], [0.80, 1.40], [1.00, 1.90], [0.75, 1.25], [0.70, 1.10], [0.68, 1.10], [0.70, 1.15], [0.75, 1.25], [0.80, 1.35], [0.60, 1.20], [0.75, 1.25]]
const TINT := [0.6, 0.6, 0.6, 0.5, 0.45, 0.45, 0.12, 0.1, 0.1, 0.0, 0.45]   # how far the leaves follow the colour of the land
const TRUNK := [0.24, 0.20, 0.13, 0.10, 0.62, 0.60, 0.24, 0.26, 0.20, 0.26, 0.24]
const MIX := {1: [1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0], 2: [0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 1, 1, 1, 2, 2, 6], 3: [10, 10, 10, 10, 5, 5, 0, 0, 0, 1, 1, 1, 2, 2, 6, 10], 4: [10, 10, 10, 10, 10, 10, 10, 10, 5, 5, 5, 4, 6, 0, 10, 2],
	5: [6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 2, 2, 1, 0], 6: [8, 8, 8, 8, 8, 9, 9, 9, 9, 9, 3, 3, 3, 8, 9, 3], 7: [7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7]}
const PATCHES := ["spruce", "pine", "mixed", "broadleaf", "aspens"]
const DIR := "res://data/flora/"

var L0 := 26.0
var L1 := 58.0
var _map: PackedByteArray
var _mix := PackedInt32Array()
var _near := []                                # [kind][lod] -> MultiMeshInstance3D
var _rings := []; var _far: Array[ShaderMaterial] = []
var _blocks := {}
var _task := -1
var _out := {}
var _last := Vector3(1e9, 0, 0)
var _view := Vector2(0, PI)
var _lock := Mutex.new()
var extra := {}                                # block -> trees listed one by one (streets and gardens)
var _info: Dictionary

static func hash2(x: int, y: int) -> int:
	var h := (((x & 0xFFFFFFFF) * 0x9E3779B1) & 0xFFFFFFFF) ^ (((y & 0xFFFFFFFF) * 0x85EBCA77) & 0xFFFFFFFF)
	h ^= h >> 15; h = (h * 0x2C1B3C6D) & 0xFFFFFFFF; h ^= h >> 12; h = (h * 0x297A2D39) & 0xFFFFFFFF; return h ^ (h >> 15)

func at(x: float, z: float, ch: int) -> int:
	var u := clampi(floori((x / 8.0 + 2048.5) * 0.5), 0, 2047); var v := clampi(floori((z / 8.0 + 2048.5) * 0.5), 0, 2047); return _map[(v * 2048 + u) * 3 + ch]

func setup(quality: int) -> void:
	L0 = [8.0, 12.0, 20.0, 34.0][quality]; L1 = [28.0, 38.0, 58.0, 90.0][quality]
	var im := World.webp("res://data/world/flora.webp"); im.convert(Image.FORMAT_RGB8); _map = im.get_data(); World._set_global(&"w_flora", ImageTexture.create_from_image(im))
	_mix.resize(128)
	for c: int in MIX:
		for r in 16: _mix[c * 16 + r] = MIX[c][r]
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "flora.json")); _info = info; var tree := load("res://shaders/tree.gdshader"); var leaf := load("res://shaders/leaf.gdshader"); var bark := load("res://shaders/bark.gdshader")
	for k in KINDS.size():
		var row := []; var i: Dictionary = info[KINDS[k]]
		for lod in 2:
			var m: ArrayMesh = load(DIR + "%s_%d.res" % [KINDS[k], lod]); var band := Vector2(-10.0, L0) if lod == 0 else Vector2(L0, L1)
			for s in m.get_surface_count():
				var n := m.surface_get_name(s); var mt := ShaderMaterial.new(); var card := n == "cards"; var tw := i.has("twig"); mt.shader = (leaf if tw else tree) if card else bark; mt.set_shader_parameter("band", band)
				var base: String = DIR + KINDS[k] + "_card" if card else DIR + "bark_" + i.mats[n]
				mt.set_shader_parameter("alb", Tex.load2d(base + "_a.ktx2")); var hn := FileAccess.file_exists(base + "_n.ktx2"); mt.set_shader_parameter("has_n", hn)
				if hn: mt.set_shader_parameter("nrm", Tex.load2d(base + "_n.ktx2"))
				if card: mt.set_shader_parameter("mean_col", Vector3(0.048, 0.060, 0.030)); mt.set_shader_parameter("tint_k", TINT[k]); mt.set_shader_parameter("reach", i.half[0]); mt.set_shader_parameter("arid", 1.0 if k < 4 else 0.0); mt.set_shader_parameter("leaf", 0.5 if k < 4 else 0.85); mt.set_shader_parameter("gloss", 0.5 if k < 4 else 1.0)
				else: mt.set_shader_parameter("sway_k", 1.0 if k != 9 else 0.0); mt.set_shader_parameter("crown", tw); mt.set_shader_parameter("snows", k < 7 or k == 10)
				m.surface_set_material(s, mt)
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = m; var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.visible = false; mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); row.append(mi)
		_near.append(row)
	_ring(info, KINDS, "_imp", CELL, 16, [520.0, 700.0, 900.0, 1300.0][quality], Vector4(L1, 1.6, [300.0, 430.0, 600.0, 900.0][quality], [200.0, 240.0, 280.0, 350.0][quality]), false, quality)
	_ring(info, PATCHES, "", 17.0, 40, [2400.0, 3600.0, 5200.0, 8000.0][quality], Vector4([330.0, 460.0, 640.0, 950.0][quality], [170.0, 200.0, 240.0, 300.0][quality], [1700.0, 2800.0, 4200.0, 6600.0][quality], [600.0, 700.0, 900.0, 1300.0][quality]), true, quality)

func _imp_mat(info: Dictionary, names: Array, suffix: String, patch: bool, quality: int) -> ShaderMaterial:
	var a := []; var n := []; var dim := PackedVector4Array(); var look := PackedVector4Array(); var top := 0.0
	for k in names.size():
		var key: String = ("clump_" if patch else "") + names[k]; a.append(DIR + key + "_imp_a.ktx2"); n.append(DIR + key + "_imp_n.ktx2"); var i: Dictionary = info[key]; var s: Array = [1.0, 1.3] if patch else SIZE[k]
		dim.append(Vector4(i.half[0], i.half[1], i.cy, s[0])); look.append(Vector4(s[1], 0.75 if patch else TINT[k], 0.050, 1.0 if k < 4 and not patch else 0.0)); top = maxf(top, (i.cy + i.half[1]) * s[1])
	var m := ShaderMaterial.new(); m.shader = load("res://shaders/impostor.gdshader"); m.set_shader_parameter("alb", Tex.array(a, 1 if quality == 0 else 0)); m.set_shader_parameter("nrm", Tex.array(n, 0)); m.set_shader_parameter("patch", patch)
	m.set_shader_parameter("dim", dim); m.set_shader_parameter("look", look); m.set_meta("top", top); return m

func _ring(info: Dictionary, names: Array, suffix: String, cell: float, side: int, radius: float, band: Vector4, patch: bool, quality: int) -> void:
	var m := _imp_mat(info, names, suffix, patch, quality); var top: float = m.get_meta("top"); m.set_shader_parameter("cell", cell); m.set_shader_parameter("side", side); m.set_shader_parameter("band", band); m.set_shader_parameter("kinds", _mix)
	if not patch: _far.append(m)
	# one mesh holds all quads of a tile; the shader derives the cell from the vertex number
	var v := PackedVector3Array(); var uv := PackedVector2Array(); var ix := PackedInt32Array(); v.resize(side * side * 4); uv.resize(side * side * 4)
	for q in side * side:
		for c in 4: uv[q * 4 + c] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)][c]; v[q * 4 + c] = Vector3((q % side) * cell, c, (q / side) * cell)
		ix.append_array([q * 4, q * 4 + 1, q * 4 + 2, q * 4, q * 4 + 2, q * 4 + 3])
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = v; arr[Mesh.ARRAY_TEX_UV] = uv; arr[Mesh.ARRAY_INDEX] = ix; var mesh := ArrayMesh.new(); mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr); mesh.surface_set_material(0, m)
	var tile := cell * side; var M := 2 * ceili(radius / tile) + 1; var nodes := []
	for i in M * M:
		var o := MeshInstance3D.new(); o.mesh = mesh; o.visible = false; o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if patch or quality < 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_ON; o.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(o); nodes.append(o)
	_rings.append({nodes = nodes, M = M, tile = tile, at = [], top = top, patch = patch, last = Vector2i(1 << 30, 0), radius = radius, near = band.x}); _rings[-1].at.resize(M * M)

## adds trees at given places: [x, y, z, kind, scale, angle] each
func plant(list: PackedFloat32Array, quality: int) -> void:
	var by := {}; var m := _imp_mat(_info, KINDS, "_imp", false, quality); m.shader = load("res://shaders/city_tree.gdshader"); m.set_shader_parameter("band", Vector4(L1, 1.6, [420.0, 700.0, 1100.0, 1700.0][quality], [200.0, 300.0, 400.0, 500.0][quality]))
	_far.append(m); var qm := ArrayMesh.new(); var a := []; a.resize(Mesh.ARRAY_MAX); a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-5, 0, -5), Vector3(5, 0, -5), Vector3(5, 14, 5), Vector3(-5, 14, 5)]); a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]); a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3]); qm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a); qm.surface_set_material(0, m)
	for i in range(0, list.size(), 6):
		var p := Vector3(list[i], list[i + 1], list[i + 2]); var k := int(list[i + 3]); if k == 4 and fposmod(list[i] * 0.37 + list[i + 2] * 0.91, 1.0) > 0.2: k = 10   # old gnarled trees are rare in town
		var s := list[i + 4]; var an := list[i + 5]; var ca := cos(an) * s; var sa := sin(an) * s; var rk := fposmod(p.x * 0.731 + p.z * 1.317, 1.0); var t := 0.84 + 0.30 * rk
		var b := Vector2i(floori(p.x / (BLOCK * CELL)), floori(p.z / (BLOCK * CELL))); if not extra.has(b): extra[b] = []
		extra[b].append([k, p, s, PackedFloat32Array([ca, 0, -sa, p.x, 0, s, 0, p.y, sa, 0, ca, p.z, t * 0.9, t * 0.94, t * 0.9, 1.0])])
		var c := Vector2i(floori(p.x / 400.0), floori(p.z / 400.0)); if not by.has(c): by[c] = PackedFloat32Array()
		by[c].append_array([1, 0, 0, p.x, 0, 1, 0, p.y, 0, 0, 1, p.z, k, s, an, rk])
	for c: Vector2i in by:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = qm; mm.instance_count = by[c].size() / 16; mm.buffer = by[c]; var n := MultiMeshInstance3D.new(); n.multimesh = mm; n.custom_aabb = AABB(Vector3(c.x * 400.0 - 8, 0, c.y * 400.0 - 8), Vector3(416, 40, 416)); n.visibility_range_end = [900.0, 1300.0, 1800.0, 2500.0][quality]
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if quality > 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(n)

func _place(r: Dictionary, cam: Vector3) -> void:
	var t: float = r.tile; var c := Vector2i(floori(cam.x / t), floori(cam.z / t))
	if c == r.last: return
	r.last = c; var M: int = r.M; var h := M / 2
	for j in M:
		for i in M:
			var ti := c.x + posmod(i - c.x + h, M) - h; var tj := c.y + posmod(j - c.y + h, M) - h; var k := j * M + i; var id := Vector2i(ti, tj)
			if r.at[k] is Vector2i and r.at[k] == id: continue
			r.at[k] = id; var o: MeshInstance3D = r.nodes[k]; var any := false; var x0 := ti * t; var z0 := tj * t; var st := 16.0 if t < 200.0 else 48.0; var lo := 65535; var hi := 0
			if absf(x0 + t * 0.5) < World.HALF and absf(z0 + t * 0.5) < World.HALF:
				var x := x0 + st * 0.5
				while x < x0 + t and not any:
					var z := z0 + st * 0.5
					while z < z0 + t: any = any or (at(x, z, 0) & 15) > 0; z += st
					x += st
			o.visible = any
			if not any: continue
			for a in range(floori((x0 + World.HALF) / 64.0), floori((x0 + t + World.HALF) / 64.0) + 1):
				for b in range(floori((z0 + World.HALF) / 64.0), floori((z0 + t + World.HALF) / 64.0) + 1):
					var q := (clampi(b, 0, 511) * 512 + clampi(a, 0, 511)) * 4; lo = mini(lo, World.bounds.decode_u16(q)); hi = maxi(hi, World.bounds.decode_u16(q + 2))
			var y0 := lo * World.Q + World.LO - 2.0; var y1: float = hi * World.Q + World.LO + r.top; o.position = Vector3(x0, 0, z0); o.custom_aabb = AABB(Vector3(-12, y0, -12), Vector3(t + 24, y1 - y0, t + 24))

## heading and half width of what a camera sees, with room for a quick turn; everything when it looks steeply up or down
static func cone(c: Camera3D) -> Vector2:
	var b := c.global_basis; var s := c.get_viewport().get_visible_rect().size; var ty := tan(deg_to_rad(c.fov) * 0.5); var tx := ty * s.x / maxf(s.y, 1.0); var f := -b.z; var m := 0.0
	if absf(asin(clampf(f.y, -1.0, 1.0))) + deg_to_rad(c.fov) * 0.5 > 1.40: return Vector2(0, PI)
	var y := atan2(f.x, -f.z)
	for q: Vector2 in [Vector2(tx, ty), Vector2(-tx, ty), Vector2(tx, -ty), Vector2(-tx, -ty)]: var r := b.x * q.x + b.y * q.y + f; m = maxf(m, absf(wrapf(atan2(r.x, -r.z) - y, -PI, PI)))
	return Vector2(y, minf(m + 0.28, PI))

static func turned(a: Vector2, b: Vector2) -> bool: return absf(wrapf(a.x - b.x, -PI, PI)) > 0.12 or absf(a.y - b.y) > 0.08

func update(cam: Vector3, wait := false, view := Vector2(0, PI)) -> void:
	for r: Dictionary in _rings: _place(r, cam)
	if _task >= 0 and (wait or WorkerThreadPool.is_task_completed(_task)): WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _apply()
	var g := World.height(cam.x, cam.z)
	if _task < 0 and (cam.distance_to(_last) > 3.0 or turned(view, _view)):
		_last = cam; _view = view
		if cam.y - g > L1 + 40.0:
			for r: Array in _near: r[0].visible = false; r[1].visible = false
			return
		_task = WorkerThreadPool.add_task(_collect.bind(cam, view))
		if wait: WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _apply()

func _block(b: Vector2i) -> Array:
	var l := []
	for j in range(b.y * BLOCK, (b.y + 1) * BLOCK):
		for i in range(b.x * BLOCK, (b.x + 1) * BLOCK):
			var r := hash2(i, j); var x := (i + 0.06 + 0.88 * (r & 255) / 256.0) * CELL; var z := (j + 0.06 + 0.88 * ((r >> 8) & 255) / 256.0) * CELL; var f := at(x, z, 0); var den := f & 15
			if den <= ((r >> 16) & 15): continue
			var k := _mix[(f >> 4) * 16 + ((r >> 20) & 15)]; var s: float = lerpf(SIZE[k][0], SIZE[k][1], ((r >> 24) & 255) / 255.0) * (0.72 + 0.28 * den / 15.0); var a := ((r >> 4) & 1023) / 1023.0 * TAU; var ca := cos(a) * s; var sa := sin(a) * s
			var y := World.height(x, z) - 0.10 * s; var t := 0.86 + 0.28 * ((r >> 12) & 255) / 255.0; l.append([k, Vector3(x, y, z), s, PackedFloat32Array([ca, 0, -sa, x, 0, s, 0, y, sa, 0, ca, z, t, t, t, 0.0])])
	l.append_array(extra.get(b, []))
	return l

func _collect(cam: Vector3, view: Vector2) -> void:
	var bs := BLOCK * CELL; var R := L1 + 6.0; var keep := {}; var out := {}
	for k in KINDS.size(): out[k * 2] = PackedFloat32Array(); out[k * 2 + 1] = PackedFloat32Array()
	for bz in range(floori((cam.z - R) / bs), floori((cam.z + R) / bs) + 1):
		for bx in range(floori((cam.x - R) / bs), floori((cam.x + R) / bs) + 1):
			var id := Vector2i(bx, bz); var l: Array = _blocks[id] if _blocks.has(id) else _block(id); keep[id] = l
			for t: Array in l:
				var d := cam.distance_to(t[1])
				if d > 15.0 and view.y < 3.1 and absf(wrapf(atan2(t[1].x - cam.x, cam.z - t[1].z) - view.x, -PI, PI)) > view.y + 7.0 / d: continue
				if d < L0 + 5.0: out[t[0] * 2].append_array(t[3])
				if d > L0 - 4.0 and d < R: out[t[0] * 2 + 1].append_array(t[3])
	_lock.lock(); _blocks = keep; _out = out; _lock.unlock()

func _apply() -> void:
	var c := _last
	for k in KINDS.size():
		for l in 2:
			var b: PackedFloat32Array = _out[k * 2 + l]; var n := b.size() / 16; var mi: MultiMeshInstance3D = _near[k][l]; mi.visible = n > 0
			if n == 0: continue
			var mm := mi.multimesh
			if mm.instance_count < n: mm.instance_count = nearest_po2(n + 8)
			b.resize(mm.instance_count * 16); mm.buffer = b; mm.visible_instance_count = n; mi.custom_aabb = AABB(c - Vector3(L1 + 20, L1 + 60, L1 + 20), Vector3(L1 + 20, L1 + 60, L1 + 20) * 2.0)

## Trunks within r metres, for collisions: [position, radius]
func trunks(p: Vector3, r: float) -> Array:
	var o := []; _lock.lock(); var b := _blocks; _lock.unlock(); var bs := BLOCK * CELL
	for bz in range(floori((p.z - r) / bs), floori((p.z + r) / bs) + 1):
		for bx in range(floori((p.x - r) / bs), floori((p.x + r) / bs) + 1):
			for t: Array in b.get(Vector2i(bx, bz), []):
				if Vector2(t[1].x - p.x, t[1].z - p.z).length() < r: o.append([t[1], TRUNK[t[0]] * t[2]])
	return o

## for comparisons: other distances at which the detailed trees end
func bands(a: float, b: float) -> void:
	L0 = a; L1 = b; _last = Vector3(1e9, 0, 0)
	for row: Array in _near:
		for l in 2: for s in (row[l] as MultiMeshInstance3D).multimesh.mesh.get_surface_count(): (row[l].multimesh.mesh.surface_get_material(s) as ShaderMaterial).set_shader_parameter("band", Vector2(-10.0, a) if l == 0 else Vector2(a, b))
	for m: ShaderMaterial in _far: var v: Vector4 = m.get_shader_parameter("band"); v.x = b; m.set_shader_parameter("band", v)

func _exit_tree() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task)
