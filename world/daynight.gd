extends Node

signal new_day_started(day_number: int)

@export_group("Day-Night Settings")
@export var full_day_duration_seconds: float = 240.0  # 4 minute = 1 poora din-raat (24 ghante)
@export var start_hour: float = 7.0                   # Subah 7:00 baje se game shuru hoga
@export var auto_find_sun_and_env: bool = true

var current_day: int = 1
var time_of_day: float = 7.0  # 0.0 to 24.0 hours
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment

func _ready() -> void:
	add_to_group("day_night_system")
	time_of_day = start_hour
	if auto_find_sun_and_env:
		call_deferred("_find_world_nodes")

func _find_world_nodes() -> void:
	sun_light = get_tree().root.find_child("SunLight", true, false) as DirectionalLight3D
	world_env = get_tree().root.find_child("WorldEnvironment", true, false) as WorldEnvironment

func _process(delta: float) -> void:
	var prev_hour := time_of_day
	var hours_per_sec := 24.0 / maxf(full_day_duration_seconds, 10.0)
	time_of_day += delta * hours_per_sec

	# Subah 6:00 AM par naya din shuru hota hai -> Har din paani dena zaroori!
	if prev_hour < 6.0 and time_of_day >= 6.0:
		current_day += 1
		new_day_started.emit(current_day)

	if time_of_day >= 24.0:
		time_of_day -= 24.0

	_update_sun_and_sky()

func get_formatted_time() -> String:
	var h := int(floor(time_of_day))
	var m := int(floor((time_of_day - h) * 60.0))
	var ampm := "AM" if h < 12 else "PM"
	var h12 := h % 12
	if h12 == 0:
		h12 = 12
	return "DAY %d  |  %02d:%02d %s" % [current_day, h12, m, ampm]

func _update_sun_and_sky() -> void:
	# Sun elevation angle (-90 midnight, 0 sunrise/sunset, +90 noon)
	var sun_angle_rad := ((time_of_day - 6.0) / 24.0) * TAU
	var sun_height := sin(sun_angle_rad)  # -1.0 (night) to +1.0 (noon)

	if sun_light:
		sun_light.rotation.x = -sun_angle_rad
		if sun_height > 0.15:
			# Day Sunlight
			sun_light.light_color = Color(1.0, 0.96, 0.86)
			sun_light.light_energy = lerpf(0.65, 1.15, sun_height)
		elif sun_height > -0.15:
			# Sunrise / Sunset Golden Orange
			var t := (sun_height + 0.15) / 0.30
			sun_light.light_color = Color(0.98, 0.52, 0.24).lerp(Color(1.0, 0.96, 0.86), t)
			sun_light.light_energy = lerpf(0.15, 0.65, t)
		else:
			# Cool Moonlight at Night
			sun_light.light_color = Color(0.32, 0.45, 0.78)
			sun_light.light_energy = 0.22

	if world_env and world_env.environment:
		var env := world_env.environment
		var day_factor := clampf((sun_height + 0.2) / 0.5, 0.0, 1.0)
		env.ambient_light_energy = lerpf(0.24, 0.78, day_factor)
		env.fog_light_color = Color(0.08, 0.12, 0.22).lerp(Color(0.72, 0.86, 0.96), day_factor)

		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var sky_mat := env.sky.sky_material as ProceduralSkyMaterial
			sky_mat.sky_top_color = Color(0.03, 0.05, 0.14).lerp(Color(0.22, 0.55, 0.92), day_factor)
			sky_mat.sky_horizon_color = Color(0.10, 0.14, 0.26).lerp(Color(0.68, 0.85, 0.98), day_factor)
