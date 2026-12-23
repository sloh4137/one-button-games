extends Node
## Coordinates top-level party flow (boot -> join -> menu -> playlist ->
## results -> scoreboard -> menu), window fullscreen behavior, and global
## dev shortcuts (F3 debug overlay, F4 bots, F5 note mode, F11 fullscreen).
## Full flow lands in G5.

var debug_overlay: DebugOverlay = null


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
