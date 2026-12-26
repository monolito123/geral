extends SceneTree
## godot --headless --path . --script res://tools/godot/meshes.gd -- in1.hm=res://out1.mz in2.hm=...
## Converts baked geometry into packed meshes, with automatic levels of detail when the file asks for them.
## all surfaces as one block of zstd behind their size (see Tex.mesh); much smaller than a .res file, which is compressed in pieces of 4 KB
static func pack(m: ArrayMesh, to: String) -> int:
	var a: Array = m.get("_surfaces")
	for s: Dictionary in a: s.erase("material")
	var raw := var_to_bytes(a); var f := FileAccess.open(to, FileAccess.WRITE); f.store_32(raw.size()); f.store_buffer(raw.compress(FileAccess.COMPRESSION_ZSTD)); f.close(); return OK

func _init() -> void:
	for a: String in OS.get_cmdline_user_args():
		if not "=" in a: continue
		var p := a.split("="); var b := FileAccess.get_file_as_bytes(p[0]); var n := b.decode_u32(0); var h: Dictionary = JSON.parse_string(b.slice(4, 4 + n).get_string_from_utf8()); var o := 4 + n; var im := ImporterMesh.new()
		for s: Dictionary in h.surfaces:
			var A := []; A.resize(Mesh.ARRAY_MAX); var nv := int(s.nv); var ni := int(s.ni)
			A[Mesh.ARRAY_VERTEX] = b.slice(o, o + nv * 12).to_vector3_array(); o += nv * 12; A[Mesh.ARRAY_NORMAL] = b.slice(o, o + nv * 12).to_vector3_array(); o += nv * 12; A[Mesh.ARRAY_TEX_UV] = b.slice(o, o + nv * 8).to_vector2_array(); o += nv * 8
			if s.c: A[Mesh.ARRAY_COLOR] = b.slice(o, o + nv * 16).to_color_array(); o += nv * 16
			if s.u2: A[Mesh.ARRAY_TEX_UV2] = b.slice(o, o + nv * 8).to_vector2_array(); o += nv * 8
			var fl := 0 if h.get("raw", false) else Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
			if s.get("bw", false):      # bones and weights as bytes for the crowd shader
				A[Mesh.ARRAY_CUSTOM0] = b.slice(o, o + nv * 4); o += nv * 4; A[Mesh.ARRAY_CUSTOM1] = b.slice(o, o + nv * 4); o += nv * 4; fl |= (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
			var ix := b.slice(o, o + ni * 4).to_int32_array(); o += ni * 4
			if not h.get("cw", false):
				for i in range(0, ni, 3): var t := ix[i + 1]; ix[i + 1] = ix[i + 2]; ix[i + 2] = t
			A[Mesh.ARRAY_INDEX] = ix
			if h.get("tangents", false) and not s.get("notan", false): var st := SurfaceTool.new(); st.create_from_arrays(A); st.generate_tangents(); A = st.commit_to_arrays()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, A, [], {}, null, s.name, fl)
		if h.get("lods", false): im.generate_lods(float(h.get("lod_angle", 45.0)), 60.0, [])
		var m := im.get_mesh(); var t := 0
		for i in m.get_surface_count(): m.surface_set_name(i, h.surfaces[i].name); t += m.surface_get_array_index_len(i) / 3
		var e := pack(m, p[1]); print("%s %s tris %d surfaces %d lods %d, %d KB" % ["ok" if e == OK else "FAILED", p[1].get_file(), t, m.get_surface_count(), im.get_surface_lod_count(0) if m.get_surface_count() else 0, FileAccess.get_file_as_bytes(p[1]).size() / 1024])
	quit()
