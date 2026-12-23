extends Control
## G1 Art Pipeline Test: displays 4 tinted copies of character.tscn wearing a
## shared pod hat at both join-screen scale and in-game scale.
## Re-exporting art/characters/blob/idle_animation/blob_idle_*.svg or art/hats/hat_grapes.svg
## under the same filename updates this screen automatically on re-import.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const DEFAULT_HAT: Texture2D = preload("res://art/hats/hat_grapes.svg")

const TEST_COLORS: Array[Color] = [
	Color("#ca3c25"),  # Burnt Tangerine
	Color("#e6aa68"),  # Light Caramel
	Color("#7fb069"),  # Sage Green
	Color("#4d7298"),  # Rich Cerulean
]

@onready var stage: Node2D = $Stage


func _ready() -> void:
	# Row 1: Join-screen scale (~180 px tall in 1920x1080 layout units)
	var large_y: float = 540.0
	var large_xs: Array[float] = [420.0, 780.0, 1140.0, 1500.0]
	for i: int in range(TEST_COLORS.size()):
		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		ch.position = Vector2(large_xs[i], large_y)
		ch.scale = Vector2(1.12, 1.12)
		ch.player_color = TEST_COLORS[i]
		ch.hat_texture = DEFAULT_HAT
		ch.player_number = i + 1
		stage.add_child(ch)

	# Row 2: Shared-screen in-game scale (~110 px tall) to test line weight on TV
	var small_y: float = 875.0
	var small_xs: Array[float] = [600.0, 840.0, 1080.0, 1320.0]
	for i: int in range(TEST_COLORS.size()):
		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		ch.position = Vector2(small_xs[i], small_y)
		ch.scale = Vector2(0.68, 0.68)
		ch.player_color = TEST_COLORS[i]
		ch.hat_texture = DEFAULT_HAT
		ch.player_number = i + 1
		stage.add_child(ch)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.pressed and not key_event.is_echo() and key_event.physical_keycode == KEY_F8:
			get_tree().change_scene_to_file("res://scenes/tester/button_tester.tscn")
