extends Node

signal save_completed(slot_id: String)
signal slot_deleted(slot_id: String)

var active_slot: String = "A"

func get_slot_path(slot_id: String) -> String:
	var clean_id: String = slot_id.strip_edges().to_upper()
	if clean_id == "":
		clean_id = "A"
	return "user://player_save_%s.tres" % clean_id

func has_save(slot_id: String) -> bool:
	var path: String = get_slot_path(slot_id)
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return false
	var data := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PlayerSaveData
	return data != null and data.slot_exists

func get_slot_summary(slot_id: String) -> PlayerSaveData:
	var path: String = get_slot_path(slot_id)
	if FileAccess.file_exists(path) or ResourceLoader.exists(path):
		return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as PlayerSaveData
	return null

func delete_slot(slot_id: String) -> void:
	var path: String = get_slot_path(slot_id)
	var abs_path: String = ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_path)
	slot_deleted.emit(slot_id)

func save_full_game(slot_id: String = "", silent: bool = false) -> bool:
	if slot_id != "":
		active_slot = slot_id
	elif get_tree().root.has_meta("active_save_slot"):
		active_slot = str(get_tree().root.get_meta("active_save_slot"))

	get_tree().root.set_meta("active_save_slot", active_slot)
	get_tree().call_group("buyer_pickup", "save_pickup_to_disk")
	

	var data := PlayerSaveData.new()
	data.slot_exists = true
	data.saved_timestamp = Time.get_datetime_string_from_system(false, true)

	# 1. Day-Night Cycle & Weather
	var dn := get_tree().get_first_node_in_group("day_night_system")
	if dn:
		if dn.has_method("export_save_state"):
			var dn_state: Dictionary = dn.export_save_state()
			data.day_number = int(dn_state.get("day_number", 1))
			data.time_of_day = float(dn_state.get("time_of_day", 7.0))
			data.weather_index = int(dn_state.get("weather", 0))
			data.formatted_clock = dn.get_formatted_time() if dn.has_method("get_formatted_time") else "DAY 1 | 07:00 AM"
		else:
			if "current_day" in dn: data.day_number = int(dn.current_day)
			if "time_of_day" in dn: data.time_of_day = float(dn.time_of_day)
			if dn.has_method("get_formatted_time"): data.formatted_clock = dn.get_formatted_time()

	# 2. Player, Survival Stats, Held Tool, Upgrades & Shop/Mandi Stocks
	var player := get_tree().get_first_node_in_group("player")
	if player:
		data.player_position = player.global_position
		data.player_rotation_y = player.rotation.y
		data.money = int(player.money)
		data.bag_items = player.bag_items.duplicate(true)
		data.equipped_seed_id = str(player.equipped_seed_id)
		data.bucket_water_charges = int(player.bucket_water_charges)

		if player.has_method("get_active_tool_id"):
			data.active_tool_id = str(player.get_active_tool_id())

		if "hp" in player: data.hp = float(player.hp)
		if "stamina" in player: data.stamina = float(player.stamina)
		if "hunger" in player: data.hunger = float(player.hunger)
		if "water" in player: data.water = float(player.water)

		if "kodali_level" in player: data.kodali_level = int(player.kodali_level)
		if "bucket_level" in player: data.bucket_level = int(player.bucket_level)
		if "stamina_level" in player: data.stamina_level = int(player.stamina_level)
		if "speed_level" in player: data.speed_level = int(player.speed_level)
		if "bag_level" in player: data.bag_level = int(player.bag_level)

		if "registered_crops" in player:
			for c in player.registered_crops:
				if c != null:
					data.saved_buy_stocks[c.seed_item_id] = c.current_buy_stock
					data.saved_sell_quotas[c.harvest_item_id] = c.remaining_sell_quota

		if "registered_seeds" in player:
			for s in player.registered_seeds:
				if s != null:
					data.saved_buy_stocks[s.seed_id] = s.current_buy_stock
		if "registered_mandi_crops" in player:
			for m in player.registered_mandi_crops:
				if m != null:
					data.saved_sell_quotas[m.item_id] = m.remaining_sell_quota

	# 3. Storage Crate & Placed Furniture/Scarecrow Props
	var world_root := get_tree().current_scene
	if world_root != null and world_root.has_method("export_crate_save_data"):
		data.crate_items = world_root.export_crate_save_data()

	var builder := get_tree().get_first_node_in_group("farmhouse_builder")
	if builder != null and builder.has_method("export_placed_props"):
		data.placed_house_props = builder.export_placed_props()

	# 4. Physical RigidBody3D Tools in World
	for t_node in get_tree().get_nodes_in_group("physical_tools"):
		if t_node is RigidBody3D:
			var key: String = str(t_node.get_path())
			var is_held_now: bool = (player != null and "held_physical_tool" in player and player.held_physical_tool == t_node)
			data.physical_tools_state[key] = {
				"pos": t_node.global_position,
				"rot": t_node.global_rotation,
				"is_held": is_held_now
			}

	# 5. Phone OS Installed Apps & Social App States
	var phone_os := get_tree().get_first_node_in_group("phone_os")
	if phone_os and phone_os.has_method("export_save_state"):
		data.installed_app_ids.assign(phone_os.export_save_state())
		if "installed_app_list" in phone_os:
			for app in phone_os.installed_app_list:
				if app is InstaAppResource:
					data.insta_likes = app.post_likes
					data.insta_caption = app.post_caption
				elif app is YTAppResource:
					data.yt_subscribers = app.subscriber_count

	# 6. Whole World Farming Plots
	for plot_area in get_tree().get_nodes_in_group("farm_plot_areas"):
		if plot_area.has_method("export_plots_save_data"):
			data.farm_plots_state[str(plot_area.get_path())] = plot_area.export_plots_save_data()

	var err: Error = ResourceSaver.save(data, get_slot_path(active_slot))
	if err == OK:
		if not silent and player and player.has_method("show_notification"):
			player.show_notification("Game Slot %s mein Save ho gaya!" % active_slot)
		save_completed.emit(active_slot)
		return true
	return false

func load_full_game(slot_id: String = "") -> bool:
	if slot_id != "":
		active_slot = slot_id
	elif get_tree().root.has_meta("active_save_slot"):
		active_slot = str(get_tree().root.get_meta("active_save_slot"))

	var data := get_slot_summary(active_slot)
	if data == null or not data.slot_exists:
		return false

	# 1. Restore Day-Night Cycle & Weather
	var dn := get_tree().get_first_node_in_group("day_night_system")
	if dn:
		if dn.has_method("import_save_state"):
			dn.import_save_state({
				"day_number": data.day_number,
				"time_of_day": data.time_of_day,
				"weather": data.weather_index
			})
		else:
			if "current_day" in dn: dn.current_day = data.day_number
			if "time_of_day" in dn: dn.time_of_day = data.time_of_day

	# 2. Restore Player, Survival Stats, Upgrades & Daily Stocks
	var player := get_tree().get_first_node_in_group("player")
	if player:
		player.global_position = data.player_position
		player.rotation.y = data.player_rotation_y
		player.money = data.money
		player.bag_items = data.bag_items.duplicate(true)
		player.equipped_seed_id = data.equipped_seed_id
		player.bucket_water_charges = data.bucket_water_charges
		if "hp" in player: player.hp = data.hp
		if "stamina" in player: player.stamina = data.stamina
		if "hunger" in player: player.hunger = data.hunger
		if "water" in player: player.water = data.water

		if "kodali_level" in player: player.kodali_level = maxi(1, data.kodali_level)
		if "bucket_level" in player: player.bucket_level = maxi(1, data.bucket_level)
		if "stamina_level" in player: player.stamina_level = maxi(1, data.stamina_level)
		if "speed_level" in player: player.speed_level = maxi(1, data.speed_level)
		if "bag_level" in player: player.bag_level = maxi(1, data.bag_level)

		if "registered_crops" in player:
			for c in player.registered_crops:
				if c != null:
					if data.saved_buy_stocks.has(c.seed_item_id):
						c.current_buy_stock = int(data.saved_buy_stocks[c.seed_item_id])
					if data.saved_sell_quotas.has(c.harvest_item_id):
						c.remaining_sell_quota = int(data.saved_sell_quotas[c.harvest_item_id])

		if "registered_seeds" in player:
			for s in player.registered_seeds:
				if s != null and data.saved_buy_stocks.has(s.seed_id):
					s.current_buy_stock = int(data.saved_buy_stocks[s.seed_id])
		if "registered_mandi_crops" in player:
			for m in player.registered_mandi_crops:
				if m != null and data.saved_sell_quotas.has(m.item_id):
					m.remaining_sell_quota = int(data.saved_sell_quotas[m.item_id])

		if player.has_method("_apply_upgrade_stats"):
			player._apply_upgrade_stats()
		if player.has_method("_update_seed_hand_visual"):
			player._update_seed_hand_visual()
		if player.has_method("_update_money_label"):
			player._update_money_label()
		if player.has_method("_update_survival_hud"):
			player._update_survival_hud()

	# 3. Restore Storage Crate & Placed House/World Props
	var world_root := get_tree().current_scene
	if world_root != null and world_root.has_method("import_crate_save_data"):
		world_root.import_crate_save_data(data.crate_items)

	var builder := get_tree().get_first_node_in_group("farmhouse_builder")
	if builder != null and builder.has_method("import_placed_props"):
		builder.import_placed_props(data.placed_house_props)

	# 4. Restore Physical RigidBody3D Tools
	var held_restored: bool = false
	for t_node in get_tree().get_nodes_in_group("physical_tools"):
		if t_node is RigidBody3D:
			var key: String = str(t_node.get_path())
			if data.physical_tools_state.has(key):
				var t_info: Dictionary = data.physical_tools_state[key]
				if bool(t_info.get("is_held", false)) and player != null and player.has_method("pickup_physical_tool"):
					player.pickup_physical_tool(t_node)
					held_restored = true
				else:
					t_node.global_position = t_info.get("pos", t_node.global_position)
					t_node.global_rotation = t_info.get("rot", t_node.global_rotation)
					t_node.linear_velocity = Vector3.ZERO
					t_node.angular_velocity = Vector3.ZERO
					t_node.visible = true
					t_node.freeze = false

	if not held_restored and player != null and player.has_method("restore_held_tool_on_load"):
		player.restore_held_tool_on_load(data.active_tool_id)

	# 5. Restore Phone OS Installed Apps & Social App States
	var phone_os := get_tree().get_first_node_in_group("phone_os")
	if phone_os and phone_os.has_method("import_save_state"):
		phone_os.import_save_state(data.installed_app_ids)
		if "installed_app_list" in phone_os:
			for app in phone_os.installed_app_list:
				if app is InstaAppResource:
					app.post_likes = data.insta_likes
					app.post_caption = data.insta_caption
				elif app is YTAppResource:
					app.subscriber_count = data.yt_subscribers

	# 6. Restore Whole World Farming Plots
	for plot_area in get_tree().get_nodes_in_group("farm_plot_areas"):
		var key: String = str(plot_area.get_path())
		if data.farm_plots_state.has(key) and plot_area.has_method("import_plots_save_data"):
			plot_area.import_plots_save_data(data.farm_plots_state[key])

	return true
