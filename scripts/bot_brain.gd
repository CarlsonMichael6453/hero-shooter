class_name BotBrain
extends Node

## Bot driver for a Character: writes the same ctrl_* variables the player's
## input writes. Thinks at ~8 Hz (targets, paths, abilities), steers every
## physics frame. Role-flavoured: Bernard shepherds his team, Null takes the
## flank routes, flyers hold altitude.

var c: Character
var main: Node
var skill: float = 0.4 # aim error scale (metres of wobble)
var think_t: float = 0.0
var target: Node = null # Character or Decoy
var target_visible: bool = false
var path: Array = []
var path_i: int = 0
var goal_node: int = -1
var strafe_sign: float = 1.0
var strafe_t: float = 0.0
var stuck_t: float = 0.0
var last_pos: Vector3 = Vector3.ZERO
var jump_pulse: float = 0.0
var aim_wobble: Vector3 = Vector3.ZERO
var wobble_t: float = 0.0

func _ready() -> void:
	c = get_parent() as Character
	main = get_tree().get_first_node_in_group("main")
	skill = randf_range(0.25, 0.55)
	last_pos = c.global_position

func _physics_process(delta: float) -> void:
	if c.state != "alive" or c.carried_by != null:
		c.ctrl_move_world = Vector3.ZERO
		c.ctrl_fire = false
		return
	think_t -= delta
	if think_t <= 0.0:
		think_t = 0.12
		_think()
	_steer(delta)

func _los(a: Vector3, b: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(a, b, 1)
	return c.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _perception() -> float:
	var p := 46.0
	if main and main.blackout_against(c.team):
		p *= 0.45
	return p

func _acquire_target() -> void:
	var best: Node = null
	var best_d := _perception()
	var my_pos := c.global_position
	var candidates: Array = []
	if main:
		candidates.append_array(main.get_enemies_of(c.team))
	for d in get_tree().get_nodes_in_group("combatant"):
		if d is Decoy and d.team != c.team and d.is_alive():
			candidates.append(d)
	for e in candidates:
		if not e.is_alive() or e.is_downed():
			continue
		if e is Character and e.carried_by != null:
			continue
		var dist: float = my_pos.distance_to(e.global_position)
		var limit := best_d
		if e is Character:
			if e.has_buff("dead_channel") and dist > 6.0:
				continue
			if e.hero_id == "halloway":
				limit = minf(limit, 30.0) # she's hard to notice
			if e.in_water:
				limit *= 1.25 # splashing is loud
		if dist < limit and _los(c.chest_pos(), e.chest_pos()):
			best = e
			best_d = dist
	# finish a downed enemy if nothing standing is available and it's close
	if best == null and main:
		for e in main.get_enemies_of(c.team):
			if e.is_downed() and my_pos.distance_to(e.global_position) < 11.0 and _los(c.chest_pos(), e.chest_pos()):
				best = e
	target = best
	target_visible = best != null

func _nearest_node_idx(pos: Vector3, tag: String = "") -> int:
	if main == null:
		return -1
	var best := -1
	var best_d := 1e9
	for i in range(main.nav_nodes.size()):
		if tag != "" and not main.nav_tags[i].has(tag):
			continue
		if not c.data["can_fly"] and main.nav_tags[i].has("fly"):
			continue
		var d: float = pos.distance_to(main.nav_nodes[i])
		if d < best_d:
			best_d = d
			best = i
	return best

func _set_goal(pos: Vector3, tag: String = "") -> void:
	var gi := _nearest_node_idx(pos, tag)
	if gi == goal_node and not path.is_empty():
		return
	goal_node = gi
	var si := _nearest_node_idx(c.global_position)
	if si >= 0 and gi >= 0 and main:
		path = main.find_path(si, gi)
		path_i = 0

func _think() -> void:
	_acquire_target()
	# --- goal selection when not in direct combat ---
	if not target_visible:
		var goal_pos := Vector3.ZERO
		var tag := ""
		# revive a downed ally?
		var downed_ally: Character = null
		if main:
			for a in main.get_team(c.team):
				if a.is_downed() and a.carried_by == null:
					var dd: float = c.global_position.distance_to(a.global_position)
					var reach := 15.0 if c.hero_id == "bernard" else 11.0
					if dd < reach:
						var enemy_near := false
						for e in main.get_enemies_of(c.team):
							if e.is_active() and e.global_position.distance_to(a.global_position) < 9.0:
								enemy_near = true
						if not enemy_near:
							downed_ally = a
		if downed_ally:
			goal_pos = downed_ally.global_position
		elif c.hp < c.max_hp * 0.25 and c.hero_id != "bernard" and c.hero_id != "gloob":
			# fall back toward our Bernard or spawn
			var bern: Character = null
			if main:
				for a in main.get_team(c.team):
					if a.hero_id == "bernard" and a.is_active():
						bern = a
			goal_pos = bern.global_position if bern else main.spawn_point(c.team)
		elif main:
			# advance toward the enemy half / their centroid
			var centroid := Vector3.ZERO
			var n := 0
			for e in main.get_enemies_of(c.team):
				if e.is_alive():
					centroid += e.global_position
					n += 1
			if n > 0:
				centroid /= float(n)
				goal_pos = centroid
				if c.hero_id == "null":
					tag = "flank"
			else:
				goal_pos = Vector3(0, 0, 0)
		_set_goal(goal_pos, tag)
	_use_abilities()

func _use_abilities() -> void:
	if main == null:
		return
	var enemies: Array = main.get_enemies_of(c.team)
	var live_enemies: Array = []
	for e in enemies:
		if e.is_active():
			live_enemies.append(e)
	var nearest_e: Character = null
	var nearest_d := 1e9
	for e in live_enemies:
		var d: float = c.global_position.distance_to(e.global_position)
		if d < nearest_d:
			nearest_d = d
			nearest_e = e
	var allies_near := 0
	for a in main.get_team(c.team):
		if a != c and a.is_active() and c.global_position.distance_to(a.global_position) < 11.0:
			allies_near += 1
	match c.hero_id:
		"vesper":
			if target_visible and nearest_e:
				c.ctrl_aim_point = nearest_e.chest_pos()
				if nearest_d > 13.0 and nearest_d < 26.0 and c.cd1 <= 0.0:
					c.use_ability1()
				if nearest_d < 11.0 and c.cd2 <= 0.0:
					c.use_ability2()
				if c.ult_charge >= 100.0 and (live_enemies.size() >= 2 and nearest_d < 12.0 or nearest_e.hp < 70.0):
					c.use_ult()
		"gloob":
			if c.hp < c.max_hp * 0.35 and c.cd1 <= 0.0:
				c.ctrl_aim_point = c.global_position - c.facing_dir() * 10.0
				c.use_ability1() # puddleport away
			elif target_visible and nearest_d > 15.0 and c.cd1 <= 0.0:
				c.ctrl_aim_point = nearest_e.chest_pos()
				c.use_ability1()
			if nearest_d < 14.0 and c.cd2 <= 0.0:
				c.use_ability2()
			if c.ult_charge >= 100.0 and nearest_d < 9.0:
				c.use_ult()
		"halloway":
			if (c.hp < c.max_hp * 0.4 or nearest_d < 6.0) and c.cd1 <= 0.0:
				c.use_ability1()
			if nearest_d < 13.0 and c.cd2 <= 0.0:
				c.ctrl_aim_point = nearest_e.chest_pos()
				c.use_ability2()
			if c.ult_charge >= 100.0 and main.time_since_team_death(c.team) < 14.0:
				c.use_ult()
		"buttons":
			if target_visible:
				c.ctrl_aim_point = target.chest_pos()
				if nearest_d < 6.5 and c.cd1 <= 0.0:
					c.use_ability1()
				if nearest_d < 32.0 and c.cd2 <= 0.0:
					c.use_ability2()
				if c.ult_charge >= 100.0 and nearest_d < 14.0:
					c.use_ult()
		"auntie":
			if target_visible:
				c.ctrl_aim_point = target.chest_pos()
				if nearest_e and nearest_e.global_position.y > c.global_position.y + 2.5 and c.cd1 <= 0.0:
					c.use_ability1()
				if c.global_position.y - (nearest_e.global_position.y if nearest_e else 0.0) > 3.0 and nearest_d < 6.0 and c.cd2 <= 0.0:
					c.use_ability2()
				if c.ult_charge >= 100.0 and nearest_d < 8.0:
					c.use_ult()
		"maestro":
			# stance-dance the instruments by range
			if nearest_d > 18.0:
				c.maestro_mode = 1
			elif nearest_d < 8.5:
				c.maestro_mode = 2
			elif live_enemies.size() >= 3 and nearest_d < 16.0:
				c.maestro_mode = 3
			else:
				c.maestro_mode = 0
			if (allies_near > 0 or nearest_d < 9.0) and c.cd1 <= 0.0:
				c.use_ability1()
			if c.cd2 <= 0.0 and not main.last_ability.is_empty():
				c.use_ability2()
			if c.ult_charge >= 100.0 and nearest_d < 10.0 and live_enemies.size() >= 2:
				c.use_ult()
		"null":
			if target_visible and nearest_d > 9.0 and nearest_d < 19.0 and c.cd1 <= 0.0:
				c.use_ability1() # vanish for the approach
			if nearest_d < 4.5 and c.cd2 <= 0.0:
				c.use_ability2()
			if c.ult_charge >= 100.0 and allies_near >= 1 and live_enemies.size() >= 3:
				c.use_ult()
		"bernard":
			var downed_ally: Character = null
			for a in main.get_team(c.team):
				if a.is_downed() and c.global_position.distance_to(a.global_position) < 3.6:
					downed_ally = a
			if downed_ally and c.cd1 <= 0.0:
				c.use_ability1()
			if nearest_d < 5.5 and allies_near > 0 and c.cd2 <= 0.0:
				c.ctrl_aim_point = nearest_e.chest_pos()
				c.use_ability2()
			if c.ult_charge >= 100.0 and (allies_near >= 2 or c.hp < c.max_hp * 0.6):
				c.use_ult()

func _steer(delta: float) -> void:
	strafe_t -= delta
	if strafe_t <= 0.0:
		strafe_t = randf_range(1.0, 2.4)
		strafe_sign = 1.0 if randf() < 0.5 else -1.0
	wobble_t -= delta
	if wobble_t <= 0.0:
		wobble_t = 0.14
		var err := skill * (2.3 if main and main.blackout_against(c.team) else 1.0)
		aim_wobble = Vector3(randf_range(-err, err), randf_range(-err, err) * 0.5, randf_range(-err, err))
	var move := Vector3.ZERO
	var my_pos := c.global_position
	if c.channel_time > 0.0:
		c.ctrl_move_world = Vector3.ZERO
		c.ctrl_fire = false
		return
	if target_visible and is_instance_valid(target):
		var tp: Vector3 = target.global_position
		c.ctrl_aim_point = target.chest_pos() + aim_wobble
		c.has_aim = true
		var to_t := tp - my_pos
		to_t.y = 0
		var dist := to_t.length()
		var pref: float = c.data["preferred_range"]
		var dir := to_t.normalized() if dist > 0.01 else Vector3.ZERO
		if c.hero_id == "bernard":
			move = dir # the Bell does not do "range"
		elif dist > pref + 2.0:
			move = dir
		elif dist < pref - 2.5:
			move = -dir * 0.8
		var strafe := Vector3(-dir.z, 0, dir.x) * strafe_sign
		move += strafe * (0.55 if c.hero_id != "bernard" else 0.1)
		# firing discipline
		var range_ok := dist < 30.0
		if c.hero_id == "bernard":
			range_ok = dist < 2.9
		elif c.hero_id == "buttons":
			range_ok = dist < 20.0
		elif c.hero_id == "maestro" and c.maestro_mode == 2:
			range_ok = dist < 9.5
		var facing_dot := 0.0
		if dist > 0.01:
			facing_dot = c.facing_dir().dot(dir)
		c.ctrl_fire = range_ok and facing_dot > 0.55 and _los(c.chest_pos(), target.chest_pos())
		if c.hero_id == "null" and dist < 2.4:
			c.use_melee()
	else:
		c.ctrl_fire = false
		# follow path
		if path_i < path.size() and main:
			var wp: Vector3 = main.nav_nodes[path[path_i]]
			var to_wp := wp - my_pos
			to_wp.y = 0
			if to_wp.length() < 1.7:
				path_i += 1
			else:
				move = to_wp.normalized()
				c.ctrl_aim_point = my_pos + move * 8.0 + Vector3(0, 1.2, 0)
				c.has_aim = true
		elif goal_node >= 0 and main:
			var wp2: Vector3 = main.nav_nodes[goal_node]
			var to_g := wp2 - my_pos
			to_g.y = 0
			if to_g.length() > 2.0:
				move = to_g.normalized()
	# Bernard shepherds: drift toward the team's centre of mass when idle-ish
	if c.hero_id == "bernard" and not target_visible and main:
		var centroid := Vector3.ZERO
		var n := 0
		for a in main.get_team(c.team):
			if a != c and a.is_active():
				centroid += a.global_position
				n += 1
		if n > 0:
			centroid /= float(n)
			if my_pos.distance_to(centroid) > 7.0:
				_set_goal(centroid)
	# stuck detection → jump
	if move.length() > 0.2:
		if my_pos.distance_to(last_pos) < 0.25:
			stuck_t += delta
		else:
			stuck_t = 0.0
		if stuck_t > 1.1:
			jump_pulse = 0.3
			stuck_t = 0.0
			path = []
			goal_node = -1
	last_pos = my_pos
	jump_pulse = maxf(jump_pulse - delta, 0.0)
	c.ctrl_jump = jump_pulse > 0.0
	# flyers: altitude keeping
	if c.data["can_fly"]:
		var ground_y := _ground_below()
		var want_y := ground_y + (5.2 if c.hero_id == "buttons" else 4.2)
		if target_visible and is_instance_valid(target):
			want_y = maxf(want_y, target.global_position.y + 1.5)
		c.ctrl_jump = my_pos.y < want_y - 0.5
		c.ctrl_crouch = my_pos.y > want_y + 0.8
	c.ctrl_move_world = move

func _ground_below() -> float:
	var query := PhysicsRayQueryParameters3D.create(c.global_position + Vector3(0, 1, 0), c.global_position + Vector3(0, -30, 0), 1)
	var hit: Dictionary = c.get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		return hit.position.y
	return 0.0
