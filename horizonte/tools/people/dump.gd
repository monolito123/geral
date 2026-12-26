extends SceneTree
## godot --headless --path . --script res://tools/people/dump.gd -- outdir avatar.fbx … clip.max.fbx …
## Writes what tools/people/build.py needs from the Rocketbox files: skinned mesh arrays, skeleton and sampled movement, as raw float32 with a json index.
func _init() -> void:
	var args := OS.get_cmdline_user_args(); var out := args[0]
	for p in args.slice(1):
		var d := FBXDocument.new(); var st := FBXState.new(); st.handle_binary_image_mode = 0; var e := d.append_from_file(p, st); var r := d.generate_scene(st, 30.0)
		if e != OK or r == null: print("FAILED ", p); continue
		if ".max." in p: clip(r, out + "/" + p.get_file().get_basename().get_basename())
		else: avatar(r, out + "/" + p.get_file().get_basename())
		r.free()
	quit()
func find(n: Node, c: String) -> Node:
	if n.is_class(c): return n
	for k in n.get_children(): var f := find(k, c); if f: return f
	return null
func mat(t: Transform3D) -> Array: return [t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x, t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y, t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z]
func bones(sk: Skeleton3D) -> Array:
	var o := []
	for i in sk.get_bone_count(): o.append({n = sk.get_bone_name(i), p = sk.get_bone_parent(i), rest = mat(sk.get_bone_rest(i))})
	return o
func avatar(r: Node, out: String) -> void:
	var sk: Skeleton3D = find(r, "Skeleton3D"); var mi: MeshInstance3D = find(r, "MeshInstance3D"); var h := {bones = bones(sk), binds = [], surfaces = [], at = mat(mi.transform)}; var b := PackedByteArray()
	for i in mi.skin.get_bind_count(): var bi := mi.skin.get_bind_bone(i); h.binds.append({b = bi if bi >= 0 else sk.find_bone(mi.skin.get_bind_name(i)), m = mat(mi.skin.get_bind_pose(i))})
	for i in mi.mesh.get_surface_count():
		var a := mi.mesh.surface_get_arrays(i); var nv: int = a[0].size(); h.surfaces.append({name = mi.mesh.surface_get_material(i).resource_name, nv = nv, ni = a[12].size(), w = a[11].size() / nv, bi = a[10] is PackedInt32Array})
		b.append_array((a[0] as PackedVector3Array).to_byte_array()); b.append_array((a[1] as PackedVector3Array).to_byte_array()); b.append_array((a[4] as PackedVector2Array).to_byte_array()); b.append_array(PackedInt32Array(a[10]).to_byte_array()); b.append_array(PackedFloat32Array(a[11]).to_byte_array()); b.append_array((a[12] as PackedInt32Array).to_byte_array())
	save(out, h, b); print("avatar ", out.get_file(), " ", h.surfaces)
func clip(r: Node, out: String) -> void:
	var sk: Skeleton3D = find(r, "Skeleton3D"); var ap: AnimationPlayer = find(r, "AnimationPlayer"); var an: Animation = ap.get_animation(ap.get_animation_list()[0]); var n := int(round(an.length * 30.0)) + 1; var f := PackedFloat32Array(); var rt := {}; var pt := {}
	for t in an.get_track_count():
		var bn := String(an.track_get_path(t)).get_slice(":", 1)
		if an.track_get_type(t) == Animation.TYPE_ROTATION_3D: rt[bn] = t
		elif an.track_get_type(t) == Animation.TYPE_POSITION_3D: pt[bn] = t
	for k in n:
		var tm := minf(k / 30.0, an.length)
		for i in sk.get_bone_count():
			var bn := sk.get_bone_name(i); var q := an.rotation_track_interpolate(rt[bn], tm) if rt.has(bn) else sk.get_bone_rest(i).basis.get_rotation_quaternion(); var p := an.position_track_interpolate(pt[bn], tm) if pt.has(bn) else sk.get_bone_rest(i).origin
			f.append_array([q.x, q.y, q.z, q.w, p.x, p.y, p.z])
	save(out, {bones = bones(sk), frames = n, len = an.length}, f.to_byte_array()); print("clip ", out.get_file(), " ", n, " frames")
func save(out: String, h: Dictionary, b: PackedByteArray) -> void:
	var f := FileAccess.open(out + ".json", FileAccess.WRITE); f.store_string(JSON.stringify(h)); f.close(); f = FileAccess.open(out + ".bin", FileAccess.WRITE); f.store_buffer(b); f.close()
