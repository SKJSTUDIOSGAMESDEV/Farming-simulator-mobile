@tool
class_name CropData
extends Resource

@export_group("Crop Identity & Bag Items")
@export var crop_name: String = "Potato"
@export var seed_item_id: String = "P_S"
@export var harvest_item_id: String = "potato"
@export var harvest_display_name: String = "Fresh Potato"
@export var harvest_badge_color: Color = Color(0.85, 0.65, 0.30)

@export_group("Food & Nutrition Values (Eating)")
@export var hunger_restore: float = 30.0
@export var hp_restore: float = 10.0
@export var stamina_restore: float = 18.0

@export_group("Shop Buy & Mandi Sell Economy")
@export var auto_calculate_sell_price: bool = true
@export var target_profit_per_seed: int = 3:
	set(value):
		target_profit_per_seed = value
		_recalculate_sell_price()

@export var seed_buy_price: int = 25:
	set(value):
		seed_buy_price = maxi(1, value)
		_recalculate_sell_price()

@export var max_daily_buy_stock: int = 10
@export var crop_sell_price: int = 7
@export var max_daily_sell_quota: int = 25

@export_group("Growth Speed & Yield")
@export var seconds_per_stage: float = 40.0
@export var harvest_yield: int = 4:
	set(value):
		harvest_yield = maxi(1, value)
		_recalculate_sell_price()

@export_group("4 Stage 3D Models & Hand Seed/Crop Models (.glb / .tscn)")
@export var stage_1_model: PackedScene
@export var stage_2_model: PackedScene
@export var stage_3_model: PackedScene
@export var stage_4_model: PackedScene
@export var hand_seed_model: PackedScene
@export var hand_harvest_model: PackedScene
@export var model_scale: float = 1.0
@export var hand_model_scale: float = 1.0

# Runtime daily counters (automatically reset at 6:00 AM)
var current_buy_stock: int = 10
var remaining_sell_quota: int = 25

func _recalculate_sell_price() -> void:
	if not auto_calculate_sell_price:
		return
	var safe_yield: int = maxi(1, harvest_yield)
	var total_target_return: int = seed_buy_price + target_profit_per_seed
	# Ceil division taaki total bikri kabhi (seed_buy_price + 3) se kam na ho
	crop_sell_price = int(ceil(float(total_target_return) / float(safe_yield)))
	notify_property_list_changed()

func reset_daily_limits() -> void:
	current_buy_stock = max_daily_buy_stock
	remaining_sell_quota = max_daily_sell_quota
