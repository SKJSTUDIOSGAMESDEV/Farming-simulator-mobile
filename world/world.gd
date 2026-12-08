@tool
extends Node3D

@export_group("Map Settings")
@export var map_size: float = 240.0
@export var grid_resolution: int = 76              # 60 FPS optimized grid (smooth & fast on Android)
@export var add_road_lights: bool = true
@export var add_grass_tufts: bool = true
@export var generate_collision: bool = true

@export_group("Light Baking & Mobile Optimization")
@export var setup_lightmap_gi: bool = true         # LightmapGI node banayega baking ke liye
@export var baked_sun_direction: Vector3 = Vector3(-0.55, -0.72, -0.42) # Baked sunlight angle
@export var grass_instance_count: int = 600        # 1 single draw call mein fast grass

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

# Night Street Light References
var shared_bulb_mat: ShaderMaterial = null
var street_omni_lights: Array[OmniLight3D] = []
var night_lights_on: bool = false
var day_night_ref: Node = null

func _ready() -> void:
	# Runtime par mobile FPS & resolution tuning
	if not Engine.is_editor_hint():
		Engine.max_fps = 60
		get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		get_viewport().scaling_3d_scale = 0.75

	_clear_generated_children()
	setup_environment_and_sun()
	generate_terrain_mesh()
	generate_river_water_shader()
	generate_wooden_bridge()
	if add_road_lights:
		generate_road_lights_and_posts()
	if add_grass_tufts:
		generate_instanced_grass()
	if generate_collision and not Engine.is_editor_hint():
		generate_map_boundary_walls()
	if setup_lightmap_gi:
		setup_baked_lightmap_node()

	if not Engine.is_editor_hint():
		call_deferred("_connect_day_night_lights")

func _connect_day_night_lights() -> void:
	day_night_ref = get_tree().get_first_node_in_group("day_night_system")
	if day_night_ref and "time_of_day" in day_night_ref:
		var hr: float = day_night_ref.time_of_day
		night_lights_on = (hr >= 18.5 or hr < 6.0)
		_apply_night_light_state(night_lights_on)

func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or day_night_ref == null or not ("time_of_day" in day_night_ref):
		return

	var hr: float = day_night_ref.time_of_day
	# Shaam 6:30 PM (18.5) se Subah 6:00 AM (6.0) tak Raat = Street Lights ON!
	var should_be_on := (hr >= 18.5 or hr < 6.0)
	if should_be_on != night_lights_on:
		night_lights_on = should_be_on
		_apply_night_light_state(night_lights_on)

func _apply_night_light_state(is_night: bool) -> void:
	if shared_bulb_mat != null:
		shared_bulb_mat.set_shader_parameter("is_night", 1.0 if is_night else 0.0)
	for l in street_omni_lights:
		if is_instance_valid(l):
			l.visible = is_night

func _clear_generated_children() -> void:
	var names := [
		"WorldEnvironment", "SunLight", "ValleyTerrain", "ValleyRiverWater",
		"RiverWoodenBridge", "RoadsideStreetLights", "ValleyGrassMultiMesh",
		"MapBoundaryWalls", "WorldLightmapGI"
	]
	for n in names:
		var existing := get_node_or_null(n)
		if existing:
			remove_child(existing)
			existing.queue_free()

# ==========================================================
# 1. SKY, FOG & BAKED-READY DIRECTIONAL SUN (ZERO SHADOW LAG)
# ==========================================================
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
	# Static bake mode: Editor mein bake hoga, live game mein 0 runtime shadow cost!
	sun.light_bake_mode = Light3D.BAKE_STATIC
	sun.shadow_enabled = false
	add_child(sun)

# ==========================================================
# 2. LIGHTMAP GI NODE (FIXED 2048 MINIMUM SIZE IN GODOT 4)
# ==========================================================
func setup_baked_lightmap_node() -> void:
	var lm := LightmapGI.new()
	lm.name = "WorldLightmapGI"
	lm.quality = LightmapGI.BAKE_QUALITY_LOW      # Low-end Android (2GB-3GB RAM) ke liye fast & lightweight
	lm.bounces = 1
	lm.use_denoiser = true
	lm.directional = false                        # VRAM bachane ke liye non-directional lightmap
	lm.max_texture_size = 2048                    # Fixed: Minimum allowed value in Godot 4 is 2048
	add_child(lm)

# ==========================================================
# 3. ROAD, RIVER & TERRAIN HEIGHT MATH
# ==========================================================
func ns_road_x(z: float) -> float:
	return sin(z * 0.035) * 4.2

func ew_road_z(x: float) -> float:
	return -14.0 + cos(x * 0.03) * 3.0

func river_z_at(x: float) -> float:
	return -44.0 + sin(x * 0.04) * 7.5 - (x * 0.08)

func get_road_dist(x: float, z: float) -> float:
	var d_ns := absf(x - ns_road_x(z))
	var d_ew := absf(z - ew_road_z(x)) if x <= 52.0 else 999.0
	var d_loop_e := absf(x - 32.0) if (z >= -14.0 and z <= 34.0) else 999.0
	var d_loop_n := absf(z - 34.0) if (x >= 0.0 and x <= 32.0) else 999.0
	var d_west_n := absf(z - 20.0) if (x >= -36.0 and x <= 0.0) else 999.0
	var d_west_s := absf(x + 36.0) if (z >= -14.0 and z <= 20.0) else 999.0
	return minf(minf(minf(d_ns, d_ew), minf(d_loop_e, d_loop_n)), minf(d_west_n, d_west_s))

func get_river_dist(x: float, z: float) -> float:
	return absf(z - river_z_at(x))

func sample_terrain(x: float, z: float) -> Dictionary:
	var r_oval := Vector2(x * 0.94, z * 0.94).length()
	var road_d := get_road_dist(x, z)
	var river_d := get_river_dist(x, z)
	var y := 0.0

	if r_oval <= 64.0:
		y = 0.0
		if road_d > 5.0 and river_d > 6.5:
			y = (sin(x * 0.10) * cos(z * 0.10)) * 0.12
	else:
		var t := (r_oval - 64.0) / 56.0
		var pass_factor := 1.0
		if absf(x - ns_road_x(z)) < 9.5 and absf(z) > 55.0:
			pass_factor = 0.14
		elif absf(z - ew_road_z(x)) < 9.5 and x < -55.0:
			pass_factor = 0.14

		var ridge1 := absf(sin(x * 0.055 + z * 0.035))
		var ridge2 := absf(cos(x * 0.045 - z * 0.060))
		var peak_noise := 0.55 + 0.45 * (ridge1 * 0.6 + ridge2 * 0.4)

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

	var col := COL_GRASS_VALLEY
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

# ==========================================================
# 4. TERRAIN MESH WITH PRE-BAKED SUN SHADING, AO & UV2 LIGHTMAP
# ==========================================================
func generate_terrain_mesh() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var half := map_size * 0.5
	var step := map_size / float(grid_resolution)
	var sun_dir := -baked_sun_direction.normalized()

	var pts: Array = []
	for iz in range(grid_resolution + 1):
		var row: Array = []
		var z := -half + iz * step
		for ix in range(grid_resolution + 1):
			var x := -half + ix * step
			var info := sample_terrain(x, z)
			row.append(Vector3(x, info["y"], z))
		pts.append(row)

	var col_faces := PackedVector3Array()
	var do_col := generate_collision and not Engine.is_editor_hint()
	if do_col:
		col_faces.resize(grid_resolution * grid_resolution * 6)
	var face_idx := 0

	for iz in range(grid_resolution):
		for ix in range(grid_resolution):
			var v00: Vector3 = pts[iz][ix]
			var v10: Vector3 = pts[iz][ix + 1]
			var v11: Vector3 = pts[iz + 1][ix + 1]
			var v01: Vector3 = pts[iz + 1][ix]

			var cx := (v00.x + v11.x) * 0.5
			var cz := (v00.z + v11.z) * 0.5
			var f_info := sample_terrain(cx, cz)
			var base_c: Color = f_info["col"]

			var n1 := (v11 - v00).cross(v10 - v00).normalized()
			var n2 := (v01 - v00).cross(v11 - v00).normalized()
			var avg_n := (n1 + n2).normalized()

			var sun_lit := clampf(avg_n.dot(sun_dir) * 0.55 + 0.55, 0.52, 1.18)
			var ao := 1.0
			if f_info["river_d"] < 4.5:
				ao = 0.86
			elif f_info["road_d"] > 2.4 and f_info["road_d"] < 3.6:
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

	var shader := Shader.new()
	shader.code = """
	shader_type spatial;
	render_mode diffuse_lambert, specular_disabled;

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
		ROUGHNESS = 0.92;
	}
	"""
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

# ==========================================================
# 5. INBUILT ANIMATED WATER SHADER FOR VALLEY RIVER
# ==========================================================
func generate_river_water_shader() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs := 48
	var x_start := -72.0
	var x_end := 72.0
	var step := (x_end - x_start) / float(segs)
	var half_w := 4.4

	for i in range(segs):
		var x0 := x_start + i * step
		var x1 := x_start + (i + 1) * step
		var z0 := river_z_at(x0)
		var z1 := river_z_at(x1)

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

# ==========================================================
# 6. WOODEN BRIDGE OVER RIVER (STATIC BAKED + SMOOTH COLLISION)
# ==========================================================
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

	var bz := river_z_at(0.0)
	var bx := ns_road_x(bz)
	var bridge_w := 5.4
	var bridge_l := 11.5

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
		var pz := (bz - bridge_l * 0.5) + (i + 0.5) * (bridge_l / 18.0)
		var px := ns_road_x(pz)
		var arch_y := 0.22 + sin((float(i) / 17.0) * PI) * 0.22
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

# ==========================================================
# 7. ROADSIDE STREET LIGHT KHAMBE (FIXED MODEL_MATRIX + NIGHT LIGHTS!)
# ==========================================================
func generate_road_lights_and_posts() -> void:
	street_omni_lights.clear()

	var lights_root := Node3D.new()
	lights_root.name = "RoadsideStreetLights"
	add_child(lights_root)

	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.16, 0.18, 0.20)
	pole_mat.roughness = 0.55

	# Fixed Godot 4 Shader (Uses MODEL_MATRIX instead of WORLD_MATRIX + Night Toggle)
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
		var rx := ns_road_x(float(z_step))
		var side_s := -1.0 if (abs(z_step) % 36 == 0) else 1.0
		var lx := rx + side_s * 3.2
		var info := sample_terrain(lx, float(z_step))
		if info["river_d"] > 6.5 and info["y"] < 4.5:
			light_positions.append(Vector3(lx, info["y"], float(z_step)))

	for x_step in range(-54, 45, 22):
		if abs(x_step) < 8:
			continue
		var rz := ew_road_z(float(x_step))
		var lz := rz - 3.2
		var info := sample_terrain(float(x_step), lz)
		if info["river_d"] > 6.5 and info["y"] < 4.5:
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

		# Night OmniLight3D (OFF during day for 60 FPS, ON automatically at night!)
		var omni := OmniLight3D.new()
		omni.position = Vector3(0.0, 2.72, 0.0)
		omni.light_color = Color(1.0, 0.85, 0.38)
		omni.light_energy = 2.2
		omni.omni_range = 11.5
		omni.omni_attenuation = 1.4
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

# ==========================================================
# 8. MULTIMESH 3D GRASS TUFTS (1 SINGLE DRAW CALL)
# ==========================================================
func generate_instanced_grass() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(3):
		var ang := i * 2.094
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
		var gx := rng.randf_range(-68.0, 68.0)
		var gz := rng.randf_range(-68.0, 68.0)
		var info := sample_terrain(gx, gz)
		var in_center := (gx > -26.0 and gx < 28.0 and gz > -32.0 and gz < 28.0)
		if not in_center and info["road_d"] > 4.4 and info["river_d"] > 6.2 and info["y"] >= 0.0 and info["y"] <= 3.5:
			var sc := rng.randf_range(0.85, 1.45)
			var rot := rng.randf_range(0.0, TAU)
			var t := Transform3D(Basis(Vector3.UP, rot).scaled(Vector3(sc, sc, sc)), Vector3(gx, info["y"] - 0.02, gz))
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

# ==========================================================
# 9. OUTER MAP INVISIBLE BOUNDARY WALLS
# ==========================================================
func generate_map_boundary_walls() -> void:
	var bounds := StaticBody3D.new()
	bounds.name = "MapBoundaryWalls"
	add_child(bounds)

	var half := map_size * 0.5
	var wall_h := 60.0
	var wall_t := 4.0

	var walls := [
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
