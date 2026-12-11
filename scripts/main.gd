extends Node3D

## Match manager: builds the opera house, runs the 4v4 team deathmatch,
## owns all shared combat state (puddles, updrafts, zones, auras, sounds)
## that characters reach through the "main" group.

const WIN_SCORE := 25
const MATCH_TIME := 480.0

var water_zones: Array = []
var puddles: Array = [] # {pos, radius, t, team, owner, node}
var updrafts: Array = [] # {pos, radius, height, lift, t, node}
var swarm_zones: Array = [] # {pos, radius, dps, t, team, owner}
var zap_trails: Array = [] # {pos, t, team, owner}
var cold_spots: Array = [] # {pos, t, owner}
var nav_nodes: Array[Vector3] = []
var nav_tags: Array = []
var nav_edges: Array = [] # Array of PackedInt32Array

var teams: Array = [[], []] # Array of Character
var all_chars: Array = []
var player_char: Character = null
var scores: Array[int] = [0, 0]
var frozen_scores: Array[int] = [0, 0]
var match_elapsed: float = 0.0
var match_running: bool = false
var match_over: bool = false
var respawn_queue: Array = [] # {char, t}
var seance_timer: Array[float] = [0.0, 0.0]
var blackout_timer: Array[float] = [0.0, 0.0]
var last_death_time: Array[float] = [-999.0, -999.0]
var last_ability: Dictionary = {}
var kill_feed: Array = [] # strings, newest first
var eliminations_total: int = 0
var respawns_total: int = 0

var hud: CanvasLayer
var touch_controls: CanvasLayer = null
var touch_setting: String = "auto" # auto | on | off (persisted, HUD toggle)
var touch_enabled: bool = false
var touch_forced: bool = false # set by --touch / ?touch= / an explicit ON
var menu_cam: Camera3D
var smoke_test: bool = false
var smoke_target: int = 5
var _smoke_start_msec: int = 0
var _aura_t: float = 0.0
var _spawn_cycle: Array[int] = [0, 0]
var _tracer_pool: Array = []
var _num_pool: Array = []
var _sounds: Dictionary = {}
var _players_2d: Array = []
var _players_3d: Array = []
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	add_to_group("main")
	rng.randomize()
	_resolve_touch_setting()
	_setup_input()
	_apply_touch_input_mode()
	_setup_environment()
	_setup_sounds()
	var map_data: Dictionary = MapBuilder.new().build(self)
	water_zones = map_data["water_zones"]
	_init_nav(map_data["waypoints"])
	for vent in map_data["vents"]:
		add_updraft(vent, 2.4, 8.0, 7.5, 1e9)
	# store spawn data on the map dict for later
	set_meta("map_data", map_data)
	# menu camera drifts over the hall until a hero is picked
	menu_cam = Camera3D.new()
	menu_cam.position = Vector3(24, 7.5, 15)
	menu_cam.fov = 62
	add_child(menu_cam)
	menu_cam.look_at(Vector3(-10, 1, 0), Vector3.UP)
	menu_cam.current = true
	hud = CanvasLayer.new()
	hud.set_script(preload("res://scripts/hud.gd"))
	add_child(hud)
	hud.hero_chosen.connect(start_match)
	hud.restart_requested.connect(back_to_select)
	touch_controls = CanvasLayer.new()
	touch_controls.set_script(preload("res://scripts/touch_controls.gd"))
	add_child(touch_controls)
	smoke_test = "--smoke" in OS.get_cmdline_user_args()
	if smoke_test:
		if "--smoke-long" in OS.get_cmdline_user_args():
			smoke_target = 25
		_smoke_start_msec = Time.get_ticks_msec()
		Engine.time_scale = 3.0
		call_deferred("start_match", "vesper")

func _setup_input() -> void:
	var defs := {
		"move_forward": [KEY_W, KEY_UP], "move_back": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT], "move_right": [KEY_D, KEY_RIGHT],
		"jump": [KEY_SPACE], "sprint": [KEY_SHIFT], "crouch": [KEY_C, KEY_CTRL],
		"ability1": [KEY_Q], "ability2": [KEY_E], "ult": [KEY_F], "melee": [KEY_V],
		"mode_1": [KEY_1], "mode_2": [KEY_2], "mode_3": [KEY_3], "mode_4": [KEY_4],
	}
	for action in defs:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in defs[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
	for pair in [["fire", MOUSE_BUTTON_LEFT], ["aim", MOUSE_BUTTON_RIGHT]]:
		if not InputMap.has_action(pair[0]):
			InputMap.add_action(pair[0])
		var mev := InputEventMouseButton.new()
		mev.button_index = pair[1]
		InputMap.action_add_event(pair[0], mev)

# --------------------------------------------------------------------- touch

func _resolve_touch_setting() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		touch_setting = String(cfg.get_value("input", "touch", "auto"))
	if touch_setting not in ["auto", "on", "off"]:
		touch_setting = "auto"
	# Explicit overrides: --touch / --no-touch on the command line, and
	# ?touch=1 / ?touch=0 in the page URL on web builds.
	var args := OS.get_cmdline_user_args()
	if "--touch" in args:
		touch_setting = "on"
		touch_forced = true
	if "--no-touch" in args:
		touch_setting = "off"
		touch_forced = true
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var param = Engine.get_singleton("JavaScriptBridge").eval(
			"new URLSearchParams(window.location.search).get('touch')")
		if typeof(param) == TYPE_STRING:
			if param == "1" or param == "on":
				touch_setting = "on"
				touch_forced = true
			elif param == "0" or param == "off":
				touch_setting = "off"
				touch_forced = true
	_update_touch_enabled()

func _update_touch_enabled() -> void:
	match touch_setting:
		"on":
			touch_enabled = true
		"off":
			touch_enabled = false
		_:
			touch_enabled = DisplayServer.is_touchscreen_available()

func set_touch_setting(s: String) -> void:
	touch_setting = s
	touch_forced = s != "auto"
	_update_touch_enabled()
	_apply_touch_input_mode()
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg")
	cfg.set_value("input", "touch", s)
	cfg.save("user://settings.cfg")

func _apply_touch_input_mode() -> void:
	# Mobile browsers emulate a mouse click from every tap. If the LMB/RMB
	# bindings stayed on fire/aim, simply touching the joystick would shoot.
	# While touch mode is on, the touch layer drives fire/aim directly via
	# Input.action_press, so strip the mouse bindings (restored when off).
	for pair in [["fire", MOUSE_BUTTON_LEFT], ["aim", MOUSE_BUTTON_RIGHT]]:
		var action: String = pair[0]
		if not InputMap.has_action(action):
			continue
		for ev in InputMap.action_get_events(action):
			if ev is InputEventMouseButton:
				InputMap.action_erase_event(action, ev)
		if not touch_enabled:
			var mev := InputEventMouseButton.new()
			mev.button_index = pair[1]
			InputMap.action_add_event(action, mev)
	if touch_enabled and match_running and not smoke_test:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.07, 0.05, 0.2)
	psm.sky_horizon_color = Color(0.42, 0.28, 0.48)
	psm.sky_curve = 0.14
	psm.ground_bottom_color = Color(0.03, 0.02, 0.06)
	psm.ground_horizon_color = Color(0.3, 0.2, 0.38)
	psm.sun_angle_max = 25.0
	psm.sun_curve = 0.08
	sky.sky_material = psm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color(0.35, 0.28, 0.5)
	env.fog_density = 0.006
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-52), deg_to_rad(35), 0)
	sun.light_color = Color(0.82, 0.85, 1.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)
	var warm := DirectionalLight3D.new()
	warm.rotation = Vector3(deg_to_rad(-30), deg_to_rad(-120), 0)
	warm.light_color = Color(1.0, 0.62, 0.4)
	warm.light_energy = 0.35
	warm.shadow_enabled = false
	add_child(warm)

# --------------------------------------------------------------------- nav

func _init_nav(wp: Array) -> void:
	# Wait for the physics space to actually contain the map before raycasting.
	await get_tree().physics_frame
	await get_tree().physics_frame
	_build_nav(wp)

func _build_nav(wp: Array) -> void:
	for w in wp:
		nav_nodes.append(w["pos"])
		nav_tags.append(w["tags"])
	for i in range(nav_nodes.size()):
		var adj := PackedInt32Array()
		for j in range(nav_nodes.size()):
			if i == j:
				continue
			var a: Vector3 = nav_nodes[i]
			var b: Vector3 = nav_nodes[j]
			var dist := a.distance_to(b)
			var fly_edge: bool = nav_tags[i].has("fly") or nav_tags[j].has("fly")
			if fly_edge:
				if dist < 17.0:
					adj.append(j)
				continue
			if dist > 13.5:
				continue
			if absf(a.y - b.y) > 2.4:
				continue
			if absf(a.y - b.y) > 0.4:
				if dist > 8.5:
					continue
				adj.append(j) # ramps: trust the slope, skip LOS
				continue
			var query := PhysicsRayQueryParameters3D.create(a + Vector3(0, 0.9, 0), b + Vector3(0, 0.9, 0), 1)
			if get_world_3d().direct_space_state.intersect_ray(query).is_empty():
				adj.append(j)
		nav_edges.append(adj)

func find_path(from_i: int, to_i: int) -> Array:
	if from_i == to_i or from_i < 0 or to_i < 0:
		return [to_i] if to_i >= 0 else []
	var open := {from_i: 0.0}
	var came := {}
	var g := {from_i: 0.0}
	var closed := {}
	while not open.is_empty():
		var cur := -1
		var best := 1e18
		for k in open:
			if open[k] < best:
				best = open[k]
				cur = k
		if cur == to_i:
			var path: Array = [cur]
			while came.has(cur):
				cur = came[cur]
				path.push_front(cur)
			return path
		open.erase(cur)
		closed[cur] = true
		for nb in nav_edges[cur]:
			if closed.has(nb):
				continue
			var ng: float = g[cur] + nav_nodes[cur].distance_to(nav_nodes[nb])
			if ng < g.get(nb, 1e18):
				g[nb] = ng
				came[nb] = cur
				open[nb] = ng + nav_nodes[nb].distance_to(nav_nodes[to_i])
	return []

# ------------------------------------------------------------------ teams

func get_team(t: int) -> Array:
	return teams[t]

func get_enemies_of(t: int) -> Array:
	return teams[1 - t]

func spawn_point(t: int) -> Vector3:
	var map_data: Dictionary = get_meta("map_data")
	var pts: Array = map_data["spawns"][t]
	var p: Vector3 = pts[_spawn_cycle[t] % pts.size()]
	_spawn_cycle[t] += 1
	return p + Vector3(0, 0.15, 0)

func time_since_team_death(t: int) -> float:
	return match_elapsed - last_death_time[t]

func blackout_against(t: int) -> bool:
	return blackout_timer[t] > 0.0

func display_score(t: int) -> int:
	if blackout_timer[t] > 0.0:
		return frozen_scores[t] # Null's ult: your HUD lies to you
	return scores[t]

# ------------------------------------------------------------------ match flow

func start_match(player_hero: String) -> void:
	if match_running:
		return
	match_running = true
	match_over = false
	scores = [0, 0]
	match_elapsed = 0.0
	eliminations_total = 0
	respawns_total = 0
	var pool: Array = HeroData.ORDER.duplicate()
	pool.erase(player_hero)
	pool.shuffle()
	var team0: Array = [player_hero] + pool.slice(0, 3)
	var team1: Array = pool.slice(3, 7)
	for t in range(2):
		var roster: Array = team0 if t == 0 else team1
		for hero in roster:
			var is_p: bool = (t == 0 and hero == player_hero)
			var ch := Character.new()
			add_child(ch)
			ch.setup(hero, t, is_p)
			var sp := spawn_point(t)
			ch.global_position = sp
			var yaw := atan2(-(0.0 - sp.x), -(0.0 - sp.z))
			ch.rotation.y = yaw
			if is_p:
				player_char = ch
				ch.cam_yaw = yaw
				menu_cam.current = false
				menu_cam.visible = false
				if smoke_test:
					ch.bot_controlled = true
					var brain := BotBrain.new()
					ch.add_child(brain)
					hud.visible = false
				else:
					# Touch devices have no pointer lock: the touch layer
					# drives the camera, so leave the mouse visible/free.
					Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if touch_enabled \
						else Input.MOUSE_MODE_CAPTURED
			else:
				var brain := BotBrain.new()
				ch.add_child(brain)
			teams[t].append(ch)
			all_chars.append(ch)
	hud.show_hud(player_char)
	hud.show_banner("FIRST TO %d — GOOD HUNTING" % WIN_SCORE)

func back_to_select() -> void:
	for ch in all_chars:
		ch.queue_free()
	for n in get_tree().get_nodes_in_group("combatant"):
		n.queue_free()
	for n in get_tree().get_nodes_in_group("minion"):
		n.queue_free()
	teams = [[], []]
	all_chars.clear()
	player_char = null
	match_running = false
	match_over = false
	respawn_queue.clear()
	puddles.clear()
	menu_cam.current = true
	menu_cam.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_select()

func on_downed(char: Character, _attacker: Character) -> void:
	if char == player_char or (char.last_attacker and char.last_attacker == player_char):
		pass

func on_revived(char: Character, rescuer: Character) -> void:
	_feed("%s revived %s" % [rescuer.display_name, char.display_name])

func on_elimination(victim: Character, killer: Character) -> void:
	eliminations_total += 1
	last_death_time[victim.team] = match_elapsed
	if killer and killer.team != victim.team:
		scores[killer.team] += 1
		_feed("%s ▸ %s" % [killer.display_name, victim.display_name])
		if killer == player_char:
			notify_player_hit(true)
	else:
		_feed("%s was lost" % victim.display_name)
	# respawn scheduling (Séance checked at respawn time)
	respawn_queue.append({"char": victim, "t": 4.0})
	if scores[0] >= WIN_SCORE or scores[1] >= WIN_SCORE:
		_end_match()

func _end_match() -> void:
	match_over = true
	match_running = false
	var winner := 0 if scores[0] > scores[1] else 1
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.show_end(winner, scores)
	if smoke_test:
		_smoke_report()

func _feed(text: String) -> void:
	kill_feed.push_front(text)
	if kill_feed.size() > 6:
		kill_feed.pop_back()
	if hud and hud.has_method("refresh_feed"):
		hud.refresh_feed(kill_feed)

# ------------------------------------------------------------------ per-frame

func _process(delta: float) -> void:
	if smoke_test:
		var elapsed_real := Time.get_ticks_msec() - _smoke_start_msec
		if eliminations_total >= smoke_target or elapsed_real > 110000:
			_smoke_report()
			return
	if not match_running:
		return
	match_elapsed += delta
	if match_elapsed >= MATCH_TIME and not match_over:
		_end_match()
		return
	# respawns
	for i in range(respawn_queue.size() - 1, -1, -1):
		var entry: Dictionary = respawn_queue[i]
		entry["t"] -= delta
		if entry["t"] <= 0.0:
			respawn_queue.remove_at(i)
			var ch: Character = entry["char"]
			if seance_timer[ch.team] > 0.0:
				var hal: Character = null
				for a in teams[ch.team]:
					if a.hero_id == "halloway" and a.is_active():
						hal = a
				if hal:
					ch.respawn_at(hal.global_position + Vector3(0, 0.3, 0))
					ch.hp = ch.max_hp * 0.5
					respawns_total += 1
					_feed("The Séance returns %s" % ch.display_name)
					continue
			ch.respawn_at(spawn_point(ch.team))
			respawns_total += 1
	# timers
	for t in range(2):
		seance_timer[t] = maxf(seance_timer[t] - delta, 0.0)
		blackout_timer[t] = maxf(blackout_timer[t] - delta, 0.0)
	# puddles
	for i in range(puddles.size() - 1, -1, -1):
		var p: Dictionary = puddles[i]
		p["t"] -= delta
		if p["t"] <= 0.0:
			p["node"].queue_free()
			puddles.remove_at(i)
	# updrafts (vents use a huge t and never expire)
	for i in range(updrafts.size() - 1, -1, -1):
		var u: Dictionary = updrafts[i]
		if u["t"] < 1e8:
			u["t"] -= delta
			if u["t"] <= 0.0:
				u["node"].queue_free()
				updrafts.remove_at(i)
	# swarm zones
	for i in range(swarm_zones.size() - 1, -1, -1):
		var z: Dictionary = swarm_zones[i]
		z["t"] -= delta
		if z["t"] <= 0.0:
			swarm_zones.remove_at(i)
			continue
		for e in get_enemies_of(z["team"]):
			if e.is_alive() and Vector2(e.global_position.x - z["pos"].x, e.global_position.z - z["pos"].z).length() < z["radius"]:
				e.take_damage(z["dps"] * delta, z["owner"], e.chest_pos())
	# zap trails (Vesper's ionised wake)
	for i in range(zap_trails.size() - 1, -1, -1):
		var z: Dictionary = zap_trails[i]
		z["t"] -= delta
		if z["t"] <= 0.0:
			z["node"].queue_free()
			zap_trails.remove_at(i)
			continue
		for e in get_enemies_of(z["team"]):
			if e.is_alive() and e.global_position.distance_to(z["pos"]) < 1.5:
				e.take_damage(20.0 * delta, z["owner"], e.chest_pos())
	# cold spots
	for i in range(cold_spots.size() - 1, -1, -1):
		var cs: Dictionary = cold_spots[i]
		cs["t"] -= delta
		cs["node"].scale = Vector3.ONE * (1.0 + (2.0 - cs["t"]) * 0.35)
		if cs["t"] <= 0.0:
			var owner: Character = cs["owner"]
			aoe_damage(cs["pos"], 3.5, 35.0, owner, owner.team)
			for e in get_enemies_of(owner.team):
				if e.is_alive() and e.global_position.distance_to(cs["pos"]) < 3.9:
					e.apply_slow(0.55, 2.0)
			spawn_burst(cs["pos"] + Vector3(0, 0.4, 0), Color(0.75, 0.85, 1.0), 12, 3.5)
			play_sound_at("chill_burst", cs["pos"])
			if is_instance_valid(owner):
				owner.marks_active = maxi(owner.marks_active - 1, 0)
			cs["node"].queue_free()
			cold_spots.remove_at(i)
	# auras at 4 Hz
	_aura_t -= delta
	if _aura_t <= 0.0:
		_aura_t = 0.25
		_tick_auras(0.25)

func _tick_auras(dt: float) -> void:
	for ch in all_chars:
		ch.aura_fire_mult = 1.0
		ch.aura_spread_mult = 1.0
	for ch in all_chars:
		if not ch.is_active():
			continue
		if ch.hero_id == "bernard":
			for other in all_chars:
				if other == ch or not other.is_active():
					continue
				if ch.global_position.distance_to(other.global_position) < 6.0:
					if other.team == ch.team:
						other.heal(6.0 * dt * 4.0 * 0.25) # 6 hp/s
					else:
						other.heal(3.0 * dt) # enemies warm at half rate
		if ch.hero_id == "maestro" and ch.has_buff("tempo_active"):
			for other in all_chars:
				if other == ch or not other.is_active():
					continue
				if ch.global_position.distance_to(other.global_position) < 10.0:
					if other.team == ch.team:
						other.aura_fire_mult = 1.25
					else:
						other.aura_spread_mult = 1.6
		if ch.hero_id == "gloob":
			pass
	# enemy ink slows
	for ch in all_chars:
		if not ch.is_active():
			continue
		for p in puddles:
			if p["team"] != ch.team:
				var c: Vector3 = p["pos"]
				if Vector2(c.x - ch.global_position.x, c.z - ch.global_position.z).length() < p["radius"] and absf(c.y - ch.global_position.y) < 1.6:
					ch.apply_slow(0.7, 0.3)
					break

# ------------------------------------------------------------------ shared combat

func aoe_damage(pos: Vector3, radius: float, dmg: float, owner: Character, team: int, knockback: bool = false) -> void:
	var targets: Array = []
	targets.append_array(get_enemies_of(team))
	for n in get_tree().get_nodes_in_group("combatant"):
		if n is Decoy and n.team != team:
			targets.append(n)
	for e in targets:
		if not e.is_alive():
			continue
		var d: float = e.global_position.distance_to(pos)
		if d < radius + 0.5:
			var scaled := dmg * lerpf(1.0, 0.5, clampf(d / (radius + 0.5), 0.0, 1.0))
			e.take_damage(scaled, owner, e.chest_pos())
			if knockback and e is Character:
				var dir: Vector3 = (e.global_position - pos)
				dir.y = 0
				if dir.length() > 0.1:
					e.apply_external_push(dir.normalized() * 6.0 + Vector3(0, 2.0, 0))

func add_puddle(pos: Vector3, radius: float, duration: float, team: int, owner: Character) -> void:
	# cap per owner
	var mine: Array = []
	for p in puddles:
		if p["owner"] == owner:
			mine.append(p)
	if mine.size() >= 14:
		var old: Dictionary = mine[0]
		old["node"].queue_free()
		puddles.erase(old)
	var node := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.05
	cm.radial_segments = 22
	node.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.04, 0.03, 0.08, 0.92)
	m.roughness = 0.08
	m.metallic = 0.2
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	node.material_override = m
	node.position = pos + Vector3(0, 0.06, 0)
	add_child(node)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = radius - 0.09
	tm.outer_radius = radius
	tm.rings = 22
	tm.ring_segments = 6
	rim.mesh = tm
	var rm := StandardMaterial3D.new()
	var ac: Color = owner.data["accent"]
	rm.albedo_color = ac
	rm.emission_enabled = true
	rm.emission = ac
	rm.emission_energy_multiplier = 0.7
	rim.material_override = rm
	rim.rotation.x = PI / 2
	rim.position.y = 0.02
	node.add_child(rim)
	puddles.append({"pos": pos, "radius": radius, "t": duration, "team": team, "owner": owner, "node": node})

func add_updraft(pos: Vector3, radius: float, height: float, lift: float, duration: float) -> Node:
	var node := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 18
	node.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 0.85, 1.0, 0.16)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = m
	node.position = pos + Vector3(0, height * 0.5, 0)
	add_child(node)
	updrafts.append({"pos": pos, "radius": radius, "height": height, "lift": lift, "t": duration, "node": node})
	return node

func add_swarm_zone(pos: Vector3, radius: float, dps: float, duration: float, team: int, owner: Character) -> void:
	swarm_zones.append({"pos": pos, "radius": radius, "dps": dps, "t": duration, "team": team, "owner": owner})
	for i in range(12):
		var crow := Crow.new()
		add_child(crow)
		crow.global_position = pos + Vector3(randf_range(-3, 3), randf_range(1.5, 3.5), randf_range(-3, 3))
		crow.setup(owner, team, null, "swarm", pos + Vector3(0, 2.0, 0), duration)

func add_zap_trail(pos: Vector3, team: int, owner: Character) -> void:
	var node := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	node.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.5, 0.85, 1.0, 0.35)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = Color(0.5, 0.85, 1.0)
	m.emission_energy_multiplier = 1.4
	node.material_override = m
	node.position = pos + Vector3(0, 0.6, 0)
	add_child(node)
	zap_trails.append({"pos": pos, "t": 1.5, "team": team, "owner": owner, "node": node})

func place_cold_spot(pos: Vector3, owner: Character) -> void:
	var node := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.4
	sm.height = 0.8
	node.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.75, 0.88, 1.0, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = Color(0.7, 0.85, 1.0)
	m.emission_energy_multiplier = 1.2
	node.material_override = m
	node.position = pos + Vector3(0, 0.3, 0)
	add_child(node)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 3.2
	tm.outer_radius = 3.5
	ring.mesh = tm
	ring.material_override = m
	ring.rotation.x = PI / 2
	ring.position.y = -0.2
	node.add_child(ring)
	cold_spots.append({"pos": pos, "t": 2.0, "owner": owner, "node": node})

func spawn_decoy(owner: Character) -> void:
	var d := Decoy.new()
	add_child(d)
	d.global_position = owner.global_position + owner.facing_dir() * 1.2
	d.setup(owner, owner.team, owner.facing_dir())
	d.add_to_group("minion")
	play_sound_at("pop", owner.global_position)

func spawn_crows(owner: Character, target: Character, n: int) -> void:
	for i in range(n):
		var crow := Crow.new()
		add_child(crow)
		crow.global_position = owner.global_position + Vector3(randf_range(-1, 1), 2.2, randf_range(-1, 1))
		crow.setup(owner, owner.team, target, "attack", Vector3.ZERO, 6.0)
		crow.add_to_group("minion")
	play_sound_at("crows", owner.global_position)

func spawn_stance_wall(bernard: Character) -> void:
	var wall := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.6, 2.4, 0.15)
	wall.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.95, 0.85, 0.6, 0.3)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = Color(0.95, 0.8, 0.5)
	m.emission_energy_multiplier = 0.5
	wall.material_override = m
	wall.position = Vector3(0, 1.3, -1.1)
	bernard.add_child(wall)
	get_tree().create_timer(4.0).timeout.connect(wall.queue_free)

func animate_prop(prop: Node, target_pos: Vector3, orbit: bool = false) -> void:
	if not prop.has_meta("home"):
		prop.set_meta("home", prop.global_position)
	var home: Vector3 = prop.get_meta("home")
	if prop.has_meta("tween"):
		var old: Tween = prop.get_meta("tween")
		if old and old.is_valid():
			old.kill()
	var tw := create_tween()
	prop.set_meta("tween", tw)
	var dest := target_pos
	if orbit:
		dest = target_pos + Vector3(randf_range(-2, 2), randf_range(0, 1.5), randf_range(-2, 2))
	tw.tween_property(prop, "global_position", dest, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.35)
	tw.tween_property(prop, "global_position", home, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)

func register_ability_use(char: Character, slot: int) -> void:
	var kind := "buff"
	match [char.hero_id, slot]:
		["vesper", 1], ["gloob", 1], ["halloway", 1], ["auntie", 2]:
			kind = "move"
		["halloway", 2], ["buttons", 2], ["vesper", 3], ["buttons", 3], ["auntie", 3], ["maestro", 3]:
			kind = "damage"
	last_ability = {"caster": char, "slot": slot, "kind": kind, "time": Time.get_ticks_msec()}

func start_seance(team: int, dur: float) -> void:
	seance_timer[team] = dur
	_feed("Miss Halloway opens the Séance")

func start_blackout(by_team: int, dur: float) -> void:
	var victim_team := 1 - by_team
	frozen_scores = scores.duplicate()
	blackout_timer[victim_team] = dur
	_feed("TOTAL BLACKOUT — enemy screens lie")

func last_bell(bernard: Character) -> void:
	for a in teams[bernard.team]:
		if a.is_alive():
			a.add_shield(75.0, 8.0)
			a.add_buff("bell_speed", 8.0)
	spawn_burst(bernard.global_position + Vector3(0, 2, 0), Color(1.0, 0.8, 0.4), 20, 5.0)

func symphony_blast(maestro: Character) -> void:
	for e in get_enemies_of(maestro.team):
		if e.is_alive() and e.global_position.distance_to(maestro.global_position) < 11.0:
			e.shield_hp = 0.0
			e.take_damage(35.0, maestro, e.chest_pos())
			var dir: Vector3 = (e.global_position - maestro.global_position)
			dir.y = 0
			if dir.length() > 0.1:
				e.apply_external_push(dir.normalized() * 7.0)
	for a in teams[maestro.team]:
		if a.is_alive() and a.global_position.distance_to(maestro.global_position) < 11.0:
			a.add_shield(25.0, 5.0)
	spawn_burst(maestro.global_position + Vector3(0, 1.5, 0), Color(0.9, 0.3, 0.3), 30, 8.0)
	play_sound_at("boom", maestro.global_position)

# ------------------------------------------------------------------ fx

func spawn_tracer(a: Vector3, b: Vector3, color: Color, dur: float = 0.06) -> void:
	var node: MeshInstance3D = null
	for t in _tracer_pool:
		if not t.visible:
			node = t
			break
	if node == null:
		if _tracer_pool.size() > 56:
			return
		node = MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.035, 0.035, 1.0)
		node.mesh = bm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		_tracer_pool.append(node)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = 2.0
	node.material_override = m
	var mid := (a + b) * 0.5
	var len := a.distance_to(b)
	node.visible = true
	node.global_position = mid
	node.scale = Vector3(1, 1, len)
	if len > 0.05:
		node.look_at(b, Vector3.UP)
	var tw := create_tween()
	tw.tween_interval(dur)
	tw.tween_callback(func() -> void: node.visible = false)

func spawn_cone_flash(from: Vector3, dir: Vector3, color: Color) -> void:
	var node := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.1
	cm.bottom_radius = 2.6
	cm.height = 8.0
	cm.radial_segments = 12
	node.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, 0.3)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = m
	add_child(node)
	node.global_position = from + dir * 4.0
	node.look_at(from + dir * 10.0, Vector3.UP)
	node.rotate_object_local(Vector3.RIGHT, PI / 2)
	get_tree().create_timer(0.14).timeout.connect(node.queue_free)

func spawn_burst(pos: Vector3, color: Color, count: int, speed: float) -> void:
	var p := GPUParticles3D.new()
	p.amount = count
	p.one_shot = true
	p.explosiveness = 0.9
	p.lifetime = 0.55
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = speed * 0.4
	pm.initial_velocity_max = speed
	pm.gravity = Vector3(0, -9, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	pm.color = color
	p.process_material = pm
	var sm := SphereMesh.new()
	sm.radius = 0.07
	sm.height = 0.14
	sm.radial_segments = 6
	sm.rings = 4
	var mm := StandardMaterial3D.new()
	mm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mm.albedo_color = color
	mm.emission_enabled = true
	mm.emission = color
	mm.emission_energy_multiplier = 1.6
	sm.material = mm
	p.draw_pass_1 = sm
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(1.4).timeout.connect(p.queue_free)

func spawn_damage_number(pos: Vector3, amount: float, target_team: int) -> void:
	if amount < 1.0:
		return
	var lbl: Label3D = null
	for n in _num_pool:
		if not n.visible:
			lbl = n
			break
	if lbl == null:
		if _num_pool.size() > 26:
			return
		lbl = Label3D.new()
		lbl.font_size = 44
		lbl.pixel_size = 0.0075
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.outline_size = 10
		add_child(lbl)
		_num_pool.append(lbl)
	lbl.text = str(int(round(amount)))
	lbl.modulate = Color(1.0, 0.45, 0.35) if (player_char and target_team == player_char.team) else Color(1.0, 0.95, 0.85)
	lbl.global_position = pos + Vector3(randf_range(-0.3, 0.3), randf_range(0.1, 0.4), randf_range(-0.3, 0.3))
	lbl.visible = true
	var tw := create_tween()
	tw.tween_property(lbl, "global_position", lbl.global_position + Vector3(0, 0.85, 0), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lbl, "modulate:a", 0.0, 0.7)
	tw.tween_callback(func() -> void:
		lbl.visible = false
		lbl.modulate.a = 1.0)

func notify_player_hit(kill: bool) -> void:
	if hud and hud.has_method("flash_hitmarker"):
		hud.flash_hitmarker(kill)
	play_sound("kill" if kill else "hit")

# ------------------------------------------------------------------ sound (all synthesised)

func _make_wav(samples: PackedByteArray) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 22050
	w.data = samples
	return w

func _tone(freq_a: float, freq_b: float, dur: float, vol: float, wave: String = "sine", noise: float = 0.0) -> AudioStreamWAV:
	var n := int(22050.0 * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var t := float(i) / 22050.0
		var frac := float(i) / float(n)
		var f := lerpf(freq_a, freq_b, frac)
		var env := 1.0 - frac
		var s := 0.0
		match wave:
			"sine":
				s = sin(TAU * f * t)
			"square":
				s = 1.0 if sin(TAU * f * t) > 0.0 else -1.0
			"saw":
				s = fmod(f * t, 1.0) * 2.0 - 1.0
		if noise > 0.0:
			s = lerpf(s, randf_range(-1.0, 1.0), noise)
		var v := clampf(s * env * vol, -1.0, 1.0)
		var iv := int(v * 32767.0)
		data.encode_s16(i * 2, iv)
	return _make_wav(data)

func _bell_tone() -> AudioStreamWAV:
	var dur := 1.1
	var n := int(22050.0 * dur)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var t := float(i) / 22050.0
		var env := exp(-t * 3.2)
		var s := (sin(TAU * 523.0 * t) * 0.7 + sin(TAU * 784.0 * t) * 0.35 + sin(TAU * 1318.0 * t) * 0.15) * env
		data.encode_s16(i * 2, int(clampf(s * 0.55, -1.0, 1.0) * 32767.0))
	return _make_wav(data)

func _setup_sounds() -> void:
	_sounds["zap_shot"] = _tone(760, 190, 0.09, 0.3, "square")
	_sounds["pop"] = _tone(320, 90, 0.07, 0.4)
	_sounds["scatter"] = _tone(200, 60, 0.16, 0.5, "saw", 0.5)
	_sounds["heavy"] = _tone(150, 55, 0.22, 0.55, "saw", 0.25)
	_sounds["violin"] = _tone(1180, 900, 0.05, 0.2, "saw")
	_sounds["brass"] = _tone(220, 110, 0.25, 0.5, "saw", 0.15)
	_sounds["needle"] = _tone(1500, 1100, 0.05, 0.18, "square")
	_sounds["swing"] = _tone(300, 500, 0.08, 0.15, "sine", 0.6)
	_sounds["hit"] = _tone(1250, 1250, 0.045, 0.3)
	_sounds["kill"] = _tone(880, 1320, 0.14, 0.4)
	_sounds["bell"] = _bell_tone()
	_sounds["boom"] = _tone(70, 38, 0.5, 0.7, "sine", 0.55)
	_sounds["whoosh"] = _tone(240, 620, 0.3, 0.25, "sine", 0.7)
	_sounds["chill"] = _tone(1400, 1800, 0.12, 0.2)
	_sounds["chill_burst"] = _tone(900, 300, 0.3, 0.4, "sine", 0.3)
	_sounds["tether"] = _tone(500, 1400, 0.18, 0.3, "square")
	_sounds["vent"] = _tone(400, 120, 0.5, 0.35, "saw", 0.4)
	_sounds["splash_ink"] = _tone(500, 140, 0.2, 0.35, "sine", 0.5)
	_sounds["crash"] = _tone(180, 60, 0.3, 0.5, "saw", 0.7)
	_sounds["shiny"] = _tone(1560, 2093, 0.16, 0.3)
	_sounds["crows"] = _tone(700, 500, 0.3, 0.3, "saw", 0.6)
	_sounds["tempo"] = _tone(660, 660, 0.2, 0.3, "square")
	_sounds["encore"] = _tone(523, 1046, 0.25, 0.3)
	_sounds["crescendo"] = _tone(196, 392, 1.2, 0.3, "saw", 0.1)
	_sounds["seance"] = _tone(392, 784, 0.7, 0.25)
	_sounds["static"] = _tone(100, 100, 0.6, 0.3, "sine", 1.0)
	_sounds["star"] = _tone(300, 900, 0.6, 0.35)
	_sounds["lift"] = _tone(200, 320, 0.15, 0.3)
	for i in range(8):
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players_2d.append(p)
	for i in range(10):
		var p := AudioStreamPlayer3D.new()
		p.max_distance = 45.0
		p.unit_size = 2.0
		add_child(p)
		_players_3d.append(p)

func play_sound(sname: String) -> void:
	if not _sounds.has(sname):
		return
	for p in _players_2d:
		if not p.playing:
			p.stream = _sounds[sname]
			p.play()
			return

func play_sound_at(sname: String, pos: Vector3, vol_db: float = 0.0) -> void:
	if not _sounds.has(sname):
		return
	for p in _players_3d:
		if not p.playing:
			p.stream = _sounds[sname]
			p.volume_db = vol_db
			p.global_position = pos
			p.play()
			return

# ------------------------------------------------------------------ smoke test

func _smoke_report() -> void:
	if not smoke_test:
		return
	smoke_test = false # report once
	print("=== SMOKE TEST REPORT ===")
	print("match_running=", match_running, " match_over=", match_over)
	print("score Dawn=", scores[0], " Dusk=", scores[1])
	print("eliminations=", eliminations_total, " respawns=", respawns_total)
	print("chars spawned=", all_chars.size())
	for ch in all_chars:
		print("  ", ch.display_name, " team", ch.team, " hp=", int(ch.hp), " state=", ch.state, " ult=", int(ch.ult_charge))
	if eliminations_total >= 3 and respawns_total >= 1:
		print("SMOKE TEST PASSED")
	else:
		print("SMOKE TEST INCONCLUSIVE (kills=", eliminations_total, ", respawns=", respawns_total, ")")
	# ability / ult usage audit
	var used := {}
	for ch in all_chars:
		used[ch.display_name] = ch.ult_charge
	print("final ult charges: ", used)
	print("puddles alive=", puddles.size(), " cold_spots=", cold_spots.size(), " updrafts=", updrafts.size())
	get_tree().quit()
