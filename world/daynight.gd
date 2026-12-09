extends Node
class_name DayNightCycle

signal new_day_started(day_number: int)
signal weather_changed(weather_name: String)

enum Weather { SUNNY, CLOUDY, RAIN, STORM }

@export_group("Day-Night Settings")
@export var full_day_duration_seconds: float = 240.0
@export var start_hour: float = 7.0
@export var auto_find_sun_and_env: bool = true

@export_group("Weather Settings")
@export var current_weather: Weather = Weather.SUNNY
@export var auto_change_weather: bool = true
@export var weather_transition_speed: float = 0.25

@export_group("60 FPS Mobile Optimization")
@export var enable_sun_shadows: bool = false  # False rakhne se 55-60 FPS milega!

var current_day: int = 1
var time_of_day: float = 7.0
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment
var sky_mat: ProceduralSkyMaterial
var rain_particles: CPUParticles3D

var _rain_intensity: float = 0.0
var _wind_strength: float = 0.22
var _lightning_timer: float = 0.0
var _lightning_flash: float = 0.0

func _ready() -> void:
	add_to_group("day_night_system")
	time_of_day = start_hour
	if auto_find_sun_and_env:
		call_deferred("_setup_world_systems")

func _setup_world_systems() -> void:
	sun_light = get_tree().root.find_child("SunLight", true, false) as DirectionalLight3D
	world_env = get_tree().root.find_child("WorldEnvironment", true, false) as WorldEnvironment

	if sun_light:
		sun_light.shadow_enabled = enable_sun_shadows

	if world_env:
		if not world_env.environment:
			world_env.environment = Environment.new()
		var env := world_env.environment
		env.background_mode = Environment.BG_SKY
		if not env.sky:
			env.sky = Sky.new()

		# Built-in ProceduralSkyMaterial = Super Fast 60 FPS on Mali-G52!
		if env.sky.sky_material is ProceduralSkyMaterial:
			sky_mat = env.sky.sky_material as ProceduralSkyMaterial
		else:
			sky_mat = ProceduralSkyMaterial.new()
			env.sky.sky_material = sky_mat

		sky_mat.sun_angle_max = 28.0
		sky_mat.sun_curve = 0.12

		# Disable expensive post-processing (Glow, SSAO, SDFGI) for max FPS
		env.glow_enabled = false
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.sdfgi_enabled = false
		env.volumetric_fog_enabled = false
		env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		env.tonemap_exposure = 0.96

		# Simple lightweight exponential fog
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		env.fog_density = 0.0035
		env.fog_sky_affect = 0.5

	_setup_rain_particles()
	_apply_weather_targets(true)
	_update_sun_and_sky()

func _setup_rain_particles() -> void:
	rain_particles = CPUParticles3D.new()
	rain_particles.name = "MobileRainParticles"
	rain_particles.amount = 110  # Lightweight count for 60 FPS
	rain_particles.lifetime = 0.80
	rain_particles.emitting = false
	rain_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain_particles.emission_box_extents = Vector3(12.0, 1.0, 12.0)
	rain_particles.direction = Vector3(0.15, -1.0, 0.05)
	rain_particles.spread = 3.0
	rain_particles.initial_velocity_min = 17.0
	rain_particles.initial_velocity_max = 22.0

	var drop_mat := StandardMaterial3D.new()
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.albedo_color = Color(0.78, 0.86, 0.98, 0.40)

	var drop_mesh := QuadMesh.new()
	drop_mesh.size = Vector2(0.025, 0.50)
	drop_mesh.material = drop_mat
	rain_particles.mesh = drop_mesh

	add_child(rain_particles)

func _process(delta: float) -> void:
	var prev_hour := time_of_day
	var hours_per_sec := 24.0 / maxf(full_day_duration_seconds, 10.0)
	time_of_day += delta * hours_per_sec

	if prev_hour < 6.0 and time_of_day >= 6.0:
		current_day += 1
		new_day_started.emit(current_day)
		if auto_change_weather:
			_pick_random_weather()

	if time_of_day >= 24.0:
		time_of_day -= 24.0

	_update_weather(delta)
	_update_sun_and_sky()

	var cam := get_viewport().get_camera_3d()
	if cam and rain_particles:
		rain_particles.global_position = cam.global_position + Vector3(0.0, 10.0, 0.0)

func set_weather(new_weather: Weather) -> void:
	if current_weather == new_weather:
		return
	current_weather = new_weather
	weather_changed.emit(Weather.keys()[current_weather])

func _pick_random_weather() -> void:
	var roll := randf()
	if roll < 0.50:
		set_weather(Weather.SUNNY)
	elif roll < 0.75:
		set_weather(Weather.CLOUDY)
	elif roll < 0.92:
		set_weather(Weather.RAIN)
	else:
		set_weather(Weather.STORM)

func _update_weather(delta: float) -> void:
	_apply_weather_targets(false, delta)

	if rain_particles:
		rain_particles.emitting = _rain_intensity > 0.15
		rain_particles.direction = Vector3(_wind_strength * 0.40, -1.0, _wind_strength * 0.15)

	if current_weather == Weather.STORM:
		_lightning_timer -= delta
		if _lightning_timer <= 0.0:
			_lightning_flash = 1.0
			_lightning_timer = randf_range(5.0, 13.0)
	_lightning_flash = maxf(_lightning_flash - delta * 4.5, 0.0)

func _apply_weather_targets(instant: bool, delta: float = 0.0) -> void:
	var target_rain := 0.0
	var target_wind := 0.22

	match current_weather:
		Weather.SUNNY:
			target_rain = 0.0
			target_wind = 0.22
		Weather.CLOUDY:
			target_rain = 0.30
			target_wind = 0.45
		Weather.RAIN:
			target_rain = 0.78
			target_wind = 0.72
		Weather.STORM:
			target_rain = 1.0
			target_wind = 1.35

	var t := 1.0 if instant else clampf(delta * weather_transition_speed, 0.0, 1.0)
	_rain_intensity = lerpf(_rain_intensity, target_rain, t)
	_wind_strength = lerpf(_wind_strength, target_wind, t)

func _update_sun_and_sky() -> void:
	var sun_angle_rad := ((time_of_day - 6.0) / 24.0) * TAU
	var sun_height := sin(sun_angle_rad)
	var day_factor := clampf((sun_height + 0.15) / 0.45, 0.0, 1.0)
	var sunset_factor := clampf(1.0 - absf(sun_height) * 4.5, 0.0, 1.0)
	var weather_dim := 1.0 - (_rain_intensity * 0.72)

	if sun_light:
		sun_light.rotation.x = -sun_angle_rad
		var sun_col := Color(1.0, 0.95, 0.86)
		if sun_height > 0.15:
			sun_col = Color(1.0, 0.95, 0.86)
			sun_light.light_energy = lerpf(0.60, 1.0, sun_height) * weather_dim
		elif sun_height > -0.15:
			var t := (sun_height + 0.15) / 0.30
			sun_col = Color(0.96, 0.48, 0.20).lerp(Color(1.0, 0.95, 0.86), t)
			sun_light.light_energy = lerpf(0.14, 0.60, t) * weather_dim
		else:
			sun_col = Color(0.26, 0.38, 0.68)
			sun_light.light_energy = 0.16 * maxf(weather_dim, 0.4)

		sun_light.light_color = sun_col.lerp(Color(0.85, 0.92, 1.0), _lightning_flash)
		sun_light.light_energy += _lightning_flash * 2.2

	if world_env and world_env.environment:
		var env := world_env.environment
		env.ambient_light_energy = lerpf(0.16, 0.68, day_factor) * (1.0 - _rain_intensity * 0.55)
		env.ambient_light_color = Color(0.14, 0.20, 0.36).lerp(Color(0.88, 0.92, 0.98), day_factor)

		var clear_fog := Color(0.04, 0.06, 0.12).lerp(Color(0.70, 0.84, 0.95), day_factor)
		var storm_fog := Color(0.06, 0.08, 0.11).lerp(Color(0.32, 0.36, 0.42), day_factor)
		env.fog_light_color = clear_fog.lerp(storm_fog, _rain_intensity)
		env.fog_density = lerpf(0.0032, 0.020, _rain_intensity)

	if sky_mat:
		var top_clear := Color(0.015, 0.025, 0.07).lerp(Color(0.18, 0.50, 0.90), day_factor)
		var hor_clear := Color(0.04, 0.06, 0.14).lerp(Color(0.64, 0.82, 0.96), day_factor)
		hor_clear = hor_clear.lerp(Color(0.95, 0.46, 0.18), sunset_factor * 0.65 * (1.0 - _rain_intensity))

		var storm_sky := Color(0.05, 0.06, 0.08).lerp(Color(0.28, 0.32, 0.38), day_factor)
		sky_mat.sky_top_color = top_clear.lerp(storm_sky, _rain_intensity)
		sky_mat.sky_horizon_color = hor_clear.lerp(storm_sky, _rain_intensity)
		sky_mat.ground_bottom_color = Color(0.04, 0.05, 0.07).lerp(Color(0.24, 0.32, 0.22), day_factor)
		sky_mat.ground_horizon_color = sky_mat.sky_horizon_color

func get_formatted_time() -> String:
	var h := int(floor(time_of_day))
	var m := int(floor((time_of_day - h) * 60.0))
	var ampm := "AM" if h < 12 else "PM"
	var h12 := h % 12
	if h12 == 0:
		h12 = 12
	return "DAY %d | %02d:%02d %s | %s" % [current_day, h12, m, ampm, Weather.keys()[current_weather]]

func export_save_state() -> Dictionary:
	return {
		"day_number": current_day,
		"time_of_day": time_of_day,
		"weather": int(current_weather)
	}

func import_save_state(state: Dictionary) -> void:
	current_day = int(state.get("day_number", 1))
	time_of_day = float(state.get("time_of_day", start_hour))
	current_weather = int(state.get("weather", Weather.SUNNY)) as Weather
	_apply_weather_targets(true)
	_update_sun_and_sky()
