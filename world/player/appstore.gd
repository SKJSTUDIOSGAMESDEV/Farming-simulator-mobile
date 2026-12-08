class_name BasePhoneApp
extends Resource

@export_group("App Identity & Store Details")
@export var app_id: String = "base_app"
@export var app_name: String = "My App"
@export var icon_symbol: String = "📱"
@export var icon_bg_color: Color = Color(0.20, 0.55, 0.90)
@export var app_size_mb: String = "24 MB"
@export var app_description: String = "Inbuilt mobile app."
@export var can_uninstall: bool = true   # Play Store ko false rakhenge taaki uninstall na ho!

# Har App apna UI aur Work logic khud is function mein banayega!
func build_app_ui(container: Control, player: Node, day_night: Node, phone_os: Node) -> void:
	var lbl := Label.new()
	lbl.text = "%s is running!" % app_name
	container.add_child(lbl)
