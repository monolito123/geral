class_name Ground
extends Node3D
## The 2 m height grid around the player, shared by the grass (as a wrapping texture) and by physics (as height-field tiles).
const N := 128                                 # nodes, 2 m apart
const T := 32                                  # collision tile, in cells (64 m)
var tex: ImageTexture
var _d := PackedFloat32Array()
var _have := PackedInt64Array()                # which world node each slot holds
var _c := Vector2i(1 << 30, 0)
var _task := -1
var _tiles := {}
var _dirty := false
var focus := Vector3(1e9, 0, 0)
var solid := true                              # collision tiles wanted

func _init() -> void:
	_d.resize(N * N); _have.resize(N * N); _have.fill(-1); tex = ImageTexture.create_from_image(Image.create_from_data(N, N, false, Image.FORMAT_RF, _d.to_byte_array())); World._set_global(&"w_local", tex)

func _fill(cx: int, cz: int) -> void:
	for z in range(cz - N / 2, cz + N / 2):
		for x in range(cx - N / 2, cx + N / 2):
			var i := (z & 127) * N + (x & 127); var id := (z + 65536) * 262144 + x + 65536
			if _have[i] != id: _d[i] = World._node(x, z); _have[i] = id

func update(p: Vector3, wait := false) -> void:
	if _task >= 0 and (wait or WorkerThreadPool.is_task_completed(_task)):
		WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _dirty = true
	if _dirty: _dirty = false; tex.update(Image.create_from_data(N, N, false, Image.FORMAT_RF, _d.to_byte_array())); _solids()
	var c := Vector2i(roundi(p.x * 0.5), roundi(p.z * 0.5))
	if _task < 0 and (absi(c.x - _c.x) > 3 or absi(c.y - _c.y) > 3) and (wait or p.y - World.base_height(p.x, p.z) < 260.0):
		_c = c; focus = p; _task = WorkerThreadPool.add_task(_fill.bind(c.x, c.y))
		if wait: update(p, true)

func _solids() -> void:
	# tiles fully inside the filled window
	var want := {}
	if solid:
		for j in range(floori((_c.y - 40) / float(T)), floori((_c.y + 40) / float(T)) + 1):
			for i in range(floori((_c.x - 40) / float(T)), floori((_c.x + 40) / float(T)) + 1):
				if i * T >= _c.x - N / 2 and (i + 1) * T < _c.x + N / 2 and j * T >= _c.y - N / 2 and (j + 1) * T < _c.y + N / 2: want[Vector2i(i, j)] = true
	for k: Vector2i in _tiles.keys():
		if not want.has(k) and (absi(k.x * T + 16 - _c.x) > 72 or absi(k.y * T + 16 - _c.y) > 72 or not solid): _tiles[k].queue_free(); _tiles.erase(k)
	for k: Vector2i in want:
		if _tiles.has(k): continue
		var m := PackedFloat32Array(); m.resize((T + 1) * (T + 1))
		for z in T + 1:
			for x in T + 1: m[z * (T + 1) + x] = _d[((k.y * T + z) & 127) * N + ((k.x * T + x) & 127)] * 0.5
		var h := HeightMapShape3D.new(); h.map_width = T + 1; h.map_depth = T + 1; h.map_data = m; var s := CollisionShape3D.new(); s.shape = h; s.scale = Vector3.ONE * 2.0
		var b := StaticBody3D.new(); b.collision_layer = 1; b.collision_mask = 0; b.position = Vector3((k.x + 0.5) * T * 2.0, 0, (k.y + 0.5) * T * 2.0); b.add_child(s); add_child(b); _tiles[k] = b

func ready_at(p: Vector3) -> bool: return _tiles.has(Vector2i(floori(p.x * 0.5 / T), floori(p.z * 0.5 / T)))
func _exit_tree() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task)
