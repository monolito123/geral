class_name Gpu
## Small helper for one-off compute jobs on a private device (used while loading).

static func run(path: String, bufs: Array, outs: Array, push: PackedByteArray, groups: Vector3i) -> Array:
	var rd := RenderingServer.create_local_rendering_device()
	if rd == null: return []
	var sf: RDShaderFile = load(path)
	var sh := rd.shader_create_from_spirv(sf.get_spirv())
	var us: Array[RDUniform] = []; var rids: Array[RID] = []
	for b: PackedByteArray in bufs: rids.append(rd.storage_buffer_create(b.size(), b))
	for n: int in outs: rids.append(rd.storage_buffer_create(n))
	for i in rids.size():
		var u := RDUniform.new(); u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER; u.binding = i; u.add_id(rids[i]); us.append(u)
	var set_ := rd.uniform_set_create(us, sh, 0); var pipe := rd.compute_pipeline_create(sh)
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, pipe); rd.compute_list_bind_uniform_set(cl, set_, 0)
	rd.compute_list_set_push_constant(cl, push, push.size()); rd.compute_list_dispatch(cl, groups.x, groups.y, groups.z); rd.compute_list_end()
	rd.submit(); rd.sync()
	var res := []
	for i in outs.size(): res.append(rd.buffer_get_data(rids[bufs.size() + i]))
	rd.free_rid(pipe); rd.free_rid(set_); for r in rids: rd.free_rid(r)
	rd.free_rid(sh); rd.free()
	return res

static func bytes(a: Array) -> PackedByteArray:
	var b := PackedByteArray(); b.resize(a.size() * 4)
	for i in a.size():
		if a[i] is int: b.encode_s32(i * 4, a[i])
		else: b.encode_float(i * 4, a[i])
	return b
