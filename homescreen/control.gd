extends Control

const GAME_SCENE_PATH: String = "res://world/world.res"
const FALLBACK_SCENE_PATH: String = "res://world/world.tscn"

const COL_FS_ORANGE := Color("#f39c12")
const COL_FS_ORANGE_BRIGHT := Color("#ffa000")
const COL_LEFT_GLASS := Color(0.12, 0.15, 0.18, 0.62)
const COL_RIGHT_GLASS := Color(0.08, 0.10, 0.12, 0.48)
const COL_SLOT_SELECTED := Color(1.0, 1.0, 1.0, 0.32)
const COL_SLOT_NORMAL := Color(0.05, 0.07, 0.09, 0.45)

var _selected_menu: String = "CAREER"
var _selected_slot: int = 0

var _career_btn: Button
var _achievements_btn: Button
var _credits_btn: Button

var _right_career_panel: Control
var _right_info_panel: PanelContainer
var _right_margin: MarginContainer
var _info_title: Label
var _info_body: Label

var _delete_pill: Button
var _continue_pill: Button

var _slot_buttons: Array[Button] = []
var _slot_data: Array[Dictionary] = [
	{"code": "A", "title": "NEW GAME", "sub": "Empty Slot - Start New Farm", "has_save": false},
	{"code": "B", "title": "NEW GAME", "sub": "Empty Slot - Start New Farm", "has_save": false},
	{"code": "C", "title": "NEW GAME", "sub": "Empty Slot - Start New Farm", "has_save": false}
]

var _loading_overlay: PanelContainer
var _loading_bar: ProgressBar
var _loading_percent: Label
var _loading_status: Label
var _tip_label: Label

var _is_loading: bool = false
var _active_load_path: String = ""
var _progress: Array = []

var _tips: Array[String] = [
	"TIP: Khet ki jutaai (Cultivating) ke baad seed drill se bijai karein.",
	"TIP: Fasal pakne par Harvester se kataai karke Grain Silo mein store karein.",
	"TIP: Seed Shop se tamatar aur nayi faslon ke beej kharidein.",
	"TIP: Left side bars mein HP, Stamina, Hunger aur Water ka dhyan rakhein!"
]

func _ready() -> void:
	Engine.max_fps = 60
	_ensure_save_manager_autoload()
	_configure_expand_mode()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	
	_build_scenic_backdrop()
	_build_split_layout()
	_build_loading_overlay()
	
	get_viewport().size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()
	
	_refresh_all_save_slots()
	_switch_menu("CAREER")
	_select_slot(0)

# Auto-inject SaveManager at /root/SaveManager if user forgot Project Settings -> Autoload!
func _ensure_save_manager_autoload() -> void:
	if get_tree().root.get_node_or_null("SaveManager") == null:
		var sm_script := load("res://world/player/save_maneger.gd")
		if sm_script:
			var sm_node: Node = sm_script.new()
			sm_node.name = "SaveManager"
			get_tree().root.add_child.call_deferred(sm_node)

func _read_slot_summary_direct(code: String) -> PlayerSaveData:
	var path := "user://player_save_%s.tres" % code
	if FileAccess.file_exists(path) or ResourceLoader.exists(path):
		return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PlayerSaveData
	return null

func _delete_slot_direct(code: String) -> void:
	var path := "user://player_save_%s.tres" % code
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var sm := get_tree().root.get_node_or_null("SaveManager")
	if sm and sm.has_method("delete_slot"):
		sm.delete_slot(code)

func _configure_expand_mode() -> void:
	var root_win := get_tree().root
	root_win.content_scale_size = Vector2i(1280, 720)
	root_win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root_win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND

func _on_viewport_resized() -> void:
	if _right_margin == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var pad_x := clampi(int(vp.x * 0.032), 24, 52)
	var pad_y := clampi(int(vp.y * 0.055), 24, 56)
	_right_margin.add_theme_constant_override("margin_left", pad_x)
	_right_margin.add_theme_constant_override("margin_right", pad_x)
	_right_margin.add_theme_constant_override("margin_top", pad_y)
	_right_margin.add_theme_constant_override("margin_bottom", int(pad_y * 0.75))

func _build_scenic_backdrop() -> void:
	var sky := ColorRect.new()
	sky.color = Color("#4a89dc")
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(sky)
	
	var mountain := ColorRect.new()
	mountain.color = Color("#5d7b93")
	mountain.anchor_top = 0.52
	mountain.anchor_right = 1.0
	mountain.anchor_bottom = 1.0
	mountain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(mountain)
	
	var meadow := ColorRect.new()
	meadow.color = Color("#5b8a3c")
	meadow.anchor_top = 0.62
	meadow.anchor_right = 1.0
	meadow.anchor_bottom = 1.0
	meadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(meadow)
	
	var wheat_field := ColorRect.new()
	wheat_field.color = Color("#c88a36")
	wheat_field.anchor_top = 0.70
	wheat_field.anchor_right = 1.0
	wheat_field.anchor_bottom = 1.0
	wheat_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wheat_field)
	
	var road := ColorRect.new()
	road.color = Color("#6e5d4f")
	road.anchor_top = 0.88
	road.anchor_right = 1.0
	road.anchor_bottom = 1.0
	road.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(road)

func _build_split_layout() -> void:
	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", 0)
	add_child(hbox)
	
	var left_panel := PanelContainer.new()
	left_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_panel.size_flags_stretch_ratio = 0.35
	left_panel.add_theme_stylebox_override("panel", _make_box(COL_LEFT_GLASS, Color(1, 1, 1, 0.15), 0, 0, 1))
	hbox.add_child(left_panel)
	
	var left_vbox := VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 10)
	left_panel.add_child(left_vbox)
	
	var logo_margin := MarginContainer.new()
	logo_margin.add_theme_constant_override("margin_left", 28)
	logo_margin.add_theme_constant_override("margin_right", 20)
	logo_margin.add_theme_constant_override("margin_top", 38)
	logo_margin.add_theme_constant_override("margin_bottom", 36)
	left_vbox.add_child(logo_margin)
	
	var logo_vbox := VBoxContainer.new()
	logo_vbox.add_theme_constant_override("separation", -4)
	logo_margin.add_child(logo_vbox)
	
	var title_top := Label.new()
	title_top.text = "My Ghop Ghop"
	title_top.add_theme_font_size_override("font_size", 40)
	title_top.add_theme_color_override("font_color", Color.WHITE)
	title_top.add_theme_color_override("font_outline_color", Color("#111111"))
	title_top.add_theme_constant_override("outline_size", 7)
	logo_vbox.add_child(title_top)
	
	var title_bottom_row := HBoxContainer.new()
	title_bottom_row.add_theme_constant_override("separation", 10)
	logo_vbox.add_child(title_bottom_row)
	
	var title_sim := Label.new()
	title_sim.text = "Farm Simulator"
	title_sim.add_theme_font_size_override("font_size", 38)
	title_sim.add_theme_color_override("font_color", Color.WHITE)
	title_sim.add_theme_color_override("font_outline_color", Color("#111111"))
	title_sim.add_theme_constant_override("outline_size", 7)
	title_bottom_row.add_child(title_sim)
	
	var badge_box := PanelContainer.new()
	badge_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge_box.add_theme_stylebox_override("panel", _make_box(COL_FS_ORANGE, Color.WHITE, 2, 6))
	title_bottom_row.add_child(badge_box)
	
	var badge_lbl := Label.new()
	badge_lbl.text = " 26 "
	badge_lbl.add_theme_font_size_override("font_size", 26)
	badge_lbl.add_theme_color_override("font_color", Color.WHITE)
	badge_box.add_child(badge_lbl)
	
	_career_btn = _create_left_nav_btn("CAREER")
	_career_btn.pressed.connect(func(): _switch_menu("CAREER"))
	left_vbox.add_child(_career_btn)
	
	_achievements_btn = _create_left_nav_btn("ACHIEVEMENTS")
	_achievements_btn.pressed.connect(func(): _switch_menu("ACHIEVEMENTS"))
	left_vbox.add_child(_achievements_btn)
	
	_credits_btn = _create_left_nav_btn("CREDITS")
	_credits_btn.pressed.connect(func(): _switch_menu("CREDITS"))
	left_vbox.add_child(_credits_btn)
	
	var right_area := PanelContainer.new()
	right_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_area.size_flags_stretch_ratio = 0.65
	right_area.add_theme_stylebox_override("panel", _make_box(COL_RIGHT_GLASS, Color.TRANSPARENT, 0, 0))
	hbox.add_child(right_area)
	
	_right_margin = MarginContainer.new()
	_right_margin.add_theme_constant_override("margin_left", 42)
	_right_margin.add_theme_constant_override("margin_right", 42)
	_right_margin.add_theme_constant_override("margin_top", 50)
	_right_margin.add_theme_constant_override("margin_bottom", 36)
	right_area.add_child(_right_margin)
	
	_right_career_panel = VBoxContainer.new()
	_right_career_panel.visible = true
	_right_career_panel.alignment = BoxContainer.ALIGNMENT_END
	_right_career_panel.add_theme_constant_override("separation", 14)
	_right_margin.add_child(_right_career_panel)
	
	var slots_vbox := VBoxContainer.new()
	slots_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	slots_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	slots_vbox.add_theme_constant_override("separation", 12)
	_right_career_panel.add_child(slots_vbox)
	
	for i in range(3):
		var slot_btn := _create_save_slot_card(i)
		slots_vbox.add_child(slot_btn)
		_slot_buttons.append(slot_btn)
	
	var bottom_pills := HBoxContainer.new()
	bottom_pills.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_pills.add_theme_constant_override("separation", 14)
	_right_career_panel.add_child(bottom_pills)
	
	var back_pill := _create_pill_button("<  BACK", Color(0.15, 0.18, 0.22, 0.75))
	back_pill.pressed.connect(_hide_right_panels)
	bottom_pills.add_child(back_pill)
	
	_delete_pill = _create_pill_button("DELETE", Color(0.58, 0.16, 0.16, 0.88))
	_delete_pill.pressed.connect(_delete_selected_slot)
	bottom_pills.add_child(_delete_pill)
	
	_continue_pill = _create_pill_button("CONTINUE >", Color(0.22, 0.58, 0.24, 0.92))
	_continue_pill.pressed.connect(_start_loading_selected_slot)
	bottom_pills.add_child(_continue_pill)
	
	_right_info_panel = PanelContainer.new()
	_right_info_panel.visible = false
	_right_info_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_right_info_panel.add_theme_stylebox_override("panel", _make_box(Color(0.08, 0.10, 0.13, 0.85), Color(1, 1, 1, 0.2), 1, 10))
	_right_margin.add_child(_right_info_panel)
	
	var info_margin := MarginContainer.new()
	info_margin.add_theme_constant_override("margin_left", 28)
	info_margin.add_theme_constant_override("margin_right", 28)
	info_margin.add_theme_constant_override("margin_top", 24)
	info_margin.add_theme_constant_override("margin_bottom", 24)
	_right_info_panel.add_child(info_margin)
	
	var info_vbox := VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", 12)
	info_margin.add_child(info_vbox)
	
	_info_title = Label.new()
	_info_title.add_theme_font_size_override("font_size", 24)
	_info_title.add_theme_color_override("font_color", COL_FS_ORANGE)
	info_vbox.add_child(_info_title)
	
	_info_body = Label.new()
	_info_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_body.add_theme_font_size_override("font_size", 17)
	_info_body.add_theme_color_override("font_color", Color.WHITE)
	info_vbox.add_child(_info_body)

func _build_loading_overlay() -> void:
	_loading_overlay = PanelContainer.new()
	_loading_overlay.visible = false
	_loading_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loading_overlay.add_theme_stylebox_override("panel", _make_box(Color("#0d1117"), Color.TRANSPARENT, 0, 0))
	add_child(_loading_overlay)
	
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 50)
	margin.add_theme_constant_override("margin_right", 50)
	margin.add_theme_constant_override("margin_top", 44)
	margin.add_theme_constant_override("margin_bottom", 36)
	_loading_overlay.add_child(margin)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	margin.add_child(vbox)
	
	var center_box := VBoxContainer.new()
	center_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_box.alignment = BoxContainer.ALIGNMENT_CENTER
	center_box.add_theme_constant_override("separation", 12)
	vbox.add_child(center_box)
	
	var map_lbl := Label.new()
	map_lbl.text = "Welcome to Ghop Ghop Farm  -  LOADING WORLD"
	map_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	map_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_lbl.add_theme_font_size_override("font_size", 28)
	map_lbl.add_theme_color_override("font_color", Color.WHITE)
	center_box.add_child(map_lbl)
	
	_tip_label = Label.new()
	_tip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_label.add_theme_font_size_override("font_size", 17)
	_tip_label.add_theme_color_override("font_color", COL_FS_ORANGE)
	center_box.add_child(_tip_label)
	
	var status_row := HBoxContainer.new()
	vbox.add_child(status_row)
	
	_loading_status = Label.new()
	_loading_status.text = "Loading farm map..."
	_loading_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loading_status.add_theme_font_size_override("font_size", 16)
	status_row.add_child(_loading_status)
	
	_loading_percent = Label.new()
	_loading_percent.text = "0%"
	_loading_percent.add_theme_font_size_override("font_size", 18)
	_loading_percent.add_theme_color_override("font_color", COL_FS_ORANGE)
	status_row.add_child(_loading_percent)
	
	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(0, 14)
	_loading_bar.show_percentage = false
	_loading_bar.add_theme_stylebox_override("background", _make_box(Color("#21262d"), Color.TRANSPARENT, 0, 7))
	_loading_bar.add_theme_stylebox_override("fill", _make_box(COL_FS_ORANGE, Color.TRANSPARENT, 0, 7))
	vbox.add_child(_loading_bar)

func _create_left_nav_btn(txt: String) -> Button:
	var btn := Button.new()
	btn.text = "     " + txt
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(0, 56)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 20)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn

func _create_save_slot_card(index: int) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 82)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.pressed.connect(func(): _select_slot(index))
	
	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 18)
	btn.add_child(hbox)
	
	var left_pad := Control.new()
	left_pad.custom_minimum_size = Vector2(6, 0)
	left_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(left_pad)
	
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(54, 54)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_stylebox_override("panel", _make_box(Color.WHITE, Color("#cccccc"), 1, 6))
	hbox.add_child(badge)
	
	var code_lbl := Label.new()
	code_lbl.text = _slot_data[index]["code"]
	code_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	code_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	code_lbl.add_theme_font_size_override("font_size", 26)
	code_lbl.add_theme_color_override("font_color", Color("#222222"))
	code_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(code_lbl)
	
	var txt_vbox := VBoxContainer.new()
	txt_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	txt_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(txt_vbox)
	
	var main_lbl := Label.new()
	main_lbl.name = "MainLbl"
	main_lbl.text = _slot_data[index]["title"]
	main_lbl.add_theme_font_size_override("font_size", 19)
	main_lbl.add_theme_color_override("font_color", Color.WHITE)
	main_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	txt_vbox.add_child(main_lbl)
	
	var sub_lbl := Label.new()
	sub_lbl.name = "SubLbl"
	sub_lbl.text = _slot_data[index]["sub"]
	sub_lbl.add_theme_font_size_override("font_size", 14)
	sub_lbl.add_theme_color_override("font_color", Color("#e0e0e0"))
	sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	txt_vbox.add_child(sub_lbl)
	
	return btn

func _create_pill_button(txt: String, bg_col: Color) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = Vector2(148, 48)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 16)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_stylebox_override("normal", _make_box(bg_col, Color(1, 1, 1, 0.35), 1, 24))
	btn.add_theme_stylebox_override("hover", _make_box(COL_FS_ORANGE, Color.WHITE, 1, 24))
	btn.add_theme_stylebox_override("pressed", _make_box(COL_FS_ORANGE_BRIGHT, Color.WHITE, 1, 24))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn

func _make_box(bg: Color, border: Color, border_w: int, radius: int, right_only_w: int = 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	if right_only_w > 0:
		sb.border_width_right = right_only_w
	else:
		sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	return sb

func _refresh_all_save_slots() -> void:
	for i in range(_slot_data.size()):
		var code: String = _slot_data[i]["code"]
		var summary: PlayerSaveData = _read_slot_summary_direct(code)
		if summary != null and summary.slot_exists:
			_slot_data[i]["has_save"] = true
			_slot_data[i]["title"] = "SLOT %s  |  %s  |  ₹ %d" % [code, summary.formatted_clock, summary.money]
			_slot_data[i]["sub"] = "HP %d%% • Apps: %d • Saved: %s" % [int(summary.hp), summary.installed_app_ids.size(), summary.saved_timestamp]
		else:
			_slot_data[i]["has_save"] = false
			_slot_data[i]["title"] = "SLOT %s  —  NEW GAME" % code
			_slot_data[i]["sub"] = "Empty Slot - Tap CONTINUE to Start & Auto-Save"

		var btn := _slot_buttons[i]
		btn.find_child("MainLbl", true, false).text = _slot_data[i]["title"]
		btn.find_child("SubLbl", true, false).text = _slot_data[i]["sub"]

func _switch_menu(menu_name: String) -> void:
	_selected_menu = menu_name
	
	var active_sb := _make_box(COL_FS_ORANGE, Color.TRANSPARENT, 0, 0)
	var inactive_sb := _make_box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0)
	var hover_sb := _make_box(Color(1, 1, 1, 0.1), Color.TRANSPARENT, 0, 0)
	
	for pair in [[_career_btn, "CAREER"], [_achievements_btn, "ACHIEVEMENTS"], [_credits_btn, "CREDITS"]]:
		var b: Button = pair[0]
		var is_act: bool = (pair[1] == menu_name)
		b.add_theme_stylebox_override("normal", active_sb if is_act else inactive_sb)
		b.add_theme_stylebox_override("hover", active_sb if is_act else hover_sb)
		b.add_theme_stylebox_override("pressed", active_sb)
	
	_right_career_panel.visible = (menu_name == "CAREER")
	_right_info_panel.visible = (menu_name != "CAREER")
	
	if menu_name == "ACHIEVEMENTS":
		_info_title.text = "ACHIEVEMENTS"
		_info_body.text = "• First Harvest: Complete your first tomato harvest (0/1)\n• Tractor Master: Drive 10 km across the village fields\n• Rich Farmer: Reach ₹ 5,00,000 in your farm account"
	elif menu_name == "CREDITS":
		_info_title.text = "CREDITS"
		_info_body.text = "My Ghop Ghop Farm Simulator - Mobile Edition\nBuilt in Godot 4.8 for Android\nOptimized for Low-End Mobile Devices"

func _hide_right_panels() -> void:
	_right_career_panel.visible = false
	_right_info_panel.visible = false

func _select_slot(idx: int) -> void:
	_selected_slot = idx
	for i in range(_slot_buttons.size()):
		var sb := _make_box(
			COL_SLOT_SELECTED if i == idx else COL_SLOT_NORMAL,
			Color.WHITE if i == idx else Color(1, 1, 1, 0.18),
			2 if i == idx else 1,
			6
		)
		_slot_buttons[i].add_theme_stylebox_override("normal", sb)
		_slot_buttons[i].add_theme_stylebox_override("hover", sb)

	var has_save: bool = bool(_slot_data[_selected_slot]["has_save"])
	if _delete_pill:
		_delete_pill.disabled = not has_save
	if _continue_pill:
		_continue_pill.text = "LOAD GAME >" if has_save else "START NEW >"

func _delete_selected_slot() -> void:
	var code: String = _slot_data[_selected_slot]["code"]
	_delete_slot_direct(code)
	_refresh_all_save_slots()
	_select_slot(_selected_slot)

func _start_loading_selected_slot() -> void:
	if _is_loading:
		return
	
	var slot_code: String = _slot_data[_selected_slot]["code"]
	get_tree().root.set_meta("active_save_slot", slot_code)
	var sm := get_tree().root.get_node_or_null("SaveManager")
	if sm:
		sm.active_slot = slot_code
	
	_active_load_path = GAME_SCENE_PATH if ResourceLoader.exists(GAME_SCENE_PATH) else FALLBACK_SCENE_PATH
	if not ResourceLoader.exists(_active_load_path):
		_loading_overlay.visible = true
		_loading_status.text = "Error: '" + GAME_SCENE_PATH + "' nahi mila!"
		return

	_tip_label.text = _tips.pick_random()
	_loading_overlay.visible = true
	_loading_bar.value = 5.0
	
	var err := ResourceLoader.load_threaded_request(_active_load_path)
	if err == OK:
		_is_loading = true
	else:
		_loading_status.text = "Error: '" + _active_load_path + "' load nahi ho paaya!"

func _process(delta: float) -> void:
	if not _is_loading:
		return
	
	var status := ResourceLoader.load_threaded_get_status(_active_load_path, _progress)
	match status:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var target: float = _progress[0] * 100.0
			_loading_bar.value = move_toward(_loading_bar.value, target, delta * 85.0)
			var pct := int(_loading_bar.value)
			_loading_percent.text = "%d%%" % pct
			_loading_status.text = "Loading Slot %s World..." % _slot_data[_selected_slot]["code"]
			
		ResourceLoader.THREAD_LOAD_LOADED:
			_is_loading = false
			_loading_bar.value = 100.0
			_loading_percent.text = "100%"
			_loading_status.text = "Starting Game..."
			var packed := ResourceLoader.load_threaded_get(_active_load_path) as PackedScene
			if packed:
				get_tree().change_scene_to_packed(packed)
				
		ResourceLoader.THREAD_LOAD_FAILED, ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_is_loading = false
			_loading_status.text = "Scene load karne mein error aaya."
