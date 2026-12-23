extends Control
## Entry scene: loads settings and transitions into the active milestone scene.
## Currently launches the G2 Button Tester (press F8 there to view the G1 Art Test).

const INITIAL_SCENE: String = "res://scenes/tester/button_tester.tscn"


func _ready() -> void:
	get_tree().change_scene_to_file.call_deferred(INITIAL_SCENE)
