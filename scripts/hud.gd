extends CanvasLayer

## Hero select screen + in-match HUD. Built entirely in code.

signal hero_chosen(hero_id: String)
signal restart_requested

var main: Node
var player: Character = null

var select_root: Control
var hud_root: Control
var end_root: Control
var hp_bar: ProgressBar
var shield_label: Label
var hp_text: Label
var score_label: Label
var timer_label: Label
var ability_labels: Array = [] # [a1, a2, ult]
var ability_box: HBoxContainer
var touch_button: Button
var select_help: Label
var extra_label: Label # heat / junk / mode / channel
var feed_box: VBoxContainer
var banner_label: Label
var hitmarker: Label
var vignette: ColorRect
var status_label: Label
var help_label: Label
var _last_player_hp: float = -1.0
var _hit_t: float = 0.0
var _banner_t: float = 0.0
var _help_t: float = 0.0

func _ready() -> void:
	main = get_tree().get_first_node_in_group("main")
	_build_select()
	_build_hud()
	_build_end()
	show_select()

func _panel(color: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.corner_radius_top_left = 10
	s.corner_radius_top_right = 10
	s.corner_radius_bottom_left = 10
	s.corner_radius_bottom_right = 10
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

func _label(text: String, size: int, color: Color = Color.WHITE, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	return l

# ------------------------------------------------------------------ select

func _build_select() -> void:
	select_root = PanelContainer.new()
	select_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	select_root.add_theme_stylebox_override("panel", _panel(Color(0.05, 0.04, 0.1, 0.88)))
	add_child(select_root)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 14)
	select_root.add_child(vb)
	var title := _label("HERO SHOOTER", 54, Color(0.85, 0.9, 1.0), HORIZONTAL_ALIGNMENT_CENTER)
	vb.add_child(title)
	vb.add_child(_label("The Flooded Opera House — 4v4 team deathmatch · first to 25 · bots fill both teams", 17, Color(0.75, 0.72, 0.9), HORIZONTAL_ALIGNMENT_CENTER))
	vb.add_child(_label("CHOOSE YOUR HERO", 20, Color(1.0, 0.8, 0.4), HORIZONTAL_ALIGNMENT_CENTER))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	var center := CenterContainer.new()
	center.add_child(grid)
	vb.add_child(center)
	for id in HeroData.ORDER:
		var d: Dictionary = HeroData.get_hero(id)
		var b := Button.new()
		var accent: Color = d["accent"]
		b.text = "%s\n%s — %s\n%s\n\n[Q] %s · [E] %s · [F] %s" % [
			String(d["name"]).to_upper(), d["title"], d["role"], d["one_liner"], d["a1"], d["a2"], d["ult"]]
		b.custom_minimum_size = Vector2(252, 138)
		b.add_theme_font_size_override("font_size", 14)
		var normal := _panel(Color(accent.r * 0.25, accent.g * 0.25, accent.b * 0.25, 0.95))
		normal.border_color = accent
		normal.set_border_width_all(2)
		b.add_theme_stylebox_override("normal", normal)
		var hover := _panel(Color(accent.r * 0.45, accent.g * 0.45, accent.b * 0.45, 0.98))
		hover.border_color = accent
		hover.set_border_width_all(3)
		b.add_theme_stylebox_override("hover", hover)
		b.add_theme_color_override("font_color", Color.WHITE)
		b.pressed.connect(func() -> void: emit_signal("hero_chosen", id))
		grid.add_child(b)
	var tcenter := CenterContainer.new()
	touch_button = Button.new()
	touch_button.custom_minimum_size = Vector2(250, 40)
	touch_button.add_theme_font_size_override("font_size", 15)
	touch_button.pressed.connect(_cycle_touch)
	tcenter.add_child(touch_button)
	vb.add_child(tcenter)
	select_help = _label("", 14, Color(0.6, 0.58, 0.75), HORIZONTAL_ALIGNMENT_CENTER)
	vb.add_child(select_help)
	_refresh_touch_ui()

func _cycle_touch() -> void:
	if main == null or not main.has_method("set_touch_setting"):
		return
	var order := ["auto", "on", "off"]
	var next: String = order[(order.find(String(main.touch_setting)) + 1) % order.size()]
	main.set_touch_setting(next)
	_refresh_touch_ui()

func _refresh_touch_ui() -> void:
	if main == null:
		return
	if touch_button:
		touch_button.text = "TOUCH CONTROLS: %s" % String(main.touch_setting).to_upper()
	if select_help:
		select_help.text = "Left stick move · drag right side to look · on-screen buttons for fire, jump, abilities and ult" \
			if main.touch_enabled else \
			"WASD move · mouse aim · LMB fire · RMB aim · Space jump · Shift sprint · Q / E abilities · F ultimate · V melee · 1-4 Maestro instruments"

func show_select() -> void:
	select_root.visible = true
	hud_root.visible = false
	end_root.visible = false
	player = null
	_refresh_touch_ui()

# ------------------------------------------------------------------ hud

func _build_hud() -> void:
	hud_root = Control.new()
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud_root)
	# damage vignette
	vignette = ColorRect.new()
	vignette.color = Color(0.85, 0.1, 0.1, 0.0)
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(vignette)
	# top centre: score + timer
	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top.position = Vector2(-160, 10)
	top.custom_minimum_size = Vector2(320, 60)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(top)
	score_label = _label("DAWN 0 — 0 DUSK", 26, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	top.add_child(score_label)
	timer_label = _label("8:00", 16, Color(0.85, 0.85, 0.95), HORIZONTAL_ALIGNMENT_CENTER)
	top.add_child(timer_label)
	# kill feed, top right
	feed_box = VBoxContainer.new()
	feed_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	feed_box.position = Vector2(-330, 12)
	feed_box.custom_minimum_size = Vector2(318, 120)
	feed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(feed_box)
	# hitmarker
	hitmarker = _label("X", 30, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	hitmarker.set_anchors_preset(Control.PRESET_CENTER)
	hitmarker.position = Vector2(-20, -24)
	hitmarker.custom_minimum_size = Vector2(40, 40)
	hitmarker.modulate.a = 0.0
	hitmarker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(hitmarker)
	# banner
	banner_label = _label("", 30, Color(1.0, 0.85, 0.45), HORIZONTAL_ALIGNMENT_CENTER)
	banner_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner_label.position = Vector2(-400, 110)
	banner_label.custom_minimum_size = Vector2(800, 44)
	banner_label.modulate.a = 0.0
	banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(banner_label)
	# status (downed / respawn)
	status_label = _label("", 26, Color(1.0, 0.6, 0.5), HORIZONTAL_ALIGNMENT_CENTER)
	status_label.set_anchors_preset(Control.PRESET_CENTER)
	status_label.position = Vector2(-300, 40)
	status_label.custom_minimum_size = Vector2(600, 40)
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(status_label)
	# bottom left: health
	var bl := VBoxContainer.new()
	bl.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl.position = Vector2(18, -110)
	bl.custom_minimum_size = Vector2(300, 92)
	bl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(bl)
	hp_text = _label("200", 22, Color.WHITE)
	bl.add_child(hp_text)
	hp_bar = ProgressBar.new()
	hp_bar.custom_minimum_size = Vector2(300, 22)
	hp_bar.max_value = 200
	hp_bar.value = 200
	hp_bar.show_percentage = false
	var bg := _panel(Color(0.08, 0.08, 0.12, 0.85))
	hp_bar.add_theme_stylebox_override("background", bg)
	var fill := _panel(Color(0.35, 0.9, 0.45, 0.95))
	fill.corner_radius_top_left = 6
	fill.corner_radius_bottom_left = 6
	hp_bar.add_theme_stylebox_override("fill", fill)
	bl.add_child(hp_bar)
	shield_label = _label("", 15, Color(0.6, 0.85, 1.0))
	bl.add_child(shield_label)
	extra_label = _label("", 16, Color(1.0, 0.8, 0.45))
	bl.add_child(extra_label)
	# bottom right: abilities
	var br := HBoxContainer.new()
	ability_box = br
	br.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	br.position = Vector2(-430, -86)
	br.custom_minimum_size = Vector2(412, 68)
	br.add_theme_constant_override("separation", 8)
	br.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(br)
	for i in range(3):
		var p := PanelContainer.new()
		p.custom_minimum_size = Vector2(132, 68)
		p.add_theme_stylebox_override("panel", _panel(Color(0.07, 0.07, 0.12, 0.88)))
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var l := _label("", 14, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		p.add_child(l)
		br.add_child(p)
		ability_labels.append(l)
	# help line
	help_label = _label("Q / E abilities · F ultimate · V melee · Shift sprint · C crouch", 14, Color(0.8, 0.8, 0.9, 0.8), HORIZONTAL_ALIGNMENT_CENTER)
	help_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	help_label.position = Vector2(-300, -34)
	help_label.custom_minimum_size = Vector2(600, 22)
	help_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(help_label)
	hud_root.visible = false

func show_hud(p: Character) -> void:
	player = p
	select_root.visible = false
	end_root.visible = false
	hud_root.visible = true
	_last_player_hp = -1.0
	_help_t = 12.0
	if p:
		hp_bar.max_value = p.max_hp
	# On touch the on-screen buttons carry ability names/cooldowns, so the
	# desktop readout panels (which would sit underneath them) are hidden.
	var touch_on: bool = main != null and main.touch_enabled
	ability_box.visible = not touch_on
	help_label.text = "Left stick move · drag right side to look · SPRINT toggles · II pauses" \
		if touch_on else "Q / E abilities · F ultimate · V melee · Shift sprint · C crouch"

func show_banner(text: String) -> void:
	banner_label.text = text
	banner_label.modulate.a = 1.0
	_banner_t = 3.2

func flash_hitmarker(kill: bool) -> void:
	hitmarker.text = "X"
	hitmarker.add_theme_color_override("font_color", Color(1.0, 0.35, 0.3) if kill else Color.WHITE)
	hitmarker.modulate.a = 1.0
	_hit_t = 0.28

func refresh_feed(lines: Array) -> void:
	for child in feed_box.get_children():
		child.queue_free()
	for line in lines:
		var l := _label(line, 14, Color(0.92, 0.9, 0.85))
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		feed_box.add_child(l)

# ------------------------------------------------------------------ end

var end_title: Label
var end_detail: Label

func _build_end() -> void:
	end_root = PanelContainer.new()
	end_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_root.add_theme_stylebox_override("panel", _panel(Color(0.05, 0.04, 0.1, 0.85)))
	add_child(end_root)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 16)
	end_root.add_child(vb)
	end_title = _label("", 48, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	vb.add_child(end_title)
	end_detail = _label("", 20, Color(0.85, 0.85, 0.95), HORIZONTAL_ALIGNMENT_CENTER)
	vb.add_child(end_detail)
	var center := CenterContainer.new()
	var b := Button.new()
	b.text = "BACK TO HERO SELECT"
	b.custom_minimum_size = Vector2(260, 54)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(func() -> void: emit_signal("restart_requested"))
	center.add_child(b)
	vb.add_child(center)
	end_root.visible = false

func show_end(winner: int, scores: Array) -> void:
	hud_root.visible = false
	end_root.visible = true
	var player_won: bool = player != null and player.team == winner
	end_title.text = "VICTORY" if player_won else "DEFEAT"
	end_title.add_theme_color_override("font_color", Color(0.45, 0.95, 0.5) if player_won else Color(0.95, 0.45, 0.4))
	end_detail.text = "DAWN %d — %d DUSK" % [scores[0], scores[1]]

# ------------------------------------------------------------------ update

func _process(delta: float) -> void:
	if _hit_t > 0.0:
		_hit_t -= delta
		hitmarker.modulate.a = clampf(_hit_t / 0.28, 0.0, 1.0)
	if _banner_t > 0.0:
		_banner_t -= delta
		banner_label.modulate.a = clampf(_banner_t, 0.0, 1.0)
	if not hud_root.visible or player == null or not is_instance_valid(player):
		return
	_help_t = maxf(_help_t - delta, 0.0)
	help_label.modulate.a = clampf(_help_t / 2.0, 0.0, 0.75)
	# health
	hp_bar.value = player.hp
	hp_text.text = "%s — %d HP" % [player.display_name, int(ceil(player.hp))]
	hp_text.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4) if player.hp < player.max_hp * 0.3 else Color.WHITE)
	shield_label.text = "SHIELD %d" % int(player.shield_hp) if player.shield_hp > 0.5 else ""
	if _last_player_hp >= 0.0 and player.hp < _last_player_hp - 0.5:
		vignette.color.a = 0.32
	_last_player_hp = player.hp
	vignette.color.a = maxf(vignette.color.a - delta * 0.7, 0.0)
	# hero-specific resource
	match player.hero_id:
		"vesper":
			extra_label.text = "VENTING!" if player.venting > 0.0 else "HEAT %d%%" % int(player.heat)
			extra_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3) if player.heat > 80.0 else Color(1.0, 0.8, 0.45))
		"gloob":
			extra_label.text = "INK IS HEALTH — stand in your puddles"
		"auntie":
			extra_label.text = "SCRAP %d / 12" % player.junk
		"maestro":
			extra_label.text = "INSTRUMENT: %s  [1-4]" % ["VIOLIN", "CELLO", "BRASS", "TIMPANI"][player.maestro_mode]
		"bernard":
			extra_label.text = "CARRYING %s" % player.carrying.display_name if player.carrying else ""
		_:
			extra_label.text = ""
	# abilities
	var keys := ["Q", "E", "F"]
	var names := [player.data["a1"], player.data["a2"], player.data["ult"]]
	var cds := [player.cd1, player.cd2, 100.0 - player.ult_charge]
	for i in range(3):
		var l: Label = ability_labels[i]
		if i < 2:
			l.text = "[%s] %s\n%s" % [keys[i], names[i], ("READY" if cds[i] <= 0.0 else "%.0fs" % cds[i])]
			l.add_theme_color_override("font_color", Color(0.55, 1.0, 0.6) if cds[i] <= 0.0 else Color(0.75, 0.75, 0.8))
		else:
			l.text = "[F] %s\n%s" % [names[i], ("READY!" if player.ult_charge >= 100.0 else "%d%%" % int(player.ult_charge))]
			l.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3) if player.ult_charge >= 100.0 else Color(0.75, 0.75, 0.8))
	# score + timer (Null's Blackout freezes what this player sees)
	if main:
		var s0: int = main.scores[0]
		var s1: int = main.scores[1]
		if main.blackout_against(player.team):
			s0 = main.frozen_scores[0]
			s1 = main.frozen_scores[1]
		score_label.text = "DAWN %d — %d DUSK" % [s0, s1]
		var remain: float = maxf(main.MATCH_TIME - main.match_elapsed, 0.0)
		timer_label.text = "%d:%02d" % [int(remain) / 60, int(remain) % 60]
	# status
	if player.state == "downed":
		status_label.text = "DOWNED — a teammate can revive you (%.0fs)" % maxf(player.bleed_timer, 0.0)
	elif player.state == "dead":
		status_label.text = "ELIMINATED — respawning…"
	else:
		status_label.text = ""
