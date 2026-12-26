class_name Cliffs
extends Node3D
## Rock faces with real depth: every steep 8 m cell of the height map near the camera gets a fine patch that the shader pushes out
## by the depth of photo-scanned cliffs (shaders/cliff.gdshader).

const B := 8                                   # cells per block
const C := 8.0
const REACH := [0.0, 130.0, 260.0, 430.0]
const STEPS := [[0.16, 12, 36, 3.0], [0.42, 6, 18, 4.0], [1.0, 3, 9, 5.0]]      # share of the reach, quads along and down the wall, blur of the depth
var _r := 0.0
var _mi: Array[MultiMeshInstance3D] = []
var _blocks := {}
var _out: Array[PackedFloat32Array] = []
var _task := -1
var _last := Vector3(1e9, 0, 0)
var _view := Vector2(0, PI)
var _lock := Mutex.new()

func setup(quality: int, land: ShaderMaterial) -> void:
	_r = REACH[quality]
	if _r <= 0.0: return
	var mat: ShaderMaterial = land.duplicate(); mat.shader = load("res://shaders/cliff.gdshader"); var L: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/ground/ground.json"))
	mat.set_shader_parameter("skin_end", _r); land.set_shader_parameter("skin_end", _r); mat.set_shader_parameter("wall_depth", Vector2(L[12].depth, L[16].depth))
	for i in STEPS.size():
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.mesh = _patch(STEPS[i][1], STEPS[i][2], STEPS[i][3], mat); var m := MultiMeshInstance3D.new(); m.multimesh = mm; m.visible = false; m.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if i < quality - 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(m); _mi.append(m); _out.append(PackedFloat32Array())

## one cell, x along the wall and z down the slope
func _patch(nx: int, nz: int, lod: float, mat: Material) -> ArrayMesh:
	var v := PackedVector3Array(); var u := PackedVector2Array(); var ix := PackedInt32Array(); var a := []; a.resize(Mesh.ARRAY_MAX)
	for z in nz + 1: for x in nx + 1: v.append(Vector3((float(x) / nx - 0.5) * C, 0, (float(z) / nz - 0.5) * C)); u.append(Vector2(lod, 0))
	for z in nz: for x in nx: var i := z * (nx + 1) + x; ix.append_array([i, i + 1, i + nx + 1, i + 1, i + nx + 2, i + nx + 1])
	a[Mesh.ARRAY_VERTEX] = v; a[Mesh.ARRAY_TEX_UV] = u; a[Mesh.ARRAY_INDEX] = ix; var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a); m.surface_set_material(0, mat); return m

## steep cells of a block: [centre, turned]; the same measure of steepness as in the shader
func _block(b: Vector2i) -> Array:
	var o := []; var h := PackedFloat32Array(); var n := B + 3; h.resize(n * n); var s := PackedByteArray(); var m := B + 1; s.resize(m * m)
	for j in n: for i in n: h[j * n + i] = World.base_height((b.x * B + i - 1) * C, (b.y * B + j - 1) * C)
	for j in m: for i in m:
		var k := (j + 1) * n + i + 1; var gx := (h[k + 1] - h[k - 1]) / (2.0 * C); var gz := (h[k + n] - h[k - n]) / (2.0 * C); s[j * m + i] = 1 if gx * gx + gz * gz > 0.60 and h[k] > 0.3 else 0      # from 38 degrees on
	for j in B: for i in B:
		var a := j * m + i
		if s[a] + s[a + 1] + s[a + m] + s[a + m + 1] == 0: continue
		var k := (j + 1) * n + i + 1; var p := h[k]; var q := h[k + 1]; var r := h[k + n]; var t := h[k + n + 1]; o.append([Vector3((b.x * B + i + 0.5) * C, (p + q + r + t) * 0.25, (b.y * B + j + 0.5) * C), absf(q + t - p - r) > absf(r + t - p - q)])
	return o

func _collect(cam: Vector3, view: Vector2) -> void:
	var keep := {}; var out: Array[PackedFloat32Array] = []; var bs := B * C
	for i in STEPS.size(): out.append(PackedFloat32Array())
	for bz in range(floori((cam.z - _r) / bs), floori((cam.z + _r) / bs) + 1):
		for bx in range(floori((cam.x - _r) / bs), floori((cam.x + _r) / bs) + 1):
			var id := Vector2i(bx, bz); var a: Array = _blocks[id] if _blocks.has(id) else _block(id); keep[id] = a
			for t: Array in a:
				var c: Vector3 = t[0]; var d := cam.distance_to(c)
				if d > _r or (d > 24.0 and view.y < 3.1 and absf(wrapf(atan2(c.x - cam.x, cam.z - c.z) - view.x, -PI, PI)) > view.y + 9.0 / d): continue
				var l := 0
				while d > STEPS[l][0] * _r: l += 1
				out[l].append_array(PackedFloat32Array([0, 0, 1, c.x, 0, 1, 0, c.y, -1, 0, 0, c.z]) if t[1] else PackedFloat32Array([1, 0, 0, c.x, 0, 1, 0, c.y, 0, 0, 1, c.z]))
	_lock.lock(); _blocks = keep; _out = out; _lock.unlock()

func _apply() -> void:
	for i in _mi.size():
		var b := _out[i]; var n := b.size() / 12; _mi[i].visible = n > 0
		if n == 0: continue
		var mm := _mi[i].multimesh
		if mm.instance_count < n: mm.instance_count = nearest_po2(n + 8)
		b.resize(mm.instance_count * 12); mm.buffer = b; mm.visible_instance_count = n; _mi[i].custom_aabb = AABB(_last - Vector3(_r, _r, _r) * 1.1, Vector3(_r, _r, _r) * 2.2)

func update(cam: Vector3, wait := false, view := Vector2(0, PI)) -> void:
	if _r <= 0.0: return
	if _task >= 0 and (wait or WorkerThreadPool.is_task_completed(_task)): WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _apply()
	if _task < 0 and (cam.distance_to(_last) > 4.0 or Flora.turned(view, _view)):
		_last = cam; _view = view; _task = WorkerThreadPool.add_task(_collect.bind(cam, view))
		if wait: WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _apply()

func _exit_tree() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task)
