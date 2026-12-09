class_name UpgradeAppResource
extends BasePhoneApp

var _player: Node = null
var _money_lbl: Label = null
var _list_vbox: VBoxContainer = null

func _init() -> void:
	app_id = "kisan_upgrade_app"
	app_name = "Upgrades"
	icon_symbol = "⏫"
	icon_bg_color = Color(0.92, 0.48, 0.12)
	app_size_mb = "24 MB"
	app_description = "Paise se Kodali, Bucket, Stamina, Speed aur Bag slots upgrade karein."

func build_app_ui(container: Control, player: Node, _day_night: Node, _phone_os: Node) -> void:
	_player = player

	var bg := PanelContainer.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.09, 0.11, 0.16, 1.0)
	bg_sb.set_content_margin_all(10)
	bg.add_theme_stylebox_override("panel", bg_sb)
	container.add_child(bg)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 8)
	bg.add_child(main_vbox)

	# Header + Live Wallet Balance
	var header := HBoxContainer.new()
	main_vbox.add_child(header)

	var title := Label.new()
	title.text = "TOOL & PLAYER UPGRADES"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.30))
	header.add_child(title)

	_money_lbl = Label.new()
	_money_lbl.add_theme_font_size_override("font_size", 13)
	_money_lbl.add_theme_color_override("font_color", Color(0.40, 1.0, 0.55))
	header.add_child(_money_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_child(scroll)

	_list_vbox = VBoxContainer.new()
	_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(_list_vbox)

	_refresh_ui()

func _refresh_ui() -> void:
	if _player == null or not is_instance_valid(_player) or _list_vbox == null:
		return

	if _money_lbl:
		_money_lbl.text = "₹%d" % int(_player.money)

	for child in _list_vbox.get_children():
		child.queue_free()

	var upgrades := [
		{
			"id": "kodali",
			"name": "Kodali (Hoe)",
			"desc": "Multi-plot till + kam stamina",
			"lvl": int(_player.get("kodali_level"))
		},
		{
			"id": "bucket",
			"name": "Water Bucket",
			"desc": "Zyada capacity + area water",
			"lvl": int(_player.get("bucket_level"))
		},
		{
			"id": "stamina",
			"name": "Farmer Stamina",
			"desc": "Max Stamina bar badhayein",
			"lvl": int(_player.get("stamina_level"))
		},
		{
			"id": "speed",
			"name": "Running Boots",
			"desc": "Walk & Sprint speed badhayein",
			"lvl": int(_player.get("speed_level"))
		},
		{
			"id": "bag",
			"name": "Farmer Bag Size",
			"desc": "Bag slots (8 -> 20) badhayein",
			"lvl": int(_player.get("bag_level"))
		}
	]

	for u in upgrades:
		var lvl: int = u["lvl"]
		var cost: int = _player.get_upgrade_cost(lvl) if _player.has_method("get_upgrade_cost") else -1

		var card := PanelContainer.new()
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(0.15, 0.19, 0.27, 1.0)
		cs.border_color = Color(0.95, 0.55, 0.15, 0.55)
		cs.set_border_width_all(1)
		cs.set_corner_radius_all(10)
		cs.set_content_margin_all(8)
		card.add_theme_stylebox_override("panel", cs)
		_list_vbox.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		card.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)

		var name_lbl := Label.new()
		name_lbl.text = "%s (Lv.%d/4)" % [u["name"], lvl]
		name_lbl.add_theme_font_size_override("font_size", 12)
		name_lbl.add_theme_color_override("font_color", Color.WHITE)
		info.add_child(name_lbl)

		var desc_lbl := Label.new()
		desc_lbl.text = u["desc"]
		desc_lbl.add_theme_font_size_override("font_size", 10)
		desc_lbl.add_theme_color_override("font_color", Color(0.75, 0.80, 0.88))
		info.add_child(desc_lbl)

		var buy_btn := Button.new()
		buy_btn.custom_minimum_size = Vector2(78, 36)
		buy_btn.focus_mode = Control.FOCUS_NONE
		buy_btn.add_theme_font_size_override("font_size", 11)
		if cost < 0:
			buy_btn.text = "MAX"
			buy_btn.disabled = true
		else:
			buy_btn.text = "₹%d" % cost
			buy_btn.disabled = (int(_player.money) < cost)

		var upg_id: String = u["id"]
		buy_btn.pressed.connect(_on_upgrade_pressed.bind(upg_id))
		row.add_child(buy_btn)

func _on_upgrade_pressed(upg_id: String) -> void:
	if _player != null and is_instance_valid(_player) and _player.has_method("upgrade_item"):
		if _player.upgrade_item(upg_id):
			_refresh_ui()
