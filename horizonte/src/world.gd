extends Node
## The map: loads every layer, answers height questions and publishes the shared shader textures.
## Grid texel (u, v) sits at x = (u - 2048) * 8, z = (v - 2048) * 8. North is -Z.

const N := 4096
const CELL := 8.0
const HALF := 16384.0
const LO := -256.0
const Q := 2816.0 / 65535.0
const DETAIL_AMP := 2.2

signal progress(f: float, what: String)

var info := {}
var bounds: PackedByteArray
var ready_ := false
var tex := {}
var ground := {}
var _h: PackedByteArray
var _veg: PackedByteArray
var _ctl: PackedByteArray
var _det := PackedFloat32Array()
var _keep := []
var keep := {}                                 # small copies for questions from the CPU

static func bytes(p: String) -> PackedByteArray: return FileAccess.get_file_as_bytes(p)

static func webp(p: String) -> Image:
	var i := Image.new()
	if i.load_webp_from_buffer(bytes(p)) != OK: push_error("cannot read " + p)
	return i

static func gray(p: String) -> Image:
	var i := webp(p); i.convert(Image.FORMAT_R8); return i

func _tex(img: Image, mips := true) -> ImageTexture:
	if mips: img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _set_global(n: StringName, t: Texture2D) -> void:
	_keep.append(t); tex[n] = t; RenderingServer.global_shader_parameter_set(n, t)

func load_all(small := false) -> void:
	var t0 := Time.get_ticks_msec(); ready_ = false; _keep.clear(); tex.clear(); sea_img = null
	progress.emit(0.02, "relief"); await get_tree().process_frame
	info = JSON.parse_string(FileAccess.get_file_as_string("res://data/world/world.json"))
	bounds = bytes("res://data/world/bounds.bin")
	# image decoding is the slow part: spread it over the cores
	var names := ["height", "macro_y", "macro_c", "control", "veg", "horizon_a", "horizon_b"]; var im := {}
	for n: String in names: im[n] = null
	var ids := []
	for n: String in names: ids.append(WorkerThreadPool.add_task(func() -> void: im[n] = webp("res://data/world/%s.webp" % n)))
	for id: int in ids:
		while not WorkerThreadPool.is_task_completed(id): await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(id)
	progress.emit(0.35, "relief"); await get_tree().process_frame
	var hi: Image = im.height; hi.convert(Image.FORMAT_RG8); _h = hi.get_data(); _set_global(&"w_height", _tex(hi, false))
	_make_detail()
	progress.emit(0.45, "light"); await get_tree().process_frame
	var r := Gpu.run("res://shaders/height_normal.glsl", [_h], [_h.size()], Gpu.bytes([N, Q, CELL, 0.0]), Vector3i(N / 64, N / 8, 1))
	var ni := Image.create_from_data(N, N, false, Image.FORMAT_RG8, r[0]); r = []
	if small: ni.resize(N / 2, N / 2, Image.INTERPOLATE_BILINEAR)
	_set_global(&"w_normal", _tex(ni))
	progress.emit(0.6, "colour"); await get_tree().process_frame
	var my: Image = im.macro_y; my.convert(Image.FORMAT_R8)
	if small: my.resize(N / 2, N / 2, Image.INTERPOLATE_BILINEAR)
	var tone: Image = my.duplicate(); tone.resize(512, 512, Image.INTERPOLATE_BILINEAR)
	var hue: Image = im.macro_c.duplicate(); hue.resize(256, 256, Image.INTERPOLATE_BILINEAR); hue.convert(Image.FORMAT_RGB8)
	_set_global(&"w_macro_y", _tex(my)); _set_global(&"w_macro_c", _tex(im.macro_c))
	var v: Image = im.veg; _veg = v.get_data(); _set_global(&"w_veg", _tex(v))
	var c: Image = im.control; _ctl = c.get_data(); _set_global(&"w_control", _tex(c))
	_set_global(&"horizon_a", _tex(im.horizon_a, false)); var hb: Image = im.horizon_b; hb.convert(Image.FORMAT_R8); _set_global(&"horizon_b", _tex(hb, false))
	var wt := webp("res://data/sky/weather.webp"); keep = {a = im.horizon_a, b = hb, w = wt.duplicate(), y = tone, c = hue}; (keep.w as Image).resize(256, 256, Image.INTERPOLATE_TRILINEAR if wt.has_mipmaps() else Image.INTERPOLATE_LANCZOS); _set_global(&"cloud_shadow", _tex(wt))
	progress.emit(0.75, "ground"); await get_tree().process_frame
	await _load_ground(small)
	Gpu.done(); ready_ = true; progress.emit(0.9, "")
	print("world loaded in %d ms" % (Time.get_ticks_msec() - t0))

func _make_detail() -> void:
	# tileable 2 m relief: height in B, its slope in RG
	var n := 128; var f := FastNoiseLite.new(); f.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH; f.seed = 7; f.frequency = 1.0; f.fractal_type = FastNoiseLite.FRACTAL_FBM; f.fractal_octaves = 5; f.fractal_gain = 0.55
	_det.resize(n * n); var lo := 9.0; var hi := -9.0; var R := 4.2 / TAU
	for y in n:
		for x in n:
			var a := TAU * x / n; var b := TAU * y / n
			var v := f.get_noise_3dv(Vector3(cos(a), sin(a), cos(b)) * R + Vector3(0, 0, 9)) + f.get_noise_3dv(Vector3(sin(b), cos(a), sin(a)) * R + Vector3(31, 0, 0)) + 0.6 * f.get_noise_3dv(Vector3(cos(a), sin(b), cos(b)) * R * 2.0 + Vector3(0, 57, 0))
			_det[y * n + x] = v; lo = minf(lo, v); hi = maxf(hi, v)
	var b := PackedByteArray(); b.resize(n * n * 3)
	for i in n * n: _det[i] = roundf((_det[i] - lo) / (hi - lo) * 255.0) / 255.0 * 2.0 - 1.0
	for y in n:
		for x in n:
			var sx := (_det[y * n + (x + n - 1) % n] - _det[y * n + (x + 1) % n]) / 4.0; var sy := (_det[((y + n - 1) % n) * n + x] - _det[((y + 1) % n) * n + x]) / 4.0; var i := (y * n + x) * 3
			b[i] = clampi(int((sx * 2.4 * 0.5 + 0.5) * 255.0 + 0.5), 0, 255); b[i + 1] = clampi(int((sy * 2.4 * 0.5 + 0.5) * 255.0 + 0.5), 0, 255); b[i + 2] = int((_det[y * n + x] * 0.5 + 0.5) * 255.0 + 0.5)
	_set_global(&"w_detail", _tex(Image.create_from_data(n, n, false, Image.FORMAT_RGB8, b)))

## The ground materials are packed into ETC2 blocks on the GPU at the first start and kept in the user folder.
func _load_ground(small: bool) -> void:
	var L: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/ground/ground.json")); var A: Array[Image] = []; var M: Array[Image] = []; var mean := []
	var n := 512 if small else 1024; var each := 0; var s := n
	while s > 0: each += ((s + 3) / 4) * ((s + 3) / 4) * 16; s = s / 2
	var path := "user://ground_%d.bin" % n; var key := ("3" + FileAccess.get_md5("res://data/ground/ground.json")).to_ascii_buffer(); var raw := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray(); var k := key.size()
	var have := raw.size() == k + each * L.size() * 2 and raw.slice(0, k) == key; var out := key.duplicate()
	for i in L.size():
		if have:
			A.append(Image.create_from_data(n, n, true, Image.FORMAT_ETC2_RGBA8, raw.slice(k + i * 2 * each, k + (i * 2 + 1) * each))); M.append(Image.create_from_data(n, n, true, Image.FORMAT_ETC2_RG11, raw.slice(k + (i * 2 + 1) * each, k + (i * 2 + 2) * each)))
		else:
			var a := webp("res://data/ground/%d_a.webp" % i); a.convert(Image.FORMAT_RGBA8); var h := webp("res://data/ground/%d_h.webp" % i); h.convert(Image.FORMAT_L8)
			if small: a.resize(n, n, Image.INTERPOLATE_LANCZOS); h.resize(n, n, Image.INTERPOLATE_LANCZOS)
			var hd := h.get_data(); var own := FileAccess.file_exists("res://data/ground/%d_x.webp" % i)
			if own:
				for c: String in ["x", "y"]:
					var e := webp("res://data/ground/%d_%s.webp" % [i, c]); e.convert(Image.FORMAT_L8)
					if small: e.resize(n, n, Image.INTERPOLATE_LANCZOS)
					hd.append_array(e.get_data())
			var r := Gpu.run("res://shaders/ground_pack.glsl", [a.get_data(), hd], [n * n * 4, n * n * 4], Gpu.bytes([n, float(L[i].bump), L[i].rough, 1.0 if own else 0.0]), Vector3i(n / 16, n / 16, 1))
			A.append(Gpu.etc2(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, r[0]))); M.append(Gpu.etc2(Image.create_from_data(n, n, false, Image.FORMAT_RGBA8, r[1]), true)); out.append_array(A[i].get_data()); out.append_array(M[i].get_data())
			progress.emit(0.75 + 0.15 * i / L.size(), "ground"); await get_tree().process_frame
		mean.append(Vector4(L[i].mean[0], L[i].mean[1], L[i].mean[2], 1.0 / float(L[i].tile)))
	if not have and out.size() == k + each * L.size() * 2:
		var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
		if f != null:
			var done := f.store_buffer(out); f.close()
			if done: DirAccess.rename_absolute(path + ".tmp", path)
	var ta := Texture2DArray.new(); ta.create_from_images(A); var tn := Texture2DArray.new(); tn.create_from_images(M)
	ground = {alb = ta, nrm = tn, mean = mean}

## linear colour of the land around a place, averaged over some 150 m
func land_colour(x: float, z: float) -> Vector3:
	var u := clampf((x + 16384.0) / 32768.0, 0.0, 0.9999); var v := clampf((z + 16384.0) / 32768.0, 0.0, 0.9999); var t: float = (keep.y as Image).get_pixel(int(u * 512.0), int(v * 512.0)).r; var c: Color = (keep.c as Image).get_pixel(int(u * 256.0), int(v * 256.0)); var co := c.r - 0.502; var cg := c.g - 0.502
	var l := Color(clampf(t + co - cg, 0.0, 1.0), clampf(t + cg, 0.0, 1.0), clampf(t - co - cg, 0.0, 1.0)).srgb_to_linear(); return Vector3(l.r, l.g, l.b)

# ---- helpers for the water ------------------------------------------------
var sea_img: Image
func sea_tex() -> ImageTexture:
	if sea_img == null: sea_img = webp("res://data/world/sea.webp")
	return ImageTexture.create_from_image(sea_img)

func low_height() -> ImageTexture:
	# 32 m version of the relief, half floats, for ray-marched reflections
	var n := 1024; var b := PackedByteArray(); b.resize(n * n * 4); var i := 0
	for y in n:
		var r := y * 4 * N
		for x in n: b.encode_float(i, _h.decode_u16((r + x * 4) << 1) * Q + LO); i += 4
	var im := Image.create_from_data(n, n, false, Image.FORMAT_RF, b); im.convert(Image.FORMAT_RH); return ImageTexture.create_from_image(im)

# ---- queries -------------------------------------------------------------
func _raw(u: int, v: int) -> float: return _h.decode_u16((clampi(v, 0, 4095) * 4096 + clampi(u, 0, 4095)) << 1)

func _map(b: PackedByteArray, x: float, z: float, ch: int) -> float:
	var u := (x / 8.0 + 2048.5) * 0.5 - 0.5; var v := (z / 8.0 + 2048.5) * 0.5 - 0.5
	var iu := clampi(floori(u), 0, 2046); var iv := clampi(floori(v), 0, 2046); var fu := clampf(u - iu, 0, 1); var fv := clampf(v - iv, 0, 1); var i := (iv * 2048 + iu) * 3 + ch
	return lerpf(lerpf(b[i], b[i + 3], fu), lerpf(b[i + 6144], b[i + 6147], fu), fv) / 255.0

func forest(x: float, z: float) -> float: return _map(_veg, x, z, 0)
func meadow(x: float, z: float) -> float: return _map(_veg, x, z, 1)
func snow(x: float, z: float) -> float: return _map(_ctl, x, z, 0)
func bare(x: float, z: float) -> float: return _map(_ctl, x, z, 1)
func desert(x: float, z: float) -> float: return _map(_ctl, x, z, 2)

func _cubic(a: float, b: float, c: float, d: float, t: float) -> float: return b + 0.5 * t * (c - a + t * (2.0 * a - 5.0 * b + 4.0 * c - d + t * (3.0 * (b - c) + d - a)))

## Smooth surface, without the 2 m relief.
func base_height(x: float, z: float) -> float:
	var u := x / 8.0 + 2048.0; var v := z / 8.0 + 2048.0; var iu := floori(u); var iv := floori(v); var fu := u - iu; var fv := v - iv
	if fu < 0.001 and fv < 0.001: return _raw(iu, iv) * Q + LO
	var r := [0.0, 0.0, 0.0, 0.0]
	for k in 4: r[k] = _cubic(_raw(iu - 1, iv + k - 1), _raw(iu, iv + k - 1), _raw(iu + 1, iv + k - 1), _raw(iu + 2, iv + k - 1), fu)
	return _cubic(r[0], r[1], r[2], r[3], fv) * Q + LO

func _node(ix: int, iz: int) -> float:         # height of a vertex of the finest (2 m) grid
	var x := ix * 2.0; var z := iz * 2.0
	return base_height(x, z) + _det[(iz & 127) * 128 + (ix & 127)] * _map(_veg, x, z, 2) * DETAIL_AMP

## Exactly the surface that is drawn next to the camera.
func height(x: float, z: float) -> float:
	var gx := x * 0.5; var gz := z * 0.5; var ix := floori(gx); var iz := floori(gz); var fx := gx - ix; var fz := gz - iz
	var a := _node(ix, iz); var b := _node(ix + 1, iz); var c := _node(ix, iz + 1); var d := _node(ix + 1, iz + 1)
	return a + (b - a) * fx + (c - a) * fz if fx + fz <= 1.0 else d + (c - d) * (1.0 - fx) + (b - d) * (1.0 - fz)

func normal(x: float, z: float, e := 1.5) -> Vector3: return Vector3(height(x - e, z) - height(x + e, z), 2.0 * e, height(x, z - e) - height(x, z + e)).normalized()

func water_level(x: float, z: float, more := 0.0) -> float:
	for l: Dictionary in info.lakes:
		if x > l.x0 - more and x < l.x1 + more and z > l.z0 - more and z < l.z1 + more: return l.level
	return 0.0
