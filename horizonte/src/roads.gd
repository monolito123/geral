class_name Roads
extends Node3D
## Country roads: ribbons draped over the terrain, built in chunks by a worker thread around the camera.
const W := 4.25                                # half width of the asphalt
const STEP := 4.0
const CHUNK := 48                              # samples per chunk
const TURN := 7.0                              # radius of the turning place where a road simply stops (tools/world/stops.py)
var chunks := []                               # {road, from, to, c, lod, node, body}
var pts := []                                  # per road: resampled positions
var len_ := []
var _lay := PackedInt32Array()                 # which of two roads lies on top where they overlap (tools/world/layers.py)
var ends := PackedVector3Array(); var _way := PackedVector2Array()
var _joint := {}                               # ends where a road goes on as another one, but at an angle
var mat: ShaderMaterial
var rail_mat: ShaderMaterial
var _task := -1
var _job: Dictionary
var _res: Dictionary
var _last := Vector3(1e9, 0, 0)
var _reach := 700.0
var _near := 220.0
var _bridge := -1

func setup(quality: int) -> void:
	_reach = [420.0, 650.0, 950.0, 1400.0][quality]; _near = [110.0, 170.0, 240.0, 340.0][quality]
	mat = ShaderMaterial.new(); mat.shader = load("res://shaders/road.gdshader"); Surf.bind(mat); Wet.pair(mat, "road_wet", quality)
	rail_mat = ShaderMaterial.new(); rail_mat.shader = load("res://shaders/metal.gdshader")
	var c: Dictionary = World.info.city
	var bridge: Dictionary = World.info.bridge; var list: Array = World.info.roads.duplicate(); var ga: float = World.height(bridge.x0 - 7.0, bridge.z) - 0.03; var gb: float = World.height(bridge.x1 + 7.0, bridge.z) - 0.03; var bp := []; var bn := roundi((bridge.x1 - bridge.x0 + 14.0) / 8.0)
	for i in bn + 1: var x: float = lerpf(bridge.x0 - 7.0, bridge.x1 + 7.0, float(i) / bn); bp.append([x, bridge.deck if i > 0 and i < bn else (ga if i == 0 else gb), bridge.z])
	list.append({name = "bridge", pts = bp, k = bridge.k}); _bridge = list.size() - 1
	for r: Dictionary in list:
		_lay.append(int(r.k)); var p: Array = r.pts; ends.append(Vector3(p[0][0], p[0][1], p[0][2])); ends.append(Vector3(p[-1][0], p[-1][1], p[-1][2])); _way.append(Vector2(p[1][0] - p[0][0], p[1][2] - p[0][2]).normalized()); _way.append(Vector2(p[-2][0] - p[-1][0], p[-2][2] - p[-1][2]).normalized()); var out := PackedVector3Array(); var carry := 0.0
		for i in p.size() - 1:
			var q := []
			for k: int in [i - 1, i, i + 1, i + 2]: var a: Array = p[clampi(k, 0, p.size() - 1)]; q.append(Vector3(a[0], a[1], a[2]))
			var L: float = q[1].distance_to(q[2]); var s := carry
			while s < L: out.append(q[1].cubic_interpolate(q[2], q[0], q[3], s / L)); s += STEP
			carry = s - L
		out.append(ends[-1]); var id := pts.size(); pts.append(out)
		for a in range(0, out.size() - 1, CHUNK):
			var b := mini(a + CHUNK, out.size() - 1); var m: Vector3 = out[(a + b) / 2]; var inside := true
			for i in range(a, b + 1, 4): inside = inside and absf(out[i].x - c.x) < c.hx - 4.0 and absf(out[i].z - c.z) < c.hz + 8.0
			if not inside: chunks.append({road = id, from = a, to = b, c = m, lod = -1, node = null, body = null})

	# two ends that simply meet are not a junction
	var keep := PackedVector3Array()
	for i in ends.size():
		var near := 0
		for k in ends.size():
			if k != i and ends[i].distance_to(ends[k]) < 9.0: near += 1 if _way[i].dot(_way[k]) < -0.86 else 2
			if k > i and ends[i].distance_to(ends[k]) < 2.0 and _way[i].dot(_way[k]) > -0.99: _joint[i] = true
		if near != 1: keep.append(ends[i])
	ends = keep

func _structure(p: Vector3) -> bool: return p.y - World.height(p.x, p.z) > 1.5

## the last metres climb to street level at the edge of the city
static func _ramp(p: Vector3) -> float:
	var d := maxf(maxf(-3699.0 - p.x, p.x + 269.0), maxf(9781.0 - p.z, p.z - 12491.0)); return 0.24 * clampf(1.0 - d / 14.0, 0.0, 1.0) if d > -3.0 and d < 14.0 else 0.0

func _build(j: Dictionary) -> void:
	var P: PackedVector3Array = pts[j.road]; var st: int = 1 if j.want == 0 else 3; var V := PackedVector3Array(); var N := PackedVector3Array(); var U := PackedVector2Array(); var U2 := PackedVector2Array(); var I := PackedInt32Array()
	var X: Array = [-W - 2.2, -W - 0.5, -W, -W * 0.5, 0.0, W * 0.5, W, W + 0.5, W + 2.2] if j.want == 0 else [-W - 1.5, -W, 0.0, W, W + 1.5]; var n := X.size(); var rows := []; var o: Vector3 = j.c
	var i: int = j.from
	while true: rows.append(mini(i, j.to)); if i >= j.to: break
	else: i += st
	var RV := PackedVector3Array(); var RN := PackedVector3Array(); var RU := PackedVector2Array(); var RI := PackedInt32Array(); var prev := {-1: null, 1: null}; var walls := PackedVector3Array(); var was := false
	for r in rows.size():
		var k: int = rows[r]; var p := P[k]; var t := (P[mini(k + 1, P.size() - 1)] - P[maxi(k - 1, 0)]); t.y = 0; t = t.normalized(); if r == rows.size() - 1 and k < P.size() - 1: p += t * 0.04      # pieces overlap a little, or the ground shines through the seam
		var s := Vector3(-t.z, 0, t.x); var on: bool = j.road == _bridge or _structure(p); var up := Vector3.UP if on else World.normal(p.x, p.z, 3.0)
		var e := 1e9
		for q in ends: e = minf(e, Vector2(q.x - p.x, q.z - p.z).length())
		var lift := 0.014 * _lay[j.road] * clampf(1.6 - e / 40.0, 0.0, 1.0)             # where two roads overlap one lies on top
		for x: float in X:
			var q := p + s * x; var a := absf(x); q.y = (p.y if on else World.height(q.x, q.z)) + (0.07 if a <= W else (0.035 if a < W + 1.0 else -0.35)) + _ramp(q) + lift;
			if on and a > W + 1.0 and p.y - World.height(q.x, q.z) < 8.0: q.y = World.height(q.x, q.z) - 0.8
			V.append(q - o); N.append(up); U.append(Vector2(x, k * STEP)); U2.append(Vector2(e, (1.0 if on else 0.0) + 2.0 * _lay[j.road]))
		if r > 0:
			for x in n - 1:
				var b := (r - 1) * n + x; I.append_array([b, b + n, b + 1, b + 1, b + n, b + n + 1])
				if j.want == 0 and (on or was): walls.append_array([V[b], V[b + 1], V[b + n], V[b + 1], V[b + n + 1], V[b + n]])
		was = on
		if j.want != 0: continue
		# guard rails where the ground falls away, reflector posts elsewhere
		for sd: int in [-1, 1]:
			var e0 := p + s * sd * (W + 0.9); var h0 := (p.y if on else World.height(e0.x, e0.z)); var e1 := p + s * sd * (W + 9.0); var drop := h0 - World.height(e1.x, e1.z)
			if (drop > 2.6 or on) and e > 16.0:
				var g := Vector3(e0.x, h0, e0.z) - o; var pr: Variant = prev[sd]
				if pr != null:
					var b := RV.size(); var out := s * -sd
					for y: Array in [[0.44, 0.0], [0.52, 0.05], [0.60, 0.0], [0.68, 0.05], [0.76, 0.0]]:
						for z: Vector3 in [pr, g]: RV.append(z + Vector3.UP * y[0] + out * y[1]); RN.append((out + Vector3.UP * (0.5 if y[1] > 0.0 else -0.2)).normalized()); RU.append(Vector2(y[0], 0.0))
					for q in 4: var c := b + q * 2; RI.append_array([c, c + 1, c + 2, c + 1, c + 3, c + 2])
					walls.append_array([pr - Vector3.UP * 0.3, g - Vector3.UP * 0.3, g + Vector3.UP * 0.85, pr - Vector3.UP * 0.3, g + Vector3.UP * 0.85, pr + Vector3.UP * 0.85])
				_box(RV, RN, RU, RI, g + s * sd * 0.06 + Vector3.UP * 0.2, Vector3(0.05, 0.52, 0.05), 0.0); prev[sd] = g
			else:
				prev[sd] = null
				if k % 12 == 0 and not on and e > 20.0: var g := Vector3(e0.x, h0, e0.z) - o; _box(RV, RN, RU, RI, g + Vector3.UP * 0.35, Vector3(0.045, 0.55, 0.03), 1.0); _box(RV, RN, RU, RI, g + Vector3.UP * 0.74, Vector3(0.049, 0.055, 0.034), 2.0 if sd > 0 else 3.0)
	for q: Array in World.info.get("stops", []):
		var last := int(q[1]) == 1
		if int(q[0]) == j.road and (j.to == P.size() - 1 if last else j.from == 0): _turn(P[-1] if last else P[0], P[-4] - P[-1] if last else P[3] - P[0], TURN, 0.09, o, 40 if j.want == 0 else 20, 2.0 * (_lay[j.road] + 1), V, N, U, U2, I)
	for e in 2:
		if _joint.has(j.road * 2 + e) and (j.to == P.size() - 1 if e == 1 else j.from == 0): _turn(P[-1] if e == 1 else P[0], Vector3.ZERO, W, 0.062, o, 28 if j.want == 0 else 14, -2.0, V, N, U, U2, I)      # rounds the corner, one layer below all roads
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = N; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_TEX_UV2] = U2; arr[Mesh.ARRAY_INDEX] = I
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr); m.surface_set_material(0, mat)
	if RI.size() > 0:
		var a2 := []; a2.resize(Mesh.ARRAY_MAX); a2[Mesh.ARRAY_VERTEX] = RV; a2[Mesh.ARRAY_NORMAL] = RN; a2[Mesh.ARRAY_TEX_UV] = RU; a2[Mesh.ARRAY_INDEX] = RI; m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a2); m.surface_set_material(1, rail_mat)
	var sh: ConcavePolygonShape3D = null
	if walls.size() > 0: sh = ConcavePolygonShape3D.new(); sh.backface_collision = true; sh.set_faces(walls)
	_res = {mesh = m, shape = sh}

## a round place at the end of a road, open to the side where the road comes from (way); its edge crumbles like that of the road, and wheel tracks run in circles
static func _turn(c: Vector3, way: Vector3, rad: float, top: float, o: Vector3, k: int, lay: float, V: PackedVector3Array, N: PackedVector3Array, U: PackedVector2Array, U2: PackedVector2Array, I: PackedInt32Array) -> void:
	var b := V.size(); var R := [0.0, rad * 0.31, rad * 0.57, rad * 0.8, rad, rad + 0.5, rad + 2.2]; var d := Vector2(way.x, way.z).normalized(); var ct: Dictionary = World.info.city
	for r: float in R:
		for a in k:
			var v := Vector2.from_angle(TAU * a / k) * r; var x := c.x + v.x; var z := c.z + v.y; var s := maxf(r - rad + W, 0.0); s = minf(s, absf(v.cross(d))) if v.dot(d) > 0.0 else s
			var ix: float = ct.hx - absf(x - ct.x); var iz: float = ct.hz - absf(z - ct.z)
			if minf(ix, iz) > 0.0:      # not into the streets of the city
				if ix < iz: x += ix * signf(x - ct.x)
				else: z += iz * signf(z - ct.z)
			V.append(Vector3(x, World.height(x, z) + _ramp(Vector3(x, 0.0, z)) + (top if r <= rad else (top - 0.04 if r < rad + 1.0 else -0.35)), z) - o); N.append(World.normal(x, z, 3.0)); U.append(Vector2(s, 0.0)); U2.append(Vector2(9.0, lay))
	for i in R.size() - 1:
		for a in k: var p := b + i * k + a; var q := b + i * k + (a + 1) % k; I.append_array([p, p + k, q + k, p, q + k, q])

static func _box(V: PackedVector3Array, N: PackedVector3Array, U: PackedVector2Array, I: PackedInt32Array, c: Vector3, h: Vector3, id: float) -> void:
	for f: Array in [[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD], [Vector3.BACK, Vector3.UP, Vector3.LEFT], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT], [Vector3.UP, Vector3.BACK, Vector3.RIGHT]]:
		var b := V.size()
		for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]: V.append(c + (f[0] + f[1] * q.y + f[2] * q.x) * h); N.append(f[0]); U.append(Vector2(q.y, id))
		I.append_array([b, b + 1, b + 2, b, b + 2, b + 3])

func update(cam: Vector3, wait := false) -> void:
	while true:
		if _task >= 0 and (wait or WorkerThreadPool.is_task_completed(_task)): WorkerThreadPool.wait_for_task_completion(_task); _task = -1; _finish()
		if _task >= 0: return
		var best: Variant = null; var bd := 1e9
		for c: Dictionary in chunks:
			var d := cam.distance_to(c.c) - 90.0; var want := -1 if d > _reach * (1.0 if c.lod < 0 else 1.15) else (0 if d < _near * (1.0 if c.lod != 0 else 1.2) else 1)
			if want == c.lod: continue
			if want < 0: c.node.queue_free(); c.node = null; c.lod = -1; _free_body(c); continue
			if d < bd: bd = d; best = c; c.want = want
		if best == null: return
		_job = best; _task = WorkerThreadPool.add_task(_build.bind(best))
		if not wait: return

func _free_body(c: Dictionary) -> void:
	if c.body != null: c.body.queue_free(); c.body = null

func _finish() -> void:
	var c := _job
	if c.node == null: c.node = MeshInstance3D.new(); c.node.position = c.c; c.node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(c.node)
	c.node.mesh = _res.mesh; c.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; c.lod = c.want; _free_body(c)
	if _res.shape != null: var b := StaticBody3D.new(); var s := CollisionShape3D.new(); s.shape = _res.shape; b.add_child(s); b.position = c.c; b.collision_layer = 2; b.collision_mask = 0; add_child(b); c.body = b

func _exit_tree() -> void:
	if _task >= 0: WorkerThreadPool.wait_for_task_completion(_task)
