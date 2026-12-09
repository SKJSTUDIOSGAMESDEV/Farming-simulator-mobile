class_name ToolData
extends Resource

enum ToolCategory { KODALI, BUCKET, CUSTOM }

@export_group("Basic Info")
@export var tool_id: String = "kodali"
@export var tool_name: String = "Kodali"
@export var category: ToolCategory = ToolCategory.KODALI
@export_multiline var description: String = "Khet ki mitti rota karne ke liye."

@export_group("3D Hand Model (.glb / .tscn - Empty chhodne par Inbuilt Model banega)")
@export var hand_model_scene: PackedScene
@export var model_scale: Vector3 = Vector3(0.72, 0.72, 0.72)
@export var model_offset: Vector3 = Vector3.ZERO
@export var model_rotation_deg: Vector3 = Vector3(18.0, -15.0, 8.0)

@export_group("Base Work & Capacity Stats")
@export var base_stamina_cost: float = 10.0
@export var base_hunger_cost: float = 1.5
@export var base_water_cost: float = 2.0
@export var base_capacity: int = 5  # Bucket ke liye water charges

@export_group("Upgrade Levels (Lv.1 -> Lv.4)")
@export var max_level: int = 4
@export var upgrade_prices: Array[int] = [0, 300, 750, 1500]  # Index 1=Lv2, 2=Lv3, 3=Lv4
@export var level_aoe_radii: Array[int] = [0, 0, 1, 2, 3]     # Har level par kitne extra plots cover honge
@export var level_capacities: Array[int] = [5, 5, 10, 15, 25] # Har level par bucket water capacity
@export var level_stamina_reduction: float = 2.0              # Har level par kitna stamina kam lagega

func get_next_upgrade_cost(current_lvl: int) -> int:
	if current_lvl >= max_level or current_lvl < 1:
		return -1
	if current_lvl < upgrade_prices.size():
		return upgrade_prices[current_lvl]
	return -1

func get_aoe_for_level(lvl: int) -> int:
	var idx: int = clampi(lvl, 1, level_aoe_radii.size() - 1)
	return level_aoe_radii[idx]

func get_capacity_for_level(lvl: int) -> int:
	var idx: int = clampi(lvl, 1, level_capacities.size() - 1)
	return level_capacities[idx]

func get_stamina_cost_for_level(lvl: int) -> float:
	return maxf(3.0, base_stamina_cost - float(lvl - 1) * level_stamina_reduction)
