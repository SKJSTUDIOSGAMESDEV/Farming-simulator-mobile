extends CharacterBody3D

signal interact_pressed
signal phone_toggled(is_open: bool)
signal inventory_changed
signal money_changed(new_amount: int)
signal active_tool_changed(tool_id: String)

enum ToolType { EMPTY, KODALI, SEED, BUCKET, FOOD }

@export_group("ToolData Resources (.tres)")
@export var kodali_data: ToolData
@export var bucket_data: ToolData

@export_group("Movement & Camera")
@export var walk_speed: float = 5.0
@export var run_speed: float = 8.5
@export var jump_velocity: float = 4.6
@export var eye_height: float = 1.58
@export var touch_look_sensitivity: float = 0.005

@export_group("Survival Stats")
@export var max_stat_value: float = 100.0
@export var stamina_drain_per_sec: float = 14.0
@export var stamina_regen_per_sec: float = 11.0
@export var hunger_drain_per_sec: float = 0.22
@export var water_drain_per_sec: float = 0.30

@export_group("Fallback 3D Hand Models (.glb / .tscn)")
@export var default_seed_pouch_glb: PackedScene
@export var default_harvest_food_glb: PackedScene

@export_group("Master Game Resources")
@export var registered_crops: Array[CropData] = []
@export var registered_seeds: Array[SeedItemData] = []
@export var registered_foods: Array[FoodItemData] = []
@export var registered_mandi_crops: Array[MandiCropEntry] = []
@export var starting_money: int = 500

@export_group("Player Size")
@export var model_scale: float = 0.68
@export var player_height: float = 1.72
@export var player_radius: float = 0.28

const MAX_UPGRADE_LEVEL: int = 4
const UPGRADE_PRICES: Array[int] = [0, 300, 750, 1500]
const MAX_STEP_HEIGHT: float = 0.35
const MOUSE_LOOK_SENSITIVITY: float = 0.003
const MIN_PITCH_RAD: float = deg_to_rad(-80.0)
const MAX_PITCH_RAD: float = deg_to_rad(80.0)
const BASE_FOV: float = 75.0
const SPRINT_FOV: float = 82.0
const ICON_LOAD_SCRIPT_PATH: String = "res://Icons/Icon_load.gd"

var max_bucket_water: int = 5
var kodali_level: int = 1
var bucket_level: int = 1
var stamina_level: int = 1
var speed_level: int = 1
var bag_level: int = 1
var max_bag_slots: int = 12

var money: int = 500
var hp: float = 100.0
var stamina: float = 100.0
var hunger: float = 100.0
var water: float = 100.0

var current_tool: ToolType = ToolType.EMPTY
var held_tool_data: ToolData = null
var held_physical_tool: RigidBody3D = null
var _picked_visual_clone: Node3D = null
var bucket_water_charges: int = 0
var equipped_seed_id: String = ""
var equipped_food_id: String = ""

var stowed_physical_tools: Dictionary = {}
var nearby_interactable: Node = null
var current_interactable: Node = null

var hand_holder: Node3D
var kodali_visual: Node3D
var bucket_visual: Node3D
var seed_hand_holder: Node3D
var food_hand_holder: Node3D
var tool_swing_timer: float = 0.0
var eat_anim_timer: float = 0.0

var bag_items: Dictionary = {}
var current_bag_filter: String = "all"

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
var phone_frame: PanelContainer
var phone_screen_container: Control

# Full-Screen Mobile Touch Bag UI
var bag_overlay: PanelContainer
var bag_scroll: ScrollContainer
var bag_grid: GridContainer
var bag_cap_lbl: Label
var bag_money_lbl: Label
var bag_tab_buttons: Dictionary = {}

var toast_label: Label
var toast_timer: float = 0.0
var clock_label: Label
var money_label: Label
var held_tool_label: Label
var hand_under_tool_btn: Button
var drop_tool_btn: Button
var eat_btn: Button
var day_night_ref: Node = null
var _icon_loader_node: Node = null

var hp_bar: ProgressBar
var stamina_bar: ProgressBar
var hunger_bar: ProgressBar
var water_bar: ProgressBar
var hp_val_lbl: Label
var stamina_val_lbl: Label
var hunger_val_lbl: Label
var water_val_lbl: Label

var sfx_players: Dictionary = {}
var step_audio_timer: float = 0.0
var hunger_warn_cooldown: float = 0.0
var water_warn_cooldown: float = 0.0
var stamina_warn_cooldown: float = 0.0

var _tab_active_sb: StyleBoxFlat
var _tab_inactive_sb: StyleBoxFlat


func _ready() -> void:
	add_to_group("player")
	_ensure_save_manager()
	_ensure_icon_loader()
	_configure_expand_mode()

	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.28
	floor_stop_on_slope = true
	wall_min_slide_angle = deg_to_rad(15.0)
	safe_margin = 0.04

	_adjust_player_scale()
	_setup_fps_camera()
	_setup_hand_tools()
	_setup_procedural_sfx()
	_build_responsive_mobile_hud()

	_auto_discover_world_resources()
	_reset_all_daily_stocks()
	load_player_data()
	_apply_upgrade_stats()
	_update_survival_hud()

	_equip_tool(ToolType.EMPTY)
	get_viewport().size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()
	call_deferred("_post_scene_ready_sync")


func _post_scene_ready_sync() -> void:
	_find_day_night()
	_auto_discover_world_resources()
	_enrich_existing_bag_prices()
	_relink_stowed_tools_in_world()


func _ensure_save_manager() -> void:
	if get_tree().root.get_node_or_null("SaveManager") == null:
		var scr := load("res://world/player/save_maneger.gd")
		if scr:
			var node: Node = scr.new()
			node.name = "SaveManager"
			get_tree().root.add_child(node)


func _ensure_icon_loader() -> void:
	if _icon_loader_node != null and is_instance_valid(_icon_loader_node):
		return
	_icon_loader_node = get_tree().root.get_node_or_null("IconLoad")
	if _icon_loader_node == null and ResourceLoader.exists(ICON_LOAD_SCRIPT_PATH):
		var scr := load(ICON_LOAD_SCRIPT_PATH)
		if scr:
			var node: Node = scr.new()
			node.name = "IconLoad"
			get_tree().root.add_child(node)
			_icon_loader_node = node


func _find_day_night() -> void:
	day_night_ref = get_tree().get_first_node_in_group("day_night_system")
	if day_night_ref and day_night_ref.has_signal("new_day_started"):
		if not day_night_ref.new_day_started.is_connected(_on_new_day_restock):
			day_night_ref.new_day_started.connect(_on_new_day_restock)


# ==========================================================
# AUTOMATIC CROP / SEED / FOOD / HARVEST DATA DISCOVERY
# ==========================================================
func _auto_discover_world_resources() -> void:
	for area in get_tree().get_nodes_in_group("farm_plot_areas"):
		if "available_crops" in area:
			for c in area.available_crops:
				if c != null and not registered_crops.has(c):
					registered_crops.append(c)

	for node in get_tree().root.find_children("*", "", true, false):
		if "available_crops" in node and node.available_crops is Array:
			for c in node.available_crops:
				if c is CropData and not registered_crops.has(c):
					registered_crops.append(c)
		if "available_seeds" in node and node.available_seeds is Array:
			for s in node.available_seeds:
				if s is SeedItemData and not registered_seeds.has(s):
					registered_seeds.append(s)
		if "menu_items" in node and node.menu_items is Array:
			for f in node.menu_items:
				if f is FoodItemData and not registered_foods.has(f):
					registered_foods.append(f)


func _enrich_existing_bag_prices() -> void:
	for item_id in bag_items.keys():
		var iid: String = str(item_id)
		var entry = bag_items[iid]
		if not (entry is Dictionary) or bool(entry.get("is_tool", false)):
			continue
		var prices: Dictionary = get_item_market_prices(iid)
		entry["buy_price"] = prices["buy_price"]
		entry["sell_price"] = prices["sell_price"]


func get_item_market_prices(item_id: String) -> Dictionary:
	var food_res := _get_food_by_id(item_id)
	if food_res != null:
		return {
			"buy_price": int(food_res.restaurant_buy_price),
			"sell_price": int(food_res.sell_price),
			"name": food_res.food_name,
			"color": food_res.badge_color
		}

	var crop_res := _get_crop_by_harvest_id(item_id)
	if crop_res == null:
		crop_res = _get_crop_by_seed_id(item_id)
	if crop_res == null and item_id.begins_with("crop_"):
		crop_res = _get_crop_by_seed_id(item_id.replace("crop_", "seed_"))

	if crop_res != null:
		return {
			"buy_price": int(crop_res.seed_buy_price),
			"sell_price": int(crop_res.crop_sell_price),
			"name": crop_res.harvest_display_name if item_id == crop_res.harvest_item_id else (crop_res.crop_name + " Seed"),
			"color": crop_res.harvest_badge_color
		}

	var seed_res := _get_seed_resource_by_id(item_id)
	if seed_res == null and item_id.begins_with("crop_"):
		seed_res = _get_seed_resource_by_id(item_id.replace("crop_", "seed_"))
	if seed_res != null:
		return {
			"buy_price": int(seed_res.buy_price),
			"sell_price": int(seed_res.buy_price) + 3,
			"name": seed_res.seed_name,
			"color": seed_res.badge_color
		}

	for m in registered_mandi_crops:
		if m != null and m.item_id == item_id:
			return {
				"buy_price": maxi(1, int(m.base_price) - 3),
				"sell_price": int(m.base_price),
				"name": m.crop_name,
				"color": Color(0.85, 0.65, 0.22)
			}

	var existing = bag_items.get(item_id, {})
	return {
		"buy_price": int(existing.get("buy_price", 25)) if existing is Dictionary else 25,
		"sell_price": int(existing.get("sell_price", 7)) if existing is Dictionary else 7,
		"name": str(existing.get("name", item_id)) if existing is Dictionary else item_id,
		"color": Color(0.35, 0.78, 0.35)
	}


## Har item ID ke liye uska .glb / .tscn PackedScene nikalna (Bag Logo ke liye)
func _get_item_preview_scene(item_id: String, entry: Dictionary) -> PackedScene:
	var is_tool_item: bool = bool(entry.get("is_tool", false))
	var is_seed_item: bool = bool(entry.get("is_seed", false))

	if is_tool_item:
		var is_k: bool = (str(entry.get("tool_category", "")) == "kodali" or item_id == "tool_kodali")
		var td: ToolData = kodali_data if is_k else bucket_data
		if td != null and td.hand_model_scene != null:
			return td.hand_model_scene
		return null

	if is_seed_item:
		var c_seed := _get_crop_by_seed_id(item_id)
		if c_seed != null:
			if c_seed.hand_seed_model != null:
				return c_seed.hand_seed_model
			if c_seed.stage_4_model != null:
				return c_seed.stage_4_model
		var s_res := _get_seed_resource_by_id(item_id)
		if s_res != null and s_res.hand_model_scene != null:
			return s_res.hand_model_scene
		return default_seed_pouch_glb

	var food_res := _get_food_by_id(item_id)
	if food_res != null:
		if food_res.hand_food_model != null:
			return food_res.hand_food_model
		if food_res.plate_display_model != null:
			return food_res.plate_display_model

	var crop_res := _get_crop_by_harvest_id(item_id)
	if crop_res != null:
		if crop_res.hand_harvest_model != null:
			return crop_res.hand_harvest_model
		if crop_res.stage_4_model != null:
			return crop_res.stage_4_model

	return default_harvest_food_glb


func _reset_all_daily_stocks() -> void:
	for c in registered_crops:
		if c != null:
			c.reset_daily_limits()
	for s in registered_seeds:
		if s != null:
			s.reset_daily_stock()
	for f in registered_foods:
		if f != null:
			f.reset_daily_stock()
	for m in registered_mandi_crops:
		if m != null:
			m.reset_daily_quota()


func _on_new_day_restock(_day_num: int) -> void:
	_auto_discover_world_resources()
	_reset_all_daily_stocks()
	save_player_data()
	show_notification("Naya Din! Dukaan aur Mandi ka stock restock ho gaya hai.")


# ==========================================================
# 1. SOFT & NATURAL PROCEDURAL SOUND EFFECTS
# ==========================================================
func _setup_procedural_sfx() -> void:
	var sample_rate: int = 22050
	sfx_players["walk"] = _make_sfx_player(_synth_soft_footstep(sample_rate, 0.085, 78.0, 0.24), -13.0)
	sfx_players["run"] = _make_sfx_player(_synth_soft_footstep(sample_rate, 0.095, 92.0, 0.30), -11.0)
	sfx_players["jump"] = _make_sfx_player(_synth_soft_jump(sample_rate, 0.14), -14.0)
	sfx_players["land"] = _make_sfx_player(_synth_soft_footstep(sample_rate, 0.12, 62.0, 0.34), -10.5)
	sfx_players["hunger"] = _make_sfx_player(_synth_hunger_growl(sample_rate, 0.40), -9.0)
	sfx_players["water"] = _make_sfx_player(_synth_water_gulp(sample_rate, 0.30), -8.0)
	sfx_players["eat"] = _make_sfx_player(_synth_eat_crunch(sample_rate, 0.32), -7.5)
	sfx_players["stamina"] = _make_sfx_player(_synth_stamina_pant(sample_rate, 0.30), -12.0)
	sfx_players["bank"] = _make_sfx_player(_synth_bank_chime(sample_rate, 0.38), -6.0)
	sfx_players["notify"] = _make_sfx_player(_synth_notify_pop(sample_rate, 0.16), -9.0)
	sfx_players["tool"] = _make_sfx_player(_synth_tool_swing(sample_rate, 0.14), -10.0)


func _make_sfx_player(wav: AudioStreamWAV, vol_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = wav
	p.volume_db = vol_db
	add_child(p)
	return p


func _play_sfx(key: String, pitch_jitter: float = 0.05) -> void:
	if not sfx_players.has(key):
		return
	var p: AudioStreamPlayer = sfx_players[key]
	p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter) if pitch_jitter > 0.0 else 1.0
	p.play()


func _pack_pcm16(samples: PackedFloat32Array, sample_rate: int) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in range(samples.size()):
		var s: float = clampf(samples[i], -1.0, 1.0)
		data.encode_s16(i * 2, int(round(s * 32767.0)))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = data
	return wav


func _synth_soft_footstep(sr: int, dur: float, base_freq: float, gain: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in range(n):
		var t: float = float(i) / sr
		var env: float = minf(t / 0.012, 1.0) * exp(-t * 42.0)
		var thud: float = sin(TAU * (base_freq * exp(-t * 18.0)) * t) * 0.72
		lp1 = lerpf(lp1, randf_range(-0.35, 0.35), 0.06)
		lp2 = lerpf(lp2, lp1, 0.08)
		buf[i] = (thud + lp2) * env * gain
	return _pack_pcm16(buf, sr)


func _synth_soft_jump(sr: int, dur: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / sr
		var env: float = sin(minf(t / dur, 1.0) * PI)
		var freq: float = lerpf(95.0, 185.0, t / dur)
		var body: float = sin(TAU * freq * t) * 0.38
		lp = lerpf(lp, randf_range(-0.20, 0.20), 0.07)
		buf[i] = (body + lp) * env * 0.32
	return _pack_pcm16(buf, sr)


func _synth_hunger_growl(sr: int, dur: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / sr
		var env: float = sin((t / dur) * PI)
		var mod: float = sin(TAU * 10.0 * t) * 14.0
		buf[i] = (sin(TAU * (64.0 + mod) * t) + 0.4 * sin(TAU * (98.0 - mod) * t)) * env * 0.35
	return _pack_pcm16(buf, sr)


func _synth_water_gulp(sr: int, dur: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / sr
		var pulse: float = absf(sin(TAU * 5.5 * t))
		buf[i] = sin(TAU * lerpf(240.0, 520.0, pulse) * t) * exp(-t * 5.0) * pulse * 0.42
	return _pack_pcm16(buf, sr)


func _synth_eat_crunch(sr: int, dur: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / sr
		var bite_env: float = pow(absf(sin(TAU * 4.5 * t)), 1.5) * exp(-t * 3.5)
		lp = lerpf(lp, randf_range(-0.7, 0.7), 0.28)
		buf[i] = (lp * 0.8 + sin(TAU * 190.0 * t) * 0.22) * bite_env * 0.48
	return _pack_pcm16(buf, sr)


func _synth_stamina_pant(sr: int, dur: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp1: float = 0.0
	var lp2: float = 0.0
	for i in range(n):
		var t: float = float(i) / sr
		var breath_env: float = pow(sin((t / dur) * PI), 1.8)
		lp1 = lerpf(lp1, randf_range(-0.5, 0.5), 0.08)
		lp2 = lerpf(lp2, lp1, 0.10)
		buf[i] = lp2 * breath_env * 0.40
	return _pack_pcm16(buf, sr)


func _synth_bank_chime(sr: int, dur: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / sr
		var f: float = 880.0 if t < 0.13 else 1174.66
		var local_t: float = t if t < 0.13 else (t - 0.13)
		buf[i] = (sin(TAU * f * t) * 0.55 + sin(TAU * f * 2.0 * t) * 0.15) * exp(-local_t * 12.0) * 0.45
	return _pack_pcm16(buf, sr)


func _synth_notify_pop(sr: int, dur: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in range(n):
		var t: float = float(i) / sr
		buf[i] = sin(TAU * lerpf(440.0, 640.0, minf(t / 0.08, 1.0)) * t) * exp(-t * 20.0) * 0.32
	return _pack_pcm16(buf, sr)


func _synth_tool_swing(sr: int, dur: float) -> AudioStreamWAV:
	var n: int = int(sr * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / sr
		lp = lerpf(lp, randf_range(-0.4, 0.4), 0.12)
		buf[i] = (lp + sin(TAU * 135.0 * t) * 0.25) * sin((t / dur) * PI) * 0.35
	return _pack_pcm16(buf, sr)


# ==========================================================
# 2. TOOL & PLAYER UPGRADE SYSTEM
# ==========================================================
func get_upgrade_cost(current_lvl: int) -> int:
	if current_lvl >= MAX_UPGRADE_LEVEL:
		return -1
	return UPGRADE_PRICES[current_lvl]


func get_kodali_aoe_radius() -> int:
	if kodali_data != null:
		return kodali_data.get_aoe_for_level(kodali_level)
	return kodali_level - 1


func get_bucket_aoe_radius() -> int:
	if bucket_data != null:
		return bucket_data.get_aoe_for_level(bucket_level)
	return maxi(0, bucket_level - 2)


func _apply_upgrade_stats() -> void:
	if bucket_data != null:
		max_bucket_water = bucket_data.get_capacity_for_level(bucket_level)
	else:
		var bucket_caps: Array[int] = [5, 5, 10, 15, 25]
		max_bucket_water = bucket_caps[clampi(bucket_level, 1, 4)]

	var stm_caps: Array[float] = [100.0, 100.0, 130.0, 165.0, 200.0]
	max_stat_value = stm_caps[clampi(stamina_level, 1, 4)]
	if stamina_bar:
		stamina_bar.max_value = max_stat_value

	var walk_speeds: Array[float] = [5.0, 5.0, 5.8, 6.6, 7.5]
	var run_speeds: Array[float]  = [8.5, 8.5, 9.8, 11.2, 12.8]
	walk_speed = walk_speeds[clampi(speed_level, 1, 4)]
	run_speed = run_speeds[clampi(speed_level, 1, 4)]

	var bag_caps: Array[int] = [12, 12, 18, 24, 32]
	max_bag_slots = bag_caps[clampi(bag_level, 1, 4)]

	_update_held_tool_hud()
	_update_survival_hud()


func upgrade_item(upgrade_type: String) -> bool:
	var cur_lvl: int = 1
	match upgrade_type:
		"kodali":  cur_lvl = kodali_level
		"bucket":  cur_lvl = bucket_level
		"stamina": cur_lvl = stamina_level
		"speed":   cur_lvl = speed_level
		"bag":     cur_lvl = bag_level
		_: return false

	if cur_lvl >= MAX_UPGRADE_LEVEL:
		show_notification("Pehle se MAX Level (Lv.4) hai!")
		return false

	var cost: int = get_upgrade_cost(cur_lvl)
	if money < cost:
		show_notification("Upgrade ke liye ₹%d chahiye!" % cost)
		return false

	money -= cost
	match upgrade_type:
		"kodali":
			kodali_level += 1
			show_notification("KODALI Lv.%d! Ek saath zyada plots till honge." % kodali_level)
		"bucket":
			bucket_level += 1
			_apply_upgrade_stats()
			bucket_water_charges = max_bucket_water
			show_notification("BUCKET Lv.%d! Water Capacity: %d" % [bucket_level, max_bucket_water])
		"stamina":
			stamina_level += 1
			_apply_upgrade_stats()
			stamina = max_stat_value
			show_notification("STAMINA Lv.%d! Max Stamina: %d" % [stamina_level, int(max_stat_value)])
		"speed":
			speed_level += 1
			show_notification("BOOTS Lv.%d! Walk & Run speed badh gayi." % speed_level)
		"bag":
			bag_level += 1
			show_notification("STORAGE Lv.%d! Ab %d items rakh sakte hain." % [bag_level, max_bag_slots])

	_apply_upgrade_stats()
	_update_money_label()
	money_changed.emit(money)
	_play_sfx("bank", 0.02)
	save_player_data()
	return true


# ==========================================================
# 3. PHYSICAL TOOL PICKUP, BAG STOW (HAND EMPTY) & DROP (SAVE-SAFE)
# ==========================================================
func _get_tool_bag_key(tdata: ToolData) -> String:
	if tdata == null:
		return "tool_unknown"
	if tdata.category == ToolData.ToolCategory.KODALI or tdata.tool_id == "kodali":
		return "tool_kodali"
	return "tool_bucket"


func _find_world_physical_tool(t_key: String, saved_node_name: String = "", saved_node_path: String = "") -> RigidBody3D:
	if stowed_physical_tools.has(t_key):
		var cached = stowed_physical_tools[t_key]
		if cached != null and is_instance_valid(cached):
			return cached

	if saved_node_path != "":
		var by_path := get_node_or_null(saved_node_path) as RigidBody3D
		if by_path != null:
			stowed_physical_tools[t_key] = by_path
			return by_path

	if saved_node_name != "":
		var by_name := get_tree().root.find_child(saved_node_name, true, false) as RigidBody3D
		if by_name != null:
			stowed_physical_tools[t_key] = by_name
			return by_name

	var want_kodali: bool = (t_key == "tool_kodali")
	for node in get_tree().root.find_children("*", "RigidBody3D", true, false):
		if "tool_data" in node and node.tool_data != null:
			var td: ToolData = node.tool_data
			var is_k: bool = (td.category == ToolData.ToolCategory.KODALI or td.tool_id == "kodali")
			if is_k == want_kodali:
				stowed_physical_tools[t_key] = node
				return node
	return null


func _relink_stowed_tools_in_world() -> void:
	for t_key in ["tool_kodali", "tool_bucket"]:
		if not bag_items.has(t_key):
			continue
		var entry: Dictionary = bag_items[t_key]
		var res_path: String = str(entry.get("tool_data_path", ""))
		if res_path != "" and ResourceLoader.exists(res_path):
			var loaded_td := load(res_path) as ToolData
			if loaded_td != null:
				if t_key == "tool_kodali":
					kodali_data = loaded_td
				else:
					bucket_data = loaded_td

		var phys := _find_world_physical_tool(
			t_key,
			str(entry.get("phys_node_name", "")),
			str(entry.get("phys_node_path", ""))
		)
		if phys != null:
			phys.visible = false
			phys.freeze = true
			phys.global_position = Vector3(0.0, -50.0, 0.0)
			if phys.tool_data != null:
				if t_key == "tool_kodali":
					kodali_data = phys.tool_data
				else:
					bucket_data = phys.tool_data


func pickup_physical_tool(phys_tool: RigidBody3D) -> bool:
	if phys_tool == null or phys_tool.tool_data == null:
		return false

	if current_tool == ToolType.KODALI or current_tool == ToolType.BUCKET:
		stow_held_tool_to_bag(true)

	var t_key: String = _get_tool_bag_key(phys_tool.tool_data)
	stowed_physical_tools[t_key] = phys_tool

	var is_kodali: bool = (t_key == "tool_kodali")
	if is_kodali:
		kodali_data = phys_tool.tool_data
	else:
		bucket_data = phys_tool.tool_data

	bag_items[t_key] = {
		"name": phys_tool.tool_data.tool_name,
		"count": 1,
		"color": Color(0.32, 0.65, 0.92) if not is_kodali else Color(0.85, 0.62, 0.25),
		"is_seed": false,
		"is_tool": true,
		"tool_category": "kodali" if is_kodali else "bucket",
		"tool_data_path": phys_tool.tool_data.resource_path,
		"phys_node_name": phys_tool.name,
		"phys_node_path": str(phys_tool.get_path())
	}

	_equip_tool_from_bag(t_key)
	save_player_data()
	_play_sfx("notify", 0.05)
	show_notification("%s utha liya! Niche slot se Bag mein rakhein (Hand Empty) ya DROP karein." % phys_tool.tool_data.tool_name)
	return true


func _equip_tool_from_bag(t_key: String) -> bool:
	if not bag_items.has(t_key):
		return false

	var entry: Dictionary = bag_items[t_key]
	var is_kodali: bool = (str(entry.get("tool_category", "")) == "kodali" or t_key == "tool_kodali")

	var res_path: String = str(entry.get("tool_data_path", ""))
	if res_path != "" and ResourceLoader.exists(res_path):
		var loaded_td := load(res_path) as ToolData
		if loaded_td != null:
			if is_kodali: kodali_data = loaded_td
			else: bucket_data = loaded_td

	var phys_tool: RigidBody3D = _find_world_physical_tool(
		t_key,
		str(entry.get("phys_node_name", "")),
		str(entry.get("phys_node_path", ""))
	)

	if phys_tool != null and is_instance_valid(phys_tool):
		held_physical_tool = phys_tool
		held_tool_data = phys_tool.tool_data if phys_tool.tool_data != null else (kodali_data if is_kodali else bucket_data)
		phys_tool.visible = false
		phys_tool.freeze = true
		phys_tool.global_position = Vector3(0.0, -50.0, 0.0)
	else:
		held_physical_tool = null
		held_tool_data = kodali_data if is_kodali else bucket_data

	if _picked_visual_clone != null and is_instance_valid(_picked_visual_clone):
		_picked_visual_clone.queue_free()
		_picked_visual_clone = null

	var found_visual: bool = false
	if held_tool_data != null and held_tool_data.hand_model_scene != null:
		var inst := held_tool_data.hand_model_scene.instantiate() as Node3D
		if inst != null:
			inst.name = "PickedToolExactVisual"
			inst.scale = held_tool_data.model_scale
			inst.position = held_tool_data.model_offset
			inst.rotation_degrees = held_tool_data.model_rotation_deg
			hand_holder.add_child(inst)
			_picked_visual_clone = inst
			found_visual = true

	if not found_visual and held_physical_tool != null and held_tool_data != null:
		var cloned_root := Node3D.new()
		cloned_root.name = "PickedToolExactVisual"
		for child in held_physical_tool.get_children():
			if child is MeshInstance3D or (child is Node3D and not (child is CollisionShape3D) and not (child is Area3D) and not (child is Label3D)):
				var dup := child.duplicate() as Node3D
				if dup != null:
					dup.position = Vector3.ZERO
					cloned_root.add_child(dup)
					found_visual = true
		if found_visual:
			cloned_root.scale = held_tool_data.model_scale
			cloned_root.position = held_tool_data.model_offset
			cloned_root.rotation_degrees = held_tool_data.model_rotation_deg
			hand_holder.add_child(cloned_root)
			_picked_visual_clone = cloned_root

	if found_visual:
		if kodali_visual: kodali_visual.visible = false
		if bucket_visual: bucket_visual.visible = false

	var target_type: ToolType = ToolType.KODALI if is_kodali else ToolType.BUCKET
	if not found_visual:
		_equip_tool(target_type)
	else:
		current_tool = target_type
		if seed_hand_holder: seed_hand_holder.visible = false
		if food_hand_holder: food_hand_holder.visible = false
		if drop_tool_btn: drop_tool_btn.visible = true
		if eat_btn: eat_btn.visible = false
		_update_held_tool_hud()
		active_tool_changed.emit(get_active_tool_id())

	if bag_overlay and bag_overlay.visible:
		_refresh_bag_ui()
	return true


func stow_held_tool_to_bag(silent: bool = false) -> void:
	if _picked_visual_clone != null and is_instance_valid(_picked_visual_clone):
		_picked_visual_clone.queue_free()
		_picked_visual_clone = null

	if current_tool == ToolType.EMPTY:
		return

	var prev_name: String = "Item"
	if current_tool == ToolType.KODALI or current_tool == ToolType.BUCKET:
		var t_key: String = "tool_kodali" if current_tool == ToolType.KODALI else "tool_bucket"
		var td: ToolData = held_tool_data if held_tool_data != null else (kodali_data if current_tool == ToolType.KODALI else bucket_data)
		prev_name = td.tool_name if td != null else ("Kodali" if current_tool == ToolType.KODALI else "Bucket")

		var phys: RigidBody3D = held_physical_tool
		if phys == null:
			phys = _find_world_physical_tool(t_key)
		if phys != null:
			stowed_physical_tools[t_key] = phys

		var existing: Dictionary = bag_items.get(t_key, {})
		bag_items[t_key] = {
			"name": prev_name,
			"count": 1,
			"color": Color(0.85, 0.62, 0.25) if current_tool == ToolType.KODALI else Color(0.32, 0.65, 0.92),
			"is_seed": false,
			"is_tool": true,
			"tool_category": "kodali" if current_tool == ToolType.KODALI else "bucket",
			"tool_data_path": td.resource_path if td != null else str(existing.get("tool_data_path", "")),
			"phys_node_name": phys.name if phys != null else str(existing.get("phys_node_name", "")),
			"phys_node_path": str(phys.get_path()) if phys != null else str(existing.get("phys_node_path", ""))
		}
	elif current_tool == ToolType.SEED and equipped_seed_id != "":
		prev_name = str(bag_items.get(equipped_seed_id, {}).get("name", "Seed"))
		equipped_seed_id = ""
		_update_seed_hand_visual()
	elif current_tool == ToolType.FOOD and equipped_food_id != "":
		prev_name = str(bag_items.get(equipped_food_id, {}).get("name", "Fasal"))
		equipped_food_id = ""
		_update_food_hand_visual()

	held_physical_tool = null
	held_tool_data = null
	_equip_tool(ToolType.EMPTY)
	if bag_overlay and bag_overlay.visible:
		_refresh_bag_ui()
	save_player_data()

	if not silent:
		_play_sfx("notify", 0.05)
		show_notification("%s Bag mein rakh diya! Ab Hand Empty hai." % prev_name, 1.8)


func _on_hand_under_tool_slot_pressed() -> void:
	if current_tool != ToolType.EMPTY:
		stow_held_tool_to_bag(false)
		return

	for t_key in ["tool_kodali", "tool_bucket"]:
		if bag_items.has(t_key):
			_equip_tool_from_bag(t_key)
			_play_sfx("notify", 0.05)
			show_notification("%s Bag se nikal kar haath mein le liya!" % bag_items[t_key]["name"], 1.8)
			return

	_toggle_bag_panel()
	show_notification("Bag mein koi tool nahi hai! Zameen se Kodali/Bucket uthayein.", 2.0)


func drop_physical_tool(specific_tool_key: String = "") -> void:
	if _picked_visual_clone != null and is_instance_valid(_picked_visual_clone):
		_picked_visual_clone.queue_free()
		_picked_visual_clone = null

	var t_key: String = specific_tool_key
	if t_key == "":
		if current_tool == ToolType.KODALI:
			t_key = "tool_kodali"
		elif current_tool == ToolType.BUCKET:
			t_key = "tool_bucket"

	var saved_name: String = ""
	var saved_path: String = ""
	var tool_name: String = "Tool"
	if t_key != "" and bag_items.has(t_key):
		var entry: Dictionary = bag_items[t_key]
		tool_name = str(entry.get("name", "Tool"))
		saved_name = str(entry.get("phys_node_name", ""))
		saved_path = str(entry.get("phys_node_path", ""))
	elif held_tool_data != null:
		tool_name = held_tool_data.tool_name

	var phys_to_drop: RigidBody3D = held_physical_tool
	if phys_to_drop == null or not is_instance_valid(phys_to_drop):
		phys_to_drop = _find_world_physical_tool(t_key, saved_name, saved_path)

	if t_key != "":
		bag_items.erase(t_key)
		stowed_physical_tools.erase(t_key)

	if phys_to_drop != null and is_instance_valid(phys_to_drop):
		var cam_origin: Vector3 = fps_camera.global_position if fps_camera else (global_position + Vector3(0.0, 1.4, 0.0))
		var forward: Vector3 = -fps_camera.global_transform.basis.z if fps_camera else -global_transform.basis.z
		var drop_pos: Vector3 = cam_origin + forward.normalized() * 1.15
		drop_pos.y = maxf(global_position.y + 0.45, drop_pos.y)

		var drop_tf := Transform3D(Basis(Vector3.UP, rotation.y), drop_pos)
		if phys_to_drop.has_method("place_at_world_transform"):
			phys_to_drop.place_at_world_transform(drop_tf, forward.normalized() * 1.2)
		else:
			phys_to_drop.global_transform = drop_tf
			phys_to_drop.visible = true
			phys_to_drop.freeze = false

	held_physical_tool = null
	held_tool_data = null
	_equip_tool(ToolType.EMPTY)
	if bag_overlay and bag_overlay.visible:
		_refresh_bag_ui()
	save_player_data()

	_play_sfx("notify", 0.05)
	show_notification("%s zameen par rakh (DROP) diya!" % tool_name, 1.6)


func restore_held_tool_on_load(saved_tool_id: String) -> void:
	_relink_stowed_tools_in_world()
	if saved_tool_id == "kodali" and bag_items.has("tool_kodali"):
		_equip_tool_from_bag("tool_kodali")
	elif saved_tool_id == "bucket" and bag_items.has("tool_bucket"):
		_equip_tool_from_bag("tool_bucket")
	elif saved_tool_id == "seed" and equipped_seed_id != "" and has_item(equipped_seed_id, 1):
		_update_seed_hand_visual()
		_equip_tool(ToolType.SEED)
	elif saved_tool_id == "food" and equipped_food_id != "" and has_item(equipped_food_id, 1):
		_update_food_hand_visual()
		_equip_tool(ToolType.FOOD)
	else:
		_equip_tool(ToolType.EMPTY)


# ==========================================================
# 4. SAVE & LOAD SYSTEM
# ==========================================================
func _get_active_slot() -> String:
	var sm := get_tree().root.get_node_or_null("SaveManager")
	if sm:
		return sm.active_slot
	if get_tree().root.has_meta("active_save_slot"):
		return str(get_tree().root.get_meta("active_save_slot"))
	return "A"


func save_player_data() -> void:
	var sm := get_tree().root.get_node_or_null("SaveManager")
	if sm:
		sm.save_full_game(_get_active_slot(), true)


func load_player_data() -> void:
	var sm := get_tree().root.get_node_or_null("SaveManager")
	var slot: String = _get_active_slot()
	if sm and sm.has_save(slot):
		var data: PlayerSaveData = sm.get_slot_summary(slot)
		if data != null:
			global_position = data.player_position
			rotation.y = data.player_rotation_y
			money = data.money
			hp = data.hp
			stamina = data.stamina
			hunger = data.hunger
			water = data.water
			bag_items = data.bag_items.duplicate(true)
			equipped_seed_id = data.equipped_seed_id
			bucket_water_charges = data.bucket_water_charges

			if "kodali_level" in data: kodali_level = maxi(1, int(data.get("kodali_level")))
			if "bucket_level" in data: bucket_level = maxi(1, int(data.get("bucket_level")))
			if "stamina_level" in data: stamina_level = maxi(1, int(data.get("stamina_level")))
			if "speed_level" in data: speed_level = maxi(1, int(data.get("speed_level")))
			if "bag_level" in data: bag_level = maxi(1, int(data.get("bag_level")))

			for c in registered_crops:
				if c != null:
					if data.saved_buy_stocks.has(c.seed_item_id):
						c.current_buy_stock = int(data.saved_buy_stocks[c.seed_item_id])
					if data.saved_sell_quotas.has(c.harvest_item_id):
						c.remaining_sell_quota = int(data.saved_sell_quotas[c.harvest_item_id])

			for s in registered_seeds:
				if s != null and data.saved_buy_stocks.has(s.seed_id):
					s.current_buy_stock = int(data.saved_buy_stocks[s.seed_id])
			for f in registered_foods:
				if f != null and data.saved_buy_stocks.has(f.food_id):
					f.current_restaurant_stock = int(data.saved_buy_stocks[f.food_id])
			for m in registered_mandi_crops:
				if m != null and data.saved_sell_quotas.has(m.item_id):
					m.remaining_sell_quota = int(data.saved_sell_quotas[m.item_id])

			_enrich_existing_bag_prices()
			_relink_stowed_tools_in_world()
			_apply_upgrade_stats()
			_update_seed_hand_visual()
			_update_held_tool_hud()
			_update_money_label()
			_update_survival_hud()
			return

	money = starting_money
	hp = max_stat_value
	stamina = max_stat_value
	hunger = max_stat_value
	water = max_stat_value
	bag_items.clear()
	equipped_seed_id = ""
	equipped_food_id = ""
	bucket_water_charges = 0
	_update_money_label()
	_update_held_tool_hud()
	_update_survival_hud()
	add_item("potato", "Fresh potato", 5, Color(1.0, 1.0, 0.0, 1.0), false)


# ==========================================================
# 5. SURVIVAL, BHOOKH (HUNGER) & EATING HARVESTED / COOKED FOOD
# ==========================================================
func _process_survival_stats(delta: float, is_moving: bool, sprinting: bool) -> void:
	var activity_mult: float = 1.85 if sprinting else (1.25 if is_moving else 0.75)
	hunger = maxf(0.0, hunger - hunger_drain_per_sec * activity_mult * delta)
	water = maxf(0.0, water - water_drain_per_sec * activity_mult * delta)

	var max_regen_cap: float = max_stat_value
	if hunger < 25.0 or water < 25.0:
		max_regen_cap = max_stat_value * 0.55

	if sprinting:
		stamina = maxf(0.0, stamina - stamina_drain_per_sec * delta)
		if stamina <= 1.0:
			is_running = false
			if stamina_warn_cooldown <= 0.0:
				_play_sfx("stamina", 0.04)
				show_notification("Stamina khatam! Thoda aaram karein ya fasal khayein.", 2.2)
				stamina_warn_cooldown = 6.0
	else:
		var regen_rate: float = stamina_regen_per_sec * (0.45 if is_moving else 1.0)
		if stamina < max_regen_cap:
			stamina = minf(max_regen_cap, stamina + regen_rate * delta)

	if hunger <= 0.0 or water <= 0.0:
		hp = maxf(10.0, hp - 1.4 * delta)
	elif hunger > 60.0 and water > 60.0 and hp < 100.0:
		hp = minf(100.0, hp + 0.8 * delta)

	if hunger_warn_cooldown > 0.0: hunger_warn_cooldown -= delta
	if water_warn_cooldown > 0.0: water_warn_cooldown -= delta
	if stamina_warn_cooldown > 0.0: stamina_warn_cooldown -= delta

	if hunger <= 25.0 and hunger_warn_cooldown <= 0.0:
		_play_sfx("hunger", 0.05)
		show_notification("Bhookh lagi hai! Bag se harvest ya khana pakad kar EAT karein.", 2.8)
		hunger_warn_cooldown = 16.0

	if water <= 20.0 and water_warn_cooldown <= 0.0:
		_play_sfx("water", 0.05)
		show_notification("Pyaas lagi hai! Nadi ke paas jakar paani piyein.", 2.5)
		water_warn_cooldown = 18.0

	_update_survival_hud()


func consume_work_energy(stamina_cost: float, hunger_cost: float = 1.2, water_cost: float = 1.8) -> bool:
	if stamina < stamina_cost:
		_play_sfx("stamina", 0.04)
		show_notification("Kaam karne ke liye Stamina kam hai! (%d/%d)" % [int(stamina), int(stamina_cost)])
		return false
	stamina = maxf(0.0, stamina - stamina_cost)
	hunger = maxf(0.0, hunger - hunger_cost)
	water = maxf(0.0, water - water_cost)
	_update_survival_hud()
	return true


func drink_river_water() -> void:
	water = minf(100.0, water + 45.0)
	stamina = minf(max_stat_value, stamina + 15.0)
	_play_sfx("water", 0.04)
	_update_survival_hud()
	save_player_data()
	show_notification("Nadi ka taaza paani piya! Water +45")


func hold_harvest_item_in_hand(harvest_id: String) -> bool:
	if not has_item(harvest_id, 1):
		show_notification("Yeh item aapke Bag mein nahi hai!")
		return false
	if current_tool == ToolType.KODALI or current_tool == ToolType.BUCKET:
		stow_held_tool_to_bag(true)
	equipped_food_id = harvest_id
	_update_food_hand_visual()
	_equip_tool(ToolType.FOOD)
	if bag_overlay and bag_overlay.visible:
		bag_overlay.visible = false
	show_notification("%s haath mein le liya! EAT dabayein khane ke liye." % bag_items[harvest_id]["name"], 2.4)
	return true


func eat_held_food() -> bool:
	if current_tool != ToolType.FOOD or equipped_food_id == "":
		show_notification("Haath mein koi khane ki cheez nahi hai! BAG se pakdein.")
		return false
	return eat_harvested_crop(equipped_food_id)


func eat_harvested_crop(harvest_id: String) -> bool:
	if not has_item(harvest_id, 1):
		return false

	var food_res := _get_food_by_id(harvest_id)
	var crop_res := _get_crop_by_harvest_id(harvest_id)

	var h_gain: float = food_res.hunger_restore if food_res != null else (crop_res.hunger_restore if crop_res != null else 30.0)
	var w_gain: float = food_res.water_restore if food_res != null else 0.0
	var hp_gain: float = food_res.hp_restore if food_res != null else (crop_res.hp_restore if crop_res != null else 10.0)
	var stm_gain: float = food_res.stamina_restore if food_res != null else (crop_res.stamina_restore if crop_res != null else 18.0)

	if hunger >= 80.0 and (w_gain <= 5.0 or water >= 85.0):
		show_notification("Abhi bhookh/pyaas nahi lagi hai! (Hunger: %d%%)" % int(round(hunger)), 1.8)
		return false

	var item_name: String = str(bag_items[harvest_id]["name"])
	if consume_item(harvest_id, 1):
		hunger = minf(100.0, hunger + h_gain)
		water = minf(100.0, water + w_gain)
		hp = minf(100.0, hp + hp_gain)
		stamina = minf(max_stat_value, stamina + stm_gain)
		eat_anim_timer = 0.45
		_play_sfx("eat", 0.06)
		_update_survival_hud()
		save_player_data()
		if w_gain > 0.0:
			show_notification("%s liya! Bhookh +%d, Water +%d, HP +%d, Stamina +%d" % [
				item_name, int(h_gain), int(w_gain), int(hp_gain), int(stm_gain)
			])
		else:
			show_notification("%s khaya! Bhookh +%d, HP +%d, Stamina +%d" % [
				item_name, int(h_gain), int(hp_gain), int(stm_gain)
			])
		return true
	return false


func get_held_bag_item_id() -> String:
	if current_tool == ToolType.FOOD and equipped_food_id != "" and has_item(equipped_food_id, 1):
		return equipped_food_id
	if current_tool == ToolType.SEED and equipped_seed_id != "" and has_item(equipped_seed_id, 1):
		return equipped_seed_id
	return ""


func _update_survival_hud() -> void:
	if hp_bar:
		hp_bar.value = hp
		hp_val_lbl.text = "%d" % int(round(hp))
	if stamina_bar:
		stamina_bar.max_value = max_stat_value
		stamina_bar.value = stamina
		stamina_val_lbl.text = "%d" % int(round(stamina))
	if hunger_bar:
		hunger_bar.value = hunger
		hunger_val_lbl.text = "%d" % int(round(hunger))
	if water_bar:
		water_bar.value = water
		water_val_lbl.text = "%d" % int(round(water))


# ==========================================================
# 6. UNIFIED CROP BUY, SEED CYCLE & SELL SHOP FUNCTIONS
# ==========================================================
func _get_crop_by_seed_id(sid: String) -> CropData:
	for c in registered_crops:
		if c != null and c.seed_item_id == sid:
			return c
	for area in get_tree().get_nodes_in_group("farm_plot_areas"):
		if "available_crops" in area:
			for c in area.available_crops:
				if c != null and c.seed_item_id == sid:
					return c
	return null


func _get_crop_by_harvest_id(hid: String) -> CropData:
	for c in registered_crops:
		if c != null and c.harvest_item_id == hid:
			return c
	for area in get_tree().get_nodes_in_group("farm_plot_areas"):
		if "available_crops" in area:
			for c in area.available_crops:
				if c != null and c.harvest_item_id == hid:
					return c
	return null


func _get_food_by_id(fid: String) -> FoodItemData:
	for f in registered_foods:
		if f != null and f.food_id == fid:
			return f
	for node in get_tree().root.find_children("*", "Area3D", true, false):
		if "menu_items" in node and node.menu_items is Array:
			for f in node.menu_items:
				if f is FoodItemData and f.food_id == fid:
					if not registered_foods.has(f):
						registered_foods.append(f)
					return f
	return null


func cycle_owned_seeds() -> void:
	if current_tool == ToolType.KODALI or current_tool == ToolType.BUCKET:
		stow_held_tool_to_bag(true)

	var owned_seed_ids: Array[String] = []
	for item_id in bag_items.keys():
		var entry = bag_items[item_id]
		if entry is Dictionary and bool(entry.get("is_seed", false)) and int(entry.get("count", 0)) > 0:
			owned_seed_ids.append(str(item_id))

	if owned_seed_ids.is_empty():
		show_notification("Koi Seed nahi hai! Phone ke Shop app se Seed kharidein.")
		return

	if current_tool != ToolType.SEED or equipped_seed_id == "":
		equipped_seed_id = owned_seed_ids[0]
	else:
		var idx: int = owned_seed_ids.find(equipped_seed_id)
		if idx == -1 or idx + 1 >= owned_seed_ids.size():
			equipped_seed_id = ""
			_update_seed_hand_visual()
			_equip_tool(ToolType.EMPTY)
			show_notification("Seed Bag mein rakh diya (Hand Empty)", 1.4)
			return
		equipped_seed_id = owned_seed_ids[idx + 1]

	_update_seed_hand_visual()
	_equip_tool(ToolType.SEED)
	show_notification("Seed Haath Mein: %s (x%d)" % [bag_items[equipped_seed_id]["name"], int(bag_items[equipped_seed_id]["count"])], 1.8)


func equip_seed_from_phone(seed_id: String) -> bool:
	if not has_item(seed_id, 1):
		show_notification("Yeh seed aapke paas nahi hai!")
		return false
	if current_tool == ToolType.KODALI or current_tool == ToolType.BUCKET:
		stow_held_tool_to_bag(true)
	equipped_seed_id = seed_id
	_update_seed_hand_visual()
	_equip_tool(ToolType.SEED)
	save_player_data()
	show_notification("%s haath mein le liya!" % bag_items[seed_id]["name"])
	return true


func buy_crop_seed(crop_res: CropData, quantity: int = 1) -> bool:
	if crop_res == null or quantity <= 0:
		return false
	if not registered_crops.has(crop_res):
		registered_crops.append(crop_res)
	if crop_res.current_buy_stock < quantity:
		show_notification("%s Seed Out of Stock! Kal subah 6 AM restock hoga." % crop_res.crop_name)
		return false
	var total_cost: int = crop_res.seed_buy_price * quantity
	if money < total_cost:
		show_notification("Paise kam hain! ₹%d chahiye." % total_cost)
		return false

	crop_res.current_buy_stock -= quantity
	money -= total_cost
	add_item(crop_res.seed_item_id, crop_res.crop_name + " Seed", quantity, crop_res.harvest_badge_color, true)

	if current_tool == ToolType.EMPTY:
		equipped_seed_id = crop_res.seed_item_id
		_update_seed_hand_visual()
		_equip_tool(ToolType.SEED)

	_update_money_label()
	money_changed.emit(money)
	_play_sfx("bank", 0.02)
	save_player_data()
	show_notification("Bank Debit -₹%d | Kharida: +%d %s Seed" % [total_cost, quantity, crop_res.crop_name])
	return true


func sell_harvested_crop(crop_res: CropData, quantity: int = 1) -> bool:
	if crop_res == null or quantity <= 0:
		return false
	if crop_res.remaining_sell_quota <= 0:
		show_notification("Mandi ka aaj ka %s limit full hai! Kal bechein." % crop_res.crop_name)
		return false

	var actual_sell_qty: int = mini(quantity, crop_res.remaining_sell_quota)
	if not consume_item(crop_res.harvest_item_id, actual_sell_qty):
		show_notification("Bechne ke liye %s nahi hai!" % crop_res.harvest_display_name)
		return false

	crop_res.remaining_sell_quota -= actual_sell_qty
	var earned: int = crop_res.crop_sell_price * actual_sell_qty
	money += earned
	_update_money_label()
	money_changed.emit(money)
	_play_sfx("bank", 0.02)
	save_player_data()
	show_notification("Bank Credit +₹%d | Becha: %d %s" % [earned, actual_sell_qty, crop_res.harvest_display_name])
	return true


func buy_seed_from_shop(seed_res: SeedItemData, quantity: int = 1) -> bool:
	if seed_res == null or quantity <= 0:
		return false
	if not registered_seeds.has(seed_res):
		registered_seeds.append(seed_res)
	if seed_res.current_buy_stock < quantity:
		show_notification("%s Out of Stock! Kal subah 6 AM restock hoga." % seed_res.seed_name)
		return false
	var total_cost: int = seed_res.buy_price * quantity
	if money < total_cost:
		show_notification("Paise kam hain! ₹%d chahiye." % total_cost)
		return false
	seed_res.current_buy_stock -= quantity
	money -= total_cost
	add_item(seed_res.seed_id, seed_res.seed_name, quantity, seed_res.badge_color, true)
	if current_tool == ToolType.EMPTY:
		equipped_seed_id = seed_res.seed_id
		_update_seed_hand_visual()
		_equip_tool(ToolType.SEED)
	_update_money_label()
	money_changed.emit(money)
	_play_sfx("bank", 0.02)
	save_player_data()
	show_notification("Bank Debit -₹%d | Kharida: +%d %s" % [total_cost, quantity, seed_res.seed_name])
	return true


func buy_seed_by_id(seed_id: String, quantity: int = 1) -> bool:
	var crop_res := _get_crop_by_seed_id(seed_id)
	if crop_res != null:
		return buy_crop_seed(crop_res, quantity)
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
	var actual_sell_qty: int = mini(quantity, mandi_entry.remaining_sell_quota)
	if not consume_item(mandi_entry.item_id, actual_sell_qty):
		show_notification("Bechne ke liye %s nahi hai!" % mandi_entry.crop_name)
		return false
	mandi_entry.remaining_sell_quota -= actual_sell_qty
	var earned: int = mandi_entry.base_price * actual_sell_qty
	money += earned
	_update_money_label()
	money_changed.emit(money)
	_play_sfx("bank", 0.02)
	save_player_data()
	show_notification("Bank Credit +₹%d | Becha: %d %s" % [earned, actual_sell_qty, mandi_entry.crop_name])
	return true


func _get_seed_resource_by_id(seed_id: String) -> SeedItemData:
	for s in registered_seeds:
		if s != null and s.seed_id == seed_id:
			return s
	return null


func _update_money_label() -> void:
	if money_label:
		money_label.text = "₹ %d" % money
	if bag_money_lbl:
		bag_money_lbl.text = "₹ %d" % money


# ==========================================================
# 7. HAND TOOLS, SEED & FOOD VISUALS (.GLB OR INBUILT)
# ==========================================================
func _setup_hand_tools() -> void:
	hand_holder = Node3D.new()
	hand_holder.name = "FPSHandHolder"
	hand_holder.position = Vector3(0.32, -0.30, -0.48)
	fps_camera.add_child(hand_holder)

	if kodali_data != null and kodali_data.hand_model_scene != null:
		kodali_visual = kodali_data.hand_model_scene.instantiate() as Node3D
		kodali_visual.scale = kodali_data.model_scale
		kodali_visual.position = kodali_data.model_offset
		kodali_visual.rotation_degrees = kodali_data.model_rotation_deg
	else:
		kodali_visual = _build_fallback_kodali()
	hand_holder.add_child(kodali_visual)

	seed_hand_holder = Node3D.new()
	seed_hand_holder.name = "SeedHandHolder"
	hand_holder.add_child(seed_hand_holder)
	_update_seed_hand_visual()

	food_hand_holder = Node3D.new()
	food_hand_holder.name = "FoodHandHolder"
	hand_holder.add_child(food_hand_holder)

	if bucket_data != null and bucket_data.hand_model_scene != null:
		bucket_visual = bucket_data.hand_model_scene.instantiate() as Node3D
		bucket_visual.scale = bucket_data.model_scale
		bucket_visual.position = bucket_data.model_offset
		bucket_visual.rotation_degrees = bucket_data.model_rotation_deg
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

	var crop_res := _get_crop_by_seed_id(equipped_seed_id)
	if crop_res != null and crop_res.hand_seed_model != null:
		var inst := crop_res.hand_seed_model.instantiate()
		if inst is Node3D:
			inst.scale = Vector3.ONE * crop_res.hand_model_scale
		seed_hand_holder.add_child(inst)
		return

	var res := _get_seed_resource_by_id(equipped_seed_id)
	if res != null and res.hand_model_scene != null:
		var inst := res.hand_model_scene.instantiate()
		if inst is Node3D:
			inst.scale = Vector3.ONE * res.hand_model_scale
		seed_hand_holder.add_child(inst)
	elif default_seed_pouch_glb != null:
		seed_hand_holder.add_child(default_seed_pouch_glb.instantiate())
	else:
		seed_hand_holder.add_child(_build_fallback_seed_pouch())


func _update_food_hand_visual() -> void:
	if food_hand_holder == null:
		return
	for child in food_hand_holder.get_children():
		child.queue_free()
	if equipped_food_id == "":
		return

	var food_res := _get_food_by_id(equipped_food_id)
	if food_res != null and food_res.hand_food_model != null:
		var f_inst := food_res.hand_food_model.instantiate()
		if f_inst is Node3D:
			f_inst.scale = food_res.model_scale
			f_inst.position = food_res.model_offset
			f_inst.rotation_degrees = food_res.model_rotation_deg
		food_hand_holder.add_child(f_inst)
		return

	var crop_res := _get_crop_by_harvest_id(equipped_food_id)
	if crop_res != null and crop_res.hand_harvest_model != null:
		var inst := crop_res.hand_harvest_model.instantiate()
		if inst is Node3D:
			inst.scale = Vector3.ONE * crop_res.hand_model_scale
		food_hand_holder.add_child(inst)
		return

	if default_harvest_food_glb != null:
		food_hand_holder.add_child(default_harvest_food_glb.instantiate())
	else:
		var col: Color = food_res.badge_color if food_res != null else (crop_res.harvest_badge_color if crop_res != null else Color(0.95, 0.25, 0.18))
		food_hand_holder.add_child(_build_fallback_harvest_food(col))


func _build_fallback_harvest_food(fruit_col: Color) -> Node3D:
	var root := Node3D.new()
	var fruit := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.085; sm.height = 0.16; sm.radial_segments = 10; sm.rings = 6
	var fmat := StandardMaterial3D.new(); fmat.albedo_color = fruit_col; fmat.roughness = 0.45
	sm.material = fmat; fruit.mesh = sm; fruit.position = Vector3(0.0, 0.04, 0.0)
	root.add_child(fruit)

	var leaf := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.06, 0.015, 0.03)
	var lmat := StandardMaterial3D.new(); lmat.albedo_color = Color(0.16, 0.62, 0.14)
	bm.material = lmat; leaf.mesh = bm; leaf.position = Vector3(0.02, 0.12, 0.0)
	leaf.rotation_degrees = Vector3(0.0, 25.0, 18.0)
	root.add_child(leaf)
	return root


func _build_fallback_kodali() -> Node3D:
	var root := Node3D.new()
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.018; cm.bottom_radius = 0.020; cm.height = 0.75; cm.radial_segments = 8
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
	cm.top_radius = 0.13; cm.bottom_radius = 0.10; cm.height = 0.24; cm.radial_segments = 10
	var mmat := StandardMaterial3D.new(); mmat.albedo_color = Color(0.68, 0.72, 0.76)
	cm.material = mmat; body.mesh = cm; body.position.y = -0.15
	root.add_child(body)
	return root


func _equip_tool(t: ToolType) -> void:
	current_tool = t
	var has_picked_clone: bool = (_picked_visual_clone != null and is_instance_valid(_picked_visual_clone))
	if kodali_visual:
		kodali_visual.visible = (t == ToolType.KODALI and not has_picked_clone)
	if seed_hand_holder:
		seed_hand_holder.visible = (t == ToolType.SEED and equipped_seed_id != "")
	if food_hand_holder:
		food_hand_holder.visible = (t == ToolType.FOOD and equipped_food_id != "")
	if bucket_visual:
		bucket_visual.visible = (t == ToolType.BUCKET and not has_picked_clone)

	if drop_tool_btn:
		drop_tool_btn.visible = (t == ToolType.KODALI or t == ToolType.BUCKET)
	if eat_btn:
		eat_btn.visible = (t == ToolType.FOOD and equipped_food_id != "")

	_update_held_tool_hud()
	active_tool_changed.emit(get_active_tool_id())


func get_active_tool_id() -> String:
	match current_tool:
		ToolType.EMPTY:  return "empty"
		ToolType.KODALI: return "kodali"
		ToolType.SEED:   return "seed"
		ToolType.BUCKET: return "bucket"
		ToolType.FOOD:   return "food"
	return "empty"


func get_selected_seed_id() -> String:
	return equipped_seed_id


func _update_held_tool_hud() -> void:
	match current_tool:
		ToolType.EMPTY:
			if held_tool_label: held_tool_label.text = "HAND: Khali"
			if hand_under_tool_btn:
				var has_stowed_tool: bool = bag_items.has("tool_kodali") or bag_items.has("tool_bucket")
				hand_under_tool_btn.text = "🎒 TOOL LEIN" if has_stowed_tool else "🧰 SLOT: KHALI"
		ToolType.KODALI:
			var k_name: String = held_tool_data.tool_name if held_tool_data != null else (kodali_data.tool_name if kodali_data != null else "Kodali")
			if held_tool_label: held_tool_label.text = "TOOL: %s (Lv.%d)" % [k_name, kodali_level]
			if hand_under_tool_btn: hand_under_tool_btn.text = "📥 %s (BAG)" % k_name
		ToolType.BUCKET:
			var b_name: String = held_tool_data.tool_name if held_tool_data != null else (bucket_data.tool_name if bucket_data != null else "Bucket")
			if held_tool_label: held_tool_label.text = "TOOL: %s (%d/%d)" % [b_name, bucket_water_charges, max_bucket_water]
			if hand_under_tool_btn: hand_under_tool_btn.text = "📥 %s (%d/%d)" % [b_name, bucket_water_charges, max_bucket_water]
		ToolType.SEED:
			if equipped_seed_id != "" and has_item(equipped_seed_id, 1):
				if held_tool_label: held_tool_label.text = "SEED: %s (x%d)" % [bag_items[equipped_seed_id]["name"], int(bag_items[equipped_seed_id]["count"])]
				if hand_under_tool_btn: hand_under_tool_btn.text = "📥 SEED RAKHEIN"
			else:
				equipped_seed_id = ""
				_equip_tool(ToolType.EMPTY)
		ToolType.FOOD:
			if equipped_food_id != "" and has_item(equipped_food_id, 1):
				if held_tool_label: held_tool_label.text = "FOOD: %s (x%d)" % [bag_items[equipped_food_id]["name"], int(bag_items[equipped_food_id]["count"])]
				if hand_under_tool_btn: hand_under_tool_btn.text = "📥 FOOD RAKHEIN"
			else:
				equipped_food_id = ""
				_equip_tool(ToolType.EMPTY)


func play_tool_swing() -> void:
	if current_tool != ToolType.EMPTY and current_tool != ToolType.FOOD:
		tool_swing_timer = 0.32
		_play_sfx("tool", 0.08)


# ==========================================================
# 8. RIVER WATER REFILL, BUYER PICKUP & WORK ENERGY CHECK
# ==========================================================
func _is_near_river() -> bool:
	var rx: float = global_position.x
	var river_z: float = -44.0 + sin(rx * 0.04) * 7.5 - (rx * 0.08)
	var dist_to_river: float = absf(global_position.z - river_z)
	return (absf(rx) <= 73.0 and dist_to_river <= 5.6 and global_position.y <= 0.35) or global_position.y < -0.12


func _on_hand_button_pressed() -> void:
	play_tool_swing()

	var pickup := get_tree().get_first_node_in_group("buyer_pickup")
	if pickup and pickup.get("is_player_inside_area") == true:
		pickup.interact(self)
		return
	if nearby_interactable != null and is_instance_valid(nearby_interactable) and nearby_interactable.has_method("interact"):
		nearby_interactable.interact(self)
		return

	if _is_near_river():
		if current_tool == ToolType.BUCKET:
			var fill_stm: float = bucket_data.get_stamina_cost_for_level(bucket_level) if bucket_data != null else 6.0
			if not consume_work_energy(fill_stm, 0.5, 0.0):
				return
			bucket_water_charges = max_bucket_water
			_play_sfx("water", 0.04)
			_update_held_tool_hud()
			save_player_data()
			show_notification("Nadi se Balti paani se bhar gayi! (%d/%d)" % [bucket_water_charges, max_bucket_water])
			return
		elif current_tool == ToolType.EMPTY:
			drink_river_water()
			return

	if current_tool == ToolType.KODALI:
		var kodali_stm: float = kodali_data.get_stamina_cost_for_level(kodali_level) if kodali_data != null else maxf(4.0, 12.0 - kodali_level * 2.0)
		var h_cost: float = kodali_data.base_hunger_cost if kodali_data != null else 1.5
		var w_cost: float = kodali_data.base_water_cost if kodali_data != null else 2.0
		if not consume_work_energy(kodali_stm, h_cost, w_cost):
			return
	elif current_tool == ToolType.BUCKET:
		var water_stm: float = bucket_data.get_stamina_cost_for_level(bucket_level) if bucket_data != null else 6.0
		var h_cost: float = bucket_data.base_hunger_cost if bucket_data != null else 0.8
		var w_cost: float = bucket_data.base_water_cost if bucket_data != null else 1.0
		if not consume_work_energy(water_stm, h_cost, w_cost):
			return
	elif current_tool == ToolType.SEED:
		if not consume_work_energy(4.0, 0.5, 0.8):
			return

	interact_pressed.emit()


func use_bucket_water() -> bool:
	if bucket_water_charges <= 0:
		return false
	bucket_water_charges -= 1
	_play_sfx("water", 0.06)
	_update_held_tool_hud()
	save_player_data()
	return true


# ==========================================================
# 9. FULL-SCREEN MOBILE TOUCH BAG INVENTORY UI (WITH 3D .GLB LOGOS)
# ==========================================================
func add_item(item_id: String, display_name: String, amount: int = 1, badge_color: Color = Color(0.24, 0.72, 0.24), is_seed: bool = false) -> void:
	if amount <= 0:
		return
	_auto_discover_world_resources()
	var linked_crop := _get_crop_by_seed_id(item_id)
	if linked_crop == null:
		linked_crop = _get_crop_by_harvest_id(item_id)
	var linked_food := _get_food_by_id(item_id)

	var detect_seed: bool = is_seed or item_id.ends_with("_seed") or item_id.begins_with("seed_") or (linked_crop != null and item_id == linked_crop.seed_item_id)
	var prices: Dictionary = get_item_market_prices(item_id)

	var final_name: String = display_name if display_name != "" else str(prices["name"])
	var final_color: Color = linked_food.badge_color if linked_food != null else (linked_crop.harvest_badge_color if linked_crop != null else (prices["color"] if prices.has("color") else badge_color))

	if not bag_items.has(item_id) and bag_items.size() >= max_bag_slots:
		show_notification("Storage Full (%d/%d)! Phone se Upgrade karein." % [bag_items.size(), max_bag_slots])
		return

	if bag_items.has(item_id):
		bag_items[item_id]["count"] = int(bag_items[item_id]["count"]) + amount
		bag_items[item_id]["buy_price"] = prices["buy_price"]
		bag_items[item_id]["sell_price"] = prices["sell_price"]
	else:
		bag_items[item_id] = {
			"name": final_name,
			"count": amount,
			"color": final_color,
			"is_seed": detect_seed,
			"is_tool": false,
			"is_cooked_food": linked_food != null,
			"buy_price": prices["buy_price"],
			"sell_price": prices["sell_price"]
		}
	_update_held_tool_hud()
	if bag_overlay and bag_overlay.visible:
		_refresh_bag_ui()
	save_player_data()
	inventory_changed.emit()


func has_item(item_id: String, min_amount: int = 1) -> bool:
	return bag_items.has(item_id) and int(bag_items[item_id]["count"]) >= min_amount


func get_item_count(item_id: String) -> int:
	return int(bag_items[item_id]["count"]) if bag_items.has(item_id) else 0


func consume_item(item_id: String, amount: int = 1) -> bool:
	if not has_item(item_id, amount):
		return false
	bag_items[item_id]["count"] = int(bag_items[item_id]["count"]) - amount
	if int(bag_items[item_id]["count"]) <= 0:
		bag_items.erase(item_id)
		if equipped_seed_id == item_id:
			equipped_seed_id = ""
			_update_seed_hand_visual()
			if current_tool == ToolType.SEED:
				_equip_tool(ToolType.EMPTY)
		if equipped_food_id == item_id:
			equipped_food_id = ""
			_update_food_hand_visual()
			if current_tool == ToolType.FOOD:
				_equip_tool(ToolType.EMPTY)
	_update_held_tool_hud()
	if bag_overlay and bag_overlay.visible:
		_refresh_bag_ui()
	save_player_data()
	inventory_changed.emit()
	return true


func _toggle_bag_panel() -> void:
	if bag_overlay == null:
		return
	bag_overlay.visible = not bag_overlay.visible
	if bag_overlay.visible:
		if phone_frame:
			phone_frame.visible = false
		_ensure_icon_loader()
		_auto_discover_world_resources()
		_enrich_existing_bag_prices()
		_refresh_bag_ui()


func _set_bag_filter(filter_key: String) -> void:
	current_bag_filter = filter_key
	if bag_scroll:
		bag_scroll.scroll_vertical = 0
	_refresh_bag_ui()


func _refresh_bag_ui() -> void:
	if bag_grid == null:
		return
	_ensure_icon_loader()
	if bag_cap_lbl:
		bag_cap_lbl.text = "SLOTS: %d / %d" % [bag_items.size(), max_bag_slots]
	if bag_money_lbl:
		bag_money_lbl.text = "₹ %d" % money

	var vp_w: float = get_viewport().get_visible_rect().size.x
	bag_grid.columns = 2 if vp_w >= 760.0 else 1

	for f_key in bag_tab_buttons.keys():
		var btn: Button = bag_tab_buttons[f_key]
		var sb := _tab_active_sb if f_key == current_bag_filter else _tab_inactive_sb
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)

	for child in bag_grid.get_children():
		child.queue_free()

	var shown_count: int = 0
	for item_id in bag_items.keys():
		var entry = bag_items[item_id]
		if not (entry is Dictionary):
			continue
		var is_tool_item: bool = bool(entry.get("is_tool", false))
		var is_seed_item: bool = bool(entry.get("is_seed", false))

		if current_bag_filter == "tool" and not is_tool_item:
			continue
		if current_bag_filter == "seed" and not is_seed_item:
			continue
		if current_bag_filter == "harvest" and (is_seed_item or is_tool_item):
			continue

		shown_count += 1
		var iid: String = str(item_id)
		var is_cooked: bool = bool(entry.get("is_cooked_food", false)) or (_get_food_by_id(iid) != null)
		var item_col: Color = entry.get("color", Color(0.35, 0.78, 0.35))

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		var cs := StyleBoxFlat.new()
		if is_tool_item:
			cs.bg_color = Color(0.13, 0.18, 0.26, 1.0)
			cs.border_color = Color(0.38, 0.72, 0.98, 0.80)
		elif is_seed_item:
			cs.bg_color = Color(0.12, 0.21, 0.15, 1.0)
			cs.border_color = Color(0.34, 0.86, 0.46, 0.80)
		else:
			cs.bg_color = Color(0.22, 0.17, 0.12, 1.0)
			cs.border_color = Color(0.96, 0.68, 0.24, 0.80)
		cs.set_border_width_all(2)
		cs.set_corner_radius_all(14)
		cs.set_content_margin_all(12)
		card.add_theme_stylebox_override("panel", cs)
		bag_grid.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		card.add_child(row)

		# 3D .glb / .tscn Object Logo Box (Zero-Lag Cached via res://Icons/Icon_load.gd)
		var icon_box := PanelContainer.new()
		icon_box.custom_minimum_size = Vector2(62, 62)
		icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ib_style := StyleBoxFlat.new()
		ib_style.bg_color = item_col.darkened(0.45)
		ib_style.border_color = item_col
		ib_style.set_border_width_all(2)
		ib_style.set_corner_radius_all(14)
		icon_box.add_theme_stylebox_override("panel", ib_style)
		row.add_child(icon_box)

		var icon_stack := Control.new()
		icon_stack.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_box.add_child(icon_stack)

		var model_rect := TextureRect.new()
		model_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		model_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		model_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		model_rect.visible = false
		model_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_stack.add_child(model_rect)

		var icon_lbl := Label.new()
		icon_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon_lbl.text = "🛠" if is_tool_item else ("🌱" if is_seed_item else ("🍽" if is_cooked else "🌾"))
		icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		icon_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_lbl.add_theme_font_size_override("font_size", 24)
		icon_stack.add_child(icon_lbl)

		var preview_scene: PackedScene = _get_item_preview_scene(iid, entry)
		if preview_scene != null and _icon_loader_node != null and _icon_loader_node.has_method("apply_model_icon"):
			_icon_loader_node.apply_model_icon(iid, preview_scene, model_rect, icon_lbl)

		var info_vbox := VBoxContainer.new()
		info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		info_vbox.add_theme_constant_override("separation", 3)
		info_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(info_vbox)

		var name_lbl := Label.new()
		name_lbl.text = "%s" % str(entry["name"]) if is_tool_item else "%s  (x%d)" % [str(entry["name"]), int(entry["count"])]
		name_lbl.add_theme_font_size_override("font_size", 16)
		name_lbl.add_theme_color_override("font_color", Color.WHITE)
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info_vbox.add_child(name_lbl)

		var sub_lbl := Label.new()
		if is_tool_item:
			var is_held_now: bool = (iid == "tool_kodali" and current_tool == ToolType.KODALI) or (iid == "tool_bucket" and current_tool == ToolType.BUCKET)
			sub_lbl.text = "Haath Mein Hai" if is_held_now else "Bag Mein Surakshit"
			sub_lbl.add_theme_color_override("font_color", Color(0.65, 0.86, 1.0))
		elif is_seed_item:
			sub_lbl.text = "Seed Buy: ₹%d | Khet mein bone ke liye" % int(entry.get("buy_price", 25))
			sub_lbl.add_theme_color_override("font_color", Color(0.62, 0.96, 0.68))
		elif is_cooked:
			var f_res := _get_food_by_id(iid)
			if f_res != null:
				sub_lbl.text = "🍗+%d  💧+%d  ❤+%d  ⚡+%d" % [int(f_res.hunger_restore), int(f_res.water_restore), int(f_res.hp_restore), int(f_res.stamina_restore)]
			else:
				sub_lbl.text = "Pakka Khana | Energy Boost"
			sub_lbl.add_theme_color_override("font_color", Color(1.0, 0.82, 0.45))
		else:
			sub_lbl.text = "Dukaan: ₹%d | Pickup: +₹2/seed" % int(entry.get("sell_price", 7))
			sub_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.48))
		sub_lbl.add_theme_font_size_override("font_size", 12)
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info_vbox.add_child(sub_lbl)

		var btn_col := VBoxContainer.new()
		btn_col.alignment = BoxContainer.ALIGNMENT_CENTER
		btn_col.add_theme_constant_override("separation", 6)
		row.add_child(btn_col)

		if is_tool_item:
			var is_held_now: bool = (iid == "tool_kodali" and current_tool == ToolType.KODALI) or (iid == "tool_bucket" and current_tool == ToolType.BUCKET)
			var t_btn := _create_bag_action_btn(
				"RAKHEIN" if is_held_now else "HAATH MEIN",
				Color(0.82, 0.52, 0.14) if is_held_now else Color(0.20, 0.56, 0.88),
				Vector2(114, 42)
			)
			t_btn.pressed.connect(func():
				if is_held_now:
					stow_held_tool_to_bag(false)
				else:
					_equip_tool_from_bag(iid)
					bag_overlay.visible = false
			)
			btn_col.add_child(t_btn)

			var drp_btn := _create_bag_action_btn("DROP", Color(0.82, 0.24, 0.22), Vector2(114, 36))
			drp_btn.pressed.connect(func(): drop_physical_tool(iid))
			btn_col.add_child(drp_btn)
		elif is_seed_item:
			var is_eq: bool = (current_tool == ToolType.SEED and equipped_seed_id == iid)
			var eq_btn := _create_bag_action_btn(
				"RAKHEIN" if is_eq else "EQUIP SEED",
				Color(0.76, 0.48, 0.14) if is_eq else Color(0.22, 0.68, 0.28),
				Vector2(114, 46)
			)
			eq_btn.pressed.connect(func():
				if is_eq:
					stow_held_tool_to_bag(false)
				else:
					equip_seed_from_phone(iid)
					bag_overlay.visible = false
			)
			btn_col.add_child(eq_btn)
		else:
			var hold_btn := _create_bag_action_btn("HAATH MEIN", Color(0.24, 0.56, 0.78), Vector2(114, 40))
			hold_btn.pressed.connect(func(): hold_harvest_item_in_hand(iid))
			btn_col.add_child(hold_btn)

			var eat_now_btn := _create_bag_action_btn("🍽 KHAYEIN", Color(0.86, 0.44, 0.14), Vector2(114, 40))
			eat_now_btn.pressed.connect(func(): eat_harvested_crop(iid))
			btn_col.add_child(eat_now_btn)

	if shown_count == 0:
		var empty_lbl := Label.new()
		empty_lbl.text = "Is category mein abhi koi item nahi hai!"
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_lbl.add_theme_font_size_override("font_size", 16)
		empty_lbl.add_theme_color_override("font_color", Color(0.75, 0.80, 0.85))
		bag_grid.add_child(empty_lbl)


func _create_bag_action_btn(txt: String, col: Color, min_sz: Vector2) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = min_sz
	btn.focus_mode = Control.FOCUS_NONE
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.add_theme_font_size_override("font_size", 13)
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(10)
	var pressed_sb := sb.duplicate()
	pressed_sb.bg_color = col.darkened(0.22)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", pressed_sb)
	return btn


func show_notification(msg: String, duration: float = 2.6) -> void:
	if toast_label:
		toast_label.text = msg
		toast_label.visible = true
		toast_timer = duration
		if "Bank" in msg or "₹" in msg:
			_play_sfx("bank", 0.02)
		else:
			_play_sfx("notify", 0.05)


# ==========================================================
# 10. CAMERA, MOVEMENT & FOOTSTEP AUDIO (GODOT 4.8 OPTIMIZED)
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
	var pad_x: int = clampi(int(vp_size.x * 0.03), 24, 56)
	var pad_y: int = clampi(int(vp_size.y * 0.035), 20, 44)
	hud_margin.add_theme_constant_override("margin_left", pad_x)
	hud_margin.add_theme_constant_override("margin_right", pad_x)
	hud_margin.add_theme_constant_override("margin_top", pad_y)
	hud_margin.add_theme_constant_override("margin_bottom", pad_y)
	if bag_overlay and bag_overlay.visible:
		_refresh_bag_ui()


func _setup_fps_camera() -> void:
	fps_camera = get_node_or_null("Camera3D") as Camera3D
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
	fps_camera.fov = BASE_FOV
	fps_camera.near = 0.08
	fps_camera.current = true


func _adjust_player_scale() -> void:
	for child in get_children():
		if child is MeshInstance3D or (child is Node3D and not (child is CollisionShape3D) and not (child is Camera3D) and not (child is SpringArm3D)):
			child.scale = Vector3.ONE * model_scale
			child.visible = false
		elif child is CollisionShape3D and child.shape is CapsuleShape3D:
			var cap := child.shape as CapsuleShape3D
			cap.height = player_height
			cap.radius = player_radius
			child.position.y = player_height * 0.5


func _unhandled_input(event: InputEvent) -> void:
	if (phone_frame and phone_frame.visible) or (bag_overlay and bag_overlay.visible):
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
		_apply_camera_rotation(event.relative, MOUSE_LOOK_SENSITIVITY)


func _apply_camera_rotation(relative: Vector2, sens: float) -> void:
	rotate_y(-relative.x * sens)
	camera_pitch = clampf(camera_pitch - relative.y * sens, MIN_PITCH_RAD, MAX_PITCH_RAD)
	if fps_camera:
		fps_camera.rotation.x = camera_pitch


func _physics_process(delta: float) -> void:
	if toast_timer > 0.0:
		toast_timer -= delta
		if toast_timer <= 0.0 and toast_label:
			toast_label.visible = false

	if clock_label and day_night_ref and day_night_ref.has_method("get_formatted_time"):
		clock_label.text = day_night_ref.get_formatted_time()

	if hand_holder:
		if eat_anim_timer > 0.0:
			eat_anim_timer -= delta
			var phase: float = sin((1.0 - (eat_anim_timer / 0.45)) * PI)
			hand_holder.position = Vector3(lerpf(0.32, 0.04, phase), lerpf(-0.30, -0.08, phase), lerpf(-0.48, -0.24, phase))
		elif tool_swing_timer > 0.0:
			tool_swing_timer -= delta
			var swing_phase: float = sin((1.0 - (tool_swing_timer / 0.32)) * PI)
			hand_holder.rotation.x = -swing_phase * 0.95
			hand_holder.position.z = -0.48 - swing_phase * 0.14
		else:
			hand_holder.rotation.x = lerpf(hand_holder.rotation.x, 0.0, delta * 14.0)
			hand_holder.position = hand_holder.position.lerp(Vector3(0.32, -0.30, -0.48), delta * 14.0)

	var on_floor_now: bool = is_on_floor()
	if not on_floor_now:
		velocity += get_gravity() * delta

	if (jump_queued or Input.is_action_just_pressed("ui_accept")) and on_floor_now:
		if stamina >= 8.0:
			velocity.y = jump_velocity
			land_offset = 0.08
			stamina = maxf(0.0, stamina - 8.0)
			_play_sfx("jump", 0.04)
		else:
			_play_sfx("stamina", 0.04)
			show_notification("Jump ke liye Stamina kam hai!", 1.5)
	jump_queued = false

	var input_dir: Vector2 = joy_vector
	if input_dir.length_squared() < 0.0025:
		input_dir = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")

	var is_moving: bool = input_dir.length_squared() > 0.01
	var can_sprint: bool = (stamina > 2.0 and hunger > 10.0 and water > 10.0)
	var sprinting: bool = (is_running or Input.is_key_pressed(KEY_SHIFT)) and is_moving and can_sprint

	var fatigue_mult: float = 0.68 if (stamina < 15.0 or hunger < 15.0 or water < 15.0) else 1.0
	var current_speed: float = (run_speed if sprinting else walk_speed) * fatigue_mult
	var direction: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()

	if direction.length_squared() > 0.0025:
		velocity.x = direction.x * current_speed
		velocity.z = direction.z * current_speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, current_speed)
		velocity.z = move_toward(velocity.z, 0.0, current_speed)

	if on_floor_now and is_moving:
		var motion: Vector3 = direction * current_speed * delta
		if not test_move(global_transform, Vector3(0.0, MAX_STEP_HEIGHT, 0.0)):
			var stepped_tf := global_transform.translated(Vector3(0.0, MAX_STEP_HEIGHT, 0.0))
			if test_move(global_transform, motion) and not test_move(stepped_tf, motion):
				global_position.y += MAX_STEP_HEIGHT * 0.65

	prev_y_velocity = velocity.y
	move_and_slide()

	if is_on_floor() and not was_on_floor and prev_y_velocity < -2.0:
		land_offset = clampf(prev_y_velocity * 0.025, -0.22, -0.05)
		_play_sfx("land", 0.05)
	was_on_floor = is_on_floor()

	if is_on_floor() and is_moving:
		step_audio_timer -= delta
		if step_audio_timer <= 0.0:
			if sprinting:
				_play_sfx("run", 0.06)
				step_audio_timer = 0.31
			else:
				_play_sfx("walk", 0.06)
				step_audio_timer = 0.48
	else:
		step_audio_timer = 0.08

	_process_survival_stats(delta, is_moving, sprinting)

	if fps_camera:
		_update_camera_animations(delta, is_moving, sprinting)


func _update_camera_animations(delta: float, is_moving: bool, sprinting: bool) -> void:
	land_offset = lerpf(land_offset, 0.0, delta * 12.0)
	var target_pos := Vector3(0.0, eye_height + land_offset, 0.0)
	var target_roll: float = 0.0
	var target_fov: float = SPRINT_FOV if sprinting else BASE_FOV

	if is_on_floor() and is_moving:
		var freq: float = 15.0 if sprinting else 10.5
		var amp: float = 0.085 if sprinting else 0.045
		bob_timer += delta * freq
		target_pos.y += sin(bob_timer * 2.0) * amp
		target_pos.x += cos(bob_timer) * (amp * 0.65)
		target_roll = -cos(bob_timer) * (0.018 if sprinting else 0.009)
	else:
		bob_timer = 0.0

	fps_camera.position = fps_camera.position.lerp(target_pos, delta * 14.0)
	fps_camera.rotation.z = lerpf(fps_camera.rotation.z, target_roll, delta * 10.0)
	fps_camera.fov = lerpf(fps_camera.fov, target_fov, delta * 8.0)


# ==========================================================
# 11. CLEAN MULTI-TOUCH HUD + FULL-SCREEN TOUCH BAG + PHONE
# ==========================================================
func _build_responsive_mobile_hud() -> void:
	_tab_active_sb = StyleBoxFlat.new()
	_tab_active_sb.bg_color = Color(0.24, 0.68, 0.34, 1.0)
	_tab_active_sb.set_corner_radius_all(12)

	_tab_inactive_sb = StyleBoxFlat.new()
	_tab_inactive_sb.bg_color = Color(0.15, 0.19, 0.25, 0.95)
	_tab_inactive_sb.set_corner_radius_all(12)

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

	var top_left_vbox := VBoxContainer.new()
	top_left_vbox.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_left_vbox.add_theme_constant_override("separation", 8)
	top_left_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.add_child(top_left_vbox)

	var top_left_row := HBoxContainer.new()
	top_left_row.add_theme_constant_override("separation", 10)
	top_left_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_left_vbox.add_child(top_left_row)

	var clock_panel := PanelContainer.new()
	clock_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var c_style := StyleBoxFlat.new()
	c_style.bg_color = Color(0.10, 0.13, 0.18, 0.85)
	c_style.border_color = Color(0.95, 0.62, 0.14, 0.9)
	c_style.set_border_width_all(2); c_style.set_corner_radius_all(12); c_style.set_content_margin_all(10)
	clock_panel.add_theme_stylebox_override("panel", c_style)
	top_left_row.add_child(clock_panel)

	clock_label = Label.new()
	clock_label.text = "DAY 1 | 07:00 AM"
	clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clock_label.add_theme_font_size_override("font_size", 15)
	clock_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.45))
	clock_panel.add_child(clock_label)

	var money_panel := PanelContainer.new()
	money_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m_style := StyleBoxFlat.new()
	m_style.bg_color = Color(0.08, 0.24, 0.12, 0.90)
	m_style.border_color = Color(0.28, 0.85, 0.36, 0.95)
	m_style.set_border_width_all(2); m_style.set_corner_radius_all(12); m_style.set_content_margin_all(10)
	money_panel.add_theme_stylebox_override("panel", m_style)
	top_left_row.add_child(money_panel)

	money_label = Label.new()
	money_label.text = "₹ %d" % money
	money_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	money_label.add_theme_font_size_override("font_size", 16)
	money_label.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	money_panel.add_child(money_label)

	var stats_panel := PanelContainer.new()
	stats_panel.custom_minimum_size = Vector2(226, 0)
	stats_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sp_style := StyleBoxFlat.new()
	sp_style.bg_color = Color(0.08, 0.11, 0.15, 0.82)
	sp_style.border_color = Color(1.0, 1.0, 1.0, 0.22)
	sp_style.set_border_width_all(2)
	sp_style.set_corner_radius_all(12)
	sp_style.set_content_margin_all(8)
	stats_panel.add_theme_stylebox_override("panel", sp_style)
	top_left_vbox.add_child(stats_panel)

	var stats_vbox := VBoxContainer.new()
	stats_vbox.add_theme_constant_override("separation", 5)
	stats_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_panel.add_child(stats_vbox)

	var hp_row := _create_stat_row("❤ HP", Color(0.92, 0.22, 0.24))
	hp_bar = hp_row[0]; hp_val_lbl = hp_row[1]
	stats_vbox.add_child(hp_row[2])

	var stm_row := _create_stat_row("⚡ STM", Color(0.96, 0.72, 0.14))
	stamina_bar = stm_row[0]; stamina_val_lbl = stm_row[1]
	stats_vbox.add_child(stm_row[2])

	var hng_row := _create_stat_row("🍗 HNG", Color(0.86, 0.44, 0.16))
	hunger_bar = hng_row[0]; hunger_val_lbl = hng_row[1]
	stats_vbox.add_child(hng_row[2])

	var wtr_row := _create_stat_row("💧 WTR", Color(0.18, 0.68, 0.96))
	water_bar = wtr_row[0]; water_val_lbl = wtr_row[1]
	stats_vbox.add_child(wtr_row[2])

	var tool_pill := PanelContainer.new()
	tool_pill.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	tool_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tool_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	tool_pill.offset_bottom = -10.0
	tool_pill.mouse_filter = Control.MOUSE_FILTER_PASS
	var tp_style := StyleBoxFlat.new()
	tp_style.bg_color = Color(0.10, 0.13, 0.18, 0.85)
	tp_style.border_color = Color(1.0, 1.0, 1.0, 0.25)
	tp_style.set_border_width_all(1)
	tp_style.set_corner_radius_all(12)
	tp_style.set_content_margin_all(8)
	tool_pill.add_theme_stylebox_override("panel", tp_style)
	root_ui.add_child(tool_pill)

	var pill_hbox := HBoxContainer.new()
	pill_hbox.add_theme_constant_override("separation", 8)
	pill_hbox.mouse_filter = Control.MOUSE_FILTER_PASS
	tool_pill.add_child(pill_hbox)

	held_tool_label = Label.new()
	held_tool_label.text = "HAND: Khali"
	held_tool_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	held_tool_label.add_theme_font_size_override("font_size", 13)
	held_tool_label.add_theme_color_override("font_color", Color(0.95, 0.95, 0.95))
	pill_hbox.add_child(held_tool_label)

	var seed_btn := Button.new()
	seed_btn.text = "SEED"
	seed_btn.custom_minimum_size = Vector2(64, 34)
	seed_btn.focus_mode = Control.FOCUS_NONE
	seed_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	seed_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	seed_btn.add_theme_font_size_override("font_size", 12)
	var sb_style := StyleBoxFlat.new()
	sb_style.bg_color = Color(0.20, 0.62, 0.24, 0.95)
	sb_style.border_color = Color(1.0, 1.0, 1.0, 0.7)
	sb_style.set_border_width_all(1)
	sb_style.set_corner_radius_all(8)
	seed_btn.add_theme_stylebox_override("normal", sb_style)
	seed_btn.add_theme_stylebox_override("hover", sb_style)
	seed_btn.pressed.connect(cycle_owned_seeds)
	pill_hbox.add_child(seed_btn)

	eat_btn = Button.new()
	eat_btn.text = "🍗 EAT"
	eat_btn.visible = false
	eat_btn.custom_minimum_size = Vector2(74, 34)
	eat_btn.focus_mode = Control.FOCUS_NONE
	eat_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	eat_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	eat_btn.add_theme_font_size_override("font_size", 12)
	var eat_sb := StyleBoxFlat.new()
	eat_sb.bg_color = Color(0.88, 0.44, 0.12, 0.96)
	eat_sb.border_color = Color(1.0, 1.0, 1.0, 0.8)
	eat_sb.set_border_width_all(1)
	eat_sb.set_corner_radius_all(8)
	eat_btn.add_theme_stylebox_override("normal", eat_sb)
	eat_btn.add_theme_stylebox_override("hover", eat_sb)
	eat_btn.pressed.connect(eat_held_food)
	pill_hbox.add_child(eat_btn)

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
	toast_label.offset_top = 56.0
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.add_theme_font_size_override("font_size", 18)
	toast_label.add_theme_color_override("font_color", Color(1.0, 0.92, 0.30))
	toast_label.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.05))
	toast_label.add_theme_constant_override("outline_size", 6)
	toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.add_child(toast_label)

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
	action_cluster.offset_left = -245.0; action_cluster.offset_top = -265.0
	action_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ui.add_child(action_cluster)

	var btn_jump := _create_round_button("JUMP", Color(0.18, 0.62, 0.92, 0.85), Vector2(86, 86))
	btn_jump.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn_jump.offset_left = -90.0; btn_jump.offset_top = -90.0
	btn_jump.offset_right = -4.0; btn_jump.offset_bottom = -4.0
	btn_jump.button_down.connect(func(): jump_queued = true)
	action_cluster.add_child(btn_jump)

	var btn_run := _create_round_button("RUN", Color(0.95, 0.52, 0.12, 0.85), Vector2(76, 76))
	btn_run.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn_run.offset_left = -182.0; btn_run.offset_top = -80.0
	btn_run.offset_right = -106.0; btn_run.offset_bottom = -4.0
	btn_run.button_down.connect(func(): is_running = true)
	btn_run.button_up.connect(func(): is_running = false)
	action_cluster.add_child(btn_run)

	var btn_interact := _create_round_button("HAND", Color(0.18, 0.72, 0.24, 0.90), Vector2(82, 82))
	btn_interact.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn_interact.offset_left = -88.0; btn_interact.offset_top = -236.0
	btn_interact.offset_right = -6.0; btn_interact.offset_bottom = -154.0
	btn_interact.button_down.connect(_on_hand_button_pressed)
	action_cluster.add_child(btn_interact)

	hand_under_tool_btn = Button.new()
	hand_under_tool_btn.name = "HandUnderToolSlot"
	hand_under_tool_btn.text = "🧰 SLOT: KHALI"
	hand_under_tool_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hand_under_tool_btn.offset_left = -132.0; hand_under_tool_btn.offset_top = -146.0
	hand_under_tool_btn.offset_right = -4.0; hand_under_tool_btn.offset_bottom = -104.0
	hand_under_tool_btn.focus_mode = Control.FOCUS_NONE
	hand_under_tool_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	hand_under_tool_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	hand_under_tool_btn.add_theme_font_size_override("font_size", 11)
	var slot_sb := StyleBoxFlat.new()
	slot_sb.bg_color = Color(0.14, 0.22, 0.32, 0.94)
	slot_sb.border_color = Color(0.45, 0.82, 1.0, 0.90)
	slot_sb.set_border_width_all(2)
	slot_sb.set_corner_radius_all(12)
	hand_under_tool_btn.add_theme_stylebox_override("normal", slot_sb)
	hand_under_tool_btn.add_theme_stylebox_override("hover", slot_sb)
	hand_under_tool_btn.pressed.connect(_on_hand_under_tool_slot_pressed)
	action_cluster.add_child(hand_under_tool_btn)

	drop_tool_btn = _create_round_button("DROP", Color(0.85, 0.24, 0.22, 0.90), Vector2(68, 68))
	drop_tool_btn.name = "DropToolBtn"
	drop_tool_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	drop_tool_btn.offset_left = -176.0; drop_tool_btn.offset_top = -228.0
	drop_tool_btn.offset_right = -108.0; drop_tool_btn.offset_bottom = -160.0
	drop_tool_btn.visible = false
	drop_tool_btn.button_down.connect(func(): drop_physical_tool(""))
	action_cluster.add_child(drop_tool_btn)

	var top_bar := HBoxContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_theme_constant_override("separation", 10)
	root_ui.add_child(top_bar)

	var btn_bag := _create_pill_button("🎒 BAG", Color(0.22, 0.48, 0.24, 0.92))
	btn_bag.pressed.connect(_toggle_bag_panel)
	top_bar.add_child(btn_bag)

	var btn_phone := _create_pill_button("📱 PHONE", Color(0.16, 0.20, 0.26, 0.92))
	btn_phone.pressed.connect(_toggle_phone)
	top_bar.add_child(btn_phone)

	_build_fullscreen_touch_bag()
	_build_phone_frame(root_ui)


func _build_fullscreen_touch_bag() -> void:
	var bag_layer := CanvasLayer.new()
	bag_layer.name = "FullScreenBagLayer"
	bag_layer.layer = 22
	add_child(bag_layer)

	bag_overlay = PanelContainer.new()
	bag_overlay.visible = false
	bag_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	bag_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.06, 0.08, 0.11, 0.98)
	bg_sb.set_content_margin_all(18)
	bag_overlay.add_theme_stylebox_override("panel", bg_sb)
	bag_layer.add_child(bag_overlay)

	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 12)
	bag_overlay.add_child(root_vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	root_vbox.add_child(hdr)

	var title := Label.new()
	title.text = "🎒 FARMER BAG & INVENTORY"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.55, 1.0, 0.65))
	hdr.add_child(title)

	bag_cap_lbl = Label.new()
	bag_cap_lbl.text = "SLOTS: 0 / 12"
	bag_cap_lbl.add_theme_font_size_override("font_size", 16)
	bag_cap_lbl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
	hdr.add_child(bag_cap_lbl)

	bag_money_lbl = Label.new()
	bag_money_lbl.text = "₹ %d" % money
	bag_money_lbl.add_theme_font_size_override("font_size", 18)
	bag_money_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	hdr.add_child(bag_money_lbl)

	var close_btn := Button.new()
	close_btn.text = " ✕ CLOSE "
	close_btn.custom_minimum_size = Vector2(115, 48)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	close_btn.add_theme_font_size_override("font_size", 16)
	var c_sb := StyleBoxFlat.new()
	c_sb.bg_color = Color(0.84, 0.22, 0.20, 1.0)
	c_sb.set_corner_radius_all(12)
	close_btn.add_theme_stylebox_override("normal", c_sb)
	close_btn.add_theme_stylebox_override("hover", c_sb)
	close_btn.pressed.connect(_toggle_bag_panel)
	hdr.add_child(close_btn)

	var tabs_hbox := HBoxContainer.new()
	tabs_hbox.add_theme_constant_override("separation", 10)
	root_vbox.add_child(tabs_hbox)

	var tab_defs: Array[Array] = [
		["all", "📦 ALL ITEMS"],
		["seed", "🌱 SEEDS"],
		["harvest", "🌾 HARVEST & FOOD"],
		["tool", "🛠 TOOLS"]
	]
	bag_tab_buttons.clear()
	for td in tab_defs:
		var fk: String = td[0]
		var flbl: String = td[1]
		var tb := Button.new()
		tb.text = flbl
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, 48)
		tb.focus_mode = Control.FOCUS_NONE
		tb.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		tb.add_theme_font_size_override("font_size", 15)
		tb.pressed.connect(func(): _set_bag_filter(fk))
		tabs_hbox.add_child(tb)
		bag_tab_buttons[fk] = tb

	bag_scroll = ScrollContainer.new()
	bag_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	bag_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	bag_scroll.scroll_deadzone = 12
	root_vbox.add_child(bag_scroll)

	var v_bar := bag_scroll.get_v_scroll_bar()
	if v_bar:
		v_bar.custom_minimum_size = Vector2(26, 0)
		var track_sb := StyleBoxFlat.new()
		track_sb.bg_color = Color(0.12, 0.15, 0.20, 0.95)
		track_sb.set_corner_radius_all(12)
		var grab_sb := StyleBoxFlat.new()
		grab_sb.bg_color = Color(0.34, 0.84, 0.46, 0.95)
		grab_sb.set_corner_radius_all(12)
		var grab_hi := grab_sb.duplicate()
		grab_hi.bg_color = Color(0.48, 0.96, 0.58, 1.0)
		v_bar.add_theme_stylebox_override("scroll", track_sb)
		v_bar.add_theme_stylebox_override("grabber", grab_sb)
		v_bar.add_theme_stylebox_override("grabber_highlight", grab_hi)
		v_bar.add_theme_stylebox_override("grabber_pressed", grab_hi)

	var scroll_margin := MarginContainer.new()
	scroll_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_margin.add_theme_constant_override("margin_right", 14)
	scroll_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	bag_scroll.add_child(scroll_margin)

	bag_grid = GridContainer.new()
	bag_grid.columns = 2
	bag_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_grid.add_theme_constant_override("h_separation", 12)
	bag_grid.add_theme_constant_override("v_separation", 12)
	bag_grid.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll_margin.add_child(bag_grid)


func _create_stat_row(title_txt: String, fill_col: Color) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var name_lbl := Label.new()
	name_lbl.text = title_txt
	name_lbl.custom_minimum_size = Vector2(54, 0)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_lbl.add_theme_font_size_override("font_size", 11)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(name_lbl)

	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(114, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.16, 0.19, 0.24, 0.95)
	bg_sb.set_corner_radius_all(6)
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = fill_col
	fill_sb.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("background", bg_sb)
	bar.add_theme_stylebox_override("fill", fill_sb)
	row.add_child(bar)

	var val_lbl := Label.new()
	val_lbl.text = "100"
	val_lbl.custom_minimum_size = Vector2(28, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	val_lbl.add_theme_font_size_override("font_size", 11)
	val_lbl.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	row.add_child(val_lbl)

	return [bar, val_lbl, row]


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


func _toggle_phone() -> void:
	phone_frame.visible = not phone_frame.visible
	if phone_frame.visible and bag_overlay:
		bag_overlay.visible = false
	phone_toggled.emit(phone_frame.visible)


func _on_joy_base_draw() -> void:
	var c := joy_base.size * 0.5
	var r: float = minf(c.x, c.y) - 6.0
	joy_base.draw_circle(c, r, Color(0.1, 0.1, 0.1, 0.35))
	joy_base.draw_arc(c, r, 0.0, TAU, 32, Color(1.0, 1.0, 1.0, 0.45), 3.0)


func _on_joy_knob_draw() -> void:
	var c := joy_knob.size * 0.5
	var r: float = minf(c.x, c.y) - 4.0
	joy_knob.draw_circle(c, r, Color(1.0, 1.0, 1.0, 0.80))
	joy_knob.draw_arc(c, r, 0.0, TAU, 20, Color(0.2, 0.6, 0.2, 0.9), 2.5)


func _on_joy_gui_input(event: InputEvent) -> void:
	var center := joy_base.size * 0.5
	var max_dist: float = (minf(joy_base.size.x, joy_base.size.y) * 0.5) - (joy_knob.size.x * 0.45)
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
	btn.text = label_text
	btn.custom_minimum_size = btn_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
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
	btn.text = label_text
	btn.custom_minimum_size = Vector2(102, 50)
	btn.focus_mode = Control.FOCUS_NONE
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.add_theme_font_size_override("font_size", 14)
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg_col; normal.border_color = Color(1.0, 1.0, 1.0, 0.7)
	normal.set_border_width_all(2); normal.set_corner_radius_all(14)
	var pressed := normal.duplicate(); pressed.bg_color = bg_col.darkened(0.25)
	btn.add_theme_stylebox_override("normal", normal); btn.add_theme_stylebox_override("hover", normal)
	btn.add_theme_stylebox_override("pressed", pressed)
	return btn
