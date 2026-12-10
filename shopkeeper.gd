extends Node3D

@export_group("Shopkeeper Identity & Animation Names")
@export var shopkeeper_name: String = "Ramesh Kaka (Seed & Mandi)"
@export var interaction_radius: float = 3.2
@export var turn_speed: float = 5.0
@export var anim_idle: String = "Idle"
@export var anim_wave: String = "Wave"
@export var anim_talk: String = "Talk"

@export_group("Master Crops List (Sirf CropData .tres Yahan Daalein)")
@export var all_crops: Array[CropData] = []

const ICON_LOAD_SCRIPT_PATH: String = "res://Icons/Icon_load.gd"

var anim_player: AnimationPlayer = null
var player_ref: Node3D = null
var _icon_loader_node: Node = null
var is_player_near: bool = false
var is_shop_open: bool = false
var current_tab: String = "BUY"

var ui_layer: CanvasLayer
var shop_overlay: PanelContainer
var balance_lbl: Label
var scroll_container: ScrollContainer
var grid_container: GridContainer
var buy_tab_btn: Button
var sell_tab_btn: Button

var _tab_buy_active_sb: StyleBoxFlat
var _tab_sell_active_sb: StyleBoxFlat
var _tab_inactive_sb: StyleBoxFlat


func _ready() -> void:
	anim_player = _find_animation_player(self)
	_play_anim(anim_idle)
	_ensure_icon_loader()
	_build_shopkeeper_ui()
	get_viewport().size_changed.connect(_on_viewport_resized)
	call_deferred("_connect_player")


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


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for child in node.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null


func _play_anim(anim_name: String) -> void:
	if anim_player == null or anim_name == "":
		return
	if anim_player.has_animation(anim_name):
		if anim_player.current_animation != anim_name:
			anim_player.play(anim_name, 0.25)


func _connect_player() -> void:
	player_ref = get_tree().get_first_node_in_group("player") as Node3D
	if player_ref and player_ref.has_signal("interact_pressed"):
		if not player_ref.interact_pressed.is_connected(_on_player_interact):
			player_ref.interact_pressed.connect(_on_player_interact)

	if all_crops.is_empty() and player_ref and "registered_crops" in player_ref:
		all_crops = player_ref.registered_crops


func _process(delta: float) -> void:
	if player_ref == null:
		return

	var flat_self := Vector3(global_position.x, 0.0, global_position.z)
	var flat_player := Vector3(player_ref.global_position.x, 0.0, player_ref.global_position.z)
	var dist := flat_self.distance_to(flat_player)

	if dist <= interaction_radius:
		if not is_player_near:
			is_player_near = true
			if not is_shop_open:
				_play_anim(anim_wave)
			if player_ref.has_method("show_notification"):
				player_ref.show_notification("%s: HAND dabayein baat karne ke liye" % shopkeeper_name, 2.2)

		var dir := (flat_player - flat_self).normalized()
		if dir.length() > 0.01:
			var target_yaw := atan2(dir.x, dir.z)
			rotation.y = lerp_angle(rotation.y, target_yaw, delta * turn_speed)
	else:
		if is_player_near:
			is_player_near = false
			if is_shop_open:
				_close_shop()
			_play_anim(anim_idle)


func _on_player_interact() -> void:
	if not is_player_near or player_ref == null:
		return
	var to_shop := (global_position - player_ref.global_position).normalized()
	var player_forward := -player_ref.global_transform.basis.z
	if player_forward.dot(to_shop) < 0.25 and not is_shop_open:
		return

	if is_shop_open:
		_close_shop()
	else:
		_open_shop()


func _open_shop() -> void:
	is_shop_open = true
	_ensure_icon_loader()
	if all_crops.is_empty() and player_ref and "registered_crops" in player_ref:
		all_crops = player_ref.registered_crops
	shop_overlay.visible = true
	_play_anim(anim_talk)
	_refresh_shop_list()


func _close_shop() -> void:
	is_shop_open = false
	shop_overlay.visible = false
	_play_anim(anim_idle)


func _on_viewport_resized() -> void:
	if is_shop_open and grid_container != null:
		var vp_w: float = get_viewport().get_visible_rect().size.x
		grid_container.columns = 2 if vp_w >= 760.0 else 1


# ==========================================================
# FULL-SCREEN REALISTIC MOBILE TOUCH SHOP & MANDI UI
# ==========================================================
func _build_shopkeeper_ui() -> void:
	_tab_buy_active_sb = StyleBoxFlat.new()
	_tab_buy_active_sb.bg_color = Color(0.18, 0.64, 0.30, 1.0)
	_tab_buy_active_sb.border_color = Color(0.65, 1.0, 0.72, 0.9)
	_tab_buy_active_sb.set_border_width_all(2)
	_tab_buy_active_sb.set_corner_radius_all(12)

	_tab_sell_active_sb = StyleBoxFlat.new()
	_tab_sell_active_sb.bg_color = Color(0.84, 0.48, 0.14, 1.0)
	_tab_sell_active_sb.border_color = Color(1.0, 0.88, 0.50, 0.9)
	_tab_sell_active_sb.set_border_width_all(2)
	_tab_sell_active_sb.set_corner_radius_all(12)

	_tab_inactive_sb = StyleBoxFlat.new()
	_tab_inactive_sb.bg_color = Color(0.15, 0.18, 0.24, 0.95)
	_tab_inactive_sb.set_corner_radius_all(12)

	ui_layer = CanvasLayer.new()
	ui_layer.name = "ShopkeeperFullScreenHUD"
	ui_layer.layer = 20
	add_child(ui_layer)

	shop_overlay = PanelContainer.new()
	shop_overlay.visible = false
	shop_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	shop_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.06, 0.08, 0.11, 0.98)
	bg_sb.set_content_margin_all(18)
	shop_overlay.add_theme_stylebox_override("panel", bg_sb)
	ui_layer.add_child(shop_overlay)

	var main_vbox := VBoxContainer.new()
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_theme_constant_override("separation", 12)
	shop_overlay.add_child(main_vbox)

	# 1. Top Counter Header (Shopkeeper Name + Wallet Pill + Close Button)
	var header_panel := PanelContainer.new()
	var hp_sb := StyleBoxFlat.new()
	hp_sb.bg_color = Color(0.11, 0.14, 0.19, 1.0)
	hp_sb.border_color = Color(0.95, 0.68, 0.20, 0.85)
	hp_sb.set_border_width_all(2)
	hp_sb.set_corner_radius_all(14)
	hp_sb.set_content_margin_all(12)
	header_panel.add_theme_stylebox_override("panel", hp_sb)
	main_vbox.add_child(header_panel)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	header_panel.add_child(header)

	var title_vbox := VBoxContainer.new()
	title_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_vbox.add_theme_constant_override("separation", 2)
	header.add_child(title_vbox)

	var title := Label.new()
	title.text = "🏪 %s" % shopkeeper_name
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.38))
	title_vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Taaza Beej Kharidein Ya Apni Fasal Mandi Rate Par Bechein"
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.add_theme_color_override("font_color", Color(0.72, 0.78, 0.85))
	title_vbox.add_child(subtitle)

	var wallet_pill := PanelContainer.new()
	var wp_sb := StyleBoxFlat.new()
	wp_sb.bg_color = Color(0.08, 0.26, 0.13, 1.0)
	wp_sb.border_color = Color(0.32, 0.88, 0.42, 0.9)
	wp_sb.set_border_width_all(2)
	wp_sb.set_corner_radius_all(12)
	wp_sb.set_content_margin_all(10)
	wallet_pill.add_theme_stylebox_override("panel", wp_sb)
	header.add_child(wallet_pill)

	balance_lbl = Label.new()
	balance_lbl.text = "₹ 500"
	balance_lbl.add_theme_font_size_override("font_size", 18)
	balance_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	wallet_pill.add_child(balance_lbl)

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
	close_btn.pressed.connect(_close_shop)
	header.add_child(close_btn)

	# 2. Large Finger-Friendly BUY / SELL Tabs
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 12)
	main_vbox.add_child(tab_row)

	buy_tab_btn = Button.new()
	buy_tab_btn.text = "🌱 BUY SEEDS (BEEJ KHARIDEIN)"
	buy_tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_tab_btn.custom_minimum_size = Vector2(0, 50)
	buy_tab_btn.focus_mode = Control.FOCUS_NONE
	buy_tab_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	buy_tab_btn.add_theme_font_size_override("font_size", 16)
	buy_tab_btn.pressed.connect(func():
		current_tab = "BUY"
		scroll_container.scroll_vertical = 0
		_refresh_shop_list()
	)
	tab_row.add_child(buy_tab_btn)

	sell_tab_btn = Button.new()
	sell_tab_btn.text = "🌾 SELL CROPS (FASAL BECHEIN)"
	sell_tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_tab_btn.custom_minimum_size = Vector2(0, 50)
	sell_tab_btn.focus_mode = Control.FOCUS_NONE
	sell_tab_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	sell_tab_btn.add_theme_font_size_override("font_size", 16)
	sell_tab_btn.pressed.connect(func():
		current_tab = "SELL"
		scroll_container.scroll_vertical = 0
		_refresh_shop_list()
	)
	tab_row.add_child(sell_tab_btn)

	# 3. Full-Touch ScrollContainer with 26px Thick Mobile Scrollbar
	scroll_container = ScrollContainer.new()
	scroll_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll_container.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll_container.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll_container.scroll_deadzone = 12
	main_vbox.add_child(scroll_container)

	var v_bar := scroll_container.get_v_scroll_bar()
	if v_bar:
		v_bar.custom_minimum_size = Vector2(26, 0)
		var track_sb := StyleBoxFlat.new()
		track_sb.bg_color = Color(0.12, 0.15, 0.20, 0.95)
		track_sb.set_corner_radius_all(12)
		var grab_sb := StyleBoxFlat.new()
		grab_sb.bg_color = Color(0.95, 0.68, 0.20, 0.95)
		grab_sb.set_corner_radius_all(12)
		var grab_hi := grab_sb.duplicate()
		grab_hi.bg_color = Color(1.0, 0.82, 0.35, 1.0)
		v_bar.add_theme_stylebox_override("scroll", track_sb)
		v_bar.add_theme_stylebox_override("grabber", grab_sb)
		v_bar.add_theme_stylebox_override("grabber_highlight", grab_hi)
		v_bar.add_theme_stylebox_override("grabber_pressed", grab_hi)

	var scroll_margin := MarginContainer.new()
	scroll_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_margin.add_theme_constant_override("margin_right", 14)
	scroll_margin.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll_container.add_child(scroll_margin)

	grid_container = GridContainer.new()
	grid_container.columns = 2
	grid_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_container.add_theme_constant_override("h_separation", 12)
	grid_container.add_theme_constant_override("v_separation", 12)
	grid_container.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll_margin.add_child(grid_container)


func _refresh_shop_list() -> void:
	_ensure_icon_loader()
	if player_ref and "money" in player_ref:
		balance_lbl.text = "₹ %d" % int(player_ref.money)

	var vp_w: float = get_viewport().get_visible_rect().size.x
	grid_container.columns = 2 if vp_w >= 760.0 else 1

	var buy_sb := _tab_buy_active_sb if current_tab == "BUY" else _tab_inactive_sb
	var sell_sb := _tab_sell_active_sb if current_tab == "SELL" else _tab_inactive_sb
	buy_tab_btn.add_theme_stylebox_override("normal", buy_sb)
	buy_tab_btn.add_theme_stylebox_override("hover", buy_sb)
	sell_tab_btn.add_theme_stylebox_override("normal", sell_sb)
	sell_tab_btn.add_theme_stylebox_override("hover", sell_sb)

	for child in grid_container.get_children():
		child.queue_free()

	for crop_res in all_crops:
		if crop_res == null:
			continue
		if current_tab == "BUY":
			_add_buy_card(crop_res)
		else:
			_add_sell_card(crop_res)


func _create_3d_logo_box(icon_key: String, scene: PackedScene, badge_col: Color, fallback_emoji: String) -> PanelContainer:
	var icon_box := PanelContainer.new()
	icon_box.custom_minimum_size = Vector2(64, 64)
	icon_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ib_style := StyleBoxFlat.new()
	ib_style.bg_color = badge_col.darkened(0.45)
	ib_style.border_color = badge_col
	ib_style.set_border_width_all(2)
	ib_style.set_corner_radius_all(14)
	icon_box.add_theme_stylebox_override("panel", ib_style)

	var stack := Control.new()
	stack.set_anchors_preset(Control.PRESET_FULL_RECT)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_box.add_child(stack)

	var tex_rect := TextureRect.new()
	tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_rect.visible = false
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(tex_rect)

	var fallback_lbl := Label.new()
	fallback_lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	fallback_lbl.text = fallback_emoji
	fallback_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fallback_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fallback_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fallback_lbl.add_theme_font_size_override("font_size", 26)
	stack.add_child(fallback_lbl)

	if scene != null and _icon_loader_node != null and _icon_loader_node.has_method("apply_model_icon"):
		_icon_loader_node.apply_model_icon(icon_key, scene, tex_rect, fallback_lbl)

	return icon_box


func _add_buy_card(crop_res: CropData) -> void:
	var in_stock: int = crop_res.current_buy_stock
	var owned_seeds: int = int(player_ref.get_item_count(crop_res.seed_item_id)) if (player_ref and player_ref.has_method("get_item_count")) else 0

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var cs := StyleBoxFlat.new()
	cs.bg_color = Color(0.12, 0.20, 0.16, 1.0)
	cs.border_color = crop_res.harvest_badge_color
	cs.set_border_width_all(2)
	cs.set_corner_radius_all(14)
	cs.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", cs)
	grid_container.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(row)

	var seed_scene: PackedScene = crop_res.hand_seed_model if crop_res.hand_seed_model != null else crop_res.stage_4_model
	row.add_child(_create_3d_logo_box(crop_res.seed_item_id, seed_scene, crop_res.harvest_badge_color, "🌱"))

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	info_vbox.add_theme_constant_override("separation", 3)
	info_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info_vbox)

	var name_lbl := Label.new()
	name_lbl.text = "%s Seed  (Bag: %d)" % [crop_res.crop_name, owned_seeds]
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	info_vbox.add_child(name_lbl)

	var price_lbl := Label.new()
	price_lbl.text = "Rate: ₹%d / seed  |  Yield: %d crops" % [crop_res.seed_buy_price, crop_res.harvest_yield]
	price_lbl.add_theme_font_size_override("font_size", 12)
	price_lbl.add_theme_color_override("font_color", Color(0.62, 0.96, 0.68))
	info_vbox.add_child(price_lbl)

	var stock_lbl := Label.new()
	stock_lbl.text = "Aaj Ka Stock: %d / %d" % [in_stock, crop_res.max_daily_buy_stock]
	stock_lbl.add_theme_font_size_override("font_size", 12)
	stock_lbl.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45) if in_stock > 0 else Color(1.0, 0.35, 0.35))
	info_vbox.add_child(stock_lbl)

	var btn_col := VBoxContainer.new()
	btn_col.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_col.add_theme_constant_override("separation", 6)
	row.add_child(btn_col)

	var btn1 := _create_shop_btn(
		"BUY 1 (₹%d)" % crop_res.seed_buy_price if in_stock > 0 else "SOLD OUT",
		Color(0.20, 0.68, 0.30) if in_stock > 0 else Color(0.32, 0.34, 0.38),
		Vector2(118, 42),
		in_stock <= 0
	)
	btn1.pressed.connect(func():
		if player_ref and player_ref.has_method("buy_crop_seed"):
			player_ref.buy_crop_seed(crop_res, 1)
			_refresh_shop_list()
	)
	btn_col.add_child(btn1)

	if in_stock >= 5:
		var btn5 := _create_shop_btn(
			"BUY 5 (₹%d)" % (crop_res.seed_buy_price * 5),
			Color(0.16, 0.54, 0.78),
			Vector2(118, 36),
			false
		)
		btn5.pressed.connect(func():
			if player_ref and player_ref.has_method("buy_crop_seed"):
				player_ref.buy_crop_seed(crop_res, 5)
				_refresh_shop_list()
		)
		btn_col.add_child(btn5)


func _add_sell_card(crop_res: CropData) -> void:
	var bag_qty: int = int(player_ref.get_item_count(crop_res.harvest_item_id)) if (player_ref and player_ref.has_method("get_item_count")) else 0
	var can_sell: int = mini(bag_qty, crop_res.remaining_sell_quota)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var cs := StyleBoxFlat.new()
	cs.bg_color = Color(0.22, 0.17, 0.12, 1.0)
	cs.border_color = Color(0.96, 0.68, 0.24, 0.85)
	cs.set_border_width_all(2)
	cs.set_corner_radius_all(14)
	cs.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", cs)
	grid_container.add_child(card)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	card.add_child(row)

	var harvest_scene: PackedScene = crop_res.hand_harvest_model if crop_res.hand_harvest_model != null else crop_res.stage_4_model
	row.add_child(_create_3d_logo_box(crop_res.harvest_item_id, harvest_scene, crop_res.harvest_badge_color, "🌾"))

	var info_vbox := VBoxContainer.new()
	info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	info_vbox.add_theme_constant_override("separation", 3)
	info_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(info_vbox)

	var name_lbl := Label.new()
	name_lbl.text = "%s  (Bag: %d)" % [crop_res.harvest_display_name, bag_qty]
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	info_vbox.add_child(name_lbl)

	var price_lbl := Label.new()
	price_lbl.text = "Mandi Rate: ₹%d / pc" % crop_res.crop_sell_price
	price_lbl.add_theme_font_size_override("font_size", 13)
	price_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	info_vbox.add_child(price_lbl)

	var quota_lbl := Label.new()
	quota_lbl.text = "Aaj Ki Mandi Limit: %d / %d" % [crop_res.remaining_sell_quota, crop_res.max_daily_sell_quota]
	quota_lbl.add_theme_font_size_override("font_size", 12)
	quota_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45) if crop_res.remaining_sell_quota > 0 else Color(1.0, 0.35, 0.35))
	info_vbox.add_child(quota_lbl)

	var btn_col := VBoxContainer.new()
	btn_col.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_col.add_theme_constant_override("separation", 6)
	row.add_child(btn_col)

	var sell_all_lbl: String = ""
	var is_disabled: bool = false
	var btn_col_bg := Color(0.86, 0.48, 0.14)

	if crop_res.remaining_sell_quota <= 0:
		sell_all_lbl = "LIMIT FULL"
		is_disabled = true
		btn_col_bg = Color(0.32, 0.34, 0.38)
	elif can_sell <= 0:
		sell_all_lbl = "NO CROP"
		is_disabled = true
		btn_col_bg = Color(0.32, 0.34, 0.38)
	else:
		sell_all_lbl = "SELL %d (₹%d)" % [can_sell, can_sell * crop_res.crop_sell_price]

	var sell_btn := _create_shop_btn(sell_all_lbl, btn_col_bg, Vector2(124, 46), is_disabled)
	sell_btn.pressed.connect(func():
		if player_ref and player_ref.has_method("sell_harvested_crop"):
			player_ref.sell_harvested_crop(crop_res, can_sell)
			_refresh_shop_list()
	)
	btn_col.add_child(sell_btn)

	if can_sell > 1:
		var sell1_btn := _create_shop_btn(
			"SELL 1 (₹%d)" % crop_res.crop_sell_price,
			Color(0.22, 0.62, 0.30),
			Vector2(124, 34),
			false
		)
		sell1_btn.pressed.connect(func():
			if player_ref and player_ref.has_method("sell_harvested_crop"):
				player_ref.sell_harvested_crop(crop_res, 1)
				_refresh_shop_list()
		)
		btn_col.add_child(sell1_btn)


func _create_shop_btn(txt: String, bg: Color, min_sz: Vector2, is_disabled: bool) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.disabled = is_disabled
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
