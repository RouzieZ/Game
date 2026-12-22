extends Node

const UI_TEXT_COLOR: Color = Color("#e2e6ea")
const UI_MUTED_COLOR: Color = Color("#8d98a8")
const UI_HOVER_COLOR: Color = Color(1, 1, 1, 0.15)
const UI_PRESSED_COLOR: Color = Color(1, 1, 1, 0.09)

var music_player: AudioStreamPlayer
var previous: AudioStreamPlayer
var transition: Tween
var track: String = ""
var effects: Array[AudioStreamPlayer] = []
var next_effect: int = 0
var closing := false


func _ready() -> void:
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web"):
		get_tree().auto_accept_quit = false
		get_window().close_requested.connect(_on_close_requested)
	music_player = _player("Music")
	previous = _player("Music")
	for index in 4:
		effects.append(_player("SFX"))


func _player(bus_name: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus_name
	add_child(player)
	return player


func play_music(name_id: String) -> void:
	if closing or DisplayServer.get_name() == "headless":
		return
	if track == name_id and music_player.playing:
		return
	var music := load("res://audio/music/%s.ogg" % name_id) as AudioStreamOggVorbis
	if music == null:
		return
	music.loop = true
	track = name_id
	if transition != null and transition.is_valid():
		transition.kill()
	var incoming := previous
	previous = music_player
	music_player = incoming
	music_player.stop()
	music_player.stream = music
	music_player.volume_linear = 0.0
	music_player.play()
	transition = create_tween().set_parallel()
	transition.tween_property(previous, "volume_linear", 0.0, 1.2)
	transition.tween_property(music_player, "volume_linear", 0.65, 1.2)
	transition.chain().tween_callback(previous.stop)


func play_sound(cue: String) -> void:
	if closing or cue.is_empty() or GameState.sound_volume <= 0.001 or DisplayServer.get_name() == "headless":
		return
	var player := effects[next_effect]
	next_effect = (next_effect + 1) % effects.size()
	player.stream = load("res://audio/sfx/%s.wav" % cue) as AudioStream
	player.play()


func _on_close_requested() -> void:
	if closing:
		return
	closing = true
	shutdown()
	# The audio thread releases active Ogg playbacks on its next mixing cycles.
	await get_tree().create_timer(0.15, true, false, true).timeout
	get_tree().quit()


func shutdown() -> void:
	if transition != null and transition.is_valid():
		transition.kill()
	for player: AudioStreamPlayer in [music_player, previous] + effects:
		player.stop()
		player.stream = null


func style_menu_button(button: Button, content_padding: int = 12) -> void:
	if button.focus_mode != Control.FOCUS_NONE:
		button.button_down.connect(play_sound.bind("click"))
	var normal := _create_button_style(Color(0, 0, 0, 0), content_padding)
	var hover := _create_button_style(UI_HOVER_COLOR, content_padding)
	var pressed := _create_button_style(UI_PRESSED_COLOR, content_padding)
	var disabled := _create_button_style(Color(0, 0, 0, 0), content_padding)

	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("focus", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	button.add_theme_color_override("font_color", UI_TEXT_COLOR)
	button.add_theme_color_override("font_hover_color", UI_TEXT_COLOR)
	button.add_theme_color_override("font_focus_color", UI_TEXT_COLOR)
	button.add_theme_color_override("font_pressed_color", UI_TEXT_COLOR)
	button.add_theme_color_override("font_hover_pressed_color", UI_TEXT_COLOR)
	button.add_theme_color_override("font_disabled_color", UI_MUTED_COLOR)


func create_surface_style(alpha: float = 0.72, padding: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.045, 0.06, clampf(alpha, 0.0, 1.0))
	style.set_corner_radius_all(6)
	style.content_margin_left = float(padding)
	style.content_margin_top = float(padding)
	style.content_margin_right = float(padding)
	style.content_margin_bottom = float(padding)
	return style


func _exit_tree() -> void:
	shutdown()


func _create_button_style(background: Color, padding: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.set_corner_radius_all(6)
	style.content_margin_left = float(padding)
	style.content_margin_top = 7.0
	style.content_margin_right = float(padding)
	style.content_margin_bottom = 7.0
	return style
