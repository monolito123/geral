class_name Walker
extends CharacterBody3D
## The player on foot, and the visible driver, pilot or skipper. Clips are blended by speed with the steps kept in phase; feet follow the slope,
## hands go to the controls, and there is a crawl stroke for deep water.
const WALK := 1.45; const JOG := 3.4; const RUN := 6.2
var sex := "m"; var rig: Rig; var vis := Node3D.new(); var mats: Array[ShaderMaterial] = []; var hair: Array[MeshInstance3D] = []; var parts: Array[MeshInstance3D] = []
var move := Vector2.ZERO; var fast := false; var jump := false; var heading := 0.0; var look := Vector2.ZERO        # wanted direction in the world (x east, y north), view of the camera (yaw, pitch)
var swim := false; var grounded := true; var v := 0.0; var phase := 0.0; var air := 0.0; var stepped := 0; var surf := 0; var depth := 0.0
var pose: Array[Transform3D] = []; var _l: Array[Quaternion] = []; var _m: Array[Quaternion] = []; var _out := PackedVector4Array(); var _idle := 0.0; var _lean := Vector2.ZERO; var _yaw := 0.0; var _kd := Vector2.ZERO; var _drop := 0.0; var _air := 0.0; var _swim := 0.0; var _still := 0.0; var _head := Vector2.ZERO; var _ph := 0.0; var _land := 0.0
var at_controls := {}                                                       # hips, hands and feet when sitting or standing in a vehicle
var first := false; var blob: MeshInstance3D; var shape := CollisionShape3D.new(); static var game: Node

func _init(who := "m") -> void:
	collision_layer = 16; collision_mask = 1 | 2 | 4 | 8; floor_max_angle = deg_to_rad(52.0); floor_snap_length = 0.35; safe_margin = 0.02; platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_ADD_VELOCITY; var c := CapsuleShape3D.new(); c.radius = 0.27; c.height = 1.76; shape.shape = c; shape.position.y = 0.89; add_child(shape); add_child(vis); pose.resize(Rig.N); _l.resize(Rig.N); _m.resize(Rig.N); _out.resize(Rig.N * 3); blob = Vehicle.contact(vis, Vector2(0.10, 0.12), 0.42, 0.55); dress(who)

func dress(who: String) -> void:
	sex = who; rig = Rig.of(who); for p in parts: p.queue_free()
	parts.clear(); hair.clear(); mats.clear(); var id := "hero_" + who; var tc := Tex.load2d("res://data/ppl/%s_c.ktx2" % id, 0); var tn := Tex.load2d("res://data/ppl/%s_n.ktx2" % id, 0)
	for s: String in ["hero", "hero_hair"]: var m := ShaderMaterial.new(); m.shader = load("res://shaders/%s.gdshader" % s); Surf.bind(m); m.set_shader_parameter("t_c", tc); m.set_shader_parameter("t_n", tn); mats.append(m)
	var lim := [0.0, 14.0, 45.0, 400.0]
	for l in 3:
		var me: ArrayMesh = load("res://data/ppl/%s_%d.res" % [id, l])
		for i in me.get_surface_count():
			var one := ArrayMesh.new(); one.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, me.surface_get_arrays(i), [], {}, (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES)
			var h := me.surface_get_name(i) == "hair"; var n := MeshInstance3D.new(); n.mesh = one; n.material_override = mats[1 if h else 0]; n.custom_aabb = AABB(Vector3(-1.2, -0.4, -1.2), Vector3(2.4, 2.7, 2.4)); n.visibility_range_begin = lim[l]; n.visibility_range_end = lim[l + 1]; vis.add_child(n); parts.append(n)
			if h: hair.append(n)
	for i in Rig.N: pose[i] = rig.bind[i]

func place(p: Vector3, h := 0.0) -> void: global_position = p; heading = h; velocity = Vector3.ZERO; v = 0.0; _yaw = h; reset_physics_interpolation()

func _physics_process(dt: float) -> void:
	if not at_controls.is_empty(): return
	var p := global_position; var wl: float = World.water_level(p.x, p.z); var sea := wl <= 0.01; var wh: float = wl + (game.ocean.height(p.x, p.z) if sea and game != null and World.height(p.x, p.z) < 0.5 else 0.0); depth = wh - p.y if World.height(p.x, p.z) < wl + 0.3 else 0.0; swim = depth > (1.15 if swim else 1.32); var m := move.limit_length(1.0); var want := m.length(); var top := RUN if fast else (JOG if want > 0.62 else WALK / 0.62)
	if swim: top = 2.0 if fast else 1.3
	elif depth > 0.25: top *= 1.0 - 0.55 * clampf((depth - 0.25) / 0.9, 0.0, 1.0)
	surf = Vehicle.surface(p.x, p.z) if Engine.get_physics_frames() % 10 == 0 else surf
	if surf == 4 or surf == 3: top *= 0.86
	var dir := Vector3(m.x, 0, -m.y).normalized() if want > 0.05 else Vector3.ZERO; var goal := dir * top * want; var hv := Vector3(velocity.x, 0, velocity.z); var acc := 9.0 if grounded or swim else 1.6; hv = hv.move_toward(goal, acc * dt * (1.4 if want < 0.05 else 1.0))
	if want > 0.05: heading = lerp_angle(heading, atan2(dir.x, -dir.z), 1.0 - exp(-dt * (8.0 if grounded else 3.0)))
	velocity.x = hv.x; velocity.z = hv.z
	if swim: velocity.y = lerpf(velocity.y, clampf((depth - 1.28) * 2.4, -1.5, 2.2), 1.0 - exp(-dt * 5.0)); air = 0.0
	else:
		if grounded and jump: velocity.y = 4.3; grounded = false
		else: velocity.y -= 9.81 * dt
	jump = false; velocity.y = maxf(velocity.y, -55.0); var vy := velocity.y; move_and_slide(); grounded = is_on_floor() or swim
	# low steps and kerbs
	if is_on_wall() and grounded and want > 0.1:
		var up := Vector3(0, 0.36, 0); var ahead := dir * 0.22
		if not test_move(global_transform, up) and not test_move(global_transform.translated(up), ahead): global_position += up + ahead * 0.5; velocity.y = 0.0; apply_floor_snap()
	if grounded:
		if air > 0.25 and vy < -4.0: _land = clampf(-vy * 0.03, 0.0, 0.35)
		air = 0.0
	else: air += dt
	var g := World.height(global_position.x, global_position.z)
	if global_position.y < g - 1.5 and not _below(global_position): global_position.y = g + 0.1; velocity.y = 0.0
	v = Vector2(get_real_velocity().x, get_real_velocity().z).length()
func _below(p: Vector3) -> bool: return game != null and game.structure_below(p + Vector3(0, 0.5, 0))

func _process(dt: float) -> void:
	dt = minf(dt, 0.1); var g := pose
	if at_controls.is_empty(): _on_foot(g, dt)
	else: _controls(g, dt)
	rig.rows(g, _out)
	for m in mats: m.set_shader_parameter("pose", _out)

## clips either side of the present speed, weight between them, stride length
func _gait(s: float) -> Array:
	var c := rig.clips; var w: float = c.walk.speed; var j: float = c.jog.speed; var r: float = c.run.speed
	if s < w: return ["walk", "walk", 0.0, w * rig.length("walk")]
	if s < j: var t := (s - w) / (j - w); t = smoothstep(0.25, 0.75, t); return ["walk", "jog", t, lerpf(w * rig.length("walk"), j * rig.length("jog"), t)]
	var t := clampf((s - j) / (r - j), 0.0, 1.0); return ["jog", "run", t, lerpf(j * rig.length("jog"), r * rig.length("run"), t)]
func _mix(a: Array[Quaternion], b: Array[Quaternion], w: float) -> void:
	if w <= 0.001: return
	for i in Rig.N: a[i] = a[i].slerp(b[i], w)

func _on_foot(g: Array[Transform3D], dt: float) -> void:
	var s := v; var gait := _gait(s); var k := clampf(s / 1.0, 0.0, 1.0); k = k * k * (3.0 - 2.0 * k); var old := phase; phase = fposmod(phase + s / maxf(gait[3], 0.1) * dt * (1.0 if s > 0.05 else 0.0), 1.0); var step := int(phase * 2.0) != int(old * 2.0)
	if step and grounded and s > 0.4 and not swim: stepped += 1
	var root := rig.sample(gait[0], phase, _l)
	if gait[2] > 0.001: var r2 := rig.sample(gait[1], phase, _m); _mix(_l, _m, gait[2]); root = root.lerp(r2, gait[2])
	# standing: mostly breathing, now and then a look around
	_idle += dt; _still = _still + dt if s < 0.1 else 0.0
	if k < 0.999:
		var r3 := rig.sample("stand", _idle / rig.length("stand"), _m); if _still > 14.0: var L := rig.length("look"); var u := fmod(_still - 14.0, L + 12.0); if u < L: var b: Array[Quaternion] = []; b.resize(Rig.N); rig.sample("look", u / L, b); _mix(_m, b, smoothstep(0.0, 0.8, u) * smoothstep(0.0, 0.8, L - u))
		_mix(_m, _l, k); for i in Rig.N: _l[i] = _m[i]
		root = r3.lerp(root, k)
	# in the air: a wide stride held still
	_air = move_toward(_air, 1.0 if air > 0.12 else 0.0, dt * 6.0)
	if _air > 0.001: var ra := rig.sample("run", 0.62, _m); _mix(_l, _m, _air * 0.8); root = root.lerp(ra, _air * 0.5)
	_land = move_toward(_land, 0.0, dt * 1.1); rig.fk(_l, Vector3(root.x, root.y, 0.0), g)
	# body: lean into turns and into the run, or lie down to swim
	var dy := wrapf(heading - _yaw, -PI, PI); _yaw = heading; _lean = _lean.lerp(Vector2(clampf(dy / maxf(dt, 0.001) * s * 0.035, -0.28, 0.28), clampf((s - 2.0) * 0.012, 0.0, 0.06)), 1.0 - exp(-dt * 6.0)); vis.rotation = Vector3(0, PI - heading, 0); _swim = move_toward(_swim, 1.0 if swim else 0.0, dt * 2.2)
	if _swim > 0.0: _crawl(g, dt, s)
	else:
		var tilt := Basis(Vector3.BACK, _lean.x) * Basis(Vector3.RIGHT, _lean.y); for i in Rig.N: g[i] = Transform3D(tilt * g[i].basis, tilt * g[i].origin)
		if grounded: _feet(g, dt)
	_gaze(g, dt, wrapf(look.x - heading, -PI, PI) if s < 4.0 else 0.0, look.y); vis.position.y = -_land * sin(clampf(_land / 0.35, 0.0, 1.0) * PI) * 0.6

## head and neck follow the camera a little
func _gaze(g: Array[Transform3D], dt: float, yaw: float, pitch: float) -> void:
	var w := 1.0 - _swim; var t := Vector2(clampf(yaw, -1.0, 1.0) if absf(yaw) < 1.9 else 0.0, clampf(pitch + 0.12, -0.5, 0.45)) * w; _head = _head.lerp(t, 1.0 - exp(-dt * 4.0))
	for b: Array in [[Rig.SPINE2, 0.18], [Rig.NECK, 0.3], [Rig.HEAD, 0.42]]: rig.bend(g, b[0], Basis(Vector3.UP, -_head.x * b[1]) * Basis(Vector3.RIGHT, -_head.y * b[1]))

## height of the ground below a point, from the world's own data and from whatever stands there
func _floor(x: float, z: float) -> float:
	var y := global_position.y; var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, y + 0.7, z), Vector3(x, y - 0.8, z), collision_mask, [get_rid()])); return hit.position.y - y if not hit.is_empty() else 0.0
func _feet(g: Array[Transform3D], dt: float) -> void:
	if get_viewport().get_camera_3d() and get_viewport().get_camera_3d().global_position.distance_squared_to(global_position) > 900.0: return
	var B := Basis(Vector3.UP, vis.rotation.y); var o := vis.global_position; var d := Vector2.ZERO; var F := [Rig.L_FOOT, Rig.R_FOOT]
	for i in 2: var f := o + B * g[F[i]].origin; d[i] = clampf(_floor(f.x, f.z), -0.34, 0.34)
	_kd = _kd.lerp(d, 1.0 - exp(-dt * 16.0)); _drop = lerpf(_drop, minf(minf(_kd.x, _kd.y), 0.0), 1.0 - exp(-dt * 10.0))
	if absf(_kd.x) + absf(_kd.y) < 0.012: return
	for i in Rig.N: g[i].origin.y += _drop
	for i in 2: var a: int = [Rig.L_THIGH, Rig.R_THIGH][i]; var fb := g[F[i]].basis; rig.reach(g, a, g[F[i]].origin + Vector3(0, _kd[i] - _drop, 0), Vector3(0, 0, 1)); rig.bend(g, F[i], fb * g[F[i]].basis.inverse())

func _crawl(g: Array[Transform3D], dt: float, s: float) -> void:
	_ph = fposmod(_ph + dt * lerpf(0.45, 0.72, clampf(s / 1.6, 0.0, 1.0)), 1.0); var fwd := clampf(s / 0.7, 0.0, 1.0); fwd = fwd * fwd * (3.0 - 2.0 * fwd); var a := _ph * TAU; var t := _swim * lerpf(0.30, 1.36, fwd); var roll := sin(a) * 0.38 * fwd * _swim; var tilt := Basis(Vector3.RIGHT, t) * Basis(Vector3.UP, roll); var hip := g[0].origin; var o := Vector3(0, lerpf(hip.y, lerpf(0.78, 1.05, fwd), _swim), 0.0)
	for i in range(Rig.N - 1, -1, -1): g[i] = Transform3D(tilt * g[i].basis, o + tilt * (g[i].origin - hip))
	for k in 2:
		var sg := -1.0 if k == 0 else 1.0; var arm: int = [Rig.L_ARM, Rig.R_ARM][k]; var th: int = [Rig.L_THIGH, Rig.R_THIGH][k]; var u := a + (0.0 if k == 0 else PI); var sh := g[arm].origin
		# hands draw a long oval beside the body; treading water draws small circles in front of the chest
		var oval := tilt * Vector3(-sg * (0.16 + 0.10 * absf(sin(u))), cos(u) * 0.60 + 0.02, -sin(u) * (0.52 if sin(u) < 0.0 else 0.34)); var scull := Vector3(-sg * (0.42 + 0.12 * cos(u * 2.0)), -0.22, 0.30 + 0.10 * sin(u * 2.0)); rig.reach(g, arm, sh + scull.lerp(oval, fwd), Vector3(-sg * 0.8, 0.5, -0.4), _swim)
		var kick := sin(a * 3.0 + (0.0 if k == 0 else PI)) * lerpf(0.42, 0.20, fwd) * _swim; rig.bend(g, th, Basis(tilt.x, kick - 0.10 * (1.0 - fwd) * _swim)); rig.bend(g, th + 1, Basis(tilt.x, (0.18 + maxf(kick, 0.0) * 0.8) * _swim)); rig.bend(g, th + 2, Basis(tilt.x, 0.9 * fwd * _swim))
	if fwd > 0.1: rig.bend(g, Rig.HEAD, Basis(tilt.x, -0.75 * fwd * _swim))

## {clip, hips: Vector3, lean, hands: [Vector3, Vector3], grip: Basis, feet: [Vector3, Vector3]} in the vehicle's own space, facing its nose
func _controls(g: Array[Transform3D], dt: float) -> void:
	_idle += dt; var c := at_controls; var clip: String = c.get("clip", "sit"); var root := rig.sample(clip, _idle / rig.length(clip), _l); rig.fk(_l, root, g); vis.rotation = Vector3(0, PI, 0); var flip := func(p: Vector3) -> Vector3: return Vector3(-p.x, p.y, -p.z)
	var tilt := Basis(Vector3.RIGHT, c.get("lean", 0.0)); var hips: Vector3 = flip.call(c.hips); var o := g[Rig.PELVIS].origin; if c.has("floor"): hips.y = c.floor + o.y
	for i in Rig.N: g[i] = Transform3D(tilt * g[i].basis, hips + tilt * (g[i].origin - o))
	if c.has("feet"):
		for k in 2: var fb := g[[Rig.L_FOOT, Rig.R_FOOT][k]].basis; rig.reach(g, [Rig.L_THIGH, Rig.R_THIGH][k], flip.call(c.feet[k]), Vector3(0.12 if k == 0 else -0.12, 1, 0.3)); rig.bend(g, [Rig.L_FOOT, Rig.R_FOOT][k], Basis(Vector3.RIGHT, c.get("toe", -0.5)) * fb * g[[Rig.L_FOOT, Rig.R_FOOT][k]].basis.inverse())
	var ln: float = c.get("lean", 0.0); rig.bend(g, Rig.NECK, Basis(Vector3.RIGHT, -ln * 0.4)); rig.bend(g, Rig.HEAD, Basis(Vector3.RIGHT, -ln * 0.5)); _gaze(g, dt, clampf(look.x, -1.2, 1.2), look.y)
	if first: g[Rig.HEAD] = Transform3D(g[Rig.HEAD].basis.scaled(Vector3.ONE * 0.001), g[Rig.NECK].origin)
	if c.has("hands"):
		for k in 2:
			var h: int = [Rig.L_HAND, Rig.R_HAND][k]; var target: Vector3 = flip.call(c.hands[k]); rig.reach(g, [Rig.L_ARM, Rig.R_ARM][k], target, Vector3(0.5 if k == 0 else -0.5, -1, -0.2)); var fo := (g[h].origin - g[h - 1].origin).normalized(); rig.bend(g, h, Rig._arc(g[h].basis.x, (fo * 0.4 + Vector3(-0.25 if k == 0 else 0.25, 0.35, 0.8)).normalized()))
func sit(d: Dictionary) -> void: at_controls = d; collision_layer = 0; shape.disabled = true; blob.visible = false; vis.position = Vector3.ZERO; swim = false; _swim = 0.0
func stand() -> void: at_controls = {}; collision_layer = 16; shape.disabled = false; blob.visible = true
func inside_view(on: bool) -> void:
	first = on
	for h in hair: h.visible = not on
