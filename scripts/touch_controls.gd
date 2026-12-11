extends CanvasLayer

## Touch controls overlay (phone play).
##
## A left virtual joystick, a right-side look-drag area, and hold/toggle
## buttons that drive the EXACT same Input actions as the keyboard/mouse
## scheme (move_*, jump, crouch, sprint, fire, aim, ability1, ability2,
## ult, melee, mode_1..4) via Input.action_press/release — so
## Character._read_player_input() needs no touch-specific code at all.
## Flyers read jump/crouch as ascend/descend, so their JUMP/CROUCH
## buttons are simply relabelled RISE/SINK.
##
## All touches are tracked by hand from InputEventScreenTouch/Drag:
## Godot's mouse emulation only converts the first touch, which would
## make joystick + FIRE + look at the same time impossible. When the
## layer was force-enabled on a non-touch device (desktop testing via
## --touch or ?touch=1), the mouse is accepted as a single fake touch.

const STICK_TRAVEL := 58.0
const STICK_TOUCH_RADIUS := 112.0
const STICK_DEADZONE := 0.16
const LOOK_SENS := 0.0042
const MOUSE_INDEX := 999

class Surface:
	extends Control
	var host: CanvasLayer = null
	func _draw() -> void:
		if host != null:
			host.draw_surface(self)

var main: Node = null
var surface: Surface = null
var active: bool = false
var allow_mouse: bool = false

var stick_center := Vector2.ZERO
var stick_offset := Vector2.ZERO # clamped thumb offset from centre
var stick_vec := Vector2.ZERO # normalised -1..1, y down
var stick_touch := -1

var look_touch := -1

# buttons: {id, label, label_key, action, kind, center, radius, touch, only}
var buttons: Array = []
var button_touch: Dictionary = {} # touch index -> button Dictionary
var sprint_on: bool = false

var pause_rect := Rect2()
var overlay_open: bool = false
var resume_rect := Rect2()
var select_rect := Rect2()

var _owned_move: Array = []
var _announced: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	main = get_tree().get_first_node_in_group("main")
	surface = Surface.new()
	surface.host = self
	surface.set_anchors_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(surface)
	visible = false
	_layout()
	get_viewport().size_changed.connect(_layout)
	if main != null:
		allow_mouse = main.touch_forced and not DisplayServer.is_touchscreen_available()
		if "--touch" in OS.get_cmdline_user_args():
			print("TOUCH_CONTROLS: ready (enabled=%s, setting=%s, mouse_test=%s)" % [
				main.touch_enabled, main.touch_setting, allow_mouse])

func _layout() -> void:
	if get_viewport() == null:
		return
	var vs := get_viewport().get_visible_rect().size
	var w := vs.x
	var h := vs.y
	stick_center = Vector2(118, h - 118)
	pause_rect = Rect2(10, 10, 48, 48)
	buttons.clear()
	_add_button("fire", "FIRE", "", "fire", "hold", Vector2(w - 70, h - 110), 54)
	_add_button("jump", "", "jump", "jump", "hold", Vector2(w - 70, h - 216), 32)
	_add_button("ult", "", "ult", "ult", "hold", Vector2(w - 70, h - 316), 36)
	_add_button("aim", "AIM", "", "aim", "hold", Vector2(w - 168, h - 84), 32)
	_add_button("ab1", "", "a1", "ability1", "hold", Vector2(w - 168, h - 180), 32)
	_add_button("ab2", "", "a2", "ability2", "hold", Vector2(w - 168, h - 276), 32)
	_add_button("crouch", "", "crouch", "crouch", "hold", Vector2(w - 168, h - 356), 28)
	_add_button("melee", "MELEE", "", "melee", "hold", Vector2(w - 262, h - 84), 26)
	_add_button("sprint", "SPRINT", "", "sprint", "toggle", Vector2(118, h - 248), 27)
	for i in range(4):
		_add_button("mode%d" % (i + 1), ["VLN", "CEL", "BRS", "TMP"][i], "",
			"mode_%d" % (i + 1), "hold", Vector2(w * 0.5 + 44.0 + i * 54.0, h - 46), 21, "maestro")
	# pause overlay buttons (centred panel)
	resume_rect = Rect2(w * 0.5 - 130, h * 0.5 - 66, 260, 56)
	select_rect = Rect2(w * 0.5 - 130, h * 0.5 + 6, 260, 56)
	if surface != null:
		surface.queue_redraw()

func _add_button(id: String, label: String, label_key: String, action: String,
		kind: String, center: Vector2, radius: float, only: String = "") -> void:
	buttons.append({
		"id": id, "label": label, "label_key": label_key, "action": action,
		"kind": kind, "center": center, "radius": radius, "touch": -1, "only": only,
	})

func _button_visible(b: Dictionary) -> bool:
	var only: String = b["only"]
	if only == "":
		return true
	var p = main.player_char if main != null else null
	if p == null:
		return false
	if only == "maestro":
		return p.hero_id == "maestro"
	return true

# ------------------------------------------------------------------ process

func _process(_delta: float) -> void:
	if main == null:
		return
	var should: bool = main.touch_enabled and main.match_running \
		and not main.match_over and main.player_char != null
	if should != active:
		active = should
		if not active:
			_release_all()
		elif not _announced:
			_announced = true
			print("TOUCH_CONTROLS: active")
	visible = active or overlay_open
	if active:
		_apply_stick()
		surface.queue_redraw()
	elif overlay_open:
		surface.queue_redraw()

func _apply_stick() -> void:
	var dirs := {
		"move_right": maxf(stick_vec.x, 0.0),
		"move_left": maxf(-stick_vec.x, 0.0),
		"move_forward": maxf(-stick_vec.y, 0.0),
		"move_back": maxf(stick_vec.y, 0.0),
	}
	for a in dirs:
		if dirs[a] > 0.01:
			Input.action_press(a, dirs[a])
			if not _owned_move.has(a):
				_owned_move.append(a)
		elif _owned_move.has(a):
			Input.action_release(a)
			_owned_move.erase(a)

func _release_all() -> void:
	for a in _owned_move:
		Input.action_release(a)
	_owned_move.clear()
	for idx in button_touch:
		var b: Dictionary = button_touch[idx]
		if b["kind"] != "toggle":
			Input.action_release(b["action"])
		b["touch"] = -1
	button_touch.clear()
	if sprint_on:
		sprint_on = false
		Input.action_release("sprint")
	stick_touch = -1
	look_touch = -1
	stick_vec = Vector2.ZERO
	stick_offset = Vector2.ZERO

# -------------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	if not active and not overlay_open:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touch_down(t.index, t.position)
		else:
			_touch_up(t.index)
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touch_drag(d.index, d.position, d.relative)
	elif allow_mouse and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_touch_down(MOUSE_INDEX, mb.position)
			else:
				_touch_up(MOUSE_INDEX)
	elif allow_mouse and event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		_touch_drag(MOUSE_INDEX, mm.position, mm.relative)

func _touch_down(idx: int, pos: Vector2) -> void:
	if overlay_open:
		if resume_rect.has_point(pos):
			_close_overlay()
		elif select_rect.has_point(pos):
			_close_overlay()
			if main != null and main.has_method("back_to_select"):
				main.back_to_select()
		return
	if not active:
		return
	if pause_rect.has_point(pos):
		_release_all()
		overlay_open = true
		get_tree().paused = true
		return
	if stick_touch == -1 and pos.distance_to(stick_center) <= STICK_TOUCH_RADIUS:
		stick_touch = idx
		_update_stick(pos)
		return
	for b in buttons:
		if not _button_visible(b):
			continue
		if int(b["touch"]) == -1 and pos.distance_to(b["center"]) <= float(b["radius"]) + 8.0:
			if b["kind"] == "toggle":
				sprint_on = not sprint_on
				if sprint_on:
					Input.action_press("sprint")
				else:
					Input.action_release("sprint")
			else:
				Input.action_press(b["action"])
				b["touch"] = idx
				button_touch[idx] = b
			return
	if look_touch == -1:
		look_touch = idx

func _touch_up(idx: int) -> void:
	if idx == stick_touch:
		stick_touch = -1
		stick_vec = Vector2.ZERO
		stick_offset = Vector2.ZERO
	if button_touch.has(idx):
		var b: Dictionary = button_touch[idx]
		Input.action_release(b["action"])
		b["touch"] = -1
		button_touch.erase(idx)
	if idx == look_touch:
		look_touch = -1

func _touch_drag(idx: int, pos: Vector2, rel: Vector2) -> void:
	if overlay_open:
		return
	if idx == stick_touch:
		_update_stick(pos)
	elif idx == look_touch:
		var p = main.player_char if main != null else null
		if p != null:
			p.cam_yaw -= rel.x * LOOK_SENS
			p.cam_pitch = clampf(p.cam_pitch - rel.y * LOOK_SENS, -1.15, 1.15)

func _update_stick(pos: Vector2) -> void:
	var off := pos - stick_center
	if off.length() > STICK_TRAVEL:
		off = off.normalized() * STICK_TRAVEL
	stick_offset = off
	var v := off / STICK_TRAVEL
	stick_vec = v if v.length() >= STICK_DEADZONE else Vector2.ZERO

func _close_overlay() -> void:
	overlay_open = false
	get_tree().paused = false

# -------------------------------------------------------------------- draw

func _button_label(b: Dictionary) -> String:
	var key: String = b["label_key"]
	if key == "":
		return b["label"]
	var p = main.player_char if main != null else null
	if p == null:
		return b["label"]
	match key:
		"a1":
			return String(p.data["a1"]).to_upper()
		"a2":
			return String(p.data["a2"]).to_upper()
		"ult":
			return String(p.data["ult"]).to_upper()
		"jump":
			return "RISE" if bool(p.data["can_fly"]) else "JUMP"
		"crouch":
			return "SINK" if bool(p.data["can_fly"]) else "CROUCH"
	return b["label"]

func _short(text: String, max_len: int) -> String:
	if text.length() <= max_len:
		return text
	return text.substr(0, max_len - 1) + "…"

func draw_surface(s: Control) -> void:
	if not visible:
		return
	var font := ThemeDB.fallback_font
	if overlay_open:
		var vs := s.size
		s.draw_rect(Rect2(Vector2.ZERO, vs), Color(0.02, 0.02, 0.05, 0.78))
		s.draw_string(font, Vector2(vs.x * 0.5 - 200, vs.y * 0.5 - 96),
			"PAUSED", HORIZONTAL_ALIGNMENT_CENTER, 400, 34, Color(1, 0.9, 0.6))
		_draw_overlay_button(s, font, resume_rect, "RESUME")
		_draw_overlay_button(s, font, select_rect, "HERO SELECT")
		return
	if not active:
		return
	# joystick
	s.draw_circle(stick_center, 62, Color(0.05, 0.05, 0.1, 0.4))
	s.draw_arc(stick_center, 62, 0, TAU, 48, Color(1, 1, 1, 0.45), 2.0)
	s.draw_circle(stick_center + stick_offset, 29,
		Color(0.85, 0.88, 1.0, 0.5 if stick_touch != -1 else 0.32))
	# pause button (two bars)
	s.draw_rect(pause_rect, Color(0.05, 0.05, 0.1, 0.45))
	s.draw_rect(Rect2(pause_rect.position + Vector2(15, 13), Vector2(6, 22)), Color(1, 1, 1, 0.8))
	s.draw_rect(Rect2(pause_rect.position + Vector2(27, 13), Vector2(6, 22)), Color(1, 1, 1, 0.8))
	# buttons
	var p = main.player_char if main != null else null
	for b in buttons:
		if not _button_visible(b):
			continue
		var c: Vector2 = b["center"]
		var r: float = b["radius"]
		var pressed: bool = int(b["touch"]) != -1 or (b["kind"] == "toggle" and sprint_on)
		var alpha := 0.5 if pressed else 0.34
		var outline := Color(1, 1, 1, 0.55)
		# readiness feedback: ult glows gold when charged, abilities dim on cooldown
		if p != null:
			if b["id"] == "ult":
				if p.ult_charge >= 100.0:
					outline = Color(1.0, 0.85, 0.3, 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.008))
					alpha = 0.55
				else:
					alpha = 0.26
			elif b["id"] == "ab1" and p.cd1 > 0.0:
				alpha = 0.18
			elif b["id"] == "ab2" and p.cd2 > 0.0:
				alpha = 0.18
		s.draw_circle(c, r, Color(0.06, 0.06, 0.12, alpha))
		s.draw_arc(c, r, 0, TAU, 40, outline, 2.0)
		var label := _short(_button_label(b), 11)
		var fsize := 15 if b["id"] == "fire" else 11
		s.draw_string(font, Vector2(c.x - r, c.y + fsize * 0.36), label,
			HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fsize, Color(1, 1, 1, 0.92))

func _draw_overlay_button(s: Control, font: Font, rect: Rect2, text: String) -> void:
	s.draw_rect(rect, Color(0.1, 0.1, 0.18, 0.95))
	s.draw_rect(rect, Color(1, 0.85, 0.45, 0.9), false, 2.0)
	s.draw_string(font, Vector2(rect.position.x, rect.position.y + 36), text,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 20, Color.WHITE)
