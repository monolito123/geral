class_name Crowd
extends Node3D
## Passers-by. They walk around the blocks on the pavement, cross at the corners, stop to chat or to read their phones, and get out of the way of vehicles.
const MEN := ["m0", "m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8", "m9"]; const WOMEN := ["f0", "f1", "f2", "f3", "f4", "f5", "f6", "f7"]
const CAP := 24                                # most copies of one person and level of detail at a time
enum { WALK, STAND, CROSS, FLEE, SIT }
class Person:
	var kind := 0; var sex := "m"; var cell := 0; var pos := Vector3.ZERO; var dir := Vector2(1, 0); var want := Vector2(1, 0); var way := PackedVector2Array(); var off := 1.5; var turn := 1; var side := 0; var speed := 1.3; var state := WALK; var clip := 0; var clip2 := 0; var mix := 0.0; var t0 := 0.0; var t1 := 0.0; var wait := 0.0; var size := 1.0; var alive := false; var fixed := false; var v := 0.0; var y := 0.0
var kinds := []; var people: Array[Person] = []; var city: City; var game: Node; var count := 40; var radius := 95.0; var near := 14.0; var mid := 42.0; var clock := 0.0; var night := 0.0; var _rng := RandomNumberGenerator.new(); var _nb := []; var _grid := {}; var blobs: MultiMeshInstance3D; var on := true

func setup(quality: int, c: City) -> void:
	city = c; count = [12, 26, 44, 70][quality]; radius = [60.0, 80.0, 105.0, 130.0][quality]; near = [6.0, 10.0, 15.0, 24.0][quality]; mid = [22.0, 32.0, 45.0, 60.0][quality]; physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; _rng.seed = 5; var tab := {}
	for s: String in ["m", "f"]: tab[s] = [Rig.of(s).table(), Rig.of(s).table_clips()]
	for id: String in MEN + WOMEN:
		var s := id.left(1); var k := {sex = s, mm = [], sh = []}; var shade := ShaderMaterial.new(); shade.shader = load("res://shaders/crowd_shade.gdshader"); shade.set_shader_parameter("poses", tab[s][0]); shade.set_shader_parameter("clips", tab[s][1]); var body := ShaderMaterial.new(); body.shader = load("res://shaders/crowd.gdshader"); var hair := ShaderMaterial.new(); hair.shader = load("res://shaders/crowd_hair.gdshader"); var tc := Tex.load2d("res://data/ppl/%s_c.ktx2" % id); var tn := Tex.load2d("res://data/ppl/%s_n.ktx2" % id)
		for m: ShaderMaterial in [body, hair]: Surf.bind(m); m.set_shader_parameter("t_c", tc); m.set_shader_parameter("t_n", tn); m.set_shader_parameter("poses", tab[s][0]); m.set_shader_parameter("clips", tab[s][1])
		for l in 3:
			var me: ArrayMesh = load("res://data/ppl/%s_%d.res" % [id, l]); for i in me.get_surface_count(): me.surface_set_material(i, hair if me.surface_get_name(i) == "hair" else body)
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_custom_data = true; mm.mesh = me; mm.instance_count = CAP; mm.visible_instance_count = 0; mm.custom_aabb = AABB(Vector3(-20000, -100, -20000), Vector3(40000, 3000, 40000)); var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); k.mm.append(mm)
			if l > 0 and quality > 0: var sm := mm.duplicate() as MultiMesh; sm.instance_count = CAP; sm.visible_instance_count = 0; var si := MultiMeshInstance3D.new(); si.multimesh = sm; si.material_override = shade; si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY; add_child(si); k.sh.append(sm)
		kinds.append(k)
	_graph()
	for i in count: people.append(_new())
	blobs = MultiMeshInstance3D.new(); var bm := MultiMesh.new(); bm.transform_format = MultiMesh.TRANSFORM_3D; var qm := QuadMesh.new(); qm.size = Vector2(1.1, 1.1); qm.orientation = PlaneMesh.FACE_Y; bm.mesh = qm; bm.instance_count = count + 8; bm.visible_instance_count = 0; bm.custom_aabb = AABB(Vector3(-20000, -100, -20000), Vector3(40000, 3000, 40000)); blobs.multimesh = bm; var mt := ShaderMaterial.new(); mt.shader = load("res://shaders/contact.gdshader"); mt.set_shader_parameter("half_size", Vector2(0.10, 0.12)); mt.set_shader_parameter("soft", 0.42); mt.set_shader_parameter("strength", 0.55); blobs.material_override = mt; blobs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(blobs)

func _new() -> Person:
	var p := Person.new(); p.kind = _rng.randi() % kinds.size(); p.sex = kinds[p.kind].sex; p.size = _rng.randf_range(0.95, 1.05); return p

## kerb rectangle of a block, and which block lies across each of its four sides
func _kerb(i: int) -> Rect2: var c := city.cells; var k := i * 12; return Rect2(c[k] + c[k + 4], c[k + 2] + c[k + 6], c[k + 1] - c[k + 5] - c[k] - c[k + 4], c[k + 3] - c[k + 7] - c[k + 2] - c[k + 6])
static func walk_w(hw: float) -> float: return 5.0 if hw > 8.0 else (3.4 if hw > 4.0 else 2.3)
func _graph() -> void:
	for i in city.n_cells:
		var r := _kerb(i)
		for gx in range(floori(r.position.x / 100.0), floori(r.end.x / 100.0) + 1):
			for gz in range(floori(r.position.y / 100.0), floori(r.end.y / 100.0) + 1):
				var key := Vector2i(gx, gz)
				if not _grid.has(key): _grid[key] = []
				_grid[key].append(i)
func block_at(x: float, z: float) -> int:
	for i: int in _grid.get(Vector2i(floori(x / 100.0), floori(z / 100.0)), []):
		if _kerb(i).has_point(Vector2(x, z)): return i
	return -1
## corners 0 (x0 z0), 1 (x1 z0), 2 (x1 z1), 3 (x0 z1), moved inwards by the walker's distance from the kerb
func _corner(i: int, j: int, off: float) -> Vector2:
	var r := _kerb(i); var c := city.cells; var k := i * 12; var fx := clampf(walk_w(c[k + 4 if j == 0 or j == 3 else k + 5]) / 5.0, 0.55, 1.0) * off; var fz := clampf(walk_w(c[k + 6 if j < 2 else k + 7]) / 5.0, 0.55, 1.0) * off
	return Vector2(r.position.x + fx if j == 0 or j == 3 else r.end.x - fx, r.position.y + fz if j < 2 else r.end.y - fz)
## the block on the other side of the street at corner j, along x or z; -1 if the pavements do not line up
func _over(i: int, j: int, along_x: bool) -> int:
	var r := _kerb(i); var c := city.cells; var k := i * 12; var K := Vector2(r.position.x if j == 0 or j == 3 else r.end.x, r.position.y if j < 2 else r.end.y); var o := Vector2(2.6 if j == 0 or j == 3 else -2.6, 2.6 if j < 2 else -2.6)
	var n := block_at(K.x - signf(o.x) * (2.0 * c[k + 4 if o.x > 0.0 else k + 5] + 2.0), K.y + o.y) if along_x else block_at(K.x + o.x, K.y - signf(o.y) * (2.0 * c[k + 6 if o.y > 0.0 else k + 7] + 2.0))
	if n < 0: return -1
	var q := _kerb(n); var jn: int = ([1, 0, 3, 2] if along_x else [3, 2, 1, 0])[j]; var L := Vector2(q.position.x if jn == 0 or jn == 3 else q.end.x, q.position.y if jn < 2 else q.end.y); return n if absf((L.y - K.y) if along_x else (L.x - K.x)) < 0.8 else -1
func ground(x: float, z: float) -> float:
	var i := block_at(x, z)
	if i < 0: return City.STREET
	var r := _kerb(i); var k := city.cells[i * 12 + 11]; var d := Vector2(minf(x - r.position.x, r.end.x - x), minf(z - r.position.y, r.end.y - z)); var e := minf(d.x, d.y) if d.x > k or d.y > k else k - Vector2(k - d.x, k - d.y).length(); return City.STREET + City.WALK * smoothstep(-0.12, 0.10, e)

## traffic lights: one cycle of 48 s everywhere, shifted from crossing to crossing. 0 z-traffic goes, 1 amber, 2 x-traffic goes, 3 amber
static func light(x: float, z: float, t: float) -> Vector2:
	var u := fposmod(t + 48.0 * fposmod(sin(roundf(x) * 0.37 + roundf(z) * 0.71) * 43.7, 1.0), 48.0); return Vector2(0, u) if u < 20.0 else (Vector2(1, u - 20.0) if u < 24.0 else (Vector2(2, u - 24.0) if u < 44.0 else Vector2(3, u - 44.0)))

func _place(p: Person, c: Vector3, fwd: Vector3, first: bool) -> bool:
	for tries in 14:
		var a := _rng.randf() * TAU; var r := radius * (sqrt(_rng.randf()) if first else _rng.randf_range(0.82, 1.0)); var x := c.x + cos(a) * r; var z := c.z + sin(a) * r
		if not first and r < radius * 0.95 and Vector3(cos(a), 0, sin(a)).dot(fwd) > 0.6 and _rng.randf() < 0.7: continue
		var i := block_at(x, z)
		if i < 0: continue
		var kind := int(city.cells[i * 12 + 8])
		if _rng.randf() > [0.28, 0.8, 1.0, 1.0, 0.75, 0.15][kind]: continue
		p.cell = i; p.turn = 1 if _rng.randf() < 0.5 else -1; p.off = _rng.randf_range(1.5, 3.7); p.side = _rng.randi() % 4; var A := _corner(i, p.side, p.off); var B := _corner(i, (p.side + p.turn) & 3, p.off); var t := clampf((Vector2(x, z) - A).dot(B - A) / maxf((B - A).length_squared(), 1.0), 0.03, 0.97); var q := A.lerp(B, t)
		if not first and Vector2(c.x, c.z).distance_to(q) < radius * 0.45: continue
		p.pos = Vector3(q.x, ground(q.x, q.y), q.y); p.dir = (B - A).normalized(); p.way = PackedVector2Array([B]); p.side = (p.side + p.turn) & 3; p.alive = true; p.state = WALK; p.clip = [0, 0, 1, 2][_rng.randi() % 4]; p.mix = 0.0; p.t0 = _rng.randf() * 8.0; p.v = _pace(p); p.wait = 0.0
		if _rng.randf() < 0.16: _stand(p)
		return true
	p.alive = false; return false
func _pace(p: Person) -> float: return Rig.of(p.sex).clips[Rig.of(p.sex).names[p.clip2 if p.mix > 0.5 else p.clip]].speed * p.size
func _change(p: Person, clip: int, from_start := false) -> void:
	if (p.mix > 0.0 and p.clip2 == clip) or (p.mix <= 0.0 and p.clip == clip): return
	if p.mix > 0.5: p.clip = p.clip2; p.t0 = p.t1
	p.clip2 = clip; p.mix = 0.01; var L := Rig.of(p.sex).length(Rig.of(p.sex).names[clip]); p.t1 = L - fmod(clock, L) if from_start else _rng.randf() * L
func _stand(p: Person) -> void: p.state = STAND; p.wait = _rng.randf_range(4.0, 22.0); _change(p, [5, 6, 7, 8, 8][_rng.randi() % 5]); if p.wait > 10.0 and _rng.randf() < 0.4: p.want = p.dir.orthogonal() * (1.0 if _rng.randf() < 0.5 else -1.0)

func _next(p: Person) -> void:
	var j := p.side; var ax := absf(p.dir.x) > absf(p.dir.y); var u := _rng.randf(); var n := -1; var along := ax
	if u < 0.42: n = _over(p.cell, j, ax)
	elif u < 0.62: along = not ax; n = _over(p.cell, j, not ax)
	if n < 0: p.side = (j + p.turn) & 3; p.way = PackedVector2Array([_corner(p.cell, p.side, p.off)]); p.state = WALK; return
	var jn: int = ([1, 0, 3, 2] if along else [3, 2, 1, 0])[j]; var a := _corner(p.cell, j, p.off); var b := _corner(n, jn, p.off); var z := clampf(p.off, 1.4, 3.6)
	# on the stripes, 2.6 m from the crossing street
	p.state = CROSS; p.way = PackedVector2Array([a, b]); p.wait = -1.0; p.cell = n; p.side = jn; p.turn = -p.turn if along != ax else p.turn
	var r := _kerb(n)
	if along: p.way[0].y = p.way[1].y
	else: p.way[0].x = p.way[1].x
	if r.size.x < 0.0 or z < 0.0: p.state = WALK

func update(c: Vector3, fwd: Vector3, dt: float, threats: Array, player := Vector3(1e9, 0, 0)) -> void:
	clock += dt; var here := on and City.inside(c.x, c.z) or (on and c.x > City.OX - 60.0 and c.x < -190.0 and c.z > City.OZ - 60.0 and c.z < 12560.0); visible = here and c.y < 160.0
	if not visible: return
	var share := lerpf(1.0, 0.35, night); var n_on := int(people.size() * share); var idx := {}; var nb := 0; var bm := blobs.multimesh
	for k in kinds.size():
		for l in 3: idx[k * 3 + l] = 0
	for pi in people.size():
		var p := people[pi]; var d := Vector2(p.pos.x - c.x, p.pos.z - c.z).length()
		if not p.fixed:
			if pi >= n_on: p.alive = false; continue
			if not p.alive or d > radius * 1.12: _place(p, c, fwd, not p.alive and clock < 1.0 + dt); d = Vector2(p.pos.x - c.x, p.pos.z - c.z).length()
			if not p.alive: continue
			_walk(p, dt, threats, player)
		elif d > radius * 1.3: continue
		if p.mix > 0.0:
			p.mix += dt * 3.2
			if p.mix >= 1.0: p.clip = p.clip2; p.t0 = p.t1; p.mix = 0.0
		var l := 0 if d < near else (1 if d < mid else 2); var kk := p.kind * 3 + l; var to := p.pos - c
		if idx[kk] >= CAP or (d > 14.0 and to.dot(fwd) < -0.1 * d): continue
		var mm: MultiMesh = kinds[p.kind].mm[l]; var i: int = idx[kk]; idx[kk] = i + 1; var a := atan2(p.dir.x, p.dir.y); mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, a).scaled(Vector3.ONE * p.size), p.pos)); mm.set_instance_custom_data(i, Color(p.clip + 16 * p.clip2, p.mix, p.t0, p.t1))
		if l < 2 and kinds[p.kind].sh.size() > 1: var sm: MultiMesh = kinds[p.kind].sh[l]; sm.set_instance_transform(i, mm.get_instance_transform(i)); sm.set_instance_custom_data(i, mm.get_instance_custom_data(i))
		if d < 40.0 and nb < bm.instance_count: bm.set_instance_transform(nb, Transform3D(Basis.IDENTITY, p.pos + Vector3(0, 0.015, 0))); nb += 1
	bm.visible_instance_count = nb
	for k in kinds.size():
		for l in 3: kinds[k].mm[l].visible_instance_count = idx[k * 3 + l]
		for l in kinds[k].sh.size(): kinds[k].sh[l].visible_instance_count = idx[k * 3 + l]

func _walk(p: Person, dt: float, threats: Array, player: Vector3) -> void:
	var at := Vector2(p.pos.x, p.pos.z); var go := 0.0; var push := Vector2.ZERO
	# vehicles: whoever is about to be reached runs to the side
	for t: Array in threats:                       # position, velocity, half length, half width
		var rel := at - Vector2(t[0].x, t[0].z); var v := Vector2(t[1].x, t[1].z); var sp := v.length(); var f := v / sp if sp > 0.5 else Vector2(t[4].x, t[4].z); var al := rel.dot(f); var la := rel.dot(f.orthogonal()); var hw: float = t[3]
		if sp > 2.5 and al > -t[2] and al < t[2] + sp * 1.5 + 1.0 and absf(la) < hw + 0.9: p.state = FLEE; p.wait = 0.7; p.want = f.orthogonal() * (1.0 if la >= 0.0 else -1.0); _change(p, 3)
		if absf(al) < t[2] + 0.35 and absf(la) < hw + 0.35: push += f.orthogonal() * signf(la + 1e-3) * (hw + 0.36 - absf(la))
	match p.state:
		FLEE:
			p.wait -= dt; go = 3.0
			if p.wait <= 0.0: p.state = STAND; p.wait = 2.5; _change(p, 6)
		STAND:
			p.wait -= dt
			if p.wait <= 0.0: p.state = WALK; _change(p, [0, 0, 1, 2][_rng.randi() % 4]); if p.way.is_empty(): _next(p)
		_:
			if p.way.is_empty(): _next(p)
			var to := p.way[0] - at; var L := to.length()
			if p.state == CROSS and p.way.size() == 1 and p.wait < 0.0:          # at the kerb: wait for the light
				var ax := absf(to.x) > absf(to.y); var q := _kerb(p.cell); var c := city.cells; var k := p.cell * 12; var ix: float = c[k] if p.way[0].x < q.get_center().x else c[k + 1]; var iz: float = c[k + 2] if p.way[0].y < q.get_center().y else c[k + 3]; var li := light(ix, iz, clock); var ok := int(li.x) == (0 if not ax else 2) and li.y < (7.0 if L > 13.0 else 12.0)
				if ok or L < 7.5: p.wait = 0.0; _change(p, 0)
				else: _change(p, [5, 6, 7][int(p.t0 * 7.0) % 3]); p.want = to / maxf(L, 0.01)
			if p.wait >= 0.0 or p.state == WALK or p.way.size() > 1: go = _pace(p); p.want = to / maxf(L, 0.01)
			if L < 0.5 + 0.2 * p.v:
				p.way.remove_at(0)
				if p.way.is_empty():
					if p.state == CROSS: p.state = WALK; p.wait = 0.0; p.side = (p.side + p.turn) & 3; p.way.append(_corner(p.cell, p.side, p.off))
					elif _rng.randf() < 0.07: _stand(p); p.way.append(_corner(p.cell, (p.side + p.turn) & 3, p.off)); p.side = (p.side + p.turn) & 3
					else: _next(p)
			elif p.state == WALK and _rng.randf() < dt * 0.006: _stand(p)
	var pr := at - Vector2(player.x, player.z); var pd := pr.length()
	if pd < 1.5:                                    # makes room for the player
		push += pr / maxf(pd, 0.05) * maxf(0.62 - pd, 0.0); if go > 0.0 and pr.dot(p.dir) < 0.0: p.want = (p.want + p.dir.orthogonal() * (0.9 if p.dir.orthogonal().dot(pr) >= 0.0 else -0.9)).normalized()
	p.v = move_toward(p.v, go, dt * 4.5); var da := p.dir.angle_to(p.want); p.dir = p.dir.rotated(clampf(da, -dt * 4.0, dt * 4.0)).normalized(); at += p.dir * p.v * dt + push; p.pos = Vector3(at.x, ground(at.x, at.y), at.y)

## somebody who stays: on a bench, at a table, in a conversation
func add_fixed(kind: int, pos: Vector3, heading: float, clip: int) -> Person:
	var p := _new(); p.kind = kind % kinds.size(); p.sex = kinds[p.kind].sex; p.fixed = true; p.alive = true; p.pos = pos; p.dir = Vector2(sin(heading), cos(heading)); p.clip = clip; p.t0 = _rng.randf() * 10.0; people.append(p); return p
