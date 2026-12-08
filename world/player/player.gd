extends CharacterBody3D

signal interact_pressed
signal bag_toggled(is_open: bool)
signal phone_toggled(is_open: bool)
signal inventory_changed
signal money_changed(new_amount: int)
signal active_tool_changed(tool_id: String)

enum ToolType { EMPTY, KODALI, SEED, BUCKET }

@export_group("Movement Settings")
@export var walk_speed: float = 5.0
@export var run_speed: float = 8.5
@export var jump_velocity: float = 4.6
@export var max_step_height: float = 0.35

@export_group("FPS Camera & Animations")
@export var eye_height: float = 1.58
@export var touch_look_sensitivity: float = 0.005
@export var mouse_look_sensitivity: float = 0.003
@export var min_pitch_deg: float = -80.0
@export var max_pitch_deg: float = 80.0
@export var hide_player_mesh_in_fps: bool = true
@export var enable_camera_animations: bool = true
@export var base_fov: float = 75.0
@export var sprint_fov: float = 82.0

@export_group("Custom Hand Tool Models (.glb / .tscn)")
@export var kodali_model_scene: PackedScene
@export var bucket_model_scene: PackedScene
@export var max_bucket_water: int = 5

@export_group("Seed & Mandi Resources (Daily Stock & Save System)")
@export var registered_seeds: Array[SeedItemData] = []
@export var registered_mandi_crops: Array[MandiCropEntry] = []
@export var starting_money: int = 500
@export var auto_save_enabled: bool = true

@export_group("Player Size & Smooth Collision")
@export var auto_fix_player_size: bool = true
@export var model_scale: float = 0.68
@export var player_height: float = 1.72
@export var player_radius: float = 0.28

var money: int = 500
var current_tool: ToolType = ToolType.EMPTY
var bucket_water_charges: int = 0
var equipped_seed_id: String = ""
var selected_bag_item_id: String = ""

var hand_holder: Node3D
var kodali_visual: Node3D
var bucket_visual: Node3D
var seed_hand_holder: Node3D
var tool_swing_timer: float = 0.0

var bag_items: Dictionary = {}
var bag_slot_buttons: Array[Button] = []
var equip_seed_btn: Button

var joy_vector: Vector2 = Vector2.ZERO
var joy_touch_index: int = -1
var look_touch_index: int = -1
var camera_pitch: float = 0.0
var is_running: bool = false
var jump_queued: bool = false
var bob_timer: float = 0.0
var land_offset: float = 0.0
var was_on_floor: bool = true
var prev_y_velocity: float = 0.0

var fps_camera: Camera3D
var hud_layer: CanvasLayer
var hud_margin: MarginContainer
var joy_base: Control
var joy_knob: Control
var bag_panel: PanelContainer
var phone_frame: PanelContainer
var phone_screen_container: Control
var toast_label: Label
var toast_timer: float = 0.0
var clock_label: Label
var money_label: Label
var tool_buttons: Array[Button] = []
var day_night_ref: Node = null

func _ready() -> void:
	add_to_group("player")
	_configure_expand_mode()

	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.28
	floor_stop_on_slope = true
	wall_min_slide_angle = deg_to_rad(15.0)
	safe_margin = 0.04

	if auto_fix_player_size:
		_adjust_player_scale()
	_setup_fps_camera()
	_setup_hand_tools()
	_build_responsive_mobile_hud()

	_reset_all_daily_stocks()
	load_player_data()

	_equip_tool(ToolType.EMPTY)
	get_viewport().size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()
	call_deferred("_find_day_night")

func _find_day_night() -> void:
	day_night_ref = get_tree().get_first_node_in_group("day_night_system")
	if day_night_ref and day_night_ref.has_signal("new_day_started"):
		if not day_night_ref.new_day_started.is_connected(_on_new_day_restock):
			day_night_ref.new_day_started.connect(_on_new_day_restock)

func _reset_all_daily_stocks() -> void:
	for s in registered_seeds:
		if s != null:
			s.reset_daily_stock()
	for m in registered_mandi_crops:
		if m != null:
			m.reset_daily_quota()

func _on_new_day_restock(_day_num: int) -> void:
	_reset_all_daily_stocks()
	save_player_data()
	show_notification("Naya Din! Dukaan aur Mandi ka stock restock ho gaya hai.")

# ==========================================================
# 1. SAVE & LOAD SYSTEM (INCLUDING DAILY BUY/SELL STOCKS)
# ==========================================================
func _get_save_file_path() -> String:
	var slot_code: String = "A"
	if get_tree().root.has_meta("active_save_slot"):
		slot_code = str(get_tree().root.get_meta("active_save_slot"))
	return "user://player_save_%s.tres" % slot_code

func save_player_data() -> void:
	if not auto_save_enabled:
		return
	var data := PlayerSaveData.new()
	data.money = money
	data.bag_items = bag_items.duplicate(true)
	data.equipped_seed_id = equipped_seed_id
	data.bucket_water_charges = bucket_water_charges

	for s in registered_seeds:
		if s != null:
			data.saved_buy_stocks[s.seed_id] = s.current_buy_stock
	for m in registered_mandi_crops:
		if m != null:
			data.saved_sell_quotas[m.item_id] = m.remaining_sell_quota

	ResourceSaver.save(data, _get_save_file_path())

func load_player_data() -> void:
	var path := _get_save_file_path()
	if ResourceLoader.exists(path):
		var data := ResourceLoader.load(path) as PlayerSaveData
		if data != null:
			money = data.money
			bag_items = data.bag_items.duplicate(true)
			equipped_seed_id = data.equipped_seed_id
			bucket_water_charges = data.bucket_water_charges

			for s in registered_seeds:
				if s != null and data.saved_buy_stocks.has(s.seed_id):
					s.current_buy_stock = int(data.saved_buy_stocks[s.seed_id])
			for m in registered_mandi_crops:
				if m != null and data.saved_sell_quotas.has(m.item_id):
					m.remaining_sell_quota = int(data.saved_sell_quotas[m.item_id])

			_update_seed_hand_visual()
			_refresh_bag_ui()
			_update_hotbar_labels()
			_update_money_label()
			return

	money = starting_money
	bag_items.clear()
	equipped_seed_id = ""
	bucket_water_charges = 0
	_update_money_label()
	_update_hotbar_labels()

# ==========================================================
# 2. LIMITED STOCK BUY & SELL SHOP FUNCTIONS
# ==========================================================
func buy_seed_from_shop(seed_res: SeedItemData, quantity: int = 1) -> bool:
	if seed_res == null or quantity <= 0:
		return false

	if seed_res.current_buy_stock < quantity:
		show_notification("%s Out of Stock! Kal subah 6 AM restock hoga." % seed_res.seed_name)
		return false

	var total_cost := seed_res.buy_price * quantity
	if money < total_cost:
		show_notification("Paise kam hain! ₹%d chahiye." % total_cost)
		return false

	seed_res.current_buy_stock -= quantity
	money -= total_cost
	add_item(seed_res.seed_id, seed_res.seed_name, quantity, seed_res.badge_color, true)
	_update_money_label()
	money_changed.emit(money)
	save_player_data()
	show_notification("Kharida: +%d %s (Stock bacha: %d/%d)" % [quantity, seed_res.seed_name, seed_res.current_buy_stock, seed_res.max_daily_buy_stock])
	return true

func buy_seed_by_id(seed_id: String, quantity: int = 1) -> bool:
	var res := _get_seed_resource_by_id(seed_id)
	if res == null:
		show_notification("Seed resource '%s' registered nahi hai!" % seed_id)
		return false
	return buy_seed_from_shop(res, quantity)

func sell_crop_with_limit(mandi_entry: MandiCropEntry, quantity: int = 1) -> bool:
	if mandi_entry == null or quantity <= 0:
		return false

	if mandi_entry.remaining_sell_quota <= 0:
		show_notification("Mandi ka aaj ka %s limit full hai! Kal bechein." % mandi_entry.crop_name)
		return false

	var actual_sell_qty := mini(quantity, mandi_entry.remaining_sell_quota)
	if not consume_item(mandi_entry.item_id, actual_sell_qty):
		show_notification("Bechne ke liye %s bag mein nahi hai!" % mandi_entry.crop_name)
		return false

	mandi_entry.remaining_sell_quota -= actual_sell_qty
	var earned := mandi_entry.base_price * actual_sell_qty
	money += earned
	_update_money_label()
	money_changed.emit(money)
	save_player_data()
	show_notification("Becha: %d %s (+₹%d) | Limit bacha: %d/%d" % [actual_sell_qty, mandi_entry.crop_name, earned, mandi_entry.remaining_sell_quota, mandi_entry.max_daily_sell_quota])
	return true

func _get_seed_resource_by_id(seed_id: String) -> SeedItemData:
	for s in registered_seeds:
		if s != null and s.seed_id == seed_id:
			return s
	return null

func _update_money_label() -> void:
	if money_label:
		money_label.text = "₹ %d" % money

# ==========================================================
# 3. HAND TOOLS & EMPTY HAND SETUP
# ==========================================================
func _setup_hand_tools() -> void:
	hand_holder = Node3D.new()
	hand_holder.name = "FPSHandHolder"
	hand_holder.position = Vector3(0.32, -0.30, -0.48)
	fps_camera.add_child(hand_holder)

	if kodali_model_scene != null:
		kodali_visual = kodali_model_scene.instantiate() as Node3D
		kodali_visual.scale = Vector3.ONE * 0.72
		kodali_visual.rotation_degrees = Vector3(18.0, -15.0, 8.0)
	else:
		kodali_visual = _build_fallback_kodali()
	hand_holder.add_child(kodali_visual)

	seed_hand_holder = Node3D.new()
	seed_hand_holder.name = "SeedHandHolder"
	hand_holder.add_child(seed_hand_holder)
	_update_seed_hand_visual()

	if bucket_model_scene != null:
		bucket_visual = bucket_model_scene.instantiate() as Node3D
		bucket_visual.scale = Vector3.ONE * 0.75
		bucket_visual.position = Vector3(0.04, 0.12, -0.05)
	else:
		bucket_visual = _build_fallback_bucket()
	hand_holder.add_child(bucket_visual)

func _update_seed_hand_visual() -> void:
	if seed_hand_holder == null:
		return
	for child in seed_hand_holder.get_children():
		child.queue_free()
	if equipped_seed_id == "":
		return
	var res := _get_seed_resource_by_id(equipped_seed_id)
	if res != null and res.hand_model_scene != null:
		var inst := res.hand_model_scene.instantiate()
		if inst is Node3D:
			inst.scale = Vector3.ONE * res.hand_model_scale
		seed_hand_holder.add_child(inst)
	else:
		seed_hand_holder.add_child(_build_fallback_seed_pouch())

func _build_fallback_kodali() -> Node3D:
	var root := Node3D.new()
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.018; cm.bottom_radius = 0.020; cm.height = 0.75
	var wmat := StandardMaterial3D.new(); wmat.albedo_color = Color(0.65, 0.40, 0.18)
	cm.material = wmat; shaft.mesh = cm; shaft.position.y = 0.25
	root.add_child(shaft)

	var blade := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.20, 0.15, 0.015)
	var smat := StandardMaterial3D.new(); smat.albedo_color = Color(0.55, 0.60, 0.65)
	bm.material = smat; blade.mesh = bm; blade.position = Vector3(0.0, 0.56, -0.08)
	root.add_child(blade)
	return root

func _build_fallback_seed_pouch() -> Node3D:
	var root := Node3D.new()
	var pouch := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.14, 0.18, 0.04)
	var pmat := StandardMaterial3D.new(); pmat.albedo_color = Color(0.84, 0.66, 0.34)
	bm.material = pmat; pouch.mesh = bm
	pouch.position = Vector3(0.0, 0.04, 0.0)
	pouch.rotation_degrees = Vector3(15.0, -20.0, 0.0)
	root.add_child(pouch)
	return root

func _build_fallback_bucket() -> Node3D:
	var root := Node3D.new()
	var body := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.13; cm.bottom_radius = 0.10; cm.height = 0.24
	var mmat := StandardMaterial3D.new(); mmat.albedo_color = Color(0.68, 0.72, 0.76)
	cm.material = mmat; body.mesh = cm; body.position.y = -0.15
	root.add_child(body)
	return root

func _equip_tool(t: ToolType) -> void:
	current_tool = t
	if kodali_visual:
		kodali_visual.visible = (t == ToolType.KODALI)
	if seed_hand_holder:
		seed_hand_holder.visible = (t == ToolType.SEED and equipped_seed_id != "")
	if bucket_visual:
		bucket_visual.visible = (t == ToolType.BUCKET)

	for i in range(tool_buttons.size()):
		var is_sel := (i == int(t))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.95, 0.56, 0.12, 0.95) if is_sel else Color(0.14, 0.17, 0.22, 0.85)
		sb.border_color = Color.WHITE if is_sel else Color(1, 1, 1, 0.35)
		sb.set_border_width_all(3 if is_sel else 2)
		sb.set_corner_radius_all(12)
		tool_buttons[i].add_theme_stylebox_override("normal", sb)
		tool_buttons[i].add_theme_stylebox_override("hover", sb)

	_update_hotbar_labels()
	active_tool_changed.emit(get_active_tool_id())

func get_active_tool_id() -> String:
	match current_tool:
		ToolType.EMPTY:  return "empty"
		ToolType.KODALI: return "kodali"
		ToolType.SEED:   return "seed"
		ToolType.BUCKET: return "bucket"
	return "empty"

func get_selected_seed_id() -> String:
	return equipped_seed_id

func _update_hotbar_labels() -> void:
	if tool_buttons.size() < 4:
		return

	if equipped_seed_id != "" and has_item(equipped_seed_id, 1):
		var s_name: String = bag_items[equipped_seed_id]["name"]
		var s_cnt: int = int(bag_items[equipped_seed_id]["count"])
		tool_buttons[2].text = "%s\n(%d)" % [s_name.to_upper(), s_cnt]
	else:
		equipped_seed_id = ""
		tool_buttons[2].text = "NO SEED\n(Open Bag)"
		if seed_hand_holder:
			seed_hand_holder.visible = false

	tool_buttons[3].text = "BUCKET\n(%d/%d)" % [bucket_water_charges, max_bucket_water]

func play_tool_swing() -> void:
	if current_tool != ToolType.EMPTY:
		tool_swing_timer = 0.32

# ==========================================================
# 4. RIVER WATER REFILL CHECK
# ==========================================================
func _is_near_river() -> bool:
	var rx := global_position.x
	var river_z := -44.0 + sin(rx * 0.04) * 7.5 - (rx * 0.08)
	var dist_to_river := absf(global_position.z - river_z)
	return (absf(rx) <= 74.0 and dist_to_river <= 6.2) or global_position.y < 0.05

func _on_hand_button_pressed() -> void:
	play_tool_swing()
	if current_tool == ToolType.BUCKET and _is_near_river():
		bucket_water_charges = max_bucket_water
		_update_hotbar_labels()
		save_player_data()
		show_notification("Nadi se Balti paani se bhar gayi! (%d/%d)" % [bucket_water_charges, max_bucket_water])
		return
	interact_pressed.emit()

func use_bucket_water() -> bool:
	if bucket_water_charges <= 0:
		return false
	bucket_water_charges -= 1
	_update_hotbar_labels()
	save_player_data()
	return true

# ==========================================================
# 5. BAG INVENTORY & SEED EQUIP SYSTEM
# ==========================================================
func add_item(item_id: String, display_name: String, amount: int = 1, badge_color: Color = Color(0.24, 0.72, 0.24), is_seed: bool = false) -> void:
	if amount <= 0:
		return
	var detect_seed := is_seed or item_id.ends_with("_seed")
	if bag_items.has(item_id):
		bag_items[item_id]["count"] += amount
	else:
		bag_items[item_id] = {
			"name": display_name,
			"count": amount,
			"color": badge_color,
			"is_seed": detect_seed
		}
	_refresh_bag_ui()
	_update_hotbar_labels()
	save_player_data()
	inventory_changed.emit()

func has_item(item_id: String, min_amount: int = 1) -> bool:
	return bag_items.has(item_id) and int(bag_items[item_id]["count"]) >= min_amount

func get_item_count(item_id: String) -> int:
	return int(bag_items[item_id]["count"]) if bag_items.has(item_id) else 0

func consume_item(item_id: String, amount: int = 1) -> bool:
	if not has_item(item_id, amount):
		return false
	bag_items[item_id]["count"] -= amount
	if bag_items[item_id]["count"] <= 0:
		bag_items.erase(item_id)
		if selected_bag_item_id == item_id:
			selected_bag_item_id = ""
		if equipped_seed_id == item_id:
			equipped_seed_id = ""
			_update_seed_hand_visual()
	_refresh_bag_ui()
	_update_hotbar_labels()
	save_player_data()
	inventory_changed.emit()
	return true

func show_notification(msg: String, duration: float = 2.6) -> void:
	if toast_label:
		toast_label.text = msg
		toast_label.visible = true
		toast_timer = duration

func _on_bag_slot_clicked(slot_idx: int) -> void:
	var keys := bag_items.keys()
	if slot_idx >= keys.size():
		selected_bag_item_id = ""
	else:
		selected_bag_item_id = keys[slot_idx]
	_refresh_bag_ui()

func _on_equip_seed_button_pressed() -> void:
	if selected_bag_item_id == "" or not bag_items.has(selected_bag_item_id):
		show_notification("Pehle Bag mein kisi Seed par tap karein!")
		return
	var item: Dictionary = bag_items[selected_bag_item_id]
	if not bool(item["is_seed"]):
		show_notification("Sirf Seeds ko hi Hotbar mein Equip kar sakte hain!")
		return
	equipped_seed_id = selected_bag_item_id
	_update_seed_hand_visual()
	_equip_tool(ToolType.SEED)
	save_player_data()
	bag_panel.visible = false
	bag_toggled.emit(false)
	show_notification("%s Hotbar mein Equip ho gaya!" % item["name"])

func _refresh_bag_ui() -> void:
	var keys := bag_items.keys()
	for i in range(bag_slot_buttons.size()):
		var slot_btn := bag_slot_buttons[i]
		var title_lbl := slot_btn.get_node("VBox/ItemName") as Label
		var count_lbl := slot_btn.get_node("VBox/ItemCount") as Label
		var badge := slot_btn.get_node("VBox/ColorBadge") as Panel

		var is_selected = (i < keys.size() and keys[i] == selected_bag_item_id)
		var slot_style := StyleBoxFlat.new()
		slot_style.bg_color = Color(0.28, 0.18, 0.08, 0.95) if is_selected else Color(0.15, 0.09, 0.04, 0.90)
		slot_style.border_color = Color(1.0, 0.88, 0.22, 1.0) if is_selected else Color(0.55, 0.36, 0.16, 1.0)
		slot_style.set_border_width_all(3 if is_selected else 2)
		slot_style.set_corner_radius_all(12)
		slot_btn.add_theme_stylebox_override("normal", slot_style)
		slot_btn.add_theme_stylebox_override("hover", slot_style)
		slot_btn.add_theme_stylebox_override("pressed", slot_style)

		if i < keys.size():
			var item: Dictionary = bag_items[keys[i]]
			title_lbl.text = item["name"]
			count_lbl.text = "x%d" % int(item["count"])
			badge.visible = true
			var b_style := badge.get_theme_stylebox("panel") as StyleBoxFlat
			if b_style:
				b_style.bg_color = item["color"]
		else:
			title_lbl.text = ""
			count_lbl.text = ""
			badge.visible = false

	if equip_seed_btn:
		var can_equip := (
			selected_bag_item_id != ""
			and bag_items.has(selected_bag_item_id)
			and bool(bag_items[selected_bag_item_id]["is_seed"])
		)
		equip_seed_btn.disabled = not can_equip
		equip_seed_btn.text = ("EQUIP %s TO HOTBAR" % bag_items[selected_bag_item_id]["name"].to_upper()) if can_equip else "SELECT A SEED TO EQUIP"

# ==========================================================
# 6. CAMERA, MOVEMENT & HUD
# ==========================================================
func _configure_expand_mode() -> void:
	var root_win := get_tree().root
	root_win.content_scale_size = Vector2i(1280, 720)
	root_win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root_win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND

func _on_viewport_resized() -> void:
	if hud_margin == null:
		return
	var vp_size := get_viewport().get_visible_rect().size
	var pad_x := clampi(int(vp_size.x * 0.03), 24, 56)
	var pad_y := clampi(int(vp_size.y * 0.035), 20, 44)
	hud_margin.add_theme_constant_override("margin_left", pad_x)
	hud_margin.add_theme_constant_override("margin_right", pad_x)
	hud_margin.add_theme_constant_override("margin_top", pad_y)
	hud_margin.add_theme_constant_override("margin_bottom", pad_y)

func _setup_fps_camera() -> void:
	fps_camera = get_node_or_null("Camera3D")
	if fps_camera == null:
		for child in get_children():
			if child is Camera3D:
				fps_camera = child
				break
	if fps_camera == null:
		fps_camera = Camera3D.new()
		fps_camera.name = "Camera3D"
		add_child(fps_camera)
	fps_camera.position = Vector3(0.0, eye_height, 0.0)
	fps_camera.fov = base_fov
	fps_camera.near = 0.08
	fps_camera.current = true

func _adjust_player_scale() -> void:
	for child in get_children():
		if child is MeshInstance3D or (child is Node3D and not (child is CollisionShape3D) and not (child is Camera3D) and not (child is SpringArm3D)):
			child.scale = Vector3.ONE * model_scale
			if hide_player_mesh_in_fps:
				child.visible = false
		elif child is CollisionShape3D and child.shape is CapsuleShape3D:
			child.shape.height = player_height
			child.shape.radius = player_radius
			child.position.y = player_height * 0.5

func _unhandled_input(event: InputEvent) -> void:
	if (bag_panel and bag_panel.visible) or (phone_frame and phone_frame.visible):
		look_touch_index = -1
		return
	if event is InputEventScreenTouch:
		if event.pressed and look_touch_index == -1 and event.index != joy_touch_index:
			look_touch_index = event.index
		elif not event.pressed and event.index == look_touch_index:
			look_touch_index = -1
	elif event is InputEventScreenDrag and event.index == look_touch_index:
		_apply_camera_rotation(event.relative, touch_look_sensitivity)
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_apply_camera_rotation(event.relative, mouse_look_sensitivity)

func _apply_camera_rotation(relative: Vector2, sens: float) -> void:
	rotate_y(-relative.x * sens)
	camera_pitch = clampf(camera_pitch - relative.y * sens, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
	if fps_camera:
		fps_camera.rotation.x = camera_pitch

func _process(delta: float) -> void:
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0 and toast_label:
			toast_label.visible = false

	if clock_label and day_night_ref and day_night_ref.has_method("get_formatted_time"):
		clock_label.text = day_night_ref.get_formatted_time()

	if hand_holder:
		if tool_swing_timer > 0.0:
			tool_swing_timer -= delta
			var swing_phase := sin((1.0 - (tool_swing_timer / 0.32)) * PI)
			hand_holder.rotation.x = -swing_phase * 0.95
			hand_holder.position.z = -0.48 - swing_phase * 0.14
		else:
			hand_holder.rotation.x = lerpf(hand_holder.rotation.x, 0.0, delta * 14.0)
			hand_holder.position.z = lerpf(hand_holder.position.z, -0.48, delta * 14.0)

func _physics_process(delta: float) -> void:
	var on_floor_now := is_on_floor()
	if not on_floor_now:
		velocity += get_gravity() * delta

	if (jump_queued or Input.is_action_just_pressed("ui_accept")) and on_floor_now:
		velocity.y = jump_velocity
		land_offset = 0.08
	jump_queued = false

	var input_dir := joy_vector
	if input_dir.length() < 0.05:
		input_dir = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")

	var sprinting := (is_running or Input.is_key_pressed(KEY_SHIFT)) and input_dir.length() > 0.1
	var current_speed := run_speed if sprinting else walk_speed
	var direction := (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	if direction.length() > 0.05:
		velocity.x = direction.x * current_speed
		velocity.z = direction.z * current_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, current_speed)
		velocity.z = move_toward(velocity.z, 0.0, current_speed)

	if on_floor_now and direction.length() > 0.1:
		var motion := direction * current_speed * delta
		if not test_move(global_transform, Vector3(0.0, max_step_height, 0.0)):
			var stepped_tf := global_transform.translated(Vector3(0.0, max_step_height, 0.0))
			if test_move(global_transform, motion) and not test_move(stepped_tf, motion):
				global_position.y += max_step_height * 0.65

	prev_y_velocity = velocity.y
	move_and_slide()

	if is_on_floor() and not was_on_floor and prev_y_velocity < -2.0:
		land_offset = clampf(prev_y_velocity * 0.025, -0.22, -0.05)
	was_on_floor = is_on_floor()

	if enable_camera_animations and fps_camera:
		_update_camera_animations(delta, direction.length(), sprinting)

func _update_camera_animations(delta: float, move_amount: float, sprinting: bool) -> void:
	land_offset = lerpf(land_offset, 0.0, delta * 12.0)
	var target_pos := Vector3(0.0, eye_height + land_offset, 0.0)
	var target_roll := 0.0
	var target_fov := sprint_fov if sprinting else base_fov

	if is_on_floor() and move_amount > 0.1:
		var freq := 15.0 if sprinting else 10.5
		var amp := 0.085 if sprinting else 0.045
		bob_timer += delta * freq
		target_pos.y += sin(bob_timer * 2.0) * amp
		target_pos.x += cos(bob_timer) * (amp * 0.65)
		target_roll = -cos(bob_timer) * (0.018 if sprinting else 0.009)
	else:
		bob_timer = 0.0

	fps_camera.position = fps_camera.position.lerp(target_pos, delta * 14.0)
	fps_camera.rotation.z = lerpf(fps_camera.rotation.z, target_roll, delta * 10.0)
	fps_camera.fov = lerpf(fps_camera.fov, target_fov, delta * 8.0)

func _build_responsive_mobile_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "MobileHUD"
	hud_layer.layer = 10
	add_child(hud_layer)

	hud_margin = MarginContainer.new()
	hud_margin.name = "SafeAreaMargin"
	hud_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(hud_margin)

	var root_ui := Control.new()
	root_ui.name = "HUDRoot"
	root_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_margin.add_child(root_ui)

	var top_left_row := HBoxContainer.new()
	top_left_row.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_left_row.add_theme_constant_override("separation", 10)
	root_ui.add_child(top_left_row)

	var clock_panel := PanelContainer.new()
	var c_style := StyleBoxFlat.new()
	c_style.bg_color = Color(0.10, 0.13, 0.18, 0.85)
	c_style.border_color = Color(0.95, 0.62, 0.14, 0.9)
	c_style.set_border_width_all(2); c_style.set_corner_radius_all(12); c_style.set_content_margin_all(10)
	clock_panel.add_theme_stylebox_override("panel", c_style)
	top_left_row.add_child(clock_panel)

	clock_label = Label.new()
	clock_label.text = "DAY 1 | 07:00 AM"
	clock_label.add_theme_font_size_override("font_size", 15)
	clock_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45))
	clock_panel.add_child(clock_label)

	var money_panel := PanelContainer.new()
	var m_style := StyleBoxFlat.new()
	m_style.bg_color = Color(0.08, 0.24, 0.12, 0.90)
	m_style.border_color = Color(0.28, 0.85, 0.36, 0.95)
	m_style.set_border_width_all(2); m_style.set_corner_radius_all(12); m_style.set_content_margin_all(10)
	money_panel.add_theme_stylebox_override("panel", m_style)
	top_left_row.add_child(money_panel)

	money_label = Label.new()
	money_label.text = "₹ %d" % money
	money_label.add_theme_font_size_override("font_size", 16)
	money_label.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	money_panel.add_child(money_label)

	var crosshair := Panel.new()
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.offset_left = -3.0; crosshair.offset_top = -3.0
	crosshair.offset_right = 3.0; crosshair.offset_bottom = 3.0
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ch_style := StyleBoxFlat.new()
	ch_style.bg_color = Color(1.0, 1.0, 1.0, 0.75); ch_style.set_corner_radius_all(3)
	crosshair.add_theme_stylebox_override("panel", ch_style)
	root_ui.add_child(crosshair)

	toast_label = Label.new()
	toast_label.visible = false
	toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast_label.offset_top = 54.0
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 18)
	toast_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.30))
	toast_label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.05))
	toast_label.add_theme_constant_override("outline_size", 6)
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.add_child(toast_label)

	var hotbar := HBoxContainer.new()
	hotbar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hotbar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hotbar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hotbar.offset_bottom = -8.0
	hotbar.add_theme_constant_override("separation", 8)
	root_ui.add_child(hotbar)

	tool_buttons.clear()
	var tool_names := ["EMPTY\n(Hands)", "KODALI\n(Till)", "NO SEED\n(Open Bag)", "BUCKET\n(0/5)"]
	for idx in range(4):
		var tbtn := Button.new()
		tbtn.text = tool_names[idx]
		tbtn.custom_minimum_size = Vector2(96, 60)
		tbtn.focus_mode = Control.FOCUS_NONE
		tbtn.add_theme_font_size_override("font_size", 11)
		var idx_copy := idx
		tbtn.pressed.connect(func():
			if idx_copy == 2 and equipped_seed_id == "":
				_toggle_bag()
			else:
				_equip_tool(idx_copy as ToolType)
		)
		hotbar.add_child(tbtn)
		tool_buttons.append(tbtn)

	joy_base = Control.new()
	joy_base.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	joy_base.offset_left = 10.0; joy_base.offset_top = -180.0
	joy_base.offset_right = 180.0; joy_base.offset_bottom = -10.0
	joy_base.mouse_filter = Control.MOUSE_FILTER_STOP
	joy_base.draw.connect(_on_joy_base_draw)
	joy_base.gui_input.connect(_on_joy_gui_input)
	root_ui.add_child(joy_base)

	joy_knob = Control.new()
	joy_knob.size = Vector2(68.0, 68.0); joy_knob.position = Vector2(51.0, 51.0)
	joy_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	joy_knob.draw.connect(_on_joy_knob_draw)
	joy_base.add_child(joy_knob)

	var action_cluster := Control.new()
	action_cluster.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	action_cluster.offset_left = -220.0; action_cluster.offset_top = -220.0
	action_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.add_child(action_cluster)

	var btn_jump := _create_round_button("JUMP", Color(0.18, 0.62, 0.92, 0.85), Vector2(92, 92))
	btn_jump.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn_jump.offset_left = -96.0; btn_jump.offset_top = -96.0
	btn_jump.offset_right = -4.0; btn_jump.offset_bottom = -4.0
	btn_jump.button_down.connect(func(): jump_queued = true)
	action_cluster.add_child(btn_jump)

	var btn_run := _create_round_button("RUN", Color(0.95, 0.52, 0.12, 0.85), Vector2(80, 80))
	btn_run.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn_run.offset_left = -196.0; btn_run.offset_top = -84.0
	btn_run.offset_right = -116.0; btn_run.offset_bottom = -4.0
	btn_run.button_down.connect(func(): is_running = true)
	btn_run.button_up.connect(func(): is_running = false)
	action_cluster.add_child(btn_run)

	var btn_interact := _create_round_button("HAND", Color(0.18, 0.72, 0.24, 0.88), Vector2(84, 84))
	btn_interact.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn_interact.offset_left = -92.0; btn_interact.offset_top = -198.0
	btn_interact.offset_right = -8.0; btn_interact.offset_bottom = -114.0
	btn_interact.pressed.connect(_on_hand_button_pressed)
	action_cluster.add_child(btn_interact)

	var top_bar := HBoxContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top_bar.add_theme_constant_override("separation", 14)
	root_ui.add_child(top_bar)

	var btn_bag := _create_pill_button("BAG", Color(0.58, 0.34, 0.14, 0.92))
	btn_bag.pressed.connect(_toggle_bag)
	top_bar.add_child(btn_bag)

	var btn_phone := _create_pill_button("PHONE", Color(0.16, 0.20, 0.26, 0.92))
	btn_phone.pressed.connect(_toggle_phone)
	top_bar.add_child(btn_phone)

	_build_bag_popup(root_ui)
	_build_phone_frame(root_ui)

func _build_bag_popup(parent: Control) -> void:
	var center_wrap := CenterContainer.new()
	center_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(center_wrap)

	bag_panel = PanelContainer.new()
	bag_panel.visible = false
	bag_panel.custom_minimum_size = Vector2(460, 380)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.24, 0.14, 0.06, 0.96)
	style.border_color = Color(0.88, 0.68, 0.24, 1.0)
	style.set_border_width_all(4); style.set_corner_radius_all(18); style.set_content_margin_all(18)
	bag_panel.add_theme_stylebox_override("panel", style)
	center_wrap.add_child(bag_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	bag_panel.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)
	var title := Label.new()
	title.text = "FARMER BAG (Tap Seed to Equip)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = " X "; close_btn.custom_minimum_size = Vector2(40, 36)
	close_btn.pressed.connect(_toggle_bag)
	header.add_child(close_btn)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(grid)

	bag_slot_buttons.clear()
	for i in range(8):
		var slot_btn := Button.new()
		slot_btn.custom_minimum_size = Vector2(94, 94)
		slot_btn.focus_mode = Control.FOCUS_NONE
		var idx_copy := i
		slot_btn.pressed.connect(func(): _on_bag_slot_clicked(idx_copy))
		grid.add_child(slot_btn)

		var svbox := VBoxContainer.new()
		svbox.name = "VBox"
		svbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		svbox.alignment = BoxContainer.ALIGNMENT_CENTER
		svbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		svbox.add_theme_constant_override("separation", 4)
		slot_btn.add_child(svbox)

		var badge := Panel.new()
		badge.name = "ColorBadge"; badge.visible = false
		badge.custom_minimum_size = Vector2(24, 24)
		badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var b_style := StyleBoxFlat.new(); b_style.bg_color = Color.RED; b_style.set_corner_radius_all(12)
		badge.add_theme_stylebox_override("panel", b_style)
		svbox.add_child(badge)

		var item_name := Label.new()
		item_name.name = "ItemName"; item_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		item_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item_name.add_theme_font_size_override("font_size", 11)
		svbox.add_child(item_name)

		var item_count := Label.new()
		item_count.name = "ItemCount"; item_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		item_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item_count.add_theme_font_size_override("font_size", 13)
		item_count.add_theme_color_override("font_color", Color(1.0, 0.88, 0.30))
		svbox.add_child(item_count)

		bag_slot_buttons.append(slot_btn)

	equip_seed_btn = Button.new()
	equip_seed_btn.text = "SELECT A SEED TO EQUIP"
	equip_seed_btn.custom_minimum_size = Vector2(0, 46)
	equip_seed_btn.focus_mode = Control.FOCUS_NONE
	equip_seed_btn.add_theme_font_size_override("font_size", 15)
	var eq_style := StyleBoxFlat.new()
	eq_style.bg_color = Color(0.18, 0.65, 0.22, 1.0)
	eq_style.border_color = Color.WHITE
	eq_style.set_border_width_all(2); eq_style.set_corner_radius_all(12)
	equip_seed_btn.add_theme_stylebox_override("normal", eq_style)
	equip_seed_btn.add_theme_stylebox_override("hover", eq_style)
	equip_seed_btn.pressed.connect(_on_equip_seed_button_pressed)
	vbox.add_child(equip_seed_btn)

func _build_phone_frame(parent: Control) -> void:
	var center_wrap := CenterContainer.new()
	center_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(center_wrap)

	phone_frame = PanelContainer.new()
	phone_frame.visible = false
	phone_frame.custom_minimum_size = Vector2(290, 520)
	var body_style := StyleBoxFlat.new()
	body_style.bg_color = Color(0.08, 0.09, 0.11, 1.0)
	body_style.border_color = Color(0.35, 0.38, 0.44, 1.0)
	body_style.set_border_width_all(5); body_style.set_corner_radius_all(34); body_style.set_content_margin_all(12)
	phone_frame.add_theme_stylebox_override("panel", body_style)
	center_wrap.add_child(phone_frame)

	var phone_vbox := VBoxContainer.new()
	phone_vbox.add_theme_constant_override("separation", 8)
	phone_frame.add_child(phone_vbox)

	var screen_panel := PanelContainer.new()
	screen_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var scr_style := StyleBoxFlat.new()
	scr_style.bg_color = Color(0.13, 0.16, 0.22, 1.0); scr_style.set_corner_radius_all(20)
	screen_panel.add_theme_stylebox_override("panel", scr_style)
	phone_vbox.add_child(screen_panel)

	phone_screen_container = Control.new()
	phone_screen_container.name = "OSSystemMountPoint"
	phone_screen_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen_panel.add_child(phone_screen_container)

	var home_btn := Button.new()
	home_btn.text = "CLOSE PHONE"; home_btn.custom_minimum_size = Vector2(0, 34)
	home_btn.pressed.connect(_toggle_phone)
	phone_vbox.add_child(home_btn)

func _toggle_bag() -> void:
	_refresh_bag_ui()
	bag_panel.visible = not bag_panel.visible
	if bag_panel.visible: phone_frame.visible = false
	bag_toggled.emit(bag_panel.visible)

func _toggle_phone() -> void:
	phone_frame.visible = not phone_frame.visible
	if phone_frame.visible: bag_panel.visible = false
	phone_toggled.emit(phone_frame.visible)

func _on_joy_base_draw() -> void:
	var c := joy_base.size * 0.5
	var r := minf(c.x, c.y) - 6.0
	joy_base.draw_circle(c, r, Color(0.1, 0.1, 0.1, 0.35))
	joy_base.draw_arc(c, r, 0.0, TAU, 36, Color(1.0, 1.0, 1.0, 0.45), 3.0)

func _on_joy_knob_draw() -> void:
	var c := joy_knob.size * 0.5
	var r := minf(c.x, c.y) - 4.0
	joy_knob.draw_circle(c, r, Color(1.0, 1.0, 1.0, 0.80))
	joy_knob.draw_arc(c, r, 0.0, TAU, 24, Color(0.2, 0.6, 0.2, 0.9), 2.5)

func _on_joy_gui_input(event: InputEvent) -> void:
	var center := joy_base.size * 0.5
	var max_dist := (minf(joy_base.size.x, joy_base.size.y) * 0.5) - (joy_knob.size.x * 0.45)
	if event is InputEventScreenTouch:
		if event.pressed and joy_touch_index == -1:
			joy_touch_index = event.index
			_update_joystick(event.position, center, max_dist)
		elif not event.pressed and event.index == joy_touch_index:
			joy_touch_index = -1; joy_vector = Vector2.ZERO; joy_knob.position = center - (joy_knob.size * 0.5)
	elif event is InputEventScreenDrag and event.index == joy_touch_index:
		_update_joystick(event.position, center, max_dist)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			joy_touch_index = 0; _update_joystick(event.position, center, max_dist)
		else:
			joy_touch_index = -1; joy_vector = Vector2.ZERO; joy_knob.position = center - (joy_knob.size * 0.5)
	elif event is InputEventMouseMotion and joy_touch_index == 0:
		_update_joystick(event.position, center, max_dist)

func _update_joystick(touch_pos: Vector2, center: Vector2, max_dist: float) -> void:
	var delta := touch_pos - center
	if delta.length() > max_dist:
		delta = delta.normalized() * max_dist
	joy_knob.position = center + delta - (joy_knob.size * 0.5)
	joy_vector = delta / max_dist

func _create_round_button(label_text: String, bg_col: Color, btn_size: Vector2) -> Button:
	var btn := Button.new()
	btn.text = label_text; btn.custom_minimum_size = btn_size; btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 16)
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg_col; normal.border_color = Color(1.0, 1.0, 1.0, 0.65)
	normal.set_border_width_all(3); normal.set_corner_radius_all(int(btn_size.x * 0.5))
	var pressed := normal.duplicate(); pressed.bg_color = bg_col.darkened(0.25)
	btn.add_theme_stylebox_override("normal", normal); btn.add_theme_stylebox_override("hover", normal)
	btn.add_theme_stylebox_override("pressed", pressed)
	return btn

func _create_pill_button(label_text: String, bg_col: Color) -> Button:
	var btn := Button.new()
	btn.text = label_text; btn.custom_minimum_size = Vector2(102, 50); btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 15)
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg_col; normal.border_color = Color(1.0, 1.0, 1.0, 0.7)
	normal.set_border_width_all(2); normal.set_corner_radius_all(14)
	var pressed := normal.duplicate(); pressed.bg_color = bg_col.darkened(0.25)
	btn.add_theme_stylebox_override("normal", normal); btn.add_theme_stylebox_override("hover", normal)
	btn.add_theme_stylebox_override("pressed", pressed)
	return btn
