extends Node

@export_group("Pre-Installed System Apps")
@export var preinstalled_apps: Array[BasePhoneApp] = []

@export_group("Google Play Store Apps (Inspector mein YT, Insta, etc. Select Karein)")
@export var play_store_catalog: Array[BasePhoneApp] = []

var installed_app_list: Array[BasePhoneApp] = []
var player_ref: Node = null
var day_night_ref: Node = null
var mount_point: Control = null

var status_time_lbl: Label
var home_grid_scroll: ScrollContainer
var app_grid: GridContainer
var app_container: Control
var top_nav_bar: HBoxContainer
var active_app_title: Label
var uninstall_popup: PanelContainer
var target_uninstall_app: BasePhoneApp = null

# Long-Press Tracking
var holding_app: BasePhoneApp = null
var hold_timer: float = 0.0
var long_press_triggered: bool = false
const LONG_PRESS_DURATION := 0.55

func _ready() -> void:
	add_to_group("phone_os")
	call_deferred("_boot_phone_os")

func _boot_phone_os() -> void:
	var players := get_tree().get_nodes_in_group("player")
	player_ref = players[0] if players.size() > 0 else get_parent()
	day_night_ref = get_tree().get_first_node_in_group("day_night_system")

	if player_ref and "phone_screen_container" in player_ref:
		mount_point = player_ref.phone_screen_container

	if mount_point == null:
		return

	installed_app_list.clear()
	for a in preinstalled_apps:
		if a != null and not _is_app_installed(a.app_id):
			installed_app_list.append(a)

	_build_phone_shell()

# ==========================================================
# SAVE & LOAD EXPORT / IMPORT FOR INSTALLED PHONE APPS
# ==========================================================
func export_save_state() -> Array[String]:
	var ids: Array[String] = []
	for app in installed_app_list:
		if app != null:
			ids.append(app.app_id)
	return ids

func import_save_state(saved_ids: Array[String]) -> void:
	if saved_ids.is_empty():
		return
	installed_app_list.clear()
	var pool: Array[BasePhoneApp] = []
	pool.append_array(preinstalled_apps)
	pool.append_array(play_store_catalog)

	for id_str in saved_ids:
		for candidate in pool:
			if candidate != null and candidate.app_id == id_str and not _is_app_installed(candidate.app_id):
				installed_app_list.append(candidate)
				break

	if app_grid != null:
		_close_active_app()

func _process(delta: float) -> void:
	if status_time_lbl and day_night_ref and day_night_ref.has_method("get_formatted_time"):
		status_time_lbl.text = day_night_ref.get_formatted_time()

	# Long-Press Timer for Uninstall Popup
	if holding_app != null and not long_press_triggered:
		hold_timer += delta
		if hold_timer >= LONG_PRESS_DURATION:
			long_press_triggered = true
			if holding_app.can_uninstall:
				_show_uninstall_dialog(holding_app)
			elif player_ref and player_ref.has_method("show_notification"):
				player_ref.show_notification("System app uninstall nahi ho sakta!")

# ==========================================================
# 1. PHONE HOME SCREEN + PLAY STORE + UNINSTALL POPUP
# ==========================================================
func _build_phone_shell() -> void:
	for c in mount_point.get_children():
		c.queue_free()

	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_vbox.add_theme_constant_override("separation", 6)
	mount_point.add_child(root_vbox)

	# Status Bar
	var status_bar := PanelContainer.new()
	var sb_style := StyleBoxFlat.new()
	sb_style.bg_color = Color(0.07, 0.09, 0.13, 0.95); sb_style.set_corner_radius_all(12); sb_style.set_content_margin_all(6)
	status_bar.add_theme_stylebox_override("panel", sb_style)
	root_vbox.add_child(status_bar)

	var s_row := HBoxContainer.new()
	status_bar.add_child(s_row)

	status_time_lbl = Label.new()
	status_time_lbl.text = "DAY 1 | 07:00 AM"
	status_time_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_time_lbl.add_theme_font_size_override("font_size", 11)
	s_row.add_child(status_time_lbl)

	var bat_lbl := Label.new()
	bat_lbl.text = "5G 100%"
	bat_lbl.add_theme_font_size_override("font_size", 11)
	bat_lbl.add_theme_color_override("font_color", Color(0.35, 0.95, 0.45))
	s_row.add_child(bat_lbl)

	# Top App Navigation Bar
	top_nav_bar = HBoxContainer.new()
	top_nav_bar.visible = false
	root_vbox.add_child(top_nav_bar)

	var back_btn := Button.new()
	back_btn.text = " < Home "
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.add_theme_font_size_override("font_size", 12)
	back_btn.pressed.connect(_close_active_app)
	top_nav_bar.add_child(back_btn)

	active_app_title = Label.new()
	active_app_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	active_app_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	active_app_title.add_theme_font_size_override("font_size", 14)
	active_app_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.30))
	top_nav_bar.add_child(active_app_title)

	# Home Screen Grid
	home_grid_scroll = ScrollContainer.new()
	home_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(home_grid_scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 10)
	home_grid_scroll.add_child(margin)

	app_grid = GridContainer.new()
	app_grid.columns = 2
	app_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	app_grid.add_theme_constant_override("h_separation", 14)
	app_grid.add_theme_constant_override("v_separation", 14)
	margin.add_child(app_grid)

	# Running App Viewport Container
	app_container = Control.new()
	app_container.visible = false
	app_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_child(app_container)

	# Long-Press Uninstall Overlay Dialog
	_build_uninstall_overlay()
	_refresh_home_screen()

func _refresh_home_screen() -> void:
	for c in app_grid.get_children():
		c.queue_free()

	app_grid.add_child(_create_play_store_tile())

	for app_res in installed_app_list:
		if app_res != null:
			app_grid.add_child(_create_installed_app_tile(app_res))

func _create_play_store_tile() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 4)

	var btn := Button.new()
	btn.text = "▶+"
	btn.custom_minimum_size = Vector2(70, 70)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 24)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.62, 0.52); sb.border_color = Color.WHITE
	sb.set_border_width_all(2); sb.set_corner_radius_all(18)
	btn.add_theme_stylebox_override("normal", sb); btn.add_theme_stylebox_override("hover", sb)
	btn.pressed.connect(_open_google_play_store)
	box.add_child(btn)

	var lbl := Label.new()
	lbl.text = "Play Store"
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 12)
	box.add_child(lbl)
	return box

func _create_installed_app_tile(app_res: BasePhoneApp) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 4)

	var btn := Button.new()
	btn.text = app_res.icon_symbol
	btn.custom_minimum_size = Vector2(70, 70)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 26)

	var sb := StyleBoxFlat.new()
	sb.bg_color = app_res.icon_bg_color; sb.border_color = Color(1, 1, 1, 0.65)
	sb.set_border_width_all(2); sb.set_corner_radius_all(18)
	btn.add_theme_stylebox_override("normal", sb); btn.add_theme_stylebox_override("hover", sb)

	var ar := app_res
	btn.button_down.connect(func():
		holding_app = ar
		hold_timer = 0.0
		long_press_triggered = false
	)
	btn.button_up.connect(func():
		if holding_app == ar and not long_press_triggered:
			_launch_app_resource(ar)
		holding_app = null
		hold_timer = 0.0
	)
	box.add_child(btn)

	var lbl := Label.new()
	lbl.text = app_res.app_name
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 12)
	box.add_child(lbl)
	return box

# ==========================================================
# 2. INBUILT GOOGLE PLAY STORE (DOWNLOAD & INSTALL APPS)
# ==========================================================
func _open_google_play_store() -> void:
	home_grid_scroll.visible = false
	top_nav_bar.visible = true
	app_container.visible = true
	active_app_title.text = "Google Play Store"

	for c in app_container.get_children():
		c.queue_free()

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	app_container.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	if play_store_catalog.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "PhoneOS Inspector mein 'Play Store Catalog' array mein Apps add karein!"
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 12)
		list.add_child(empty_lbl)
		return

	for app_res in play_store_catalog:
		if app_res == null:
			continue
		var card := PanelContainer.new()
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(0.16, 0.20, 0.28, 1.0); cs.set_corner_radius_all(12); cs.set_content_margin_all(8)
		card.add_theme_stylebox_override("panel", cs)
		list.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)

		var icon_lbl := Label.new()
		icon_lbl.text = app_res.icon_symbol
		icon_lbl.add_theme_font_size_override("font_size", 24)
		row.add_child(icon_lbl)

		var info_lbl := Label.new()
		info_lbl.text = "%s\n%s" % [app_res.app_name, app_res.app_size_mb]
		info_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(info_lbl)

		var already := _is_app_installed(app_res.app_id)
		var inst_btn := Button.new()
		inst_btn.text = "OPEN" if already else "INSTALL"
		inst_btn.focus_mode = Control.FOCUS_NONE
		inst_btn.add_theme_font_size_override("font_size", 11)
		var ar := app_res
		inst_btn.pressed.connect(func():
			if _is_app_installed(ar.app_id):
				_launch_app_resource(ar)
			else:
				inst_btn.text = "INSTALLING..."
				inst_btn.disabled = true
				await get_tree().create_timer(0.8).timeout
				install_app(ar)
				_open_google_play_store()
		)
		row.add_child(inst_btn)

func install_app(app_res: BasePhoneApp) -> void:
	if app_res == null or _is_app_installed(app_res.app_id):
		return
	installed_app_list.append(app_res)
	_refresh_home_screen()
	var sm := get_node_or_null("/root/SaveManager")
	if sm:
		sm.save_full_game(sm.active_slot, true)
	if player_ref and player_ref.has_method("show_notification"):
		player_ref.show_notification("%s Installed on Phone!" % app_res.app_name)

func uninstall_app(app_res: BasePhoneApp) -> void:
	if app_res == null:
		return
	for i in range(installed_app_list.size() - 1, -1, -1):
		if installed_app_list[i].app_id == app_res.app_id:
			installed_app_list.remove_at(i)
	_refresh_home_screen()
	var sm := get_node_or_null("/root/SaveManager")
	if sm:
		sm.save_full_game(sm.active_slot, true)
	if player_ref and player_ref.has_method("show_notification"):
		player_ref.show_notification("%s Uninstalled!" % app_res.app_name)

func _is_app_installed(id: String) -> bool:
	for a in installed_app_list:
		if a != null and a.app_id == id:
			return true
	return false

# ==========================================================
# 3. LAUNCH INBUILT APP RESOURCE UI + WORK
# ==========================================================
func _launch_app_resource(app_res: BasePhoneApp) -> void:
	home_grid_scroll.visible = false
	top_nav_bar.visible = true
	app_container.visible = true
	active_app_title.text = app_res.app_name

	for c in app_container.get_children():
		c.queue_free()

	app_res.build_app_ui(app_container, player_ref, day_night_ref, self)

func _close_active_app() -> void:
	for c in app_container.get_children():
		c.queue_free()
	app_container.visible = false
	top_nav_bar.visible = false
	home_grid_scroll.visible = true
	_refresh_home_screen()

# ==========================================================
# 4. LONG-PRESS UNINSTALL CONFIRMATION DIALOG
# ==========================================================
func _build_uninstall_overlay() -> void:
	uninstall_popup = PanelContainer.new()
	uninstall_popup.visible = false
	uninstall_popup.set_anchors_preset(Control.PRESET_CENTER)
	uninstall_popup.custom_minimum_size = Vector2(220, 120)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.14, 0.16, 0.22, 0.98)
	st.border_color = Color(0.95, 0.28, 0.28, 1.0)
	st.set_border_width_all(2); st.set_corner_radius_all(14); st.set_content_margin_all(12)
	uninstall_popup.add_theme_stylebox_override("panel", st)
	mount_point.add_child(uninstall_popup)

	var vbox := VBoxContainer.new(); vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 10)
	uninstall_popup.add_child(vbox)

	var title := Label.new()
	title.name = "TitleLbl"
	title.text = "Uninstall App?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 14)
	vbox.add_child(title)

	var row := HBoxContainer.new(); row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	vbox.add_child(row)

	var yes_btn := Button.new()
	yes_btn.text = "UNINSTALL"
	yes_btn.focus_mode = Control.FOCUS_NONE
	var yst := StyleBoxFlat.new(); yst.bg_color = Color(0.85, 0.18, 0.18); yst.set_corner_radius_all(8)
	yes_btn.add_theme_stylebox_override("normal", yst)
	yes_btn.pressed.connect(func():
		if target_uninstall_app != null:
			uninstall_app(target_uninstall_app)
			target_uninstall_app = null
		uninstall_popup.visible = false
	)
	row.add_child(yes_btn)

	var no_btn := Button.new()
	no_btn.text = "CANCEL"
	no_btn.focus_mode = Control.FOCUS_NONE
	no_btn.pressed.connect(func():
		target_uninstall_app = null
		uninstall_popup.visible = false
	)
	row.add_child(no_btn)

func _show_uninstall_dialog(app_res: BasePhoneApp) -> void:
	target_uninstall_app = app_res
	var lbl := uninstall_popup.get_node("VBoxContainer/TitleLbl") as Label
	if lbl:
		lbl.text = "Uninstall %s?" % app_res.app_name
	uninstall_popup.visible = true
