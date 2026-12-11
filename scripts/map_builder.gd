class_name MapBuilder
extends RefCounted

## Builds THE FLOODED OPERA HOUSE out of primitives: stage (west), orchestra
## pit flooded with water, seat-block cover, north/south balconies with ramps,
## box seats, chandelier platforms, and a columned foyer (east) with a
## mezzanine and its own flooded patch. Returns spawns / waypoints / water.

var root: Node3D
var body: StaticBody3D
var mats := {}

func _mat(name: String, color: Color, rough: float = 0.6, metal: float = 0.0, emission: float = 0.0) -> StandardMaterial3D:
	if mats.has(name):
		return mats[name]
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	mats[name] = m
	return m

func box(pos: Vector3, size: Vector3, mat: Material, collide: bool = true, rot_y: float = 0.0, rot_z: float = 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation = Vector3(0, rot_y, rot_z)
	root.add_child(mi)
	if collide:
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		shape.shape = bs
		shape.position = pos
		shape.rotation = Vector3(0, rot_y, rot_z)
		body.add_child(shape)
	return mi

func cyl(pos: Vector3, radius: float, height: float, mat: Material, collide: bool = true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 14
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	root.add_child(mi)
	if collide:
		var shape := CollisionShape3D.new()
		var cs := CylinderShape3D.new()
		cs.radius = radius
		cs.height = height
		shape.shape = cs
		shape.position = pos
		body.add_child(shape)
	return mi

func build(parent: Node3D) -> Dictionary:
	root = Node3D.new()
	root.name = "OperaHouse"
	parent.add_child(root)
	body = StaticBody3D.new()
	body.name = "WorldBody"
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)

	var floor_m := _mat("floor", Color(0.23, 0.19, 0.24), 0.5, 0.05)
	var wood := _mat("wood", Color(0.42, 0.26, 0.14), 0.55)
	var velvet := _mat("velvet", Color(0.5, 0.1, 0.16), 0.9)
	var gold := _mat("gold", Color(0.85, 0.62, 0.25), 0.3, 0.85)
	var marble := _mat("marble", Color(0.62, 0.6, 0.66), 0.25, 0.05)
	var wall_m := _mat("wall", Color(0.16, 0.13, 0.22), 0.85)
	var dark := _mat("dark", Color(0.08, 0.07, 0.11), 0.9)
	var water_m := _mat("water", Color(0.1, 0.35, 0.55, 0.75), 0.08, 0.1)
	water_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var glow_m := _mat("glow", Color(1.0, 0.8, 0.45), 0.4, 0.0, 1.6)

	# --- Ground slab (built in pieces so the orchestra pit is a real hole) ---
	box(Vector3(13.6, -0.5, 0), Vector3(44.8, 1, 44), floor_m) # east of pit
	box(Vector3(-27.6, -0.5, 0), Vector3(16.8, 1, 44), floor_m) # west, under stage
	box(Vector3(-14, -0.5, 14.1), Vector3(10.4, 1, 15.8), floor_m) # south strip beside pit
	box(Vector3(-14, -0.5, -14.1), Vector3(10.4, 1, 15.8), floor_m) # north strip beside pit
	box(Vector3(0, 4.5, -22.2), Vector3(72, 9, 0.6), wall_m)
	box(Vector3(0, 4.5, 22.2), Vector3(72, 9, 0.6), wall_m)
	box(Vector3(-36.2, 4.5, 0), Vector3(0.6, 9, 44), wall_m)
	box(Vector3(36.2, 4.5, 0), Vector3(0.6, 9, 44), wall_m)
	# Gold trim lines on walls
	box(Vector3(0, 6.4, -21.8), Vector3(72, 0.25, 0.15), gold, false)
	box(Vector3(0, 6.4, 21.8), Vector3(72, 0.25, 0.15), gold, false)

	# --- Stage (west), raised 1.2 ---
	box(Vector3(-27.5, 0.6, 0), Vector3(17, 1.2, 26), wood)
	box(Vector3(-27.5, 1.35, 0), Vector3(17, 0.3, 26), _mat("stageedge", Color(0.55, 0.36, 0.2), 0.5), false)
	# Stage backdrop pillars + arch
	for z in [-16.0, -8.0, 0.0, 8.0, 16.0]:
		cyl(Vector3(-35.2, 4.5, z), 0.7, 9.0, marble)
	box(Vector3(-35.2, 8.6, 0), Vector3(1.2, 1.0, 40), gold, false)
	# Stage ramps down to auditorium (front corners; fall toward +x)
	box(Vector3(-17.6, 0.55, -11), Vector3(3.4, 0.18, 4), wood, true, 0.0, -0.34)
	box(Vector3(-17.6, 0.55, 11), Vector3(3.4, 0.18, 4), wood, true, 0.0, -0.34)

	# --- Orchestra pit (flooded): floor at -1.1, water at -0.55, slab edges are the walls ---
	box(Vector3(-14, -1.35, 0), Vector3(10.4, 0.5, 12.4), dark) # pit floor (top at -1.1)
	box(Vector3(-14, -0.55, 0), Vector3(10.4, 0.06, 12.4), water_m, false) # water surface
	box(Vector3(-14, 0.06, -6.2), Vector3(10.4, 0.12, 0.25), gold, false) # rim trim
	box(Vector3(-14, 0.06, 6.2), Vector3(10.4, 0.12, 0.25), gold, false)
	# Pit exit ramp (east side, rises toward +x out of the pit)
	box(Vector3(-10.4, -0.55, 0), Vector3(4.2, 0.16, 3.4), wood, true, 0.0, 0.27)

	# --- Auditorium seat blocks (cover) ---
	var seat_rows := [-4.0, 0.5, 5.0, 9.5, 14.0]
	var seat_cols := [-13.5, -8.5, 8.5, 13.5]
	for x in seat_rows:
		for z in seat_cols:
			box(Vector3(x, 0.55, z), Vector3(3.2, 1.1, 3.6), velvet)
			box(Vector3(x - 1.2, 1.25, z), Vector3(0.8, 0.5, 3.6), velvet, false) # seat backs

	# --- Balconies (north & south) at y=3.1 ---
	for s in [-1.0, 1.0]:
		box(Vector3(0, 2.95, s * 16.3), Vector3(38, 0.3, 4.4), marble)
		box(Vector3(0, 3.75, s * 14.3), Vector3(38, 1.3, 0.25), gold, false) # rail glow strip
		for cx in [-16.0, -6.0, 4.0, 14.0]:
			box(Vector3(cx, 1.45, s * 17.6), Vector3(0.7, 2.9, 0.7), dark) # supports
		# Ramps up: west ramp rises toward +x, east ramp rises toward -x
		box(Vector3(-21.5, 1.45, s * 16.3), Vector3(9.5, 0.25, 3.6), marble, true, 0.0, 0.315)
		box(Vector3(21.5, 1.45, s * 16.3), Vector3(9.5, 0.25, 3.6), marble, true, 0.0, -0.315)
		# Box seats jutting at y=4.6
		box(Vector3(-8, 4.45, s * 15.2), Vector3(5, 0.3, 3.4), wood)
		box(Vector3(6, 4.45, s * 15.2), Vector3(5, 0.3, 3.4), wood)

	# --- Chandeliers (platforms) + lights ---
	var chandelier_pos: Array[Vector3] = []
	for x in [-12.0, 2.0, 14.0]:
		cyl(Vector3(x, 5.2, 0), 2.1, 0.25, gold)
		cyl(Vector3(x, 6.4, 0), 0.12, 2.4, dark, false)
		for i in range(6):
			var a := TAU * float(i) / 6.0
			box(Vector3(x + cos(a) * 1.7, 5.45, sin(a) * 1.7), Vector3(0.28, 0.28, 0.28), glow_m, false)
		var ol := OmniLight3D.new()
		ol.position = Vector3(x, 4.6, 0)
		ol.light_color = Color(1.0, 0.82, 0.55)
		ol.light_energy = 1.1
		ol.omni_range = 13.0
		ol.shadow_enabled = false
		root.add_child(ol)
		chandelier_pos.append(Vector3(x, 5.35, 0))

	# --- Foyer (east): columns, mezzanine, flooded patch ---
	for z in [-10.0, 10.0]:
		cyl(Vector3(23, 3.5, z), 0.8, 7.0, marble)
		cyl(Vector3(30, 3.5, z), 0.8, 7.0, marble)
	box(Vector3(26.5, 0.03, 0), Vector3(9, 0.06, 9), water_m, false) # foyer flood visual
	box(Vector3(30.5, 2.95, 0), Vector3(11, 0.3, 19), marble) # mezzanine
	box(Vector3(25.2, 1.45, -8), Vector3(8.5, 0.25, 3.2), marble, true, 0.0, 0.35) # mezz ramp (north, rises toward +x)
	box(Vector3(30.5, 3.75, 9.6), Vector3(11, 1.3, 0.25), gold, false)

	# --- Loose props (Poltergeist / Junkyard Moon ammunition) ---
	var prop_spots: Array[Vector3] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var crate_m := _mat("crate", Color(0.5, 0.38, 0.22), 0.8)
	var brass_m := _mat("brass", Color(0.7, 0.5, 0.2), 0.35, 0.8)
	for i in range(42):
		var zone := i % 3
		var px := 0.0
		var pz := 0.0
		var py := 0.45
		if zone == 0: # stage
			px = rng.randf_range(-33.0, -22.0); pz = rng.randf_range(-17.0, 17.0); py = 1.65
		elif zone == 1: # auditorium floor
			px = rng.randf_range(-6.0, 18.0); pz = rng.randf_range(-16.0, 16.0); py = 0.45
		else: # foyer
			px = rng.randf_range(21.0, 33.0); pz = rng.randf_range(-14.0, 14.0); py = 0.45
		var kind := i % 3
		if kind == 0:
			box(Vector3(px, py, pz), Vector3(0.85, 0.85, 0.85), crate_m, false).add_to_group("prop")
		elif kind == 1:
			cyl(Vector3(px, py, pz), 0.34, 0.9, brass_m, false).add_to_group("prop")
		else:
			box(Vector3(px, py + 0.15, pz), Vector3(0.55, 1.15, 0.55), velvet, false).add_to_group("prop")
		prop_spots.append(Vector3(px, py + 0.6, pz))

	# Waypoints: pos + tags
	var wp: Array = []
	var add_wp := func(p: Vector3, tags: Array = []) -> void:
		wp.append({"pos": p, "tags": tags})
	add_wp.call(Vector3(-28, 1.2, -6)); add_wp.call(Vector3(-28, 1.2, 6)); add_wp.call(Vector3(-24, 1.2, 0))
	add_wp.call(Vector3(-14, -1.1, 0), ["water"])
	add_wp.call(Vector3(-14, 0, -9)); add_wp.call(Vector3(-14, 0, 9))
	add_wp.call(Vector3(-6, 0, -9)); add_wp.call(Vector3(-6, 0, 9))
	add_wp.call(Vector3(-2, 0, 0)); add_wp.call(Vector3(4, 0, -11)); add_wp.call(Vector3(4, 0, 11))
	add_wp.call(Vector3(10, 0, 0)); add_wp.call(Vector3(10, 0, -11)); add_wp.call(Vector3(10, 0, 11))
	add_wp.call(Vector3(16, 0, -6)); add_wp.call(Vector3(16, 0, 6))
	add_wp.call(Vector3(-24.5, 0.1, -16.3)); add_wp.call(Vector3(-21.5, 1.55, -16.3)); add_wp.call(Vector3(-17, 3.05, -16.3), ["flank"])
	add_wp.call(Vector3(-12, 3.1, -16.3), ["flank"]); add_wp.call(Vector3(0, 3.1, -16.3), ["flank"]); add_wp.call(Vector3(12, 3.1, -16.3), ["flank"])
	add_wp.call(Vector3(17, 3.05, -16.3), ["flank"]); add_wp.call(Vector3(21.5, 1.55, -16.3)); add_wp.call(Vector3(24.5, 0.1, -16.3))
	add_wp.call(Vector3(-24.5, 0.1, 16.3)); add_wp.call(Vector3(-21.5, 1.55, 16.3)); add_wp.call(Vector3(-17, 3.05, 16.3), ["flank"])
	add_wp.call(Vector3(-12, 3.1, 16.3), ["flank"]); add_wp.call(Vector3(0, 3.1, 16.3), ["flank"]); add_wp.call(Vector3(12, 3.1, 16.3), ["flank"])
	add_wp.call(Vector3(17, 3.05, 16.3), ["flank"]); add_wp.call(Vector3(21.5, 1.55, 16.3)); add_wp.call(Vector3(24.5, 0.1, 16.3))
	add_wp.call(Vector3(-8, 4.6, -15.2), ["fly"]); add_wp.call(Vector3(6, 4.6, 15.2), ["fly"])
	add_wp.call(Vector3(24, 0, -6)); add_wp.call(Vector3(26, 0, 0), ["water"]); add_wp.call(Vector3(24, 0, 7))
	add_wp.call(Vector3(25.2, 1.55, -8)); add_wp.call(Vector3(30, 3.1, -8), ["flank"]); add_wp.call(Vector3(30, 3.1, 4), ["flank"])
	for cp in chandelier_pos:
		add_wp.call(cp, ["fly"])

	var junk_points: Array[Vector3] = []
	for i in range(0, prop_spots.size(), 4):
		junk_points.append(prop_spots[i])

	return {
		"spawns": {
			0: [Vector3(31, 0, -6), Vector3(31, 0, 6), Vector3(28, 0, -11), Vector3(28, 0, 11)],
			1: [Vector3(-30, 1.2, -5), Vector3(-30, 1.2, 5), Vector3(-26, 1.2, -8), Vector3(-26, 1.2, 8)],
		},
		"waypoints": wp,
		"water_zones": [
			AABB(Vector3(-19.2, -1.3, -6.2), Vector3(10.4, 1.6, 12.4)),
			AABB(Vector3(21.8, -0.2, -4.7), Vector3(9.4, 0.8, 9.4)),
		],
		"junk_points": junk_points,
		"vents": [Vector3(-12, 0, 4.5), Vector3(14, 0, -4.5)],
	}
