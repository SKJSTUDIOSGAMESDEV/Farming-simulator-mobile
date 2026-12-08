class_name SeedItemData
extends Resource

@export_group("Seed Identity & Shop Price")
@export var seed_id: String = "tomato_seed"
@export var seed_name: String = "Tomato Seed"
@export var buy_price: int = 25
@export var badge_color: Color = Color(0.95, 0.22, 0.16)

@export_group("Daily Shop Stock Limit")
@export var max_daily_buy_stock: int = 10
var current_buy_stock: int = 10

@export_group("3D Hand Model (Optional .glb / .tscn)")
@export var hand_model_scene: PackedScene
@export var hand_model_scale: float = 1.0

func reset_daily_stock() -> void:
	current_buy_stock = max_daily_buy_stock
