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
var cam := Camera3D.new()
var args := {}
var q := 2

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=", true, 1); args[p[0]] = p[1] if p.size() > 1 else "1"
	q = int(args.get("q", "2")); await World.load_all(q == 0)
	sky.setup(q); add_child(sky); terrain.setup(q); add_child(terrain); ocean.setup(q); add_child(ocean); flora.setup(q); add_child(flora); add_child(ground); grass.setup(q); add_child(grass); scatter.setup(q, flora); add_child(scatter); Surf.shadow_end = sky.sun.directional_shadow_max_distance; Surf.load_all(q == 0); add_child(city); city.setup(q, flora); add_child(roads); roads.setup(q); add_child(sites); sites.setup(q); _debug()
	cam.far = 120000.0; cam.near = 0.25; cam.fov = 60.0; add_child(cam); cam.make_current()
	if args.has("shots"): await _shots()

func _debug() -> void:
	if args.has("only"):
		for c in flora.get_children():
			var ring := c is MeshInstance3D
			if (args["only"] != "ring") == ring: flora.remove_child(c)
			elif args["only"] == "noshadow": c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif args["only"] == "lod1" and c.get_index() % 2 == 0: flora.remove_child(c)

## --shots=file.json : [{"out":..,"pos":[x,y,z] (y above ground if "agl"),"look":[yaw,pitch],"t":hour,"fov":..}]
func _shots() -> void:
	var L: Array = JSON.parse_string(FileAccess.get_file_as_string(args.shots))
	for s: Dictionary in L:
		var p := Vector3(s.pos[0], s.pos[1], s.pos[2])
		if s.get("agl", false): p.y += maxf(World.height(p.x, p.z), 0.0)
		cam.fov = s.get("fov", 60.0); cam.global_position = p; cam.rotation = Vector3(deg_to_rad(s.look[1]), deg_to_rad(-s.look[0]), 0); sky.time = s.get("t", 11.0); sky.coverage = s.get("cov", 0.42); sky.mist = s.get("mist", 0.0); sky.wetness = s.get("wet", 0.0); sky.shade = World.forest(p.x, p.z) * (1.0 - smoothstep(6.0, 22.0, p.y - World.height(p.x, p.z)))
		sky.shade = s.get("shade", clampf(1.0 - city.openness(p), 0.0, 1.0) * 1.15); sky.flush(p); terrain.update(p); ocean.update(p, s.get("sec", 3.0)); var t0 := Time.get_ticks_msec(); flora.update(p, true); var t1 := Time.get_ticks_msec(); ground.update(p, true); grass.update(p); scatter.update(p, true); city.update(p, -cam.global_basis.z); roads.update(p, true); sites.update(p, true); print("flora %d ms ground %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])
		for k: String in s.get("glob", {}): RenderingServer.global_shader_parameter_set(k, s.glob[k])
		for i in int(s.get("frames", 6)): await get_tree().process_frame; sky.update(p, 0.0)
		await RenderingServer.frame_post_draw
		_save(s.out); print("SHOT ", s.out, " y=%.1f" % p.y, " tris=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	get_tree().quit()

## The frame buffer is linear HDR; tools/shot.py turns the raw file into a PNG.
func _save(path: String) -> void:
	var im := get_viewport().get_texture().get_image(); im.convert(Image.FORMAT_RGBAH)
	var f := FileAccess.open(path + ".raw", FileAccess.WRITE); f.store_32(im.get_width()); f.store_32(im.get_height()); f.store_buffer(im.get_data())
