class_name MandiAppResource
extends BasePhoneApp

@export_group("Mandi Crops (MandiCropEntry .tres Yahan Select Karein)")
@export var sellable_crops: Array[MandiCropEntry] = []

func _init() -> void:
	app_id = "kisan_mandi_app"
	app_name = "Mandi"
	icon_symbol = "🧺"
	icon_bg_color = Color(0.90, 0.50, 0.12)
	app_size_mb = "28 MB"
	app_description = "Bag ki taiyar fasal bechein aur aaj ka Mandi quota dekhein."

func reset_all_quotas() -> void:
	for entry in sellable_crops:
		if entry != null:
			entry.reset_daily_quota()

func build_app_ui(container: Control, player: Node, _day_night: Node, _phone_os: Node) -> void:
	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.12, 0.14, 0.22, 1.0)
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

	var rebuild_rows := func() -> void:
		if player and "money" in player:
			balance_lbl.text = "Wallet: ₹ %d" % int(player.money)
		for c in list_vbox.get_children():
			c.queue_free()

		for entry in sellable_crops:
			if entry == null:
				continue

			var bag_qty := int(player.get_item_count(entry.item_id)) if (player and player.has_method("get_item_count")) else 0
			var can_sell_qty := mini(bag_qty, entry.remaining_sell_quota)

			var card := PanelContainer.new()
			var cs := StyleBoxFlat.new()
			cs.bg_color = Color(0.18, 0.20, 0.30, 1.0)
			cs.set_corner_radius_all(10)
			cs.set_content_margin_all(8)
			card.add_theme_stylebox_override("panel", cs)
			list_vbox.add_child(card)

			var row := HBoxContainer.new()
			card.add_child(row)

			var lbl := Label.new()
			lbl.text = "%s (₹%d/pc)\nBag: %d | Limit: %d/%d" % [
				entry.crop_name,
				entry.base_price,
				bag_qty,
				entry.remaining_sell_quota,
				entry.max_daily_sell_quota
			]
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.add_theme_font_size_override("font_size", 11)
			row.add_child(lbl)

			var sell_btn := Button.new()
			if entry.remaining_sell_quota <= 0:
				sell_btn.text = "LIMIT FULL"
				sell_btn.disabled = true
			elif can_sell_qty <= 0:
				sell_btn.text = "NO STOCK"
				sell_btn.disabled = true
			else:
				sell_btn.text = "SELL (%d)" % can_sell_qty
				sell_btn.disabled = false

			sell_btn.focus_mode = Control.FOCUS_NONE
			sell_btn.add_theme_font_size_override("font_size", 11)
			var e_copy := entry
			var qty_copy := can_sell_qty
			sell_btn.pressed.connect(func() -> void:
				if player and player.has_method("sell_crop_with_limit"):
					player.sell_crop_with_limit(e_copy, qty_copy)
					# Update UI immediately after sale
					var new_bag := int(player.get_item_count(e_copy.item_id)) if player.has_method("get_item_count") else 0
					var new_can := mini(new_bag, e_copy.remaining_sell_quota)
					if "money" in player:
						balance_lbl.text = "Wallet: ₹ %d" % int(player.money)
					lbl.text = "%s (₹%d/pc)\nBag: %d | Limit: %d/%d" % [
						e_copy.crop_name,
						e_copy.base_price,
						new_bag,
						e_copy.remaining_sell_quota,
						e_copy.max_daily_sell_quota
					]
					if e_copy.remaining_sell_quota <= 0:
						sell_btn.text = "LIMIT FULL"
						sell_btn.disabled = true
					elif new_can <= 0:
						sell_btn.text = "NO STOCK"
						sell_btn.disabled = true
					else:
						sell_btn.text = "SELL (%d)" % new_can
			)
			row.add_child(sell_btn)

	rebuild_rows.call()
