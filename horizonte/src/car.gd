class_name Car
extends Vehicle
## The road car: four ray-cast wheels with spring, damper and a friction circle, a six-speed automatic gearbox, all-wheel drive.
const PAINTS := [Color(0.42, 0.012, 0.012), Color(0.62, 0.63, 0.65), Color(0.012, 0.013, 0.016), Color(0.72, 0.72, 0.70), Color(0.10, 0.11, 0.12), Color(0.015, 0.045, 0.17), Color(0.28, 0.29, 0.30), Color(0.03, 0.09, 0.055), Color(0.33, 0.26, 0.17), Color(0.60, 0.22, 0.01)]
const MASS := 1480.0; const K := 46000.0; const DROOP := 0.079; const BASE := 2.8; const UP := 0.24
const RATIO := [3.4, 2.15, 1.52, 1.15, 0.92, 0.75]; const FINAL := 3.55
const GRIP := [1.12, 0.78, 0.66, 0.58, 0.40]; const ROLL := [0.012, 0.035, 0.06, 0.12, 0.05]
var j: Dictionary; var R := 0.384; var wheels: Array[Dictionary] = []; var body_mat: ShaderMaterial; var wheel_mat: ShaderMaterial; var wheel_steer: Node3D; var spots: Array[SpotLight3D] = []
var gear := 1; var rpm := 900.0; var _shift := 0.0; var _surf := 0; var _tick := 0; var slip := 0.0; var lights := 0.0; var skid := 0.0; var air := 0.0; var _blink := 0.0; var _rev := false; var blob: MeshInstance3D; var wiper: Node3D; var wipe := 0.0; var _way: Array[Quaternion] = []; var _ax: Vector3; var _sc: Vector3

func _init(col := 0) -> void:
	title = "car"; j = JSON.parse_string(FileAccess.get_file_as_string("res://data/veh/car/car.json")); R = j.radius
	mass = MASS; center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM; center_of_mass = Vector3(0, 0.40, -0.10); collision_layer = 4; collision_mask = 1 | 2 | 4 | 8; continuous_cd = true; can_sleep = true; linear_damp = 0.0; angular_damp = 0.25
	var pm := PhysicsMaterial.new(); pm.friction = 0.35; pm.bounce = 0.05; physics_material_override = pm
	var pts := PackedVector3Array()
	for s: float in [-1.0, 1.0]: pts.append_array([Vector3(s * 0.95, 0.30, -2.1), Vector3(s * 0.80, 0.34, -2.38), Vector3(s * 0.80, 0.62, -2.34), Vector3(s * 1.0, 0.26, 1.5), Vector3(s * 0.88, 0.38, 1.90), Vector3(s * 0.88, 0.95, 1.86), Vector3(s * 1.0, 0.72, -1.3), Vector3(s * 0.62, 1.13, -0.1), Vector3(s * 0.62, 1.13, 0.7)])
	var cs := CollisionShape3D.new(); var sh := ConvexPolygonShape3D.new(); sh.points = pts; cs.shape = sh; add_child(cs)
	body_mat = paint(); body_mat.set_shader_parameter("low", Vector2(0.1, 0.85)); wheel_mat = paint(); wheel_mat.set_shader_parameter("low", Vector2(-0.5, 1.4)); wheel_mat.set_shader_parameter("dirt", 0.12); wheel_mat.set_shader_parameter("tyre", R); color(col); add_child(vis); var gl := ShaderMaterial.new(); gl.shader = load("res://shaders/glass.gdshader")
	inst(mesh("car/car_0"), vis, [body_mat, gl], 0.0, 45.0); inst(mesh("car/car_1"), vis, [body_mat], 45.0, 130.0); inst(mesh("car/car_2"), vis, [body_mat], 130.0, 1500.0, false); drops = rain_on(mesh("car/car_0"), 1, vis); drops_mat = drops.get_surface_override_material(1); cab = AABB(Vector3(-0.92, 0.15, -1.75), Vector3(1.84, 1.02, 3.5)); blob = contact(vis, Vector2(0.92, 2.05), 0.55, 0.85)
	var wi: Dictionary = j.wiper; wiper = Node3D.new(); wiper.position = Vector3(wi.pin[0], wi.pin[1], wi.pin[2]); vis.add_child(wiper); inst(mesh("car/wiper"), wiper, [body_mat], 0.0, 45.0, false); drops_mat.set_shader_parameter("pin", wiper.position); drops_mat.set_shader_parameter("fan", Vector4(wi.rest, wi.sweep, wi.r[0] - 0.01, wi.r[1] + 0.01))
	for k: Array in wi.q: _way.append(Quaternion(k[0], k[1], k[2], k[3]))
	wheel_steer = Node3D.new(); wheel_steer.position = Vector3(j.steer[0], j.steer[1], j.steer[2]); vis.add_child(wheel_steer); inst(mesh("car/steer"), wheel_steer, [body_mat], 0.0, 12.0, false)
	for i in 4:
		var c: Array = j.wheels[i]; var n := Node3D.new(); n.position = Vector3(c[0], c[1], c[2]); vis.add_child(n); var sp := Node3D.new(); n.add_child(sp); if c[0] < 0.0: sp.scale.x = -1.0
		inst(mesh("car/wheel_0"), sp, [wheel_mat], 0.0, 30.0); inst(mesh("car/wheel_1"), sp, [wheel_mat], 30.0, 130.0); wheels.append({at = n.position, front = i < 2, node = n, spin = sp, x = DROOP, w = 0.0, a = 0.0, on = true, load = MASS * 9.81 / 4.0})
	for s: float in [-1.0, 1.0]:
		var l := SpotLight3D.new(); l.position = Vector3(s * 0.72, 0.64, -2.3); l.rotation.x = deg_to_rad(-4.5); l.spot_range = 85.0; l.spot_angle = 34.0; l.spot_angle_attenuation = 1.8; l.spot_attenuation = 1.1; l.light_color = Color(1.0, 0.93, 0.82); l.light_energy = 0.0; l.visible = false; l.shadow_enabled = false; l.light_bake_mode = Light3D.BAKE_DISABLED; vis.add_child(l); spots.append(l)
	seat = Vector3(0.0, 0.94, -0.44); door = Vector3(-1.75, 0.1, -0.5); body_mat.set_shader_parameter("digits", digits())
	_ax = Vector3(j.steer_axis[0], j.steer_axis[1], j.steer_axis[2]).normalized(); _sc = Vector3(j.steer[0], j.steer[1], j.steer[2])

func color(i: int) -> void: body_mat.set_shader_parameter("paint1", PAINTS[i % PAINTS.size()]); body_mat.set_shader_parameter("paint2", Color(0.055, 0.055, 0.06)); body_mat.set_shader_parameter("metallic1", 0.0 if i in [3, 9] else 0.65)

func _physics_process(dt: float) -> void:
	if freeze or (sleeping and not driven): return
	_tick += 1; var X := global_transform; var B := X.basis; var com := X * center_of_mass; var v := linear_velocity; var w := angular_velocity; var fwd := -B.z; speed = v.dot(fwd); var av := absf(speed)
	if _tick % 6 == 0: _surf = surface(com.x, com.z)
	# steering angle falls with speed so that a thumb can hold the line
	var mu0: float = GRIP[_surf]; if game != null and _surf < 3: mu0 *= 1.0 - 0.28 * game.sky.wetness
	var lim := minf(deg_to_rad(34.0), atan(BASE * 9.81 * mu0 / maxf(v.length_squared(), 1.0)) * 1.2 + deg_to_rad(3.4)); var side := v.dot(B.x); var beta := atan2(side, maxf(av, 3.0)); var want := steer * lim; if av > 6.0 and speed > 0.0: want = clampf(want + beta * 0.75, -deg_to_rad(38.0), deg_to_rad(38.0))
	var gas := throttle; var stop := brake
	if speed < 0.8 and brake > 0.05 and throttle < 0.05: _rev = true
	elif throttle > 0.05 and speed > -0.8 or speed > 1.5: _rev = false
	if _rev: gas = brake; stop = throttle
	if not driven: gas = 0.0; stop = 1.0
	# gearbox
	var wr := av / R * 9.549; var top: int = RATIO.size(); if _shift > 0.0: _shift -= dt
	var r1: float = wr * RATIO[gear - 1] * FINAL
	if _shift <= 0.0 and not _rev:
		if r1 > lerpf(4300.0, 6900.0, gas) and gear < top: gear += 1; _shift = 0.22
		elif gear > 1 and wr * RATIO[gear - 2] * FINAL < lerpf(2600.0, 5200.0, gas): gear -= 1; _shift = 0.16
	if _rev: gear = 1
	var target := clampf(wr * RATIO[gear - 1] * FINAL, 850.0 + 2300.0 * gas * (1.0 - clampf(av / 9.0, 0.0, 1.0)), 7300.0); rpm = lerpf(rpm, target, 1.0 - exp(-dt * 14.0))
	var t := rpm / 7200.0; var torque := 560.0 * clampf(0.62 + 1.25 * t - 0.98 * t * t, 0.0, 1.05); var F: float = gas * torque * RATIO[gear - 1] * FINAL * 0.88 / R * (0.25 if _shift > 0.0 else 1.0)
	if av > 69.0 or (_rev and av > 11.0): F = 0.0
	if _rev: F = -F * 0.7
	F -= signf(speed) * minf(av, 1.0) * (1.0 - gas) * 420.0 * (0.4 if gear > 3 else 1.0)
	var ss := get_world_3d().direct_space_state; var on := 0; slip = 0.0; var inv := 1.0 / dt; var share := MASS * 0.25; var comp := [0.0, 0.0, 0.0, 0.0]
	for i in 4: comp[i] = wheels[i].x
	for i in 4:
		var q: Dictionary = wheels[i]; var top_p: Vector3 = X * (q.at + Vector3(0, UP, 0)); var len := UP + DROOP + R; var ray := PhysicsRayQueryParameters3D.create(top_p, top_p - B.y * len, 1 | 2 | 8, [get_rid()]); var hit := ss.intersect_ray(ray); var ang: float = 0.0
		if q.front: q.a = move_toward(q.a, want, dt * lerpf(2.6, 1.1, clampf(av / 40.0, 0.0, 1.0))); ang = -q.a
		if hit.is_empty(): q.x = move_toward(q.x, 0.0, dt * 1.6); q.on = false; q.load = 0.0; q.w = lerpf(q.w, F / 9000.0 * 40.0, dt * 2.0); continue
		on += 1; q.on = true; var p: Vector3 = hit.position; var n: Vector3 = hit.normal; var x: float = len - top_p.distance_to(p); var pv := v + w.cross(p - com); var cv := pv.dot(n); var fs := MASS * 9.81 * 0.25 * (x / DROOP) if x < DROOP else MASS * 9.81 * 0.25 + K * (x - DROOP)
		if x > 0.20: fs += (x - 0.20) * 260000.0
		fs -= cv * (3600.0 if cv > 0.0 else 2700.0); fs += (comp[i] - comp[i ^ 1]) * (15000.0 if q.front else 11000.0); fs = clampf(fs, 0.0, MASS * 9.81 * 2.6); q.x = x; q.load = fs
		var wf := fwd.rotated(B.y, ang); wf = (wf - n * wf.dot(n)).normalized(); var wsd := wf.cross(n); var vf := pv.dot(wf); var vs := pv.dot(wsd); var mu := mu0 * (1.0 - 0.10 * clampf(fs / 9000.0, 0.0, 1.0)); var cap := mu * fs
		var fx: float = F * (0.20 if q.front else 0.30) - signf(vf) * minf(absf(vf) * share * inv * 0.8, stop * cap * (1.0 if q.front else 0.78)) - signf(vf) * minf(absf(vf) * 2.0, 1.0) * ROLL[_surf] * fs
		if gas < 0.03 and stop < 0.03 and av < 0.7: fx -= vf * share * inv * 0.25
		var lock: bool = hand and not q.front; if lock: fx = -signf(vf) * minf(absf(vf) * share * inv * 0.8, cap * 0.75)
		var hold := 0.97 if hand else (0.86 if q.front else 0.72); fx = clampf(fx, -cap * 0.95, cap * 0.95) if stop > 0.0 else clampf(fx, -cap * hold, cap * hold); var room := sqrt(maxf(1.0 - (fx / maxf(cap, 1.0)) * (fx / maxf(cap, 1.0)), 0.06)); if lock: room = 0.42
		var al := atan2(vs, absf(vf) + 1.2); var fy := -cap * room * sin(1.45 * atan(9.5 * al)); fy = clampf(fy, -absf(vs) * share * inv * 0.62, absf(vs) * share * inv * 0.62); slip = maxf(slip, clampf((absf(al) - 0.13) * 5.0, 0.0, 1.0) * clampf(av * 0.2, 0.0, 1.0)); if lock and av > 3.0: slip = maxf(slip, 0.8)
		apply_force(n * fs + wf * fx + wsd * fy, p - X.origin); q.w = (0.0 if lock else vf / R); q.n = n; q.p = p
	# air and stability
	apply_central_force(-v * v.length() * 0.40); if on > 0: apply_central_force(-B.y * v.length_squared() * 0.55)
	if on >= 3 and av > 2.5:             # stability control: yaw follows the front wheels as far as the ground allows
		var rd := clampf(speed * tan(wheels[0].a) / (BASE * (1.0 + av * av / 1400.0)), -9.81 * mu0 / av * 0.92, 9.81 * mu0 / av * 0.92); var er := clampf(-rd - w.dot(B.y), -1.2, 1.2); apply_torque(B.y * er * 2300.0 * (1.2 if hand else 5.5) * clampf(av * 0.2, 0.0, 1.0))
	air = 0.0 if on > 0 else air + dt
	if on == 0 and air > 0.5: apply_torque((B.y.cross(Vector3.UP) * 2.2 - w * 0.6) * MASS * 0.8)
	skid = lerpf(skid, slip if on > 0 else 0.0, 0.2)

func _process(dt: float) -> void:
	if freeze: return
	for q: Dictionary in wheels:
		var n: Node3D = q.node; n.position.y = lerpf(n.position.y, q.at.y - DROOP + q.x, 1.0 - exp(-dt * 30.0)); n.rotation.y = -q.a if q.front else 0.0; var s: Node3D = q.spin; s.rotate_object_local(Vector3.RIGHT, -q.w * dt * (1.0 if s.scale.x > 0.0 else 1.0))
	wheel_steer.basis = Basis(_ax, -wheels[0].a * 5.0)
	var rn := _rain(absf(speed)); var on := rn > 0.02 and driven
	if on or wipe > 0.0:
		var T := 1.9 if rn < 0.5 else 1.35; wipe += dt / T; if wipe >= 1.0: wipe = fmod(wipe, 1.0) if on else 0.0
		var k := (0.5 - 0.5 * cos(TAU * wipe)) * (_way.size() - 1); var i := mini(int(k), _way.size() - 2); wiper.quaternion = _way[i].slerp(_way[i + 1], k - i); drops_mat.set_shader_parameter("beat", Vector2(wipe, T if on else 0.0))
	var dark: float = game.sky.dark if game != null else 0.0; var hl := (0.9 if driven else 0.0) if dark > 0.35 else (0.55 if driven else 0.0); lights = move_toward(lights, hl, dt * 4.0); var bl := 1.0 if driven and (brake > 0.05 and not _rev or hand) else 0.0; _blink = fmod(_blink + dt, 0.8)
	body_mat.set_shader_parameter("lamps", Vector4(lights, bl, 0.0, 0.0)); blob.visible = air < 0.1
	if driven: body_mat.set_shader_parameter("att", Vector4(0, 0, 0, clampf(rpm / 7200.0, 0.0, 1.0))); body_mat.set_shader_parameter("gau", Vector4(absf(speed) * 3.6, 0, 0, gear))
	for l in spots: l.visible = driven and dark > 0.35; l.light_energy = lights * 0.55 * smoothstep(0.35, 0.8, dark)

func info() -> Dictionary: return {speed = absf(linear_velocity.length()) * 3.6, unit = "km/h", gear = "R" if _rev and speed < 0.5 else ("N" if speed < 0.3 and throttle < 0.05 else str(gear)), rpm = rpm / 7200.0}

func stance() -> Dictionary:
	var b := Basis(_ax, clampf(-wheels[0].a * 5.0, -1.25, 1.25)) if wheels[0].has("a") else Basis(); var h: Array[Vector3] = []
	for s: float in [-1.0, 1.0]: h.append(_sc + b * Vector3(s * 0.178, 0.015, 0.0) + _ax * 0.055 + Vector3(s * 0.012, -0.03, 0.0))
	return {clip = "sit", hips = Vector3(0, 0.235, -0.60), lean = -0.42, hands = h, feet = [Vector3(-0.13, 0.20, -1.36), Vector3(0.12, 0.20, -1.38 - 0.04 * throttle)], toe = -0.75}
func view(on: bool) -> void: body_mat.set_shader_parameter("inside", 1.0 if on else 0.0)
