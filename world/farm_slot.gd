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
const COL_SOIL_UNTILLED := Color(0.44, 0.34, 0.20)
const COL_SOIL_TILLED   := Color(0.30, 0.17, 0.07)
const COL_SOIL_WATERED  := Color(0.14, 0.08, 0.03)
const COL_STEM_GRN      := Color(0.14, 0.46, 0.10)
const COL_LEAF_GRN      := Color(0.20, 0.64, 0.13)

# Slot dict: { "tilled": bool, "crop": CropData, "stage": int, "timer": float, "watered_today": bool, "holder": Node3D, "mound": MeshInstance3D, "mound_mat": StandardMaterial3D }
var slots: Array[Dictionary] = []
var player_inside: Node = null
var targeted_slot_idx: int = -1
var selection_ring: MeshInstance3D
var prompt_label: Label3D
var fallback_stage_meshes: Array[Mesh] = []

func _ready() -> void:
	var total_w := cols * plot_spacing.x + 0.8
	var total_d := rows * plot_spacing.y + 0.8

	var col_shape := get_node_or_null("CollisionShape3D")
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

	var dn := get_tree().get_first_node_in_group("day_night_system")
	if dn and dn.has_signal("new_day_started"):
		if not dn.new_day_started.is_connected(_on_new_day_started):
			dn.new_day_started.connect(_on_new_day_started)

func _on_new_day_started(_day_num: int) -> void:
	for s in slots:
		if s["stage"] >= 1 and s["stage"] < 4:
			s["watered_today"] = false
			s["mound_mat"].albedo_color = COL_SOIL_TILLED

# ==========================================================
# 1. 3D FARM WOODEN FRAME, SOIL MOUNDS & SELECTION RING
# ==========================================================
func _build_farm_bed_visuals(total_w: float, total_d: float) -> void:
	var wood_mat := StandardMaterial3D.new()
	wood_mat.albedo_color = COL_WOOD_BORDER
	wood_mat.roughness = 0.85

	var soil_base_mat := StandardMaterial3D.new()
	soil_base_mat.albedo_color = COL_SOIL_UNTILLED
	soil_base_mat.roughness = 0.96

	var bed := MeshInstance3D.new()
	var bed_mesh := BoxMesh.new()
	bed_mesh.size = Vector3(total_w - 0.2, 0.14, total_d - 0.2)
	bed_mesh.material = soil_base_mat
	bed.mesh = bed_mesh
	bed.position = Vector3(0.0, 0.07, 0.0)
	add_child(bed)

	var beams := [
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

	var start_x := -((cols - 1) * plot_spacing.x) * 0.5
	var start_z := -((rows - 1) * plot_spacing.y) * 0.5

	for r in range(rows):
		for c in range(cols):
			var pos := Vector3(start_x + c * plot_spacing.x, 0.14, start_z + r * plot_spacing.y)

			var mound_mat := StandardMaterial3D.new()
			mound_mat.albedo_color = COL_SOIL_UNTILLED
			mound_mat.roughness = 0.94

			var mound := MeshInstance3D.new()
			var mound_mesh := CylinderMesh.new()
			mound_mesh.top_radius = 0.36; mound_mesh.bottom_radius = 0.48
			mound_mesh.height = 0.04; mound_mesh.radial_segments = 8
			mound_mesh.material = mound_mat
			mound.mesh = mound_mesh
			mound.position = pos + Vector3(0.0, 0.02, 0.0)
			add_child(mound)

			var plant_holder := Node3D.new()
			plant_holder.position = pos + Vector3(0.0, 0.06, 0.0)
			add_child(plant_holder)

			slots.append({
				"tilled": false,
				"crop": null,
				"stage": 0,
				"timer": 0.0,
				"watered_today": false,
				"holder": plant_holder,
				"mound": mound,
				"mound_mat": mound_mat
			})

func _build_selection_ring() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.46; torus.outer_radius = 0.53
	torus.rings = 18; torus.ring_segments = 6
	var ring_mat := StandardMaterial3D.new()
	ring_mat.albedo_color = Color(1.0, 0.88, 0.18)
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	torus.material = ring_mat
	selection_ring = MeshInstance3D.new()
	selection_ring.mesh = torus
	selection_ring.visible = false
	add_child(selection_ring)

func _build_floating_prompt() -> void:
	prompt_label = Label3D.new()
	prompt_label.font_size = 36
	prompt_label.outline_size = 8
	prompt_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	prompt_label.visible = false
	add_child(prompt_label)

# ==========================================================
# 2. PER-CROP GROWTH TIMER & MULTI-CROP PLANTING
# ==========================================================
func _process(delta: float) -> void:
	for i in range(slots.size()):
		var s: Dictionary = slots[i]
		var c_data: CropData = s["crop"]
		if c_data != null and s["stage"] >= 1 and s["stage"] < 4 and s["watered_today"]:
			s["timer"] += delta
			if s["timer"] >= c_data.seconds_per_stage:
				s["timer"] = 0.0
				_set_slot_stage(i, s["stage"] + 1)

	if player_inside:
		targeted_slot_idx = _get_aimed_slot_index(player_inside)
		if targeted_slot_idx != -1:
			var holder: Node3D = slots[targeted_slot_idx]["holder"]
			if selection_ring:
				selection_ring.visible = true
				selection_ring.global_position = holder.global_position + Vector3(0.0, 0.02, 0.0)
				selection_ring.rotate_y(delta * 2.2)
			if prompt_label:
				prompt_label.visible = true
				prompt_label.global_position = holder.global_position + Vector3(0.0, 1.25, 0.0)
				_update_prompt_text(targeted_slot_idx)
		else:
			if selection_ring: selection_ring.visible = false
			if prompt_label: prompt_label.visible = false

func _find_matching_seed_in_bag(player: Node) -> CropData:
	# Check if player selected a specific seed in Bag, OR find first available seed from available_crops
	var selected_id: String = player.get_selected_seed_id() if player.has_method("get_selected_seed_id") else ""
	if selected_id != "":
		for c in available_crops:
			if c != null and c.seed_item_id == selected_id and player.has_item(c.seed_item_id, 1):
				return c

	for c in available_crops:
		if c != null and player.has_method("has_item") and player.has_item(c.seed_item_id, 1):
			return c
	return null

func _update_prompt_text(idx: int) -> void:
	var s: Dictionary = slots[idx]
	var c_data: CropData = s["crop"]
	var st_num: int = s["stage"]
	var slot_num := idx + 1

	if not s["tilled"]:
		prompt_label.modulate = Color(1.0, 0.72, 0.25)
		prompt_label.text = "Plot #%d: [KODALI + HAND] Till Soil" % slot_num
	elif st_num == 0:
		var ready_crop := _find_matching_seed_in_bag(player_inside)
		if ready_crop != null:
			var cnt := int(player_inside.get_item_count(ready_crop.seed_item_id))
			prompt_label.modulate = Color(0.45, 1.0, 0.45)
			prompt_label.text = "Plot #%d: [SEED + HAND] Plant %s (Bag: %d)" % [slot_num, ready_crop.crop_name, cnt]
		else:
			prompt_label.modulate = Color(1.0, 0.35, 0.35)
			prompt_label.text = "Plot #%d: Bag mein koi Seed nahi hai!" % slot_num
	elif st_num < 4 and c_data != null:
		if not s["watered_today"]:
			prompt_label.modulate = Color(0.35, 0.85, 1.0)
			prompt_label.text = "Plot #%d (%s): [BUCKET + HAND] Water Plant (%d/4)" % [slot_num, c_data.crop_name, st_num]
		else:
			var rem := int(ceil(c_data.seconds_per_stage - s["timer"]))
			prompt_label.modulate = Color(0.65, 1.0, 0.65)
			prompt_label.text = "Plot #%d (%s): Stage %d/4 (%ds)" % [slot_num, c_data.crop_name, st_num, rem]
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

func _on_player_interact() -> void:
	if player_inside == null or targeted_slot_idx == -1:
		return

	var idx := targeted_slot_idx
	var s: Dictionary = slots[idx]
	var c_data: CropData = s["crop"]
	var tool_id: String = player_inside.get_active_tool_id() if player_inside.has_method("get_active_tool_id") else "kodali"

	# 1. Harvest Stage 4
	if s["stage"] == 4 and c_data != null:
		if player_inside.has_method("add_item"):
			player_inside.add_item(c_data.harvest_item_id, c_data.harvest_display_name, c_data.harvest_yield, c_data.harvest_badge_color)
		if player_inside.has_method("show_notification"):
			player_inside.show_notification("Plot #%d se +%d %s harvest kiya!" % [idx + 1, c_data.harvest_yield, c_data.harvest_display_name])
		_set_slot_stage(idx, 0)
		s["crop"] = null
		s["tilled"] = false
		s["watered_today"] = false
		s["timer"] = 0.0
		s["mound"].scale.y = 1.0
		s["mound_mat"].albedo_color = COL_SOIL_UNTILLED
		crop_harvested.emit(idx, c_data.crop_name, c_data.harvest_yield)
		return

	# 2. Till Soil with Kodali
	if not s["tilled"]:
		if tool_id != "kodali":
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Bina Kodali ke seed nahi lagega! Pehle KODALI se mitti rota karein.")
			return
		s["tilled"] = true
		s["mound"].scale.y = 2.4
		s["mound_mat"].albedo_color = COL_SOIL_TILLED
		crop_tilled.emit(idx)
		if player_inside.has_method("show_notification"):
			player_inside.show_notification("Plot #%d Rota ho gaya! Ab Seed lagayein." % (idx + 1))
		return

	# 3. Plant Selected Crop Seed (Tomato, Watermelon, etc.)
	if s["stage"] == 0:
		if tool_id != "seed":
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Hotbar se SEED select karein!")
			return
		var chosen_crop := _find_matching_seed_in_bag(player_inside)
		if chosen_crop != null and player_inside.consume_item(chosen_crop.seed_item_id, 1):
			s["crop"] = chosen_crop
			_set_slot_stage(idx, 1)
			s["timer"] = 0.0
			s["watered_today"] = false
			crop_planted.emit(idx, chosen_crop.crop_name)
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Plot #%d mein %s lag gaya! Ab paani dalein." % [idx + 1, chosen_crop.crop_name])
		else:
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Bag mein koi Seed nahi hai! Seed Shop se kharidein.")
		return

	# 4. Water Plant with Bucket
	if s["stage"] >= 1 and s["stage"] < 4:
		if tool_id != "bucket":
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Paani dalne ke liye BUCKET select karein!")
			return
		if s["watered_today"]:
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Aaj ka paani pehle hi dal chuke hain!")
			return
		if player_inside.has_method("use_bucket_water") and player_inside.use_bucket_water():
			s["watered_today"] = true
			s["mound_mat"].albedo_color = COL_SOIL_WATERED
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Plot #%d ko paani de diya!" % (idx + 1))
		else:
			if player_inside.has_method("show_notification"):
				player_inside.show_notification("Balti khali hai! Nadi (River) par jakar balti bharein.")

func _get_aimed_slot_index(player: Node3D) -> int:
	var forward := -player.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var best_idx := -1
	var best_score := 999.0
	for i in range(slots.size()):
		var holder: Node3D = slots[i]["holder"]
		var to_slot := holder.global_position - player.global_position
		to_slot.y = 0.0
		var dist := to_slot.length()
		if dist > 2.5: continue
		var dir_dot := forward.dot(to_slot.normalized()) if dist > 0.05 else 1.0
		if dir_dot < 0.25: continue
		var score := dist * (1.6 - dir_dot)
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
	var sc := 1.0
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
		holder.add_child(m_inst)

func _build_fallback_stage_meshes() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	for stage in range(1, 5):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var h := 0.18 * stage
		var r := 0.04 * stage
		st.set_color(COL_LEAF_GRN)
		st.add_vertex(Vector3(-r, 0, 0)); st.add_vertex(Vector3(r, 0, 0)); st.add_vertex(Vector3(0, h, 0))
		st.generate_normals()
		var m := st.commit()
		m.surface_set_material(0, mat)
		fallback_stage_meshes.append(m)
