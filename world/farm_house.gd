extends StaticBody3D

enum PlaceableType { CRATE, SOFA, CHAIR, BENCH, SCARECROW }

@export_group("Light Switch & Night Auto-Light Settings")
@export var auto_toggle_light_on_enter: bool = false
@export var auto_night_light_enabled: bool = true
@export var night_light_on_hour: float = 19.0  # Shaam 7:00 PM (19:00) par light show
@export var morning_light_off_hour: float = 7.0 # Subah 7:00 AM (7:00) par light hide

@export_group("Sleep Settings")
@export var earliest_sleep_hour: float = 12.0  # 12.0 = Dopahar 12:00 PM ke baad so sakta hai

@export_group("Custom .glb Models (Empty = Inbuilt 3D Model Banega)")
@export var crate_glb_model: PackedScene
@export var sofa_glb_model: PackedScene
@export var chair_glb_model: PackedScene
@export var bench_glb_model: PackedScene
@export var scarecrow_glb_model: PackedScene
@export var placed_model_scale: float = 1.0

var is_open: bool = false
var is_light_on: bool = false
var is_sleeping: bool = false
var _last_night_mode: int = -1 # -1 = uninitialized, 0 = day (hide), 1 = night (show)

var _player_near: Node = null
var _active_zone: String = ""  # "door", "switch", "bed"

# Placement Mode State
var _is_placing: bool = false
var _selected_place_type: int = PlaceableType.CRATE
var _place_rotation_deg: float = 0.0
var _ghost_node: Node3D = null
var _placed_props: Array[Dictionary] = []

var _place_hud: CanvasLayer
var _place_panel: PanelContainer
var _place_type_lbl: Label

const PROP_NAMES: Dictionary = {
	PlaceableType.CRATE: "Storage Crate",
	PlaceableType.SOFA: "Sofa",
	PlaceableType.CHAIR: "Kursi (Chair)",
	PlaceableType.BENCH: "Bench",
	PlaceableType.SCARECROW: "Scarecrow (Putla)"
}

const PROP_COSTS: Dictionary = {
	PlaceableType.CRATE: 50,
	PlaceableType.SOFA: 120,
	PlaceableType.CHAIR: 45,
	PlaceableType.BENCH: 75,
	PlaceableType.SCARECROW: 60
}

func _ready() -> void:
	add_to_group("farmhouse_door")
	add_to_group("farmhouse_builder")
	if has_node("OmniLight3D"):
		is_light_on = $OmniLight3D.visible
	elif has_node("light"):
		is_light_on = $light.visible
	_build_placement_hud()

func _process(_delta: float) -> void:
	if auto_night_light_enabled:
		_update_auto_night_lights()

	if _is_placing and _ghost_node != null:
		var player := get_tree().get_first_node_in_group("player") as Node3D
		if player != null:
			var tf := _compute_placement_transform(player)
			_ghost_node.global_transform = tf

# Shaam 7:00 PM (19:00) par light show aur Subah 7:00 AM (7:00) par light hide
func _update_auto_night_lights() -> void:
	var dn := get_tree().get_first_node_in_group("day_night_system")
	if dn == null or not ("time_of_day" in dn):
		return

	var hr: float = float(dn.time_of_day)
	var is_night_hours: bool = (hr >= night_light_on_hour or hr < morning_light_off_hour)
	var mode_now: int = 1 if is_night_hours else 0

	if mode_now != _last_night_mode:
		_last_night_mode = mode_now
		toggle_room_light(is_night_hours)

func _compute_placement_transform(player: Node3D) -> Transform3D:
	var cam: Camera3D = player.get("fps_camera") if ("fps_camera" in player) else null
	var origin: Vector3 = cam.global_position if cam != null else (player.global_position + Vector3(0.0, 1.4, 0.0))
	var fwd: Vector3 = -cam.global_transform.basis.z if cam != null else -player.global_transform.basis.z
	var target: Vector3 = origin + fwd.normalized() * 2.4
	target.y = player.global_position.y

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(origin, origin + fwd.normalized() * 4.5)
		q.exclude = [player.get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			var hit_norm: Vector3 = hit["normal"]
			if hit_norm.y > 0.65:
				target = hit_pos
			else:
				target = hit_pos + hit_norm * 0.45
				target.y = player.global_position.y

	var basis := Basis(Vector3.UP, deg_to_rad(_place_rotation_deg))
	return Transform3D(basis, target)

# ==========================================================
# BUILD / DECORATE UI (SOFA, KURSI, BENCH, SCARECROW, CRATE)
# ==========================================================
func _build_placement_hud() -> void:
	_place_hud = CanvasLayer.new()
	_place_hud.name = "HousePlacementHUD"
	_place_hud.layer = 13
	add_child(_place_hud)

	var top_center := HBoxContainer.new()
	top_center.set_anchors_preset(Control.PRESET_CENTER_TOP)
	top_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top_center.offset_top = 12.0
	top_center.add_theme_constant_override("separation", 8)
	_place_hud.add_child(top_center)

	var toggle_build_btn := Button.new()
	toggle_build_btn.text = "🏠 BUILD / DECOR"
	toggle_build_btn.custom_minimum_size = Vector2(146, 40)
	toggle_build_btn.focus_mode = Control.FOCUS_NONE
	toggle_build_btn.add_theme_font_size_override("font_size", 13)
	var b_sb := StyleBoxFlat.new()
	b_sb.bg_color = Color(0.16, 0.36, 0.62, 0.92)
	b_sb.border_color = Color(1.0, 1.0, 1.0, 0.7)
	b_sb.set_border_width_all(2); b_sb.set_corner_radius_all(12)
	toggle_build_btn.add_theme_stylebox_override("normal", b_sb)
	toggle_build_btn.add_theme_stylebox_override("hover", b_sb)
	toggle_build_btn.pressed.connect(_toggle_build_menu)
	top_center.add_child(toggle_build_btn)

	_place_panel = PanelContainer.new()
	_place_panel.visible = false
	_place_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_place_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_place_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_place_panel.offset_bottom = -64.0
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.09, 0.12, 0.17, 0.94)
	psb.border_color = Color(0.95, 0.72, 0.22, 0.9)
	psb.set_border_width_all(2); psb.set_corner_radius_all(14); psb.set_content_margin_all(10)
	_place_panel.add_theme_stylebox_override("panel", psb)
	_place_hud.add_child(_place_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_place_panel.add_child(vbox)

	_place_type_lbl = Label.new()
	_place_type_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place_type_lbl.add_theme_font_size_override("font_size", 13)
	_place_type_lbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.40))
	vbox.add_child(_place_type_lbl)

	var item_row := HBoxContainer.new()
	item_row.add_theme_constant_override("separation", 6)
	vbox.add_child(item_row)

	for t_id in [PlaceableType.CRATE, PlaceableType.SOFA, PlaceableType.CHAIR, PlaceableType.BENCH, PlaceableType.SCARECROW]:
		var ibtn := Button.new()
		ibtn.text = "%s\n(₹%d)" % [PROP_NAMES[t_id].split(" ")[0], int(PROP_COSTS[t_id])]
		ibtn.custom_minimum_size = Vector2(74, 42)
		ibtn.focus_mode = Control.FOCUS_NONE
		ibtn.add_theme_font_size_override("font_size", 11)
		var captured_type: int = t_id
		ibtn.pressed.connect(func():
			_select_placeable_type(captured_type)
		)
		item_row.add_child(ibtn)

	var ctrl_row := HBoxContainer.new()
	ctrl_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ctrl_row.add_theme_constant_override("separation", 8)
	vbox.add_child(ctrl_row)

	var rot_btn := Button.new()
	rot_btn.text = "ROTATE 45°"
	rot_btn.custom_minimum_size = Vector2(96, 36)
	rot_btn.focus_mode = Control.FOCUS_NONE
	rot_btn.pressed.connect(func():
		_place_rotation_deg = fmod(_place_rotation_deg + 45.0, 360.0)
	)
	ctrl_row.add_child(rot_btn)

	var place_btn := Button.new()
	place_btn.text = "PLACE HERE"
	place_btn.custom_minimum_size = Vector2(106, 36)
	place_btn.focus_mode = Control.FOCUS_NONE
	var p_ok := StyleBoxFlat.new(); p_ok.bg_color = Color(0.18, 0.65, 0.25); p_ok.set_corner_radius_all(8)
	place_btn.add_theme_stylebox_override("normal", p_ok)
	place_btn.pressed.connect(_confirm_place_prop)
	ctrl_row.add_child(place_btn)

	var remove_btn := Button.new()
	remove_btn.text = "REMOVE NEAR"
	remove_btn.custom_minimum_size = Vector2(106, 36)
	remove_btn.focus_mode = Control.FOCUS_NONE
	var p_del := StyleBoxFlat.new(); p_del.bg_color = Color(0.75, 0.20, 0.20); p_del.set_corner_radius_all(8)
	remove_btn.add_theme_stylebox_override("normal", p_del)
	remove_btn.pressed.connect(_remove_nearest_prop)
	ctrl_row.add_child(remove_btn)

func _toggle_build_menu() -> void:
	_is_placing = not _is_placing
	_place_panel.visible = _is_placing
	if _is_placing:
		_select_placeable_type(_selected_place_type)
	else:
		_clear_ghost()

func _select_placeable_type(t_id: int) -> void:
	_selected_place_type = t_id
	_place_type_lbl.text = "Selected: %s — Cost: ₹%d (Ghar ya Bahar Kahin Bhi Lagayein)" % [PROP_NAMES[t_id], int(PROP_COSTS[t_id])]
	_clear_ghost()
	_ghost_node = _create_prop_visual(t_id, true)
	add_child(_ghost_node)

func _clear_ghost() -> void:
	if _ghost_node != null and is_instance_valid(_ghost_node):
		_ghost_node.queue_free()
	_ghost_node = null

func _confirm_place_prop() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null:
		return
	var cost: int = int(PROP_COSTS[_selected_place_type])
	if "money" in player and int(player.money) < cost:
		if player.has_method("show_notification"):
			player.show_notification("Paise kam hain! %s ke liye ₹%d chahiye." % [PROP_NAMES[_selected_place_type], cost])
		return

	if "money" in player:
		player.money -= cost
		if player.has_method("_update_money_label"):
			player._update_money_label()

	var tf := _compute_placement_transform(player)
	_spawn_placed_prop(_selected_place_type, tf.origin, _place_rotation_deg)

	if player.has_method("show_notification"):
		player.show_notification("%s laga diya! (-₹%d)" % [PROP_NAMES[_selected_place_type], cost])
	var sm := get_node_or_null("/root/SaveManager")
	if sm:
		sm.save_full_game(sm.active_slot, true)

func _spawn_placed_prop(t_id: int, world_pos: Vector3, rot_deg: float) -> void:
	var holder := StaticBody3D.new()
	holder.add_to_group("placed_house_props")
	var vis := _create_prop_visual(t_id, false)
	holder.add_child(vis)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	match t_id:
		PlaceableType.SOFA:
			box.size = Vector3(1.8, 0.85, 0.85)
			col.position = Vector3(0.0, 0.425, 0.0)
		PlaceableType.BENCH:
			box.size = Vector3(1.6, 0.55, 0.55)
			col.position = Vector3(0.0, 0.275, 0.0)
		PlaceableType.CHAIR:
			box.size = Vector3(0.6, 0.85, 0.6)
			col.position = Vector3(0.0, 0.425, 0.0)
		PlaceableType.SCARECROW:
			box.size = Vector3(0.5, 1.9, 0.5)
			col.position = Vector3(0.0, 0.95, 0.0)
		_:
			box.size = Vector3(0.85, 0.85, 0.85)
			col.position = Vector3(0.0, 0.425, 0.0)
	col.shape = box
	holder.add_child(col)

	add_child(holder)
	holder.global_position = world_pos
	holder.global_rotation_degrees = Vector3(0.0, rot_deg, 0.0)

	if t_id == PlaceableType.CRATE:
		var world_root := get_tree().current_scene
		if world_root != null and world_root.has_method("attach_crate_interaction"):
			world_root.attach_crate_interaction(holder)

	_placed_props.append({
		"type": t_id,
		"pos": world_pos,
		"rot_y": rot_deg,
		"node": holder
	})

func _remove_nearest_prop() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player == null or _placed_props.is_empty():
		return
	var best_idx: int = -1
	var best_dist: float = 3.2
	for i in range(_placed_props.size()):
		var n: Node3D = _placed_props[i]["node"]
		if is_instance_valid(n):
			var d: float = player.global_position.distance_to(n.global_position)
			if d < best_dist:
				best_dist = d
				best_idx = i
	if best_idx != -1:
		var entry: Dictionary = _placed_props[best_idx]
		var node_ref: Node3D = entry["node"]
		var refund: int = int(PROP_COSTS[int(entry["type"])] * 0.75)
		if is_instance_valid(node_ref):
			node_ref.queue_free()
		_placed_props.remove_at(best_idx)
		if "money" in player:
			player.money += refund
			if player.has_method("_update_money_label"):
				player._update_money_label()
		if player.has_method("show_notification"):
			player.show_notification("Item hata diya! Refund: +₹%d" % refund)
		var sm := get_node_or_null("/root/SaveManager")
		if sm:
			sm.save_full_game(sm.active_slot, true)

func export_placed_props() -> Array:
	var out: Array = []
	for p in _placed_props:
		if is_instance_valid(p["node"]):
			out.append({
				"type": int(p["type"]),
				"pos": p["pos"],
				"rot_y": float(p["rot_y"])
			})
	return out

func import_placed_props(saved_arr: Array) -> void:
	for p in _placed_props:
		if is_instance_valid(p["node"]):
			p["node"].queue_free()
	_placed_props.clear()
	for item in saved_arr:
		var t_id: int = int(item.get("type", PlaceableType.CRATE))
		var pos: Vector3 = item.get("pos", Vector3.ZERO)
		var rot_y: float = float(item.get("rot_y", 0.0))
		_spawn_placed_prop(t_id, pos, rot_y)

# ==========================================================
# INBUILT 3D MODELS + INSPECTOR .GLB OVERRIDE FOR ALL PROPS
# ==========================================================
func _create_prop_visual(t_id: int, is_ghost: bool) -> Node3D:
	var custom_scene: PackedScene = null
	match t_id:
		PlaceableType.CRATE: custom_scene = crate_glb_model
		PlaceableType.SOFA: custom_scene = sofa_glb_model
		PlaceableType.CHAIR: custom_scene = chair_glb_model
		PlaceableType.BENCH: custom_scene = bench_glb_model
		PlaceableType.SCARECROW: custom_scene = scarecrow_glb_model

	var root := Node3D.new()
	if custom_scene != null:
		var inst := custom_scene.instantiate() as Node3D
		if inst != null:
			inst.scale = Vector3.ONE * placed_model_scale
			root.add_child(inst)
			if is_ghost:
				_apply_ghost_tint(root)
			return root

	var wood_mat := _make_prop_mat(Color(0.55, 0.33, 0.14), is_ghost)
	var dark_wood := _make_prop_mat(Color(0.36, 0.20, 0.08), is_ghost)
	var cushion_mat := _make_prop_mat(Color(0.76, 0.24, 0.22), is_ghost)
	var straw_mat := _make_prop_mat(Color(0.92, 0.78, 0.28), is_ghost)
	var shirt_mat := _make_prop_mat(Color(0.22, 0.48, 0.78), is_ghost)

	match t_id:
		PlaceableType.CRATE:
			_add_box(root, Vector3(0.82, 0.78, 0.82), Vector3(0, 0.39, 0), wood_mat)
			for by in [0.12, 0.40, 0.68]:
				_add_box(root, Vector3(0.86, 0.08, 0.86), Vector3(0, by, 0), dark_wood)
		PlaceableType.SOFA:
			_add_box(root, Vector3(1.80, 0.24, 0.82), Vector3(0, 0.20, 0), dark_wood)
			_add_box(root, Vector3(1.66, 0.18, 0.72), Vector3(0, 0.38, 0.03), cushion_mat)
			_add_box(root, Vector3(1.80, 0.56, 0.20), Vector3(0, 0.58, -0.31), cushion_mat)
			_add_box(root, Vector3(0.18, 0.44, 0.82), Vector3(-0.82, 0.44, 0), dark_wood)
			_add_box(root, Vector3(0.18, 0.44, 0.82), Vector3(0.82, 0.44, 0), dark_wood)
		PlaceableType.CHAIR:
			_add_box(root, Vector3(0.54, 0.08, 0.54), Vector3(0, 0.44, 0), wood_mat)
			_add_box(root, Vector3(0.54, 0.48, 0.08), Vector3(0, 0.70, -0.23), wood_mat)
			for lx in [-0.22, 0.22]:
				for lz in [-0.22, 0.22]:
					_add_box(root, Vector3(0.07, 0.44, 0.07), Vector3(lx, 0.22, lz), dark_wood)
		PlaceableType.BENCH:
			_add_box(root, Vector3(1.60, 0.09, 0.52), Vector3(0, 0.46, 0), wood_mat)
			_add_box(root, Vector3(0.12, 0.46, 0.46), Vector3(-0.66, 0.23, 0), dark_wood)
			_add_box(root, Vector3(0.12, 0.46, 0.46), Vector3(0.66, 0.23, 0), dark_wood)
		PlaceableType.SCARECROW:
			_add_box(root, Vector3(0.09, 1.85, 0.09), Vector3(0, 0.925, 0), dark_wood)
			_add_box(root, Vector3(1.25, 0.08, 0.08), Vector3(0, 1.32, 0), dark_wood)
			_add_box(root, Vector3(0.46, 0.58, 0.24), Vector3(0, 1.24, 0), shirt_mat)
			var head := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.18; sm.height = 0.36; sm.radial_segments = 10; sm.rings = 6
			sm.material = straw_mat; head.mesh = sm; head.position = Vector3(0, 1.68, 0)
			root.add_child(head)
			var hat := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.12; cm.bottom_radius = 0.32; cm.height = 0.16; cm.radial_segments = 10
			cm.material = wood_mat; hat.mesh = cm; hat.position = Vector3(0, 1.86, 0)
			root.add_child(hat)

	return root

func _make_prop_mat(col: Color, is_ghost: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	if is_ghost:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.25, 0.95, 0.45, 0.48)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mat.albedo_color = col
		mat.roughness = 0.80
	return mat

func _apply_ghost_tint(node: Node) -> void:
	var ghost_mat := _make_prop_mat(Color.GREEN, true)
	if node is MeshInstance3D:
		node.material_override = ghost_mat
	for c in node.get_children():
		_apply_ghost_tint(c)

func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: StandardMaterial3D) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz; bm.material = mat
	m.mesh = bm; m.position = pos
	parent.add_child(m)

# ==========================================================
# 1. DOOR OPEN / CLOSE
# ==========================================================
func Opening(b: bool) -> void:
	is_open = b
	var target_deg: float = -90.0 if b else 0.0

	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_SINE)
	tw.set_ease(Tween.EASE_OUT)
	if has_node("door"):
		tw.tween_property($door, "rotation_degrees:y", target_deg, 0.35)
	if has_node("door_c"):
		tw.tween_property($door_c, "rotation_degrees:y", target_deg, 0.35)

func _on_door_2_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		_connect_player_zone(body, "door", "HAND dabayein darwaza kholne/band karne ke liye")

func _on_door_2_body_exited(body: Node3D) -> void:
	if body == _player_near and _active_zone == "door":
		_disconnect_player_zone(body)

# ==========================================================
# 2. ROOM LIGHT SWITCH (7:00 PM AUTO SHOW, 7:00 AM AUTO HIDE + MANUAL)
# ==========================================================
func toggle_room_light(turn_on: bool = not is_light_on) -> void:
	is_light_on = turn_on
	if has_node("OmniLight3D"):
		$OmniLight3D.visible = is_light_on
	if has_node("light"):
		if is_light_on:
			$light.show()
		else:
			$light.hide()

func _on_shuffech_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		if auto_toggle_light_on_enter:
			toggle_room_light(true)
			if body.has_method("show_notification"):
				body.show_notification("Light ON", 1.2)
		else:
			_connect_player_zone(body, "switch", "HAND dabayein Light ON/OFF karne ke liye")

func _on_shuffech_body_exited(body: Node3D) -> void:
	if body.is_in_group("player"):
		if auto_toggle_light_on_enter:
			toggle_room_light(false)
		elif body == _player_near and _active_zone == "switch":
			_disconnect_player_zone(body)

# ==========================================================
# 3. BED SLEEP SYSTEM (12:00 PM+ OR ANYTIME IN RAIN/STORM)
# ==========================================================
func _on_bead_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		_connect_player_zone(body, "bed", "HAND dabayein sone ke liye (12:00 PM+ ya Rain/Storm)")

func _on_bead_body_exited(body: Node3D) -> void:
	if body == _player_near and _active_zone == "bed":
		_disconnect_player_zone(body)

func _can_sleep_now() -> Dictionary:
	var dn := get_tree().get_first_node_in_group("day_night_system")
	if dn == null:
		return {"ok": true, "reason": ""}

	var hr: float = float(dn.get("time_of_day")) if ("time_of_day" in dn) else 18.0
	var weather_idx: int = int(dn.get("current_weather")) if ("current_weather" in dn) else 0
	var is_rain_or_storm: bool = (weather_idx == 2 or weather_idx == 3)

	# Rain ya Storm mein koi time limit nahi -> Kabhi bhi so sakte hain!
	if is_rain_or_storm:
		return {"ok": true, "reason": "Barish/Toofan ke mausam mein aaram kar rahe hain..."}

	# 12:00 PM (12.0) ke baad so sakte hain (subah 6:00 AM se 12:00 PM tak nahi)
	if hr >= 6.0 and hr < earliest_sleep_hour:
		return {
			"ok": false,
			"reason": "Abhi subah hai! Dopahar 12:00 PM ke baad ya Rain/Storm mein so sakte hain."
		}

	return {"ok": true, "reason": "So rahe hain... (Subah ho rahi hai)"}

func _start_sleep_sequence(player: Node) -> void:
	if is_sleeping or player == null:
		return

	var check := _can_sleep_now()
	if not bool(check["ok"]):
		if player.has_method("show_notification"):
			player.show_notification(str(check["reason"]), 2.6)
		return

	is_sleeping = true
	var sleep_msg: String = str(check["reason"])

	var sleep_cam: Camera3D = get_node_or_null("sleep_camera") as Camera3D
	var orig_cam_tf: Transform3D
	var orig_cam_fov: float = 75.0
	var player_cam: Camera3D = player.get("fps_camera") if ("fps_camera" in player) else null

	if sleep_cam != null:
		orig_cam_tf = sleep_cam.global_transform
		orig_cam_fov = sleep_cam.fov

		if player_cam != null:
			sleep_cam.global_transform = player_cam.global_transform
			sleep_cam.fov = player_cam.fov

		sleep_cam.current = true

		var lie_mid_tf := orig_cam_tf.translated_local(Vector3(0.0, 0.25, 0.15))
		lie_mid_tf.basis = lie_mid_tf.basis.rotated(lie_mid_tf.basis.z.normalized(), deg_to_rad(8.0))

		var cam_tw := create_tween()
		cam_tw.set_trans(Tween.TRANS_CUBIC)
		cam_tw.set_ease(Tween.EASE_IN_OUT)
		cam_tw.tween_property(sleep_cam, "global_transform", lie_mid_tf, 0.55)
		cam_tw.parallel().tween_property(sleep_cam, "fov", orig_cam_fov - 6.0, 0.55)
		cam_tw.tween_property(sleep_cam, "global_transform", orig_cam_tf, 0.65)
		cam_tw.parallel().tween_property(sleep_cam, "fov", orig_cam_fov, 0.65)

	var fade_layer := CanvasLayer.new()
	fade_layer.layer = 100
	add_child(fade_layer)

	var black_rect := ColorRect.new()
	black_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	black_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	black_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	fade_layer.add_child(black_rect)

	var sleep_lbl := Label.new()
	sleep_lbl.text = sleep_msg
	sleep_lbl.set_anchors_preset(Control.PRESET_CENTER)
	sleep_lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
	sleep_lbl.grow_vertical = Control.GROW_DIRECTION_BOTH
	sleep_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sleep_lbl.add_theme_font_size_override("font_size", 21)
	sleep_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.65))
	sleep_lbl.modulate.a = 0.0
	fade_layer.add_child(sleep_lbl)

	var tw_in := create_tween().set_parallel(true)
	tw_in.tween_property(black_rect, "color:a", 1.0, 1.05)
	tw_in.tween_property(sleep_lbl, "modulate:a", 1.0, 0.85)
	await tw_in.finished

	var dn := get_tree().get_first_node_in_group("day_night_system")
	if dn and "time_of_day" in dn and "current_day" in dn:
		if float(dn.time_of_day) >= 6.0:
			dn.current_day += 1
		dn.time_of_day = 6.01
		if dn.has_signal("new_day_started"):
			dn.new_day_started.emit(dn.current_day)
		if dn.has_method("_pick_random_weather") and bool(dn.get("auto_change_weather")):
			dn._pick_random_weather()

	if "stamina" in player and "max_stat_value" in player:
		player.stamina = float(player.max_stat_value)
	if "hp" in player:
		player.hp = minf(100.0, float(player.hp) + 35.0)
	if player.has_method("_update_survival_hud"):
		player._update_survival_hud()
	if player.has_method("save_player_data"):
		player.save_player_data()

	await get_tree().create_timer(0.85).timeout

	if sleep_cam != null and player_cam != null:
		var wake_tw := create_tween()
		wake_tw.set_trans(Tween.TRANS_SINE)
		wake_tw.set_ease(Tween.EASE_OUT)
		wake_tw.tween_property(sleep_cam, "global_transform", player_cam.global_transform, 0.70)
		wake_tw.parallel().tween_property(sleep_cam, "fov", player_cam.fov, 0.70)

	var tw_out := create_tween().set_parallel(true)
	tw_out.tween_property(black_rect, "color:a", 0.0, 0.75)
	tw_out.tween_property(sleep_lbl, "modulate:a", 0.0, 0.50)
	await tw_out.finished

	if sleep_cam != null:
		sleep_cam.global_transform = orig_cam_tf
		sleep_cam.fov = orig_cam_fov
	if player_cam != null:
		player_cam.current = true
	elif sleep_cam != null:
		sleep_cam.current = false

	fade_layer.queue_free()
	is_sleeping = false
	if player.has_method("show_notification"):
		player.show_notification("Good Morning! Naya din shuru ho gaya hai.", 2.4)

func _connect_player_zone(body: Node, zone_name: String, hint_msg: String) -> void:
	_player_near = body
	_active_zone = zone_name
	if body.has_signal("interact_pressed") and not body.interact_pressed.is_connected(_on_player_hand_pressed):
		body.interact_pressed.connect(_on_player_hand_pressed)
	if body.has_method("show_notification"):
		body.show_notification(hint_msg, 1.8)

func _disconnect_player_zone(body: Node) -> void:
	if body.has_signal("interact_pressed") and body.interact_pressed.is_connected(_on_player_hand_pressed):
		body.interact_pressed.disconnect(_on_player_hand_pressed)
	_player_near = null
	_active_zone = ""

func _on_player_hand_pressed() -> void:
	if _player_near == null or is_sleeping:
		return

	match _active_zone:
		"door":
			Opening(not is_open)
			if _player_near.has_method("show_notification"):
				_player_near.show_notification("Darwaza Khola" if is_open else "Darwaza Band Kiya", 1.4)
		"switch":
			toggle_room_light()
			if _player_near.has_method("show_notification"):
				_player_near.show_notification("Room Light ON" if is_light_on else "Room Light OFF", 1.4)
		"bed":
			_start_sleep_sequence(_player_near)
