extends Node

var failures: Array[String] = []
const TEST_SAVE_PATH: String = "user://posle_zvonka_smoke_test.json"


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_required_content()
	_test_inventory_limit()
	_test_inventory_use()
	_test_inventory_screen()
	await _test_item_popup()
	_test_save_roundtrip()
	_test_endings()
	_test_story_media()
	_test_routes()
	_test_random_routes()
	await _test_game_screen()

	if failures.is_empty():
		print("SMOKE_TEST_OK")
		UIManager.shutdown()
		await get_tree().process_frame
		get_tree().quit(0)
		return

	for failure in failures:
		push_error(failure)
	UIManager.shutdown()
	await get_tree().process_frame
	get_tree().quit(1)


func _test_required_content() -> void:
	var required_scenes: Array[String] = [
		"scene_1_1", "scene_1_2", "scene_1_3", "scene_2_1b", "scene_2_1c",
		"scene_2_2", "scene_4_1", "scene_4_2", "scene_5_1", "scene_6_1", "scene_7_1",
		"ending_human", "ending_survivor", "ending_military", "ending_message", "ending_silence"
	]
	for scene_id in required_scenes:
		_expect(StoryManager.scenes.has(scene_id), "Missing required scene: %s" % scene_id)
	_expect(StoryManager.scenes.size() >= 30, "The MVP story is too small.")

	var status_ids: Array[String] = [
		"health", "fatigue", "hunger", "weight", "humanity", "survival"
	]
	var status_states: Array[String] = ["good", "warning", "bad"]
	for status_id in status_ids:
		for status_state in status_states:
			var icon_path: String = "res://assets/ui/status_%s_%s.svg" % [
				status_id,
				status_state
			]
			_expect(ResourceLoader.exists(icon_path), "Missing status icon: %s" % icon_path)


func _test_inventory_limit() -> void:
	GameState.reset_game()
	GameState.add_item("crowbar")
	GameState.add_item("medkit")
	GameState.add_item("water")
	var added_over_limit: bool = GameState.add_item("bar")
	_expect(GameState.get_inventory_weight() <= GameState.INVENTORY_LIMIT, "Inventory exceeded its limit.")
	_expect(not added_over_limit, "An item was added over the inventory limit.")


func _test_inventory_use() -> void:
	GameState.reset_game()
	GameState.change_stat("fatigue", 1)
	GameState.add_item("water")
	var result: Dictionary = InventoryManager.use_item("water")
	_expect(bool(result.get("success", false)), "Water could not be used.")
	_expect(GameState.fatigue == 0 and not GameState.has_item("water"), "Water effect was not applied.")


func _test_inventory_screen() -> void:
	GameState.reset_game()
	var screen := preload("res://scenes/InventoryScreen.tscn").instantiate() as InventoryScreen
	add_child(screen)
	screen.open_screen()
	var slots: Array[Node] = screen.find_children("*", "PanelContainer", true, false)
	var texture_buttons: Array[Node] = screen.find_children("*", "TextureButton", true, false)
	_expect(slots.size() >= 6, "Inventory screen did not create six slots.")
	_expect(texture_buttons.size() == GameState.inventory.size(), "Inventory item buttons are missing.")
	for node in texture_buttons:
		var texture_button := node as TextureButton
		_expect(texture_button.texture_normal != null, "Inventory item texture was not loaded.")
	screen.free()


func _test_item_popup() -> void:
	var popup := preload("res://scenes/ItemAcquiredPopup.tscn").instantiate() as ItemAcquiredPopup
	add_child(popup)
	popup.enqueue_item("phone")
	popup.enqueue_item("keys_home")
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(popup.current_item_id == "phone", "Item popup did not show the first queued item.")
	_expect(popup.pending_items.size() == 1, "Item popup queue lost the second item.")
	_expect(popup.item_image.texture != null, "Item popup texture was not loaded.")
	_expect(
		is_equal_approx(popup.auto_close_timer.wait_time, ItemAcquiredPopup.AUTO_CLOSE_SECONDS),
		"Item popup auto-close timer is not 20 seconds."
	)
	popup.dismiss()
	await get_tree().create_timer(0.25).timeout
	await get_tree().process_frame
	_expect(popup.current_item_id == "keys_home", "Item popup did not advance to the next item.")
	popup.free()


func _test_save_roundtrip() -> void:
	GameState.reset_game()
	GameState.change_stat("survival", 4)
	GameState.set_flag("station_clue", true)
	GameState.current_scene_id = "scene_4_1"
	_expect(SaveManager.save_to_path(TEST_SAVE_PATH, false), "Temporary save failed.")
	GameState.reset_game()
	_expect(SaveManager.load_from_path(TEST_SAVE_PATH, false), "Temporary load failed.")
	_expect(GameState.survival == 4, "Saved stat was not restored.")
	_expect(bool(GameState.get_flag("station_clue")), "Saved flag was not restored.")
	_expect(GameState.current_scene_id == "scene_4_1", "Saved scene was not restored.")
	var broken := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	broken.store_string(JSON.stringify({"game_state": {"current_scene_id": "missing", "fatigue": 3}}))
	broken.close()
	_expect(not SaveManager.load_from_path(TEST_SAVE_PATH, false), "Invalid scene was loaded.")
	_expect(GameState.current_scene_id == "scene_4_1" and GameState.fatigue == 0, "Failed load mutated game state.")
	if FileAccess.file_exists(TEST_SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH))


func _test_endings() -> void:
	GameState.reset_game()
	GameState.set_health("critical")
	GameState.change_stat("fatigue", 3)
	_expect(EndingManager.choose_ending("dacha") == "ending_silence", "Silence ending priority failed.")

	GameState.reset_game()
	GameState.add_item("mother_docs")
	GameState.set_flag("hospital_truth", true)
	_expect(EndingManager.choose_ending("dacha") == "ending_message", "Message ending selection failed.")

	GameState.reset_game()
	GameState.set_flag("military_obeyed", true)
	_expect(EndingManager.choose_ending("military") == "ending_military", "Military ending selection failed.")

	GameState.reset_game()
	GameState.change_stat("humanity", -2)
	GameState.change_stat("survival", 6)
	_expect(EndingManager.choose_ending("dacha") == "ending_survivor", "Survivor ending selection failed.")


func _test_story_media() -> void:
	var checked: Dictionary = {}
	var backdrop := preload("res://scripts/SceneBackdrop.gd")
	for scene: Dictionary in StoryManager.scenes.values():
		var id := str(scene.id)
		var texture := backdrop.texture_for(str(scene.background))
		_expect(texture != null and texture.get_width() > 0, "Missing backdrop: " + id)
		var music_path := "res://audio/music/%s.ogg" % scene.music
		var cues := [music_path]
		if scene.has("sfx"):
			cues.append("res://audio/sfx/%s.wav" % scene.sfx)
		for path: String in cues:
			if not checked.has(path):
				var stream := load(path) as AudioStream
				_expect(stream != null and stream.get_length() > 0.1, "Missing audio: " + path)
				checked[path] = true
		var ids: Array[String] = []
		var fallback := false
		for option: Dictionary in scene.choices:
			_expect(not ids.has(option.id), "Duplicate choice in " + id)
			ids.append(option.id)
			_expect(StoryManager.scenes.has(option.next), "Broken link: " + str(option.id))
			if option.conditions.is_empty() and not option.get("dangerous", false):
				fallback = true
		if scene.get("type", "story") in ["story", "camp"]:
			_expect(fallback, "No unconditional exit: " + id)


func _test_routes() -> void:
	var routes := {
		"ending_human": [
			"stay_seated", "call_exit", "cafeteria", "take_some", "ring_bus",
			"note_mila", "go_mila", "save_mila_together", "call_pasha", "copy_names",
			"camp_sleep", "ask_bites", "wake_zina", "old_station", "whistle",
			"staff_path", "announce", "duet", "verify_list", "broadcast",
			"route_highway", "push_car", "accept", "final_dacha", "light"
		],
		"ending_message": [
			"message_mom", "push_desk", "library", "use_map", "yard",
			"note_wagon", "go_hospital", "take_documents", "cross_fast", "own_names",
			"camp_phone", "open_door", "record", "return_for_mila", "escort",
			"climb", "timed", "lift", "driver", "family_call",
			"route_railway", "schedule", "accept", "final_dacha", "light"
		],
		"ending_military": [
			"call_friends", "grab_danya", "medical", "take_bandage_light", "ring_bus",
			"note_wagon", "go_mila", "save_mila_together", "shine", "copy_names",
			"camp_talk_lera", "back_from_lera", "camp_sleep", "peephole", "wake_zina",
			"police_station", "take_radio", "climb", "announce", "duet",
			"verify_list", "two_channels", "route_forest", "read_knot", "accept",
			"final_military", "obey_military"
		],
		"ending_road": [
			"look_corridor", "push_desk", "main_exit", "guard_door", "dash",
			"note_wagon", "go_home", "take_family_things", "cross_fast", "own_names",
			"camp_sleep", "keep_closed", "record", "shopping_mall", "mall_help",
			"staff_path", "timed", "lift", "rest", "family_call",
			"route_industrial", "duct", "accept", "final_dacha", "shed"
		],
		"ending_survivor": [
			"check_news", "hide_desk", "escape_alone", "dash", "note_mila",
			"find_shelter", "take_lamp", "shine", "own_names", "camp_continue",
			"keep_closed", "record", "old_station", "quiet", "climb",
			"switch", "hold", "driver", "family_call", "route_railway",
			"stairs", "accept", "final_alone", "stay_alone"
		],
		"ending_silence": [
			"stay_seated", "help_teacher", "help_girl", "leave_safe", "ring_bus",
			"note_mila", "go_mila", "save_mila_together", "call_pasha", "copy_names",
			"camp_continue", "ask_bites", "wake_zina", "police_station", "take_weapon",
			"pry", "announce", "duet", "verify_list", "broadcast",
			"route_industrial", "force_industrial", "run"
		]
	}
	var words := RegEx.new()
	words.compile("[А-Яа-яЁё0-9]+")
	for ending: String in routes:
		StoryManager.restart_story()
		var count := 0
		var characters := 0
		var route: Array = routes[ending]
		for choice_id: String in route:
			var scene := StoryManager.get_current_scene()
			var content := StoryManager.last_result_text + " " + StoryManager.get_scene_text(scene)
			count += words.search_all(content).size()
			if scene.get("type", "story") == "story":
				characters += content.length()
			if not StoryManager.select_choice(choice_id):
				_expect(false, "Failed %s at %s: %s" % [ending, scene.id, choice_id])
				break
		var last := StoryManager.last_result_text + " " + StoryManager.get_scene_text(StoryManager.get_current_scene())
		count += words.search_all(last).size()
		print("%s: %d words, %d decisions, %d animated characters" % [ending, count, route.size(), characters])
		_expect(GameState.current_scene_id == ending, "%s led to %s" % [ending, GameState.current_scene_id])
		_expect(count > 2100, "Short route: " + ending)


func _test_random_routes() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7123
	var seen: Dictionary = {}
	var endings: Dictionary = {}
	for run in 512:
		StoryManager.restart_story()
		for step in 40:
			var scene := StoryManager.get_current_scene()
			seen[scene.id] = true
			if scene.get("type") == "ending":
				endings[scene.id] = true
				break
			var actions: Array[String] = []
			for choice: Dictionary in StoryManager.get_current_choices():
				if StoryManager.get_choice_availability(choice).available:
					actions.append(choice.id)
			if actions.is_empty() or not StoryManager.select_choice(actions[rng.randi_range(0, actions.size() - 1)]):
				_expect(false, "Dead end: " + str(scene.id))
				return
			_expect(GameState.get_inventory_weight() <= GameState.INVENTORY_LIMIT, "Backpack overflow.")
		_expect(StoryManager.get_current_scene().get("type") == "ending", "Route did not finish in 40 choices.")
	print("512 random routes: %d scenes, %d endings" % [seen.size(), endings.size()])


func _test_game_screen() -> void:
	var main := preload("res://scenes/Main.tscn").instantiate()
	add_child(main)
	GameState.text_reveal_animation = false
	main._on_menu_new_game_pressed()
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(main.choice_buttons.size() == 5, "Start choices missing.")
	_expect(main.choices_panel.get_global_rect().end.y <= main.size.y + 1, "Choices below viewport.")
	main._toggle_game_menu()
	main._on_choice_pressed("message_mom")
	_expect(GameState.current_scene_id == "scene_1_1", "Choice accepted behind menu.")
	main._close_game_menu()
	main._open_inventory(false)
	main._on_choice_pressed("message_mom")
	_expect(GameState.current_scene_id == "scene_1_1", "Choice accepted behind inventory.")
	main._on_inventory_back_requested()
	main._on_choice_pressed("message_mom")
	_expect(main.body_label.get_parsed_text().begins_with("Пальцы"), "Reaction did not precede story.")
	GameState.text_reveal_animation = true
	main._on_choice_pressed("push_desk")
	await get_tree().process_frame
	main._open_inventory(false)
	var before: int = main.body_label.visible_characters
	await get_tree().create_timer(0.15).timeout
	_expect(before == main.body_label.visible_characters, "Text advanced behind inventory.")
	main._on_inventory_back_requested()
	main._skip_text_reveal()
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(main.choice_buttons.size() == 5, "Skipped text did not restore choices.")
	GameState.text_size = 32
	GameState.text_speed = 80.0
	main._on_menu_new_game_pressed()
	await get_tree().create_timer(2.5).timeout
	var bar: VScrollBar = main.story_scroll.get_v_scroll_bar()
	_expect(not main.is_revealing_text and bar.max_value > bar.page, "Long text did not finish.")
	_expect(absf(bar.value + bar.page - bar.max_value) < 1.0, "Scroll stopped before final line.")
	main._show_main_menu()
	_expect(main.backdrop.current == "menu", "Menu backdrop not restored.")
	main.queue_free()
	await get_tree().process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
