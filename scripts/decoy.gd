class_name Decoy
extends CharacterBody3D

## Gloob's Ink Double: a 1-HP-ish copy that runs forward and soaks attention.
## Duck-types the parts of Character that combat code touches (team,
## take_damage, is_alive, chest_pos) and sits in the "combatant" group so
## projectiles and bot targeting can find it.

var hero_id: String = "decoy"
var team: int = 0
var hp: float = 10.0
var owner_char: Node = null
var run_dir: Vector3 = Vector3.FORWARD
var life: float = 6.0
var _t: float = 0.0

func setup(p_owner: Node, p_team: int, dir: Vector3) -> void:
	owner_char = p_owner
	team = p_team
	run_dir = dir
	run_dir.y = 0
	run_dir = run_dir.normalized()
	collision_layer = 2
	collision_mask = 1
	var cap := CollisionShape3D.new()
	var cs := CapsuleShape3D.new()
	cs.radius = 0.45
	cs.height = 1.1
	cap.shape = cs
	cap.position.y = 0.55
	add_child(cap)
	add_to_group("combatant")
	var model := Node3D.new()
	add_child(model)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.06, 0.05, 0.11)
	m.roughness = 0.15
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 14
	sm.rings = 10
	body.mesh = sm
	body.material_override = m
	body.position.y = 0.5
	body.scale = Vector3(1, 0.85, 1)
	model.add_child(body)
	var eye_m := StandardMaterial3D.new()
	eye_m.albedo_color = Color(0.95, 0.95, 1.0)
	eye_m.emission_enabled = true
	eye_m.emission = Color(0.9, 0.9, 1.0)
	eye_m.emission_energy_multiplier = 0.4
	for sx in [-0.16, 0.16]:
		var eye := MeshInstance3D.new()
		var es := SphereMesh.new()
		es.radius = 0.09
		es.height = 0.18
		eye.mesh = es
		eye.material_override = eye_m
		eye.position = Vector3(sx, 0.68, -0.4)
		model.add_child(eye)
	rotation.y = atan2(-run_dir.x, -run_dir.z)

func is_alive() -> bool:
	return hp > 0.0

func is_downed() -> bool:
	return false

func is_active() -> bool:
	return false

func chest_pos() -> Vector3:
	return global_position + Vector3(0, 0.7, 0)

func take_damage(dmg: float, attacker: Node, _pos: Vector3) -> void:
	hp -= dmg
	if attacker and attacker.has_method("on_dealt_damage"):
		attacker.on_dealt_damage(dmg, self)
	if hp <= 0.0:
		var main = get_tree().get_first_node_in_group("main")
		if main and main.has_method("spawn_burst"):
			main.spawn_burst(global_position + Vector3(0, 0.5, 0), Color(0.4, 0.25, 0.75), 10, 3.0)
		queue_free()

func _physics_process(delta: float) -> void:
	_t += delta
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	velocity.x = run_dir.x * 5.2
	velocity.z = run_dir.z * 5.2
	if not is_on_floor():
		velocity.y -= 20.0 * delta
	else:
		velocity.y = -0.5
	move_and_slide()
	if get_slide_collision_count() > 0:
		# bumped into a wall: slide along it
		run_dir = run_dir.rotated(Vector3.UP, 0.7)
		rotation.y = atan2(-run_dir.x, -run_dir.z)
	scale = Vector3.ONE * (1.0 + sin(_t * 9.0) * 0.04)
