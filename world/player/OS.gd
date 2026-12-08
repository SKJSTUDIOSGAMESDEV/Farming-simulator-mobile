class_name PhoneAppData
extends Resource

enum AppFunctionType {
	SEED_MARKET,    # Phone se Seeds kharidne ke liye
	MANDI_RATES,    # Aaj ke Mandi bhav dekhne aur Bag ki fasal bechne ke liye
	FARM_BANK,      # Balance & Farm Khata (Ledger) dekhne ke liye
	WEATHER_SLEEP   # Mausam aur agle din (06:00 AM) tak sone ke liye
}

@export_group("App Identity & Icon")
@export var app_id: String = "seed_market"
@export var app_name: String = "Kisan Seeds"
@export var icon_symbol: String = "🌱"
@export var icon_bg_color: Color = Color(0.18, 0.68, 0.28)
@export var app_function: AppFunctionType = AppFunctionType.SEED_MARKET

@export_group("Mandi Sell Settings (Agar App Type MANDI_RATES ho)")
@export var sell_item_id: String = "tomato"
@export var sell_item_name: String = "Ripe Tomato"
@export var base_sell_price: int = 35
