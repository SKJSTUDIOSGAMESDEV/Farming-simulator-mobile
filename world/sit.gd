extends Area3D

@export var time_multiplier: float = 4.0
@export var seat_offset: Vector3 = Vector3(0.0, 0.45, 0.0)
@export var fallback_minutes_per_real_sec: float = 0.08 # Fallback speed agar DayNightCycle mein speed var na mile

var is_sitting: bool = false
var player_ref: Node3D = null
var saved_pos: Vector3 = Vector3.ZERO
var saved_eye: float = 1.58
var dn_ref: Node = null

var _detected_speed_prop: String = ""
var _orig_speed_val: float = 0.0
var _orig_process_mode: Node.ProcessMode = Node.PROCESS_MODE_INHERIT

var sit_hud: CanvasLayer = null
var sit_btn: Button = null
var live_clock_lbl: Label = null


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_find_day_night()
	_build_extra_sit_button()


func _find_day_night() -> void:
	if dn_ref != null and is_instance_valid(dn_ref):
		return
	dn_ref = get_tree().get_first_node_in_group("day_night_system")
	if dn_ref == null:
		dn_ref = get_tree().root.find_child("DayNightCycle", true, false)


func _build_extra_sit_button() -> void:
	sit_hud = CanvasLayer.new()
	sit_hud.name = "ChairSit4xHUD"
	sit_hud.layer = 16
	add_child(sit_hud)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	vbox.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vbox.grow_vertical = Control.GROW_DIRECTION_BEGIN
	vbox.offset_bottom = -85.0
	vbox.add_theme_constant_override("separation", 6)
	sit_hud.add_child(vbox)

	# Live increasing clock badge jab player chair par baitha ho
	live_clock_lbl = Label.new()
	live_clock_lbl.visible = false
	live_clock_lbl.text = "⏩ 4X TIME: DAY 1 | 07:00 AM"
	live_clock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	live_clock_lbl.add_theme_font_size_override("font_size", 16)
	live_clock_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.35))
	live_clock_lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.05))
	live_clock_lbl.add_theme_constant_override("outline_size", 6)
	vbox.add_child(live_clock_lbl)

	sit_btn = Button.new()
	sit_btn.visible = false
	sit_btn.text = "🪑 SIT DOWN"
	sit_btn.custom_minimum_size = Vector2(210, 48)
	sit_btn.focus_mode = Control.FOCUS_NONE
	sit_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	sit_btn.add_theme_font_size_override("font_size", 15)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.56, 0.88, 0.95)
	sb.border_color = Color(1.0, 1.0, 1.0, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(14)
	sit_btn.add_theme_stylebox_override("normal", sb)
	sit_btn.add_theme_stylebox_override("hover", sb)
	sit_btn.pressed.connect(_on_sit_button_pressed)
	vbox.add_child(sit_btn)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		player_ref = body
		if sit_btn:
			sit_btn.text = "🪑 SIT DOWN"
			sit_btn.visible = true


func _on_body_exited(body: Node3D) -> void:
	if body == player_ref and not is_sitting:
		player_ref = null
		if sit_btn:
			sit_btn.visible = false
		if live_clock_lbl:
			live_clock_lbl.visible = false


func _on_sit_button_pressed() -> void:
	if player_ref == null:
		return

	_find_day_night()

	if not is_sitting:
		# Sit Down + 4x Fast Time
		is_sitting = true
		saved_pos = player_ref.global_position
		player_ref.global_position = global_position + seat_offset
		if "eye_height" in player_ref:
			saved_eye = float(player_ref.eye_height)
			player_ref.eye_height = saved_eye * 0.72
		player_ref.set_physics_process(false)
		_toggle_4x_time(true)

		sit_btn.text = "🧍 STAND UP (4x)"
		var sb := sit_btn.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		sb.bg_color = Color(0.86, 0.34, 0.16, 0.95)
		sit_btn.add_theme_stylebox_override("normal", sb)
		sit_btn.add_theme_stylebox_override("hover", sb)
		if live_clock_lbl:
			live_clock_lbl.visible = true

		if player_ref.has_method("show_notification"):
			player_ref.show_notification("Chair par baith gaye! Time ab 4x fast badh raha hai.", 2.0)
	else:
		# Stand Up + Normal Time
		is_sitting = false
		_toggle_4x_time(false)
		if "eye_height" in player_ref:
			player_ref.eye_height = saved_eye
		player_ref.global_position = saved_pos
		player_ref.set_physics_process(true)

		sit_btn.text = "🪑 SIT DOWN"
		var sb := sit_btn.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
		sb.bg_color = Color(0.16, 0.56, 0.88, 0.95)
		sit_btn.add_theme_stylebox_override("normal", sb)
		sit_btn.add_theme_stylebox_override("hover", sb)
		if live_clock_lbl:
			live_clock_lbl.visible = false

		if player_ref.has_method("show_notification"):
			player_ref.show_notification("Uth gaye! Time wapas normal (1x) ho gaya.", 1.6)


func _process(delta: float) -> void:
	if not is_sitting:
		return

	_find_day_night()
	if dn_ref == null:
		return

	# Agar DayNightCycle mein koi speed variable nahi mila to seedha time_of_day ko 4x badhao!
	if _detected_speed_prop == "" and "time_of_day" in dn_ref:
		var extra_hours: float = (fallback_minutes_per_real_sec / 60.0) * (time_multiplier - 1.0) * delta
		var new_time: float = float(dn_ref.time_of_day) + extra_hours
		if new_time >= 24.0:
			new_time = fmod(new_time, 24.0)
			if "current_day" in dn_ref:
				dn_ref.current_day = int(dn_ref.current_day) + 1
				if dn_ref.has_signal("new_day_started"):
					dn_ref.new_day_started.emit(dn_ref.current_day)
		dn_ref.time_of_day = new_time

	# Live clock text update taaki player ko time badhta hua saaf dikhe
	if live_clock_lbl:
		if dn_ref.has_method("get_formatted_time"):
			live_clock_lbl.text = "⏩ 4X FAST: %s" % str(dn_ref.get_formatted_time())
		elif "time_of_day" in dn_ref:
			var t: float = float(dn_ref.time_of_day)
			var hr: int = int(floor(t))
			var mn: int = int(floor((t - float(hr)) * 60.0))
			var ap: String = "PM" if hr >= 12 else "AM"
			var h12: int = hr % 12
			if h12 == 0:
				h12 = 12
			live_clock_lbl.text = "⏩ 4X FAST: %02d:%02d %s" % [h12, mn, ap]


func _toggle_4x_time(enable: bool) -> void:
	_find_day_night()
	if dn_ref == null:
		return

	if enable:
		_orig_process_mode = dn_ref.process_mode
		dn_ref.process_mode = Node.PROCESS_MODE_ALWAYS
		_detected_speed_prop = ""
		# Sabhi possible speed variables ko check karke 4x karna
		for p in [
			"time_speed", "day_speed", "time_scale", "speed_multiplier",
			"minutes_per_second", "hours_per_second", "game_minutes_per_real_second",
			"time_progression_speed", "clock_speed"
		]:
			if p in dn_ref:
				var cur_v: float = float(dn_ref.get(p))
				if cur_v > 0.0:
					_detected_speed_prop = p
					_orig_speed_val = cur_v
					dn_ref.set(p, _orig_speed_val * time_multiplier)
					break
	else:
		dn_ref.process_mode = _orig_process_mode
		if _detected_speed_prop != "" and _detected_speed_prop in dn_ref:
			dn_ref.set(_detected_speed_prop, _orig_speed_val)
			_detected_speed_prop = ""


func _exit_tree() -> void:
	if is_sitting:
		_toggle_4x_time(false)
