extends Node3D
var sky := SkySystem.new()
var terrain := Terrain.new()
var ocean := Ocean.new()
var flora := Flora.new()
var ground := Ground.new()
var grass := Grass.new()
var scatter := Scatter.new()
var city := City.new()
var roads := Roads.new()
var sites := Sites.new()
var crowd := Crowd.new()
var cam := Camera3D.new()
var args := {}
var q := 2
var vehicles: Array[Vehicle] = []

func _ready() -> void:
	Vehicle.game = self
	for a in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=", true, 1); args[p[0]] = p[1] if p.size() > 1 else "1"
	if args.has("test"): var t: Node3D = load("res://tests/phys.gd").new(); add_child(t); t.setup(args.test); return
	q = int(args.get("q", "2")); await World.load_all(q == 0)
	sky.setup(q); add_child(sky); terrain.setup(q); add_child(terrain); ocean.setup(q); add_child(ocean); flora.setup(q); add_child(flora); add_child(ground); grass.setup(q); add_child(grass); scatter.setup(q, flora); add_child(scatter); Surf.shadow_end = sky.sun.directional_shadow_max_distance; Surf.load_all(q == 0); add_child(city); city.setup(q, flora); add_child(roads); roads.setup(q); add_child(sites); sites.setup(q); add_child(crowd); crowd.setup(q, city)
	cam.far = 120000.0; cam.near = 0.25; cam.fov = 60.0; add_child(cam); cam.make_current()
	if args.has("shots"): await _shots()

## heading: 0 north, 90 east
func spawn(kind: String, x: float, z: float, heading := 0.0, arg := 0, y := INF) -> Vehicle:
	var v: Vehicle
	match kind:
		"car": v = Car.new(arg)
		"ship": v = Ship.new(arg)
		"bush", "jet": v = Aircraft.new(kind, arg)
	add_child(v); vehicles.append(v); v.place(Transform3D(Basis(Vector3.UP, -deg_to_rad(heading)), Vector3(x, y if y < INF else ground_y(x, z), z))); return v

func crashed(_v: Vehicle) -> void: pass
func structure_below(p: Vector3) -> bool: return not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 30.0, 2)).is_empty()

func ground_y(x: float, z: float) -> float:
	var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 600.0 + World.height(x, z), z), Vector3(x, -50.0, z), 1 | 2)); return maxf(World.height(x, z), h.position.y if not h.is_empty() else -50.0)

## --shots=file.json : [{"out":..,"pos":[x,y,z] (y above ground if "agl"),"look":[yaw,pitch],"t":hour,"fov":..}]
func _shots() -> void:
	var L: Array = JSON.parse_string(FileAccess.get_file_as_string(args.shots))
	for s: Dictionary in L:
		var p := Vector3(s.pos[0], s.pos[1], s.pos[2])
		if s.get("agl", false): p.y += maxf(World.height(p.x, p.z), 0.0)
		cam.fov = s.get("fov", 60.0); cam.global_position = p; cam.rotation = Vector3(deg_to_rad(s.look[1]), deg_to_rad(-s.look[0]), 0); sky.time = s.get("t", 11.0); sky.coverage = s.get("cov", 0.42); sky.mist = s.get("mist", 0.0); sky.wetness = s.get("wet", 0.0); sky.shade = World.forest(p.x, p.z) * (1.0 - smoothstep(6.0, 22.0, p.y - World.height(p.x, p.z)))
		sky.shade = s.get("shade", clampf(1.0 - city.openness(p), 0.0, 1.0) * 1.15); sky.flush(p); terrain.update(p); ocean.update(p, s.get("sec", 3.0)); var t0 := Time.get_ticks_msec(); flora.update(p, true); var t1 := Time.get_ticks_msec(); ground.update(p, true); grass.update(p); scatter.update(p, true); city.update(p, -cam.global_basis.z); roads.update(p, true); sites.update(p, true); print("flora %d ms ground %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])
		for k: String in s.get("glob", {}): RenderingServer.global_shader_parameter_set(k, s.glob[k])
		if cam.get_parent() != self: cam.reparent(self)
		for v: Vehicle in vehicles: v.queue_free()
		vehicles.clear(); if s.has("veh"): await get_tree().physics_frame
		for k: Array in s.get("veh", []): spawn(k[0], k[1], k[2], k[3], int(k[4]) if k.size() > 4 else 0, k[5] if k.size() > 5 else INF)
		if s.has("in"): cam.reparent(vehicles[int(s["in"])]); cam.position = vehicles[int(s["in"])].seat; cam.rotation = Vector3(deg_to_rad(s.look[1]), deg_to_rad(-s.look[0]), 0); cam.near = 0.08
		crowd.people = crowd.people.filter(func(p: Crowd.Person) -> bool: return not p.fixed)
		for k: Array in s.get("ppl", []): crowd.add_fixed(k[0], Vector3(k[1], crowd.ground(k[1], k[2]) if City.inside(k[1], k[2]) else ground_y(k[1], k[2]), k[2]), deg_to_rad(k[3]), k[4])
		for i in int(s.get("crowd", 0)): crowd.update(p, -cam.global_basis.z, 1.0 / 20.0, [])
		crowd.update(p, -cam.global_basis.z, 0.0, [])
		for i in int(s.get("frames", 6)): await get_tree().process_frame; sky.update(p, 0.0)
		await RenderingServer.frame_post_draw
		_save(s.out); print("SHOT ", s.out, " y=%.1f" % p.y, " tris=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	get_tree().quit()

## The frame buffer is linear HDR; tools/shot.py turns the raw file into a PNG.
func _save(path: String) -> void:
	var im := get_viewport().get_texture().get_image(); im.convert(Image.FORMAT_RGBAH)
	var f := FileAccess.open(path + ".raw", FileAccess.WRITE); f.store_32(im.get_width()); f.store_32(im.get_height()); f.store_buffer(im.get_data())
