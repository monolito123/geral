class_name Ship
extends Vehicle
## The yacht floats on the same waves that are drawn: twenty columns of buoyancy, two screws and a rudder.
const MASS := 330000.0; const TOP := 16.5
var body_mat: ShaderMaterial; var radar: Node3D; var j: Dictionary; var power := 0.0; var engine := 0.0; var rudder := 0.0; var aground := false; var _trail: Array[Vector4] = []; var _tt := 0.0; var _ms := Vector3(1, 1, 1); var _cols: Array[Vector4] = []; var _y := PackedFloat32Array(); var _n := 0; var course := 0.0; var trail_on := true

func _init(col := 0) -> void:
	title = "ship"; mass = MASS; j = JSON.parse_string(FileAccess.get_file_as_string("res://data/veh/ship/ship.json")); center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; center_of_mass = Vector3(0, 0.7, 0.6); inertia = Vector3(3.4e7, 3.6e7, 4.2e6); collision_layer = 4; collision_mask = 1 | 2 | 4; can_sleep = false; linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; linear_damp = 0.0; angular_damp = 0.0
	var pm := PhysicsMaterial.new(); pm.friction = 0.25; pm.bounce = 0.0; physics_material_override = pm; add_child(vis); body_mat = paint("ship"); body_mat.set_shader_parameter("paint1", [Color(0.012, 0.026, 0.075), Color(0.62, 0.62, 0.60), Color(0.20, 0.012, 0.012), Color(0.02, 0.055, 0.05)][col % 4]); body_mat.set_shader_parameter("dirt", 0.0); body_mat.set_shader_parameter("digits", digits()); var pn := World.webp("res://data/veh/ship/panel.webp"); pn.generate_mipmaps(); body_mat.set_shader_parameter("panel", ImageTexture.create_from_image(pn)); body_mat.set_shader_parameter("decal", ImageTexture.create_from_image(Aircraft._mips(World.webp("res://data/veh/ship/name.webp"))))
	var gl := ShaderMaterial.new(); gl.shader = load("res://shaders/glass.gdshader"); inst(mesh("ship/ship_0"), vis, [body_mat, gl], 0.0, 170.0); drops = rain_on(mesh("ship/ship_0"), 1, vis); drops_mat = drops.get_surface_override_material(1); drops_mat.set_shader_parameter("bridge", 1.0); _wipers(); cab = AABB(Vector3(-3.32, 4.3, -8.42), Vector3(6.64, 2.36, 4.25)); inst(mesh("ship/ship_1"), vis, [body_mat], 170.0, 650.0); inst(mesh("ship/ship_2"), vis, [body_mat], 650.0, 9000.0, false); radar = Node3D.new(); radar.position = Vector3(j.radar[0], j.radar[1], j.radar[2]); vis.add_child(radar); inst(mesh("ship/radar"), radar, [body_mat], 0.0, 300.0, false)
	var H: Array = j.hull
	for i in H.size() - 1:
		var pts := PackedVector3Array()
		for h: Array in [H[i], H[i + 1]]:
			for s: float in [-1.0, 1.0]: pts.append(Vector3(s * maxf(h[1], 0.1), 1.45, h[0])); pts.append(Vector3(s * maxf(h[2], 0.08), 0.0, h[0])); pts.append(Vector3(s * maxf(h[2] * 0.6, 0.06), minf(h[3] * 0.8, 0.0), h[0]))
			pts.append(Vector3(0, minf(h[3], 0.4), h[0]))
		var cs := CollisionShape3D.new(); var sh := ConvexPolygonShape3D.new(); sh.points = pts; cs.shape = sh; add_child(cs)
	for b: Array in [[Vector3(0, 2.4, -11.5), Vector3(3.4, 0.9, 7.0)], [Vector3(0, 2.8, 2.0), Vector3(3.1, 1.35, 7.2)], [Vector3(0, 5.5, 0.0), Vector3(3.2, 1.3, 7.0)], [Vector3(0, 4.22, 2.0), Vector3(4.1, 0.1, 11.0)]]: var cs := CollisionShape3D.new(); var sh := BoxShape3D.new(); sh.size = b[1] * 2.0; cs.shape = sh; cs.position = b[0]; add_child(cs)
	# buoyancy columns: x, z, area, depth of the hull there
	for k in 7:
		var z := lerpf(-16.0, 17.5, k / 6.0); var hb := 0.0; var dp := 0.0
		for i in H.size() - 1:
			if z >= H[i][0] and z <= H[i + 1][0]: var f: float = (z - H[i][0]) / (H[i + 1][0] - H[i][0]); hb = lerpf(H[i][2], H[i + 1][2], f); dp = -lerpf(H[i][3], H[i + 1][3], f)
		for s: float in [-0.62, 0.62]: _cols.append(Vector4(s * hb, z, hb * 5.58, dp))
	_y.resize(_cols.size()); _y.fill(0.0); var vol := 0.0
	for c in _cols: vol += c.z * c.w * 0.62
	_ms.x = MASS / (vol * 1025.0); seat = Vector3(0.0, 6.06, -5.93); door = Vector3(0, 1.6, 15.0); chase = Vector3(0, 6.5, 48.0); reach = 26.0

## upright blades on swinging arms before the five front panes; shaders/drops.gdshader knows the same measures
const PANES := [-2.145, -1.075, 0.0, 1.075, 2.145]; const ARM := 0.66; var wipe := 0.0; var _blades: MeshInstance3D; var _arms: MultiMeshInstance3D
func _wipers() -> void:
	var n := Node3D.new(); n.transform = Transform3D(Basis(Vector3.RIGHT, Vector3(0, 0.947, -0.321), Vector3(0, 0.321, 0.947)), Vector3(0, 5.38, -7.96)); vis.add_child(n); var b := Solid.new(); var a := Solid.new(); var at := []
	for x: float in PANES: b.look(-1, Vector3(0.012, 0.012, 0.013), 0.55); b.box(Vector3(x, 0, -0.045), Vector3(0.008, 0.42, 0.014)); b.look(-1, Vector3(0.30, 0.31, 0.32), 0.35, 0.8); b.box(Vector3(x, 0, -0.064), Vector3(0.007, 0.30, 0.006)); at.append(Transform3D(Basis.IDENTITY, Vector3(x, 1.288, 0)))
	a.look(-1, Vector3(0.30, 0.31, 0.32), 0.35, 0.8); a.box(Vector3(0, -0.33, -0.076), Vector3(0.010, 0.33, 0.006)); a.look(-1, Vector3(0.05, 0.05, 0.055), 0.5); a.box(Vector3(0, 0, -0.05), Vector3(0.035, 0.035, 0.035))
	_blades = Solid.place(n, b.mesh(Solid.material()), Transform3D.IDENTITY, 45.0, false); _arms = Solid.many(n, a.mesh(Solid.material()), at, 45.0, PackedColorArray(), false); _swing(0.0)
func _swing(phase: float) -> void:
	var t := -0.7505 * cos(TAU * phase); _blades.position = Vector3(sin(t) * ARM, 1.288 - cos(t) * ARM, 0)
	for i in PANES.size(): _arms.multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.BACK, t), Vector3(PANES[i], 1.288, 0)))

var _in := false; var _sw := 0.0
func view(on: bool) -> void: _in = on; body_mat.set_shader_parameter("inside", 1.0 if on else 0.0)
func enter() -> void: super.enter()
func leave() -> void: super.leave(); power = 0.0; rudder = 0.0

func _physics_process(dt: float) -> void:
	if freeze: return
	var X := global_transform; var B := X.basis; var com := X * center_of_mass; var v := linear_velocity; var w := angular_velocity; var up := B.y; var fwd := -B.z; var flat := Vector3(fwd.x, 0, fwd.z).normalized(); var sd := Vector3(-flat.z, 0, flat.x); speed = v.dot(flat); var o := game.ocean as Ocean; _n += 1
	# each column samples the sea every third tick
	for i in _cols.size():
		var c := _cols[i]; var p := X * Vector3(c.x, 0.0, c.y)
		if (i + _n) % 3 == 0 or _n < 4: _y[i] = o.height(p.x, p.z)
		var d := _y[i] - p.y; var f := 1025.0 * 9.81 * c.z * _ms.x * 0.62 * clampf(c.w + d * 1.35, 0.0, c.w + 2.4); var pv := v + w.cross(p - com); f -= pv.y * c.z * 1025.0 * 1.1; apply_force(Vector3(0, f, 0), p - X.origin)
	engine = move_toward(engine, power if driven else 0.0, dt * 0.28); var T := MASS * 0.30 * engine * (1.0 if engine > 0.0 else 0.8); apply_central_force(flat * T)
	var sp := v.dot(sd); apply_central_force(-flat * speed * absf(speed) * MASS * 0.30 / (TOP * TOP) - flat * speed * MASS * 0.0012 - sd * (sp * absf(sp) * MASS * 0.010 + sp * MASS * 0.12))
	var rd := rudder * (speed * absf(speed) * 0.011 + engine * 0.35 + absf(engine) * 0.12 * signf(engine)); var yr := w.y; apply_torque(Vector3.UP * (-rd * 0.045 - yr * (0.22 + absf(speed) * 0.030)) * inertia.y); apply_torque(fwd * (rudder * speed * 0.0035 * speed - w.dot(fwd) * 0.55) * inertia.z + B.x * (-w.dot(B.x) * 0.5 + clampf(speed / TOP, 0.0, 1.0) * 0.010) * inertia.x)
	# shallow water: the keel touches before the hull shape does
	aground = false
	for z: float in [-15.0, 0.0, 14.0]:
		var p := X * Vector3(0, -2.3, z); var g := World.height(p.x, p.z)
		if g > p.y: aground = true; var k := clampf((g - p.y) * 0.8, 0.0, 1.0); var n := World.normal(p.x, p.z, 8.0); apply_force(Vector3(n.x, 0, n.z) * MASS * 1.6 * k - Vector3(v.x, 0, v.z) * MASS * 0.5 * k, p - X.origin)
	if absf(com.x) > 16000.0 or absf(com.z) > 16000.0: apply_central_force(-Vector3(com.x, 0, com.z).normalized() * MASS * 0.5)

func _process(dt: float) -> void:
	radar.rotate_y(dt * 2.6); if freeze: return
	var rn := _rain(absf(speed) * 0.5); var on := rn > 0.02 and driven
	if on or wipe > 0.0:
		var T := 2.4 if rn < 0.5 else 1.8; wipe += dt / T; if wipe >= 1.0: wipe = fmod(wipe, 1.0) if on else 0.0
		_swing(wipe); drops_mat.set_shader_parameter("beat", Vector2(wipe, T if on else 0.0))
	_tt += dt; var X := get_global_transform_interpolated(); var f := Vector2(-X.basis.z.x, -X.basis.z.z).normalized(); course = fposmod(rad_to_deg(atan2(f.x, -f.y)), 360.0)
	if _in and game != null: _sw = fmod(_sw + dt * 0.42, 1.0); body_mat.set_shader_parameter("sweep", _sw); body_mat.set_shader_parameter("att", Vector4(deg_to_rad(course), absf(speed) * 1.944, rudder, engine)); body_mat.set_shader_parameter("geo", Vector4(X.origin.x, X.origin.z, -World.height(X.origin.x, X.origin.z), game.sky.time))
	if game == null or not trail_on: return
	var k := clampf(absf(speed) / TOP, 0.0, 1.0); var st := X * Vector3(0, 0, 17.5)
	for i in _trail.size(): _trail[i].z += dt
	if _trail.is_empty() or Vector2(_trail[0].x, _trail[0].y).distance_to(Vector2(st.x, st.z)) > maxf(2.0, absf(speed) * 1.6): _trail.push_front(Vector4(st.x, st.z, 0.0, k)); if _trail.size() > 15: _trail.pop_back()
	var a := PackedVector4Array(); a.resize(16); a[0] = Vector4(st.x, st.z, 0.0, k); var lo := Vector2(X.origin.x, X.origin.z); var hi := lo
	for i in _trail.size(): a[i + 1] = _trail[i]; lo = lo.min(Vector2(a[i + 1].x, a[i + 1].y)); hi = hi.max(Vector2(a[i + 1].x, a[i + 1].y))
	for m: ShaderMaterial in [game.ocean.mat]: m.set_shader_parameter("wake", a); m.set_shader_parameter("boat", Vector4(X.origin.x, X.origin.z, f.x, f.y)); m.set_shader_parameter("boat_k", Vector4(maxf(k, 0.02), 18.6, 19.5, 3.95)); m.set_shader_parameter("wake_box", Vector4(lo.x - 60, lo.y - 60, hi.x + 60, hi.y + 60))

func info() -> Dictionary: return {speed = absf(speed) * 1.944, unit = "kn", power = engine, rudder = rudder, course = course, aground = aground}

func stance() -> Dictionary: var r := rudder * 0.5; var b := Basis(Vector3(0, 0.06, 1).normalized(), -r); var c := Vector3(0.0, 5.32, -6.24); return {clip = "idle", floor = 4.38, hips = Vector3(0.0, 0, -5.91), hands = [c + b * Vector3(-0.23, 0.07, 0.03), c + b * Vector3(0.23, 0.07, 0.03)]}
