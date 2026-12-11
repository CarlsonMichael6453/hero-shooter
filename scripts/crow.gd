class_name Crow
extends Node3D

## Captain Buttons' crows. Mode "attack": harass one target, pecking it.
## Mode "swarm": purely visual — orbit a point (damage comes from the zone).

var mode: String = "attack"
var target: Node = null # Character being harassed
var orbit_center: Vector3 = Vector3.ZERO
var owner_char: Node = null
var team: int = 0
var life: float = 6.0
var peck_damage: float = 4.0
var _peck_t: float = 0.0
var _phase: float = 0.0
var _orbit: float = 0.0
var _wings: Array = []

func setup(p_owner: Node, p_team: int, p_target: Node, p_mode: String = "attack", center: Vector3 = Vector3.ZERO, p_life: float = 6.0) -> void:
	owner_char = p_owner
	team = p_team
	target = p_target
	mode = p_mode
	orbit_center = center
	life = p_life
	_phase = randf() * TAU
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.1, 0.09, 0.13)
	m.roughness = 0.55
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.32
	body.mesh = sm
	body.material_override = m
	body.scale = Vector3(1, 0.9, 1.3)
	add_child(body)
	var beak_m := StandardMaterial3D.new()
	beak_m.albedo_color = Color(0.95, 0.62, 0.15)
	for sx in [-1.0, 1.0]:
		var wing := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.42, 0.03, 0.2)
		wing.mesh = bm
		wing.material_override = m
		wing.position = Vector3(sx * 0.26, 0.05, 0)
		add_child(wing)
		_wings.append(wing)
	var beak := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.005
	cm.bottom_radius = 0.05
	cm.height = 0.16
	beak.mesh = cm
	beak.material_override = beak_m
	beak.position = Vector3(0, 0.02, -0.22)
	beak.rotation.x = PI / 2
	add_child(beak)

func _process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	_phase += delta * 14.0
	_orbit += delta * 2.4
	for i in range(_wings.size()):
		_wings[i].rotation.z = sin(_phase) * 0.75 * (1.0 if i == 0 else -1.0)
	var anchor := orbit_center
	if mode == "attack":
		if target == null or not is_instance_valid(target) or not target.is_alive() or target.is_downed():
			queue_free()
			return
		anchor = target.global_position + Vector3(0, target.data["height"] + 0.5, 0)
	var orbit_r := 1.15 if mode == "attack" else 3.5 + sin(_orbit * 0.7) * 1.5
	var orbit_h := 0.35 * sin(_orbit * 1.7)
	var desired := anchor + Vector3(cos(_orbit + _phase * 0.05), orbit_h, sin(_orbit + _phase * 0.05)) * orbit_r
	global_position = global_position.lerp(desired, minf(delta * 7.0, 1.0))
	look_at(anchor + Vector3(0, -0.2, 0), Vector3.UP)
	if mode == "attack":
		_peck_t -= delta
		if _peck_t <= 0.0 and global_position.distance_to(anchor) < 2.2:
			_peck_t = 0.85
			target.take_damage(peck_damage, owner_char, target.chest_pos())
