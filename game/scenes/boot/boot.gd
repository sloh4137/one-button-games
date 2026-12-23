extends Control
## Entry scene: loads settings and transitions into the active milestone scene.
## Currently launches the G1 Art Pipeline Test (4 tinted characters + hat).

const INITIAL_SCENE: String = "res://scenes/art_test/art_test.tscn"


func _ready() -> void:
	get_tree().change_scene_to_file.call_deferred(INITIAL_SCENE)
