@tool
class_name FoodItemData
extends Resource

enum FoodSource {
	RESTAURANT_ONLY, # Sirf Restaurant se kharidne ke liye
	SELF_COOKED,     # Sirf khud ke Kitchen/Chulhe par pakane ke liye
	BOTH             # Restaurant mein bhi milega aur khud bhi paka sakte hain
}

enum MealCategory {
	SNACK,
	MAIN_MEAL,
	DRINK,
	SWEET_DESSERT
}

@export_group("Food Identity & Bag Info")
@export var food_id: String = "samosa"
@export var food_name: String = "Garama Garam Samosa"
@export var source_type: FoodSource = FoodSource.BOTH
@export var meal_category: MealCategory = MealCategory.SNACK
@export var badge_color: Color = Color(0.95, 0.62, 0.16)
@export_multiline var description: String = "Restaurant se kharidein ya khud ke chulhe par banayein."

@export_group("Survival & Nutrition Boost (Eating)")
@export var hunger_restore: float = 45.0
@export var water_restore: float = 5.0
@export var hp_restore: float = 15.0
@export var stamina_restore: float = 25.0
@export var stamina_regen_boost_sec: float = 0.0 # Optional temporary energy boost

@export_group("Restaurant Buy & Sell Economy")
@export var auto_calculate_restaurant_price: bool = true:
	set(value):
		auto_calculate_restaurant_price = value
		_recalculate_prices()

@export var restaurant_buy_price: int = 35
@export var sell_price: int = 30
@export var max_daily_restaurant_stock: int = 15

@export_group("Self-Cooking Recipe & Kitchen Settings")
## Required harvested crops / ingredients: { "potato": 2, "wheat": 1 }
@export var recipe_ingredients: Dictionary = {
	"potato": 2
}:
	set(value):
		recipe_ingredients = value
		_recalculate_prices()

@export var cooking_time_seconds: float = 8.0
@export var cooked_yield_count: int = 1
@export var cooking_stamina_cost: float = 4.0

@export_group("3D Hand & Table Models (.glb / .tscn)")
@export var hand_food_model: PackedScene
@export var plate_display_model: PackedScene
@export var model_scale: Vector3 = Vector3(1.0, 1.0, 1.0)
@export var model_offset: Vector3 = Vector3.ZERO
@export var model_rotation_deg: Vector3 = Vector3.ZERO

# Runtime daily stock (06:00 AM par automatic reset hoga)
var current_restaurant_stock: int = 15


func _recalculate_prices() -> void:
	if not auto_calculate_restaurant_price:
		return
	# Recipe ke ingredients count ke hisaab se fair restaurant price estimate
	var total_items: int = 0
	for k in recipe_ingredients.keys():
		total_items += maxi(1, int(recipe_ingredients[k]))
	restaurant_buy_price = maxi(15, total_items * 15 + 10)
	sell_price = maxi(10, restaurant_buy_price - 5)
	notify_property_list_changed()


func reset_daily_stock() -> void:
	current_restaurant_stock = max_daily_restaurant_stock


func can_be_bought_at_restaurant() -> bool:
	return source_type == FoodSource.RESTAURANT_ONLY or source_type == FoodSource.BOTH


func can_be_cooked_by_player() -> bool:
	return (source_type == FoodSource.SELF_COOKED or source_type == FoodSource.BOTH) and not recipe_ingredients.is_empty()


## Player ke bag_items se check karta hai ki khud pakane ke liye saare ingredients hain ya nahi
func has_required_ingredients(bag_items: Dictionary) -> bool:
	if not can_be_cooked_by_player():
		return false
	for item_id in recipe_ingredients.keys():
		var req_qty: int = int(recipe_ingredients[item_id])
		if req_qty <= 0:
			continue
		if not bag_items.has(item_id):
			return false
		var entry = bag_items[item_id]
		var owned: int = int(entry["count"]) if entry is Dictionary else int(entry)
		if owned < req_qty:
			return false
	return true
