class_name Places
extends Object
## Named places on the map, where vehicles wait, and the ways to begin.
## id, text, icon, x, z, heading, what can be had there
const LIST := [
	["downtown", "p_downtown", "location_city", -1971.9, 11062.0, 0.0, ["walk", "car"]], ["old", "p_old", "location_city", -2826.0, 12087.0, 88.0, ["walk", "car"]], ["park", "p_park", "park", -2288.0, 10606.0, 95.0, ["walk"]],
	["pier", "p_pier", "anchor", -2640.0, 12600.0, 180.0, ["walk", "ship"]], ["lighthouse", "p_light", "highlight", -2640.0, 12872.0, 98.0, ["walk"]], ["airport", "p_airport", "flight", 696.0, 10616.0, 250.0, ["walk", "car", "bush", "jet"]], ["bridge", "p_bridge", "directions_car", -5394.0, 7458.0, 270.0, ["walk", "car"]],
	["ftown", "p_ftown", "home", -11257.0, 9937.8, 70.0, ["walk", "car"]], ["ffield", "p_ffield", "flight", -10304.0, 9336.0, 84.0, ["walk", "car", "bush"]], ["flake", "p_flake", "water_drop", -9012.0, 8868.0, 62.0, ["walk"]],
	["dtown", "p_dtown", "home", 6016.0, 3376.0, 90.0, ["walk", "car"]], ["dfield", "p_dfield", "flight", 6656.0, 4096.0, 62.0, ["walk", "car", "bush"]], ["dunes", "p_dunes", "wb_sunny", 7600.0, 9300.0, 60.0, ["walk", "car"]], ["mesa", "p_mesa", "terrain", 8184.0, 6424.0, 118.0, ["walk", "car"]], ["crater", "p_crater", "terrain", 7430.0, 5760.0, 0.0, ["walk"]],
	["gvil", "p_gvil", "home", 636.0, -2404.0, 130.0, ["walk", "car", "ship"]], ["gfield", "p_gfield", "flight", 1392.0, -3504.0, 22.0, ["walk", "car", "bush"]], ["peak", "p_peak", "ac_unit", -9600.0, -4010.0, 150.0, ["walk"]], ["glacier", "p_glacier", "ac_unit", -8416.0, -1984.0, 320.0, ["walk"]], ["ilake", "p_ilake", "ac_unit", -1360.0, -9088.0, 147.0, ["walk"]], ["pass", "p_pass", "ac_unit", 5216.0, -6064.0, 200.0, ["walk", "car"]], ["nvil", "p_nvil", "home", -13015.0, -11263.2, 66.0, ["walk", "car"]],
	["fjord", "p_fjord", "sailing", -3550.0, 900.0, 5.0, ["ship"]], ["island", "p_island", "sailing", -12280.0, 13992.0, 285.0, ["walk", "ship"]],
]
static func find(id: String) -> Array:
	for p: Array in LIST:
		if p[0] == id: return p
	return []
## point and direction on an airfield: a along the runway, c across, turn against the runway's heading
static func field(n: String, a: float, c: float, turn: float) -> Transform3D:
	for f: Dictionary in World.info.airports:
		if f.name == n: var b := Basis(Vector3.UP, -deg_to_rad(f.deg)); return Transform3D(b * Basis(Vector3.UP, -turn), Vector3(f.x, f.level + 0.02, f.z) + b * Vector3(c, 0, -a))
	return Transform3D.IDENTITY
## the nearest point of a country road, on the right-hand side: transform, distance
static func road(p: Vector3, side := 2.3) -> Array:
	var best := 1e9; var o := Transform3D.IDENTITY
	for r: Dictionary in World.info.roads:
		var L: Array = r.pts
		for i in range(1, L.size()):
			var A := Vector3(L[i - 1][0], L[i - 1][1], L[i - 1][2]); var B := Vector3(L[i][0], L[i][1], L[i][2]); var d := B - A; var t := clampf((p - A).dot(d) / maxf(d.length_squared(), 0.01), 0.0, 1.0); var q := A + d * t; var e := Vector2(q.x - p.x, q.z - p.z).length()
			if e < best and d.length() > 0.5: best = e; var f := d.normalized(); var rt := f.cross(Vector3.UP).normalized(); o = Transform3D(Basis(rt, rt.cross(f).normalized(), -f), q + rt * side)
	return [o, best]
## the kerb next to a point in the city, seen from the traffic's side
static func kerb(crowd: Crowd, p: Vector3) -> Transform3D:
	var i := crowd.block_at(p.x, p.z); var r: Rect2
	if i >= 0: r = crowd._kerb(i)
	else:
		var best := 1e9
		for k in crowd.city.n_cells: var q := crowd._kerb(k); var d := Vector2(maxf(maxf(q.position.x - p.x, p.x - q.end.x), 0.0), maxf(maxf(q.position.y - p.z, p.z - q.end.y), 0.0)).length(); if d < best: best = d; r = q
	var e := [absf(p.x - r.position.x), absf(p.x - r.end.x), absf(p.z - r.position.y), absf(p.z - r.end.y)]; var s := e.find(e.min()); var m := 14.0; var cx := clampf(p.x, r.position.x + minf(m, r.size.x * 0.5), r.end.x - minf(m, r.size.x * 0.5)); var cz := clampf(p.z, r.position.y + minf(m, r.size.y * 0.5), r.end.y - minf(m, r.size.y * 0.5)); var y := City.STREET + 0.02
	match s:
		0: return Transform3D(Basis.IDENTITY, Vector3(r.position.x - 1.25, y, cz))
		1: return Transform3D(Basis(Vector3.UP, PI), Vector3(r.end.x + 1.25, y, cz))
		2: return Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(cx, y, r.position.y - 1.25))
	return Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(cx, y, r.end.y + 1.25))
## vehicles waiting about: kind, variant, transform
static func stations(crowd: Crowd, spawn: Dictionary) -> Array:
	var o := []
	o.append(["car", 0, kerb(crowd, Vector3(-1973.4, 9.4, 11049.0))]); o.append(["car", 5, kerb(crowd, Vector3(-2760.0, 9.4, 12035.0))]); o.append(["car", 1, field("city", 610.0, -170.0, PI * 0.5)]); o.append(["bush", 0, field("city", 470.0, -112.0, PI * 0.5)]); o.append(["jet", 0, spawn.jet]); o.append(["ship", 0, spawn.ship]); o.append(["car", 4, road(Vector3(-2640, 9, 12560))[0] if false else Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-2655.0, 2.62, 12590.0))])
	o.append(["bush", 1, field("desert", -250.0, -50.0, PI * 0.5)]); o.append(["car", 9, field("desert", -160.0, -74.0, PI * 0.5)]); o.append(["bush", 3, field("glacier", -205.0, 14.0, -PI * 0.5)]); o.append(["car", 2, field("glacier", -130.0, 20.0, -PI * 0.5)]); o.append(["bush", 2, field("forest", -430.0, -12.0, -PI * 0.5)]); o.append(["car", 7, field("forest", -360.0, -10.0, -PI * 0.5)])
	for n: Array in [["desert_town", 8], ["glacier_village", 2], ["forest_town", 7], ["north_village", 3]]: o.append(["car", n[1], road(spawn[n[0]].origin)[0]])
	for n: Array in [["dunes", 9], ["mesa", 0], ["pass", 1], ["bridge", 6]]: var p := find(n[0]); var r := road(Vector3(p[3], 0, p[4])); o.append(["car", n[1], r[0] if r[1] < 90.0 else Transform3D(Basis(Vector3.UP, -deg_to_rad(p[5])), Vector3(p[3] + 5.0, INF, p[4] + 2.0))])
	o.append(["ship", 1, Transform3D(Basis(Vector3.UP, -deg_to_rad(265.0)), Vector3(360.0, 0, -2230.0))]); o.append(["ship", 2, Transform3D(Basis(Vector3.UP, 0.4), Vector3(-12850.0, 0, 13900.0))]); return o
