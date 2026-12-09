class_name PlayerSaveData
extends Resource

@export var slot_exists: bool = false
@export var saved_timestamp: String = ""

# Day-Night & Weather
@export var day_number: int = 1
@export var time_of_day: float = 7.0
@export var formatted_clock: String = "DAY 1 | 07:00 AM"
@export var weather_index: int = 0

# Player Position, Stats & Held Tool
@export var player_position: Vector3 = Vector3.ZERO
@export var player_rotation_y: float = 0.0
@export var money: int = 500
@export var hp: float = 100.0
@export var stamina: float = 100.0
@export var hunger: float = 100.0
@export var water: float = 100.0

@export var active_tool_id: String = "empty"
@export var equipped_seed_id: String = ""
@export var bucket_water_charges: int = 0
@export var bag_items: Dictionary = {}
@export var crate_items: Dictionary = {}
@export var placed_house_props: Array = []

# Upgrades
@export var kodali_level: int = 1
@export var bucket_level: int = 1
@export var stamina_level: int = 1
@export var speed_level: int = 1
@export var bag_level: int = 1

# Physical RigidBody3D Tools World Positions (Farmhouse / Ground)
@export var physical_tools_state: Dictionary = {}

# Shop & Mandi Stocks
@export var saved_buy_stocks: Dictionary = {}
@export var saved_sell_quotas: Dictionary = {}

# Phone OS & Social
@export var installed_app_ids: Array[String] = []
@export var insta_likes: int = 0
@export var insta_caption: String = ""
@export var yt_subscribers: int = 0

# World Farm Plots
@export var farm_plots_state: Dictionary = {}
