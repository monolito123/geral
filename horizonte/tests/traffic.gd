extends Node
## Lets the traffic run without drawing it and reports how it flows. --shots=x --traffic=seconds
func run(m: Node3D, secs: float) -> void:
	var T: Traffic = m.traffic; var C: Crowd = m.crowd
	for at: Array in [[Vector3(-1973, 11, 11150), Vector3(0, 0, -1)], [Vector3(-1500, 11, 10900), Vector3(1, 0, 0)], [Vector3(-2900, 11, 10500), Vector3(0, 0, 1)], [Vector3(4200, World.height(4200, 7000) + 2.0, 7000), Vector3(0, 0, -1)]]:
		var p: Vector3 = at[0]; if p.x > 0.0: p = (T.roads.pts[1] as PackedVector3Array)[900] + Vector3.UP * 2.0
		T._first = true; T._pat = Vector3(1e9, 0, 0); T._rt = 0.0
		for a in T.cars: T._leave(a)
		var us := 0; var n := 0; var worst := 0; var moved := 0; var hits := 0; var stops := 0
		for i in int(secs * 30.0):
			C.clock += 1.0 / 30.0; var old := []; for a in T.cars: old.append(a.f if a.alive else Vector3.INF)
			var t := Time.get_ticks_usec(); T.update(p, at[1], 1.0 / 30.0, p, Vector3(1e9, 0, 0), []); t = Time.get_ticks_usec() - t; us += t; n += 1; worst = maxi(worst, t)
			for k in T.cars.size(): if T.cars[k].alive and old[k] != Vector3.INF and old[k].distance_to(T.cars[k].f) > 1.6: moved += 1
			if i % 600 == 599: print("%4d s  %s" % [i / 30, T.report()])
		if at[0].x < 0.0:
			var L := []
			for i in 600: p += Vector3(at[1]) * 12.0 / 60.0; var t := Time.get_ticks_usec(); T.update(p, at[1], 1.0 / 60.0, p, Vector3(1e9, 0, 0), []); L.append(Time.get_ticks_usec() - t)
			L.sort(); print("driving through: %.2f ms median, %.2f ms p95, %.2f ms at worst" % [L[300] / 1000.0, L[570] / 1000.0, L[-1] / 1000.0])
		print("update %.2f ms on average, %.2f ms at worst, %d jumps" % [us / 1000.0 / n, worst / 1000.0, moved])
