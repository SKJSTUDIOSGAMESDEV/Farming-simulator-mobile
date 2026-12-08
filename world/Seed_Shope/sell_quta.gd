class_name MandiCropEntry
extends Resource

@export var item_id: String = "tomato"
@export var crop_name: String = "Ripe Tomato"
@export var base_price: int = 35

@export_group("Daily Mandi Sell Demand Limit")
@export var max_daily_sell_quota: int = 20
var remaining_sell_quota: int = 20

func reset_daily_quota() -> void:
	remaining_sell_quota = max_daily_sell_quota
