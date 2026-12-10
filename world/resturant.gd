extends Area3D

@export_group("Restaurant Seat & Menu Settings")
@export var restaurant_title: String = "DHABA & FAMILY RESTAURANT"
@export var seat_offset: Vector3 = Vector3(0.0, 0.45, 0.0)
@export var seat_forward_axis: Vector3 = Vector3(0.0, 0.0, 1.0) # Table ki taraf face direction
@export var menu_items: Array[FoodItemData] = [] # Yahan apne FoodItemData (.tres) drag-and-drop karein

const ICON_LOAD_SCRIPT_PATH: String = "res://Icons/Icon_load.gd"

var is_sitting: bool = false
var player_ref: Node3D = null
var _icon_loader_node: Node = null
var saved_pos: Vector3 = Vector3.ZERO
var saved_eye: float = 1.58
var current_filter: String = "all"

# UI Nodes
var hud_layer: CanvasLayer = null
var sit_btn: Button = null
var menu_btn: Button = null
var menu_overlay: PanelContainer = null
var menu_scroll: ScrollContainer = null
var menu_grid: GridContainer = null
var money_hdr_lbl: Label = null
var hunger_hdr_lbl: Label = null
var filter_buttons: Dictionary = {}

var _tab_active_sb: StyleBoxFlat
var _tab_inactive_sb: StyleBoxFlat


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_ensure_icon_loader()
	_build_restaurant_hud()
	get_viewport().size_changed.connect(_on_viewport_resized)


func _ensure_icon_loader() -> void:
	if _icon_loader_node != null and is_instance_valid(_icon_loader_node):
		return
	_icon_loader_node = get_tree().root.get_node_or_null("IconLoad")
	if _icon_loader_node == null and ResourceLoader.exists(ICON_LOAD_SCRIPT_PATH):
		var scr := load(ICON_LOAD_SCRIPT_PATH)
		if scr:
			var node: Node = scr.new()
			node.name = "IconLoad"
			get_tree().root.add_child(node)
			_icon_loader_node = node


func _on_viewport_resized() -> void:
	if menu_overlay and menu_overlay.visible and menu_grid:
		var vp_w: float = get_viewport().get_visible_rect().size.x
		menu_grid.columns = 2 if vp_w >= 760.0 else 1


func _build_restaurant_hud() -> void:
	_tab_active_sb = StyleBoxFlat.new()
	_tab_active_sb.bg_color = Color(0.86, 0.48, 0.14, 1.0)
	_tab_active_sb.border_color = Color(1.0, 0.88, 0.45, 0.9)
	_tab_active_sb.set_border_width_all(2)
	_tab_active_sb.set_corner_radius_all(12)

	_tab_inactive_sb = StyleBoxFlat.new()
	_tab_inactive_sb.bg_color = Color(0.15, 0.18, 0.24, 0.95)
	_tab_inactive_sb.set_corner_radius_all(12)

	hud_layer = CanvasLayer.new()
	hud_layer.name = "RestaurantTableHUD"
	hud_layer.layer = 21
	add_child(hud_layer)

	# 1. Bottom Extra Buttons (SIT DOWN / STAND UP + MENU)
	var bottom_row := HBoxContainer.new()
	bottom_row.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom_row.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom_row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom_row.offset_bottom = -85.0
	bottom_row.add_theme_constant_override("separation", 10)
	hud_layer.add_child(bottom_row)

	sit_btn = Button.new()
	sit_btn.visible = false
	sit_btn.text = "🪑 SIT DOWN"
	sit_btn.custom_minimum_size = Vector2(160, 48)
	sit_btn.focus_mode = Control.FOCUS_NONE
	sit_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	sit_btn.add_theme_font_size_override("font_size", 15)
	_style_btn(sit_btn, Color(0.16, 0.56, 0.88, 0.95))
	sit_btn.pressed.connect(_on_sit_btn_pressed)
	bottom_row.add_child(sit_btn)

	menu_btn = Button.new()
	menu_btn.visible = false
	menu_btn.text = "📋 MENU"
	menu_btn.custom_minimum_size = Vector2(138, 48)
	menu_btn.focus_mode = Control.FOCUS_NONE
	menu_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	menu_btn.add_theme_font_size_override("font_size", 15)
	_style_btn(menu_btn, Color(0.88, 0.52, 0.14, 0.95))
	menu_btn.pressed.connect(_toggle_menu_popup)
	bottom_row.add_child(menu_btn)

	# 2. Full-Screen Mobile Touch Restaurant Menu Overlay
	menu_overlay = PanelContainer.new()
	menu_overlay.visible = false
	menu_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.06, 0.08, 0.11, 0.98)
	bg_sb.set_content_margin_all(18)
	menu_overlay.add_theme_stylebox_override("panel", bg_sb)
	hud_layer.add_child(menu_overlay)

	var main_vbox := VBoxContainer.new()
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_theme_constant_override("separation", 12)
	menu_overlay.add_child(main_vbox)

	# Header Card
	var hdr_panel := PanelContainer.new()
	var hp_sb := StyleBoxFlat.new()
	hp_sb.bg_color = Color(0.12, 0.14, 0.19, 1.0)
	hp_sb.border_color = Color(0.95, 0.65, 0.18, 0.9)
	hp_sb.set_border_width_all(2)
	hp_sb.set_corner_radius_all(14)
	hp_sb.set_content_margin_all(12)
	hdr_panel.add_theme_stylebox_override("panel", hp_sb)
	main_vbox.add_child(hdr_panel)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	hdr_panel.add_child(hdr)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vbox.add_theme_constant_override("separation", 2)
	hdr.add_child(title_vbox)

	var title := Label.new()
	title.text = "🍽 %s" % restaurant_title
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42))
	title_vbox.add_child(title)

	var sub_title := Label.new()
	sub_title.text = "Garama Garam Khana & Drinks — Direct Khayein Ya Bag Mein Pack Karein"
	sub_title.add_theme_font_size_override("font_size", 12)
	sub_title.add_theme_color_override("font_color", Color(0.72, 0.78, 0.85))
	title_vbox.add_child(sub_title)

	# Hunger & Water Status Pill
	var stat_pill := PanelContainer.new()
	var sp_sb := StyleBoxFlat.new()
	sp_sb.bg_color = Color(0.18, 0.14, 0.10, 1.0)
	sp_sb.border_color = Color(0.95, 0.58, 0.22, 0.85)
	sp_sb.set_border_width_all(2)
	sp_sb.set_corner_radius_all(12)
	sp_sb.set_content_margin_all(10)
	stat_pill.add_theme_stylebox_override("panel", sp_sb)
	hdr.add_child(stat_pill)

	hunger_hdr_lbl = Label.new()
	hunger_hdr_lbl.text = "🍗 100% | 💧 100%"
	hunger_hdr_lbl.add_theme_font_size_override("font_size", 14)
	hunger_hdr_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.48))
	stat_pill.add_child(hunger_hdr_lbl)

	# Wallet Pill
	var wallet_pill := PanelContainer.new()
	var wp_sb := StyleBoxFlat.new()
	wp_sb.bg_color = Color(0.08, 0.26, 0.13, 1.0)
	wp_sb.border_color = Color(0.32, 0.88, 0.42, 0.9)
	wp_sb.set_border_width_all(2)
	wp_sb.set_corner_radius_all(12)
	wp_sb.set_content_margin_all(10)
	wallet_pill.add_theme_stylebox_override("panel", wp_sb)
	hdr.add_child(wallet_pill)

	money_hdr_lbl = Label.new()
	money_hdr_lbl.text = "₹ 0"
	money_hdr_lbl.add_theme_font_size_override("font_size", 17)
	money_hdr_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	wallet_pill.add_child(money_hdr_lbl)

	var close_btn := Button.new()
	close_btn.text = " ✕ CLOSE "
	close_btn.custom_minimum_size = Vector2(115, 48)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	close_btn.add_theme_font_size_override("font_size", 16)
	var c_sb := StyleBoxFlat.new()
	c_sb.bg_color = Color(0.84, 0.22, 0.20, 1.0)
	c_sb.set_corner_radius_all(12)
	close_btn.add_theme_stylebox_override("normal", c_sb)
	close_btn.add_theme_stylebox_override("hover", c_sb)
	close_btn.pressed.connect(func(): menu_overlay.visible = false)
	hdr.add_child(close_btn)

	# Category Filter Tabs
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 10)
	main_vbox.add_child(tab_row)

	var tabs: Array[Array] = [
		["all", "🍽 ALL MENU"],
		["food", "🍛 KHANA (FOOD)"],
		["drink", "🥤 DRINKS & CHAI"]
	]
	filter_buttons.clear()
	for td in tabs:
		var fk: String = td[0]
		var flbl: String = td[1]
		var tb := Button.new()
		tb.text = flbl
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, 46)
		tb.focus_mode = Control.FOCUS_NONE
		tb.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		tb.add_theme_font_size_override("font_size", 15)
		tb.pressed.connect(func():
			current_filter = fk
			if menu_scroll:
				menu_scroll.scroll_vertical = 0
			_refresh_menu_ui()
		)
		tab_row.add_child(tb)
		filter_buttons[fk] = tb

	# Full-Touch ScrollContainer with 26px Thick Grabber Scrollbar
	menu_scroll = ScrollContainer.new()
	menu_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	menu_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	menu_scroll.scroll_deadzone = 12
	main_vbox.add_child(menu_scroll)

	var v_bar := menu_scroll.get_v_scroll_bar()
	if v_bar:
		v_bar.custom_minimum_size = Vector2(26, 0)
		var track_sb := StyleBoxFlat.new()
		track_sb.bg_color = Color(0.12, 0.15, 0.20, 0.95)
		track_sb.set_corner_radius_all(12)
		var grab_sb := StyleBoxFlat.new()
		grab_sb.bg_color = Color(0.95, 0.65, 0.18, 0.95)
		grab_sb.set_corner_radius_all(12)
		var grab_hi := grab_sb.duplicate()
		grab_hi.bg_color = Color(1.0, 0.80, 0.34, 1.0)
		v_bar.add_theme_stylebox_override("scroll", track_sb)
		v_bar.add_theme_stylebox_override("grabber", grab_sb)
		v_bar.add_theme_stylebox_override("grabber_highlight", grab_hi)
		v_bar.add_theme_stylebox_override("grabber_pressed", grab_hi)

	var scroll_margin := MarginContainer.new()
	scroll_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_margin.add_theme_constant_override("margin_right", 14)
	scroll_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	menu_scroll.add_child(scroll_margin)

	menu_grid = GridContainer.new()
	menu_grid.columns = 2
	menu_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_grid.add_theme_constant_override("h_separation", 12)
	menu_grid.add_theme_constant_override("v_separation", 12)
	menu_grid.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll_margin.add_child(menu_grid)


func _style_btn(btn: Button, bg: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(1.0, 1.0, 1.0, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(12)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		player_ref = body
		sit_btn.text = "🪑 SIT DOWN"
		sit_btn.visible = true
		_style_btn(sit_btn, Color(0.16, 0.56, 0.88, 0.95))


func _on_body_exited(body: Node3D) -> void:
	if body == player_ref and not is_sitting:
		player_ref = null
		sit_btn.visible = false
		menu_btn.visible = false
		menu_overlay.visible = false


func _on_sit_btn_pressed() -> void:
	if player_ref == null:
		return

	if not is_sitting:
		is_sitting = true
		saved_pos = player_ref.global_position
		var seat_world: Vector3 = to_global(seat_offset)
		player_ref.global_position = seat_world

		var look_dir: Vector3 = (global_transform.basis * seat_forward_axis).normalized()
		look_dir.y = 0.0
		if look_dir.length() > 0.05:
			player_ref.look_at(seat_world + look_dir, Vector3.UP)

		if "eye_height" in player_ref:
			saved_eye = float(player_ref.eye_height)
			player_ref.eye_height = saved_eye * 0.72
		player_ref.set_physics_process(false)

		sit_btn.text = "🧍 STAND UP"
		_style_btn(sit_btn, Color(0.84, 0.30, 0.16, 0.95))
		menu_btn.visible = true

		_open_menu_popup()
	else:
		is_sitting = false
		if "eye_height" in player_ref:
			player_ref.eye_height = saved_eye
		player_ref.global_position = saved_pos
		player_ref.set_physics_process(true)

		sit_btn.text = "🪑 SIT DOWN"
		_style_btn(sit_btn, Color(0.16, 0.56, 0.88, 0.95))
		menu_btn.visible = false
		menu_overlay.visible = false


func _toggle_menu_popup() -> void:
	if menu_overlay.visible:
		menu_overlay.visible = false
	else:
		_open_menu_popup()


func _open_menu_popup() -> void:
	if player_ref == null:
		return
	_ensure_icon_loader()
	_refresh_menu_ui()
	menu_overlay.visible = true


func _refresh_menu_ui() -> void:
	_ensure_icon_loader()
	if money_hdr_lbl and player_ref and "money" in player_ref:
		money_hdr_lbl.text = "₹ %d" % int(player_ref.money)

	if hunger_hdr_lbl and player_ref:
		var h_pct: int = int(round(float(player_ref.get("hunger")))) if ("hunger" in player_ref) else 100
		var w_pct: int = int(round(float(player_ref.get("water")))) if ("water" in player_ref) else 100
		hunger_hdr_lbl.text = "🍗 %d%%  |  💧 %d%%" % [h_pct, w_pct]

	var vp_w: float = get_viewport().get_visible_rect().size.x
	menu_grid.columns = 2 if vp_w >= 760.0 else 1

	for fk in filter_buttons.keys():
		var fb: Button = filter_buttons[fk]
		var sb := _tab_active_sb if fk == current_filter else _tab_inactive_sb
		fb.add_theme_stylebox_override("normal", sb)
		fb.add_theme_stylebox_override("hover", sb)

	for child in menu_grid.get_children():
		child.queue_free()

	var available_dishes: Array[FoodItemData] = []
	for item in menu_items:
		if item == null or not item.can_be_bought_at_restaurant():
			continue
		var is_drink_item: bool = (item.water_restore > item.hunger_restore)
		if current_filter == "drink" and not is_drink_item:
			continue
		if current_filter == "food" and is_drink_item:
			continue
		available_dishes.append(item)

	if available_dishes.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "Is category mein abhi koi dish nahi hai! Inspector mein 'Menu Items' ke andar FoodItemData (.tres) daalein."
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 15)
		menu_grid.add_child(empty_lbl)
		return

	for dish in available_dishes:
		var is_drink: bool = (dish.water_restore > dish.hunger_restore)
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.mouse_filter = Control.MOUSE_FILTER_PASS
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(0.14, 0.18, 0.24, 1.0)
		cs.border_color = dish.badge_color
		cs.set_border_width_all(2)
		cs.set_corner_radius_all(14)
		cs.set_content_margin_all(12)
		card.add_theme_stylebox_override("panel", cs)
		menu_grid.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		row.mouse_filter = Control.MOUSE_FILTER_PASS
		card.add_child(row)

		# 3D .glb / .tscn Dish Logo Box (Zero-Lag Cached via res://Icons/Icon_load.gd)
		var icon_box := PanelContainer.new()
		icon_box.custom_minimum_size = Vector2(64, 64)
		icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ib_style := StyleBoxFlat.new()
		ib_style.bg_color = dish.badge_color.darkened(0.45)
		ib_style.border_color = dish.badge_color
		ib_style.set_border_width_all(2)
		ib_style.set_corner_radius_all(14)
		icon_box.add_theme_stylebox_override("panel", ib_style)
		row.add_child(icon_box)

		var icon_stack := Control.new()
		icon_stack.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_box.add_child(icon_stack)

		var model_rect := TextureRect.new()
		model_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		model_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		model_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		model_rect.visible = false
		model_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_stack.add_child(model_rect)

		var icon_lbl := Label.new()
		icon_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
		icon_lbl.text = "🥤" if is_drink else "🍽"
		icon_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		icon_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon_lbl.add_theme_font_size_override("font_size", 26)
		icon_stack.add_child(icon_lbl)

		var dish_scene: PackedScene = dish.hand_food_model if dish.hand_food_model != null else dish.plate_display_model
		if dish_scene != null and _icon_loader_node != null and _icon_loader_node.has_method("apply_model_icon"):
			_icon_loader_node.apply_model_icon(dish.food_id, dish_scene, model_rect, icon_lbl)

		# Dish Info Column
		var info_vbox := VBoxContainer.new()
		info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		info_vbox.add_theme_constant_override("separation", 3)
		info_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(info_vbox)

		var name_lbl := Label.new()
		name_lbl.text = "%s  —  ₹%d" % [dish.food_name, dish.restaurant_buy_price]
		name_lbl.add_theme_font_size_override("font_size", 16)
		name_lbl.add_theme_color_override("font_color", Color.WHITE)
		info_vbox.add_child(name_lbl)

		var stats_lbl := Label.new()
		stats_lbl.text = "🍗 +%d  |  💧 +%d  |  ❤ +%d  |  ⚡ +%d" % [
			int(dish.hunger_restore), int(dish.water_restore), int(dish.hp_restore), int(dish.stamina_restore)
		]
		stats_lbl.add_theme_font_size_override("font_size", 12)
		stats_lbl.add_theme_color_override("font_color", Color(0.68, 0.95, 0.72))
		info_vbox.add_child(stats_lbl)

		var stock_lbl := Label.new()
		stock_lbl.text = "Available Today: %d / %d" % [dish.current_restaurant_stock, dish.max_daily_restaurant_stock]
		stock_lbl.add_theme_font_size_override("font_size", 11)
		stock_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
		info_vbox.add_child(stock_lbl)

		# Action Buttons Column
		var btn_col := VBoxContainer.new()
		btn_col.alignment = BoxContainer.ALIGNMENT_CENTER
		btn_col.add_theme_constant_override("separation", 6)
		row.add_child(btn_col)

		var eat_now_btn := _create_menu_action_btn("🍽 EAT NOW", Color(0.86, 0.42, 0.12), Vector2(118, 42))
		eat_now_btn.pressed.connect(func(): _buy_and_direct_eat(dish))
		btn_col.add_child(eat_now_btn)

		var pack_btn := _create_menu_action_btn("🎒 IN BAG", Color(0.20, 0.64, 0.30), Vector2(118, 38))
		pack_btn.pressed.connect(func(): _buy_and_pack_in_bag(dish))
		btn_col.add_child(pack_btn)


func _create_menu_action_btn(txt: String, bg: Color, min_sz: Vector2) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = min_sz
	btn.focus_mode = Control.FOCUS_NONE
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.add_theme_font_size_override("font_size", 13)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(10)
	var pr := sb.duplicate()
	pr.bg_color = bg.darkened(0.22)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb)
	btn.add_theme_stylebox_override("pressed", pr)
	return btn


func _buy_and_direct_eat(dish: FoodItemData) -> void:
	if player_ref == null:
		return

	var cur_hunger: float = float(player_ref.get("hunger")) if ("hunger" in player_ref) else 100.0
	var cur_water: float = float(player_ref.get("water")) if ("water" in player_ref) else 100.0
	if dish.hunger_restore > 0.0 and cur_hunger >= 85.0 and (dish.water_restore <= 5.0 or cur_water >= 85.0):
		if player_ref.has_method("show_notification"):
			player_ref.show_notification("Abhi bhookh/pyaas nahi lagi hai! 'IN BAG' karke rakh lein.", 2.0)
		return

	var cost: int = dish.restaurant_buy_price
	if int(player_ref.money) < cost:
		if player_ref.has_method("show_notification"):
			player_ref.show_notification("Paise kam hain! ₹%d chahiye." % cost, 1.8)
		return

	dish.current_restaurant_stock = maxi(0, dish.current_restaurant_stock - 1)
	player_ref.money -= cost
	player_ref.hunger = minf(100.0, cur_hunger + dish.hunger_restore)
	player_ref.water = minf(100.0, cur_water + dish.water_restore)
	player_ref.hp = minf(100.0, float(player_ref.hp) + dish.hp_restore)
	var max_stm: float = float(player_ref.get("max_stat_value")) if ("max_stat_value" in player_ref) else 100.0
	player_ref.stamina = minf(max_stm, float(player_ref.stamina) + dish.stamina_restore)

	if player_ref.has_method("_play_sfx"):
		player_ref._play_sfx("eat", 0.05)
	if player_ref.has_method("_update_money_label"):
		player_ref._update_money_label()
	if player_ref.has_method("_update_survival_hud"):
		player_ref._update_survival_hud()
	if player_ref.has_method("save_player_data"):
		player_ref.save_player_data()
	if player_ref.has_method("show_notification"):
		player_ref.show_notification("%s khaya! (-₹%d) | Bhookh +%d" % [dish.food_name, cost, int(dish.hunger_restore)], 2.2)

	_refresh_menu_ui()


func _buy_and_pack_in_bag(dish: FoodItemData) -> void:
	if player_ref == null:
		return

	var cost: int = dish.restaurant_buy_price
	if int(player_ref.money) < cost:
		if player_ref.has_method("show_notification"):
			player_ref.show_notification("Paise kam hain! ₹%d chahiye." % cost, 1.8)
		return

	dish.current_restaurant_stock = maxi(0, dish.current_restaurant_stock - 1)
	player_ref.money -= cost
	if player_ref.has_method("add_item"):
		player_ref.add_item(dish.food_id, dish.food_name, 1, dish.badge_color, false)
	if player_ref.has_method("_update_money_label"):
		player_ref._update_money_label()
	if player_ref.has_method("save_player_data"):
		player_ref.save_player_data()
	if player_ref.has_method("show_notification"):
		player_ref.show_notification("%s Bag mein pack ho gaya! (-₹%d)" % [dish.food_name, cost], 2.0)

	_refresh_menu_ui()
