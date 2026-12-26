extends Node3D
## Builds the world and keeps it running around the camera. With --shots or --test it is only a test bench.
var sky := SkySystem.new(); var terrain := Terrain.new(); var cliffs := Cliffs.new(); var ocean := Ocean.new(); var flora := Flora.new(); var ground := Ground.new(); var grass := Grass.new(); var scatter := Scatter.new(); var city := City.new(); var roads := Roads.new(); var sites := Sites.new(); var crowd := Crowd.new(); var traffic := Traffic.new(); var props := Props.new()
var cam := Camera3D.new(); var args := {}; var q := 2; var vehicles: Array[Vehicle] = []; var game: Game; var ui: UI; var _fx: Fx
var _dolls: Array[Walker] = []; var _next := 0.0
var _scale := 1.0; var _dyn := 1.0; var _gpu := 0.0; var _cpu := 0.0; var _hold := 4.0; var _best := 1.0

func _ready() -> void:
	Vehicle.game = self; Walker.game = self
	for a in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=", true, 1); args[p[0]] = p[1] if p.size() > 1 else "1"
	if args.has("test"): var t: Node3D = load("res://tests/phys.gd").new(); add_child(t); t.setup(args.test); return
	cam.far = 120000.0; cam.near = 0.25; cam.fov = 60.0; add_child(cam); cam.make_current()
	if args.has("shots"): q = int(args.get("q", "2")); await World.load_all(q == 0); build()
	if args.has("traffic"): var t: Node = load("res://tests/traffic.gd").new(); add_child(t); t.run(self, float(args.traffic)); get_tree().quit(); return
	if args.has("shots"): await _shots(); return
	game = Game.new(); add_child(game); game.load_cfg(); q = int(args.q) if str(args.get("q", "")) != "" else (int(game.cfg.quality) if game.cfg.quality >= 0 else auto_quality()); Engine.max_fps = game.cfg.fps; ui = UI.new(); add_child(ui); ui.setup(game); World.progress.connect(_progress); await get_tree().process_frame
	await World.load_all(q == 0); await _step(0.90); build(); await _step(0.96); game.ui = ui; game.setup(self); RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true); apply_scale(); await game.scene(); World.progress.disconnect(_progress); ui.progress(1.0); game.mode = "menu"; await ui.fade(true); ui.show_mode("menu"); ui.fade(false)
	if args.has("play"): var t: Node = load("res://tests/play.gd").new(); add_child(t); t.setup(self, args.play)
func _progress(f: float, _what: String) -> void: ui.progress(f * 0.98)
func _step(f: float) -> void: ui.progress(f); await get_tree().process_frame; await get_tree().process_frame

func build() -> void:
	Wet.reset(); Surf.quality = q; Tex.skip = 1 if q < 2 else 0; sky.setup(q); add_child(sky); terrain.setup(q); add_child(terrain); cliffs.setup(q, terrain.mat); add_child(cliffs); ocean.setup(q); add_child(ocean); flora.setup(q); add_child(flora); add_child(ground); grass.setup(q); add_child(grass); scatter.setup(q, flora); add_child(scatter); Surf.shadow_end = sky.sun.directional_shadow_max_distance; Surf.relief = [0.0, 0.0, 26.0, 60.0][q]; Surf.load_all(q == 0); add_child(city); city.setup(q, flora); add_child(roads); roads.setup(q); add_child(sites); sites.setup(q); add_child(crowd); crowd.setup(q, city); add_child(traffic); traffic.setup(q, city, roads, crowd); add_child(props); props.setup(q, city, crowd, traffic); props.populate([10, 20, 34, 50][q])

## everything around a point, at once
func settle(p: Vector3) -> void:
	cam.global_position = p; sky.flush(p); terrain.update(p); cliffs.update(p, true); flora.update(p, true); ground.update(p, true); grass.update(p); scatter.update(p, true); city.update(p, -cam.global_basis.z); roads.update(p, true); sites.update(p, true)
	for i in 90:
		if ground.ready_at(p): break
		await get_tree().physics_frame; ground.update(p, true)

## once per frame, after the camera has moved
func tick(dt: float) -> void:
	var p := cam.global_position; var fwd := -cam.global_basis.z; var f := game.here(); if game.mode in ["menu", "photo"]: f = p
	elif game.veh != null: f += game.veh.linear_velocity * 0.35
	sky.update(p, dt); terrain.update(p); ocean.state = lerpf(1.0, 1.75, smoothstep(0.25, 0.85, sky.storm)); ocean.update(p, dt); var vw := Flora.cone(cam); flora.update(p, false, vw); cliffs.update(p, false, vw); ground.update(f); grass.update(p); scatter.update(p, false, vw); city.update(p, fwd); roads.update(p); sites.update(p); var th := []
	for v in vehicles: if v.global_position.distance_squared_to(p) < 22500.0 and not v is Ship: th.append([v.global_position, v.linear_velocity, 2.4 if v is Car else 6.0, 1.05 if v is Car else 1.6, -v.global_basis.z])
	var me := game.me.global_position if game.veh == null and game.me.visible else Vector3(1e9, 0, 0); crowd.night = sky.dark; traffic.night = sky.dark; traffic.wet = sky.wetness
	if game.mode != "photo" or dt > 0.0: traffic.update(p, fwd, dt, f, me, vehicles)
	props.update(p, fwd, sky.dark); Wet.update(sky, p, fwd); th.append_array(traffic.threats(p)); crowd.update(p, fwd, dt, th, me); if dt > 0.0: _dynamic(dt)

# ---- quality -----------------------------------------------------------------------------------------------------
## a first guess from the name of the graphics chip and the memory; the settings can always override it
static func auto_quality() -> int:
	var n := RenderingServer.get_video_adapter_name().to_lower(); var r := RegEx.create_from_string("\\d+"); var m := r.search(n.get_slice("adreno", 1) if n.contains("adreno") else n); var x := int(m.get_string()) if m else 0; var k := 2; var ram: float = OS.get_memory_info().get("physical", 8e9) / 1e9
	if n.contains("adreno"): k = 3 if x >= 830 else (2 if x >= 730 and x < 800 or x >= 820 else (1 if x >= 640 else 0))
	elif n.contains("immortalis"): k = 3 if x >= 900 else 2
	elif n.contains("mali"): k = 2 if x in [710, 715, 720, 725, 78] else (1 if x in [76, 77, 610, 615, 620, 625, 68] else 0)
	elif n.contains("xclipse"): k = 2 if x >= 940 else 1
	elif n.contains("powervr"): k = 0 if x < 8000 else 1
	elif n.contains("llvmpipe") or n.contains("swiftshader"): k = 0
	if ram > 0.0 and ram < 3.4: k = 0
	elif ram < 5.4: k = mini(k, 1)
	return k
func apply_scale() -> void:
	var vp := get_viewport(); var h := float(maxi(mini(DisplayServer.window_get_size().x, DisplayServer.window_get_size().y), 200)); _scale = clampf([540.0, 720.0, 900.0, 1080.0][q] / h, 0.3, 1.0) * game.cfg.res; if not game.cfg.dyn: _dyn = 1.0
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR; vp.msaa_3d = Viewport.MSAA_2X if q > 0 else Viewport.MSAA_DISABLED; vp.scaling_3d_scale = clampf(snappedf(_scale * _dyn, 0.01), 0.25, 1.0)
## resolution follows the load; steps are coarse and rare because each one costs a hitch
func _dynamic(dt: float) -> void:
	var rid := get_viewport().get_viewport_rid(); var gpu := RenderingServer.viewport_get_measured_render_time_gpu(rid); _gpu = lerpf(_gpu, gpu, 0.05); _cpu = lerpf(_cpu, dt * 1000.0, 0.05); _hold -= dt
	if not game.cfg.dyn or _hold > 0.0: return
	var goal: float = 1000.0 / minf(game.cfg.fps, 60.0) if game.cfg.fps > 0 else 16.7; var busy := _gpu if _gpu > 0.2 else _cpu; var d := _dyn
	if _cpu > goal * 1.18 and (_gpu < 0.2 or _gpu > goal * 0.8): d -= 0.1
	elif _dyn < 1.0 and busy < goal * (0.62 if _gpu > 0.2 else 1.04) and _hold < -5.0: d += 0.1
	else: return
	d = clampf(d, 0.6, 1.0); if not is_equal_approx(d, _dyn): _dyn = d; apply_scale()
	_hold = 2.5
func restart() -> void: get_tree().paused = false; game.save_cfg(); get_tree().reload_current_scene()

func make(kind: String, arg := 0) -> Vehicle:
	var v: Vehicle
	match kind:
		"car": v = Car.new(arg)
		"ship": v = Ship.new(arg)
		_: v = Aircraft.new(kind, arg)
	add_child(v); vehicles.append(v); return v
## heading: 0 north, 90 east
func spawn(kind: String, x: float, z: float, heading := 0.0, arg := 0, y := INF) -> Vehicle:
	var v := make(kind, arg); v.place(Transform3D(Basis(Vector3.UP, -deg_to_rad(heading)), Vector3(x, y if y < INF else ground_y(x, z), z))); return v

func crashed(v: Vehicle) -> void: if game != null: game.crashed(v)
func structure_below(p: Vector3) -> bool: return not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 30.0, 2)).is_empty()

func ground_y(x: float, z: float) -> float:
	var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 600.0 + World.height(x, z), z), Vector3(x, -50.0, z), 1 | 2)); return maxf(World.height(x, z), h.position.y if not h.is_empty() else -50.0)

## --shots=file.json : [{"out":..,"pos":[x,y,z] (y above ground if "agl"),"look":[yaw,pitch],"t":hour,"fov":..}]
func _shots() -> void:
	var L: Array = JSON.parse_string(FileAccess.get_file_as_string(args.shots))
	for s: Dictionary in L:
		var p := Vector3(s.pos[0], s.pos[1], s.pos[2])
		if s.get("agl", false): p.y += maxf(World.height(p.x, p.z), 0.0)
		cam.fov = s.get("fov", 60.0); cam.global_position = p; cam.rotation = Vector3(deg_to_rad(s.look[1]), deg_to_rad(-s.look[0]), 0); sky.time = s.get("t", 11.0); sky.coverage = s.get("cov", 0.42); sky.mist = s.get("mist", 0.0); sky.wetness = s.get("wet", 0.0); sky.storm = 0.0; if s.has("w"): var W: Array = Game.WEATHER[s.w]; sky.coverage = W[0]; sky.cirrus = W[1]; sky.mist = W[2]; sky.wetness = W[3]; sky.storm = W[4]
		sky.update(p, 0.0); sky.shade = s.get("shade", sky.gloom(p, -cam.global_basis.z, city.openness(p)))
		sky.flush(p); terrain.update(p); cliffs.update(p, true, Flora.cone(cam)); ocean.state = lerpf(1.0, 1.75, smoothstep(0.25, 0.85, sky.storm)); ocean.update(p, s.get("sec", 3.0)); var t0 := Time.get_ticks_msec(); flora.update(p, true, Flora.cone(cam)); var t1 := Time.get_ticks_msec(); ground.update(p, true); grass.update(p); scatter.update(p, true, Flora.cone(cam)); city.update(p, -cam.global_basis.z); roads.update(p, true); sites.update(p, true); print("flora %d ms ground %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])
		for k: String in ["cliffs", "terrain", "grass", "scatter", "flora", "ground"]: (get(k) as Node3D).visible = not k in s.get("hide", [])
		sky.sun.shadow_enabled = not s.has("noshadow")
		if s.get("w", "") == "w_storm":
			if _fx == null: _fx = Fx.new(); add_child(_fx); _fx.setup(q)
			_fx.rain.visible = true; _fx.freeze(sky.flurry > 0.5); for k: Array in [["eye", p], ["moved", Vector3(3, 5, 7)], ["fall", Fx.DRIFT if sky.flurry > 0.5 else Fx.FALL], ["speed", Vector3.ZERO], ["amount", 0.85]]: _fx.rm.set_shader_parameter(k[0], k[1])
		elif _fx != null: _fx.rain.visible = false
		if s.has("lod"): flora.bands(s.lod[0], s.lod[1])
		for k: String in s.get("glob", {}): RenderingServer.global_shader_parameter_set(k, s.glob[k])
		if cam.get_parent() != self: cam.reparent(self)
		for v: Vehicle in vehicles: v.queue_free()
		vehicles.clear(); if s.has("veh"): await get_tree().physics_frame
		for k: Array in s.get("veh", []): spawn(k[0], k[1], k[2], k[3], int(k[4]) if k.size() > 4 else 0, k[5] if k.size() > 5 else INF)
		if s.has("in"): cam.reparent(vehicles[int(s["in"])]); cam.position = vehicles[int(s["in"])].seat; cam.rotation = Vector3(deg_to_rad(s.look[1]), deg_to_rad(-s.look[0]), 0); cam.near = 0.08
		for w in _dolls: w.queue_free()
		_dolls.clear()
		for i in vehicles.size():
			if s.get("in", -1) != i and s.get("drv", -1) != i: continue
			var v := vehicles[i]; var w := Walker.new(s.get("sex", "m")); v.vis.add_child(w); w.set_physics_process(false); w.set_process(false); _dolls.append(w); v.driven = true; v.freeze = false; v.gravity_scale = 0.0; if s.has("wipe"): v.set("wipe", s.wipe)
			if _fx != null: _fx.shelter(v if s.has("in") else null)
			v._process(0.05); v.set_physics_process(false); w.sit(v.stance()); w.inside_view(s.has("in")); v.view(s.has("in")); w.look = Vector2(deg_to_rad(s.get("gaze", 0.0)), 0)
			for q in 3: w._process(0.3)
		for k: Dictionary in s.get("dolls", []):
			var w := Walker.new(k.get("sex", "m")); add_child(w); w.set_physics_process(false); w.set_process(false); w.place(Vector3(k.x, k.get("y", ground_y(k.x, k.z)), k.z), deg_to_rad(k.get("h", 0.0))); w.v = k.get("v", 0.0); w.swim = k.get("swim", false); w.air = k.get("air", 0.0); w.grounded = w.air == 0.0; w.look = Vector2(w.heading + k.get("gaze", 0.0), 0); w.phase = k.get("ph", 0.1); _dolls.append(w); await get_tree().physics_frame
			for i in int(k.get("n", 30)): w._process(1.0 / 30.0)
		crowd.people = crowd.people.filter(func(p: Crowd.Person) -> bool: return not p.fixed or p.clip == 10)
		for k: Array in s.get("ppl", []): crowd.add_fixed(k[0], Vector3(k[1], crowd.ground(k[1], k[2]) if City.inside(k[1], k[2]) else ground_y(k[1], k[2]), k[2]), deg_to_rad(k[3]), k[4])
		for i in int(s.get("crowd", 0)): crowd.update(p, -cam.global_basis.z, 1.0 / 20.0, [])
		crowd.update(p, -cam.global_basis.z, 0.0, []); traffic.night = sky.dark; traffic.wet = sky.wetness; traffic._first = true; traffic._pat = Vector3(1e9, 0, 0); for a in traffic.cars: traffic._leave(a)
		traffic.on = s.get("traf", 0) > 0; Wet.update(sky, p, -cam.global_basis.z)
		for i in int(float(s.get("traf", 0)) * 15.0): crowd.clock += 1.0 / 15.0; traffic.update(p, -cam.global_basis.z, 1.0 / 15.0, p, Vector3(1e9, 0, 0), vehicles)
		if s.get("traf", 0) > 0: print("traffic: ", traffic.report())
		props._cam = Vector3(1e9, 0, 0); props.update(p, -cam.global_basis.z, sky.dark); Wet.update(sky, p, -cam.global_basis.z); if s.has("props"): print("props: ", props.report())
		if s.has("gain"): sky.gain = s.gain
		if s.has("ev"): print("exposure %.2f shade %.2f sunlit %.2f tone %.2f" % [sky.exposure, sky.shade, sky.sunlit(p), World.keep.y.get_pixel(clampi(int((p.x + 16384.0) / 64.0), 0, 511), clampi(int((p.z + 16384.0) / 64.0), 0, 511)).r])
		if s.has("irr"):
			for k in 10: sky.update(p, 0.0); await get_tree().process_frame
			var im := RenderingServer.environment_bake_panorama(sky.env.get_rid(), true, Vector2i(64, 32)); var U := im.get_pixel(32, 0); var Hz := im.get_pixel(32, 16); var E := sky.sun.light_color.srgb_to_linear() * sky.sun.light_energy; print("irr t=%.1f alt %.0f  sky up %.4f %.4f %.4f  side %.4f  sun direct normal %.4f %.4f %.4f  horizontal %.4f  ratio sun:sky %.1f" % [sky.time, rad_to_deg(asin(sky.dir.y)), U.r, U.g, U.b, Hz.g, E.r, E.g, E.b, E.g * maxf(sky.light_dir.y, 0.0), E.g * maxf(sky.light_dir.y, 0.0) / U.g])
		for k: String in s.get("post", {}): sky.post.set(k, s.post[k])
		sky.post.every = 1
		for i in int(s.get("frames", 6)): await get_tree().process_frame; sky.update(p, 0.0)
		if s.has("meter") and sky.post.count > 0:
			var a := Array(sky.post.lum); var g := 0.0; a.sort()
			for v: float in a: g += log(maxf(v * sky.exposure, 1e-4)) / a.size()
			print("METER n %d exposure %.2f ev %.2f shade %.2f log mean %.3f p10 %.3f p50 %.3f p90 %.3f p99 %.3f" % [sky.post.count, sky.exposure, sky._ev, sky.shade, exp(g), a[57] * sky.exposure, a[288] * sky.exposure, a[518] * sky.exposure, a[570] * sky.exposure])
		await RenderingServer.frame_post_draw
		_save(s.out); print("SHOT ", s.out, " y=%.1f" % p.y, " tris=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		if s.has("count"): await _count()
	get_tree().quit()

## which part of the scene costs how many triangles and draw calls
func _count() -> void:
	var f := func() -> Vector2i:
		for i in 3: await get_tree().process_frame
		return Vector2i(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var all: Vector2i = await f.call(); print("COUNT all ", all)
	for n: Node in get_children() + flora.get_children().slice(0, 1):
		if not (n is Node3D) or not (n as Node3D).visible: continue
		(n as Node3D).visible = false; var v: Vector2i = await f.call(); (n as Node3D).visible = true
		if v != all: print("COUNT ", n.name, " ", n.get_script().resource_path.get_file() if n.get_script() else n.get_class(), " ", all - v)
	for l in 2:
		var was := []
		for r: Array in flora._near: was.append(r[l].visible); r[l].visible = false
		var v: Vector2i = await f.call(); print("COUNT trees lod", l, " ", all - v)
		for k in was.size(): flora._near[k][l].visible = was[k]
	sky.sun.shadow_enabled = false; var w: Vector2i = await f.call(); print("COUNT shadows ", all - w); sky.sun.shadow_enabled = true

## The frame buffer is linear HDR; tools/shot.py turns the raw file into a PNG.
func _save(path: String) -> void:
	var im := get_viewport().get_texture().get_image(); im.convert(Image.FORMAT_RGBAH)
	var f := FileAccess.open(path + ".raw", FileAccess.WRITE); f.store_32(im.get_width()); f.store_32(im.get_height()); f.store_buffer(im.get_data())
