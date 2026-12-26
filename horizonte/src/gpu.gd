class_name Gpu
## Compute jobs on a private device, used while loading. The device stays open between jobs until done() is called.
static var _rd: RenderingDevice
static var _pipes := {}

static func run(path: String, bufs: Array, outs: Array, push: PackedByteArray, groups: Vector3i) -> Array:
	if _rd == null: _rd = RenderingServer.create_local_rendering_device()
	if _rd == null: return []
	if not _pipes.has(path): var sf: RDShaderFile = load(path); var s := _rd.shader_create_from_spirv(sf.get_spirv()); _pipes[path] = [s, _rd.compute_pipeline_create(s)]
	var us: Array[RDUniform] = []; var rids: Array[RID] = []
	for b: PackedByteArray in bufs: rids.append(_rd.storage_buffer_create(b.size(), b))
	for n: int in outs: rids.append(_rd.storage_buffer_create(n))
	for i in rids.size():
		var u := RDUniform.new(); u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER; u.binding = i; u.add_id(rids[i]); us.append(u)
	var set_ := _rd.uniform_set_create(us, _pipes[path][0], 0); var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipes[path][1]); _rd.compute_list_bind_uniform_set(cl, set_, 0)
	_rd.compute_list_set_push_constant(cl, push, push.size()); _rd.compute_list_dispatch(cl, groups.x, groups.y, groups.z); _rd.compute_list_end()
	_rd.submit(); _rd.sync()
	var res := []
	for i in outs.size(): res.append(_rd.buffer_get_data(rids[bufs.size() + i]))
	_rd.free_rid(set_); for r in rids: _rd.free_rid(r)
	return res

static func done() -> void:
	if _rd == null: return
	for k: String in _pipes: _rd.free_rid(_pipes[k][1]); _rd.free_rid(_pipes[k][0])
	_pipes.clear(); _rd.free(); _rd = null

static func bytes(a: Array) -> PackedByteArray:
	var b := PackedByteArray(); b.resize(a.size() * 4)
	for i in a.size():
		if a[i] is int: b.encode_s32(i * 4, a[i])
		else: b.encode_float(i * 4, a[i])
	return b

## a square RGBA8 picture with mipmaps as ETC2: colour + alpha, or only its first two channels
static func etc2(img: Image, two := false) -> Image:
	var n := img.get_width(); var c := 0; var s := n; if not img.has_mipmaps(): img.generate_mipmaps()
	while true:
		c += ((s + 3) / 4) * ((s + 3) / 4)
		if s == 1: break
		s = s / 2
	var r := run("res://shaders/etc2.glsl", [img.get_data()], [c * 16], bytes([n, int(two), c, 0]), Vector3i((c + 63) / 64, 1, 1))
	if r.is_empty(): return img
	return Image.create_from_data(n, n, true, Image.FORMAT_ETC2_RG11 if two else Image.FORMAT_ETC2_RGBA8, r[0])
