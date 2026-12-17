extends Control
## G1 Art Pipeline Test: displays 4 tinted copies of character.tscn wearing a
## shared pod hat at both join-screen scale and in-game scale.
## Overwriting the PNGs under art/characters/blob/ or art/hats/hat_tophat.png
## from Procreate updates this screen automatically on re-import.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const DEFAULT_HAT: Texture2D = preload("res://art/hats/hat_tophat.png")

const TEST_COLORS: Array[Color] = [
	Color(0.94, 0.30, 0.44, 1.0),  # Coral Red
	Color(1.00, 0.80, 0.28, 1.0),  # Sunny Gold
	Color(0.16, 0.82, 0.62, 1.0),  # Mint Teal
	Color(0.24, 0.60, 0.96, 1.0),  # Sky Blue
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
