class_name Character
extends CharacterBody3D

## One body for every combatant: the human player and all bots drive the same
## control variables (ctrl_*). Weapons, abilities, buffs, downed/revive and
## hero identity all live here; hero numbers come from HeroData.

signal died(char: Character, killer: Character)

const TEAM_COLORS := [Color(1.0, 0.75, 0.3), Color(0.66, 0.42, 1.0)]

var hero_id: String = "vesper"
var data: Dictionary = {}
var team: int = 0
var is_player: bool = false
var bot_controlled: bool = false # smoke test: a brain drives the player body
var display_name: String = ""

# vitals
var max_hp: float = 200.0
var hp: float = 200.0
var shield_hp: float = 0.0
var shield_timer: float = 0.0
var state: String = "alive" # alive | downed | dead
var downed_hp: float = 40.0
var bleed_timer: float = 0.0
var revive_progress: float = 0.0
var respawn_timer: float = 0.0

# control inputs (written by player input or bot brain)
var ctrl_move_world: Vector3 = Vector3.ZERO
var ctrl_aim_point: Vector3 = Vector3.ZERO
var ctrl_fire: bool = false
var ctrl_jump: bool = false
var ctrl_crouch: bool = false
var ctrl_sprint: bool = false
var has_aim: bool = false

# combat state
var fire_timer: float = 0.0
var melee_timer: float = 0.0
var cd1: float = 0.0
var cd2: float = 0.0
var ult_charge: float = 0.0
var last_attacker: Character = null
var last_damage_time: float = -99.0
var push_velocity: Vector3 = Vector3.ZERO
var buffs: Dictionary = {} # name -> seconds remaining
var slow_factor: float = 1.0
var slow_timer: float = 0.0
var aura_fire_mult: float = 1.0
var aura_spread_mult: float = 1.0
var in_water: bool = false
var time_alive: float = 0.0

# hero-specific state
var heat: float = 0.0
var venting: float = 0.0
var last_shot_time: float = -99.0
var junk: int = 3
var maestro_mode: int = 0
var marks_active: int = 0 # Halloway cold spots in flight
var carrying: Character = null
var carried_by: Character = null
var stored_melee: float = 0.0
var knife_armed: float = 0.0
var channel_time: float = 0.0 # Maestro ult channel
var channel_damage: float = 0.0
var tethering: bool = false
var slam_used_in_ult: bool = false

var model: Node3D
var overhead: Node3D
var name_label: Label3D
var bar_bg: Sprite3D
var bar_fg: Sprite3D
var anim_t: float = 0.0
var wing_l: MeshInstance3D
var wing_r: MeshInstance3D
var prop_spin: Node3D
var hammer_pivot: Node3D
var swing_t: float = 0.0
var instruments: Array = []
var base_mats: Array = [] # [meshinstance, material] for ghost swaps
var cam_pivot: Node3D
var cam_arm: SpringArm3D
var camera: Camera3D
var cam_yaw: float = 0.0
var cam_pitch: float = -0.12
var aiming: bool = false
var jump_cd: float = 0.0

var main: Node # Main (match manager), resolved in _ready

static var _bar_tex: Texture2D = null

static func bar_tex() -> Texture2D:
	if _bar_tex == null:
		var img := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color.WHITE)
		_bar_tex = ImageTexture.create_from_image(img)
	return _bar_tex

func _ready() -> void:
	main = get_tree().get_first_node_in_group("main")
	add_to_group("combatant")

func setup(p_hero: String, p_team: int, p_is_player: bool) -> void:
	hero_id = p_hero
	team = p_team
	is_player = p_is_player
	data = HeroData.get_hero(hero_id)
	max_hp = data["hp"]
	hp = max_hp
	display_name = data["name"]
	collision_layer = 2
	collision_mask = 1 | 2
	floor_snap_length = 0.45
	floor_max_angle = deg_to_rad(52.0)
	var cap := CollisionShape3D.new()
	var cs := CapsuleShape3D.new()
	cs.radius = data["radius"]
	cs.height = data["height"]
	cap.shape = cs
	cap.position.y = data["height"] * 0.5
	add_child(cap)
	_build_model()
	_build_overhead()
	if is_player:
		_build_camera()

func chest_pos() -> Vector3:
	return global_position + Vector3(0, data["height"] * 0.72, 0)

func head_pos() -> Vector3:
	return global_position + Vector3(0, data["height"] * 0.95, 0)

func facing_dir() -> Vector3:
	return -global_transform.basis.z

func is_alive() -> bool:
	return state != "dead"

func is_active() -> bool:
	return state == "alive" and carried_by == null

func is_downed() -> bool:
	return state == "downed"

# ---------------------------------------------------------------- materials

func _std(color: Color, rough: float = 0.45, metal: float = 0.08, emission: float = 0.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var c := color
	c.a = alpha
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

func _mi(parent: Node, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	base_mats.append([mi, mat])
	return mi

func _box(sx: float, sy: float, sz: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(sx, sy, sz)
	return b

func _sph(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 18
	s.rings = 12
	return s

func _cyl(rt: float, rb: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = 14
	return c

func _torus(inner: float, outer: float) -> TorusMesh:
	var t := TorusMesh.new()
	t.inner_radius = inner
	t.outer_radius = outer
	t.rings = 16
	t.ring_segments = 10
	return t

# ------------------------------------------------------------------- models

func _build_model() -> void:
	model = Node3D.new()
	model.name = "Model"
	add_child(model)
	var accent: Color = data["accent"]
	var cloth: Color = data["cloth"]
	var m_cloth := _std(cloth, 0.55, 0.05)
	var m_accent := _std(accent, 0.3, 0.25, 0.55)
	var m_dark := _std(Color(0.1, 0.1, 0.13), 0.6, 0.1)
	var m_skin := _std(Color(0.92, 0.76, 0.62), 0.55, 0.0)
	var m_gold := _std(Color(0.9, 0.66, 0.28), 0.28, 0.85)
	match hero_id:
		"vesper":
			_mi(model, _cyl(0.09, 0.11, 0.62), m_dark, Vector3(-0.14, 0.31, 0))
			_mi(model, _cyl(0.09, 0.11, 0.62), m_dark, Vector3(0.14, 0.31, 0))
			_mi(model, _box(0.52, 0.62, 0.3), m_cloth, Vector3(0, 0.98, 0))
			_mi(model, _box(0.56, 0.16, 0.34), m_accent, Vector3(0, 1.22, 0))
			_mi(model, _box(0.2, 0.42, 0.24), m_dark, Vector3(0, 1.05, 0.26)) # backpack
			for side in [-1.0, 1.0]:
				_mi(model, _cyl(0.07, 0.08, 0.55), m_cloth, Vector3(side * 0.36, 1.0, 0), Vector3(0, 0, side * 0.15))
				for i in range(3): # glowing coil rings on forearms
					_mi(model, _torus(0.075, 0.105), m_accent, Vector3(side * 0.42, 0.82 - i * 0.11, 0.02), Vector3(PI / 2, 0, 0))
			_mi(model, _sph(0.21), m_skin, Vector3(0, 1.52, 0))
			_mi(model, _sph(0.13), m_dark, Vector3(-0.2, 1.62, 0)) # hair coils
			_mi(model, _sph(0.13), m_dark, Vector3(0.2, 1.62, 0))
			_mi(model, _sph(0.05), m_accent, Vector3(-0.2, 1.62, 0.1))
			_mi(model, _sph(0.05), m_accent, Vector3(0.2, 1.62, 0.1))
		"gloob":
			var m_ink := _std(Color(0.05, 0.04, 0.1), 0.12, 0.15)
			m_ink.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
			var body := _mi(model, _sph(0.52), m_ink, Vector3(0, 0.52, 0), Vector3.ZERO, Vector3(1, 0.82, 1))
			body.name = "BlobBody"
			_mi(model, _sph(0.16), m_ink, Vector3(0.3, 0.12, 0.3), Vector3.ZERO, Vector3(1, 0.5, 1))
			_mi(model, _sph(0.13), m_ink, Vector3(-0.32, 0.1, -0.2), Vector3.ZERO, Vector3(1, 0.5, 1))
			var m_eye := _std(Color(0.97, 0.97, 1.0), 0.25, 0, 0.25)
			_mi(model, _sph(0.105), m_eye, Vector3(-0.17, 0.78, -0.42))
			_mi(model, _sph(0.105), m_eye, Vector3(0.17, 0.78, -0.42))
			var m_pupil := _std(Color(0.02, 0.02, 0.03), 0.3)
			_mi(model, _sph(0.05), m_pupil, Vector3(-0.17, 0.78, -0.51))
			_mi(model, _sph(0.05), m_pupil, Vector3(0.17, 0.78, -0.51))
			_mi(model, _torus(0.05, 0.11), m_accent, Vector3(0, 0.52, -0.5), Vector3(0.4, 0, 0)) # grin ring hint
		"halloway":
			var m_dress := _std(cloth, 0.7, 0.0, 0.0, 0.82)
			var m_pale := _std(Color(0.9, 0.88, 0.95), 0.5, 0, 0.12)
			_mi(model, _cyl(0.17, 0.52, 1.15), m_dress, Vector3(0, 0.58, 0))
			_mi(model, _cyl(0.15, 0.2, 0.5), m_dress, Vector3(0, 1.35, 0))
			_mi(model, _sph(0.2), m_pale, Vector3(0, 1.68, 0))
			_mi(model, _sph(0.22), _std(Color(0.35, 0.32, 0.45), 0.8), Vector3(0, 1.72, 0.06), Vector3.ZERO, Vector3(1, 0.9, 1))
			_mi(model, _cyl(0.03, 0.03, 0.7), m_dark, Vector3(0.42, 1.25, -0.1), Vector3(0.5, 0, 0.3)) # parasol stick
			_mi(model, _cyl(0.02, 0.5, 0.22), m_dress, Vector3(0.55, 1.62, -0.28))
			for n in model.get_children():
				if n is MeshInstance3D:
					(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		"buttons":
			var m_feather := _std(Color(0.12, 0.11, 0.14), 0.5, 0.05)
			_mi(model, _sph(0.3), m_feather, Vector3(0, 0.55, 0), Vector3.ZERO, Vector3(1, 0.9, 1.15))
			_mi(model, _box(0.34, 0.3, 0.1), _std(Color(0.45, 0.2, 0.12), 0.6), Vector3(0, 0.55, -0.26)) # waistcoat front
			_mi(model, _sph(0.19), m_feather, Vector3(0, 0.92, -0.08))
			_mi(model, _cyl(0.01, 0.09, 0.22), _std(Color(0.95, 0.6, 0.15), 0.4), Vector3(0, 0.88, -0.3), Vector3(PI / 2, 0, 0)) # beak
			_mi(model, _box(0.3, 0.06, 0.22), m_gold, Vector3(0, 1.08, -0.06)) # cap brim of bottle caps
			wing_l = _mi(model, _box(0.62, 0.04, 0.3), m_feather, Vector3(-0.42, 0.68, 0.05))
			wing_r = _mi(model, _box(0.62, 0.04, 0.3), m_feather, Vector3(0.42, 0.68, 0.05))
			_mi(model, _box(0.08, 0.3, 0.3), m_feather, Vector3(0, 0.62, 0.32), Vector3(0.5, 0, 0)) # tail
			for side in [-1.0, 1.0]:
				_mi(model, _cyl(0.025, 0.025, 0.3), _std(Color(0.95, 0.6, 0.15), 0.5), Vector3(side * 0.12, 0.15, 0))
			_mi(model, _box(0.4, 0.12, 0.2), m_gold, Vector3(0, 0.42, 0.28)) # bandolier of caps (back)
		"auntie":
			_mi(model, _sph(0.46), m_cloth, Vector3(0, 0.62, 0), Vector3.ZERO, Vector3(1.05, 0.9, 1.05))
			_mi(model, _cyl(0.2, 0.5, 0.5), _std(Color(0.75, 0.45, 0.3), 0.7), Vector3(0, 0.3, 0))
			_mi(model, _sph(0.24), m_skin, Vector3(0, 1.28, 0))
			_mi(model, _sph(0.12), _std(Color(0.6, 0.6, 0.65), 0.7), Vector3(0, 1.5, 0)) # bun
			_mi(model, _torus(0.16, 0.21), m_gold, Vector3(0, 1.34, -0.14), Vector3(0.3, 0, 0)) # goggles
			prop_spin = Node3D.new()
			prop_spin.position = Vector3(0, 1.95, 0.18)
			model.add_child(prop_spin)
			_mi(prop_spin, _cyl(0.05, 0.05, 0.5), m_dark, Vector3(0, -0.28, 0))
			for i in range(3):
				var blade := _mi(prop_spin, _box(0.95, 0.03, 0.14), m_gold, Vector3.ZERO)
				blade.rotation.y = TAU * float(i) / 3.0
			for side in [-1.0, 1.0]:
				_mi(model, _cyl(0.08, 0.09, 0.5), m_cloth, Vector3(side * 0.5, 0.85, 0), Vector3(0, 0, side * 0.4))
			_mi(model, _box(0.3, 0.34, 0.18), _std(Color(0.55, 0.35, 0.2), 0.6), Vector3(0.3, 0.75, 0.3)) # junk satchel
		"maestro":
			_mi(model, _cyl(0.08, 0.1, 0.66), m_dark, Vector3(-0.15, 0.33, 0))
			_mi(model, _cyl(0.08, 0.1, 0.66), m_dark, Vector3(0.15, 0.33, 0))
			_mi(model, _box(0.54, 0.68, 0.3), m_cloth, Vector3(0, 1.05, 0))
			_mi(model, _box(0.2, 0.5, 0.05), m_cloth, Vector3(-0.16, 0.62, 0.2), Vector3(0.25, 0, 0.1)) # coat tails
			_mi(model, _box(0.2, 0.5, 0.05), m_cloth, Vector3(0.16, 0.62, 0.2), Vector3(0.25, 0, -0.1))
			_mi(model, _box(0.56, 0.12, 0.32), m_gold, Vector3(0, 1.36, 0))
			_mi(model, _sph(0.21), m_skin, Vector3(0, 1.6, 0))
			_mi(model, _sph(0.19), _std(Color(0.94, 0.92, 0.9), 0.35, 0.05), Vector3(0, 1.6, -0.05), Vector3.ZERO, Vector3(0.92, 1, 0.7)) # porcelain mask
			_mi(model, _cyl(0.015, 0.015, 0.5), m_gold, Vector3(0.42, 1.25, -0.15), Vector3(0.9, 0, 0.5)) # baton
			var inst_meshes: Array = [_box(0.16, 0.3, 0.08), _box(0.22, 0.44, 0.12), _cyl(0.05, 0.16, 0.3), _cyl(0.2, 0.2, 0.16)]
			var inst_cols: Array = [Color(0.9, 0.5, 0.2), Color(0.6, 0.3, 0.15), Color(0.95, 0.75, 0.3), Color(0.8, 0.2, 0.2)]
			for i in range(4):
				var holder := Node3D.new()
				holder.position = Vector3(0, 1.45, 0)
				model.add_child(holder)
				var im := _mi(holder, inst_meshes[i], _std(inst_cols[i], 0.35, 0.3, 0.8), Vector3(0.75, 0, 0))
				holder.rotation.y = TAU * float(i) / 4.0
				instruments.append(holder)
		"null":
			_mi(model, _cyl(0.09, 0.11, 0.64), m_dark, Vector3(-0.14, 0.32, 0))
			_mi(model, _cyl(0.09, 0.11, 0.64), m_dark, Vector3(0.14, 0.32, 0))
			var cap_mesh := CapsuleMesh.new()
			cap_mesh.radius = 0.24
			cap_mesh.height = 0.85
			_mi(model, cap_mesh, _std(Color(0.06, 0.07, 0.08), 0.85, 0.0), Vector3(0, 1.05, 0))
			_mi(model, _box(0.3, 0.05, 0.02), m_accent, Vector3(0, 1.56, -0.2)) # visor strip
			_mi(model, _sph(0.2), _std(Color(0.05, 0.05, 0.06), 0.85), Vector3(0, 1.56, 0))
			for side in [-1.0, 1.0]:
				_mi(model, _box(0.2, 0.12, 0.26), m_dark, Vector3(side * 0.33, 1.32, 0))
				_mi(model, _cyl(0.06, 0.07, 0.55), m_dark, Vector3(side * 0.35, 1.0, 0), Vector3(0, 0, side * 0.12))
			_mi(model, _box(0.02, 0.5, 0.02), m_accent, Vector3(-0.25, 1.05, -0.12)) # static-green seams
			_mi(model, _box(0.02, 0.5, 0.02), m_accent, Vector3(0.25, 1.05, -0.12))
		"bernard":
			_mi(model, _cyl(0.13, 0.15, 0.7), m_dark, Vector3(-0.24, 0.35, 0))
			_mi(model, _cyl(0.13, 0.15, 0.7), m_dark, Vector3(0.24, 0.35, 0))
			_mi(model, _box(0.95, 0.85, 0.5), m_cloth, Vector3(0, 1.25, 0))
			_mi(model, _box(0.16, 0.5, 0.03), _std(Color(0.85, 0.2, 0.15), 0.5), Vector3(0, 1.3, -0.26), Vector3.ZERO) # rescue cross
			_mi(model, _box(0.5, 0.16, 0.03), _std(Color(0.85, 0.2, 0.15), 0.5), Vector3(0, 1.3, -0.26))
			for side in [-1.0, 1.0]:
				_mi(model, _cyl(0.11, 0.13, 0.7), m_cloth, Vector3(side * 0.58, 1.25, 0), Vector3(0, 0, side * 0.2))
			_mi(model, _sph(0.26), m_skin, Vector3(0, 1.92, 0))
			_mi(model, _cyl(0.27, 0.29, 0.14), _std(Color(0.85, 0.2, 0.15), 0.6), Vector3(0, 2.08, 0)) # cap
			_mi(model, _cyl(0.16, 0.16, 0.34), _std(Color(0.55, 0.38, 0.2), 0.6), Vector3(0.52, 0.85, 0.15)) # rescue barrel
			_mi(model, _torus(0.16, 0.19), m_gold, Vector3(0.52, 0.98, 0.15), Vector3(PI / 2, 0, 0))
			_mi(model, _torus(0.16, 0.19), m_gold, Vector3(0.52, 0.72, 0.15), Vector3(PI / 2, 0, 0))
			hammer_pivot = Node3D.new()
			hammer_pivot.position = Vector3(-0.62, 1.35, -0.1)
			model.add_child(hammer_pivot)
			_mi(hammer_pivot, _cyl(0.035, 0.035, 0.95), _std(Color(0.4, 0.26, 0.14), 0.6), Vector3(0, -0.3, -0.25), Vector3(1.1, 0, 0))
			_mi(hammer_pivot, _sph(0.21), m_gold, Vector3(0, -0.12, -0.68), Vector3.ZERO, Vector3(1, 1.25, 1)) # the Bell head
	# team ring
	var ring := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = data["radius"] + 0.22
	rm.bottom_radius = data["radius"] + 0.22
	rm.height = 0.04
	rm.radial_segments = 20
	ring.mesh = rm
	ring.material_override = _std(TEAM_COLORS[team], 0.4, 0.2, 0.7)
	ring.position.y = 0.04
	add_child(ring)

func _build_overhead() -> void:
	overhead = Node3D.new()
	overhead.position.y = data["height"] + 0.55
	add_child(overhead)
	name_label = Label3D.new()
	name_label.text = display_name
	name_label.font_size = 42
	name_label.pixel_size = 0.006
	name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_label.modulate = TEAM_COLORS[team]
	name_label.outline_size = 8
	name_label.position.y = 0.28
	overhead.add_child(name_label)
	bar_bg = Sprite3D.new()
	bar_bg.texture = bar_tex()
	bar_bg.modulate = Color(0.05, 0.05, 0.08, 0.85)
	bar_bg.pixel_size = 0.0052
	bar_bg.position = Vector3(0, 0.02, 0)
	bar_bg.scale = Vector3(110, 9, 1)
	overhead.add_child(bar_bg)
	bar_fg = Sprite3D.new()
	bar_fg.texture = bar_tex()
	bar_fg.modulate = TEAM_COLORS[team]
	bar_fg.pixel_size = 0.0052
	bar_fg.position = Vector3(0, 0.02, 0.01)
	bar_fg.scale = Vector3(110, 9, 1)
	overhead.add_child(bar_fg)
	if is_player:
		overhead.visible = false

func _build_camera() -> void:
	cam_pivot = Node3D.new()
	cam_pivot.position.y = data["height"] * 0.92
	add_child(cam_pivot)
	cam_arm = SpringArm3D.new()
	cam_arm.spring_length = 4.4
	cam_arm.position.x = 0.85 # shoulder offset
	cam_arm.margin = 0.3
	cam_pivot.add_child(cam_arm)
	camera = Camera3D.new()
	camera.fov = 70.0
	cam_arm.add_child(camera)
	camera.current = true

# ------------------------------------------------------------------- buffs

func add_buff(name: String, dur: float) -> void:
	buffs[name] = maxf(buffs.get(name, 0.0), dur)

func has_buff(name: String) -> bool:
	return buffs.get(name, 0.0) > 0.0

func clear_positive_buffs() -> void:
	for k in ["super", "tempo_self", "bell_speed", "fire_up"]:
		buffs.erase(k)

func add_shield(amount: float, dur: float) -> void:
	shield_hp = minf(shield_hp + amount, 120.0)
	shield_timer = maxf(shield_timer, dur)

func apply_slow(factor: float, dur: float) -> void:
	if factor < slow_factor or slow_timer <= 0.0:
		slow_factor = factor
		slow_timer = maxf(slow_timer, dur)

func apply_external_push(v: Vector3) -> void:
	push_velocity += v

func speed_mult() -> float:
	var m := 1.0
	if hero_id == "vesper":
		m *= 1.0 + 0.30 * (heat / 100.0)
	if has_buff("bell_speed"):
		m *= 1.2
	if has_buff("stance"):
		m = 0.0
	m *= slow_factor
	if in_water:
		m *= 0.55
	if ctrl_sprint and not aiming:
		m *= 1.25
	return m

func fire_rate_mult() -> float:
	var m := aura_fire_mult
	if has_buff("fire_up"):
		m *= 1.3
	return m

# ------------------------------------------------------------------ damage

func take_damage(amount: float, attacker: Character, hit_pos: Vector3) -> void:
	if state == "dead" or has_buff("incorporeal"):
		return
	if carried_by != null:
		return # passengers are protected in the prototype
	var dmg := amount
	# Avalanche Stance: Bernard takes 70% less from the front
	if has_buff("stance") and attacker:
		var to_att: Vector3 = (attacker.global_position - global_position)
		to_att.y = 0
		if to_att.length() > 0.1 and facing_dir().dot(to_att.normalized()) > 0.15:
			dmg *= 0.3
	# Allies sheltering behind a stanced Bernard
	if main:
		for ally in main.get_team(team):
			if ally != self and ally.hero_id == "bernard" and ally.has_buff("stance") and ally.is_active():
				if global_position.distance_to(ally.global_position) < 4.5 and attacker:
					var a_dir: Vector3 = (ally.global_position - global_position)
					a_dir.y = 0
					var t_dir: Vector3 = (attacker.global_position - global_position)
					t_dir.y = 0
					if a_dir.length() > 0.1 and t_dir.length() > 0.1 and a_dir.normalized().dot(t_dir.normalized()) > 0.55:
						dmg *= 0.6
						break
	if has_buff("cable_dr"):
		dmg *= 0.35
	last_attacker = attacker
	last_damage_time = time_alive
	if channel_time > 0.0:
		channel_damage += dmg
		if channel_damage > 30.0:
			channel_time = 0.0 # the performance is ruined
			channel_damage = 0.0
	if attacker:
		attacker.on_dealt_damage(dmg, self)
	if state == "downed":
		downed_hp -= dmg
		if main:
			main.spawn_damage_number(hit_pos, dmg, team)
		if downed_hp <= 0.0:
			die(attacker)
		return
	if shield_hp > 0.0:
		var absorbed: float = minf(shield_hp, dmg)
		shield_hp -= absorbed
		dmg -= absorbed
	hp -= dmg
	ult_charge = minf(ult_charge + dmg * 0.06, 100.0)
	if main:
		main.spawn_damage_number(hit_pos, amount, team)
		if attacker and attacker.is_player:
			main.notify_player_hit(false)
	if hp <= 0.0:
		hp = 0.0
		enter_downed(attacker)

func on_dealt_damage(dmg: float, _target: Node) -> void:
	ult_charge = minf(ult_charge + dmg * 0.11, 100.0)

func heal(amount: float) -> void:
	if state == "alive":
		hp = minf(hp + amount, max_hp)

func enter_downed(attacker: Character) -> void:
	if carrying:
		drop_carry(false)
	if channel_time > 0.0:
		channel_time = 0.0
	state = "downed"
	downed_hp = 40.0
	bleed_timer = 6.0
	revive_progress = 0.0
	ctrl_fire = false
	if model:
		model.rotation.z = deg_to_rad(82.0)
		model.position.y = 0.25
	if main:
		main.on_downed(self, attacker)

func die(attacker: Character) -> void:
	if state == "dead":
		return
	state = "dead"
	if carrying:
		drop_carry(false)
	if carried_by:
		carried_by.carrying = null
		carried_by = null
	visible = false
	collision_layer = 0
	collision_mask = 0
	set_physics_process(false)
	emit_signal("died", self, attacker)
	if main:
		main.on_elimination(self, attacker)

func revive(hp_frac: float) -> void:
	state = "alive"
	hp = max_hp * hp_frac
	downed_hp = 40.0
	revive_progress = 0.0
	if model:
		model.rotation.z = 0.0
		model.position.y = 0.0

func respawn_at(pos: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	push_velocity = Vector3.ZERO
	state = "alive"
	hp = max_hp
	shield_hp = 0.0
	heat = 0.0
	venting = 0.0
	buffs.clear()
	slow_factor = 1.0
	visible = true
	collision_layer = 2
	collision_mask = 1 | 2
	set_physics_process(true)
	if model:
		model.rotation.z = 0.0
		model.position.y = 0.0

# ------------------------------------------------------------------ puddles

func spawn_puddle(pos: Vector3, duration: float, radius: float) -> void:
	if main:
		main.add_puddle(pos, radius, duration, team, self)

func own_puddle_at(pos: Vector3) -> bool:
	if main == null:
		return false
	for p in main.puddles:
		if p["owner"] == self:
			var c: Vector3 = p["pos"]
			if Vector2(c.x - pos.x, c.z - pos.z).length() < p["radius"] and absf(c.y - pos.y) < 1.6:
				return true
	return false

# -------------------------------------------------------------------- main loop

func _physics_process(delta: float) -> void:
	if state == "dead":
		return
	time_alive += delta
	_tick_timers(delta)
	if state == "downed":
		_tick_downed(delta)
		velocity = Vector3.ZERO
		return
	if carried_by != null:
		global_position = carried_by.shoulder_pos()
		velocity = Vector3.ZERO
		# a living passenger may still shoot
		if not is_downed():
			_tick_combat(delta)
		return
	if is_player and not bot_controlled:
		_read_player_input()
	_tick_movement(delta)
	_tick_combat(delta)
	_tick_hero(delta)
	_update_overhead()

func shoulder_pos() -> Vector3:
	return global_position + Vector3(0, data["height"] + 0.25, 0) + facing_dir() * 0.2

func _tick_timers(delta: float) -> void:
	cd1 = maxf(cd1 - delta, 0.0)
	cd2 = maxf(cd2 - delta, 0.0)
	jump_cd = maxf(jump_cd - delta, 0.0)
	fire_timer = maxf(fire_timer - delta, 0.0)
	melee_timer = maxf(melee_timer - delta, 0.0)
	ult_charge = minf(ult_charge + delta * 0.75, 100.0) # passive trickle
	if shield_timer > 0.0:
		shield_timer -= delta
		if shield_timer <= 0.0:
			shield_hp = 0.0
	if slow_timer > 0.0:
		slow_timer -= delta
		if slow_timer <= 0.0:
			slow_factor = 1.0
	for k in buffs.keys():
		buffs[k] -= delta
		if buffs[k] <= 0.0:
			buffs.erase(k)
			if k == "incorporeal":
				_end_incorporeal()
			elif k == "dead_channel":
				_set_model_alpha(1.0)
	push_velocity = push_velocity.move_toward(Vector3.ZERO, 26.0 * delta)
	# Vesper heat cooling
	if hero_id == "vesper":
		if venting > 0.0:
			venting -= delta
			heat = maxf(heat - 55.0 * delta, 0.0)
		elif time_alive - last_shot_time > 0.5:
			heat = maxf(heat - 24.0 * delta, 0.0)
	# water check
	in_water = false
	if main:
		for zone in main.water_zones:
			if zone.has_point(global_position + Vector3(0, 0.3, 0)):
				in_water = true
				break

func _tick_downed(delta: float) -> void:
	if carried_by != null:
		global_position = carried_by.shoulder_pos()
		return # bleed-out pauses while carried
	bleed_timer -= delta
	# revive channel: a standing teammate nearby
	var rescuer: Character = null
	if main:
		for ally in main.get_team(team):
			if ally != self and ally.is_active() and ally.global_position.distance_to(global_position) < 2.7:
				rescuer = ally
				break
	if rescuer:
		revive_progress += delta
		if revive_progress >= 2.5:
			revive(0.5)
			if main:
				main.on_revived(self, rescuer)
	else:
		revive_progress = maxf(revive_progress - delta * 0.5, 0.0)
	if bleed_timer <= 0.0:
		die(last_attacker)

func _tick_movement(delta: float) -> void:
	if tethering:
		velocity = Vector3.ZERO
		move_and_slide()
		return
	var wish := ctrl_move_world
	if channel_time > 0.0:
		wish = Vector3.ZERO # rooted while conducting
	wish.y = 0.0
	if wish.length() > 1.0:
		wish = wish.normalized()
	var spd: float = data["speed"] * speed_mult()
	var vel := velocity
	if data["can_fly"]:
		# Flight: no gravity, hover; jump ascends, crouch descends.
		var vy := 0.0
		if ctrl_jump:
			vy += 4.6
		if ctrl_crouch:
			vy -= 4.6
		# updraft zones lift anyone
		vy += _updraft_lift()
		vel.x = wish.x * spd
		vel.z = wish.z * spd
		vel.y = move_toward(vel.y, vy, 26.0 * delta)
		if global_position.y > 13.0:
			vel.y = minf(vel.y, 0.0)
	else:
		if is_on_floor():
			if ctrl_jump and jump_cd <= 0.0 and not has_buff("stance"):
				vel.y = 8.2
				jump_cd = 0.3
		else:
			var g := 20.0
			if hero_id == "auntie" and has_buff("cables_cut"):
				g = 55.0
			vel.y -= g * delta
		vel.y += _updraft_lift() * delta * 3.0
		vel.x = wish.x * spd
		vel.z = wish.z * spd
	velocity = vel + push_velocity * Vector3(1, 0.35, 1)
	move_and_slide()
	velocity = vel # keep push out of stored velocity
	# Incorporeal (Halloway): no collision at all — clamp to the floor below.
	if has_buff("incorporeal"):
		var iq := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 1.0, 0), global_position + Vector3(0, -3.5, 0), 1)
		var ih := get_world_3d().direct_space_state.intersect_ray(iq)
		if ih and global_position.y < ih.position.y:
			global_position.y = ih.position.y
			velocity.y = maxf(velocity.y, 0.0)
	# Auntie slam on landing after Cut the Cables
	if hero_id == "auntie" and has_buff("cables_cut") and is_on_floor():
		buffs.erase("cables_cut")
		buffs.erase("cable_dr")
		if main:
			main.aoe_damage(global_position, 4.2, 45.0, self, team, true)
			main.spawn_burst(global_position, Color(0.9, 0.6, 0.3), 16, 5.0)
			main.play_sound_at("boom", global_position)
	# facing: the player body follows the camera yaw; bots face aim or movement
	if is_player and not bot_controlled:
		rotation.y = cam_yaw
	var face_target := Vector3.ZERO
	if is_player and not bot_controlled:
		face_target = Vector3.ZERO
	elif has_aim and ctrl_fire:
		face_target = ctrl_aim_point - global_position
	elif wish.length() > 0.1:
		face_target = wish
	face_target.y = 0.0
	if face_target.length() > 0.05:
		var target_yaw := atan2(-face_target.x, -face_target.z)
		rotation.y = lerp_angle(rotation.y, target_yaw, minf(delta * 14.0, 1.0))
	# walk bob + hero idle animation
	anim_t += delta * (2.0 + velocity.length() * 1.4)
	if model:
		var moving := Vector2(velocity.x, velocity.z).length()
		model.position.y = absf(sin(anim_t * 2.2)) * 0.045 * clampf(moving / 3.0, 0.0, 1.0)
		_animate_model(delta)

func _updraft_lift() -> float:
	if main == null:
		return 0.0
	var lift := 0.0
	for z in main.updrafts:
		var c: Vector3 = z["pos"]
		if Vector2(c.x - global_position.x, c.z - global_position.z).length() < z["radius"] and global_position.y > c.y - 1.0 and global_position.y < c.y + z["height"]:
			lift = maxf(lift, z["lift"])
	return lift

func _animate_model(delta: float) -> void:
	match hero_id:
		"gloob":
			var blob := model.get_node_or_null("BlobBody")
			if blob:
				blob.scale = Vector3(1.0 + sin(anim_t * 3.0) * 0.07, 0.82 - sin(anim_t * 3.0) * 0.06, 1.0 + sin(anim_t * 3.0) * 0.07)
		"buttons":
			if wing_l and wing_r:
				var flap := sin(anim_t * 26.0) * (0.7 if data["can_fly"] and not is_on_floor() else 0.08)
				wing_l.rotation.z = flap
				wing_r.rotation.z = -flap
		"auntie":
			if prop_spin:
				prop_spin.rotation.y += delta * (14.0 if not is_on_floor() else 5.0)
		"maestro":
			for i in range(instruments.size()):
				var h: Node3D = instruments[i]
				h.rotation.y += delta * (0.9 if i == maestro_mode else 0.35)
				var im: Node = h.get_child(0)
				var target_s := 1.35 if i == maestro_mode else 0.85
				im.scale = im.scale.lerp(Vector3.ONE * target_s, delta * 6.0)
		"bernard":
			if hammer_pivot:
				swing_t = maxf(swing_t - delta * 3.2, 0.0)
				hammer_pivot.rotation.x = -sin(swing_t * PI) * 0.9

func _update_overhead() -> void:
	if is_player or overhead == null:
		return
	var frac: float = clampf(hp / max_hp, 0.0, 1.0)
	if state == "downed":
		frac = clampf(downed_hp / 40.0, 0.0, 1.0)
	var w := 110.0
	bar_fg.scale = Vector3(w * frac, 9, 1)
	bar_fg.position.x = -0.286 + 0.286 * frac
	bar_fg.modulate = Color(0.95, 0.3, 0.25) if state == "downed" else TEAM_COLORS[team]
	overhead.visible = not has_buff("dead_channel")

# ------------------------------------------------------------------ player

func _read_player_input() -> void:
	var ix := Input.get_axis("move_left", "move_right")
	var iz := Input.get_axis("move_forward", "move_back")
	var fwd := -cam_pivot.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var right := cam_pivot.global_transform.basis.x
	right.y = 0
	right = right.normalized()
	ctrl_move_world = (right * ix + fwd * -iz)
	ctrl_sprint = Input.is_action_pressed("sprint")
	ctrl_crouch = Input.is_action_pressed("crouch")
	ctrl_jump = Input.is_action_pressed("jump")
	aiming = Input.is_action_pressed("aim")
	ctrl_fire = Input.is_action_pressed("fire")
	# aim point from camera ray
	var from := camera.global_position
	var dir := -camera.global_transform.basis.z
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * 120.0, 1 | 2)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	ctrl_aim_point = hit.get("position", from + dir * 120.0)
	has_aim = true
	# camera follow (body yaw is applied in _tick_movement; pivot only pitches)
	cam_pivot.rotation.y = 0.0
	cam_pivot.rotation.x = cam_pitch
	cam_arm.spring_length = lerpf(cam_arm.spring_length, 1.7 if aiming else 4.4, 0.25)
	camera.fov = lerpf(camera.fov, 55.0 if aiming else 70.0, 0.25)
	# abilities
	if Input.is_action_just_pressed("ability1"):
		use_ability1()
	if Input.is_action_just_pressed("ability2"):
		use_ability2()
	if Input.is_action_just_pressed("ult"):
		use_ult()
	if Input.is_action_just_pressed("melee"):
		use_melee()
	if hero_id == "maestro":
		for i in range(4):
			if Input.is_action_just_pressed("mode_%d" % (i + 1)):
				maestro_mode = i

func _unhandled_input(event: InputEvent) -> void:
	if not is_player or bot_controlled or state == "dead":
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm := event as InputEventMouseMotion
		cam_yaw -= mm.relative.x * 0.0026
		cam_pitch = clampf(cam_pitch - mm.relative.y * 0.0026, -1.15, 1.15)

# ------------------------------------------------------------------- combat

func muzzle_pos() -> Vector3:
	return chest_pos() + facing_dir() * 0.45 + Vector3(0, 0.12, 0)

func _tick_combat(delta: float) -> void:
	if state != "alive":
		return
	if channel_time > 0.0:
		return # channelling the Symphony: no shooting
	if ctrl_fire and fire_timer <= 0.0:
		_fire_weapon() # living passengers can shoot too; downed state blocks above

func _spread_dir(base_dir: Vector3, spread: float) -> Vector3:
	if spread <= 0.0:
		return base_dir
	var r := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
	var d := (base_dir + r * spread).normalized()
	return d

func hitscan(dmg: float, range_max: float, spread: float, falloff: bool = true) -> Dictionary:
	var from := muzzle_pos()
	var base_dir := (ctrl_aim_point - from).normalized()
	var dir := _spread_dir(base_dir, spread * aura_spread_mult)
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * range_max, 1 | 2)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if main:
		main.spawn_tracer(from, hit.get("position", from + dir * range_max), data["accent"])
	var collider = hit.get("collider")
	if collider and collider.is_in_group("combatant") and collider != self and collider.team != team:
		var d: float = dmg
		if falloff:
			var dist: float = from.distance_to(hit.position)
			d *= clampf(1.0 - dist / (range_max * 1.6), 0.35, 1.0)
		collider.take_damage(d, self, hit.position)
	return hit

func spawn_projectile(speed: float, dmg: float, color: Color, radius: float = 0.12, gravity: float = 0.0, aoe: float = 0.0, life: float = 3.0) -> Projectile:
	var p := Projectile.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.2
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p.setup(self, team, mat, radius)
	p.damage = dmg
	p.gravity_scale = gravity
	p.aoe_radius = aoe
	p.life = life
	var from := muzzle_pos()
	var dir := (ctrl_aim_point - from).normalized()
	p.velocity = dir * speed
	get_tree().current_scene.add_child(p)
	p.global_position = from
	return p

func _fire_weapon() -> void:
	match hero_id:
		"vesper":
			if venting > 0.0:
				return
			fire_timer = 0.16 / fire_rate_mult()
			heat += 8.5
			last_shot_time = time_alive
			if heat >= 100.0:
				heat = 100.0
				venting = 2.0
				if main:
					main.play_sound_at("vent", global_position)
			var p := spawn_projectile(46.0, 16.0, Color(0.55, 0.88, 1.0), 0.13)
			p.on_hit_callback = _vesper_chain
			if main:
				main.play_sound_at("zap_shot", global_position, -6.0)
		"gloob":
			fire_timer = 0.3 / fire_rate_mult()
			if hp > 30.0:
				hp -= 3.5 # he is the ammo
			var p := spawn_projectile(30.0, 14.0, Color(0.1, 0.08, 0.18), 0.17, 0.32)
			p.leaves_puddle = true
			if main:
				main.play_sound_at("pop", global_position, -6.0)
		"halloway":
			if marks_active >= 3:
				return
			fire_timer = 1.1 / fire_rate_mult()
			var from := muzzle_pos()
			var dir := (ctrl_aim_point - from).normalized()
			var query := PhysicsRayQueryParameters3D.create(from, from + dir * 34.0, 1)
			var hit := get_world_3d().direct_space_state.intersect_ray(query)
			var pos: Vector3 = hit.get("position", from + dir * 34.0)
			marks_active += 1
			if main:
				main.place_cold_spot(pos, self)
				main.play_sound_at("chill", global_position, -8.0)
		"buttons":
			fire_timer = 0.72 / fire_rate_mult()
			for i in range(6):
				hitscan(7.0, 26.0, 0.085)
			# firing kicks him backward: momentum vs accuracy
			var kick := -facing_dir() * (4.6 if not is_on_floor() else 2.2)
			apply_external_push(kick)
			if main:
				main.play_sound_at("scatter", global_position, -4.0)
		"auntie":
			if junk > 0:
				fire_timer = 0.62 / fire_rate_mult()
				junk -= 1
				for i in range(5):
					hitscan(8.0, 24.0, 0.07)
			else:
				fire_timer = 0.5 / fire_rate_mult()
				hitscan(6.0, 22.0, 0.03)
			if main:
				main.play_sound_at("scatter", global_position, -7.0)
		"maestro":
			match maestro_mode:
				0: # violin: rapid staccato
					fire_timer = 0.12 / fire_rate_mult()
					hitscan(7.0, 30.0, 0.012)
					if main:
						main.play_sound_at("violin", global_position, -9.0)
				1: # cello: heavy bolt
					fire_timer = 1.05 / fire_rate_mult()
					spawn_projectile(30.0, 46.0, Color(0.95, 0.45, 0.2), 0.2)
					if main:
						main.play_sound_at("heavy", global_position, -5.0)
				2: # brass: cone blast
					fire_timer = 0.85 / fire_rate_mult()
					_brass_cone()
					if main:
						main.play_sound_at("brass", global_position, -5.0)
				3: # timpani: lobbed boom
					fire_timer = 1.2 / fire_rate_mult()
					var p := spawn_projectile(24.0, 40.0, Color(1.0, 0.3, 0.25), 0.2, 0.85, 3.2)
					p.velocity.y += 3.5
					if main:
						main.play_sound_at("heavy", global_position, -6.0)
		"null":
			fire_timer = 0.2 / fire_rate_mult()
			var hit := hitscan(9.0, 30.0, 0.014)
			var ncol = hit.get("collider")
			if ncol and ncol.is_in_group("combatant") and ncol.team != team and ncol is Character:
				var t: Character = ncol
				# The Eraser: drains charge, wipes buffs
				if t.cd1 > 0.0 or t.cd2 > 0.0:
					if t.cd1 >= t.cd2:
						t.cd1 += 1.1
					else:
						t.cd2 += 1.1
				t.ult_charge = maxf(t.ult_charge - 4.0, 0.0)
				t.clear_positive_buffs()
			if main:
				main.play_sound_at("needle", global_position, -10.0)
		"bernard":
			fire_timer = 1.05 / fire_rate_mult()
			swing_t = 1.0
			if main:
				main.play_sound_at("bell", global_position, -3.0)
			await get_tree().create_timer(0.22).timeout
			if state != "alive":
				return
			for e in main.get_enemies_of(team):
				if e.is_alive() and e.global_position.distance_to(global_position) < 2.9:
					var to_e: Vector3 = (e.global_position - global_position)
					to_e.y = 0
					if to_e.length() > 0.1 and facing_dir().dot(to_e.normalized()) > 0.25:
						e.take_damage(55.0, self, e.chest_pos())
						e.on_melee_hit_taken(55.0)
						e.apply_external_push(to_e.normalized() * 5.0 + Vector3(0, 1.5, 0))

func _brass_cone() -> void:
	if main == null:
		return
	var from := muzzle_pos()
	var dir := facing_dir()
	for e in main.get_enemies_of(team):
		if not e.is_alive():
			continue
		var to_e: Vector3 = e.chest_pos() - from
		if to_e.length() < 9.5 and to_e.length() > 0.1 and dir.dot(to_e.normalized()) > 0.82:
			# wall check
			var query := PhysicsRayQueryParameters3D.create(from, e.chest_pos(), 1)
			if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
				e.take_damage(26.0, self, e.chest_pos())
	if main:
		main.spawn_cone_flash(from, dir, data["accent"])

func _vesper_chain(target: CharacterBody3D, _pos: Vector3) -> void:
	# The impact callback also fires for Decoys (combatant group, but not
	# Characters): the decoy takes the direct hit, the chain just fizzles.
	if main == null or not (target is Character):
		return
	var chain_range := 7.5 if has_buff("super") else 5.0
	var chain_dmg := 0.8 if has_buff("super") else 0.6
	var best: Character = null
	var best_d := chain_range
	for e in main.get_enemies_of(team):
		if e != target and e.is_alive() and not e.is_downed():
			var d: float = e.global_position.distance_to(target.global_position)
			if d < best_d:
				best_d = d
				best = e
	if best:
		main.spawn_tracer(target.chest_pos(), best.chest_pos(), Color(0.6, 0.9, 1.0))
		best.take_damage(16.0 * chain_dmg, self, best.chest_pos())

func use_melee() -> void:
	if state != "alive" or melee_timer > 0.0 or carried_by != null:
		return
	melee_timer = 0.55
	if hero_id == "bernard":
		return # his primary IS the melee
	if main == null:
		return
	var dmg := 24.0
	if hero_id == "null" and stored_melee > 0.0:
		dmg += stored_melee * 2.0
		stored_melee = 0.0
	for e in main.get_enemies_of(team):
		if e.is_alive() and e.global_position.distance_to(global_position) < 2.3:
			var to_e: Vector3 = (e.global_position - global_position)
			to_e.y = 0
			if to_e.length() > 0.1 and facing_dir().dot(to_e.normalized()) > 0.3:
				e.take_damage(dmg, self, e.chest_pos())
				if e.hero_id == "null":
					e.on_melee_hit_taken(dmg)
	if main:
		main.play_sound_at("swing", global_position, -8.0)

func on_melee_hit_taken(dmg: float) -> void:
	# Null's Your Knife: while armed, store the hit instead of suffering it fully.
	if hero_id == "null" and knife_armed > 0.0:
		stored_melee = minf(dmg, 60.0)
		knife_armed = 0.0

# ------------------------------------------------------------------ abilities

func use_ability1() -> void:
	if state != "alive" or cd1 > 0.0 or carried_by != null:
		return
	match hero_id:
		"vesper":
			cd1 = data["a1_cd"]
			_tether()
		"gloob":
			cd1 = data["a1_cd"]
			_puddleport()
		"halloway":
			cd1 = data["a1_cd"]
			add_buff("incorporeal", 3.0)
			_start_incorporeal()
		"buttons":
			cd1 = data["a1_cd"]
			_shiny()
		"auntie":
			cd1 = data["a1_cd"]
			if main:
				var pos := ctrl_aim_point
				pos.y = _floor_y_at(pos)
				main.add_updraft(pos, 2.6, 11.0, 8.5, 6.0)
				main.play_sound_at("whoosh", global_position)
		"maestro":
			cd1 = data["a1_cd"]
			add_buff("tempo_active", 6.0)
			if main:
				main.play_sound_at("tempo", global_position)
		"null":
			cd1 = data["a1_cd"]
			add_buff("dead_channel", 6.0)
			_set_model_alpha(0.35)
		"bernard":
			_carry_toggle()
			cd1 = 1.2
	if main:
		main.register_ability_use(self, 1)

func use_ability2() -> void:
	if state != "alive" or cd2 > 0.0 or carried_by != null:
		return
	match hero_id:
		"vesper":
			cd2 = data["a2_cd"]
			add_buff("super", 5.0)
		"gloob":
			cd2 = data["a2_cd"]
			if has_buff("rewrite") and not slam_used_in_ult:
				slam_used_in_ult = true
				scale_model_temporary(2.1, 1.2)
				if main:
					main.aoe_damage(global_position + facing_dir() * 2.0, 4.5, 70.0, self, team, true)
					main.spawn_burst(global_position, Color(0.4, 0.2, 0.7), 22, 6.0)
					main.play_sound_at("boom", global_position)
			elif main:
				main.spawn_decoy(self)
		"halloway":
			cd2 = data["a2_cd"]
			_poltergeist()
		"buttons":
			cd2 = data["a2_cd"]
			_murder()
		"auntie":
			cd2 = data["a2_cd"]
			add_buff("cables_cut", 3.0)
			add_buff("cable_dr", 3.0)
			if is_on_floor():
				velocity.y = 5.0 # hop, then slam down
		"maestro":
			cd2 = data["a2_cd"]
			_encore()
		"null":
			cd2 = data["a2_cd"]
			knife_armed = 6.0
		"bernard":
			cd2 = data["a2_cd"]
			add_buff("stance", 4.0)
			if main:
				main.spawn_stance_wall(self)
	if main:
		main.register_ability_use(self, 2)

func use_ult() -> void:
	if state != "alive" or ult_charge < 100.0 or carried_by != null:
		return
	match hero_id:
		"vesper":
			ult_charge = 0.0
			var p := spawn_projectile(6.5, 0.0, Color(0.85, 0.95, 1.0), 0.55, 0.0, 0.0, 3.6)
			p.is_star = true
			if main:
				main.play_sound_at("star", global_position)
		"gloob":
			ult_charge = 0.0
			slam_used_in_ult = false
			add_buff("rewrite", 8.0)
			if main:
				main.add_puddle(global_position, 9.0, 8.0, team, self)
		"halloway":
			ult_charge = 0.0
			if main:
				main.start_seance(team, 10.0)
				main.play_sound_at("seance", global_position)
		"buttons":
			ult_charge = 0.0
			if main:
				main.add_swarm_zone(ctrl_aim_point, 7.0, 26.0, 4.0, team, self)
				main.play_sound_at("crows", global_position)
		"auntie":
			ult_charge = 0.0
			_junkyard_moon()
		"maestro":
			ult_charge = 0.0
			channel_time = 3.0
			if main:
				main.play_sound_at("crescendo", global_position)
		"null":
			ult_charge = 0.0
			if main:
				main.start_blackout(team, 8.0)
				main.play_sound_at("static", global_position)
		"bernard":
			ult_charge = 0.0
			if main:
				main.last_bell(self)
				main.play_sound_at("bell", global_position, 0.0)
	if main:
		main.register_ability_use(self, 3)

# --- ability implementations ---

func _tether() -> void:
	var from := chest_pos()
	var dir := (ctrl_aim_point - from).normalized()
	var query := PhysicsRayQueryParameters3D.create(from, from + dir * 26.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var anchor: Vector3 = hit.get("position", from + dir * 26.0)
	if main:
		main.spawn_tracer(from, anchor, Color(0.55, 0.88, 1.0), 0.9)
		main.play_sound_at("tether", global_position)
	# ride the tether: fast travel along the line, zapping enemies crossed
	var dist := from.distance_to(anchor)
	var travel := clampf(dist / 20.0, 0.25, 1.3)
	tethering = true
	var tw := create_tween()
	var start := global_position
	var end := anchor - dir * 0.8
	end.y = maxf(end.y, _floor_y_at(end) + 0.1)
	tw.tween_property(self, "global_position", end, travel).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func() -> void: tethering = false)
	if main:
		for e in main.get_enemies_of(team):
			if e.is_alive():
				var d := _segment_distance(e.global_position, start, end)
				if d < 1.3:
					e.take_damage(30.0, self, e.chest_pos())

func _segment_distance(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := 0.0
	if ab.length() > 0.001:
		t = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)

func _floor_y_at(pos: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 8, 0), pos + Vector3(0, -8, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		return hit.position.y
	return pos.y

func _puddleport() -> void:
	if main == null:
		return
	# During The Rewrite, surface anywhere inside the great pool.
	if has_buff("rewrite"):
		for p in main.puddles:
			if p["owner"] == self and p["radius"] > 5.0:
				var c: Vector3 = p["pos"]
				if Vector2(ctrl_aim_point.x - c.x, ctrl_aim_point.z - c.z).length() < p["radius"] - 1.0:
					global_position = Vector3(ctrl_aim_point.x, maxf(_floor_y_at(ctrl_aim_point), c.y) + 0.15, ctrl_aim_point.z)
					velocity = Vector3.ZERO
					main.spawn_burst(global_position, Color(0.45, 0.25, 0.8), 12, 3.5)
					return
	var best: Dictionary = {}
	var best_score := -1.0
	for p in main.puddles:
		if p["owner"] == self:
			var d_aim: float = p["pos"].distance_to(ctrl_aim_point)
			var d_self: float = p["pos"].distance_to(global_position)
			if d_self < 1.8:
				continue
			var score := 100.0 - d_aim
			if has_buff("rewrite"):
				score = 100.0 - d_self * 0.1 - d_aim * 0.5
			if score > best_score:
				best_score = score
				best = p
	if not best.is_empty():
		if main:
			main.spawn_burst(global_position, Color(0.45, 0.25, 0.8), 10, 3.0)
		global_position = best["pos"] + Vector3(0, 0.15, 0)
		velocity = Vector3.ZERO
		if main:
			main.spawn_burst(global_position, Color(0.45, 0.25, 0.8), 10, 3.0)
			main.play_sound_at("splash_ink", global_position)

func _start_incorporeal() -> void:
	collision_layer = 0
	collision_mask = 0
	_set_model_alpha(0.4)

func _end_incorporeal() -> void:
	if state == "dead":
		return
	collision_layer = 2
	collision_mask = 1 | 2
	_set_model_alpha(1.0)

func _set_model_alpha(a: float) -> void:
	if model == null:
		return
	for pair in base_mats:
		var mi: MeshInstance3D = pair[0]
		var mat: StandardMaterial3D = pair[1]
		if a >= 1.0:
			mi.material_override = mat
		else:
			var g := StandardMaterial3D.new()
			g.albedo_color = Color(mat.albedo_color.r, mat.albedo_color.g, mat.albedo_color.b, a)
			g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.roughness = 0.4
			mi.material_override = g

func _poltergeist() -> void:
	if main == null:
		return
	var props := get_tree().get_nodes_in_group("prop")
	var near := 0
	for pr in props:
		if pr.global_position.distance_to(global_position) < 12.0:
			near += 1
			main.animate_prop(pr, ctrl_aim_point)
	var dmg := minf(12.0 * float(near), 65.0)
	if dmg <= 0.0:
		return
	var best: Character = null
	var best_d := 16.0
	for e in main.get_enemies_of(team):
		if e.is_alive() and not e.is_downed():
			var d: float = e.global_position.distance_to(global_position)
			if d < best_d:
				best_d = d
				best = e
	if best:
		best.take_damage(dmg, self, best.chest_pos())
		main.play_sound_at("crash", global_position)

func _shiny() -> void:
	if main == null:
		return
	var best: Character = null
	var best_d := 7.0
	for e in main.get_enemies_of(team):
		if e.is_alive() and not e.is_downed():
			var d: float = e.global_position.distance_to(global_position)
			if d < best_d:
				best_d = d
				best = e
	if best:
		var stolen: float = minf(best.ult_charge, 30.0)
		best.ult_charge -= stolen
		ult_charge = minf(ult_charge + stolen, 100.0)
		cd2 = 0.0 # the stolen charge refreshes Murder — a crow for a crown
		main.spawn_tracer(chest_pos(), best.chest_pos(), Color(1.0, 0.85, 0.3))
		main.play_sound_at("shiny", global_position)

func _murder() -> void:
	if main == null:
		return
	var target: Character = null
	var best_d := 34.0
	for e in main.get_enemies_of(team):
		if e.is_alive() and not e.is_downed():
			var d: float = e.global_position.distance_to(ctrl_aim_point)
			if d < best_d:
				best_d = d
				target = e
	if target:
		main.spawn_crows(self, target, 3)

func _junkyard_moon() -> void:
	if main == null:
		return
	var props := get_tree().get_nodes_in_group("prop")
	for pr in props:
		if pr.global_position.distance_to(global_position) < 14.0:
			main.animate_prop(pr, global_position + Vector3(0, 2.5, 0), true)
	main.play_sound_at("whoosh", global_position)
	await get_tree().create_timer(1.4).timeout
	if state != "alive":
		return
	main.aoe_damage(global_position, 9.0, 55.0, self, team, true)
	main.spawn_burst(global_position, Color(0.9, 0.55, 0.3), 24, 7.0)
	main.play_sound_at("boom", global_position)

func _encore() -> void:
	if main == null:
		return
	var ev: Dictionary = main.last_ability
	if ev.is_empty() or ev.get("caster") == self or Time.get_ticks_msec() - int(ev.get("time", 0)) > 6000:
		cd2 = 4.0 # nothing to encore: partial refund
		return
	if global_position.distance_to(ev["caster"].global_position) > 16.0:
		cd2 = 4.0
		return
	match String(ev.get("kind", "buff")):
		"damage":
			main.aoe_damage(ctrl_aim_point, 3.6, 38.0, self, team)
			main.spawn_burst(ctrl_aim_point, Color(0.85, 0.3, 0.3), 14, 4.0)
		"move":
			global_position += facing_dir() * 8.0
			global_position.y = maxf(global_position.y, _floor_y_at(global_position) + 0.1)
			add_buff("fire_up", 3.0)
		_:
			add_buff("fire_up", 4.0)
			add_shield(30.0, 4.0)
	main.play_sound_at("encore", global_position)

func _carry_toggle() -> void:
	if carrying:
		drop_carry(true)
		return
	if main == null:
		return
	# downed ally first
	for ally in main.get_team(team):
		if ally != self and ally.is_downed() and ally.global_position.distance_to(global_position) < 3.6:
			carrying = ally
			ally.carried_by = self
			main.play_sound_at("lift", global_position)
			return
	# then a hurt living ally (bots consent below 45%)
	for ally in main.get_team(team):
		if ally != self and ally.is_active() and ally.hp < ally.max_hp * 0.45 and ally.global_position.distance_to(global_position) < 3.2:
			carrying = ally
			ally.carried_by = self
			main.play_sound_at("lift", global_position)
			return

func drop_carry(revive_them: bool) -> void:
	if carrying == null:
		return
	var c := carrying
	carrying = null
	c.carried_by = null
	c.global_position = global_position + facing_dir() * 1.2 + Vector3(0, 0.2, 0)
	c.global_position.y = maxf(c.global_position.y, _floor_y_at(c.global_position) + 0.1)
	if c.is_downed() and revive_them:
		c.revive(0.5)
		if main:
			main.on_revived(c, self)

func scale_model_temporary(s: float, dur: float) -> void:
	if model == null:
		return
	var tw := create_tween()
	tw.tween_property(model, "scale", Vector3.ONE * s, 0.25)
	tw.tween_interval(dur)
	tw.tween_property(model, "scale", Vector3.ONE, 0.4)

# ------------------------------------------------------------------ hero tick

func _tick_hero(delta: float) -> void:
	match hero_id:
		"gloob":
			if own_puddle_at(global_position):
				heal(15.0 * delta)
		"auntie":
			# junk regen near battlefield props
			if junk < 12:
				var near_prop := false
				for pr in get_tree().get_nodes_in_group("prop"):
					if pr.global_position.distance_to(global_position) < 4.5:
						near_prop = true
						break
				if near_prop:
					_junk_accum += delta
					if _junk_accum > 2.2:
						_junk_accum = 0.0
						junk += 1
		"vesper":
			if has_buff("super"):
				_trail_accum += delta
				if _trail_accum > 0.3:
					_trail_accum = 0.0
					if main:
						main.add_zap_trail(global_position, team, self)
		"maestro":
			if channel_time > 0.0:
				channel_time -= delta
				ctrl_move_world = Vector3.ZERO
				if channel_time <= 0.0:
					if main:
						main.symphony_blast(self)
		"null":
			if knife_armed > 0.0:
				knife_armed -= delta

var _junk_accum: float = 0.0
var _trail_accum: float = 0.0
