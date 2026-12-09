extends Node

const SHADER_PATH := "res://shader/graphics.gdshader"

var global_planted_mat: ShaderMaterial
var global_held_mat: ShaderMaterial

func _ready() -> void:
	var shd := load(SHADER_PATH) as Shader
	if shd == null:
		push_warning("GlobalVertexShaderManager: Shader nahi mila at " + SHADER_PATH)
		return

	# 1. Planted Crops Material (Hawa mein halka jhoomne wala)
	global_planted_mat = ShaderMaterial.new()
	global_planted_mat.shader = shd
	global_planted_mat.set_shader_parameter("wind_strength", 0.014)

	# 2. Hand-held / Ground Items Material (Bina hawa ke hilne wala)
	global_held_mat = ShaderMaterial.new()
	global_held_mat.shader = shd
	global_held_mat.set_shader_parameter("wind_strength", 0.0)

	# Scene mein pehle se maujood sabhi meshes par lagayein
	_apply_to_tree(get_tree().root)

	# Future mein spawn hone wale har naye crop/item par automatic lagayein
	get_tree().node_added.connect(_on_node_added)

func _on_node_added(node: Node) -> void:
	if node is MeshInstance3D:
		call_deferred("_check_and_apply_mesh", node)

func _apply_to_tree(root: Node) -> void:
	for child in root.get_children():
		if child is MeshInstance3D:
			_check_and_apply_mesh(child)
		_apply_to_tree(child)

func _check_and_apply_mesh(mi: MeshInstance3D) -> void:
	if mi == null or not is_instance_valid(mi) or mi.mesh == null:
		return

	# Terrain mesh ko skip karein (uske paas apna terrain shader hai)
	if mi.name == "ValleyTerrain":
		return

	# Sirf imported ArrayMesh (.glb / SurfaceTool meshes) check karein; BoxMesh/SphereMesh skip honge
	if not (mi.mesh is ArrayMesh):
		return

	var arr_mesh := mi.mesh as ArrayMesh
	var has_vertex_colors := false
	for surf_idx in range(arr_mesh.get_surface_count()):
		var fmt := arr_mesh.surface_get_format(surf_idx)
		if (fmt & Mesh.ARRAY_FORMAT_COLOR) != 0:
			has_vertex_colors = true
			break

	if not has_vertex_colors:
		return

	# Check karein ki yeh player ke haath mein hai ya zameen par laga paudha hai
	var is_in_hand := false
	var p := mi.get_parent()
	var depth := 0
	while p != null and depth < 6:
		if p.name in ["FPSHandHolder", "SeedHandHolder", "FoodHandHolder"] or p is RigidBody3D:
			is_in_hand = true
			break
		p = p.get_parent()
		depth += 1

	mi.material_override = global_held_mat if is_in_hand else global_planted_mat
