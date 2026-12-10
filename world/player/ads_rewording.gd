class_name AdRewardAppResource
extends BasePhoneApp

@export var reward_money_amount: int = 100

var _status_label: Label
var _watch_btn: Button
var _balance_label: Label
var _player_ref: Node = null


func _init() -> void:
	app_id = "earn_cash_app"
	app_name = "Earn Cash"
	icon_bg_color = Color(0.12, 0.72, 0.35, 1.0)


func build_app_ui(container: Control, player: Node, _day_night: Node, _phone_os: Node) -> void:
	_player_ref = player
	
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	container.add_child(vbox)
	
	var header := PanelContainer.new()
	var h_style := StyleBoxFlat.new()
	h_style.bg_color = Color(0.10, 0.55, 0.28, 1.0)
	h_style.set_corner_radius_all(12)
	h_style.set_content_margin_all(12)
	header.add_theme_stylebox_override("panel", h_style)
	vbox.add_child(header)
	
	var title := Label.new()
	title.text = "WATCH ADS & EARN"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color.WHITE)
	header.add_child(title)
	
	_balance_label = Label.new()
	_balance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_balance_label.add_theme_font_size_override("font_size", 18)
	_balance_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
	_update_balance_text()
	vbox.add_child(_balance_label)
	
	var info := Label.new()
	info.text = "1 Ad Dekhein = +₹" + str(reward_money_amount) + "\nSeedha aapke wallet mein!"
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.add_theme_font_size_override("font_size", 15)
	vbox.add_child(info)
	
	_watch_btn = Button.new()
	_watch_btn.text = "WATCH AD (+₹" + str(reward_money_amount) + ")"
	_watch_btn.custom_minimum_size = Vector2(210, 54)
	_watch_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_watch_btn.add_theme_font_size_override("font_size", 17)
	
	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = Color(0.15, 0.75, 0.35, 1.0)
	btn_style.set_corner_radius_all(12)
	_watch_btn.add_theme_stylebox_override("normal", btn_style)
	_watch_btn.pressed.connect(_on_watch_ad_pressed)
	vbox.add_child(_watch_btn)
	
	_status_label = Label.new()
	_status_label.text = "Ad Ready! Button dabakar paise kamayein."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
	vbox.add_child(_status_label)


func _find_ads_autoload() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	
	# Pehle common names check karein
	for node_name in ["Ads", "ads", "AdInternetManager", "AdManager"]:
		var n := tree.root.get_node_or_null(node_name)
		if n != null and n.has_method("show_rewarded_ad_for_money"):
			return n
	
	# Fallback: /root ke kisi bhi child mein method dhoondhein
	for child in tree.root.get_children():
		if child.has_method("show_rewarded_ad_for_money"):
			return child
	return null


func _update_balance_text() -> void:
	if _player_ref != null and "money" in _player_ref:
		_balance_label.text = "Your Balance: ₹" + str(_player_ref.money)
	else:
		_balance_label.text = "Your Balance: ₹0"


func _give_money_reward() -> void:
	if _player_ref != null and "money" in _player_ref:
		_player_ref.money += reward_money_amount
		if _player_ref.has_method("save_player_data"):
			_player_ref.save_player_data()
	_update_balance_text()
	_status_label.text = "Badhai ho! +₹" + str(reward_money_amount) + " mil gaye!"
	_watch_btn.disabled = false


func _on_watch_ad_pressed() -> void:
	_watch_btn.disabled = true
	var ad_mgr := _find_ads_autoload()
	
	if ad_mgr != null:
		_status_label.text = "Ad chal raha hai..."
		ad_mgr.show_rewarded_ad_for_money(func():
			_give_money_reward()
		)
		_watch_btn.disabled = false
	else:
		_status_label.text = "Error: res://world/ads.gd Autoload enabled nahi hai!"
		_watch_btn.disabled = false
