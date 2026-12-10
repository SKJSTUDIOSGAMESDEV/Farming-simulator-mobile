extends Node3D

# --- Blender ke 4 Wheels ---
@onready var wheel_fl: Node3D = $Pickup
@onready var wheel_fr: Node3D = $Pickup_001
@onready var wheel_rl: Node3D = $Pickup_002
@onready var wheel_rr: Node3D = $Pickup_003

# --- PathFollow3D & Orientation Settings ---
@export_group("PathFollow3D Route Settings")
@export var path_follow: PathFollow3D
@export_enum("-Z (Godot Default)", "+Z", "+X (Blender Front)", "-X") var model_forward_axis: int = 0
@export var drive_speed: float = 7.5
@export var wheel_radius: float = 0.35

# --- Daily Schedule (10:00 AM Aana, 3:00 PM Jaana, 7:00 PM Payment) ---
@export_group("Daily Schedule (24-Hour Format)")
@export var arrival_hour: float = 10.0   # 10:00 AM
@export var departure_hour: float = 15.0 # 3:00 PM (15:00)
@export var payout_hour: float = 19.0    # 7:00 PM (19:00)

# --- Area3D Interaction Settings ---
@export_group("Player Interaction Area3D")
@export var interact_radius: float = 4.5
@export var interact_offset: Vector3 = Vector3(0.0, 0.5, 1.2)

# --- Cargo / Digi Boxes ---
@export_group("Cargo & Digi Boxes")
@export var max_cargo_boxes: int = 12
@export var digi_start_offset: Vector3 = Vector3(-0.45, 0.85, 0.35)
@export var box_spacing: Vector3 = Vector3(0.45, 0.35, 0.55)
@export var digi_columns_x: int = 3
@export var digi_rows_z: int = 2

# --- CropData Based Exact Profit (+2 Rs per Seed Yield) ---
@export_group("CropData Pricing & Payment")
@export var crop_catalog: Array[CropData] = []
@export var pickup_profit_per_seed: int = 2

enum State { OFF_DUTY_GARAGE, ARRIVING, WAITING_LOAD, DEPARTING }
var current_state: State = State.OFF_DUTY_GARAGE

var visited_today: bool = false
var last_saved_day: int = 1
var bob_time: float = 0.0
var base_local_y: float = 0.0
var is_player_inside_area: bool = false
var _is_restored_from_save: bool = false

# Exact Float Accumulator
var exact_trip_total_float: float = 0.0
var exact_trip_profit_float: float = 0.0

# Cargo & Same-Day 7:00 PM Payment
var loaded_boxes_count: int = 0
var current_trip_amount: int = 0
var pending_payout_amount: int = 0
var digi_box_nodes: Array[MeshInstance3D] = []

# Bag Selector Popup UI
var selector_layer: CanvasLayer = null
var selector_panel: PanelContainer = null
var selector_list_vbox: VBoxContainer = null
var selector_summary_lbl: Label = null
var selected_quantities: Dictionary = {}

# References
var player_ref: Node = null
var day_night_ref: DayNightCycle = null
var interact_area: Area3D = null
var status_label_3d: Label3D = null


func _ready() -> void:
	add_to_group("interactable")
	add_to_group("buyer_pickup")
	add_to_group("saveable")

	
	_resolve_path_follow()
	base_local_y = position.y
	_apply_model_axis_offset(false)
	_setup_digi_visual_pool()
	_setup_interaction_area3d()
	_build_crop_selector_ui()
	_hide_in_garage()
	call_deferred("_find_game_managers_and_load")


func _resolve_path_follow() -> void:
	if path_follow != null:
		return
	var p: Node = get_parent()
	while p != null:
		if p is PathFollow3D:
			path_follow = p as PathFollow3D
			break
		p = p.get_parent()

	if path_follow != null:
		path_follow.loop = false
		path_follow.rotation_mode = PathFollow3D.ROTATION_Y


func _find_game_managers_and_load() -> void:
	player_ref = get_tree().get_first_node_in_group("player")
	if player_ref == null:
		player_ref = get_tree().root.find_child("Player", true, false)

	day_night_ref = get_tree().get_first_node_in_group("day_night_system") as DayNightCycle
	if day_night_ref == null:
		day_night_ref = get_tree().root.find_child("DayNightCycle", true, false) as DayNightCycle

	if day_night_ref and not day_night_ref.new_day_started.is_connected(_on_new_day_started):
		day_night_ref.new_day_started.connect(_on_new_day_started)

	_sync_all_crop_resources()
	# Scene ready hote hi saved pickup state restore karo!
	load_pickup_from_disk()


func _sync_all_crop_resources() -> void:
	if player_ref and "registered_crops" in player_ref:
		for c in player_ref.registered_crops:
			if c != null and not crop_catalog.has(c):
				crop_catalog.append(c)

	for area in get_tree().get_nodes_in_group("farm_plot_areas"):
		if "available_crops" in area:
			for c in area.available_crops:
				if c != null and not crop_catalog.has(c):
					crop_catalog.append(c)


func _find_crop_data_for_harvest(harvest_id: String) -> CropData:
	_sync_all_crop_resources()
	for c in crop_catalog:
		if c != null and c.harvest_item_id == harvest_id:
			return c
	return null


func _get_per_crop_rates(harvest_item_id: String) -> Dictionary:
	var crop_res: CropData = _find_crop_data_for_harvest(harvest_item_id)
	if crop_res != null:
		var safe_yield: float = float(maxi(1, crop_res.harvest_yield))
		var seed_cost: float = float(crop_res.seed_buy_price)
		var total_return_per_seed: float = seed_cost + float(pickup_profit_per_seed)
		return {
			"rate": total_return_per_seed / safe_yield,
			"profit": float(pickup_profit_per_seed) / safe_yield
		}

	var fallback_rate: float = 7.0
	if player_ref and "bag_items" in player_ref and player_ref.bag_items.has(harvest_item_id):
		var entry = player_ref.bag_items[harvest_item_id]
		if entry is Dictionary and entry.has("sell_price"):
			fallback_rate = maxf(1.0, float(entry["sell_price"]) - 1.0)
	return {
		"rate": fallback_rate,
		"profit": 0.5
	}


func _apply_model_axis_offset(is_returning: bool) -> void:
	var base_rot: float = 0.0
	match model_forward_axis:
		1: base_rot = PI          # +Z
		2: base_rot = PI * 0.5    # +X (Blender Front)
		3: base_rot = -PI * 0.5   # -X
		_: base_rot = 0.0         # -Z (Godot Default)
	rotation.y = base_rot + (PI if is_returning else 0.0)


func _setup_digi_visual_pool() -> void:
	var shared_box_mesh := BoxMesh.new()
	shared_box_mesh.size = Vector3(0.40, 0.32, 0.48)

	var shared_box_mat := StandardMaterial3D.new()
	shared_box_mat.albedo_color = Color(0.76, 0.56, 0.30)
	shared_box_mat.roughness = 0.85

	var boxes_container := Node3D.new()
	boxes_container.name = "DigiCargoBoxes"
	add_child(boxes_container)

	for i in range(max_cargo_boxes):
		var box := MeshInstance3D.new()
		box.mesh = shared_box_mesh
		box.material_override = shared_box_mat
		box.visible = false

		var layer_size: int = digi_columns_x * digi_rows_z
		var layer: int = i / layer_size
		var rem: int = i % layer_size
		var col_x: int = rem % digi_columns_x
		var row_z: int = rem / digi_columns_x

		box.position = digi_start_offset + Vector3(
			col_x * box_spacing.x,
			layer * box_spacing.y,
			row_z * box_spacing.z
		)
		boxes_container.add_child(box)
		digi_box_nodes.append(box)


func _refresh_digi_boxes_visibility() -> void:
	for i in range(digi_box_nodes.size()):
		digi_box_nodes[i].visible = (i < loaded_boxes_count)


func _setup_interaction_area3d() -> void:
	interact_area = Area3D.new()
	interact_area.name = "BuyerInteractArea"
	interact_area.position = interact_offset
	interact_area.monitoring = true
	interact_area.monitorable = true
	interact_area.add_to_group("interactable")

	var col := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = interact_radius
	col.shape = sphere
	interact_area.add_child(col)
	add_child(interact_area)

	interact_area.body_entered.connect(_on_area_body_entered)
	interact_area.body_exited.connect(_on_area_body_exited)

	status_label_3d = Label3D.new()
	status_label_3d.position = Vector3(0, 2.3, 0)
	status_label_3d.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	status_label_3d.font_size = 34
	status_label_3d.outline_size = 8
	status_label_3d.modulate = Color(1.0, 0.95, 0.75)
	add_child(status_label_3d)


func _on_area_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") or body == player_ref or body.name == "Player":
		player_ref = body
		is_player_inside_area = true
		if "nearby_interactable" in body:
			body.nearby_interactable = self
		if "current_interactable" in body:
			body.current_interactable = self
		_update_3d_status_text()


func _on_area_body_exited(body: Node3D) -> void:
	if body == player_ref or body.is_in_group("player") or body.name == "Player":
		is_player_inside_area = false
		_close_selector_popup()
		if "nearby_interactable" in body and body.nearby_interactable == self:
			body.nearby_interactable = null
		if "current_interactable" in body and body.current_interactable == self:
			body.current_interactable = null
		_update_3d_status_text()


func _process(delta: float) -> void:
	if day_night_ref == null or not _is_restored_from_save:
		return

	var current_hour: float = day_night_ref.time_of_day

	# 1. Subah 10:00 AM Schedule Check (sirf tab aayega jab aaj pehle se nahi aaya ho)
	if current_state == State.OFF_DUTY_GARAGE and not visited_today:
		if current_hour >= arrival_hour and current_hour < departure_hour:
			_start_arrival()

	# 2. Dopahar 3:00 PM (15:00) Departure Deadline Check
	if current_state in [State.ARRIVING, State.WAITING_LOAD]:
		if current_hour >= departure_hour:
			_close_selector_popup()
			_start_departure()

	# 3. Shaam 7:00 PM (19:00) Same-Day Payment Payout Check
	if pending_payout_amount > 0 and current_hour >= payout_hour:
		_credit_pending_payout()

	if current_state == State.OFF_DUTY_GARAGE or path_follow == null:
		return

	match current_state:
		State.ARRIVING:
			var dist_left: float = _get_total_path_length() - path_follow.progress
			var speed_factor: float = clampf(dist_left / 5.0, 0.35, 1.0)
			var step: float = drive_speed * speed_factor * delta

			path_follow.progress += step
			_animate_wheels_and_suspension(step, delta)

			if path_follow.progress_ratio >= 0.999:
				path_follow.progress_ratio = 1.0
				position.y = base_local_y
				current_state = State.WAITING_LOAD
				_update_3d_status_text()
				save_pickup_to_disk()

		State.WAITING_LOAD:
			bob_time += delta * 18.0
			position.y = base_local_y + sin(bob_time) * 0.006
			_update_3d_status_text()

		State.DEPARTING:
			var step: float = drive_speed * delta
			path_follow.progress = maxf(0.0, path_follow.progress - step)
			_animate_wheels_and_suspension(step, delta)

			if path_follow.progress_ratio <= 0.001:
				path_follow.progress_ratio = 0.0
				_finish_departure_and_schedule_7pm_payment()


func _get_total_path_length() -> float:
	var p := path_follow.get_parent() as Path3D
	if p and p.curve:
		return maxf(p.curve.get_baked_length(), 1.0)
	return 50.0


func _animate_wheels_and_suspension(distance_moved: float, delta: float) -> void:
	var rot_angle: float = -(distance_moved / wheel_radius)
	for w in [wheel_fl, wheel_fr, wheel_rl, wheel_rr]:
		if w != null:
			w.rotate_x(rot_angle)

	bob_time += delta * 14.0
	position.y = base_local_y + absf(sin(bob_time)) * 0.025


func _start_arrival() -> void:
	_resolve_path_follow()
	if path_follow == null:
		return

	visited_today = true
	if day_night_ref:
		last_saved_day = day_night_ref.current_day
	path_follow.progress_ratio = 0.0
	_apply_model_axis_offset(false)
	visible = true
	if interact_area:
		interact_area.monitoring = true
	current_state = State.ARRIVING
	_update_3d_status_text()
	save_pickup_to_disk()


func _start_departure() -> void:
	if current_state == State.DEPARTING or current_state == State.OFF_DUTY_GARAGE:
		return

	_resolve_path_follow()
	_apply_model_axis_offset(true)
	current_state = State.DEPARTING
	_update_3d_status_text()
	save_pickup_to_disk()


func _finish_departure_and_schedule_7pm_payment() -> void:
	var trip_payout: int = int(round(exact_trip_total_float))
	if trip_payout > 0:
		pending_payout_amount += trip_payout
		if player_ref and player_ref.has_method("show_notification"):
			player_ref.show_notification("Buyer saman lekar gaya! ₹%d aaj shaam 7:00 PM par mil jayega." % trip_payout, 3.0)

	exact_trip_total_float = 0.0
	exact_trip_profit_float = 0.0
	current_trip_amount = 0
	loaded_boxes_count = 0
	_refresh_digi_boxes_visibility()
	_hide_in_garage()
	save_pickup_to_disk()


func _credit_pending_payout() -> void:
	if pending_payout_amount <= 0:
		return
	var amount: int = pending_payout_amount
	pending_payout_amount = 0
	save_pickup_to_disk()

	if player_ref and "money" in player_ref:
		player_ref.money += amount
		if player_ref.has_signal("money_changed"):
			player_ref.money_changed.emit(player_ref.money)
		if player_ref.has_method("_update_money_label"):
			player_ref._update_money_label()
		if player_ref.has_method("save_player_data"):
			player_ref.save_player_data()
		if player_ref.has_method("show_notification"):
			player_ref.show_notification("Bank Credit +₹%d! Buyer Pickup ka payment aa gaya." % amount, 3.4)


func _hide_in_garage() -> void:
	current_state = State.OFF_DUTY_GARAGE
	visible = false
	is_player_inside_area = false
	if interact_area:
		interact_area.monitoring = false
	if status_label_3d:
		status_label_3d.text = ""


# ==============================================================================
# INTERACT: Bag Crop Selector Popup Kholna
# ==============================================================================
func interact(player: Node = null) -> void:
	if player != null:
		player_ref = player

	if current_state != State.WAITING_LOAD:
		return

	if loaded_boxes_count >= max_cargo_boxes:
		if player_ref and player_ref.has_method("show_notification"):
			player_ref.show_notification("Pickup digi poori bhar chuki hai (%d/%d)!" % [loaded_boxes_count, max_cargo_boxes], 2.0)
		return

	if _get_total_crops_in_bag() <= 0:
		if player_ref and player_ref.has_method("show_notification"):
			player_ref.show_notification("Bag mein koi harvested crop nahi hai!", 2.0)
		return

	_open_selector_popup()


func _build_crop_selector_ui() -> void:
	selector_layer = CanvasLayer.new()
	selector_layer.name = "BuyerCropSelectorLayer"
	selector_layer.layer = 20
	add_child(selector_layer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selector_layer.add_child(center)

	selector_panel = PanelContainer.new()
	selector_panel.visible = false
	selector_panel.custom_minimum_size = Vector2(490, 390)
	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color(0.09, 0.12, 0.16, 0.97)
	p_style.border_color = Color(0.95, 0.68, 0.18, 1.0)
	p_style.set_border_width_all(3)
	p_style.set_corner_radius_all(18)
	p_style.set_content_margin_all(14)
	selector_panel.add_theme_stylebox_override("panel", p_style)
	center.add_child(selector_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	selector_panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	vbox.add_child(hdr)

	var title := Label.new()
	title.text = "🚚 BUYER PICKUP — BAG SE FASAL CHUNEIN"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	hdr.add_child(title)

	var close_btn := Button.new()
	close_btn.text = " ✕ "
	close_btn.custom_minimum_size = Vector2(38, 34)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(_close_selector_popup)
	hdr.add_child(close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	selector_list_vbox = VBoxContainer.new()
	selector_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selector_list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(selector_list_vbox)

	selector_summary_lbl = Label.new()
	selector_summary_lbl.text = "Selected: 0 Boxes | Payment 7:00 PM: ₹0"
	selector_summary_lbl.add_theme_font_size_override("font_size", 13)
	selector_summary_lbl.add_theme_color_override("font_color", Color(0.55, 1.0, 0.65))
	vbox.add_child(selector_summary_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var load_btn := Button.new()
	load_btn.text = "📦 PICKUP MEIN LOAD KAREIN"
	load_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	load_btn.custom_minimum_size = Vector2(0, 42)
	load_btn.focus_mode = Control.FOCUS_NONE
	var l_sb := StyleBoxFlat.new()
	l_sb.bg_color = Color(0.18, 0.66, 0.28, 1.0)
	l_sb.set_corner_radius_all(10)
	load_btn.add_theme_stylebox_override("normal", l_sb)
	load_btn.add_theme_stylebox_override("hover", l_sb)
	load_btn.pressed.connect(func(): _confirm_load_selected_crops(false))
	btn_row.add_child(load_btn)

	var send_now_btn := Button.new()
	send_now_btn.text = "🚚 LOAD & BHEJ DEIN"
	send_now_btn.custom_minimum_size = Vector2(165, 42)
	send_now_btn.focus_mode = Control.FOCUS_NONE
	var s_sb := StyleBoxFlat.new()
	s_sb.bg_color = Color(0.86, 0.50, 0.14, 1.0)
	s_sb.set_corner_radius_all(10)
	send_now_btn.add_theme_stylebox_override("normal", s_sb)
	send_now_btn.add_theme_stylebox_override("hover", s_sb)
	send_now_btn.pressed.connect(func(): _confirm_load_selected_crops(true))
	btn_row.add_child(send_now_btn)


func _open_selector_popup() -> void:
	if selector_panel == null:
		return
	selected_quantities.clear()
	_refresh_selector_popup_ui()
	selector_panel.visible = true


func _close_selector_popup() -> void:
	if selector_panel:
		selector_panel.visible = false
	selected_quantities.clear()


func _get_total_selected_boxes() -> int:
	var sum: int = 0
	for k in selected_quantities.keys():
		sum += int(selected_quantities[k])
	return sum


func _refresh_selector_popup_ui() -> void:
	if selector_list_vbox == null or player_ref == null or not ("bag_items" in player_ref):
		return

	for child in selector_list_vbox.get_children():
		child.queue_free()

	var remaining_digi_space: int = maxi(0, max_cargo_boxes - loaded_boxes_count)

	for item_id in player_ref.bag_items.keys():
		var iid: String = str(item_id)
		var entry = player_ref.bag_items[item_id]
		if not (entry is Dictionary):
			continue
		if bool(entry.get("is_seed", false)) or bool(entry.get("is_tool", false)):
			continue
		var owned_qty: int = int(entry.get("count", 0))
		if owned_qty <= 0:
			continue

		var cur_sel: int = int(selected_quantities.get(iid, 0))
		var rates: Dictionary = _get_per_crop_rates(iid)
		var per_rate: float = float(rates["rate"])
		var item_col: Color = entry.get("color", Color(0.35, 0.78, 0.35))

		var card := PanelContainer.new()
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(0.16, 0.20, 0.25, 1.0)
		cs.set_corner_radius_all(10)
		cs.set_content_margin_all(8)
		card.add_theme_stylebox_override("panel", cs)
		selector_list_vbox.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)

		var badge := Panel.new()
		badge.custom_minimum_size = Vector2(14, 38)
		var b_sb := StyleBoxFlat.new()
		b_sb.bg_color = item_col
		b_sb.set_corner_radius_all(4)
		badge.add_theme_stylebox_override("panel", b_sb)
		row.add_child(badge)

		var info_vbox := VBoxContainer.new()
		info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info_vbox)

		var name_lbl := Label.new()
		name_lbl.text = "%s (Bag: %d)" % [str(entry["name"]), owned_qty]
		name_lbl.add_theme_font_size_override("font_size", 14)
		info_vbox.add_child(name_lbl)

		var rate_lbl := Label.new()
		rate_lbl.text = "Pickup Rate: ₹%.2f / crop (+₹2/seed)" % per_rate
		rate_lbl.add_theme_font_size_override("font_size", 11)
		rate_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
		info_vbox.add_child(rate_lbl)

		var minus_btn := Button.new()
		minus_btn.text = " - "
		minus_btn.custom_minimum_size = Vector2(36, 36)
		minus_btn.focus_mode = Control.FOCUS_NONE
		minus_btn.pressed.connect(func():
			selected_quantities[iid] = maxi(0, cur_sel - 1)
			_refresh_selector_popup_ui()
		)
		row.add_child(minus_btn)

		var qty_lbl := Label.new()
		qty_lbl.text = "%d" % cur_sel
		qty_lbl.custom_minimum_size = Vector2(32, 0)
		qty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		qty_lbl.add_theme_font_size_override("font_size", 15)
		row.add_child(qty_lbl)

		var plus_btn := Button.new()
		plus_btn.text = " + "
		plus_btn.custom_minimum_size = Vector2(36, 36)
		plus_btn.focus_mode = Control.FOCUS_NONE
		plus_btn.pressed.connect(func():
			var total_sel: int = _get_total_selected_boxes()
			if cur_sel < owned_qty and total_sel < remaining_digi_space:
				selected_quantities[iid] = cur_sel + 1
				_refresh_selector_popup_ui()
		)
		row.add_child(plus_btn)

		var max_btn := Button.new()
		max_btn.text = "MAX"
		max_btn.custom_minimum_size = Vector2(48, 36)
		max_btn.focus_mode = Control.FOCUS_NONE
		max_btn.pressed.connect(func():
			var other_sel: int = _get_total_selected_boxes() - cur_sel
			var can_add: int = maxi(0, remaining_digi_space - other_sel)
			selected_quantities[iid] = mini(owned_qty, can_add)
			_refresh_selector_popup_ui()
		)
		row.add_child(max_btn)

	var sel_boxes: int = _get_total_selected_boxes()
	var est_value: float = 0.0
	for k in selected_quantities.keys():
		var q: int = int(selected_quantities[k])
		if q > 0:
			est_value += float(_get_per_crop_rates(str(k))["rate"]) * float(q)

	var projected_bill: int = int(round(exact_trip_total_float + est_value))
	selector_summary_lbl.text = "Select Kiya: %d / %d Free Slots | Total 7:00 PM Bill: ₹%d" % [
		sel_boxes, remaining_digi_space, projected_bill
	]


func _confirm_load_selected_crops(depart_immediately: bool) -> void:
	if player_ref == null:
		_close_selector_popup()
		return

	var total_loaded_now: int = 0
	for item_id in selected_quantities.keys():
		var iid: String = str(item_id)
		var qty_to_load: int = int(selected_quantities[item_id])
		if qty_to_load <= 0:
			continue

		var space_left: int = max_cargo_boxes - loaded_boxes_count
		qty_to_load = mini(qty_to_load, space_left)
		if qty_to_load <= 0:
			break

		var rates: Dictionary = _get_per_crop_rates(iid)
		var per_rate: float = float(rates["rate"])
		var per_profit: float = float(rates["profit"])

		for _i in range(qty_to_load):
			if player_ref.has_method("consume_item") and player_ref.consume_item(iid, 1):
				exact_trip_total_float += per_rate
				exact_trip_profit_float += per_profit
				loaded_boxes_count += 1
				total_loaded_now += 1

	current_trip_amount = int(round(exact_trip_total_float))
	_refresh_digi_boxes_visibility()
	_close_selector_popup()
	_update_3d_status_text()

	# Saman load hote hi pickup aur player dono ka state disk par save karo!
	save_pickup_to_disk()
	if player_ref.has_method("save_player_data"):
		player_ref.save_player_data()

	if total_loaded_now > 0 and player_ref.has_method("show_notification"):
		player_ref.show_notification("Pickup mein %d boxes load hue! Bill: ₹%d (7:00 PM Payment)" % [
			total_loaded_now, current_trip_amount
		], 2.4)

	if loaded_boxes_count >= max_cargo_boxes or (depart_immediately and loaded_boxes_count > 0):
		await get_tree().create_timer(0.6).timeout
		_start_departure()


func _get_total_crops_in_bag() -> int:
	if player_ref == null or not ("bag_items" in player_ref):
		return 0
	var total: int = 0
	for item_id in player_ref.bag_items.keys():
		var entry = player_ref.bag_items[item_id]
		if entry is Dictionary:
			if not bool(entry.get("is_seed", false)) and not bool(entry.get("is_tool", false)):
				total += int(entry.get("count", 0))
		else:
			total += int(entry)
	return total


func _on_new_day_started(day_number: int) -> void:
	visited_today = false
	last_saved_day = day_number
	if pending_payout_amount > 0:
		_credit_pending_payout()
	save_pickup_to_disk()


func _update_3d_status_text() -> void:
	if status_label_3d == null or day_night_ref == null:
		return
	var mins_left: int = maxi(0, int((departure_hour - day_night_ref.time_of_day) * 60.0))
	var profit_shown: int = int(round(exact_trip_profit_float))

	match current_state:
		State.ARRIVING:
			status_label_3d.text = "Buyer Pickup Aa Raha Hai..."
		State.WAITING_LOAD:
			if is_player_inside_area:
				var bag_crops: int = _get_total_crops_in_bag()
				status_label_3d.text = ">> [HAND] Bag Se Fasal Select Karein (Bag: %d) <<\nDigi: %d/%d | Bill: ₹%d (Profit: +₹%d) | %d min bache" % [
					bag_crops, loaded_boxes_count, max_cargo_boxes, current_trip_amount, profit_shown, mins_left
				]
			else:
				status_label_3d.text = "Buyer Pickup (%d/%d Boxes) | Bill: ₹%d\nPaas aakar saman chunein (3:00 PM tak, Payment 7:00 PM)" % [
					loaded_boxes_count, max_cargo_boxes, current_trip_amount
				]
		State.DEPARTING:
			status_label_3d.text = "Buyer Wapas Ja Raha Hai! ₹%d Payment 7:00 PM Par" % int(round(exact_trip_total_float))


# ==============================================================================
# SAVE & LOAD SYSTEM (Restart ke baad exact jagah, boxes & bill restore karega)
# ==============================================================================
func _get_save_file_path() -> String:
	var slot: String = "A"
	var sm := get_tree().root.get_node_or_null("SaveManager")
	if sm and "active_slot" in sm:
		slot = str(sm.active_slot)
	elif get_tree().root.has_meta("active_save_slot"):
		slot = str(get_tree().root.get_meta("active_save_slot"))
	return "user://buyer_pickup_%s.json" % slot


func save_pickup_to_disk() -> void:
	var state: Dictionary = export_save_state()
	var f := FileAccess.open(_get_save_file_path(), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(state))
		f.close()


func load_pickup_from_disk() -> void:
	_is_restored_from_save = true
	var path: String = _get_save_file_path()
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f:
		var parsed = JSON.parse_string(f.get_as_text())
		f.close()
		if parsed is Dictionary:
			import_save_state(parsed)


func export_save_state() -> Dictionary:
	_resolve_path_follow()
	return {
		"last_saved_day": day_night_ref.current_day if day_night_ref else last_saved_day,
		"visited_today": visited_today,
		"current_state": int(current_state),
		"path_progress_ratio": path_follow.progress_ratio if path_follow else 0.0,
		"loaded_boxes_count": loaded_boxes_count,
		"exact_trip_total_float": exact_trip_total_float,
		"exact_trip_profit_float": exact_trip_profit_float,
		"pending_payout_amount": pending_payout_amount
	}


func import_save_state(state: Dictionary) -> void:
	_resolve_path_follow()
	last_saved_day = int(state.get("last_saved_day", 1))
	visited_today = bool(state.get("visited_today", false))
	loaded_boxes_count = int(state.get("loaded_boxes_count", 0))
	exact_trip_total_float = float(state.get("exact_trip_total_float", 0.0))
	exact_trip_profit_float = float(state.get("exact_trip_profit_float", 0.0))
	current_trip_amount = int(round(exact_trip_total_float))
	pending_payout_amount = int(state.get("pending_payout_amount", 0))

	# Agar naya din ho chuka hai to visited_today reset karo
	if day_night_ref and day_night_ref.current_day != last_saved_day:
		visited_today = false
		last_saved_day = day_night_ref.current_day

	var saved_state: State = int(state.get("current_state", State.OFF_DUTY_GARAGE)) as State
	var saved_ratio: float = clampf(float(state.get("path_progress_ratio", 0.0)), 0.0, 1.0)

	_refresh_digi_boxes_visibility()

	if saved_state == State.OFF_DUTY_GARAGE:
		_hide_in_garage()
	else:
		current_state = saved_state
		if path_follow:
			path_follow.progress_ratio = saved_ratio
		_apply_model_axis_offset(saved_state == State.DEPARTING)
		visible = true
		if interact_area:
			interact_area.monitoring = (saved_state == State.WAITING_LOAD)
		_update_3d_status_text()
