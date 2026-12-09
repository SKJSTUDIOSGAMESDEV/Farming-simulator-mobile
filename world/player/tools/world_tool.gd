extends RigidBody3D
class_name PhysicalWorldTool

@export var tool_data: ToolData
@export_group("Custom .glb / .tscn Model Override (Empty = Inbuilt Procedural Model)")
@export var custom_model_scene: PackedScene
@export var custom_model_scale: Vector3 = Vector3.ONE
@export var pickup_radius: float = 2.4

var _player_near: Node = null
var _prompt_lbl: Label3D
var _detect_area: Area3D

func _ready() -> void:
	add_to_group("physical_tools")
	mass = 2.5
	continuous_cd = true
	linear_damp = 1.5
	angular_damp = 2.0

	# 1. Agar scene mein 3D mesh child nahi hai to custom_model_scene / ToolData ya Inbuilt bana dega
	if get_child_count() == 0 or not _has_mesh_child():
		_build_visual_and_collision()
	elif not _has_collision_child():
		_build_multi_part_collision()

	# 2. Player detection ke liye Area3D banayein
	_detect_area = Area3D.new()
	_detect_area.name = "PickupZone"
	var col := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = pickup_radius
	col.shape = sph
	_detect_area.add_child(col)
	add_child(_detect_area)

	_detect_area.body_entered.connect(_on_body_entered)
	_detect_area.body_exited.connect(_on_body_exited)

	# 3. Floating Prompt
	_prompt_lbl = Label3D.new()
	_prompt_lbl.font_size = 34
	_prompt_lbl.outline_size = 6
	_prompt_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt_lbl.position = Vector3(0.0, 0.75, 0.0)
	_prompt_lbl.visible = false
	_prompt_lbl.modulate = Color(0.45, 1.0, 0.45)
	_prompt_lbl.text = "[HAND] %s Uthayein" % (tool_data.tool_name if tool_data else "Tool")
	add_child(_prompt_lbl)

func _has_mesh_child() -> bool:
	for c in get_children():
		if c is MeshInstance3D or (c is Node3D and not (c is CollisionShape3D) and not (c is Area3D) and not (c is Label3D)):
			return true
	return false

func _has_collision_child() -> bool:
	for c in get_children():
		if c is CollisionShape3D:
			return true
	return false

func _build_visual_and_collision() -> void:
	if custom_model_scene != null:
		var inst := custom_model_scene.instantiate() as Node3D
		if inst != null:
			inst.scale = custom_model_scale
			add_child(inst)
	elif tool_data != null and tool_data.hand_model_scene != null:
		var inst2 := tool_data.hand_model_scene.instantiate() as Node3D
		if inst2 != null:
			inst2.scale = tool_data.model_scale
			add_child(inst2)
	else:
		add_child(_build_inbuilt_tool_mesh())

	if not _has_collision_child():
		_build_multi_part_collision()

# Simple Multi-Bound Collision Shapes (Alag-alag parts ke liye separate simple shapes)
func _build_multi_part_collision() -> void:
	var is_bucket: bool = (tool_data != null and (tool_data.category == ToolData.ToolCategory.BUCKET or tool_data.tool_id == "bucket"))
	if is_bucket:
		# Bound 1: Bucket ka nichla base cylinder
		var base_col := CollisionShape3D.new()
		base_col.name = "BucketBaseCol"
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.14
		cyl.height = 0.25
		base_col.shape = cyl
		base_col.position = Vector3(0.0, 0.125, 0.0)
		add_child(base_col)

		# Bound 2: Bucket ka upri rim/top ring bound
		var rim_col := CollisionShape3D.new()
		rim_col.name = "BucketRimCol"
		var rim_cyl := CylinderShape3D.new()
		rim_cyl.radius = 0.17
		rim_cyl.height = 0.05
		rim_col.shape = rim_cyl
		rim_col.position = Vector3(0.0, 0.265, 0.0)
		add_child(rim_col)
	else:
		# Bound 1: Kodali ka lakdi ka handle (Cylinder)
		var handle_col := CollisionShape3D.new()
		handle_col.name = "KodaliHandleCol"
		var h_cyl := CylinderShape3D.new()
		h_cyl.radius = 0.028
		h_cyl.height = 0.85
		handle_col.shape = h_cyl
		handle_col.rotation_degrees.x = 90.0
		handle_col.position = Vector3(0.0, 0.08, 0.0)
		add_child(handle_col)

		# Bound 2: Kodali ka aage ka lohe ka blade (Box)
		var blade_col := CollisionShape3D.new()
		blade_col.name = "KodaliBladeCol"
		var b_box := BoxShape3D.new()
		b_box.size = Vector3(0.24, 0.18, 0.035)
		blade_col.shape = b_box
		blade_col.position = Vector3(0.0, 0.08, -0.40)
		add_child(blade_col)

func _build_inbuilt_tool_mesh() -> Node3D:
	var root := Node3D.new()
	var is_bucket: bool = (tool_data != null and (tool_data.category == ToolData.ToolCategory.BUCKET or tool_data.tool_id == "bucket"))
	if is_bucket:
		var body := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.16; cm.bottom_radius = 0.12; cm.height = 0.28; cm.radial_segments = 12
		var mat := StandardMaterial3D.new(); mat.albedo_color = Color(0.24, 0.56, 0.85); mat.metallic = 0.35; mat.roughness = 0.45
		cm.material = mat; body.mesh = cm; body.position.y = 0.14
		root.add_child(body)
		var rim := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.145; tm.outer_radius = 0.17; tm.rings = 14; tm.ring_segments = 6
		var rmat := StandardMaterial3D.new(); rmat.albedo_color = Color(0.75, 0.78, 0.82); rmat.metallic = 0.6
		tm.material = rmat; rim.mesh = tm; rim.position.y = 0.28
		root.add_child(rim)
	else:
		var handle := MeshInstance3D.new()
		var hm := CylinderMesh.new()
		hm.top_radius = 0.022; hm.bottom_radius = 0.025; hm.height = 0.85; hm.radial_segments = 8
		var wmat := StandardMaterial3D.new(); wmat.albedo_color = Color(0.58, 0.34, 0.14); wmat.roughness = 0.85
		hm.material = wmat; handle.mesh = hm; handle.rotation_degrees.x = 90.0; handle.position.y = 0.08
		root.add_child(handle)
		var blade := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.24, 0.18, 0.02)
		var smat := StandardMaterial3D.new(); smat.albedo_color = Color(0.45, 0.48, 0.52); smat.metallic = 0.65; smat.roughness = 0.4
		bm.material = smat; blade.mesh = bm; blade.position = Vector3(0.0, 0.08, -0.40)
		root.add_child(blade)
	return root

func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") and visible:
		_player_near = body
		if body.has_signal("interact_pressed") and not body.interact_pressed.is_connected(_on_pickup_pressed):
			body.interact_pressed.connect(_on_pickup_pressed)
		_prompt_lbl.visible = true

func _on_body_exited(body: Node3D) -> void:
	if body == _player_near:
		if body.has_signal("interact_pressed") and body.interact_pressed.is_connected(_on_pickup_pressed):
			body.interact_pressed.disconnect(_on_pickup_pressed)
		_player_near = null
		_prompt_lbl.visible = false

func _on_pickup_pressed() -> void:
	if not visible or _player_near == null or tool_data == null:
		return

	if _player_near.has_method("pickup_physical_tool"):
		if _player_near.pickup_physical_tool(self):
			_prompt_lbl.visible = false

func place_at_world_transform(target_tf: Transform3D, throw_impulse: Vector3 = Vector3.ZERO) -> void:
	global_transform = target_tf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	visible = true
	freeze = false
	if throw_impulse != Vector3.ZERO:
		apply_central_impulse(throw_impulse)
