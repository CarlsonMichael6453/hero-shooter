class_name Projectile
extends Node3D

## A code-driven projectile: moves in physics steps, raycasting each step so
## fast bolts never tunnel. Supports gravity (timpani), AoE on impact
## (Star in a Jar handled separately via `is_star`), and puddle drops (Gloob).

var velocity: Vector3 = Vector3.ZERO
var gravity_scale: float = 0.0
var damage: float = 10.0
var owner_char: Node = null # Character
var team: int = 0
var life: float = 3.0
var aoe_radius: float = 0.0
var is_star: bool = false # Vesper ult: pulls enemies, detonates at end of life
var leaves_puddle: bool = false # Gloob gobs
var on_hit_callback: Callable = Callable() # (target_char, hit_pos)

var _mesh: MeshInstance3D
var _age: float = 0.0

func setup(p_owner: Node, p_team: int, mat: Material, radius: float = 0.12) -> void:
	owner_char = p_owner
	team = p_team
	_mesh = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	_mesh.mesh = sm
	_mesh.material_override = mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	var light := OmniLight3D.new()
	light.light_color = Color(0.6, 0.85, 1.0)
	light.light_energy = 1.2
	light.omni_range = 2.5
	add_child(light)

func _physics_process(delta: float) -> void:
	_age += delta
	if is_star:
		_star_tick(delta)
	if _age >= life:
		_expire()
		return
	velocity.y -= 20.0 * gravity_scale * delta
	var from := global_position
	var to := from + velocity * delta
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | 2)
	if owner_char:
		query.exclude = [owner_char.get_rid()]
	var hit := space.intersect_ray(query)
	if hit:
		global_position = hit.position
		_impact(hit)
		return
	global_position = to

func _star_tick(delta: float) -> void:
	# Pull enemies toward the star.
	var chars: Array = get_tree().get_nodes_in_group("combatant")
	for c in chars:
		if c.team != team and c.is_alive():
			var d: float = c.global_position.distance_to(global_position)
			if d < 9.0 and d > 0.6:
				var dir: Vector3 = (global_position - c.global_position).normalized()
				c.apply_external_push(dir * 26.0 * delta)

func _expire() -> void:
	if is_star:
		_detonate()
	if leaves_puddle and owner_char:
		owner_char.spawn_puddle(global_position, 4.5, 1.6)
	queue_free()

func _detonate() -> void:
	var main = get_tree().current_scene
	if main and main.has_method("aoe_damage"):
		main.aoe_damage(global_position, 6.0, 90.0, owner_char, team)
	if main and main.has_method("spawn_burst"):
		main.spawn_burst(global_position, Color(0.7, 0.9, 1.0), 26, 6.0)

func _impact(hit: Dictionary) -> void:
	var collider = hit.collider
	if aoe_radius > 0.0:
		var main = get_tree().current_scene
		if main and main.has_method("aoe_damage"):
			main.aoe_damage(global_position, aoe_radius, damage, owner_char, team)
		if main and main.has_method("spawn_burst"):
			main.spawn_burst(global_position, Color(1.0, 0.6, 0.25), 14, 4.0)
		queue_free()
		return
	if collider and collider.is_in_group("combatant") and collider.team != team:
		collider.take_damage(damage, owner_char, global_position)
		if on_hit_callback.is_valid():
			on_hit_callback.call(collider, global_position)
	if leaves_puddle and owner_char:
		owner_char.spawn_puddle(global_position, 4.5, 1.6)
	queue_free()
