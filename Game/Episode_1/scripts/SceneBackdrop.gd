extends Control

const LOCATIONS := {
	"evacuation": ["school", "town", "hospital", "depot"],
	"station": ["station", "dispatch", "dacha", "camp"],
	"routes": ["highway", "forest", "industrial", "railway"],
	"city": ["home", "stage", "police", "mall"]
}

var current: String = ""
var fade: Tween
var base := TextureRect.new()
var overlay := TextureRect.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for layer: TextureRect in [base, overlay]:
		add_child(layer)
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


static func texture_for(location: String) -> Texture2D:
	if location in ["menu", "corridor"]:
		return preload("res://ep_one.jpg")
	for sheet: String in LOCATIONS:
		var tile: int = LOCATIONS[sheet].find(location)
		if tile == -1:
			continue
		var texture := AtlasTexture.new()
		texture.atlas = load("res://assets/backgrounds/%s.png" % sheet) as Texture2D
		# Inset the crop so filtering never samples the adjacent picture.
		var half := (texture.atlas.get_size() * 0.5).floor()
		texture.region = Rect2(Vector2(tile % 2, tile >> 1) * half + Vector2(2, 2), half - Vector2(4, 4))
		texture.filter_clip = true
		return texture
	return null


func change(location: String) -> void:
	if current == location:
		return
	if fade != null and fade.is_valid():
		fade.kill()
		_finish_transition()
	current = location
	overlay.texture = texture_for(location)
	if overlay.texture == null:
		overlay.texture = texture_for("corridor")
	overlay.self_modulate = Color.WHITE if location == "menu" else Color(0.52, 0.52, 0.52)
	if base.texture == null:
		_finish_transition()
		return
	overlay.modulate.a = 0.0
	fade = create_tween()
	fade.tween_property(overlay, "modulate:a", 1.0, 0.65).set_trans(Tween.TRANS_SINE)
	fade.tween_callback(_finish_transition)


func _finish_transition() -> void:
	base.texture = overlay.texture
	base.self_modulate = overlay.self_modulate
	overlay.texture = null
