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

var anim_player: AnimationPlayer = null
var player_ref: Node3D = null
var is_player_near: bool = false
var is_shop_open: bool = false
var current_tab: String = "BUY"

var ui_layer: CanvasLayer
var shop_panel: PanelContainer
var balance_lbl: Label
var list_vbox: VBoxContainer
var buy_tab_btn: Button
var sell_tab_btn: Button

func _ready() -> void:
	anim_player = _find_animation_player(self)
	_play_anim(anim_idle)
	_build_shopkeeper_ui()
	call_deferred("_connect_player")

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

	# Agar Shopkeeper ki list khali hai to Player ke registered_crops se le lega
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
	shop_panel.visible = true
	_play_anim(anim_talk)
	_refresh_shop_list()

func _close_shop() -> void:
	is_shop_open = false
	shop_panel.visible = false
	_play_anim(anim_idle)

func _build_shopkeeper_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.name = "ShopkeeperCounterHUD"
	ui_layer.layer = 12
	add_child(ui_layer)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(center)

	shop_panel = PanelContainer.new()
	shop_panel.visible = false
	shop_panel.custom_minimum_size = Vector2(480, 390)
	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.11, 0.14, 0.18, 0.96)
	pstyle.border_color = Color(0.95, 0.68, 0.20, 1.0)
	pstyle.set_border_width_all(3)
	pstyle.set_corner_radius_all(16)
	pstyle.set_content_margin_all(16)
	shop_panel.add_theme_stylebox_override("panel", pstyle)
	center.add_child(shop_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	shop_panel.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)

	var title := Label.new()
	title.text = shopkeeper_name
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.35))
	header.add_child(title)

	balance_lbl = Label.new()
	balance_lbl.text = "₹ 500"
	balance_lbl.add_theme_font_size_override("font_size", 16)
	balance_lbl.add_theme_color_override("font_color", Color(0.45, 1.0, 0.55))
	header.add_child(balance_lbl)

	var close_btn := Button.new()
	close_btn.text = " X "
	close_btn.custom_minimum_size = Vector2(38, 34)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(_close_shop)
	header.add_child(close_btn)

	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 10)
	vbox.add_child(tab_row)

	buy_tab_btn = Button.new()
	buy_tab_btn.text = "BUY SEEDS"
	buy_tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_tab_btn.custom_minimum_size = Vector2(0, 38)
	buy_tab_btn.focus_mode = Control.FOCUS_NONE
	buy_tab_btn.pressed.connect(func():
		current_tab = "BUY"
		_refresh_shop_list()
	)
	tab_row.add_child(buy_tab_btn)

	sell_tab_btn = Button.new()
	sell_tab_btn.text = "SELL CROPS"
	sell_tab_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_tab_btn.custom_minimum_size = Vector2(0, 38)
	sell_tab_btn.focus_mode = Control.FOCUS_NONE
	sell_tab_btn.pressed.connect(func():
		current_tab = "SELL"
		_refresh_shop_list()
	)
	tab_row.add_child(sell_tab_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	list_vbox = VBoxContainer.new()
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(list_vbox)

func _refresh_shop_list() -> void:
	if player_ref and "money" in player_ref:
		balance_lbl.text = "₹ %d" % int(player_ref.money)

	buy_tab_btn.modulate = Color(0.55, 1.0, 0.65) if current_tab == "BUY" else Color(0.75, 0.75, 0.75)
	sell_tab_btn.modulate = Color(1.0, 0.85, 0.45) if current_tab == "SELL" else Color(0.75, 0.75, 0.75)

	for child in list_vbox.get_children():
		child.queue_free()

	for crop_res in all_crops:
		if crop_res == null:
			continue
		if current_tab == "BUY":
			_add_buy_row(crop_res)
		else:
			_add_sell_row(crop_res)

func _add_buy_row(crop_res: CropData) -> void:
	var card := PanelContainer.new()
	var cs := StyleBoxFlat.new()
	cs.bg_color = Color(0.16, 0.22, 0.26, 1.0)
	cs.set_corner_radius_all(10)
	cs.set_content_margin_all(10)
	card.add_theme_stylebox_override("panel", cs)
	list_vbox.add_child(card)

	var row := HBoxContainer.new()
	card.add_child(row)

	var lbl := Label.new()
	lbl.text = "%s Seed  —  ₹%d\nDaily Stock: %d / %d" % [
		crop_res.crop_name,
		crop_res.seed_buy_price,
		crop_res.current_buy_stock,
		crop_res.max_daily_buy_stock
	]
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(lbl)

	var btn := Button.new()
	btn.text = "BUY 1" if crop_res.current_buy_stock > 0 else "SOLD OUT"
	btn.disabled = (crop_res.current_buy_stock <= 0)
	btn.custom_minimum_size = Vector2(96, 38)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func():
		if player_ref and player_ref.has_method("buy_crop_seed"):
			player_ref.buy_crop_seed(crop_res, 1)
			_refresh_shop_list()
	)
	row.add_child(btn)

func _add_sell_row(crop_res: CropData) -> void:
	var bag_qty := int(player_ref.get_item_count(crop_res.harvest_item_id)) if (player_ref and player_ref.has_method("get_item_count")) else 0
	var can_sell := mini(bag_qty, crop_res.remaining_sell_quota)

	var card := PanelContainer.new()
	var cs := StyleBoxFlat.new()
	cs.bg_color = Color(0.22, 0.19, 0.16, 1.0)
	cs.set_corner_radius_all(10)
	cs.set_content_margin_all(10)
	card.add_theme_stylebox_override("panel", cs)
	list_vbox.add_child(card)

	var row := HBoxContainer.new()
	card.add_child(row)

	var lbl := Label.new()
	lbl.text = "%s  —  ₹%d/pc\nBag: %d  |  Mandi Limit: %d / %d" % [
		crop_res.harvest_display_name,
		crop_res.crop_sell_price,
		bag_qty,
		crop_res.remaining_sell_quota,
		crop_res.max_daily_sell_quota
	]
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(lbl)

	var btn := Button.new()
	if crop_res.remaining_sell_quota <= 0:
		btn.text = "LIMIT FULL"
		btn.disabled = true
	elif can_sell <= 0:
		btn.text = "NO CROP"
		btn.disabled = true
	else:
		btn.text = "SELL (%d)" % can_sell
		btn.disabled = false

	btn.custom_minimum_size = Vector2(104, 38)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func():
		if player_ref and player_ref.has_method("sell_harvested_crop"):
			player_ref.sell_harvested_crop(crop_res, can_sell)
			_refresh_shop_list()
	)
	row.add_child(btn)
