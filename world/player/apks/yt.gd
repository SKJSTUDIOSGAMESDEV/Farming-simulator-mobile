class_name YTAppResource
extends BasePhoneApp

@export var channel_name: String = "Kisan Tech Vlogs"
@export var subscriber_count: int = 1250
@export var reward_per_video: int = 15   # Farming tips video dekhne par bonus ₹!

func _init() -> void:
	app_id = "yt_app"
	app_name = "YouTube"
	icon_symbol = "▶"
	icon_bg_color = Color(0.90, 0.12, 0.12)
	app_size_mb = "48 MB"
	app_description = "Kheti ke naye tarike aur vlogs dekhein."

# YT App ka Inbuilt UI + Working Logic:
func build_app_ui(container: Control, player: Node, _day_night: Node, _phone_os: Node) -> void:
	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var st := StyleBoxFlat.new(); st.bg_color = Color(0.09, 0.09, 0.10, 1.0); st.set_corner_radius_all(12); st.set_content_margin_all(8)
	bg.add_theme_stylebox_override("panel", st)
	container.add_child(bg)

	var vbox := VBoxContainer.new(); vbox.add_theme_constant_override("separation", 8)
	bg.add_child(vbox)

	# Fake Video Player Screen
	var video_screen := PanelContainer.new()
	video_screen.custom_minimum_size = Vector2(0, 135)
	var vst := StyleBoxFlat.new(); vst.bg_color = Color(0.16, 0.18, 0.22, 1.0); vst.set_corner_radius_all(10)
	video_screen.add_theme_stylebox_override("panel", vst)
	vbox.add_child(video_screen)

	var screen_lbl := Label.new()
	screen_lbl.text = "▶  %s\n[Tap Play to Watch Farming Guide]" % channel_name
	screen_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	screen_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen_lbl.add_theme_font_size_override("font_size", 12)
	video_screen.add_child(screen_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "Subscribers: %d" % subscriber_count
	sub_lbl.add_theme_font_size_override("font_size", 12)
	sub_lbl.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85))
	vbox.add_child(sub_lbl)

	var btn_row := HBoxContainer.new(); btn_row.add_theme_constant_override("separation", 6)
	vbox.add_child(btn_row)

	var play_btn := Button.new()
	play_btn.text = "WATCH VIDEO (+₹%d)" % reward_per_video
	play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_btn.focus_mode = Control.FOCUS_NONE
	play_btn.add_theme_font_size_override("font_size", 11)
	play_btn.pressed.connect(func():
		screen_lbl.text = "▶ PLAYING: Tamatar & Tarbooz Ki Kheti!\nTip: Har subah Nadi ke paani se sinchai karein."
		if player and "money" in player:
			player.money += reward_per_video
			player._update_money_label()
			player.save_player_data()
			player.show_notification("YT Farming Guide dekha! +₹%d Bonus" % reward_per_video)
	)
	btn_row.add_child(play_btn)

	var sub_btn := Button.new()
	sub_btn.text = "SUBSCRIBE"
	sub_btn.focus_mode = Control.FOCUS_NONE
	sub_btn.add_theme_font_size_override("font_size", 11)
	sub_btn.pressed.connect(func():
		subscriber_count += 1
		sub_lbl.text = "Subscribers: %d (Subscribed!)" % subscriber_count
		sub_btn.disabled = true
	)
	btn_row.add_child(sub_btn)
