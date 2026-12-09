class_name SaveAppResource
extends BasePhoneApp

func _init() -> void:
	app_id = "phone_save_manager"
	app_name = "Save Game"
	icon_symbol = "💾"
	icon_bg_color = Color(0.18, 0.48, 0.86)
	app_size_mb = "12 MB"
	app_description = "Poori dunia, phone apps aur kheti ko save karein."
	can_uninstall = false

func _get_or_create_save_manager() -> Node:
	var root = Engine.get_main_loop().root
	var sm = root.get_node_or_null("SaveManager")
	if sm == null:
		var scr := load("res://world/player/save_maneger.gd")
		if scr:
			sm = scr.new()
			sm.name = "SaveManager"
			root.add_child(sm)
	return sm

func build_app_ui(container: Control, _player: Node, _day_night: Node, _phone_os: Node) -> void:
	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.10, 0.13, 0.19, 1.0)
	st.set_corner_radius_all(12)
	st.set_content_margin_all(10)
	bg.add_theme_stylebox_override("panel", st)
	container.add_child(bg)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	bg.add_child(vbox)

	var mgr := _get_or_create_save_manager()
	var cur_slot: String = mgr.active_slot if mgr else "A"

	var header := Label.new()
	header.text = "WORLD & PHONE SAVE (Active: %s)" % cur_slot
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 12)
	header.add_theme_color_override("font_color", Color(0.55, 0.85, 1.0))
	vbox.add_child(header)

	for slot_id in ["A", "B", "C"]:
		var summary: PlayerSaveData = mgr.get_slot_summary(slot_id) if mgr else null
		var card := PanelContainer.new()
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(0.16, 0.21, 0.29, 1.0)
		cs.set_corner_radius_all(8)
		cs.set_content_margin_all(7)
		card.add_theme_stylebox_override("panel", cs)
		vbox.add_child(card)

		var row := HBoxContainer.new()
		card.add_child(row)

		var info := Label.new()
		if summary and summary.slot_exists:
			info.text = "SLOT %s: %s\n₹%d | Apps: %d" % [
				slot_id, summary.formatted_clock, summary.money, summary.installed_app_ids.size()
			]
		else:
			info.text = "SLOT %s: [EMPTY]" % slot_id
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_font_size_override("font_size", 10)
		row.add_child(info)

		var save_btn := Button.new()
		save_btn.text = "SAVE"
		save_btn.focus_mode = Control.FOCUS_NONE
		save_btn.add_theme_font_size_override("font_size", 11)
		var s_copy: String = slot_id
		save_btn.pressed.connect(func() -> void:
			var m := _get_or_create_save_manager()
			if m:
				m.save_full_game(s_copy, false)
				header.text = "WORLD & PHONE SAVE (Active: %s)" % s_copy
				var updated: PlayerSaveData = m.get_slot_summary(s_copy)
				if updated:
					info.text = "SLOT %s: %s\n₹%d | Apps: %d" % [
						s_copy, updated.formatted_clock, updated.money, updated.installed_app_ids.size()
					]
		)
		row.add_child(save_btn)

	var exit_btn := Button.new()
	exit_btn.text = "SAVE & MAIN MENU"
	exit_btn.custom_minimum_size = Vector2(0, 32)
	exit_btn.focus_mode = Control.FOCUS_NONE
	exit_btn.add_theme_font_size_override("font_size", 11)
	exit_btn.pressed.connect(func() -> void:
		var m := _get_or_create_save_manager()
		if m:
			m.save_full_game(m.active_slot, true)
		var menu_path := "res://homescreen/control.tscn"
		if ResourceLoader.exists("res://homescreen/control.res"):
			menu_path = "res://homescreen/control.res"
		if ResourceLoader.exists(menu_path):
			Engine.get_main_loop().change_scene_to_file(menu_path)
	)
	vbox.add_child(exit_btn)
