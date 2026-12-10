extends Node

# ==============================================================================
# 1. ADMOB IDS & TEST MODE SWITCH (skj-studio / MyFarmingSimulator)
# ==============================================================================
# Abhi testing ke liye true rakhein (Google Test Ads turant dikhenge).
# Jab sab check ho jaye toh ise false kar dein:
const USE_TEST_ADS: bool = true

# Aapki Saved Real AdMob IDs:
const REAL_ADMOB_APP_ID: String = "ca-app-pub-2254879911986031~2081063264"
const REAL_INTERSTITIAL_ID: String = "ca-app-pub-2254879911986031/6481015266"
const REAL_REWARDED_ID: String = "ca-app-pub-2254879911986031/6481015266"

# Google Official Test Ad IDs:
const TEST_INTERSTITIAL_ID: String = "ca-app-pub-3940256099942544/1033173712"
const TEST_REWARDED_ID: String = "ca-app-pub-3940256099942544/5224354917"

# ==============================================================================
# 2. ADS TIMING & DEBUG SETTINGS
# ==============================================================================
# Testing ke liye 60.0 seconds (1 minute). Baad mein 180.0 (3 min) kar dein:
const AD_INTERVAL_SECONDS: float = 60.0

# Phone screen par live Ad status dekhne ke liye (baad mein false kar dein):
const SHOW_DEBUG_LABEL: bool = true

# Internet check interval:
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

# Native Android Singleton (godot-sdk-integrations/godot-admob)
var _admob_singleton: Object = null
var _is_interstitial_loaded: bool = false
var _is_rewarded_loaded: bool = false
var _pending_reward_callback: Callable = Callable()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui_overlay()
	_setup_http_checker()
	_init_admob_singleton()
	_check_internet_now()


func _process(delta: float) -> void:
	# 1. Internet Check Loop
	_net_timer += delta
	if _net_timer >= INTERNET_CHECK_INTERVAL and not _is_checking_net:
		_net_timer = 0.0
		_check_internet_now()
	
	# 2. Timed Interstitial Ad Loop
	if _is_online and not get_tree().paused and not _is_ad_showing:
		_ad_timer += delta
		if _ad_timer >= AD_INTERVAL_SECONDS:
			_ad_timer = 0.0
			show_timed_interstitial_ad()


func get_active_interstitial_id() -> String:
	return TEST_INTERSTITIAL_ID if USE_TEST_ADS else REAL_INTERSTITIAL_ID


func get_active_rewarded_id() -> String:
	return TEST_REWARDED_ID if USE_TEST_ADS else REAL_REWARDED_ID


# ==============================================================================
# PUBLIC AD FUNCTIONS
# ==============================================================================
func show_timed_interstitial_ad() -> void:
	if not _is_online or _is_ad_showing:
		return
	
	if OS.get_name() != "Android":
		_set_debug("Editor Mode: Timed Ad (" + str(AD_INTERVAL_SECONDS) + "s)")
		return
	
	if _admob_singleton != null and _is_interstitial_loaded:
		_is_ad_showing = true
		_set_debug("Showing Interstitial Ad...")
		_admob_singleton.show_interstitial_ad()
	else:
		_set_debug("Interstitial loading...")
		_load_interstitial_ad()


func show_rewarded_ad_for_money(on_reward_earned: Callable) -> void:
	if not _is_online:
		return
	
	if OS.get_name() != "Android":
		_set_debug("Editor Mode: Reward Given!")
		if on_reward_earned.is_valid():
			on_reward_earned.call()
		return
	
	_pending_reward_callback = on_reward_earned
	
	if _admob_singleton != null and _is_rewarded_loaded:
		_is_ad_showing = true
		_set_debug("Showing Rewarded Ad...")
		_admob_singleton.show_rewarded_ad()
	elif _admob_singleton != null and _is_interstitial_loaded:
		_is_ad_showing = true
		_set_debug("Showing Backup Ad for Reward...")
		if _pending_reward_callback.is_valid():
			_pending_reward_callback.call()
			_pending_reward_callback = Callable()
		_admob_singleton.show_interstitial_ad()
	else:
		_set_debug("Ads loading... 3s baad try karein")
		_load_rewarded_ad()
		_load_interstitial_ad()


func set_custom_ad_interval(new_seconds: float) -> void:
	_ad_timer = 0.0
	_set_debug("Ad Timer Reset (" + str(new_seconds) + "s)")


# ==============================================================================
# ALL-IN-ONE ADMOB SINGLETON INITIALIZATION & SIGNALS
# ==============================================================================
func _init_admob_singleton() -> void:
	if OS.get_name() != "Android":
		_set_debug("AdMob: PC/Editor Mode")
		return
	
	# Check standard singleton names used by godot-sdk-integrations/godot-admob
	for s_name in ["AdmobPlugin", "GodotAdMob", "AdMob"]:
		if Engine.has_singleton(s_name):
			_admob_singleton = Engine.get_singleton(s_name)
			break
	
	if _admob_singleton == null:
		_set_debug("ERROR: AdmobPlugin Singleton Not Found!")
		return
	
	_connect_admob_signals()
	_set_debug("AdMob Initializing (" + ("TEST" if USE_TEST_ADS else "REAL") + ")...")
	_admob_singleton.initialize()


func _connect_admob_signals() -> void:
	if _admob_singleton.has_signal("initialization_completed"):
		_admob_singleton.connect("initialization_completed", func(_status):
			_set_debug("AdMob Initialized! Loading Ads...")
			_load_interstitial_ad()
			_load_rewarded_ad()
		)
	else:
		# Fallback agar signal naam alag ho toh 1.5s baad load karein
		get_tree().create_timer(1.5).timeout.connect(func():
			_load_interstitial_ad()
			_load_rewarded_ad()
		)
	
	# Interstitial Signals
	if _admob_singleton.has_signal("interstitial_ad_loaded"):
		_admob_singleton.connect("interstitial_ad_loaded", func(_id = ""):
			_is_interstitial_loaded = true
			_set_debug("AdMob Ready (" + ("TEST" if USE_TEST_ADS else "REAL") + ")")
		)
	if _admob_singleton.has_signal("interstitial_ad_failed_to_load"):
		_admob_singleton.connect("interstitial_ad_failed_to_load", func(_id = "", err = ""):
			_is_interstitial_loaded = false
			_set_debug("Interstitial Load Fail: " + str(err))
		)
	if _admob_singleton.has_signal("interstitial_ad_dismissed_full_screen_content"):
		_admob_singleton.connect("interstitial_ad_dismissed_full_screen_content", func(_id = ""):
			_is_ad_showing = false
			_is_interstitial_loaded = false
			_ad_timer = 0.0
			_set_debug("Ad Closed. Next in " + str(AD_INTERVAL_SECONDS) + "s")
			_load_interstitial_ad()
		)
	if _admob_singleton.has_signal("interstitial_ad_failed_to_show_full_screen_content"):
		_admob_singleton.connect("interstitial_ad_failed_to_show_full_screen_content", func(_id = "", err = ""):
			_is_ad_showing = false
			_is_interstitial_loaded = false
			_set_debug("Interstitial Show Fail: " + str(err))
			_load_interstitial_ad()
		)
	
	# Rewarded Signals
	if _admob_singleton.has_signal("rewarded_ad_loaded"):
		_admob_singleton.connect("rewarded_ad_loaded", func(_id = ""):
			_is_rewarded_loaded = true
		)
	if _admob_singleton.has_signal("rewarded_ad_user_earned_reward"):
		_admob_singleton.connect("rewarded_ad_user_earned_reward", func(_id = "", _reward = null):
			_set_debug("Reward Earned!")
			if _pending_reward_callback.is_valid():
				_pending_reward_callback.call()
				_pending_reward_callback = Callable()
		)
	if _admob_singleton.has_signal("rewarded_ad_dismissed_full_screen_content"):
		_admob_singleton.connect("rewarded_ad_dismissed_full_screen_content", func(_id = ""):
			_is_ad_showing = false
			_is_rewarded_loaded = false
			_ad_timer = 0.0
			_load_rewarded_ad()
		)


func _load_interstitial_ad() -> void:
	if _admob_singleton != null and _admob_singleton.has_method("load_interstitial_ad"):
		_admob_singleton.load_interstitial_ad(get_active_interstitial_id())


func _load_rewarded_ad() -> void:
	if _admob_singleton != null and _admob_singleton.has_method("load_rewarded_ad"):
		_admob_singleton.load_rewarded_ad(get_active_rewarded_id())


# ==============================================================================
# INTERNET CONNECTIVITY GATE & POPUP
# ==============================================================================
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
