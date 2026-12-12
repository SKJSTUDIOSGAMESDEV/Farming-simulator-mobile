extends Node

# ==============================================================================
# 1. ADMOB IDS & TEST MODE SWITCH (skj-studio / MyFarmingSimulator)
# ==============================================================================
const USE_TEST_ADS: bool = true

const REAL_ADMOB_APP_ID: String = "ca-app-pub-2254879911986031~2081063264"
const REAL_INTERSTITIAL_ID: String = "ca-app-pub-2254879911986031/6481015266"
const REAL_REWARDED_ID: String = "ca-app-pub-2254879911986031/6481015266"

const TEST_INTERSTITIAL_ID: String = "ca-app-pub-3940256099942544/1033173712"
const TEST_REWARDED_ID: String = "ca-app-pub-3940256099942544/5224354917"

# ==============================================================================
# 2. ADS TIMING & DEBUG SETTINGS
# ==============================================================================
const AD_INTERVAL_SECONDS: float = 60.0
const SHOW_DEBUG_LABEL: bool = true
const INTERNET_CHECK_INTERVAL: float = 4.0
const PING_URL: String = "https://clients3.google.com/generate_204"

# ==============================================================================
# INTERNAL VARIABLES
# ==============================================================================
var _ad_timer: float = 0.0
var _net_timer: float = 0.0
var _is_checking_net: bool = false
var _is_online: bool = true
var _is_ad_showing: bool = false

var _http: HTTPRequest
var _ui_layer: CanvasLayer
var _popup_bg: ColorRect
var _status_label: Label
var _retry_btn: Button
var _debug_label: Label

var _interstitial_ad = null
var _is_interstitial_loaded: bool = false
var _rewarded_ad = null
var _is_rewarded_loaded: bool = false
var _pending_reward_callback: Callable = Callable()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui_overlay()
	_setup_http_checker()
	get_tree().create_timer(1.0).timeout.connect(_init_poing_admob)
	_check_internet_now()


func _process(delta: float) -> void:
	_net_timer += delta
	if _net_timer >= INTERNET_CHECK_INTERVAL and not _is_checking_net:
		_net_timer = 0.0
		_check_internet_now()
	
	if _is_online and not get_tree().paused and not _is_ad_showing:
		_ad_timer += delta
		if _ad_timer >= AD_INTERVAL_SECONDS:
			_ad_timer = 0.0
			show_timed_interstitial_ad()


func get_active_interstitial_id() -> String:
	return TEST_INTERSTITIAL_ID if USE_TEST_ADS else REAL_INTERSTITIAL_ID


func get_active_rewarded_id() -> String:
	return TEST_REWARDED_ID if USE_TEST_ADS else REAL_REWARDED_ID


func show_timed_interstitial_ad() -> void:
	if not _is_online or _is_ad_showing or OS.get_name() != "Android":
		return
	
	if _interstitial_ad != null and _is_interstitial_loaded:
		_is_ad_showing = true
		_set_debug("Showing Interstitial Ad...")
		_interstitial_ad.show()
	else:
		_load_interstitial_ad()


func show_rewarded_ad_for_money(on_reward_earned: Callable) -> void:
	if not _is_online:
		return
	if OS.get_name() != "Android":
		if on_reward_earned.is_valid():
			on_reward_earned.call()
		return
	
	_pending_reward_callback = on_reward_earned
	if _rewarded_ad != null and _is_rewarded_loaded:
		_is_ad_showing = true
		var reward_script = load("res://addons/admob/src/api/listeners/OnUserEarnedRewardListener.gd")
		var listener = reward_script.new()
		listener.on_user_earned_reward = func(_reward_item):
			if _pending_reward_callback.is_valid():
				_pending_reward_callback.call()
				_pending_reward_callback = Callable()
		_rewarded_ad.show(listener)
	elif _interstitial_ad != null and _is_interstitial_loaded:
		_is_ad_showing = true
		if _pending_reward_callback.is_valid():
			_pending_reward_callback.call()
			_pending_reward_callback = Callable()
		_interstitial_ad.show()
	else:
		_set_debug("Ads loading... 3s baad try karein")
		_load_rewarded_ad()
		_load_interstitial_ad()


func _init_poing_admob() -> void:
	if OS.get_name() != "Android":
		_set_debug("AdMob: PC/Editor Mode")
		return
	
	if not ClassDB.class_exists("MobileAds"):
		_set_debug("ERROR: Poing AdMob Native AAR Missing!")
		return
	
	_set_debug("Initializing Poing AdMob (" + ("TEST" if USE_TEST_ADS else "REAL") + ")...")
	ClassDB.class_call_static("MobileAds", "initialize")
	_load_interstitial_ad()
	_load_rewarded_ad()


func _load_interstitial_ad() -> void:
	if OS.get_name() != "Android" or not ResourceLoader.exists("res://addons/admob/src/api/InterstitialAdLoader.gd"):
		return
	
	var loader = load("res://addons/admob/src/api/InterstitialAdLoader.gd").new()
	var load_cb = load("res://addons/admob/src/api/listeners/InterstitialAdLoadCallback.gd").new()
	var fs_cb = load("res://addons/admob/src/api/listeners/FullScreenContentCallback.gd").new()
	var ad_req = load("res://addons/admob/src/api/core/AdRequest.gd").new()
	
	fs_cb.on_ad_dismissed_full_screen_content = func():
		_is_ad_showing = false
		_is_interstitial_loaded = false
		_ad_timer = 0.0
		_load_interstitial_ad()
	
	fs_cb.on_ad_failed_to_show_full_screen_content = func(_err):
		_is_ad_showing = false
		_is_interstitial_loaded = false
		_load_interstitial_ad()
	
	load_cb.on_ad_loaded = func(ad):
		_interstitial_ad = ad
		_interstitial_ad.full_screen_content_callback = fs_cb
		_is_interstitial_loaded = true
		_set_debug("AdMob Ready (" + ("TEST" if USE_TEST_ADS else "REAL") + ")")
	
	load_cb.on_ad_failed_to_load = func(err):
		_is_interstitial_loaded = false
		_set_debug("Interstitial Load Fail: " + str(err))
	
	loader.load(get_active_interstitial_id(), ad_req, load_cb)


func _load_rewarded_ad() -> void:
	if OS.get_name() != "Android" or not ResourceLoader.exists("res://addons/admob/src/api/RewardedAdLoader.gd"):
		return
	
	var loader = load("res://addons/admob/src/api/RewardedAdLoader.gd").new()
	var load_cb = load("res://addons/admob/src/api/listeners/RewardedAdLoadCallback.gd").new()
	var fs_cb = load("res://addons/admob/src/api/listeners/FullScreenContentCallback.gd").new()
	var ad_req = load("res://addons/admob/src/api/core/AdRequest.gd").new()
	
	fs_cb.on_ad_dismissed_full_screen_content = func():
		_is_ad_showing = false
		_is_rewarded_loaded = false
		_load_rewarded_ad()
	
	fs_cb.on_ad_failed_to_show_full_screen_content = func(_err):
		_is_ad_showing = false
		_is_rewarded_loaded = false
		_load_rewarded_ad()
	
	load_cb.on_ad_loaded = func(ad):
		_rewarded_ad = ad
		_rewarded_ad.full_screen_content_callback = fs_cb
		_is_rewarded_loaded = true
	
	load_cb.on_ad_failed_to_load = func(_err):
		_is_rewarded_loaded = false
	
	loader.load(get_active_rewarded_id(), ad_req, load_cb)


func _setup_http_checker() -> void:
	_http = HTTPRequest.new()
	_http.process_mode = Node.PROCESS_MODE_ALWAYS
	_http.timeout = 3.0
	add_child(_http)
	_http.request_completed.connect(_on_ping_completed)


func _check_internet_now() -> void:
	if _is_checking_net:
		return
	_is_checking_net = true
	var err = _http.request(PING_URL)
	if err != OK:
		_is_checking_net = false
		_set_online_state(false)


func _on_ping_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_is_checking_net = false
	if result == HTTPRequest.RESULT_SUCCESS and (response_code == 204 or response_code == 200):
		_set_online_state(true)
	else:
		_set_online_state(false)


func _set_online_state(online: bool) -> void:
	if _is_online == online:
		return
	_is_online = online
	if _is_online:
		_popup_bg.visible = false
		get_tree().paused = false
		if not _is_interstitial_loaded:
			_load_interstitial_ad()
		if not _is_rewarded_loaded:
			_load_rewarded_ad()
	else:
		get_tree().paused = true
		_status_label.text = "Internet connection band hai!\nKhelne ke liye apna Mobile Data ya Wi-Fi ON karein."
		_retry_btn.disabled = false
		_popup_bg.visible = true


func _set_debug(msg: String) -> void:
	print("[AdInternetManager] ", msg)
	if _debug_label != null and SHOW_DEBUG_LABEL:
		_debug_label.text = msg


func _build_ui_overlay() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 128
	_ui_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ui_layer)
	
	_debug_label = Label.new()
	_debug_label.position = Vector2(18, 14)
	_debug_label.visible = SHOW_DEBUG_LABEL
	_debug_label.add_theme_font_size_override("font_size", 16)
	_debug_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.3, 0.9))
	_debug_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_debug_label.add_theme_constant_override("outline_size", 3)
	_debug_label.text = "AdMob: Starting..."
	_ui_layer.add_child(_debug_label)
	
	_popup_bg = ColorRect.new()
	_popup_bg.color = Color(0.0, 0.0, 0.0, 0.84)
	_popup_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_popup_bg.visible = false
	_ui_layer.add_child(_popup_bg)
	
	var center = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_popup_bg.add_child(center)
	
	var panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(540, 260)
	var style = StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.14, 0.18, 1.0)
	style.border_color = Color(0.95, 0.35, 0.25, 1.0)
	style.set_border_width_all(3)
	style.set_corner_radius_all(18)
	style.set_content_margin_all(24)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	
	var vbox = VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 18)
	panel.add_child(vbox)
	
	var title = Label.new()
	title.text = "NO INTERNET CONNECTION"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	vbox.add_child(title)
	
	_status_label = Label.new()
	_status_label.text = "Internet connection band hai!\nKhelne ke liye apna Mobile Data ya Wi-Fi ON karein."
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 20)
	vbox.add_child(_status_label)
	
	_retry_btn = Button.new()
	_retry_btn.text = "RETRY CONNECTION"
	_retry_btn.custom_minimum_size = Vector2(240, 56)
	_retry_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_retry_btn.add_theme_font_size_override("font_size", 20)
	_retry_btn.pressed.connect(func():
		_retry_btn.disabled = true
		_status_label.text = "Internet check kiya ja raha hai..."
		_check_internet_now()
		await get_tree().create_timer(1.5).timeout
		if not _is_online:
			_retry_btn.disabled = false
			_status_label.text = "Abhi bhi offline hain! Kripya Data/Wi-Fi check karein."
	)
	vbox.add_child(_retry_btn)
