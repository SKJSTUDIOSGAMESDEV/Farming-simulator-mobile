extends Area3D

signal crop_tilled(slot_index: int)
signal crop_planted(slot_index: int, crop_name: String)
signal crop_harvested(slot_index: int, crop_name: String, count: int)

@export_group("Farm Grid Settings")
@export var rows: int = 3
@export var cols: int = 4
@export var plot_spacing: Vector2 = Vector2(1.65, 1.65)
@export var auto_connect_player_hand: bool = true

@export_group("Supported Crops List (Tomato, Watermelon, etc. ke .tres Yahan Daalein)")
@export var available_crops: Array[CropData] = []

const COL_WOOD_BORDER   := Color(0.42, 0.23, 0.09)
const COL_SOIL_UNTILLED := Color(0.46, 0.36, 0.22)
const COL_SOIL_TILLED   := Color(0.32, 0.19, 0.09)
const COL_SOIL_WATERED  := Color(0.11, 0.06, 0.025)
const COL_STEM_GRN      := Color(0.14, 0.46, 0.10)
const COL_LEAF_GRN      := Color(0.20, 0.64, 0.13)

const SOIL_WET_DRY_SHADER_CODE := """
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 dry_color : source_color = vec4(0.46, 0.36, 0.22, 1.0);
uniform vec4 tilled_dry_color : source_color = vec4(0.32, 0.19, 0.09, 1.0);
uniform vec4 wet_color : source_color = vec4(0.11, 0.06, 0.025, 1.0);
uniform float is_tilled : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 uv_scaled = UV * 24.0;
	float grain = noise2d(uv_scaled) * 0.65 + noise2d(uv_scaled * 2.7) * 0.35;
	// Tilled hone par mitti ki kyari (furrow lines) dikhengi
	float furrow = mix(0.5, 0.5 + 0.5 * sin(UV.x * 38.0 + grain * 2.2), is_tilled);

	vec3 base_soil = mix(dry_color.rgb, tilled_dry_color.rgb, is_tilled);
	base_soil *= mix(0.84, 1.14, grain * 0.7 + furrow * 0.3);

	// Wetness badhne par mitti gahri aur geeli chamakdar ho jati hai
	vec3 wet_soil = wet_color.rgb * mix(0.82, 1.15, furrow);
	ALBEDO = mix(base_soil, wet_soil, wetness);
	ROUGHNESS = mix(0.96, 0.24, wetness);
	SPECULAR = mix(0.12, 0.65, wetness);
}
"""

var slots: Array[Dictionary] = []
var player_inside: Node = null
var targeted_slot_idx: int = -1
var selection_ring: MeshInstance3D
var prompt_label: Label3D
var fallback_stage_meshes: Array[Mesh] = []
var _day_night_node: Node = null
var _soil_shader: Shader = null

func _ready() -> void:
	var total_w: float = cols * plot_spacing.x + 0.8
	var total_d: float = rows * plot_spacing.y + 0.8
	add_to_group("farm_plot_areas")

	_soil_shader = Shader.new()
	_soil_shader.code = SOIL_WET_DRY_SHADER_CODE

	var col_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col_shape == null:
		col_shape = CollisionShape3D.new()
		col_shape.name = "CollisionShape3D"
		add_child(col_shape)

	var box := BoxShape3D.new()
	box.size = Vector3(total_w, 2.2, total_d)
	col_shape.shape = box
	col_shape.position = Vector3(0.0, 1.0, 0.0)

	_build_fallback_stage_meshes()
	_build_farm_bed_visuals(total_w, total_d)
	_build_selection_ring()
	_build_floating_prompt()

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	if auto_connect_player_hand:
		call_deferred("_connect_systems")

func _connect_systems() -> void:
	var players := get_tree().get_nodes_in_group("player")
	var p: Node = players[0] if players.size() > 0 else get_tree().root.find_child("Player", true, false)
	if p and p.has_signal("interact_pressed"):
		if not p.interact_pressed.is_connected(_on_player_interact):
			p.interact_pressed.connect(_on_player_interact)

	if available_crops.is_empty() and p and "registered_crops" in p:
		available_crops = p.registered_crops

	_day_night_node = get_tree().get_first_node_in_group("day_night_system")
	if _day_night_node:
		if _day_night_node.has_signal("new_day_started"):
			if not _day_night_node.new_day_started.is_connected(_on_new_day_started):
				_day_night_node.new_day_started.connect(_on_new_day_started)
		if _day_night_node.has_signal("weather_changed"):
			if not _day_night_node.weather_changed.is_connected(_on_weather_changed):
				_day_night_node.weather_changed.connect(_on_weather_changed)

		_check_rain_watering(false)

# ==============================================================================
# HAR NAYE DIN (06:00 AM): Stage 1->2, Stage 2->3, Stage 3->4 Growth + Soil Dry
# ==============================================================================
func _on_new_day_started(_day_num: int) -> void:
	var any_grew: bool = false
	for i in range(slots.size()):
		var s: Dictionary = slots[i]
		var stg: int = int(s["stage"])
		var c_data: CropData = s["crop"]

		# Stage 1, 2, ya 3 ko paani mila tha -> Agle din agla stage banega!
		if c_data != null and stg >= 1 and stg < 4:
			if bool(s["watered_today"]):
				_set_slot_stage(i, stg + 1)
				any_grew = true
			# Agle din mitti wapas sukhi (dry) ho jayegi taaki agle stage ke liye paani dena pade
			s["watered_today"] = false
			s["target_wetness"] = 0.0

	if any_grew and player_inside and player_inside.has_method("show_notification"):
		player_inside.show_notification("Naya Din! Paani wali fasal agle stage par badh gayi!")

	_check_rain_watering(false)
	_trigger_auto_save()

func _on_weather_changed(weather_name: String) -> void:
	if weather_name == "RAIN" or weather_name == "STORM":
		water_all_tilled_plots(true)

func _is_raining_or_storming() -> bool:
	if _day_night_node == null:
		_day_night_node = get_tree().get_first_node_in_group("day_night_system")
	if _day_night_node == null:
		return false
	var w: int = int(_day_night_node.get("current_weather"))
	return w == 2 or w == 3

func _check_rain_watering(notify_player: bool = false) -> void:
	if _is_raining_or_storming():
		water_all_tilled_plots(notify_player)

func water_all_tilled_plots(notify_player: bool = false) -> void:
	var watered_count: int = 0
	for s in slots:
		if bool(s["tilled"]) and not bool(s["watered_today"]):
			s["watered_today"] = true
			s["target_wetness"] = 1.0
			watered_count += 1

	if watered_count > 0:
		if notify_player and player_inside and player_inside.has_method("show_notification"):
			player_inside.show_notification("Barish se %d khet ke plots ko automatic paani mil gaya!" % watered_count)
		_trigger_auto_save()

func export_plots_save_data() -> Array:
	var out: Array = []
	for s in slots:
		var c_data: CropData = s["crop"]
		out.append({
			"tilled": bool(s["tilled"]),
			"crop_seed_id": c_data.seed_item_id if c_data != null else "",
			"stage": int(s["stage"]),
			"timer": float(s["timer"]),
			"watered_today": bool(s["watered_today"])
		})
	return out

func import_plots_save_data(saved_list: Array) -> void:
	for i in range(mini(slots.size(), saved_list.size())):
		var item: Dictionary = saved_list[i]
		var s: Dictionary = slots[i]
		s["tilled"] = bool(item.get("tilled", false))
		s["timer"] = float(item.get("timer", 0.0))
		s["watered_today"] = bool(item.get("watered_today", false))

		var sid: String = str(item.get("crop_seed_id", ""))
		s["crop"] = null
		if sid != "":
			for c in available_crops:
				if c != null and c.seed_item_id == sid:
					s["crop"] = c
					break

		var flat_plot: MeshInstance3D = s["mound"]
		var shader_mat: ShaderMaterial = s["soil_shader_mat"]
		var is_t: bool = bool(s["tilled"])
		var is_w: bool = bool(s["watered_today"])

		flat_plot.scale.y = 1.8 if is_t else 1.0
		s["wetness"] = 1.0 if is_w else 0.0
		s["target_wetness"] = s["wetness"]
		shader_mat.set_shader_parameter("is_tilled", 1.0 if is_t else 0.0)
		shader_mat.set_shader_parameter("wetness", s["wetness"])

		var stg: int = int(item.get("stage", 0))
		_set_slot_stage(i, stg)

	_check_rain_watering(false)

# ==============================================================================
# FLAT RECTANGULAR PLOT BEDS (Gol Mound Ki Jagah Flat Kyari + ShaderMaterial)
# ==============================================================================
func _build_farm_bed_visuals(total_w: float, total_d: float) -> void:
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = COL_WOOD_BORDER
	wood_mat.roughness = 0.85

	var soil_base_mat := StandardMaterial3D.new()
	soil_base_mat.albedo_color = COL_SOIL_UNTILLED
	soil_base_mat.roughness = 0.96

	var bed := MeshInstance3D.new()
	var bed_mesh := BoxMesh.new()
	bed_mesh.size = Vector3(total_w - 0.2, 0.12, total_d - 0.2)
	bed_mesh.material = soil_base_mat
	bed.mesh = bed_mesh
	bed.position = Vector3(0.0, 0.06, 0.0)
	add_child(bed)

	var beams: Array[Dictionary] = [
		{"pos": Vector3(0.0, 0.14, -total_d * 0.5 + 0.08), "size": Vector3(total_w, 0.28, 0.16)},
		{"pos": Vector3(0.0, 0.14,  total_d * 0.5 - 0.08), "size": Vector3(total_w, 0.28, 0.16)},
		{"pos": Vector3(-total_w * 0.5 + 0.08, 0.14, 0.0), "size": Vector3(0.16, 0.28, total_d)},
		{"pos": Vector3( total_w * 0.5 - 0.08, 0.14, 0.0), "size": Vector3(0.16, 0.28, total_d)},
	]
	for b in beams:
		var m := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = b["size"]; bm.material = wood_mat
		m.mesh = bm; m.position = b["pos"]
		add_child(m)

	var start_x: float = -((cols - 1) * plot_spacing.x) * 0.5
	var start_z: float = -((rows - 1) * plot_spacing.y) * 0.5
	var plot_w: float = plot_spacing.x * 0.88
	var plot_d: float = plot_spacing.y * 0.88

	for r in range(rows):
		for c in range(cols):
			var pos := Vector3(start_x + c * plot_spacing.x, 0.12, start_z + r * plot_spacing.y)

			var soil_shader_mat := ShaderMaterial.new()
			soil_shader_mat.shader = _soil_shader
			soil_shader_mat.set_shader_parameter("dry_color", COL_SOIL_UNTILLED)
			soil_shader_mat.set_shader_parameter("tilled_dry_color", COL_SOIL_TILLED)
			soil_shader_mat.set_shader_parameter("wet_color", COL_SOIL_WATERED)
			soil_shader_mat.set_shader_parameter("is_tilled", 0.0)
			soil_shader_mat.set_shader_parameter("wetness", 0.0)

			# Gol CylinderMesh ki jagah Flat BoxMesh Kyari
			var flat_plot := MeshInstance3D.new()
			var flat_mesh := BoxMesh.new()
			flat_mesh.size = Vector3(plot_w, 0.025, plot_d)
			flat_mesh.material = soil_shader_mat
			flat_plot.mesh = flat_mesh
			flat_plot.position = pos + Vector3(0.0, 0.012, 0.0)
			add_child(flat_plot)

			var plant_holder := Node3D.new()
			plant_holder.position = pos + Vector3(0.0, 0.04, 0.0)
			add_child(plant_holder)

			slots.append({
				"row": r,
				"col": c,
				"tilled": false,
				"crop": null,
				"stage": 0,
				"timer": 0.0,
				"watered_today": false,
				"wetness": 0.0,
				"target_wetness": 0.0,
				"holder": plant_holder,
				"mound": flat_plot,
				"soil_shader_mat": soil_shader_mat
			})

func _build_selection_ring() -> void:
	# Flat plot ke hisaab se square/flat highlight frame
	var box_ring := BoxMesh.new()
	box_ring.size = Vector3(plot_spacing.x * 0.92, 0.03, plot_spacing.y * 0.92)
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1.0, 0.88, 0.18, 0.38)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box_ring.material = ring_mat
	selection_ring = MeshInstance3D.new()
	selection_ring.mesh = box_ring
	selection_ring.visible = false
	add_child(selection_ring)

func _build_floating_prompt() -> void:
	prompt_label = Label3D.new()
	prompt_label.font_size = 36
	prompt_label.outline_size = 8
	prompt_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	prompt_label.visible = false
	add_child(prompt_label)

func _process(delta: float) -> void:
	# Smooth Wet <-> Dry Shader Transition
	for i in range(slots.size()):
		var s: Dictionary = slots[i]
		var cur_w: float = float(s["wetness"])
		var tgt_w: float = float(s["target_wetness"])
		if not is_equal_approx(cur_w, tgt_w):
			cur_w = move_toward(cur_w, tgt_w, delta * 1.8)
			s["wetness"] = cur_w
			var smat: ShaderMaterial = s["soil_shader_mat"]
			smat.set_shader_parameter("wetness", cur_w)

	if player_inside:
		targeted_slot_idx = _get_aimed_slot_index(player_inside)
		if targeted_slot_idx != -1:
			var holder: Node3D = slots[targeted_slot_idx]["holder"]
			if selection_ring:
				selection_ring.visible = true
				selection_ring.global_position = holder.global_position + Vector3(0.0, 0.01, 0.0)
			if prompt_label:
				prompt_label.visible = true
				prompt_label.global_position = holder.global_position + Vector3(0.0, 1.25, 0.0)
				_update_prompt_text(targeted_slot_idx)
		else:
			if selection_ring: selection_ring.visible = false
			if prompt_label: prompt_label.visible = false

func _get_equipped_crop_from_player(player: Node) -> CropData:
	if player == null or not player.has_method("get_selected_seed_id"):
		return null
	var equipped_id: String = str(player.get_selected_seed_id())
	if equipped_id == "":
		return null
	if not player.has_item(equipped_id, 1):
		return null

	for c in available_crops:
		if c != null and c.seed_item_id == equipped_id:
			return c
	return null

func _update_prompt_text(idx: int) -> void:
	var s: Dictionary = slots[idx]
	var c_data: CropData = s["crop"]
	var st_num: int = int(s["stage"])
	var slot_num: int = idx + 1

	if not bool(s["tilled"]):
		prompt_label.modulate = Color(1.0, 0.72, 0.25)
		prompt_label.text = "Plot #%d: [KODALI + HAND] Till Soil" % slot_num
	elif st_num == 0:
		var equipped_crop := _get_equipped_crop_from_player(player_inside)
		if equipped_crop != null:
			var cnt: int = int(player_inside.get_item_count(equipped_crop.seed_item_id))
			prompt_label.modulate = Color(0.45, 1.0, 0.45)
			prompt_label.text = "Plot #%d: [SEED + HAND] Plant %s (Equipped: %d)" % [slot_num, equipped_crop.crop_name, cnt]
		else:
			prompt_label.modulate = Color(1.0, 0.35, 0.35)
			prompt_label.text = "Plot #%d: Pehle Bag se Seed EQUIP karein!" % slot_num
	elif st_num < 4 and c_data != null:
		if not bool(s["watered_today"]):
			prompt_label.modulate = Color(0.35, 0.85, 1.0)
			prompt_label.text = "Plot #%d (%s): [BUCKET + HAND] Stage %d/4 ko Paani Dein" % [slot_num, c_data.crop_name, st_num]
		else:
			prompt_label.modulate = Color(0.65, 1.0, 0.65)
			prompt_label.text = "Plot #%d (%s): Stage %d/4 Watered (Kal Stage %d hoga)" % [slot_num, c_data.crop_name, st_num, st_num + 1]
	elif c_data != null:
		prompt_label.modulate = Color(1.0, 0.90, 0.25)
		prompt_label.text = "Plot #%d: [HAND] Harvest %s!" % [slot_num, c_data.harvest_display_name]

func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		player_inside = body

func _on_body_exited(body: Node3D) -> void:
	if body == player_inside:
		player_inside = null
		targeted_slot_idx = -1
		if selection_ring: selection_ring.visible = false
		if prompt_label: prompt_label.visible = false

func _get_indices_in_aoe(center_idx: int, radius: int) -> Array[int]:
	var result: Array[int] = [center_idx]
	if radius <= 0 or center_idx < 0 or center_idx >= slots.size():
		return result
	var cr: int = int(slots[center_idx]["row"])
	var cc: int = int(slots[center_idx]["col"])
	for i in range(slots.size()):
		if i == center_idx:
			continue
		var r: int = int(slots[i]["row"])
		var c: int = int(slots[i]["col"])
		if abs(r - cr) <= radius and abs(c - cc) <= radius:
			result.append(i)
	return result

func _on_player_interact() -> void:
	if player_inside == null or targeted_slot_idx == -1:
		return

	var idx: int = targeted_slot_idx
	var s: Dictionary = slots[idx]
	var c_data: CropData = s["crop"]
	var tool_id: String = player_inside.get_active_tool_id() if player_inside.has_method("get_active_tool_id") else "kodali"

	# 1. Harvest Stage 4 -> Saves directly to Player Bag Inventory
	if int(s["stage"]) == 4 and c_data != null:
		if player_inside.has_method("add_item"):
			player_inside.add_item(c_data.harvest_item_id, c_data.harvest_display_name, c_data.harvest_yield, c_data.harvest_badge_color, false)
		if player_inside.has_method("show_notification"):
			player_inside.show_notification("Plot #%d se +%d %s harvest hokar Bag mein save hua!" % [idx + 1, c_data.harvest_yield, c_data.harvest_display_name])
		_set_slot_stage(idx, 0)
		s["crop"] = null
		s["tilled"] = false
		s["watered_today"] = false
		s["target_wetness"] = 0.0
		s["timer"] = 0.0
		var flat_plot: MeshInstance3D = s["mound"]
		var smat: ShaderMaterial = s["soil_shader_mat"]
		flat_plot.scale.y = 1.0
		smat.set_shader_parameter("is_tilled", 0.0)
		crop_harvested.emit(idx, c_data.crop_name, c_data.harvest_yield)
		_trigger_auto_save()
		return

	# 2. Till Soil with Kodali
	if not bool(s["tilled"]):
		if tool_id != "kodali":
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Bina Kodali ke seed nahi lagega! Pehle KODALI se mitti rota karein.")
			return
		var aoe: int = int(player_inside.get_kodali_aoe_radius()) if player_inside.has_method("get_kodali_aoe_radius") else 0
		var targets := _get_indices_in_aoe(idx, aoe)
		var tilled_count: int = 0
		for t_idx in targets:
			var ts: Dictionary = slots[t_idx]
			if not bool(ts["tilled"]):
				ts["tilled"] = true
				var f_node: MeshInstance3D = ts["mound"]
				var t_smat: ShaderMaterial = ts["soil_shader_mat"]
				f_node.scale.y = 1.8
				t_smat.set_shader_parameter("is_tilled", 1.0)
				if _is_raining_or_storming():
					ts["watered_today"] = true
					ts["target_wetness"] = 1.0
				crop_tilled.emit(t_idx)
				tilled_count += 1
		if player_inside.has_method("show_notification"):
			if tilled_count > 1:
				player_inside.show_notification("%d Plots ek saath Rota ho gaye! Ab Seed lagayein." % tilled_count)
			else:
				player_inside.show_notification("Plot #%d Rota ho gaya! Ab Seed lagayein." % (idx + 1))
		_trigger_auto_save()
		return

	# 3. Plant Equipped Crop Seed (Starts at Stage 1 -> Needs Water)
	if int(s["stage"]) == 0:
		if tool_id != "seed":
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Seed lagane ke liye SEED select karein!")
			return

		var chosen_crop := _get_equipped_crop_from_player(player_inside)
		if chosen_crop == null:
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Koi Seed EQUIP nahi hai! Pehle BAG khol kar Seed EQUIP karein.")
			return

		if player_inside.consume_item(chosen_crop.seed_item_id, 1):
			s["crop"] = chosen_crop
			_set_slot_stage(idx, 1)
			s["timer"] = 0.0
			if _is_raining_or_storming():
				s["watered_today"] = true
				s["target_wetness"] = 1.0
			else:
				s["watered_today"] = false
				s["target_wetness"] = 0.0
			crop_planted.emit(idx, chosen_crop.crop_name)
			if player_inside.has_method("show_notification"):
				if bool(s["watered_today"]):
					player_inside.show_notification("Plot #%d mein %s (Stage 1) lag gaya! Barish se paani mil gaya." % [idx + 1, chosen_crop.crop_name])
				else:
					player_inside.show_notification("Plot #%d mein %s (Stage 1) lag gaya! Ab paani dalein." % [idx + 1, chosen_crop.crop_name])
			_trigger_auto_save()
		return

	# 4. Water Plant on Stage 1, Stage 2, and Stage 3 (Required for Next Day Growth)
	if int(s["stage"]) >= 1 and int(s["stage"]) < 4:
		if tool_id != "bucket":
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Paani dalne ke liye BUCKET select karein!")
			return
		if bool(s["watered_today"]):
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Stage %d ko aaj paani de diya hai! Kal agla stage hoga." % int(s["stage"]))
			return
		if player_inside.has_method("use_bucket_water") and player_inside.use_bucket_water():
			var w_aoe: int = int(player_inside.get_bucket_aoe_radius()) if player_inside.has_method("get_bucket_aoe_radius") else 0
			var w_targets := _get_indices_in_aoe(idx, w_aoe)
			var w_cnt: int = 0
			for wt_idx in w_targets:
				var ws: Dictionary = slots[wt_idx]
				if bool(ws["tilled"]) and not bool(ws["watered_today"]):
					ws["watered_today"] = true
					ws["target_wetness"] = 1.0
					w_cnt += 1
			if player_inside.has_method("show_notification"):
				if w_cnt > 1:
					player_inside.show_notification("%d Plots ko paani de diya! Kal agla stage banega." % w_cnt)
				else:
					player_inside.show_notification("Plot #%d (Stage %d) ko paani de diya! Kal Stage %d banega." % [idx + 1, int(s["stage"]), int(s["stage"]) + 1])
			_trigger_auto_save()
		else:
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Balti khali hai! Nadi (River) par jakar balti bharein.")

func _trigger_auto_save() -> void:
	var sm := get_node_or_null("/root/SaveManager")
	if sm:
		sm.save_full_game(sm.active_slot, true)

func _get_aimed_slot_index(player: Node3D) -> int:
	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var best_idx: int = -1
	var best_score: float = 999.0
	for i in range(slots.size()):
		var holder: Node3D = slots[i]["holder"]
		var to_slot := holder.global_position - player.global_position
		to_slot.y = 0.0
		var dist: float = to_slot.length()
		if dist > 2.5: continue
		var dir_dot: float = forward.dot(to_slot.normalized()) if dist > 0.05 else 1.0
		if dir_dot < 0.25: continue
		var score: float = dist * (1.6 - dir_dot)
		if score < best_score:
			best_score = score
			best_idx = i
	return best_idx

func _set_slot_stage(idx: int, new_stage: int) -> void:
	slots[idx]["stage"] = new_stage
	var holder: Node3D = slots[idx]["holder"]
	for child in holder.get_children():
		child.queue_free()
	if new_stage == 0:
		return

	var c_data: CropData = slots[idx]["crop"]
	var chosen_scene: PackedScene = null
	var sc: float = 1.0
	if c_data != null:
		var list: Array[PackedScene] = [c_data.stage_1_model, c_data.stage_2_model, c_data.stage_3_model, c_data.stage_4_model]
		chosen_scene = list[new_stage - 1]
		sc = c_data.model_scale

	if chosen_scene != null:
		var inst := chosen_scene.instantiate()
		if inst is Node3D:
			inst.scale = Vector3.ONE * sc
			inst.rotation.y = float(idx) * 1.1
		holder.add_child(inst)
	else:
		var m_inst := MeshInstance3D.new()
		m_inst.mesh = fallback_stage_meshes[new_stage - 1]
		m_inst.rotation.y = float(idx) * 0.9
		holder.add_child(m_inst)

func _build_fallback_stage_meshes() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for stage in range(1, 5):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var h: float = 0.20 * stage
		var r: float = 0.055 * stage
		for b in range(3):
			var ang: float = b * (TAU / 3.0)
			var rot := Basis(Vector3.UP, ang)
			st.set_color(COL_STEM_GRN if stage < 3 else COL_LEAF_GRN)
			st.add_vertex(rot * Vector3(-r, 0.0, 0.0))
			st.add_vertex(rot * Vector3(r, 0.0, 0.0))
			st.add_vertex(rot * Vector3(0.0, h, 0.03 * stage))
		if stage == 4:
			var f_col := Color(0.95, 0.22, 0.18)
			var fh := h * 0.65
			for f in range(3):
				var fa: float = f * (TAU / 3.0) + 0.5
				var fp := Vector3(cos(fa) * 0.09, fh, sin(fa) * 0.09)
				st.set_color(f_col)
				st.add_vertex(fp + Vector3(-0.04, 0.0, 0.0))
				st.add_vertex(fp + Vector3(0.04, 0.0, 0.0))
				st.add_vertex(fp + Vector3(0.0, 0.07, 0.0))
		st.generate_normals()
		var m := st.commit()
		m.surface_set_material(0, mat)
		fallback_stage_meshes.append(m)
