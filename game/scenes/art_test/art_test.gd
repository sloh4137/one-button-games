extends Control
## Art Pipeline Test: displays 4 tinted copies of character.tscn wearing a
## shared pod hat across Idle, Run, and Dance animations at both join-screen
## scale and in-game scale.
## Re-exporting SVGs under art/characters/blob/*_animation/ or art/hats/
## updates this screen automatically on re-import.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const DEFAULT_HAT: Texture2D = preload("res://art/hats/hat_grapes.svg")

const TEST_COLORS: Array[Color] = [
	Color("#ca3c25"),  # Burnt Tangerine
	Color("#ec8b3a"),  # Apricot Orange
	Color("#7fb069"),  # Sage Green
	Color("#4d7298"),  # Rich Cerulean
]

const ANIMATION_ROWS: Array[Dictionary] = [
	{"anim": &"idle", "label": "IDLE", "y": 375.0},
	{"anim": &"run", "label": "RUN", "y": 680.0},
	{"anim": &"dance", "label": "DANCE", "y": 985.0},
]

const LARGE_SCALE: Vector2 = Vector2(0.95, 0.95)
const LARGE_XS: Array[float] = [280.0, 560.0, 840.0, 1120.0]

const SMALL_SCALE: Vector2 = Vector2(0.60, 0.60)
const SMALL_XS: Array[float] = [1375.0, 1525.0, 1675.0, 1825.0]

@onready var stage: Node2D = $Stage


func _ready() -> void:
	for row: Dictionary in ANIMATION_ROWS:
		var anim_name: StringName = row["anim"] as StringName
		var row_label: String = String(row["label"])
		var ground_y: float = float(row["y"])

		_add_row_guides(row_label, ground_y)

		# Left side: join-screen scale (4 colors)
		for i: int in range(TEST_COLORS.size()):
			var ch: PartyCharacter = _spawn_character(anim_name, Vector2(LARGE_XS[i], ground_y), LARGE_SCALE, i)
			stage.add_child(ch)

		# Right side: shared-screen in-game scale (4 colors)
		for i: int in range(TEST_COLORS.size()):
			var ch: PartyCharacter = _spawn_character(anim_name, Vector2(SMALL_XS[i], ground_y), SMALL_SCALE, i)
			stage.add_child(ch)


func _spawn_character(anim_name: StringName, pos: Vector2, char_scale: Vector2, color_idx: int) -> PartyCharacter:
	var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
	ch.position = pos
	ch.scale = char_scale
	ch.player_color = TEST_COLORS[color_idx]
	ch.hat_texture = DEFAULT_HAT
	ch.player_number = color_idx + 1
	ch.initial_animation = anim_name
	return ch


func _add_row_guides(row_label: String, ground_y: float) -> void:
	var line: ColorRect = ColorRect.new()
	line.position = Vector2(60.0, ground_y)
	line.size = Vector2(1820.0, 3.0)
	line.color = Color(0.75, 0.72, 0.67, 1.0)
	add_child(line)
	move_child(line, stage.get_index())

	var badge: Label = Label.new()
	badge.text = row_label
	badge.position = Vector2(56.0, ground_y - 115.0)
	badge.size = Vector2(120.0, 44.0)
	badge.add_theme_font_size_override("font_size", 26)
	badge.add_theme_color_override("font_color", Color(0.32, 0.33, 0.38, 1.0))
	add_child(badge)
	move_child(badge, stage.get_index())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.is_echo() and key_event.physical_keycode == KEY_F2:
			get_viewport().set_input_as_handled()
			get_tree().change_scene_to_file("res://scenes/tester/button_tester.tscn")
