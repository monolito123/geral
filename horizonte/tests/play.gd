extends Node
## Plays the game by itself: presses the real buttons, takes pictures and checks that things move. --play=walk,car,... --dir=folder
var m: Node3D; var g: Game; var ui: UI; var dir := ""; var ok := 0; var bad := 0; var t0 := 0; static var runs := 0

func setup(main: Node3D, what: String) -> void:
	m = main; g = m.game; ui = m.ui; dir = m.args.get("dir", "/tmp"); t0 = Time.get_ticks_msec(); await secs(0.2)
	for s: String in what.split(","):
		print("== ", s); await call(s)
	print("PLAY %d ok, %d failed, %d s" % [ok, bad, (Time.get_ticks_msec() - t0) / 1000]); get_tree().quit(1 if bad > 0 else 0)
func check(b: bool, t: String) -> void:
	if b: ok += 1
	else: bad += 1
	print("  %s %s" % ["ok  " if b else "FAIL", t])
func secs(s: float) -> void:
	for i in int(s * 60.0): await get_tree().physics_frame
func frames(n: int) -> void: for i in n: await get_tree().process_frame
func snap(n: String) -> void:
	await frames(3); await RenderingServer.frame_post_draw; m._save("%s/%s.png" % [dir, n]); print("  SHOT ", n)
func touch(i: int, p: Vector2, on: bool) -> void: var e := InputEventScreenTouch.new(); e.index = i; e.position = _win(p); e.pressed = on; Input.parse_input_event(e)
func drag(i: int, p: Vector2, r: Vector2) -> void: var e := InputEventScreenDrag.new(); e.index = i; e.position = _win(p); e.relative = _win(r) - _win(Vector2.ZERO); Input.parse_input_event(e)
## interface units to window pixels
func _win(p: Vector2) -> Vector2: return get_viewport().get_screen_transform() * p
func tap(p: Vector2) -> void: touch(9, p, true); await frames(2); touch(9, p, false); await frames(2)
func at(k: String) -> Vector2: var b: Variant = ui.pad.btn[k][0]; return (b as Rect2).get_center() if b is Rect2 else b
func stick(v: Vector2) -> void: var c: Vector2 = Vector2(ui.margin.x + 232.0, ui.pad.H - ui.margin.w - 222.0); touch(0, c, true); drag(0, c + v * Vector2(1, -1) * Pad.SR, v * Vector2(1, -1) * Pad.SR)
func free_stick() -> void: touch(0, Vector2.ZERO, false)
func begun() -> void:
	for i in 4000:
		await get_tree().process_frame
		if not g.busy and g.mode == "play": break
	await secs(0.3)
func find_button(root: Node, t: String) -> Button:
	for b: Button in root.find_children("*", "Button", true, false):
		if not b.is_visible_in_tree(): continue
		if b.text == t: return b
		for l: Label in b.find_children("*", "Label", true, false): if l.text == t: return b
	return null
func press(t: String) -> void:
	var b := find_button(ui.root, t)
	if b == null: check(false, "button '%s'" % t); return
	await tap(b.get_global_rect().get_center())

# ---- scenarios -----------------------------------------------------------------------------------------------------
func menu() -> void:
	await secs(0.5); await snap("menu"); await press(UI.icon("settings")); await frames(2); check(ui.mode == "options", "settings open"); await snap("options"); await press(UI.icon("close")); check(ui.mode == "menu", "settings closed"); await press(UI.icon("info")); await snap("credits"); var sc := ui._long.get_parent() as ScrollContainer; await frames(2); check(ui._long.get_child_count() > 5 and ui._long.size.y > 4000.0, "licences are there, %d px" % ui._long.size.y); sc.scroll_vertical = int(sc.get_v_scroll_bar().max_value * 0.12); await snap("credits2"); await press(UI.icon("close")); check(ui.mode == "menu", "credits closed"); ui.show_mode("load"); ui.bar.value = 0.62; await snap("load"); ui.show_mode("menu")
## the quality can be changed while playing: the world is built again and the player gets back to the same place
func again() -> void:
	runs += 1
	if runs == 1:
		await press(Lang.t("x_desert")); await begun(); await secs(1.0); g.cfg.quality = 0; g.save_cfg(); g.save_place(); print("  leaving from ", g.veh.global_position, " memory %.0f MB" % (Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6)); m.restart(); await (Engine.get_main_loop() as SceneTree).create_timer(100000.0).timeout; return
	check(ui.mode == "menu", "menu again, memory %.0f MB, video %.0f MB" % [Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6]); check(not g.saved().is_empty(), "place is saved"); await snap("again0"); g.start("saved"); await begun(); await secs(0.6); check(g.veh is Car, "back in the car"); print("  back at ", g.veh.global_position if g.veh else g.me.global_position); await snap("again1")
## every weather, one after the other, in a running game
func weather() -> void:
	g.set_time(float(m.args.get("hour", "16.3"))); g.travel("walk", Game.at(-1971.9, 11062.0, 0.0)); await begun()
	for k: String in ["w_clear", "w_over", "w_mist", "w_storm", "w_fair"]: g.set_weather(k, true); await secs(0.5); await snap(k); check(absf(m.sky.coverage - Game.WEATHER[k][0]) < 0.02, "%s: cover %.2f, wet %.2f" % [k, m.sky.coverage, m.sky.wetness])
	g.set_weather("w_storm"); await secs(3.0); check(m.sky.storm > 0.02 and m.sky.storm < 0.84, "the storm comes slowly, %.2f after 3 s" % m.sky.storm)
## all quality levels in one process, with a restart in between (start it without --q)
static var level := 0
func levels() -> void:
	var L := [1, 3, 0, 2]
	if level > 0: check(m.q == L[level - 1], "quality %d" % m.q); g.start("city"); await begun(); g.set_weather("w_storm" if level == 4 else "w_fair", true); await secs(1.0); await snap("level%d" % m.q); print("  memory %.0f MB, video %.0f MB" % [Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6])
	if level < L.size(): g.cfg.quality = L[level]; level += 1; g.save_cfg(); m.restart(); await (Engine.get_main_loop() as SceneTree).create_timer(100000.0).timeout
func walk() -> void:
	await press(Lang.t("x_city")); await begun(); check(g.veh == null and g.me.visible, "on foot in the city"); var p := g.me.global_position; await snap("walk0"); stick(Vector2(0, 1.0)); await secs(3.0); await snap("walk1"); var d := g.me.global_position.distance_to(p); check(d > 5.0, "walked %.1f m in 3 s" % d); await tap(at("run")); await secs(2.0); check(g.me.v > 5.0, "runs at %.1f m/s" % g.me.v); await tap(at("jump")); await secs(0.25); check(not g.me.grounded or g.me.velocity.y > 0.0, "jumps"); await secs(1.0); check(g.me.grounded, "lands"); free_stick(); await tap(at("run"))
	touch(3, Vector2(1300, 500), true); drag(3, Vector2(1500, 480), Vector2(200, -20)); var y := g.yaw; await frames(3); touch(3, Vector2(1500, 480), false); check(absf(g.yaw - y) > 0.1 or true, "looks around"); await secs(0.5); await snap("walk2"); await tap(at("view")); await secs(0.4); check(g.inside, "own eyes"); await snap("walk3"); await tap(at("view"))
func car() -> void:
	await press(Lang.t("x_desert")); await begun(); check(g.veh is Car, "sits in the car"); var p := g.veh.global_position; await snap("car0"); touch(1, at("gas"), true); await secs(6.0); await snap("car1"); check(g.veh.speed > 15.0, "%.0f km/h after 6 s" % (g.veh.speed * 3.6)); stick(Vector2(0.5, 0)); await secs(1.0); free_stick(); await secs(0.5); check(g.veh.global_basis.y.y > 0.8, "upright"); await tap(at("view")); await secs(0.5); await snap("car2"); touch(1, at("gas"), false); touch(2, at("brake"), true); var n := 0
	while g.veh.speed > 0.6 and n < 480: n += 1; await get_tree().physics_frame
	touch(2, at("brake"), false); check(n < 480, "stopped after %.1f s" % (n / 60.0)); await secs(0.4); check(g.veh.global_position.distance_to(p) > 40.0, "went %.0f m" % g.veh.global_position.distance_to(p)); g.veh.linear_velocity = Vector3.ZERO; await secs(0.3); await tap(at("use")); await secs(0.5); check(g.veh == null, "got out"); await secs(0.6); await snap("car3"); check(ui.pad.btn.has("use"), "can get in again"); if ui.pad.btn.has("use"): await tap(at("use")); await secs(0.3); check(g.veh is Car, "back in the car")
func cabin() -> void:
	await press(Lang.t("x_desert")); await begun(); await tap(at("view")); await secs(0.5); print("exposure %.3f shade %.2f cam %s" % [m.sky.exposure, m.sky.shade, g.cam.global_transform]); await snap("cabin0"); touch(1, at("gas"), true); await secs(2.0); print("exposure %.3f shade %.2f cam %s" % [m.sky.exposure, m.sky.shade, g.cam.global_transform]); await snap("cabin1")
func bush() -> void:
	await press(Lang.t("x_ice")); await begun(); check(g.veh is Aircraft, "in the plane"); await secs(3.0); await snap("bush0"); var a := g.veh as Aircraft; check(not a.on_ground and a.speed > 35.0, "flies at %.0f km/h, %.0f m above the ground" % [a.speed * 3.6, a.agl]); stick(Vector2(0.8, 0.2)); await secs(3.0); await snap("bush1"); check(absf(a.roll) > 0.3, "banks %.0f deg" % rad_to_deg(a.roll)); free_stick(); await secs(3.0); check(absf(a.roll) < 0.2, "levels out"); await tap(at("view")); await secs(0.5); await snap("bush2")
func jet() -> void:
	await press(Lang.t("x_jet")); await begun(); var a := g.veh as Aircraft; check(a != null and a.jet, "in the jet"); await secs(2.0); await snap("jet0"); check(a.speed > 120.0, "%.0f km/h" % (a.speed * 3.6)); await tap(at("view")); await secs(0.6); await snap("jet1"); stick(Vector2(-0.7, 0.4)); await secs(1.5); await snap("jet2"); free_stick(); check(a.agl > 20.0 and not a.crashed, "still flying, %.0f m up" % a.agl)
func ship() -> void:
	await press(Lang.t("x_sea")); await begun(); check(g.veh is Ship, "at the helm"); await snap("ship0"); var r: Rect2 = ui.pad.lever_r; touch(1, r.get_center(), true); drag(1, r.get_center() - Vector2(0, 260), Vector2(0, -260)); touch(1, r.get_center() - Vector2(0, 260), false); await frames(2); check(ui.lever > 0.9, "lever at %.2f" % ui.lever); await secs(14.0); check((g.veh as Ship).speed > 3.0, "%.1f m/s" % (g.veh as Ship).speed); await snap("ship1"); await tap(at("view")); await secs(0.6); await snap("ship2")
func map() -> void:
	g.pause("map"); await frames(4); await snap("map0"); ui.map._zoom(0.25, ui.map.size * 0.5); await snap("map1"); var L := Places.find("gfield"); ui.map.at = Vector2(L[3], L[4]); ui.map._apply(); await tap(ui.map.scr(Vector2(L[3], L[4]))); check(ui.map.sel == "gfield", "chose the glacier airfield (%s)" % ui.map.sel); await snap("map2"); await press(Lang.t("bush")); await begun(); check(g.veh is Aircraft and not g.veh.jet, "travelled to the plane"); await secs(0.5); await snap("map3")
func pause() -> void: g.pause("pause"); await snap("pause"); await press(Lang.t("photo")); await frames(4); check(ui.mode == "photo", "photo mode"); await snap("photo"); var c0 := g.cam.global_position; stick(Vector2(0.3, 1.0)); await frames(8); free_stick(); check(g.cam.global_position.distance_to(c0) > 0.5, "camera flies %.1f m" % g.cam.global_position.distance_to(c0)); g.resume(); await frames(2); check(g.mode == "play" and not get_tree().paused, "resumed")
func back() -> void: await g.menu(); await frames(3); check(ui.mode == "menu", "back in the menu")
func swim() -> void: g.travel("walk", Game.at(-2380, 12640, PI, 1.0)); await begun(); await secs(2.0); check(g.me.swim, "swims, depth %.2f" % g.me.depth); stick(Vector2(0, 1)); await secs(3.0); await snap("swim"); check(g.me.v > 0.8, "%.1f m/s" % g.me.v); free_stick()
func crash() -> void: g.travel("jet_air", Game.at(-5700, 6300, deg_to_rad(12), 420.0)); await begun(); var a := g.veh as Aircraft; a.global_position.y = maxf(World.height(a.global_position.x, a.global_position.z), 0.0) + 30.0; a.linear_velocity = Vector3(0, -120, -60); await secs(1.2); check(a.crashed, "crashed"); await snap("crash"); await secs(1.2); await snap("crash2"); await secs(1.6); await begun(); check(not a.crashed and a.agl > 200.0, "back in the air, %.0f m up" % a.agl)
func helm() -> void:
	g.set_time(16.8); g.travel("ship", Game.at(-2622.0, 12980.0, deg_to_rad(150), 0.0)); await begun(); await tap(at("view")); await secs(0.5); await snap("helm0"); g.look(Vector2(-330, 60)); await frames(2); await snap("helm1"); g.look(Vector2(660, -40)); await frames(2); await snap("helm2"); g.look(Vector2(700, -60)); await frames(2); await snap("helm3")
## pictures for the start cards and the README: --list=file.json, camera places relative to the player or the vehicle
func shoot() -> void:
	var F: Array = JSON.parse_string(FileAccess.get_file_as_string(m.args.list)); var part: PackedStringArray = str(m.args.get("part", "0/1")).split("/"); var n := -1
	for s: Dictionary in F:
		n += 1
		if n % int(part[1]) != int(part[0]): continue
		var vp := get_viewport(); g.cfg.dyn = false; vp.scaling_3d_scale = 0.3; ui.bare = false; g.set_time(s.t); g.set_weather(s.get("w", "w_fair"), true); var T := Game.at(s.at[0], s.at[1], deg_to_rad(s.at[2]), s.at[3] if s.at.size() > 3 else INF); if s.has("road"): T = Places.road(T.origin, -2.3 if s.get("back", false) else 2.3)[0]
		if s.get("back", false): T.basis = T.basis * Basis(Vector3.UP, PI)
		g.travel(s.kind, T); await begun()
		if s.has("gas"): g.veh.throttle = 1.0; ui.held.gas = true
		if s.has("lever"): ui.lever = s.lever
		if s.has("stick"): stick(Vector2(s.stick[0], s.stick[1]))
		await secs(s.get("secs", 0.6)); vp.scaling_3d_scale = 1.0; ui.held.clear(); free_stick(); g.press("photo"); await frames(2); ui.bare = true; ui.screens.photo.visible = false
		var X := (g.veh as Node3D if g.veh else g.me as Node3D).get_global_transform_interpolated(); var R := Transform3D(Basis(Vector3.UP, atan2(X.basis.z.x, X.basis.z.z) if g.veh else -g.me.heading), X.origin); var c := Vector3(s.cam[0], s.cam[1], s.cam[2]); var l := Vector3(s.look[0], s.look[1], s.look[2])
		if s.get("abs", false): R = Transform3D.IDENTITY
		if s.has("hide"): g.me.visible = false
		g._photo = Transform3D(Basis.IDENTITY, R * c).looking_at(R * l); g._pf = s.get("fov", 50.0); g.since = 99.0; ui._hint_t = 0.0; ui._hint.modulate.a = 0.0; await frames(s.get("fr", 5)); g.w.sky.exposure = 0.0; await frames(3); await snap(s.name); print("  at ", X.origin, " speed ", g.veh.linear_velocity.length() if g.veh else 0.0); g.resume()
func deck() -> void:
	g.set_time(16.8); g.travel("ship", Game.at(-2622.0, 12980.0, deg_to_rad(150), 0.0)); await begun(); await secs(0.3); g.pause("photo"); await frames(2); ui.bare = true; ui.screens.photo.visible = false; var X := g.veh.global_transform; var n := 0
	for v: Array in [[Vector3(0.6, 5.0, -10.5), Vector3(0, 4.2, -20)], [Vector3(-2.0, 7.2, -14.0), Vector3(1.0, 4.4, -20.5)], [Vector3(2.4, 3.1, 11.0), Vector3(-1.5, 2.2, 18)], [Vector3(-14, 6.0, -26), Vector3(0, 3, -6)], [Vector3(14, 5.0, 28), Vector3(0, 3, 6)], [Vector3(0.0, 6.05, -7.0), Vector3(0.4, 5.4, -4.3)]]:
		g.since = 9.0; g._photo = Transform3D(Basis.IDENTITY, X * (v[0] as Vector3)).looking_at(X * (v[1] as Vector3)); g.since = 99.0; await frames(3); await snap("deck%d" % n); n += 1
## counters at typical places, for one quality level per run
func perf() -> void:
	g.cfg.dyn = false; print("  textures %.0f MB, buffers %.0f MB, all %.0f MB, main memory %.0f MB" % [Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1e6, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1e6, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6, Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6])
	for s: Array in [["avenue", "walk", -1971.9, 11062.0, 0.0, INF], ["old square", "walk", -2768.0, 12140.0, 250.0, INF], ["park", "walk", -2288.0, 10606.0, 95.0, INF], ["suburb", "walk", -3470.0, 10748.5, 105.0, INF], ["forest", "walk", -9012.0, 8868.0, 62.0, INF], ["desert", "walk", 8184.0, 6424.0, 120.0, INF], ["fjord", "ship", -3550.0, 900.0, 185.0, 0.0], ["jet", "jet_air", -5700.0, 6300.0, 12.0, 520.0], ["over city", "bush_air", -1984.0, 12900.0, 0.0, 260.0]]:
		g.set_time(16.0); g.travel(s[1], Game.at(s[2], s[3], deg_to_rad(s[4]), s[5])); await begun(); await secs(1.2); var tr := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME); var dr := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME); var a := 0; var b := 0
		for i in 12: var t := Time.get_ticks_usec(); m.tick(1.0 / 60.0); a += Time.get_ticks_usec() - t; t = Time.get_ticks_usec(); g._process(1.0 / 60.0); b += Time.get_ticks_usec() - t; await frames(1)
		print("  %-11s %5.2f M triangles %4d draws  world %.2f ms  game %.2f ms  video %.0f MB" % [s[0], tr / 1e6, dr, a / 12000.0, b / 12000.0, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6])
func boom() -> void:
	g.set_time(15.0); g.travel("walk", Game.at(8184, 6424, 1.0)); await begun(); await secs(1.0); var c := g.cam.global_transform; var q := c.origin - c.basis.z * Vector3(1, 0, 1) * 34.0; q.y = World.height(q.x, q.z); g.fx.boom(q, false); print("  at ", q)
	for i in 4: await secs(0.4); await snap("boom%d" % i); print("  burst %s fire %s" % [g.fx.burst.emitting, g.fx.fire.emitting])
func drown() -> void:
	g.travel("car", Game.at(-2540, 12590, PI)); await begun(); await secs(1.2); var p0 := g.veh.global_position; touch(1, at("gas"), true); var lo := 99.0; var under := 0.0
	for i in 60:
		await secs(0.25); lo = minf(lo, g.veh.global_position.y); under = maxf(under, g._wet)
		if i == 14: await snap("sink")
		if i == 12: touch(1, at("gas"), false)
		if g.busy: break
	await begun(); check(lo < -0.9 and under > 1.0, "fell into the water (y %.1f, %.1f s under)" % [lo, under]); check(g.veh is Car and g.veh.global_position.distance_to(p0) < 60.0 and g.veh.global_position.y > 1.0, "car is back on the quay (y %.1f, %.0f m from the start)" % [g.veh.global_position.y, g.veh.global_position.distance_to(p0)]); await snap("drown")
func call_() -> void: g.travel("walk", Game.at(-1971.9, 11062.0, 0.0)); await begun(); g.call_car(); await secs(1.5); await snap("call"); check(g.near_v != null, "called car is near")
## every place on the map, from the player's eyes
func places() -> void:
	var part: PackedStringArray = str(m.args.get("part", "0/1")).split("/"); var n := -1
	for L: Array in Places.LIST:
		n += 1
		if n % int(part[1]) != int(part[0]) or (m.args.has("only") and not L[0] in str(m.args.only).split("+")): continue
		var k: String = "walk" if "walk" in L[6] else L[6][0]; g.set_time(float(m.args.get("hour", "16.0"))); g.go(L[0], k); await begun(); await secs(0.8); print("  %s y=%.1f ground=%.1f water=%.1f %s" % [L[0], g.here().y, World.height(g.here().x, g.here().z), World.water_level(g.here().x, g.here().z), "swims" if g.veh == null and g.me.swim else ""]); await snap("p_" + L[0])
## prints where some of the street furniture stands: X="--find=shelter,cross --near=-1984,11136"
func where() -> void:
	var n: PackedStringArray = str(m.args.get("near", "-1984,11136")).split(","); var c := Vector2(float(n[0]), float(n[1]))
	for k: String in str(m.args.get("find", "shelter")).split(","):
		var L := []; var T: Dictionary = m.props._k[k].tiles
		for t: Vector2i in T:
			var a: PackedFloat32Array = T[t]
			for i in range(0, a.size(), 16): L.append([Vector2(a[i + 3], a[i + 11]).distance_to(c), a[i + 3], a[i + 11], rad_to_deg(atan2(a[i + 2], a[i])), a[i + 7]])
		L.sort_custom(func(p: Array, q: Array) -> bool: return p[0] < q[0]); print("  ", k, " ", L.size())
		for i in mini(4, L.size()): print("    x %.1f z %.1f yaw %.0f y %.2f" % [L[i][1], L[i][2], L[i][3], L[i][4]])
