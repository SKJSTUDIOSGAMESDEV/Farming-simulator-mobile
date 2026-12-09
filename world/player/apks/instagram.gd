class_name InstaAppResource
extends BasePhoneApp

@export var username: String = "@desi_kisan_ji"
@export var post_likes: int = 42
@export var post_caption: String = "Aaj naye khet mein Kodali chalai! 🌾🚜"

func _init() -> void:
	app_id = "insta_app"
	app_name = "Instagram"
	icon_symbol = "📷"
	icon_bg_color = Color(0.84, 0.22, 0.56)
	app_size_mb = "56 MB"
	app_description = "Apne khet ki photos share karein aur likes paayein."

# Insta App ka Inbuilt UI + Working Logic:
func build_app_ui(container: Control, player: Node, _day_night: Node, _phone_os: Node) -> void:
	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var st := StyleBoxFlat.new(); st.bg_color = Color(0.11, 0.08, 0.14, 1.0); st.set_corner_radius_all(12); st.set_content_margin_all(8)
	bg.add_theme_stylebox_override("panel", st)
	container.add_child(bg)

	var vbox := VBoxContainer.new(); vbox.add_theme_constant_override("separation", 8)
	bg.add_child(vbox)

	var user_lbl := Label.new()
	user_lbl.text = username
	user_lbl.add_theme_font_size_override("font_size", 13)
	user_lbl.add_theme_color_override("font_color", Color(1.0, 0.65, 0.85))
	vbox.add_child(user_lbl)

	# Photo Frame Card
	var photo_box := PanelContainer.new()
	photo_box.custom_minimum_size = Vector2(0, 125)
	var pst := StyleBoxFlat.new(); pst.bg_color = Color(0.18, 0.34, 0.20, 1.0); pst.set_corner_radius_all(10)
	photo_box.add_theme_stylebox_override("panel", pst)
	vbox.add_child(photo_box)

	var photo_lbl := Label.new()
	photo_lbl.text = "🌿 [FARM SNAPSHOT]\n%s" % post_caption
	photo_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	photo_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	photo_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	photo_lbl.add_theme_font_size_override("font_size", 12)
	photo_box.add_child(photo_lbl)

	var likes_lbl := Label.new()
	likes_lbl.text = "❤ %d Likes" % post_likes
	likes_lbl.add_theme_font_size_override("font_size", 13)
	vbox.add_child(likes_lbl)

	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 6)
	vbox.add_child(row)

	var like_btn := Button.new()
	like_btn.text = "❤ LIKE"
	like_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	like_btn.focus_mode = Control.FOCUS_NONE
	like_btn.pressed.connect(func():
		post_likes += 1
		likes_lbl.text = "❤ %d Likes" % post_likes
	)
	row.add_child(like_btn)

	var post_btn := Button.new()
	post_btn.text = "📸 NEW POST"
	post_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	post_btn.focus_mode = Control.FOCUS_NONE
	post_btn.pressed.connect(func():
		var tomatoes := int(player.get_item_count("tomato")) if (player and player.has_method("get_item_count")) else 0
		post_caption = "Mere Bag mein abhi %d Ripe Tomatoes hain! 🍅" % tomatoes
		post_likes += 5
		photo_lbl.text = "🍅 [NEW FARM POST]\n%s" % post_caption
		likes_lbl.text = "❤ %d Likes" % post_likes
		if player and player.has_method("save_player_data"): player.save_player_data()
		if player and player.has_method("show_notification"):
			player.show_notification("Instagram par nayi photo post ho gayi!")
	)
	row.add_child(post_btn)
