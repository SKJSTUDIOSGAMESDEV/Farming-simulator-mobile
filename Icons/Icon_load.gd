extends Node

# Cache: item_id -> ImageTexture (Ek baar 128x128 off-screen render hoga, phir hamesha 0 lag)
var _icon_cache: Dictionary = {}
var _pending_callbacks: Dictionary = {}
var _is_rendering: bool = false

var _viewport: SubViewport
var _holder: Node3D
var _cam: Camera3D


func _ready() -> void:
	_setup_offscreen_studio()


func _setup_offscreen_studio() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "IconStudioViewport"
	_viewport.size = Vector2i(128, 128)
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.92, 0.92, 0.92)
	env.ambient_light_energy = 1.3
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35.0, 35.0, 0.0)
	light.light_energy = 1.45
	light.shadow_enabled = false
	_viewport.add_child(light)

	_cam = Camera3D.new()
	_cam.fov = 34.0
	_cam.position = Vector3(0.0, 0.12, 1.45)
	_cam.look_at(Vector3.ZERO, Vector3.UP)
	_viewport.add_child(_cam)

	_holder = Node3D.new()
	_holder.name = "IconModelHolder"
	_viewport.add_child(_holder)


func apply_model_icon(item_id: String, scene: PackedScene, target_rect: TextureRect, fallback_lbl: Label = null) -> void:
	if target_rect == null or scene == null:
		return

	if _icon_cache.has(item_id):
		target_rect.texture = _icon_cache[item_id]
		target_rect.visible = true
		if fallback_lbl:
			fallback_lbl.visible = false
		return

	if not _pending_callbacks.has(item_id):
		_pending_callbacks[item_id] = []
	_pending_callbacks[item_id].append({
		"scene": scene,
		"rect": target_rect,
		"lbl": fallback_lbl
	})

	if not _is_rendering:
		_process_render_queue()


func _process_render_queue() -> void:
	_is_rendering = true
	while not _pending_callbacks.is_empty():
		var next_id: String = str(_pending_callbacks.keys()[0])
		var waiters: Array = _pending_callbacks[next_id]
		_pending_callbacks.erase(next_id)

		if waiters.is_empty():
			continue

		if _icon_cache.has(next_id):
			_apply_cached_to_waiters(next_id, waiters)
			continue

		var scene: PackedScene = waiters[0]["scene"]
		if scene == null:
			continue

		for c in _holder.get_children():
			c.queue_free()

		# Pivot wrapper taaki rotation ke baad bhi object bilkul center mein rahe
		var pivot := Node3D.new()
		_holder.add_child(pivot)

		var inst := scene.instantiate() as Node3D
		if inst == null:
			pivot.queue_free()
			continue
		pivot.add_child(inst)
		inst.position = Vector3.ZERO
		inst.rotation = Vector3.ZERO
		inst.scale = Vector3.ONE

		# Exact visual bounds nikal kar object ko pivot ke (0, 0, 0) center par lao
		var aabb: AABB = _compute_local_aabb(inst, inst)
		var max_dim: float = maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
		if max_dim > 0.0001:
			var fit_scale: float = 0.80 / max_dim
			inst.scale = Vector3.ONE * fit_scale
			# Slight upward bias (+0.03) taaki bottom bilkul na kate
			inst.position = (-aabb.get_center() * fit_scale) + Vector3(0.0, 0.03, 0.0)

		pivot.rotation_degrees = Vector3(12.0, -30.0, 0.0)

		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw

		if not is_instance_valid(pivot):
			continue

		var img: Image = _viewport.get_texture().get_image()
		if img != null and not img.is_empty():
			var tex := ImageTexture.create_from_image(img)
			_icon_cache[next_id] = tex
			_apply_cached_to_waiters(next_id, waiters)

		pivot.queue_free()

	_is_rendering = false


func _apply_cached_to_waiters(item_id: String, waiters: Array) -> void:
	var tex: Texture2D = _icon_cache.get(item_id)
	if tex == null:
		return
	for w in waiters:
		var r: TextureRect = w["rect"]
		var l: Label = w["lbl"]
		if is_instance_valid(r):
			r.texture = tex
			r.visible = true
		if is_instance_valid(l):
			l.visible = false


# Root ke relative exact AABB calculate karta hai (child meshes ke transforms ke saath)
func _compute_local_aabb(node: Node, root: Node3D, parent_xform: Transform3D = Transform3D.IDENTITY) -> AABB:
	var result := AABB()
	var has_any: bool = false

	var cur_xform: Transform3D = parent_xform
	if node != root and node is Node3D:
		cur_xform = parent_xform * (node as Node3D).transform

	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			var local_box: AABB = cur_xform * mi.get_aabb()
			result = local_box
			has_any = true

	for child in node.get_children():
		var child_box: AABB = _compute_local_aabb(child, root, cur_xform)
		if child_box.size != Vector3.ZERO:
			if not has_any:
				result = child_box
				has_any = true
			else:
				result = result.merge(child_box)

	return result
