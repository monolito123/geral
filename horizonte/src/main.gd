extends Node3D
var sky := SkySystem.new()
var terrain := Terrain.new()
var ocean := Ocean.new()
var cam := Camera3D.new()
var args := {}
var q := 2

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var p := a.trim_prefix("--").split("=", true, 1); args[p[0]] = p[1] if p.size() > 1 else "1"
	q = int(args.get("q", "2")); await World.load_all(q == 0)
	sky.setup(q); add_child(sky); terrain.setup(q); add_child(terrain); ocean.setup(q); add_child(ocean)
	cam.far = 120000.0; cam.near = 0.25; cam.fov = 60.0; add_child(cam); cam.make_current()
	if args.has("shots"): await _shots()

## --shots=file.json : [{"out":..,"pos":[x,y,z] (y above ground if "agl"),"look":[yaw,pitch],"t":hour,"fov":..}]
func _shots() -> void:
	var L: Array = JSON.parse_string(FileAccess.get_file_as_string(args.shots))
	for s: Dictionary in L:
		var p := Vector3(s.pos[0], s.pos[1], s.pos[2])
		if s.get("agl", false): p.y += maxf(World.height(p.x, p.z), 0.0)
		cam.fov = s.get("fov", 60.0); cam.global_position = p; cam.rotation = Vector3(deg_to_rad(s.look[1]), deg_to_rad(-s.look[0]), 0); sky.time = s.get("t", 11.0); sky.coverage = s.get("cov", 0.42); sky.mist = s.get("mist", 0.0)
		sky.flush(p); terrain.update(p); ocean.update(p, s.get("sec", 3.0))
		for i in int(s.get("frames", 6)): await get_tree().process_frame; sky.update(p, 0.0)
		await RenderingServer.frame_post_draw
		_save(s.out); print("SHOT ", s.out, " y=%.1f" % p.y, " tris=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), " draws=", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	get_tree().quit()

## The frame buffer is linear HDR; tools/shot.py turns the raw file into a PNG.
func _save(path: String) -> void:
	var im := get_viewport().get_texture().get_image(); im.convert(Image.FORMAT_RGBAH)
	var f := FileAccess.open(path + ".raw", FileAccess.WRITE); f.store_32(im.get_width()); f.store_32(im.get_height()); f.store_buffer(im.get_data())
