@tool
extends Node3D

enum LightingMode { VERTEX_COLOR, PER_PIXEL }

@export_group("Map Settings")
@export var map_size: float = 240.0
@export var grid_resolution: int = 76              # 60 FPS optimized grid (smooth & fast on Android)
@export var add_road_lights: bool = true
@export var add_grass_tufts: bool = true
@export var generate_collision: bool = true

@export_group("Storage Crate Settings (Inbuilt + .glb Override)")
@export var spawn_default_storage_crate: bool = true
@export var default_crate_position: Vector3 = Vector3(3.2, 0.0, 2.5)
@export var crate_custom_glb_model: PackedScene
@export var crate_model_scale: float = 1.0

@export_group("Lighting Mode & Performance Test")
@export var lighting_mode: LightingMode = LightingMode.PER_PIXEL:
	set(value):
		lighting_mode = value
		if is_inside_tree():
			_rebuild_world()

@export var max_active_omni_lights: int = 7        # Mobile GLES3 limit = 8 lights max per mesh!

@export_group("Light Baking & Mobile Optimization")
@export var setup_lightmap_gi: bool = true
@export var baked_sun_direction: Vector3 = Vector3(-0.55, -0.72, -0.42)
@export var grass_instance_count: int = 600

const COL_GRASS_VALLEY := Color(0.18, 0.58, 0.12)
const COL_GRASS_LUSH   := Color(0.24, 0.68, 0.15)
const COL_HILL_GREEN   := Color(0.12, 0.44, 0.10)
const COL_ROCK_MID     := Color(0.40, 0.39, 0.42)
const COL_ROCK_DARK    := Color(0.28, 0.27, 0.30)
const COL_SNOW_PEAK    := Color(0.95, 0.97, 1.00)
const COL_ROAD_MAIN    := Color(0.72, 0.52, 0.28)
const COL_ROAD_CENTER  := Color(0.80, 0.62, 0.36)
const COL_ROAD_CURB    := Color(0.48, 0.32, 0.16)
const COL_RIVER_SAND   := Color(0.84, 0.72, 0.46)

var shared_bulb_mat: ShaderMaterial = null
var street_omni_lights: Array[OmniLight3D] = []
var night_lights_on: bool = false
var day_night_ref: Node = null
var _light_cull_timer: float = 0.0

# Shared Storage Crate System
var crate_items: Dictionary = {}
var _crate_ui_layer: CanvasLayer = null
var _crate_panel: PanelContainer = null
var _crate_list_vbox: VBoxContainer = null
var _bag_list_vbox: VBoxContainer = null
var _crate_near_count: int = 0
var _crate_is_open: bool = false

func _ready() -> void:
	if not Engine.is_editor_hint():
		Engine.max_fps = 60
		get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		get_viewport().scaling_3d_scale = 0.75

	_rebuild_world()

	if not Engine.is_editor_hint():
		_build_crate_storage_ui()
		call_deferred("_connect_day_night_lights")
		call_deferred("_restore_active_save")

func _rebuild_world() -> void:
	_clear_generated_children()
	setup_environment_and_sun()
	generate_terrain_mesh()
	generate_river_water_shader()
	generate_wooden_bridge()
	if add_road_lights:
		generate_road_lights_and_posts()
	if add_grass_tufts:
		generate_instanced_grass()
	if spawn_default_storage_crate:
		generate_default_storage_crate()
	if generate_collision and not Engine.is_editor_hint():
		generate_map_boundary_walls()
	if setup_lightmap_gi:
		setup_baked_lightmap_node()

# ==========================================================
# STORAGE CRATE 3D + INTERACTION + 1-BUTTON WITHDRAW UI
# ==========================================================
func generate_default_storage_crate() -> void:
	var crate_body := StaticBody3D.new()
	crate_body.name = "FarmStorageCrate"
	add_child(crate_body)

	var t_info := sample_terrain(default_crate_position.x, default_crate_position.z)
	var gy: float = default_crate_position.y if absf(default_crate_position.y) > 0.01 else float(t_info["y"])
	crate_body.position = Vector3(default_crate_position.x, gy, default_crate_position.z)

	if crate_custom_glb_model != null:
		var inst := crate_custom_glb_model.instantiate() as Node3D
		if inst != null:
			inst.scale = Vector3.ONE * crate_model_scale
			crate_body.add_child(inst)
	else:
		_build_inbuilt_crate_mesh(crate_body)

	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.95, 0.88, 0.95)
	col.shape = box
	col.position = Vector3(0.0, 0.44, 0.0)
	crate_body.add_child(col)

	if not Engine.is_editor_hint():
		attach_crate_interaction(crate_body)

func _build_inbuilt_crate_mesh(parent: Node3D) -> void:
	var plank_mat := StandardMaterial3D.new()
	plank_mat.albedo_color = Color(0.62, 0.38, 0.16)
	plank_mat.roughness = 0.82

	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.36, 0.20, 0.08)
	frame_mat.roughness = 0.88

	var iron_mat := StandardMaterial3D.new()
	iron_mat.albedo_color = Color(0.28, 0.30, 0.34)
	iron_mat.metallic = 0.65
	iron_mat.roughness = 0.45

	var core := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.88, 0.82, 0.88)
	cm.material = plank_mat
	core.mesh = cm
	core.position = Vector3(0.0, 0.41, 0.0)
	parent.add_child(core)

	for sy in [0.12, 0.41, 0.72]:
		var slat := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.94, 0.09, 0.94)
		sm.material = frame_mat
		slat.mesh = sm
		slat.position = Vector3(0.0, sy, 0.0)
		parent.add_child(slat)

	for cx in [-0.43, 0.43]:
		for cz in [-0.43, 0.43]:
			var post := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.10, 0.86, 0.10)
			pm.material = frame_mat
			post.mesh = pm
			post.position = Vector3(cx, 0.43, cz)
			parent.add_child(post)

	var latch := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(0.16, 0.14, 0.06)
	lm.material = iron_mat
	latch.mesh = lm
	latch.position = Vector3(0.0, 0.56, 0.46)
	parent.add_child(latch)

func attach_crate_interaction(crate_node: Node3D) -> void:
	var area := Area3D.new()
	area.name = "CrateInteractZone"
	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 2.6
	col.shape = sph
	area.add_child(col)
	crate_node.add_child(area)

	var lbl := Label3D.new()
	lbl.text = "📦 STORAGE CRATE
[HAND] Saman Rakhein / Nikalein"
	lbl.font_size = 32
	lbl.outline_size = 6
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0.0, 1.25, 0.0)
	lbl.modulate = Color(1.0, 0.88, 0.35)
	lbl.visible = false
	crate_node.add_child(lbl)

	area.body_entered.connect(func(body: Node3D):
		if body.is_in_group("player"):
			_crate_near_count += 1
			lbl.visible = true
			if body.has_signal("interact_pressed") and not body.interact_pressed.is_connected(_on_crate_interact):
				body.interact_pressed.connect(_on_crate_interact)
			if body.has_method("show_notification"):
				body.show_notification("Storage Crate: HAND dabayein saman rakhne ya nikalne ke liye!", 2.0)
	)
	area.body_exited.connect(func(body: Node3D):
		if body.is_in_group("player"):
			_crate_near_count = maxi(0, _crate_near_count - 1)
			lbl.visible = false
			if _crate_near_count == 0:
				if body.has_signal("interact_pressed") and body.interact_pressed.is_connected(_on_crate_interact):
					body.interact_pressed.disconnect(_on_crate_interact)
				if _crate_is_open:
					_close_crate_ui()
	)

func _on_crate_interact() -> void:
	if _crate_near_count <= 0:
		return
	if _crate_is_open:
		_close_crate_ui()
	else:
		_open_crate_ui()

func _open_crate_ui() -> void:
	_crate_is_open = true
	if _crate_panel:
		_crate_panel.visible = true
	_refresh_crate_ui()

func _close_crate_ui() -> void:
	_crate_is_open = false
	if _crate_panel:
		_crate_panel.visible = false

func _build_crate_storage_ui() -> void:
	_crate_ui_layer = CanvasLayer.new()
	_crate_ui_layer.name = "CrateStorageHUD"
	_crate_ui_layer.layer = 14
	add_child(_crate_ui_layer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crate_ui_layer.add_child(center)

	_crate_panel = PanelContainer.new()
	_crate_panel.visible = false
	_crate_panel.custom_minimum_size = Vector2(560, 410)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(0.10, 0.12, 0.16, 0.97)
	psb.border_color = Color(0.92, 0.65, 0.20, 1.0)
	psb.set_border_width_all(3); psb.set_corner_radius_all(16); psb.set_content_margin_all(14)
	_crate_panel.add_theme_stylebox_override("panel", psb)
	center.add_child(_crate_panel)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 10)
	_crate_panel.add_child(main_vbox)

	var top_row := HBoxContainer.new()
	main_vbox.add_child(top_row)

	var title := Label.new()
	title.text = "📦 STORAGE CRATE & PLAYER BAG"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	top_row.add_child(title)

	var close_btn := Button.new()
	close_btn.text = " X "
	close_btn.custom_minimum_size = Vector2(36, 34)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(_close_crate_ui)
	top_row.add_child(close_btn)

	# One-Button Quick Actions Row (Store Held Item + Take All Back)
	var quick_row := HBoxContainer.new()
	quick_row.add_theme_constant_override("separation", 10)
	main_vbox.add_child(quick_row)

	var store_held_btn := Button.new()
	store_held_btn.text = "⬇ HAATH KA SAMAN CRATE MEIN DALEIN"
	store_held_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	store_held_btn.custom_minimum_size = Vector2(0, 38)
	store_held_btn.focus_mode = Control.FOCUS_NONE
	var sh_sb := StyleBoxFlat.new(); sh_sb.bg_color = Color(0.20, 0.56, 0.26); sh_sb.set_corner_radius_all(10)
	store_held_btn.add_theme_stylebox_override("normal", sh_sb)
	store_held_btn.pressed.connect(_store_held_item_in_crate)
	quick_row.add_child(store_held_btn)

	var take_all_btn := Button.new()
	take_all_btn.text = "⬆ SARA SAMAN WAPAS LEIN (1-CLICK)"
	take_all_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	take_all_btn.custom_minimum_size = Vector2(0, 38)
	take_all_btn.focus_mode = Control.FOCUS_NONE
	var ta_sb := StyleBoxFlat.new(); ta_sb.bg_color = Color(0.84, 0.48, 0.14); ta_sb.set_corner_radius_all(10)
	take_all_btn.add_theme_stylebox_override("normal", ta_sb)
	take_all_btn.pressed.connect(_take_all_from_crate)
	quick_row.add_child(take_all_btn)

	var split_hbox := HBoxContainer.new()
	split_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split_hbox.add_theme_constant_override("separation", 12)
	main_vbox.add_child(split_hbox)

	# Left Column: Player Bag
	var bag_col := VBoxContainer.new()
	bag_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split_hbox.add_child(bag_col)

	var bag_hdr := Label.new()
	bag_hdr.text = "🎒 PLAYER INVENTORY (BAG)"
	bag_hdr.add_theme_font_size_override("font_size", 13)
	bag_hdr.add_theme_color_override("font_color", Color(0.55, 0.90, 1.0))
	bag_col.add_child(bag_hdr)

	var bag_scroll := ScrollContainer.new()
	bag_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_col.add_child(bag_scroll)

	_bag_list_vbox = VBoxContainer.new()
	_bag_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bag_list_vbox.add_theme_constant_override("separation", 6)
	bag_scroll.add_child(_bag_list_vbox)

	# Right Column: Crate Contents
	var crate_col := VBoxContainer.new()
	crate_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split_hbox.add_child(crate_col)

	var crate_hdr := Label.new()
	crate_hdr.text = "📦 CRATE STORAGE"
	crate_hdr.add_theme_font_size_override("font_size", 13)
	crate_hdr.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
	crate_col.add_child(crate_hdr)

	var crate_scroll := ScrollContainer.new()
	crate_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	crate_col.add_child(crate_scroll)

	_crate_list_vbox = VBoxContainer.new()
	_crate_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_crate_list_vbox.add_theme_constant_override("separation", 6)
	crate_scroll.add_child(_crate_list_vbox)

func _refresh_crate_ui() -> void:
	if _bag_list_vbox == null or _crate_list_vbox == null:
		return
	for c in _bag_list_vbox.get_children():
		c.queue_free()
	for c in _crate_list_vbox.get_children():
		c.queue_free()

	var player := get_tree().get_first_node_in_group("player")
	if player == null or not ("bag_items" in player):
		return

	var bag: Dictionary = player.bag_items
	if bag.is_empty():
		var e1 := Label.new()
		e1.text = "Bag khali hai."
		e1.add_theme_font_size_override("font_size", 12)
		_bag_list_vbox.add_child(e1)
	else:
		for item_id in bag.keys():
			var info: Dictionary = bag[item_id]
			var card := PanelContainer.new()
			var cs := StyleBoxFlat.new(); cs.bg_color = Color(0.16, 0.22, 0.28); cs.set_corner_radius_all(8); cs.set_content_margin_all(6)
			card.add_theme_stylebox_override("panel", cs)
			_bag_list_vbox.add_child(card)

			var row := HBoxContainer.new()
			card.add_child(row)

			var lbl := Label.new()
			lbl.text = "%s (x%d)" % [str(info["name"]), int(info["count"])]
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.add_theme_font_size_override("font_size", 12)
			row.add_child(lbl)

			var put_btn := Button.new()
			put_btn.text = "CRATE ->"
			put_btn.focus_mode = Control.FOCUS_NONE
			put_btn.add_theme_font_size_override("font_size", 11)
			var iid: String = str(item_id)
			put_btn.pressed.connect(func():
				_transfer_bag_to_crate(iid, 1)
			)
			row.add_child(put_btn)

	if crate_items.is_empty():
		var e2 := Label.new()
		e2.text = "Crate khali hai."
		e2.add_theme_font_size_override("font_size", 12)
		_crate_list_vbox.add_child(e2)
	else:
		for c_id in crate_items.keys():
			var c_info: Dictionary = crate_items[c_id]
			var card2 := PanelContainer.new()
			var cs2 := StyleBoxFlat.new(); cs2.bg_color = Color(0.24, 0.20, 0.14); cs2.set_corner_radius_all(8); cs2.set_content_margin_all(6)
			card2.add_theme_stylebox_override("panel", cs2)
			_crate_list_vbox.add_child(card2)

			var row2 := HBoxContainer.new()
			card2.add_child(row2)

			var lbl2 := Label.new()
			lbl2.text = "%s (x%d)" % [str(c_info["name"]), int(c_info["count"])]
			lbl2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl2.add_theme_font_size_override("font_size", 12)
			row2.add_child(lbl2)

			var take_btn := Button.new()
			take_btn.text = "<- LEIN"
			take_btn.focus_mode = Control.FOCUS_NONE
			take_btn.add_theme_font_size_override("font_size", 11)
			var cid_copy: String = str(c_id)
			take_btn.pressed.connect(func():
				_transfer_crate_to_bag(cid_copy, 1)
			)
			row2.add_child(take_btn)

func _transfer_bag_to_crate(item_id: String, qty: int) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not player.has_method("has_item"):
		return
	if not player.has_item(item_id, qty):
		return
	var meta: Dictionary = player.bag_items[item_id].duplicate(true)
	if player.consume_item(item_id, qty):
		if crate_items.has(item_id):
			crate_items[item_id]["count"] = int(crate_items[item_id]["count"]) + qty
		else:
			meta["count"] = qty
			crate_items[item_id] = meta
		_refresh_crate_ui()
		if player.has_method("save_player_data"):
			player.save_player_data()

func _transfer_crate_to_bag(item_id: String, qty: int) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not crate_items.has(item_id):
		return
	var entry: Dictionary = crate_items[item_id]
	var avail: int = int(entry["count"])
	var take_qty: int = mini(qty, avail)
	if take_qty <= 0:
		return
	player.add_item(item_id, str(entry["name"]), take_qty, entry.get("color", Color.GREEN), bool(entry.get("is_seed", false)))
	entry["count"] = avail - take_qty
	if int(entry["count"]) <= 0:
		crate_items.erase(item_id)
	_refresh_crate_ui()
	if player.has_method("save_player_data"):
		player.save_player_data()

func _store_held_item_in_crate() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null or not player.has_method("get_held_bag_item_id"):
		return
	var held_id: String = str(player.get_held_bag_item_id())
	if held_id == "":
		if player.has_method("show_notification"):
			player.show_notification("Haath mein koi Bag/Harvest item nahi hai!")
		return
	var count: int = int(player.get_item_count(held_id))
	if count > 0:
		_transfer_bag_to_crate(held_id, count)
		if player.has_method("show_notification"):
			player.show_notification("Haath ka saman Crate mein rakh diya!")

func _take_all_from_crate() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	if crate_items.is_empty():
		if player.has_method("show_notification"):
			player.show_notification("Crate mein koi saman nahi hai!")
		return
	var keys := crate_items.keys().duplicate()
	for k in keys:
		var qty: int = int(crate_items[k]["count"])
		_transfer_crate_to_bag(str(k), qty)
	if player.has_method("show_notification"):
		player.show_notification("Crate ka sara saman wapas Bag mein le liya!")

func export_crate_save_data() -> Dictionary:
	return crate_items.duplicate(true)

func import_crate_save_data(saved_crate: Dictionary) -> void:
	crate_items = saved_crate.duplicate(true)
	if _crate_is_open:
		_refresh_crate_ui()

# ==========================================================
# WORLD GENERATION & SAVE RESTORE
# ==========================================================
func _restore_active_save() -> void:
	var sm := get_tree().root.get_node_or_null("SaveManager")
	if sm == null:
		var sm_script := load("res://world/player/save_maneger.gd")
		if sm_script:
			sm = sm_script.new()
			sm.name = "SaveManager"
			get_tree().root.add_child(sm)
	if sm:
		if get_tree().root.has_meta("active_save_slot"):
			sm.active_slot = str(get_tree().root.get_meta("active_save_slot"))
		if sm.has_save(sm.active_slot):
			sm.load_full_game(sm.active_slot)
		else:
			sm.save_full_game(sm.active_slot, true)

func _connect_day_night_lights() -> void:
	day_night_ref = get_tree().get_first_node_in_group("day_night_system")
	if day_night_ref and "time_of_day" in day_night_ref:
		var hr: float = float(day_night_ref.time_of_day)
		night_lights_on = (hr >= 18.5 or hr < 6.0)
		_apply_night_light_state(night_lights_on)

func _process(delta: float) -> void:
	if Engine.is_editor_hint() or day_night_ref == null or not ("time_of_day" in day_night_ref):
		return

	var hr: float = float(day_night_ref.time_of_day)
	var should_be_on: bool = (hr >= 18.5 or hr < 6.0)
	if should_be_on != night_lights_on:
		night_lights_on = should_be_on
		_apply_night_light_state(night_lights_on)

	if night_lights_on and not street_omni_lights.is_empty():
		_light_cull_timer += delta
		if _light_cull_timer >= 0.25:
			_light_cull_timer = 0.0
			_update_nearest_omni_lights()

func _apply_night_light_state(is_night: bool) -> void:
	if shared_bulb_mat != null:
		shared_bulb_mat.set_shader_parameter("is_night", 1.0 if is_night else 0.0)
	if not is_night:
		for l in street_omni_lights:
			if is_instance_valid(l):
				l.visible = false
	else:
		_update_nearest_omni_lights()

func _update_nearest_omni_lights() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var ref_pos := cam.global_position

	var ranked: Array = []
	for l in street_omni_lights:
		if is_instance_valid(l):
			ranked.append({"light": l, "dist_sq": ref_pos.distance_squared_to(l.global_position)})

	ranked.sort_custom(func(a, b): return a["dist_sq"] < b["dist_sq"])

	var limit: int = clampi(max_active_omni_lights, 1, 8)
	for i in range(ranked.size()):
		var light_node: OmniLight3D = ranked[i]["light"]
		light_node.visible = (i < limit)

func _clear_generated_children() -> void:
	var names: Array[String] = [
		"WorldEnvironment", "SunLight", "ValleyTerrain", "ValleyRiverWater",
		"RiverWoodenBridge", "RoadsideStreetLights", "ValleyGrassMultiMesh",
		"FarmStorageCrate", "MapBoundaryWalls", "WorldLightmapGI"
	]
	for n in names:
		var existing := get_node_or_null(n)
		if existing:
			remove_child(existing)
			existing.queue_free()

func setup_environment_and_sun() -> void:
	var env_node := WorldEnvironment.new()
	env_node.name = "WorldEnvironment"
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.22, 0.55, 0.92)
	sky_mat.sky_horizon_color = Color(0.68, 0.85, 0.98)
	sky_mat.ground_bottom_color = Color(0.18, 0.32, 0.14)
	sky_mat.ground_horizon_color = Color(0.55, 0.72, 0.52)
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.86, 0.96)
	env.fog_density = 0.0025
	env_node.environment = env
	add_child(env_node)

	var sun := DirectionalLight3D.new()
	sun.name = "SunLight"
	sun.rotation_degrees = Vector3(-48.0, 35.0, 0.0)
	sun.light_color = Color(1.0, 0.96, 0.86)
	sun.light_energy = 1.10
	sun.light_bake_mode = Light3D.BAKE_STATIC
	sun.shadow_enabled = false
	add_child(sun)

func setup_baked_lightmap_node() -> void:
	var lm := LightmapGI.new()
	lm.name = "WorldLightmapGI"
	lm.quality = LightmapGI.BAKE_QUALITY_LOW
	lm.bounces = 1
	lm.use_denoiser = true
	lm.directional = false
	lm.max_texture_size = 2048
	add_child(lm)

func ns_road_x(z: float) -> float:
	return sin(z * 0.035) * 4.2

func ew_road_z(x: float) -> float:
	return -14.0 + cos(x * 0.03) * 3.0

func river_z_at(x: float) -> float:
	return -44.0 + sin(x * 0.04) * 7.5 - (x * 0.08)

func get_road_dist(x: float, z: float) -> float:
	var d_ns: float = absf(x - ns_road_x(z))
	var d_ew: float = absf(z - ew_road_z(x)) if x <= 52.0 else 999.0
	var d_loop_e: float = absf(x - 32.0) if (z >= -14.0 and z <= 34.0) else 999.0
	var d_loop_n: float = absf(z - 34.0) if (x >= 0.0 and x <= 32.0) else 999.0
	var d_west_n: float = absf(z - 20.0) if (x >= -36.0 and x <= 0.0) else 999.0
	var d_west_s: float = absf(x + 36.0) if (z >= -14.0 and z <= 20.0) else 999.0
	return minf(minf(minf(d_ns, d_ew), minf(d_loop_e, d_loop_n)), minf(d_west_n, d_west_s))

func get_river_dist(x: float, z: float) -> float:
	return absf(z - river_z_at(x))

func sample_terrain(x: float, z: float) -> Dictionary:
	var r_oval: float = Vector2(x * 0.94, z * 0.94).length()
	var road_d: float = get_road_dist(x, z)
	var river_d: float = get_river_dist(x, z)
	var y: float = 0.0

	if r_oval <= 64.0:
		y = 0.0
		if road_d > 5.0 and river_d > 6.5:
			y = (sin(x * 0.10) * cos(z * 0.10)) * 0.12
	else:
		var t: float = (r_oval - 64.0) / 56.0
		var pass_factor: float = 1.0
		if absf(x - ns_road_x(z)) < 9.5 and absf(z) > 55.0:
			pass_factor = 0.14
		elif absf(z - ew_road_z(x)) < 9.5 and x < -55.0:
			pass_factor = 0.14

		var ridge1: float = absf(sin(x * 0.055 + z * 0.035))
		var ridge2: float = absf(cos(x * 0.045 - z * 0.060))
		var peak_noise: float = 0.55 + 0.45 * (ridge1 * 0.6 + ridge2 * 0.4)

		y = pow(t, 1.65) * 44.0 * peak_noise * pass_factor
		if t > 0.42:
			y += pow(t - 0.42, 1.45) * 32.0 * ridge1 * pass_factor

	if r_oval < 72.0 and river_d < 5.2:
		y = -0.85 if river_d < 3.2 else -0.25

	if road_d < 3.4 and y < 6.5:
		if road_d < 1.3:
			y = maxf(0.06, y * 0.90 + 0.06)
		elif road_d < 2.5:
			y = maxf(0.04, y * 0.90 + 0.04)
		else:
			y = maxf(0.01, y * 0.92 + 0.01)

	var col: Color = COL_GRASS_VALLEY
	if y < -0.04 and river_d < 5.6:
		col = COL_RIVER_SAND
	elif road_d < 1.15 and y < 7.0:
		col = COL_ROAD_CENTER
	elif road_d < 2.55 and y < 7.0:
		col = COL_ROAD_MAIN
	elif road_d < 3.45 and y < 7.0:
		col = COL_ROAD_CURB
	elif y < 2.4:
		col = COL_GRASS_LUSH if (sin(x * 0.08) + cos(z * 0.08)) > 0.55 else COL_GRASS_VALLEY
	elif y < 10.5:
		col = COL_HILL_GREEN
	elif y < 23.0:
		col = COL_ROCK_MID
	elif y < 34.0:
		col = COL_ROCK_DARK
	else:
		col = COL_SNOW_PEAK

	return {"y": y, "col": col, "road_d": road_d, "river_d": river_d}

func generate_terrain_mesh() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var half: float = map_size * 0.5
	var step: float = map_size / float(grid_resolution)
	var sun_dir := -baked_sun_direction.normalized()

	var pts: Array = []
	for iz in range(grid_resolution + 1):
		var row: Array = []
		var z: float = -half + iz * step
		for ix in range(grid_resolution + 1):
			var x: float = -half + ix * step
			var info := sample_terrain(x, z)
			row.append(Vector3(x, info["y"], z))
		pts.append(row)

	var col_faces := PackedVector3Array()
	var do_col: bool = generate_collision and not Engine.is_editor_hint()
	if do_col:
		col_faces.resize(grid_resolution * grid_resolution * 6)
	var face_idx: int = 0

	for iz in range(grid_resolution):
		for ix in range(grid_resolution):
			var v00: Vector3 = pts[iz][ix]
			var v10: Vector3 = pts[iz][ix + 1]
			var v11: Vector3 = pts[iz + 1][ix + 1]
			var v01: Vector3 = pts[iz + 1][ix]

			var cx: float = (v00.x + v11.x) * 0.5
			var cz: float = (v00.z + v11.z) * 0.5
			var f_info := sample_terrain(cx, cz)
			var base_c: Color = f_info["col"]

			var n1 := (v11 - v00).cross(v10 - v00).normalized()
			var n2 := (v01 - v00).cross(v11 - v00).normalized()
			var avg_n := (n1 + n2).normalized()

			var sun_lit: float = clampf(avg_n.dot(sun_dir) * 0.55 + 0.55, 0.52, 1.18)
			var ao: float = 1.0
			if float(f_info["river_d"]) < 4.5:
				ao = 0.86
			elif float(f_info["road_d"]) > 2.4 and float(f_info["road_d"]) < 3.6:
				ao = 0.90

			var baked_c := Color(
				clampf(base_c.r * sun_lit * ao, 0.0, 1.0),
				clampf(base_c.g * sun_lit * ao, 0.0, 1.0),
				clampf(base_c.b * sun_lit * ao, 0.0, 1.0)
			)

			var uv00 := Vector2(float(ix) / grid_resolution, float(iz) / grid_resolution)
			var uv10 := Vector2(float(ix + 1) / grid_resolution, float(iz) / grid_resolution)
			var uv11 := Vector2(float(ix + 1) / grid_resolution, float(iz + 1) / grid_resolution)
			var uv01 := Vector2(float(ix) / grid_resolution, float(iz + 1) / grid_resolution)

			st.set_color(baked_c); st.set_uv(uv00); st.set_uv2(uv00); st.add_vertex(v00)
			st.set_color(baked_c); st.set_uv(uv10); st.set_uv2(uv10); st.add_vertex(v10)
			st.set_color(baked_c); st.set_uv(uv11); st.set_uv2(uv11); st.add_vertex(v11)

			st.set_color(baked_c); st.set_uv(uv00); st.set_uv2(uv00); st.add_vertex(v00)
			st.set_color(baked_c); st.set_uv(uv11); st.set_uv2(uv11); st.add_vertex(v11)
			st.set_color(baked_c); st.set_uv(uv01); st.set_uv2(uv01); st.add_vertex(v01)

			if do_col:
				col_faces[face_idx] = v00
				col_faces[face_idx + 1] = v10
				col_faces[face_idx + 2] = v11
				col_faces[face_idx + 3] = v00
				col_faces[face_idx + 4] = v11
				col_faces[face_idx + 5] = v01
				face_idx += 6

	st.generate_normals()
	var mesh := st.commit()

	var use_vertex_lighting: bool = (lighting_mode == LightingMode.VERTEX_COLOR)
	var render_flags: String = "render_mode vertex_lighting, diffuse_lambert, specular_disabled;" if use_vertex_lighting else "render_mode diffuse_burley, specular_schlick_ggx;"

	var shader := Shader.new()
	shader.code = """
	shader_type spatial;
	%s

	varying vec3 world_pos;

	float hash(vec2 p) {
		return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
	}

	float noise(vec2 p) {
		vec2 i = floor(p);
		vec2 f = fract(p);
		f = f * f * (3.0 - 2.0 * f);
		return mix(
			mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x),
			f.y
		);
	}

	void vertex() {
		world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	}

	void fragment() {
		float detail = (noise(world_pos.xz * 0.55) - 0.5) * 0.08;
		ALBEDO = clamp(COLOR.rgb + detail, 0.0, 1.0);
		ROUGHNESS = 0.88;
	}
	""" % render_flags

	var mat := ShaderMaterial.new()
	mat.shader = shader
	mesh.surface_set_material(0, mat)

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "ValleyTerrain"
	mesh_inst.mesh = mesh
	mesh_inst.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	add_child(mesh_inst)

	if do_col:
		var terrain_body := StaticBody3D.new()
		terrain_body.name = "TerrainCollisionBody"
		var poly_shape := ConcavePolygonShape3D.new()
		poly_shape.set_faces(col_faces)
		var col_node := CollisionShape3D.new()
		col_node.shape = poly_shape
		terrain_body.add_child(col_node)
		mesh_inst.add_child(terrain_body)

func generate_river_water_shader() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs: int = 48
	var x_start: float = -72.0
	var x_end: float = 72.0
	var step: float = (x_end - x_start) / float(segs)
	var half_w: float = 4.4

	for i in range(segs):
		var x0: float = x_start + i * step
		var x1: float = x_start + (i + 1) * step
		var z0: float = river_z_at(x0)
		var z1: float = river_z_at(x1)

		var p00 := Vector3(x0, -0.22, z0 - half_w)
		var p10 := Vector3(x1, -0.22, z1 - half_w)
		var p11 := Vector3(x1, -0.22, z1 + half_w)
		var p01 := Vector3(x0, -0.22, z0 + half_w)

		st.set_uv(Vector2(float(i) * 0.5, 0.0)); st.add_vertex(p00)
		st.set_uv(Vector2(float(i + 1) * 0.5, 0.0)); st.add_vertex(p10)
		st.set_uv(Vector2(float(i + 1) * 0.5, 1.0)); st.add_vertex(p11)

		st.set_uv(Vector2(float(i) * 0.5, 0.0)); st.add_vertex(p00)
		st.set_uv(Vector2(float(i + 1) * 0.5, 1.0)); st.add_vertex(p11)
		st.set_uv(Vector2(float(i) * 0.5, 1.0)); st.add_vertex(p01)

	st.generate_normals()
	var water_mesh := st.commit()

	var w_shader := Shader.new()
	w_shader.code = """
	shader_type spatial;
	render_mode unshaded;

	void fragment() {
		float wave1 = sin(UV.x * 8.0 - TIME * 2.2 + sin(UV.y * 6.0));
		float ripple = wave1 * 0.5 + 0.5;
		float edge_foam = smoothstep(0.36, 0.48, abs(UV.y - 0.5));

		vec3 water_col = mix(vec3(0.08, 0.52, 0.82), vec3(0.24, 0.78, 0.96), ripple);
		ALBEDO = mix(water_col, vec3(0.92, 0.98, 1.0), edge_foam * 0.65);
	}
	"""
	var w_mat := ShaderMaterial.new()
	w_mat.shader = w_shader
	water_mesh.surface_set_material(0, w_mat)

	var water_inst := MeshInstance3D.new()
	water_inst.name = "ValleyRiverWater"
	water_inst.mesh = water_mesh
	water_inst.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(water_inst)

func generate_wooden_bridge() -> void:
	var bridge_root := Node3D.new()
	bridge_root.name = "RiverWoodenBridge"
	add_child(bridge_root)

	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = Color(0.50, 0.28, 0.11)
	wood_mat.roughness = 0.85

	var dark_wood_mat := StandardMaterial3D.new()
	dark_wood_mat.albedo_color = Color(0.32, 0.17, 0.06)
	dark_wood_mat.roughness = 0.88

	var bz: float = river_z_at(0.0)
	var bx: float = ns_road_x(bz)
	var bridge_w: float = 5.4
	var bridge_l: float = 11.5

	if generate_collision and not Engine.is_editor_hint():
		var body := StaticBody3D.new()
		body.name = "BridgeCollider"
		bridge_root.add_child(body)

		var deck_col := CollisionShape3D.new()
		var deck_box := BoxShape3D.new()
		deck_box.size = Vector3(bridge_w, 0.24, bridge_l)
		deck_col.shape = deck_box
		deck_col.position = Vector3(bx, 0.14, bz)
		body.add_child(deck_col)

		for side_s in [-1.0, 1.0]:
			var rail_col := CollisionShape3D.new()
			var rail_box := BoxShape3D.new()
			rail_box.size = Vector3(0.24, 1.20, bridge_l)
			rail_col.shape = rail_box
			rail_col.position = Vector3(bx + side_s * (bridge_w * 0.46), 0.75, bz)
			body.add_child(rail_col)

	var plank_mesh := BoxMesh.new()
	plank_mesh.size = Vector3(bridge_w, 0.14, 0.55)
	plank_mesh.material = wood_mat

	for i in range(18):
		var pz: float = (bz - bridge_l * 0.5) + (i + 0.5) * (bridge_l / 18.0)
		var px: float = ns_road_x(pz)
		var arch_y: float = 0.22 + sin((float(i) / 17.0) * PI) * 0.22
		var p := MeshInstance3D.new()
		p.mesh = plank_mesh
		p.position = Vector3(px, arch_y, pz)
		p.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		bridge_root.add_child(p)

	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.14, 0.12, bridge_l)
	rail_mesh.material = dark_wood_mat
	for side_s in [-1.0, 1.0]:
		var r := MeshInstance3D.new()
		r.mesh = rail_mesh
		r.position = Vector3(bx + side_s * (bridge_w * 0.46), 1.05, bz)
		r.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		bridge_root.add_child(r)

func generate_road_lights_and_posts() -> void:
	street_omni_lights.clear()

	var lights_root := Node3D.new()
	lights_root.name = "RoadsideStreetLights"
	add_child(lights_root)

	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.16, 0.18, 0.20)
	pole_mat.roughness = 0.55

	var glow_shader := Shader.new()
	glow_shader.code = """
	shader_type spatial;
	render_mode unshaded;

	uniform float is_night : hint_range(0.0, 1.0) = 0.0;

	void fragment() {
		float flicker = 0.92 + 0.08 * sin(TIME * 3.5 + MODEL_MATRIX[3].x);
		vec3 day_col = vec3(0.75, 0.78, 0.80);
		vec3 night_col = vec3(1.0, 0.88, 0.28) * flicker * 1.45;
		ALBEDO = mix(day_col, night_col, is_night);
	}
	"""
	shared_bulb_mat = ShaderMaterial.new()
	shared_bulb_mat.shader = glow_shader
	shared_bulb_mat.set_shader_parameter("is_night", 0.0)

	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.05
	pole_mesh.bottom_radius = 0.08
	pole_mesh.height = 2.8
	pole_mesh.radial_segments = 6
	pole_mesh.material = pole_mat

	var cap_mesh := CylinderMesh.new()
	cap_mesh.top_radius = 0.02
	cap_mesh.bottom_radius = 0.22
	cap_mesh.height = 0.14
	cap_mesh.radial_segments = 6
	cap_mesh.material = pole_mat

	var bulb_mesh := SphereMesh.new()
	bulb_mesh.radius = 0.13
	bulb_mesh.height = 0.24
	bulb_mesh.radial_segments = 8
	bulb_mesh.rings = 4
	bulb_mesh.material = shared_bulb_mat

	var pole_col_shape := CylinderShape3D.new()
	pole_col_shape.radius = 0.12
	pole_col_shape.height = 3.0

	var light_positions: Array[Vector3] = []
	for z_step in range(-64, 65, 18):
		var rx: float = ns_road_x(float(z_step))
		var side_s: float = -1.0 if (abs(z_step) % 36 == 0) else 1.0
		var lx: float = rx + side_s * 3.2
		var info := sample_terrain(lx, float(z_step))
		if float(info["river_d"]) > 6.5 and float(info["y"]) < 4.5:
			light_positions.append(Vector3(lx, info["y"], float(z_step)))

	for x_step in range(-54, 45, 22):
		if abs(x_step) < 8:
			continue
		var rz: float = ew_road_z(float(x_step))
		var lz: float = rz - 3.2
		var info := sample_terrain(float(x_step), lz)
		if float(info["river_d"]) > 6.5 and float(info["y"]) < 4.5:
			light_positions.append(Vector3(float(x_step), info["y"], lz))

	for pos in light_positions:
		var lamp := Node3D.new()
		lamp.position = pos

		var pole := MeshInstance3D.new()
		pole.mesh = pole_mesh
		pole.position = Vector3(0.0, 1.4, 0.0)
		pole.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		lamp.add_child(pole)

		var bulb := MeshInstance3D.new()
		bulb.mesh = bulb_mesh
		bulb.position = Vector3(0.0, 2.86, 0.0)
		lamp.add_child(bulb)

		var cap := MeshInstance3D.new()
		cap.mesh = cap_mesh
		cap.position = Vector3(0.0, 3.00, 0.0)
		cap.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		lamp.add_child(cap)

		var omni := OmniLight3D.new()
		omni.position = Vector3(0.0, 2.72, 0.0)
		omni.light_color = Color(1.0, 0.85, 0.38)
		omni.light_energy = 2.4
		omni.omni_range = 12.0
		omni.omni_attenuation = 1.35
		omni.shadow_enabled = false
		omni.visible = false
		lamp.add_child(omni)
		street_omni_lights.append(omni)

		if generate_collision and not Engine.is_editor_hint():
			var pole_body := StaticBody3D.new()
			var col := CollisionShape3D.new()
			col.shape = pole_col_shape
			col.position = Vector3(0.0, 1.5, 0.0)
			pole_body.add_child(col)
			lamp.add_child(pole_body)

		lights_root.add_child(lamp)

func generate_instanced_grass() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(3):
		var ang: float = i * 2.094
		var b := Basis(Vector3.UP, ang)
		st.add_vertex(b * Vector3(-0.18, 0.0, 0.0))
		st.add_vertex(b * Vector3( 0.18, 0.0, 0.0))
		st.add_vertex(b * Vector3( 0.04, 0.45, 0.06))
	st.generate_normals()
	var blade_mesh := st.commit()

	var grass_mat := StandardMaterial3D.new()
	grass_mat.albedo_color = Color(0.16, 0.60, 0.11)
	grass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	grass_mat.roughness = 0.85
	grass_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	blade_mesh.surface_set_material(0, grass_mat)

	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var transforms: Array[Transform3D] = []

	for _i in range(grass_instance_count):
		var gx: float = rng.randf_range(-68.0, 68.0)
		var gz: float = rng.randf_range(-68.0, 68.0)
		var info := sample_terrain(gx, gz)
		var in_center: bool = (gx > -26.0 and gx < 28.0 and gz > -32.0 and gz < 28.0)
		if not in_center and float(info["road_d"]) > 4.4 and float(info["river_d"]) > 6.2 and float(info["y"]) >= 0.0 and float(info["y"]) <= 3.5:
			var sc: float = rng.randf_range(0.85, 1.45)
			var rot: float = rng.randf_range(0.0, TAU)
			var t := Transform3D(Basis(Vector3.UP, rot).scaled(Vector3(sc, sc, sc)), Vector3(gx, float(info["y"]) - 0.02, gz))
			transforms.append(t)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = blade_mesh
	mm.instance_count = transforms.size()
	for idx in range(transforms.size()):
		mm.set_instance_transform(idx, transforms[idx])

	var mm_inst := MultiMeshInstance3D.new()
	mm_inst.name = "ValleyGrassMultiMesh"
	mm_inst.multimesh = mm
	add_child(mm_inst)

func generate_map_boundary_walls() -> void:
	var bounds := StaticBody3D.new()
	bounds.name = "MapBoundaryWalls"
	add_child(bounds)

	var half: float = map_size * 0.5
	var wall_h: float = 60.0
	var wall_t: float = 4.0

	var walls: Array[Dictionary] = [
		{"pos": Vector3(0.0, wall_h * 0.5, -half), "size": Vector3(map_size, wall_h, wall_t)},
		{"pos": Vector3(0.0, wall_h * 0.5,  half), "size": Vector3(map_size, wall_h, wall_t)},
		{"pos": Vector3(-half, wall_h * 0.5, 0.0), "size": Vector3(wall_t, wall_h, map_size)},
		{"pos": Vector3( half, wall_h * 0.5, 0.0), "size": Vector3(wall_t, wall_h, map_size)},
	]
	for w in walls:
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = w["size"]
		col.shape = box
		col.position = w["pos"]
		bounds.add_child(col)
