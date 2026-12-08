class_name CropData
extends Resource

@export_group("Crop Identity & Bag Items")
@export var crop_name: String = "Tomato"
@export var seed_item_id: String = "tomato_seed"
@export var harvest_item_id: String = "tomato"
@export var harvest_display_name: String = "Ripe Tomato"
@export var harvest_badge_color: Color = Color(0.96, 0.08, 0.06)

@export_group("Growth Speed & Yield")
@export var seconds_per_stage: float = 40.0   # Tomato = 40s, Watermelon = 75s (alag-alag speed!)
@export var harvest_yield: int = 4            # Tomato = 4, Watermelon = 1 ya 2

@export_group("4 Stage 3D Models (.glb / .tscn)")
@export var stage_1_model: PackedScene
@export var stage_2_model: PackedScene
@export var stage_3_model: PackedScene
@export var stage_4_model: PackedScene
@export var model_scale: float = 1.0
