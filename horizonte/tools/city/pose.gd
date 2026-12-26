extends SceneTree
## Writes people of the game in a pose of one of their clips as plain triangles for tools/city/rooms.py.
## godot --headless --path . --script res://tools/city/pose.gd -- <out> f0:sit:0.3 m1:stand:0.1 …
func _init() -> void:
	var a := OS.get_cmdline_user_args(); var out := a[0]
	for w in a.slice(1):
		var p := w.split(":"); var r := Rig.of("f" if p[0].begins_with("f") or p[0] == "hero_f" else "m"); var l: Array[Quaternion] = []; l.resize(Rig.N); var g: Array[Transform3D] = []; g.resize(Rig.N); var at := r.sample(p[1], float(p[2]), l); r.fk(l, at, g)
		var m: Array[Transform3D] = []
		for i in Rig.N: m.append(g[i] * r.inv[i])
		var me: ArrayMesh = Tex.mesh("res://data/ppl/%s_0" % p[0]); var f := FileAccess.open("%s/%s_%s_%s.pose" % [out, p[0], p[1], p[2]], FileAccess.WRITE); f.store_32(me.get_surface_count())
		for s in me.get_surface_count():
			var A := me.surface_get_arrays(s); var V: PackedVector3Array = A[0]; var n: PackedVector3Array = A[1]; var U: PackedVector2Array = A[4]; var C: PackedColorArray = A[3]; var B: PackedByteArray = A[6]; var W: PackedByteArray = A[7]; var I: PackedInt32Array = A[12]
			for i in V.size():
				var v := Vector3.ZERO; var q := Vector3.ZERO
				for k in 4:
					var x := W[i * 4 + k] / 255.0
					if x > 0.0: var t := m[B[i * 4 + k]]; v += t * V[i] * x; q += t.basis * n[i] * x
				V[i] = v; n[i] = q.normalized()
			f.store_32(V.size()); f.store_32(I.size()); f.store_buffer(V.to_byte_array()); f.store_buffer(n.to_byte_array()); f.store_buffer(U.to_byte_array()); f.store_buffer(C.to_byte_array()); f.store_buffer(I.to_byte_array())
		f.close()
	quit()
