class_name Aircraft
extends Vehicle
## Two aircraft on one flight model: a propeller utility plane and a jet. Lift, drag and stall come from the angle of attack;
## the stick asks for a load factor and a roll rate, the way a pilot trims without thinking about it.
var jet := false; var P: Dictionary; var j: Dictionary; var parts := {}; var skin: ShaderMaterial; var body: ShaderMaterial; var glass: ShaderMaterial; var air_mat: ShaderMaterial; var disc: MeshInstance3D; var disc_mat: ShaderMaterial; var blades: Node3D; var pit: MeshInstance3D; var pit_mat: ShaderMaterial; var flames: Array[MeshInstance3D] = []; var flame_mat: ShaderMaterial
var stick := Vector2.ZERO; var rudder := 0.0; var power := 0.0; var engine := 0.0; var flap := 0.0; var flap_want := 0.0; var gear := 1.0; var gear_want := 1.0; var airbrake := 0.0; var assist := true; var wheels: Array[Dictionary] = []
var alpha := 0.0; var beta := 0.0; var load_f := 1.0; var ias := 0.0; var on_ground := true; var stalled := false; var crashed := false; var agl := 0.0; var climb := 0.0; var _t := 0.0; var _hit := 0.0; var _spin := 0.0; var _defl := {}; var lamp: SpotLight3D; var roll := 0.0; var pitch := 0.0;
const BUSH := {name = "bush", m = 1500.0, S = 17.0, ar = 7.3, e = 0.78, cd0 = 0.031, cla = 5.0, cl0 = 0.30, stall = 15.5, thrust = 6700.0, watts = 262000.0, inertia = Vector3(3000, 4600, 2300), p = 1.55, wn = 3.1, vr = 27.0, nmax = 3.8, nmin = -1.2, com = Vector3(0, 1.45, 0.02), flap_cl = 0.62, flap_cd = 0.045, spool = 1.6, gmax = 0.42, gdot = 0.22, bank = 0.96, tail = 11.0}
const JET := {name = "jet", m = 13200.0, S = 46.0, ar = 2.45, e = 0.8, cd0 = 0.0205, cla = 3.3, cl0 = 0.03, stall = 26.0, thrust = 172000.0, watts = 0.0, inertia = Vector3(95000, 110000, 17000), p = 3.3, wn = 3.4, vr = 58.0, nmax = 8.0, nmin = -2.5, com = Vector3(0, 2.0, 1.55), flap_cl = 0.35, flap_cd = 0.03, spool = 0.7, gmax = 1.05, gdot = 0.45, bank = 1.30, tail = 10.0}

func _init(kind := "bush", col := 0) -> void:
	jet = kind == "jet"; P = JET if jet else BUSH; title = kind; mass = P.m; center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; center_of_mass = P.com; inertia = P.inertia; collision_layer = 4; collision_mask = 1 | 2 | 4 | 8; continuous_cd = true; contact_monitor = true; max_contacts_reported = 4; can_sleep = true; linear_damp = 0.0; angular_damp = 0.0; linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE; angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	var pm := PhysicsMaterial.new(); pm.friction = 0.45; pm.bounce = 0.02; physics_material_override = pm; add_child(vis)
	if jet: _build_jet()
	else: _build_bush(col)
	lamp = SpotLight3D.new(); lamp.position = Vector3(0, 1.05, -5.4) if jet else Vector3(3.42, 2.45, -0.8); lamp.rotation.x = deg_to_rad(-6.0); lamp.spot_range = 160.0; lamp.spot_angle = 26.0; lamp.light_color = Color(1, 0.95, 0.86); lamp.light_energy = 0.0; lamp.visible = false; vis.add_child(lamp)

func _shape(c: Vector3, h: Vector3) -> void: var cs := CollisionShape3D.new(); var b := BoxShape3D.new(); b.size = h * 2.0; cs.shape = b; cs.position = c; add_child(cs)
func _wheel(at: Vector3, r: float, droop: float, k: float, c: float, steers := false, node: Node3D = null) -> void: wheels.append({at = at, r = r, droop = droop, k = k, c = c, steers = steers, node = node, x = droop, w = 0.0, on = true})

func _part(n: String, folder: String, mats: Array, far := 260.0) -> Node3D:
	var d: Dictionary = j.parts[n]; var p := Node3D.new(); p.position = Vector3(d.at[0], d.at[1], d.at[2]); vis.add_child(p); var m := inst(mesh("%s/%s" % [folder, n]), p, mats, 0.0, far); parts[n] = {node = p, axis = Vector3(d.axis[0], d.axis[1], d.axis[2]).normalized(), a = 0.0}; m.set_instance_shader_parameter("part_at", p.position); return p

func _build_bush(col: int) -> void:
	j = JSON.parse_string(FileAccess.get_file_as_string("res://data/veh/plane/plane.json")); skin = paint("plane"); var L := [[Color(0.50, 0.035, 0.03), Color(0.07, 0.075, 0.09)], [Color(0.02, 0.10, 0.26), Color(0.65, 0.33, 0.02)], [Color(0.03, 0.17, 0.09), Color(0.60, 0.52, 0.30)], [Color(0.62, 0.26, 0.015), Color(0.03, 0.035, 0.04)]]
	var dec := ImageTexture.create_from_image(_mips(World.webp("res://data/veh/plane/decal.webp"))); var far := paint("plane"); glass = ShaderMaterial.new(); glass.shader = load("res://shaders/plane_glass.gdshader")
	for m: ShaderMaterial in [skin, far]: m.set_shader_parameter("paint1", L[col % 4][0]); m.set_shader_parameter("paint2", L[col % 4][1]); m.set_shader_parameter("metallic1", 0.0); m.set_shader_parameter("decal", dec); m.set_shader_parameter("board", Tex.load2d("res://data/veh/plane/board.ktx2", 0)); m.set_shader_parameter("dirt", 0.05); m.set_shader_parameter("low", Vector2(0.2, 1.1))
	far.set_shader_parameter("closed", 1.0); body = skin; var b0 := mesh("plane/body_0"); inst(b0, vis, [skin], 0.0, 90.0); inst(b0, vis, [glass, glass], 0.0, 90.0, false).set_surface_override_material(1, _none()); inst(mesh("plane/cabin"), vis, [skin], 0.0, 60.0, false); inst(mesh("plane/body_1"), vis, [far], 90.0, 420.0); inst(mesh("plane/body_2"), vis, [far], 420.0, 4500.0, false)
	for n: String in ["flap_l", "flap_r", "ail_l", "ail_r", "elev_l", "elev_r", "rudder", "wheel_l", "wheel_r", "wheel_n", "fork"]: _part(n, "plane", [skin], 90.0)
	blades = _part("prop", "plane", [skin], 260.0); disc = MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(2.1, 2.1); disc.mesh = q; disc_mat = ShaderMaterial.new(); disc_mat.shader = load("res://shaders/prop.gdshader"); disc.material_override = disc_mat; disc.position = Vector3(j.prop[0], j.prop[1], j.prop[2]); disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; vis.add_child(disc)
	_shape(Vector3(0, 1.45, -0.3), Vector3(0.50, 0.55, 2.2)); _shape(Vector3(0, 1.50, 3.2), Vector3(0.18, 0.30, 2.0)); _shape(Vector3(0, 2.45, 0.1), Vector3(5.3, 0.10, 0.65)); _shape(Vector3(0, 1.62, 4.7), Vector3(1.8, 0.06, 0.5)); _shape(Vector3(0, 2.3, 4.9), Vector3(0.05, 0.55, 0.5))
	_wheel(Vector3(-1.28, 0.33, 0.42), 0.33, 0.13, 52000.0, 5200.0, false, parts.wheel_l.node); _wheel(Vector3(1.28, 0.33, 0.42), 0.33, 0.13, 52000.0, 5200.0, false, parts.wheel_r.node); _wheel(Vector3(0, 0.27, -1.98), 0.27, 0.10, 26000.0, 2900.0, true, parts.wheel_n.node); contact(vis, Vector2(0.7, 2.6), 0.9, 0.45)
	seat = Vector3(-0.255, 2.02, -0.16); door = Vector3(-1.9, 0.2, -0.3); chase = Vector3(0, 2.3, 12.5); reach = 5.0

func _build_jet() -> void:
	j = JSON.parse_string(FileAccess.get_file_as_string("res://data/veh/jet/jet.json")); air_mat = paint("jet"); air_mat.set_shader_parameter("t_a", Tex.load2d("res://data/veh/jet/a.ktx2", 0)); air_mat.set_shader_parameter("t_n", Tex.load2d("res://data/veh/jet/n.ktx2", 0)); air_mat.set_shader_parameter("t_o", Tex.load2d("res://data/veh/jet/o.ktx2", 0)); body = paint("vehicle2"); body.set_shader_parameter("dirt", 0.0); inst(mesh("jet/body_0"), vis, [air_mat, body], 0.0, 160.0); inst(mesh("jet/body_1"), vis, [air_mat, body], 160.0, 6000.0, false)
	for n: String in ["canard_L", "canard_R", "elevon_inner_L", "elevon_inner_R", "elevon_outer_L", "elevon_outer_R", "ruddervator_L", "ruddervator_R", "airbrake", "leflap_L", "leflap_R"]: _part(n, "jet", [air_mat], 160.0)
	for n: String in ["gear_n", "gear_l", "gear_r"]: _part(n, "jet", [body], 600.0)
	flame_mat = ShaderMaterial.new(); flame_mat.shader = load("res://shaders/flame.gdshader")
	for z: Array in j.nozzle:
		for r in 2: var f := MeshInstance3D.new(); var q := QuadMesh.new(); q.size = Vector2(0.72, 5.2); f.mesh = q; f.material_override = flame_mat; f.transform = Transform3D(Basis(Vector3.BACK, r * PI * 0.5) * Basis(Vector3.RIGHT, -PI * 0.5), Vector3(z[0], z[1], z[2] + 2.45)); f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; vis.add_child(f); flames.append(f)
	_shape(Vector3(0, 2.05, -1.5), Vector3(0.62, 0.50, 7.0)); _shape(Vector3(0, 2.05, 6.5), Vector3(1.2, 0.45, 2.4)); _shape(Vector3(0, 2.08, 4.6), Vector3(4.2, 0.10, 1.7)); _shape(Vector3(0, 3.1, 8.0), Vector3(1.6, 0.7, 0.8))
	_wheel(Vector3(-1.62, 0.42, 2.30), 0.42, 0.10, 640000.0, 62000.0); _wheel(Vector3(1.62, 0.42, 2.30), 0.42, 0.10, 640000.0, 62000.0); _wheel(Vector3(0, 0.30, -5.21), 0.30, 0.10, 190000.0, 21000.0, true); contact(vis, Vector2(1.4, 8.0), 1.8, 0.40)
	seat = Vector3(0, 2.80, -4.95); pit_mat = paint("cockpit"); pit_mat.set_shader_parameter("digits", digits()); pit_mat.set_shader_parameter("dirt", 0.0); pit_mat.set_shader_parameter("inside", 1.0); pit = inst(mesh("jet/cockpit"), vis, [pit_mat], 0.0, 30.0, false); pit.visible = false; door = Vector3(-2.6, 0.2, -4.4); chase = Vector3(0, 3.6, 24.0); reach = 9.0

static func _mips(i: Image) -> Image: i.generate_mipmaps(); return i
static func _none() -> ShaderMaterial:
	var m := ShaderMaterial.new(); var s := Shader.new(); s.code = "shader_type spatial; render_mode unshaded, shadows_disabled; void vertex(){ VERTEX = vec3(0.0); } void fragment(){ discard; }"; m.shader = s; return m

func stance() -> Dictionary:
	if jet: return {clip = "sit", hips = Vector3(0, 2.13, -4.70), lean = -0.26, hands = [Vector3(-0.285, 2.435, -5.03), Vector3(0.292, 2.43, -5.06)], feet = [Vector3(-0.21, 1.93, -5.62), Vector3(0.21, 1.93, -5.62)], toe = -0.5}
	return {clip = "sit", hips = Vector3(-0.265, 1.39, -0.13), lean = -0.17, hands = [Vector3(-0.41, 1.60, -0.66), Vector3(-0.10, 1.60, -0.66)], feet = [Vector3(-0.37, 1.02, -0.92), Vector3(-0.15, 1.02, -0.92)], toe = -0.4}
func view(on: bool) -> void:
	var k := 1.0 if on else 0.0; body.set_shader_parameter("inside", k)
	if jet: air_mat.set_shader_parameter("inside", k); pit.visible = on
func enter() -> void: super.enter(); crashed = false
func leave() -> void: super.leave(); stick = Vector2.ZERO; rudder = 0.0; if on_ground: power = 0.0
## put into the air already flying
func launch(t: Transform3D, v: float) -> void: place(t); linear_velocity = -t.basis.z * v; power = 0.75; engine = 0.75; on_ground = false; gear = 0.0 if jet else 1.0; gear_want = gear; flap_want = 0.0; flap = 0.0; _hit = 0.0; crashed = false

func _physics_process(dt: float) -> void:
	if freeze or (sleeping and not driven): return
	var X := global_transform; var B := X.basis; var com := X * center_of_mass; var v := linear_velocity; var w := angular_velocity; var fwd := -B.z; var rt := B.x; var up := B.y; var V := v.length(); var rho := 1.225 * exp(-maxf(com.y, 0.0) / 9500.0); var q := 0.5 * rho * V * V; ias = V * sqrt(rho / 1.225); speed = V; climb = v.y
	pitch = asin(clampf(fwd.y, -1.0, 1.0)); roll = atan2(-rt.y, up.y); var lv := Vector3(v.dot(rt), v.dot(up), v.dot(fwd)); alpha = atan2(-lv.y, lv.z) if V > 3.0 else 0.0; beta = atan2(lv.x, absf(lv.z)) if V > 3.0 else 0.0
	flap = move_toward(flap, flap_want, dt * 0.35); gear = move_toward(gear, gear_want, dt * 0.4); engine = move_toward(engine, power if driven and not crashed else 0.0, dt / (P.spool * 2.2)); airbrake = move_toward(airbrake, brake if jet and not on_ground else 0.0, dt * 1.8)
	# lift and drag
	var st := deg_to_rad(P.stall - 1.5 * flap); var cl: float = P.cl0 + P.cla * alpha + P.flap_cl * flap; var a := absf(alpha); stalled = a > st and V > 8.0; var clm: float = P.cl0 + P.cla * st + P.flap_cl * flap
	if a > st: cl = signf(alpha) * lerpf(clm, 1.0 * sin(2.0 * a), clampf((a - st) * 5.0, 0.0, 1.0))
	var mach := V / 335.0; var cd: float = P.cd0 + cl * cl / (PI * P.ar * P.e) + P.flap_cd * flap + airbrake * 0.09 + gear * (0.018 if jet else 0.0) + (sin(a) * sin(a) * 1.4 if a > st else 0.0) + clampf((mach - 0.92) * 0.35, 0.0, 0.045); var gnd := clampf(1.0 - agl / (P.S / sqrt(P.S)), 0.0, 1.0); cd -= cl * cl / (PI * P.ar * P.e) * 0.4 * gnd * gnd
	var vd := v / maxf(V, 0.1); var ld := rt.cross(-vd) if V > 0.5 else up; ld = (up - vd * up.dot(vd)).normalized() if V > 0.5 else up; var F: Vector3 = ld * (q * P.S * cl) - vd * (q * P.S * cd) - rt * (q * P.S * 0.55 * beta)
	var thr: float
	if jet: thr = P.thrust * (engine * 0.66 if engine <= 0.9 else lerpf(0.60, 1.0, (engine - 0.9) * 10.0)) * pow(rho / 1.225, 0.7)
	else: thr = minf(P.thrust, P.watts * 0.80 / maxf(V, 1.0)) * engine * engine * (rho / 1.225)
	if engine < 0.02: thr = 0.0
	F += fwd * thr; apply_central_force(F); load_f = (F.dot(up)) / (mass * 9.81)
	# control: load factor and roll rate commands, stronger with airspeed
	var wash := (0.18 * thr / mass * 9.0) if not jet else 0.0; var au: float = clampf((V * V + wash * 9.0) / (P.vr * P.vr), 0.0, 1.35); au = au / (1.0 + maxf(V - P.vr * 4.0, 0.0) * 0.002); var n_have: float = q * P.S * clm / (mass * 9.81); var cb := cos(roll) if absf(roll) < 1.15 else 0.41 * signf(cos(roll)); var gam := asin(clampf(vd.y, -1.0, 1.0)); var sy := stick.y; var want: float; var vs := sqrt(2.0 * mass * 9.81 / (rho * P.S * clm)); var lim: float = st * (0.94 if assist else 1.3)
	if assist:                       # the stick asks for a climb angle; let go and the aircraft flies level
		var gmax: float = P.gmax; var gt: float = sy * gmax; var spare := (V - vs * 1.12) / (vs * 0.35); gt = minf(gt, clampf(spare, -0.35, 1.0) * gmax if spare < 1.0 else gt); want = (cos(gam) + V / 9.81 * clampf((gt - gam) * 1.1, -P.gdot, P.gdot)) / (cb if absf(cb) > 0.3 else 0.3 * signf(cb + 1e-6))
		if absf(roll) > 1.5: want = 0.6
		if sy > -0.6: want = maxf(want, -0.5 if jet else 0.2)
	else: want = 1.0 + (sy * (P.nmax - 1.0) if sy > 0.0 else -sy * (P.nmin - 1.0)) * clampf(ias / (P.vr * 2.1), 0.25, 1.0)
	want = clampf(want, P.nmin, minf(P.nmax, n_have * (0.97 if assist else 1.25))); var a_cmd: float = (want * mass * 9.81 / maxf(q * P.S, 1.0) - P.cl0 - P.flap_cl * flap) / P.cla; a_cmd = clampf(a_cmd, -lim * 0.6, lim)
	if agl < 6.0: a_cmd = minf(a_cmd, deg_to_rad(P.tail) + agl * 0.02 - gam)          # keeps the tail off the runway
	var om := Vector3(w.dot(rt), w.dot(up), w.dot(-fwd)); var qs := 9.81 * (load_f - cos(pitch) * cos(roll)) / maxf(V, P.vr * 0.7); var acc := Vector3.ZERO; var wn: float = P.wn
	if on_ground and V < P.vr * 1.25: a_cmd = sy * deg_to_rad(11.0) if sy > 0.0 else sy * deg_to_rad(4.0); acc.x = (wn * wn * (a_cmd - pitch) * 1.1 - 2.4 * wn * om.x) * clampf((V - P.vr * 0.55) / (P.vr * 0.4), 0.0, 1.0)
	else: acc.x = wn * wn * (a_cmd - alpha) * au - 1.7 * wn * (om.x - clampf(qs, -2.0, 2.0)) * minf(au + 0.15, 1.0)
	var pr: float = -stick.x * P.p * clampf(ias / (P.vr * 1.6), 0.0, 1.0)
	if assist: pr = clampf((roll - stick.x * P.bank) * 2.2, -P.p, P.p) * clampf(ias / (P.vr * 1.4), 0.0, 1.0)
	acc.z = (pr - om.z) * 6.5 * minf(au, 1.0); if on_ground: acc.z = -om.z * 1.0
	var r_ss := -9.81 * sin(roll) * cos(pitch) / maxf(V, P.vr); acc.y = -beta * 5.2 * au - (om.y - (r_ss if not on_ground else 0.0)) * 2.6 * minf(au + 0.1, 1.0) - rudder * (0.75 if not on_ground else 0.35) * au
	if stalled and not assist: acc.x -= 1.4 * signf(alpha); acc.z += sin(_t * 1.7) * 0.8
	apply_torque(rt * acc.x * P.inertia.x + up * acc.y * P.inertia.y - fwd * acc.z * P.inertia.z); _t += dt
	_gear(dt, X, com, v, w, V)
	# water and ground below
	var gy := maxf(World.height(com.x, com.z), 0.0); agl = X.origin.y - gy
	if X.origin.y + center_of_mass.y * 0.4 < World.height(com.x, com.z) and not Vehicle.game.structure_below(com): _crash()
	var sea := World.water_level(com.x, com.z)
	if com.y < sea + 0.6 and World.height(com.x, com.z) < sea: apply_central_force(-v * mass * 1.2 + Vector3.UP * mass * 9.81 * clampf((sea + 1.0 - com.y) * 1.3, 0.0, 2.0)); apply_torque(-w * mass * 3.0 + up.cross(Vector3.UP) * mass * 3.0); if V > 14.0: _crash()
	if not driven and on_ground and V < 0.3 and w.length() < 0.05: sleeping = true

func _gear(dt: float, X: Transform3D, com: Vector3, v: Vector3, w: Vector3, V: float) -> void:
	on_ground = false; if gear < 0.9: return
	var B := X.basis; var ss := get_world_3d().direct_space_state; var inv := 1.0 / dt; var parked := not driven or (engine < 0.03 and brake < 0.05 and V < 1.0)
	for g: Dictionary in wheels:
		var tp: Vector3 = X * (g.at + Vector3(0, 0.5, 0)); var ln: float = 0.5 + g.droop + g.r; var hit := ss.intersect_ray(PhysicsRayQueryParameters3D.create(tp, tp - B.y * ln, 1 | 2 | 8, [get_rid()]))
		if hit.is_empty(): g.x = move_toward(g.x, 0.0, dt); g.on = false; g.w = lerpf(g.w, 0.0, dt * 0.3); continue
		on_ground = true; g.on = true; var p: Vector3 = hit.position; var n: Vector3 = hit.normal; var x: float = ln - tp.distance_to(p); g.x = x; var pv := v + w.cross(p - com); var fs: float = clampf(g.k * x - g.c * pv.dot(n), 0.0, mass * 9.81 * 3.0); if x > g.droop * 2.3: fs += (x - g.droop * 2.3) * g.k * 5.0
		var a: float = -rudder * deg_to_rad(42.0) / (1.0 + V / 7.0) if g.steers else 0.0; var f := (-B.z).rotated(B.y, a); f = (f - n * f.dot(n)).normalized(); var s := f.cross(n); var vf := pv.dot(f); var vs := pv.dot(s); var share: float = fs / 9.81; var cap := fs * 0.85; var br := 0.0 if g.steers else (1.0 if parked else brake)
		var fx := -signf(vf) * minf(absf(vf) * share * inv * 0.5, br * cap * 0.62) - vf * share * 0.02; var fy := clampf(-vs * share * inv * 0.30, -cap, cap); apply_force(n * fs + f * fx + s * fy, p - X.origin); g.w = vf / g.r

func _integrate_forces(s: PhysicsDirectBodyState3D) -> void:
	var m := 0.0
	for i in s.get_contact_count(): m = maxf(m, s.get_contact_impulse(i).length())
	if m > mass * (5.0 if jet else 4.2): _crash()
func _crash() -> void:
	if crashed or _t < 0.5: return
	crashed = true; power = 0.0; engine = 0.0; if driven and game != null: game.crashed(self)

func _turn(n: String, a: float) -> void: var p: Dictionary = parts[n]; p.a = lerpf(p.a, a, 0.25); p.node.basis = Basis(p.axis, p.a)
func _process(dt: float) -> void:
	if freeze: return
	var dark: float = game.sky.dark if game != null else 0.0; var el := stick.y * 0.42; var ai := stick.x * 0.40; var ru := rudder * 0.45; lamp.visible = driven and dark > 0.35 and gear > 0.9; lamp.light_energy = 0.9
	if jet:
		var pc := clampf(stick.y * 0.3 - alpha * 0.4, -0.5, 0.5); _turn("canard_L", pc); _turn("canard_R", pc); _turn("elevon_inner_L", el - ai + flap * 0.35); _turn("elevon_inner_R", el + ai + flap * 0.35); _turn("elevon_outer_L", el - ai * 1.2); _turn("elevon_outer_R", el + ai * 1.2); _turn("ruddervator_L", -ru); _turn("ruddervator_R", ru); _turn("airbrake", airbrake * 0.9); var le := clampf(alpha * 0.8, 0.0, 0.35); _turn("leflap_L", -le); _turn("leflap_R", -le)
		var g := smoothstep(0.0, 1.0, gear); parts.gear_n.node.basis = Basis(Vector3.RIGHT, (1.0 - g) * 1.75); parts.gear_l.node.basis = Basis(Vector3.BACK, (1.0 - g) * -1.35); parts.gear_r.node.basis = Basis(Vector3.BACK, (1.0 - g) * 1.35)
		for n: String in ["gear_n", "gear_l", "gear_r"]: parts[n].node.visible = gear > 0.04
		var ab := clampf((engine - 0.9) * 10.0, 0.0, 1.0); flame_mat.set_shader_parameter("power", ab); body.set_shader_parameter("lamps", Vector4(1.0 if gear > 0.9 and driven else 0.0, 0, 0, 0))
		for f in flames: f.visible = ab > 0.02
		if pit.visible: pit_mat.set_shader_parameter("att", Vector4(roll, pitch, atan2(-global_basis.z.x, global_basis.z.z), engine)); pit_mat.set_shader_parameter("gau", Vector4(ias * 3.6, global_position.y, climb, gear)); pit_mat.set_shader_parameter("geo", Vector4(global_position.x, global_position.z, load_f, speed / 335.0))
	else:
		_turn("flap_l", -flap * 0.65); _turn("flap_r", flap * 0.65); _turn("ail_l", -ai); _turn("ail_r", -ai); _turn("elev_l", -el); _turn("elev_r", el); _turn("rudder", -ru)
		var rps := (0.0 if engine < 0.02 and not driven else (11.0 + 29.0 * engine)) if driven or engine > 0.02 else 0.0; _spin = lerpf(_spin, rps, 1.0 - exp(-dt * (1.2 if rps > _spin else 0.6))); blades.rotate_z(fmod(_spin * dt * TAU, TAU)); var bl := smoothstep(6.0, 13.0, _spin); blades.visible = bl < 0.98 or _spin < 13.0; disc.visible = bl > 0.02; disc_mat.set_shader_parameter("show", bl); disc_mat.set_shader_parameter("turn", fmod(_t * 7.3, TAU))
		skin.set_shader_parameter("att", Vector4(roll, pitch, atan2(-global_basis.z.x, global_basis.z.z), _spin / 45.0)); skin.set_shader_parameter("gau", Vector4(ias * 3.6, global_position.y, climb, engine)); skin.set_shader_parameter("beacon", 1.0 if driven and fmod(_t, 1.1) < 0.09 else 0.0); skin.set_shader_parameter("lamps", Vector4(1.0 if driven else 0.0, 0, 0, 0))
		for i in 3: var g: Dictionary = wheels[i]; var n: Node3D = g.node; n.position.y = lerpf(n.position.y, g.at.y - g.droop + g.x, 0.3); n.rotate_object_local(Vector3.RIGHT, -g.w * dt)
		parts.fork.node.position.y = j.parts.fork.at[1] + wheels[2].node.position.y - wheels[2].at.y

func info() -> Dictionary: return {speed = ias * 3.6, unit = "km/h", alt = global_position.y, agl = agl, climb = climb, power = engine, gear = gear, flap = flap, stall = stalled or (not on_ground and ias < P.vr * 0.95 and not jet) or (jet and not on_ground and ias < P.vr * 1.05 and gear < 0.9), ab = jet and engine > 0.9}
