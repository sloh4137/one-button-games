extends Node
## Coordinates top-level party flow (boot -> join -> menu -> playlist ->
## results -> scoreboard -> menu), window fullscreen behavior, and global
## dev shortcuts (F1 join, F2 tester / Shift+F2 art test, F3 debug overlay,
## F4 bots / Shift+F4 reset, F5 note mode, F11 fullscreen).
## Full playlist/menu/scoreboard flow lands in G5.

const JOIN_SCENE: String = "res://scenes/join/join_screen.tscn"
const MENU_SCENE: String = "res://scenes/menu/menu.tscn"
const TESTER_SCENE: String = "res://scenes/tester/button_tester.tscn"
const ART_TEST_SCENE: String = "res://scenes/art_test/art_test.tscn"

signal party_started()

var debug_overlay: DebugOverlay = null
var party_active: bool = false


func _ready() -> void:
	if not OS.has_feature("editor"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	_attach_debug_overlay()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if not key_event.pressed or key_event.is_echo():
			return
		match key_event.physical_keycode:
			KEY_F1:
				go_to_join()
				get_viewport().set_input_as_handled()
			KEY_F2:
				if key_event.shift_pressed:
					go_to_art_test()
				else:
					go_to_tester()
				get_viewport().set_input_as_handled()
			KEY_F3:
				if debug_overlay != null:
					debug_overlay.toggle()
					get_viewport().set_input_as_handled()
			KEY_F4:
				if key_event.shift_pressed:
					Players.reset_party()
				else:
					Players.cycle_bot_count()
				get_viewport().set_input_as_handled()
			KEY_F5:
				Sfx.toggle_note_mode()
				get_viewport().set_input_as_handled()
			KEY_F11:
				toggle_fullscreen()
				get_viewport().set_input_as_handled()


## Transitions from the Join Screen into the party Menu (G5).
## Returns true if a scene transition occurred, or false when menu.tscn is not yet built.
func start_party() -> bool:
	if Players.get_joined_count() <= 0:
		return false
	party_active = true
	Players.allow_join = false
	party_started.emit()
	if ResourceLoader.exists(MENU_SCENE):
		get_tree().change_scene_to_file(MENU_SCENE)
		return true
	return false


func go_to_join() -> void:
	Players.allow_join = true
	if ResourceLoader.exists(JOIN_SCENE):
		get_tree().change_scene_to_file(JOIN_SCENE)


func go_to_tester() -> void:
	if ResourceLoader.exists(TESTER_SCENE):
		get_tree().change_scene_to_file(TESTER_SCENE)


func go_to_art_test() -> void:
	if ResourceLoader.exists(ART_TEST_SCENE):
		get_tree().change_scene_to_file(ART_TEST_SCENE)


func toggle_fullscreen() -> void:
	var current_mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	if current_mode == DisplayServer.WINDOW_MODE_FULLSCREEN or current_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _attach_debug_overlay() -> void:
	if debug_overlay != null:
		return
	debug_overlay = DebugOverlay.new()
	debug_overlay.name = "DebugOverlay"
	add_child(debug_overlay)
