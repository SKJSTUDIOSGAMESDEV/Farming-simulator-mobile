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

# --- Daily Schedule (Subah 10:00 AM Aana, Dopahar 3:00 PM Wapas Jaana) ---
@export_group("Daily Schedule (24-Hour Format)")
@export var arrival_hour: float = 10.0   # 10:00 AM
@export var departure_hour: float = 15.0 # 3:00 PM (15:00)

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

# --- CropData Based Exact Profit (+2 Rs per Seed Yield, vs +3 Rs in Shop) ---
@export_group("CropData Pricing & Payment")
@export var crop_catalog: Array[CropData] = [] # Optional: Player ke registered_crops se khud le lega
@export var pickup_profit_per_seed: int = 2 # Shop mein +3 Rs hai, yahan +2 Rs profit per seed

enum State { OFF_DUTY_GARAGE, ARRIVING, WAITING_LOAD, DEPARTING }
var current_state: State = State.OFF_DUTY_GARAGE

var visited_today: bool = false
var bob_time: float = 0.0
var base_local_y: float = 0.0
var is_player_inside_area: bool = false

# Exact Float Accumulator taaki yield division (e.g. 27 / 4 = 6.75) mein paisa zyada na jaye!
var exact_trip_total_float: float = 0.0
var exact_trip_profit_float: float = 0.0
var _last_box_display_rate: float = 0.0

# Cargo & Payment Queue
var loaded_boxes_count: int = 0
var current_trip_amount: int = 0
var pending_payout_queue: Array[Dictionary] = []
var digi_box_nodes: Array[MeshInstance3D] = []

# References
var player_ref: Node = null
var day_night_ref: DayNightCycle = null
var interact_area: Area3D = null
var status_label_3d: Label3D = null


func _ready() -> void:
	add_to_group("interactable")
	add_to_group("buyer_pickup")


	_resolve_path_follow()
	base_local_y = position.y
	_apply_model_axis_offset(false)
	_setup_digi_visual_pool()
	_setup_interaction_area3d()
	_hide_in_garage()
	call_deferred("_find_game_managers")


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


func _find_game_managers() -> void:
	player_ref = get_tree().get_first_node_in_group("player")
	if player_ref == null:
		player_ref = get_tree().root.find_child("Player", true, false)

	day_night_ref = get_tree().get_first_node_in_group("day_night_system") as DayNightCycle
	if day_night_ref == null:
		day_night_ref = get_tree().root.find_child("DayNightCycle", true, false) as DayNightCycle

	if day_night_ref and not day_night_ref.new_day_started.is_connected(_on_new_day_started):
		day_night_ref.new_day_started.connect(_on_new_day_started)

	_sync_all_crop_resources()


# Player aur FarmPlotArea3D se sabhi CropData resources automatic collect karna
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
		if "nearby_interactable" in body and body.nearby_interactable == self:
			body.nearby_interactable = null
		if "current_interactable" in body and body.current_interactable == self:
			body.current_interactable = null
		_update_3d_status_text()


func _process(delta: float) -> void:
	if day_night_ref == null:
		return

	var current_hour: float = day_night_ref.time_of_day

	if current_state == State.OFF_DUTY_GARAGE and not visited_today:
		if current_hour >= arrival_hour and current_hour < departure_hour:
			_start_arrival()

	if current_state in [State.ARRIVING, State.WAITING_LOAD]:
		if current_hour >= departure_hour:
			_start_departure()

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
				_finish_departure_and_schedule_payment()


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
	path_follow.progress_ratio = 0.0
	_apply_model_axis_offset(false)
	visible = true
	if interact_area:
		interact_area.monitoring = true
	current_state = State.ARRIVING
	_update_3d_status_text()


func _start_departure() -> void:
	if current_state == State.DEPARTING or current_state == State.OFF_DUTY_GARAGE:
		return

	_resolve_path_follow()
	_apply_model_axis_offset(true)
	current_state = State.DEPARTING
	_update_3d_status_text()


func _finish_departure_and_schedule_payment() -> void:
	var final_payout: int = int(round(exact_trip_total_float))
	if final_payout > 0:
		pending_payout_queue.append({
			"amount": final_payout,
			"days_left": randi_range(1, 3)
		})
	exact_trip_total_float = 0.0
	exact_trip_profit_float = 0.0
	current_trip_amount = 0

	for box in digi_box_nodes:
		box.visible = false
	loaded_boxes_count = 0
	_hide_in_garage()


func _hide_in_garage() -> void:
	current_state = State.OFF_DUTY_GARAGE
	visible = false
	is_player_inside_area = false
	if interact_area:
		interact_area.monitoring = false
	if status_label_3d:
		status_label_3d.text = ""


# ==============================================================================
# INTERACT: Bag se 1 Crop Load Karna (CropData ke seed_buy_price & harvest_yield ke hisaab se)
# ==============================================================================
func interact(player: Node = null) -> void:
	if player != null:
		player_ref = player

	if current_state != State.WAITING_LOAD:
		return

	if loaded_boxes_count >= max_cargo_boxes:
		return

	var loaded_item_id: String = _take_one_crop_from_player_bag()
	if loaded_item_id == "":
		if player_ref and player_ref.has_method("show_notification"):
			player_ref.show_notification("Bag mein koi harvested crop nahi hai!", 2.0)
		status_label_3d.text = "Bag mein koi crop nahi hai! (3:00 PM par pickup jayega)"
		return

	# CropData se exact hisaab:
	# (seed_buy_price + 2) / harvest_yield -> e.g. (25 + 2) / 4 = 6.75 per crop
	# 4 crops load karne par exact 27 Rs (25 seed + 2 Rs profit) banega!
	_add_crop_value_from_crop_data(loaded_item_id)

	if loaded_boxes_count < digi_box_nodes.size():
		digi_box_nodes[loaded_boxes_count].visible = true
	loaded_boxes_count += 1

	if player_ref and player_ref.has_method("show_notification"):
		player_ref.show_notification("Loaded (%d/%d) | Rate: ₹%.2f | Total Bill: ₹%d" % [
			loaded_boxes_count, max_cargo_boxes, _last_box_display_rate, current_trip_amount
		], 1.6)

	_update_3d_status_text()

	if loaded_boxes_count >= max_cargo_boxes:
		await get_tree().create_timer(0.8).timeout
		_start_departure()


func _add_crop_value_from_crop_data(harvest_item_id: String) -> void:
	var crop_res: CropData = _find_crop_data_for_harvest(harvest_item_id)

	if crop_res != null:
		var safe_yield: float = float(maxi(1, crop_res.harvest_yield))
		var seed_cost: float = float(crop_res.seed_buy_price)
		# Shop mein target_profit_per_seed (3) milta hai, Pickup mein pickup_profit_per_seed (2)
		var total_return_per_seed: float = seed_cost + float(pickup_profit_per_seed)
		var per_crop_return: float = total_return_per_seed / safe_yield
		var per_crop_profit: float = float(pickup_profit_per_seed) / safe_yield

		_last_box_display_rate = per_crop_return
		exact_trip_total_float += per_crop_return
		exact_trip_profit_float += per_crop_profit
		current_trip_amount = int(round(exact_trip_total_float))
		return

	# Fallback agar CropData resource assign na ho to bag_items ke sell_price se -1 Rs (2 Rs profit)
	var fallback_rate: float = 7.0
	if player_ref and "bag_items" in player_ref and player_ref.bag_items.has(harvest_item_id):
		var entry = player_ref.bag_items[harvest_item_id]
		if entry is Dictionary and entry.has("sell_price"):
			fallback_rate = maxf(1.0, float(entry["sell_price"]) - 1.0)

	_last_box_display_rate = fallback_rate
	exact_trip_total_float += fallback_rate
	exact_trip_profit_float += 0.5
	current_trip_amount = int(round(exact_trip_total_float))


func _take_one_crop_from_player_bag() -> String:
	if player_ref == null or not ("bag_items" in player_ref):
		return ""

	for item_id in player_ref.bag_items.keys():
		var iid: String = str(item_id)
		var entry = player_ref.bag_items[item_id]

		if entry is Dictionary:
			if bool(entry.get("is_seed", false)) or bool(entry.get("is_tool", false)):
				continue
			var count: int = int(entry.get("count", 0))
			if count > 0:
				if player_ref.has_method("consume_item"):
					player_ref.consume_item(iid, 1)
				else:
					entry["count"] = count - 1
					if entry["count"] <= 0:
						player_ref.bag_items.erase(item_id)
					if player_ref.has_method("save_player_data"):
						player_ref.save_player_data()
				return iid
		else:
			var count: int = int(entry)
			if count > 0:
				player_ref.bag_items[item_id] = count - 1
				if player_ref.bag_items[item_id] <= 0:
					player_ref.bag_items.erase(item_id)
				if player_ref.has_method("save_player_data"):
					player_ref.save_player_data()
				return iid

	return ""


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


func _on_new_day_started(_day_number: int) -> void:
	visited_today = false

	for i in range(pending_payout_queue.size() - 1, -1, -1):
		pending_payout_queue[i]["days_left"] -= 1
		if pending_payout_queue[i]["days_left"] <= 0:
			var payout: int = pending_payout_queue[i]["amount"]
			if player_ref and "money" in player_ref:
				player_ref.money += payout
				if player_ref.has_method("save_player_data"):
					player_ref.save_player_data()
				if player_ref.has_method("show_notification"):
					player_ref.show_notification("Buyer Pickup Payment Aaya: +₹%d!" % payout, 3.2)
			pending_payout_queue.remove_at(i)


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
				status_label_3d.text = ">> [HAND] Load Crop (Bag: %d) <<\nDigi: %d/%d | Bill: ₹%d (Profit: +₹%d) | %d min bache" % [
					bag_crops, loaded_boxes_count, max_cargo_boxes, current_trip_amount, profit_shown, mins_left
				]
			else:
				status_label_3d.text = "Buyer Pickup (%d/%d Boxes) | Bill: ₹%d\nPaas aakar saman load karein (3:00 PM tak)" % [
					loaded_boxes_count, max_cargo_boxes, current_trip_amount
				]
		State.DEPARTING:
			status_label_3d.text = "3:00 PM! Buyer Wapas Ja Raha Hai (₹%d -> 1-3 Din Mein)" % current_trip_amount


func export_save_state() -> Dictionary:
	return {
		"visited_today": visited_today,
		"pending_payout_queue": pending_payout_queue.duplicate(true)
	}


func import_save_state(state: Dictionary) -> void:
	visited_today = bool(state.get("visited_today", false))
	pending_payout_queue.assign(state.get("pending_payout_queue", []))
