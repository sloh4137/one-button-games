extends Control
## Entry scene: loads settings and transitions into the active milestone scene.
## Currently launches the G4 Join Screen (F1: Join, F2: Button Tester, Shift+F2: Art Test).

const INITIAL_SCENE: String = "res://scenes/join/join_screen.tscn"


func _ready() -> void:
	get_tree().change_scene_to_file.call_deferred(INITIAL_SCENE)
