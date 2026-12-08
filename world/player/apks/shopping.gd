class_name ShopAppResource
extends BasePhoneApp

@export_group("Shop Items (SeedItemData .tres Yahan Select Karein)")
@export var items_for_sale: Array[SeedItemData] = []

func _init() -> void:
	app_id = "kisan_shop_app"
	app_name = "Seed Shop"
	icon_symbol = "🛒"
	icon_bg_color = Color(0.16, 0.62, 0.26)
	app_size_mb = "32 MB"
	app_description = "Kheti ke beej kharidein aur seedha Bag mein paayein."

func build_app_ui(container: Control, player: Node, _day_night: Node, _phone_os: Node) -> void:
	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.10, 0.16, 0.12, 1.0)
	st.set_corner_radius_all(12)
	st.set_content_margin_all(8)
	bg.add_theme_stylebox_override("panel", st)
	container.add_child(bg)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	bg.add_child(vbox)

	var balance_lbl := Label.new()
	balance_lbl.add_theme_font_size_override("font_size", 13)
	balance_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	vbox.add_child(balance_lbl)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(list_vbox)

	var refresh_ui := func() -> void:
		if player and "money" in player:
			balance_lbl.text = "Wallet: ₹ %d" % int(player.money)
		for c in list_vbox.get_children():
			c.queue_free()

		for item_res in items_for_sale:
			if item_res == null:
				continue

			var card := PanelContainer.new()
			var cs := StyleBoxFlat.new()
			cs.bg_color = Color(0.16, 0.24, 0.18, 1.0)
			cs.set_corner_radius_all(10)
			cs.set_content_margin_all(8)
			card.add_theme_stylebox_override("panel", cs)
			list_vbox.add_child(card)

			var row := HBoxContainer.new()
			card.add_child(row)

			var lbl := Label.new()
			lbl.text = "%s (₹%d)\nStock: %d/%d" % [
				item_res.seed_name,
				item_res.buy_price,
				item_res.current_buy_stock,
				item_res.max_daily_buy_stock
			]
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.add_theme_font_size_override("font_size", 11)
			row.add_child(lbl)

			var buy_btn := Button.new()
			buy_btn.text = "BUY" if item_res.current_buy_stock > 0 else "SOLD OUT"
			buy_btn.disabled = (item_res.current_buy_stock <= 0)
			buy_btn.focus_mode = Control.FOCUS_NONE
			buy_btn.add_theme_font_size_override("font_size", 11)
			var ir := item_res
			buy_btn.pressed.connect(func() -> void:
				if player and player.has_method("buy_seed_from_shop"):
					player.buy_seed_from_shop(ir, 1)
					balance_lbl.text = "Wallet: ₹ %d" % int(player.money)
					lbl.text = "%s (₹%d)\nStock: %d/%d" % [
						ir.seed_name,
						ir.buy_price,
						ir.current_buy_stock,
						ir.max_daily_buy_stock
					]
					if ir.current_buy_stock <= 0:
						buy_btn.text = "SOLD OUT"
						buy_btn.disabled = true
			)
			row.add_child(buy_btn)

	refresh_ui.call()
