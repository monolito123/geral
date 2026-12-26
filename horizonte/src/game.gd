class_name Game
extends Node
## The player, the camera, the vehicles standing about and everything the buttons do.
const NEAR := {car = 260.0, bush = 800.0, jet = 1000.0, ship = 2600.0}
const WEATHER := {w_clear = [0.20, 0.30, 0.0, 0.0, 0.0], w_fair = [0.42, 0.55, 0.0, 0.0, 0.0], w_over = [0.80, 0.8, 0.0, 0.0, 0.32], w_mist = [0.50, 0.6, 0.75, 0.25, 0.10], w_storm = [0.95, 0.9, 0.10, 1.0, 0.85]}
const FLOW := [0.0, 1.0 / 150.0, 1.0 / 20.0]
var w: Node3D; var ui: UI; var snd: Sound; var fx: Fx; var me: Walker; var veh: Vehicle; var cam: Camera3D
var mode := "load"; var inside := false; var yaw := 0.0; var pitch := -0.1; var since := 9.0; var cq := Quaternion.IDENTITY; var zoom := 1.0; var near_v: Vehicle; var busy := false; var hint_t := 0.0
var stations: Array[Dictionary] = []; var mark := Vector3.INF; var clock := 0.0; var weather := "w_fair"; var _w := [0.42, 0.55, 0.0, 0.0, 0.0]; var _dist := 3.2; var _pedal := Vector2.ZERO; var _safe: Array[Transform3D] = []; var _st := 0.0; var _wet := 0.0; var _flip := 0.0; var _slow := 0.0; var _pose_t := 0.0; var _tour := 0.0; var _photo := Transform3D.IDENTITY; var _pf := 62.0; var _shake := 0.0; var _seen := {}; var _keys := {}
var _boom := Vector3.INF; var _boom_t := 0.0; var _boom_b := Vector3.BACK; var _boom_c := Transform3D.IDENTITY
var _shapes := {}; var _bodies := {}; var _free: Array[RID] = []; var _bt := 0.0
var cfg := {quality = -1, res = 1.0, dyn = true, fps = 60, sound = 0.8, sens = 1.0, invert = false, assist = true, show_fps = false, sex = "m", lang = "", flow = 1}

func load_cfg() -> void:
	var c := ConfigFile.new()
	if c.load("user://horizonte.cfg") == OK:
		for k: String in cfg: cfg[k] = c.get_value("set", k, cfg[k])
	Lang.setup(cfg.lang)
func save_cfg() -> void:
	var c := ConfigFile.new(); c.load("user://horizonte.cfg"); for k: String in cfg: c.set_value("set", k, cfg[k])
	c.save("user://horizonte.cfg")
func save_place() -> void:
	if me == null or mode == "menu" or mode == "load" or busy: return
	var c := ConfigFile.new(); c.load("user://horizonte.cfg"); var T: Transform3D = (veh as Node3D if veh else me as Node3D).global_transform; var air := veh is Aircraft and not (veh as Aircraft).on_ground
	c.set_value("save", "at", T.origin); c.set_value("save", "h", me.heading if veh == null else _heading(-T.basis.z)); c.set_value("save", "kind", ("walk" if veh == null else veh.title) + ("_air" if air else "")); c.set_value("save", "time", w.sky.time); c.set_value("save", "weather", weather); c.save("user://horizonte.cfg")
func saved() -> Dictionary:
	var c := ConfigFile.new(); if c.load("user://horizonte.cfg") != OK or not c.has_section("save"): return {}
	return {at = c.get_value("save", "at"), h = c.get_value("save", "h", 0.0), kind = c.get_value("save", "kind", "walk"), time = c.get_value("save", "time", 15.0), weather = c.get_value("save", "weather", "w_fair")}

static func _heading(f: Vector3) -> float: return atan2(f.x, -f.z)
static func at(x: float, z: float, h := 0.0, y := INF) -> Transform3D: return Transform3D(Basis(Vector3.UP, -h), Vector3(x, y, z))

func setup(world: Node3D) -> void:
	w = world; process_mode = Node.PROCESS_MODE_ALWAYS; cam = w.cam; cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; me = Walker.new(cfg.sex); w.add_child(me); me.visible = false; me.set_physics_process(false)
	for s: Array in Places.stations(w.crowd, w.sites.spawn): stations.append({kind = s[0], arg = s[1], at = s[2], v = null})
	for s in stations: if s.kind == "car": w.traffic.keep_clear(s.at.origin)
	fx = Fx.new(); w.add_child(fx); fx.setup(w.q); snd = Sound.new(); add_child(snd); snd.setup(self)

# ---- beginnings ----------------------------------------------------------------------------------------------------
func start(id: String) -> void:
	match id:
		"city": set_time(16.3); set_weather("w_fair", true); travel("walk", at(-1973.4, 11062.0, 0.0))
		"desert": set_time(17.0); set_weather("w_clear", true); var r := Places.road(Vector3(8700, 0, 4780)); travel("car", r[0])
		"forest": set_time(9.2); set_weather("w_fair", true); var T: Transform3D = Places.road(Vector3(-9350, 0, 9300), -2.3)[0]; travel("car", Transform3D(T.basis * Basis(Vector3.UP, PI), T.origin))
		"ice": set_time(14.2); set_weather("w_fair", true); travel("bush_air", at(-8300, -300, deg_to_rad(330), 2150.0))
		"sea": set_time(10.0); set_weather("w_fair", true); travel("ship", at(-3550.0, 900.0, deg_to_rad(185), 0.0))
		"jet": set_time(16.0); set_weather("w_fair", true); travel("jet_air", at(-5700, 6300, deg_to_rad(12), 520.0))
		"saved":
			var s := saved()
			if s.is_empty(): start("city"); return
			set_time(s.time); set_weather(s.weather, true); travel(s.kind, at(s.at.x, s.at.z, s.h, s.at.y))
func set_time(h: float) -> void: w.sky.time = h
func set_weather(k: String, now := false) -> void:
	weather = k
	if now: _w = WEATHER[k].duplicate(); _apply_weather()
func _apply_weather() -> void: var s: SkySystem = w.sky; s.coverage = _w[0]; s.cirrus = _w[1]; s.mist = _w[2]; s.wetness = _w[3]; s.storm = _w[4]

## to a named place of the map with one of its vehicles
func go(id: String, kind: String) -> void:
	var p := Places.find(id); var T := at(p[3], p[4], deg_to_rad(p[5]))
	if kind == "ship":
		if id == "pier": T = w.sites.spawn.ship
		elif id == "gvil": T = at(360.0, -2230.0, deg_to_rad(265.0), 0.0)
		elif id == "island": T = at(-12850.0, 13900.0, -0.4, 0.0)
		else: T.origin.y = 0.0
	elif kind != "walk":
		for s in stations:
			if s.kind == kind and Vector2(s.at.origin.x - p[3], s.at.origin.z - p[4]).length() < 420.0: T = s.at if s.v == null else s.v.global_transform; break
	elif id in ["lighthouse", "pier"]: T = w.sites.spawn[id]
	elif id == "airport": T = Places.field("city", 545.0, -150.0, -2.4)
	elif id in ["ffield", "dfield", "gfield"]: var n: String = {ffield = "forest", dfield = "desert", gfield = "glacier"}[id]; var q: Dictionary = {forest = [-395.0, -14.0], desert = [-205.0, -60.0], glacier = [-168.0, 8.0]}; T = Places.field(n, q[n][0], q[n][1], 0.6)
	elif id in ["dtown", "gvil", "ftown", "nvil"]: T = Places.road(Vector3(p[3], 0, p[4]), 4.4)[0]
	travel(kind, T)

## moves the player anywhere and waits until the ground there exists
func travel(kind: String, T: Transform3D) -> void:
	if busy: return
	busy = true; _boom = Vector3.INF; ui.show_mode("play"); await ui.fade(true); mode = "play"; get_tree().paused = false; var air := kind.ends_with("_air"); kind = kind.trim_suffix("_air")
	if veh: _get_out()
	me.visible = false; me.set_physics_process(false); var p := T.origin; if p.y == INF: p.y = maxf(World.height(p.x, p.z), World.water_level(p.x, p.z))
	for s in stations:
		if s.v != null and s.v.global_position.distance_to(p) > 400.0: _store(s)
	await w.settle(p); var h := _heading(-T.basis.z)
	if kind == "walk":
		p.y = _floor(p, p.y); me.visible = true; me.place(p + Vector3.UP * 0.05, h); me.set_physics_process(true); yaw = h; pitch = -0.08
	else:
		var v: Vehicle = null
		if not air:
			for s in stations:
				if s.kind == kind and Vector2(s.at.origin.x - p.x, s.at.origin.z - p.z).length() < 60.0: v = _bring(s); break
		if v == null: var s := {kind = kind, arg = 0 if kind != "bush" else 1, at = T, v = null}; stations.append(s); v = _bring(s)
		if air: var a: Aircraft = v; T.origin = p; a.launch(T, 62.0 if kind == "bush" else 210.0)
		enter(v)
	since = 9.0; zoom = 1.0; _safe.clear(); cq = _aim(); for i in 3: await get_tree().physics_frame
	_camera(1.0); w.tick(0.0); for i in 2: await get_tree().process_frame
	ui.fade(false); busy = false; _tip("walk" if veh == null else veh.title); save_place()

func _tip(k: String) -> void:
	if not _seen.has(k): _seen[k] = true; ui.hint(Lang.t("h_" + k))

## height of the ground or of a structure below a point
func _floor(p: Vector3, or_y: float) -> float:
	var h: Dictionary = w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.6, p + Vector3.DOWN * 9.0, 1 | 2 | 4 | 8)); return h.position.y if not h.is_empty() else maxf(or_y, World.height(p.x, p.z))

func _bring(s: Dictionary) -> Vehicle:
	if s.v != null: return s.v
	var T: Transform3D = s.at; if T.origin.y == INF: T.origin.y = World.height(T.origin.x, T.origin.z)
	if s.kind == "ship": T.origin.y = 0.0
	else: T.origin.y = maxf(T.origin.y, w.ground_y(T.origin.x, T.origin.z) if T.origin.distance_to(cam.global_position) < 400.0 else T.origin.y) + 0.02
	if s.kind == "car" and World.height(T.origin.x, T.origin.z) > T.origin.y - 1.0: var e := 1.4; var n := Vector3(World.height(T.origin.x - e, T.origin.z) - World.height(T.origin.x + e, T.origin.z), 2.0 * e, World.height(T.origin.x, T.origin.z - e) - World.height(T.origin.x, T.origin.z + e)).normalized(); var x := T.basis.x; x = (x - n * x.dot(n)).normalized(); T.basis = Basis(x, n, x.cross(n))
	var v: Vehicle = w.make(s.kind, s.arg); v.place(T); s.v = v; return v
func _store(s: Dictionary) -> void:
	if s.v == null or s.v == veh: return
	s.at = s.v.global_transform.orthonormalized(); w.vehicles.erase(s.v); s.v.queue_free(); s.v = null

func _manage() -> void:
	var p := cam.global_position; var P := me.global_position if veh == null else veh.global_position; near_v = null; var best := 1e9
	for s in stations:
		var d: float = s.at.origin.distance_to(p) if s.v == null else s.v.global_position.distance_to(p); var lim: float = NEAR[s.kind]
		if s.v == null:
			if d < lim: _bring(s); return
		elif d > lim * 1.3 and s.v != veh: _store(s)
		if s.v != null and s.v != veh:
			var v: Vehicle = s.v; var c := v.global_transform * v.door; var close := P.distance_to(v.global_position) < (450.0 if s.kind == "ship" else 62.0); if v.freeze == close: v.freeze = not close
			if veh == null and me.visible: var r := minf(P.distance_to(c), P.distance_to(v.global_position)); if r < v.reach and r < best: best = r; near_v = v

func enter(v: Vehicle) -> void:
	veh = v; inside = false; v.freeze = false; me.set_physics_process(false); me.get_parent().remove_child(me); v.vis.add_child(me); me.transform = Transform3D.IDENTITY; me.sit(v.stance()); me.visible = not (v is Aircraft and (v as Aircraft).jet); v.enter(); _pedal = Vector2.ZERO; since = 9.0; yaw = 0.0; pitch = 0.0; cq = _aim(); if v is Aircraft: (v as Aircraft).assist = cfg.assist; ui.lever = (v as Aircraft).power
	if v is Ship: ui.lever = (v as Ship).power
	_tip(v.title); snd.start(v)
func can_leave() -> bool:
	if veh is Aircraft: return (veh as Aircraft).on_ground and veh.speed < 4.0
	return veh.linear_velocity.length() < (4.0 if veh is Car else 6.0)
func _get_out() -> void: var v := veh; v.view(false); v.leave(); veh = null; v.vis.remove_child(me); w.add_child(me); me.stand(); me.inside_view(false); me.visible = true; inside = false; snd.stop()
func leave() -> void:
	if veh == null or not can_leave(): return
	var v := veh; var T := v.global_transform; _get_out(); var p := T * v.door
	if v is Car: var o := T * Vector3(-v.door.x, v.door.y, v.door.z); if _blocked(p) and not _blocked(o): p = o
	p.y = _floor(p, World.water_level(p.x, p.z) - 1.25) + 0.04; var h := _heading(-T.basis.z); me.place(p, h); me.set_physics_process(true); yaw = h; pitch = -0.1; since = 9.0; _dist = 1.4
func _blocked(p: Vector3) -> bool: var q := PhysicsShapeQueryParameters3D.new(); var s := SphereShape3D.new(); s.radius = 0.3; q.shape = s; q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 0.9); q.collision_mask = 3 | 4 | 8; return not w.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func call_car() -> void:
	if veh != null or busy: return
	var p := me.global_position; var T: Transform3D
	if City.inside(p.x, p.z): T = Places.kerb(w.crowd, p)
	else: var r := Places.road(p); var f := Vector3(sin(yaw), 0, -cos(yaw)); T = r[0] if r[1] < 40.0 else at(p.x + f.x * 5.0, p.z + f.z * 5.0, yaw + PI * 0.5)
	var c: Dictionary = {}
	for s in stations:
		if s.get("mine", false): c = s
	if c.is_empty(): c = {kind = "car", arg = 6, at = T, v = null, mine = true}; stations.append(c)
	if c.v != null: w.vehicles.erase(c.v); c.v.queue_free(); c.v = null
	c.at = T; _bring(c); ui.hint(Lang.t("called"))

# ---- buttons -------------------------------------------------------------------------------------------------------
func press(b: String) -> void:
	if busy: return
	match b:
		"use":
			if veh != null: leave()
			elif near_v != null: enter(near_v)
		"jump": me.jump = true
		"view": inside = not inside; _view()
		"gear": var a := veh as Aircraft; if a and not a.on_ground: a.gear_want = 0.0 if a.gear_want > 0.5 else 1.0
		"flap": var a := veh as Aircraft; if a: a.flap_want = 0.0 if a.flap_want > 0.9 else a.flap_want + 0.5
		"horn": snd.horn(veh)
		"flip": if veh is Car: var T := veh.global_transform; var f := -T.basis.z; veh.place(at(T.origin.x, T.origin.z, _heading(f), T.origin.y + 0.9))
		"call": call_car()
		"pause": pause("pause")
		"map": pause("map")
		"photo": _photo = cam.global_transform; _pf = cam.fov; pause("photo")
func _view() -> void:
	if veh: veh.view(inside)
	me.inside_view(inside); since = 9.0; if veh: yaw = 0.0; pitch = 0.0
func pause(m: String) -> void: mode = m; get_tree().paused = true; ui.show_mode(m); save_place()
func resume() -> void: mode = "play"; get_tree().paused = false; ui.show_mode("play")
func menu() -> void:
	save_place(); await ui.fade(true); if veh: _get_out()
	me.visible = false; me.set_physics_process(false); mode = "menu"; get_tree().paused = false; await scene(); ui.show_mode("menu"); ui.fade(false)
## the view behind the main menu
func scene() -> void: set_time(16.5); set_weather("w_fair", true); _tour = 0.0; await w.settle(Vector3(-2830, 60, 13050)); _camera(0.0)

func crashed(v: Vehicle) -> void:
	if v != veh or busy: return
	var q := v.global_position; var wl := World.water_level(q.x, q.z); var sea := q.y < wl + 2.0 and World.height(q.x, q.z) < wl; q.y = wl if sea else maxf(q.y, w.ground_y(q.x, q.z)); var hard := v.linear_velocity.length() > 32.0
	if inside: inside = false; _view()
	var b := cam.global_basis.z; _boom_b = Vector3(b.x, 0, b.z).normalized(); _boom_c = cam.global_transform; _boom_t = 0.0; _boom = q; v.linear_velocity *= 0.10 if hard else 0.5; v.vis.visible = not hard
	fx.boom(q, sea, hard); snd.crash(1.0); if sea: snd.shot("splash", 1.0, 0.7)
	ui.toast(Lang.t("crash"), Lang.t("again")); await get_tree().create_timer(3.2, false).timeout
	if veh != v or busy: _boom = Vector3.INF; if is_instance_valid(v): v.vis.visible = true
	if veh != v or busy: return
	var a := v as Aircraft; var h := _heading(-v.global_basis.z); var p := v.global_position; busy = true; await ui.fade(true); p.y = maxf(World.base_height(p.x, p.z), 0.0) + 700.0
	for i in 8: p.y = maxf(p.y, World.base_height(p.x + sin(h) * i * 400.0, p.z - cos(h) * i * 400.0) + 500.0)
	a.launch(at(p.x, p.z, h, p.y), 62.0 if not a.jet else 210.0); a.enter(); ui.lever = a.power; cq = _aim(); for i in 3: await get_tree().physics_frame
	_boom = Vector3.INF; v.vis.visible = true; _camera(1.0); ui.fade(false); busy = false

# ---- every step ------------------------------------------------------------------------------------------------------
func _key(a: Key, b: Key) -> float: return float(Input.is_physical_key_pressed(b)) - float(Input.is_physical_key_pressed(a))
func _hit(k: Key) -> bool: var d := Input.is_physical_key_pressed(k); var o: bool = _keys.get(k, false); _keys[k] = d; return d and not o
func _physics_process(dt: float) -> void:
	if mode != "play" or busy or w == null: return
	clock += dt; var s := ui.stick; s += Vector2(_key(KEY_A, KEY_D), _key(KEY_S, KEY_W)) + Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), -Input.get_joy_axis(0, JOY_AXIS_LEFT_Y)).snapped(Vector2(0.02, 0.02)) * (1.0 if Input.get_connected_joypads().size() > 0 else 0.0); s = s.limit_length(1.0); var P: Vector3
	if veh == null:
		P = me.global_position; me.move = (Vector2(sin(yaw), cos(yaw)) * s.y + Vector2(cos(yaw), -sin(yaw)) * s.x); me.fast = ui.held.has("run") or Input.is_physical_key_pressed(KEY_SHIFT); if _hit(KEY_SPACE): me.jump = true
		if since > 1.6 and s.y > -0.3: yaw += s.x * absf(s.x) * dt * 1.0
	else:
		P = veh.global_position; var gas := clampf(float(ui.held.has("gas")) + float(Input.is_physical_key_pressed(KEY_W)) + maxf(Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT), 0.0), 0.0, 1.0); var br := clampf(float(ui.held.has("brake")) + float(Input.is_physical_key_pressed(KEY_S)) + maxf(Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT), 0.0), 0.0, 1.0); _pedal = Vector2(move_toward(_pedal.x, gas, dt * (3.5 if gas > _pedal.x else 7.0)), move_toward(_pedal.y, br, dt * (4.0 if br > _pedal.y else 9.0)))
		if veh is Car: veh.throttle = _pedal.x; veh.brake = _pedal.y; veh.steer = signf(s.x) * pow(absf(s.x), 1.35); veh.hand = ui.held.has("hand") or Input.is_physical_key_pressed(KEY_SPACE); _car_checks(veh, dt)
		elif veh is Aircraft:
			var a: Aircraft = veh; ui.lever = clampf(ui.lever + dt * 0.55 * (float(Input.is_physical_key_pressed(KEY_R)) - float(Input.is_physical_key_pressed(KEY_F))), 0.0, 1.0); a.power = ui.lever; a.stick = Vector2(signf(s.x) * pow(absf(s.x), 1.3), signf(s.y) * pow(absf(s.y), 1.3) * (-1.0 if cfg.invert else 1.0)); a.rudder = s.x if a.on_ground and a.speed < 45.0 else 0.0; a.brake = 1.0 if ui.held.has("brake") or Input.is_physical_key_pressed(KEY_B) else 0.0
		elif veh is Ship: ui.lever = clampf(ui.lever + dt * 0.55 * _key(KEY_S, KEY_W), -1.0, 1.0); (veh as Ship).power = ui.lever; (veh as Ship).rudder = s.x
		_edge(P)
	if _hit(KEY_E): press("use")
	if _hit(KEY_V): press("view")
	if _hit(KEY_G): press("gear")
	if _hit(KEY_H): press("horn")
	_solids(P, dt)

func _car_checks(c: Car, dt: float) -> void:
	var T := c.global_transform; var deep := World.water_level(T.origin.x, T.origin.z) - T.origin.y; _st += dt
	if _st > 1.0 and c.air < 0.05 and T.basis.y.y > 0.8 and deep < 0.1: _st = 0.0; _safe.append(T); if _safe.size() > 6: _safe.pop_front()
	_wet = _wet + dt if deep > 0.95 else 0.0; _flip = _flip + dt if T.basis.y.y < 0.35 and c.linear_velocity.length() < 1.5 else 0.0
	if deep > 0.6: c.linear_velocity *= 1.0 - dt * 1.6; c.apply_central_force(Vector3.UP * c.mass * 9.0 * clampf(deep - 0.5, 0.0, 0.9))
	if _wet > 2.2 and not _safe.is_empty(): _wet = 0.0; ui.toast(Lang.t("drown"), ""); busy = true; await ui.fade(true); c.place(_safe[0].translated(Vector3.UP * 0.3)); await w.settle(_safe[0].origin); _camera(1.0); ui.fade(false); busy = false
	if _flip > 2.0: _flip = 0.0; press("flip")
func _edge(p: Vector3) -> void:
	var r := maxf(absf(p.x), absf(p.z)); ui.warn = "far" if r > 19500.0 else ""
	if r > 24000.0 and not busy: var T := veh.global_transform; var q := p.limit_length(17500.0); busy = true; await ui.fade(true); veh.global_transform = at(q.x, q.z, atan2(-q.x, q.z), T.origin.y); veh.linear_velocity = Vector3(-q.x, 0, -q.z).normalized() * veh.linear_velocity.length(); veh.reset_physics_interpolation(); await w.settle(veh.global_position); cq = _aim(); _camera(1.0); ui.fade(false); busy = false

## trunks, rocks and posts around the player get bodies
func _solids(p: Vector3, dt: float) -> void:
	_bt -= dt
	if _bt > 0.0: return
	_bt = 0.12; var want := {}; var q := p + (veh.linear_velocity * 0.45 if veh else Vector3.ZERO); var r := 30.0 if veh else 14.0; var L: Array = []
	if p.y - World.base_height(p.x, p.z) < 30.0: L = w.flora.trunks(q, r) + w.scatter.solids(q, r)
	var sp: PhysicsDirectSpaceState3D = null
	for t: Array in L: var a: Vector3 = t[0]; want[Vector2i(roundi(a.x * 8.0), roundi(a.z * 8.0))] = t
	for k: Vector2i in _bodies.keys():
		if not want.has(k): PhysicsServer3D.body_set_space(_bodies[k], RID()); _free.append(_bodies[k]); _bodies.erase(k)
	for k: Vector2i in want:
		if _bodies.has(k) or _bodies.size() > 220: continue
		var t: Array = want[k]; var rad := clampf(snappedf(t[1], 0.08), 0.08, 3.2)
		if not _shapes.has(rad): var sh := PhysicsServer3D.cylinder_shape_create(); PhysicsServer3D.shape_set_data(sh, {radius = rad, height = minf(6.0, 3.0 + rad)}); _shapes[rad] = sh
		var b: RID
		if _free.is_empty(): b = PhysicsServer3D.body_create(); PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC); PhysicsServer3D.body_set_collision_layer(b, 8); PhysicsServer3D.body_set_collision_mask(b, 0)
		else: b = _free.pop_back(); PhysicsServer3D.body_clear_shapes(b)
		PhysicsServer3D.body_add_shape(b, _shapes[rad]); PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, t[0] + Vector3.UP * (1.0 if rad > 0.6 else 1.6) * minf(rad * 1.2, 1.0))); PhysicsServer3D.body_set_space(b, w.get_world_3d().space); _bodies[k] = b

# ---- camera ------------------------------------------------------------------------------------------------------------
## the direction the outside camera wants to look along
func _aim() -> Quaternion:
	if veh == null: return Quaternion(Vector3.UP, -yaw)
	var B := veh.global_basis; var f := -B.z; var v := veh.linear_velocity; var up := Vector3.UP
	if veh is Aircraft: if v.length() > 12.0: f = f.lerp(v.normalized(), 0.55).normalized(); up = B.y if absf(f.y) > 0.88 else (Vector3.UP * 0.72 + B.y * 0.28).normalized()
	elif veh is Car: var u := Vector3(v.x, 0, v.z); f.y *= 0.55; if u.length() > 4.0 and u.dot(f) > 0.0: f = f.lerp(Vector3(u.normalized().x, f.y, u.normalized().z), 0.45).normalized()
	else: f.y = 0.0
	return Basis.looking_at(f.normalized(), up).get_rotation_quaternion()

func look(d: Vector2) -> void:
	if d == Vector2.ZERO: return
	since = 0.0; var k: float = 0.0026 * cfg.sens * (cam.fov / 62.0); yaw += d.x * k; pitch = clampf(pitch - d.y * k, -1.25, 1.1)

func _process(dt: float) -> void:
	if w == null or mode == "load": return
	dt = minf(dt, 0.1); since += dt; look(ui.take_look() + Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)).snapped(Vector2(0.05, 0.05)) * 900.0 * dt * (1.0 if Input.get_connected_joypads().size() > 0 else 0.0))
	var T: Array = WEATHER[weather]
	for i in 5: _w[i] = move_toward(_w[i], T[i], dt * 0.05)
	_apply_weather(); w.sky.day_speed = FLOW[cfg.flow] if mode == "play" else 0.0
	if mode == "play": _pose_t += dt; me.look = Vector2(yaw if veh == null else yaw, pitch); if veh: me.at_controls = veh.stance()
	_slow -= dt; if _slow < 0.0 and not busy and mode == "play": _slow = 0.3; _manage()
	_camera(dt); w.tick(dt if not get_tree().paused else 0.0); var p := cam.global_position
	var sh: float = w.sky.gloom(p, -cam.global_basis.z, w.city.openness(p)); if inside and veh: sh = maxf(sh, 0.25)
	w.sky.shade = lerpf(w.sky.shade, sh, 1.0 - exp(-dt * 1.8)) if dt > 0.0 else sh; fx.update(self, dt); snd.update(dt)

func _camera(dt: float) -> void:
	var near := 0.25; var fov := 62.0; var X: Transform3D
	if mode == "menu": _tour += dt; var a := -0.55 + sin(_tour * 0.021) * 0.35; var c := Vector3(-2350, 40, 12250); X = Transform3D(Basis.IDENTITY, c + Vector3(sin(a) * 1050.0, 42.0 + sin(_tour * 0.03) * 12.0, cos(a) * 1050.0)).looking_at(c + Vector3(0, 60, 0)); fov = 44.0
	elif mode == "photo":
		var s := ui.stick; var B := Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, pitch); if _photo.basis.determinant() != 0.0 and since > 8.9: B = _photo.basis
		_photo.origin += (B * Vector3(s.x, 0, -s.y)) * dt * (8.0 + maxf(_photo.origin.y - World.height(_photo.origin.x, _photo.origin.z), 0.0) * 0.4); _photo.origin.y = maxf(_photo.origin.y, maxf(World.height(_photo.origin.x, _photo.origin.z), World.water_level(_photo.origin.x, _photo.origin.z) + 0.3) + 0.35); _photo.basis = B; X = _photo; fov = _pf
	elif _boom != Vector3.INF:                                                      # the place of a crash, from a safe distance
		_boom_t += dt; var o := _boom + _boom_b * (30.0 + 5.0 * _boom_t) + Vector3.UP * (9.0 + 2.2 * _boom_t); o.y = maxf(o.y, maxf(World.height(o.x, o.z), World.water_level(o.x, o.z)) + 4.0); X = _boom_c.interpolate_with(Transform3D(Basis.IDENTITY, o).looking_at(_boom + Vector3.UP * 5.0), smoothstep(0.0, 0.7, _boom_t))
	elif veh == null: X = _cam_walk(dt); near = 0.06 if inside else 0.12
	elif inside:
		var B := veh.get_global_transform_interpolated(); if since > 3.0 and not veh is Ship: yaw = lerpf(yaw, 0.0, 1.0 - exp(-dt * 3.0)); pitch = lerpf(pitch, 0.0, 1.0 - exp(-dt * 3.0))
		yaw = clampf(yaw, -2.7, 2.7) if not veh is Ship else yaw; var tilt := -0.10 if not veh is Ship else -0.02; X = B * Transform3D(Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, pitch + tilt), veh.seat + Vector3(sin(yaw) * 0.08, 0, 0) + _jolt(dt)); near = 0.05; fov = 70.0 if not veh is Ship else 62.0
	else:
		if since > 2.6: yaw = lerp_angle(yaw, 0.0, 1.0 - exp(-dt * 2.4)); pitch = lerpf(pitch, 0.0, 1.0 - exp(-dt * 2.4))
		var B := veh.get_global_transform_interpolated(); var sp := veh.linear_velocity.length(); var k := 3.2 if veh is Aircraft else (5.0 if veh is Car else 1.6); cq = cq.slerp(_aim(), 1.0 - exp(-dt * k)) if dt < 0.9 else _aim(); var tilt := -0.15 if veh is Car else (-0.10 if veh is Aircraft else -0.13); var Q := Basis(cq) * Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, pitch + tilt)
		var t := B.origin + (B.basis.y if veh is Aircraft else Vector3.UP) * veh.chase.y; var d := veh.chase.z * zoom * (1.0 + clampf(sp * (0.004 if veh is Car else 0.0012), 0.0, 0.25)); _dist = _clear(t, Q.z, d, dt); X = Transform3D(Q, t + Q.z * _dist); fov = clampf(62.0 + sp * (0.22 if veh is Car else 0.05), 60.0, 78.0) if not veh is Ship else 56.0
		var lo := maxf(World.height(X.origin.x, X.origin.z) + 0.45, World.water_level(X.origin.x, X.origin.z) + (0.9 if veh is Ship else 0.5)); X.origin.y = maxf(X.origin.y, lo)
	cam.near = near; cam.fov = lerpf(cam.fov, fov / (1.0 if mode == "photo" else 1.0), 1.0 - exp(-dt * 5.0)) if dt < 0.9 and mode != "photo" else fov; cam.global_transform = X.orthonormalized()

func _jolt(dt: float) -> Vector3:
	var s := veh.linear_velocity.length(); var a := 0.0
	if veh is Car: a = clampf(s / 45.0, 0.0, 1.0) * (0.004 + 0.012 * float((veh as Car)._surf > 0))
	elif veh is Aircraft: a = 0.0015 if not (veh as Aircraft).on_ground else clampf(s / 40.0, 0.0, 1.0) * 0.008
	_shake += dt * 21.0; return Vector3(sin(_shake * 0.73) * 0.4, sin(_shake) + sin(_shake * 1.7) * 0.6, 0) * a

## distance free of walls behind the target
func _clear(t: Vector3, back: Vector3, d: float, dt: float) -> float:
	var ex: Array[RID] = [me.get_rid()]; if veh: ex.append(veh.get_rid())
	var h: Dictionary = w.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(t, t + back * (d + 0.4), 1 | 2 | 8, ex)); var free := d if h.is_empty() else maxf(t.distance_to(h.position) - 0.35, 0.5); return minf(free, lerpf(_dist, free, 1.0 - exp(-dt * 4.0)) if free > _dist else free)

func _cam_walk(dt: float) -> Transform3D:
	var P := me.get_global_transform_interpolated().origin; var B := Basis(Vector3.UP, -yaw) * Basis(Vector3.RIGHT, pitch)
	if inside: var h := me.pose[Rig.HEAD]; return Transform3D(B, me.vis.get_global_transform_interpolated() * (h.origin + h.basis * Vector3(0.0, 0.0, 0.0) + Vector3(0, 0.10, 0.10)))
	var t := P + Vector3(0, 1.52 - me._land - 0.35 * me._swim, 0) + B.x * 0.28; _dist = _clear(t, B.z, 2.9 * zoom, dt); var o := t + B.z * _dist; o.y = maxf(o.y, maxf(World.height(o.x, o.z) + 0.22, World.water_level(o.x, o.z) + 0.35 if me.swim else -99.0)); return Transform3D(B, o)

func info() -> Dictionary:
	if veh: var d := veh.info(); d.kind = veh.title; return d
	return {kind = "walk", speed = me.v * 3.6}
func here() -> Vector3: return (veh.global_position if veh else me.global_position) if mode != "photo" else cam.global_position
func facing() -> float: return _heading(-cam.global_basis.z)
func _notification(n: int) -> void:
	if n == NOTIFICATION_APPLICATION_PAUSED or n == NOTIFICATION_WM_CLOSE_REQUEST: save_place(); save_cfg()
	elif n == NOTIFICATION_WM_GO_BACK_REQUEST: ui.back()
func _exit_tree() -> void:
	for b: RID in _bodies.values() + _free: PhysicsServer3D.free_rid(b)
	for s: RID in _shapes.values(): PhysicsServer3D.free_rid(s)
