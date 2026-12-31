extends Node
## Coordinates top-level party flow (boot -> join -> menu -> playlist ->
## minigame_shell -> results -> scoreboard -> menu), crash-safe save/continue
## to user://party_save.json, party audio preferences, window fullscreen
## behavior, and global dev shortcuts:
##   F1 join, F2 tester / Shift+F2 art test, F3 debug overlay,
##   F4 bots / Shift+F4 reset, F5 note mode, F6 split-screen test,
##   F11 fullscreen, F12 4K screenshot (3840x2160).

const SAVE_PATH: String = "user://party_save.json"
const SAVE_TMP_PATH: String = "user://party_save.json.tmp"
const SCREENSHOT_DIR: String = "user://screenshots"
const SAVE_VERSION: int = 1
const PRACTICE_DURATION_SEC: float = 30.0

const BOOT_SCENE: String = "res://scenes/boot/boot.tscn"
const JOIN_SCENE: String = "res://scenes/join/join_screen.tscn"
const MENU_SCENE: String = "res://scenes/menu/menu.tscn"
const SHELL_SCENE: String = "res://core/minigame_shell.tscn"
const SCOREBOARD_SCENE: String = "res://scenes/scoreboard/scoreboard_screen.tscn"
const TESTER_SCENE: String = "res://scenes/tester/button_tester.tscn"
const ART_TEST_SCENE: String = "res://scenes/art_test/art_test.tscn"
const SPLIT_TEST_SCENE: String = "res://scenes/split_test/split_screen_test.tscn"

signal party_started()
signal party_saved()
signal party_restored()
signal playlist_finished()

var debug_overlay: DebugOverlay = null
var party_active: bool = false

## Party-wide audio defaults (restored between mini-games and saved to user://).
var party_scale_preset: String = "major"
var party_scale_root: int = 0
var global_note_mode: MusicScale.NoteMode = MusicScale.NoteMode.PER_PLAYER

## Active playlist execution state (Free Play = 1-entry playlist; Story = many).
var current_playlist: Playlist = null
var playlist_index: int = -1
var playlist_stage: String = "idle"   # "idle" | "before" | "game" | "scoreboard" | "after"
var pending_minigame_info: MinigameInfo = null
var pending_minigame_options: Dictionary = {}
var scoreboard_return_to_playlist: bool = false

var _suppress_autosave: bool = false
var _capturing_4k: bool = false
var _toast_layer: CanvasLayer = null
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_tween: Tween = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not OS.has_feature("editor"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	_attach_debug_overlay()
	_connect_autosave_signals()
	apply_party_audio_settings()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if not key_event.pressed or key_event.is_echo():
			return
		match key_event.physical_keycode:
			KEY_F1:
				get_viewport().set_input_as_handled()
				go_to_join()
			KEY_F2:
				get_viewport().set_input_as_handled()
				if key_event.shift_pressed:
					go_to_art_test()
				else:
					go_to_tester()
			KEY_F3:
				if debug_overlay != null:
					get_viewport().set_input_as_handled()
					debug_overlay.toggle()
			KEY_F4:
				get_viewport().set_input_as_handled()
				if key_event.shift_pressed:
					start_new_party(false)
				else:
					Players.cycle_bot_count()
			KEY_F5:
				get_viewport().set_input_as_handled()
				var next_mode: MusicScale.NoteMode = Sfx.toggle_note_mode()
				global_note_mode = next_mode
				if party_active:
					save_party()
			KEY_F6:
				get_viewport().set_input_as_handled()
				go_to_split_test()
			KEY_F11:
				get_viewport().set_input_as_handled()
				toggle_fullscreen()
			KEY_F12:
				get_viewport().set_input_as_handled()
				capture_4k_screenshot()


# ---------------------------------------------------------------------------
# Party Flow: Join -> Menu -> Playlist -> Shell -> Scoreboard -> Menu
# ---------------------------------------------------------------------------

## Transitions from the Join Screen into the party Menu.
func start_party() -> bool:
	if Players.get_joined_count() <= 0:
		return false
	party_active = true
	Players.allow_join = false
	Scoreboard.ensure_players_tracked(Players.get_joined_players())
	apply_party_audio_settings()
	save_party()
	party_started.emit()
	return _change_scene(MENU_SCENE)


## Launches a 1-entry Free Play playlist for the selected mini-game.
func start_free_play(info: MinigameInfo, extra_options: Dictionary = {}) -> bool:
	if info == null:
		return false
	var merged_opts: Dictionary = info.default_options.duplicate(true)
	for k: Variant in extra_options.keys():
		merged_opts[k] = extra_options[k]
	var pl: Playlist = Playlist.create_single(info.id, merged_opts)
	return start_playlist(pl, 0)


## Launches an unscored 30-second Practice round for `info` (triggered by host X / P).
## Never modifies Scoreboard totals or rounds_played.
func start_practice(info: MinigameInfo, extra_options: Dictionary = {}) -> bool:
	if info == null:
		return false
	party_active = true
	Players.allow_join = false
	var merged_opts: Dictionary = info.default_options.duplicate(true)
	for k: Variant in extra_options.keys():
		merged_opts[k] = extra_options[k]
	merged_opts["practice"] = true
	merged_opts["round_seconds"] = PRACTICE_DURATION_SEC
	pending_minigame_info = info
	pending_minigame_options = merged_opts
	return _change_scene(SHELL_SCENE)


## Handles exiting a Practice round without recording any points to Scoreboard.
## `action`: "play_real" | "practice_again" | "menu"
func complete_practice_round(info: MinigameInfo, action: String = "menu") -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	apply_party_audio_settings()
	if info == null or action == "menu":
		if current_playlist != null:
			_clear_playlist_state()
		go_to_menu()
		return
	if action == "practice_again":
		start_practice(info)
		return
	# "play_real": launch the full scored round cleanly.
	if current_playlist != null and playlist_index >= 0 and playlist_index < current_playlist.size():
		_launch_current_playlist_entry(true)
	else:
		start_free_play(info)


## Starts executing a Playlist (Free Play or Story) from `start_index`.
func start_playlist(playlist: Playlist, start_index: int = 0) -> bool:
	if playlist == null or playlist.is_empty():
		return false
	if start_index < 0 or start_index >= playlist.size():
		return false

	party_active = true
	Players.allow_join = false
	current_playlist = playlist
	playlist_index = start_index
	return _launch_current_playlist_entry(false)


## Called by MinigameShell after the Results screen when the host advances.
## Applies round points, saves crash-safe state to user://, and opens Scoreboard.
func complete_minigame_round(info: MinigameInfo, results: MinigameResults) -> void:
	if bool(pending_minigame_options.get("practice", false)):
		complete_practice_round(info, "menu")
		return
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	apply_party_audio_settings()

	var mg_id: String = info.id if info != null else ""
	var mg_title: String = info.title if info != null else "Mini-Game"
	Scoreboard.apply_round_results(mg_id, mg_title, results, Players.get_joined_pids())

	playlist_stage = "scoreboard"
	scoreboard_return_to_playlist = (current_playlist != null)
	# Advance saved pointer past the completed round so Continue after a crash
	# resumes cleanly at the next playlist entry (or menu for free play).
	save_party()
	_change_scene(SCOREBOARD_SCENE)


## Called by ScoreboardScreen when the host presses Confirm to continue.
func finish_scoreboard() -> void:
	get_tree().paused = false
	apply_party_audio_settings()

	if not scoreboard_return_to_playlist or current_playlist == null:
		scoreboard_return_to_playlist = false
		go_to_menu()
		return

	scoreboard_return_to_playlist = false
	var entry: Dictionary = current_playlist.get_entry(playlist_index)
	var after_scene: String = String(entry.get("after_scene", ""))
	if after_scene != "" and ResourceLoader.exists(after_scene):
		playlist_stage = "after"
		save_party()
		_change_scene(after_scene)
		return

	_advance_playlist()


## Hook for future story mode `before_scene` / `after_scene` scenes to hand back control.
func finish_cutscene() -> void:
	if current_playlist == null:
		go_to_menu()
		return
	if playlist_stage == "before":
		_launch_current_playlist_entry(true)
	elif playlist_stage == "after":
		_advance_playlist()
	else:
		go_to_menu()


## Called by PauseMenu -> Restart during a mini-game.
func restart_current_minigame() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	if pending_minigame_info == null:
		go_to_menu()
		return
	playlist_stage = "game"
	_change_scene(SHELL_SCENE)


## Called by PauseMenu -> Skip during a mini-game (skips without awarding points).
func skip_current_minigame() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	apply_party_audio_settings()
	if current_playlist != null:
		_advance_playlist()
	else:
		go_to_menu()


## Called by PauseMenu -> Quit to Menu.
func quit_playlist_to_menu() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	apply_party_audio_settings()
	_clear_playlist_state()
	if party_active:
		save_party()
	go_to_menu()


func go_to_menu() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	Players.allow_join = false
	apply_party_audio_settings()
	_change_scene(MENU_SCENE)


func go_to_scoreboard() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	apply_party_audio_settings()
	Scoreboard.ensure_players_tracked(Players.get_joined_players())
	scoreboard_return_to_playlist = false
	_change_scene(SCOREBOARD_SCENE)


func go_to_join() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	Players.allow_join = true
	apply_party_audio_settings()
	_change_scene(JOIN_SCENE)


func go_to_tester() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	_change_scene(TESTER_SCENE)


func go_to_art_test() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	_change_scene(ART_TEST_SCENE)


func go_to_split_test() -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	_change_scene(SPLIT_TEST_SCENE)


## Resets scores only (keeping joined players, colors, and hats), then saves.
func reset_scoreboard_only() -> void:
	Scoreboard.reset()
	Scoreboard.ensure_players_tracked(Players.get_joined_players())
	if party_active:
		save_party()


## Starts a brand-new party (clears saved file, resets players & scores).
func start_new_party(navigate_to_join: bool = true) -> void:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	_suppress_autosave = true
	_clear_playlist_state()
	party_active = false
	Players.reset_party()
	Scoreboard.reset()
	clear_saved_party()
	_suppress_autosave = false
	apply_party_audio_settings()
	if navigate_to_join:
		go_to_join()


# ---------------------------------------------------------------------------
# Audio Scale & Note Mode Management
# ---------------------------------------------------------------------------

func set_global_note_mode(mode: MusicScale.NoteMode) -> void:
	global_note_mode = mode
	Sfx.set_note_mode(mode)
	if party_active:
		save_party()


func set_party_scale(preset_id: String, root_note: int = 0) -> void:
	party_scale_preset = preset_id if MusicScale.PRESETS.has(preset_id) else "major"
	party_scale_root = posmod(root_note, 12)
	apply_party_audio_settings()
	if party_active:
		save_party()


func apply_party_audio_settings() -> void:
	if Sfx == null:
		return
	Sfx.set_scale(MusicScale.preset(party_scale_preset, party_scale_root))
	Sfx.set_note_mode(global_note_mode)


func apply_minigame_audio_settings(info: MinigameInfo) -> void:
	if Sfx == null:
		return
	if info != null and info.scale != null:
		Sfx.set_scale(info.scale)
	else:
		Sfx.set_scale(MusicScale.preset(party_scale_preset, party_scale_root))

	if info != null and info.note_mode == MinigameInfo.NoteModeOverride.PER_PLAYER:
		Sfx.set_note_mode(MusicScale.NoteMode.PER_PLAYER)
	elif info != null and info.note_mode == MinigameInfo.NoteModeOverride.PER_POD:
		Sfx.set_note_mode(MusicScale.NoteMode.PER_POD)
	else:
		Sfx.set_note_mode(global_note_mode)


# ---------------------------------------------------------------------------
# Crash-Safe Save & Continue (user://party_save.json)
# ---------------------------------------------------------------------------

func build_save_dict() -> Dictionary:
	var pl_dict: Dictionary = {
		"active": null,
		"index": -1,
		"stage": "idle",
	}
	if current_playlist != null and not current_playlist.is_empty():
		var resume_index: int = playlist_index
		var resume_stage: String = playlist_stage
		# If we just completed a round (now on scoreboard), the next step after
		# a crash is the following entry (or back to menu if it was the last entry).
		if playlist_stage == "scoreboard":
			resume_index = playlist_index + 1
			resume_stage = "next"
		if resume_index >= 0 and resume_index < current_playlist.size():
			pl_dict = {
				"active": current_playlist.to_save_dict(),
				"index": resume_index,
				"stage": resume_stage,
			}

	return {
		"version": SAVE_VERSION,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"party_active": party_active,
		"players": Players.to_save_dict(),
		"scoreboard": Scoreboard.to_save_dict(),
		"audio": {
			"note_mode": int(global_note_mode),
			"scale_preset": party_scale_preset,
			"scale_root": party_scale_root,
		},
		"playlist": pl_dict,
	}


func save_party(path: String = SAVE_PATH) -> bool:
	if _suppress_autosave:
		return false
	if Players.get_joined_count() <= 0:
		return false

	var payload: Dictionary = build_save_dict()
	var json_text: String = JSON.stringify(payload, "\t")
	var tmp_path: String = path + ".tmp"

	var f: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		# Fallback to direct write if tmp creation fails
		f = FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			push_warning("GameManager: Failed to write party save at '%s'" % path)
			return false
		f.store_string(json_text)
		f.close()
		party_saved.emit()
		return true

	f.store_string(json_text)
	f.close()

	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)
	var abs_dst: String = ProjectSettings.globalize_path(path)
	var rename_err: Error = DirAccess.rename_absolute(abs_tmp, abs_dst)
	if rename_err != OK:
		# Fallback to direct write if rename is blocked on this filesystem
		var f2: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		if f2 != null:
			f2.store_string(json_text)
			f2.close()
		DirAccess.remove_absolute(abs_tmp)

	party_saved.emit()
	return true


func read_saved_party_dict(path: String = SAVE_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	if text.strip_edges() == "":
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


func has_saved_party(path: String = SAVE_PATH) -> bool:
	var data: Dictionary = read_saved_party_dict(path)
	if data.is_empty():
		return false
	var players_var: Variant = data.get("players", {})
	if not (players_var is Dictionary):
		return false
	var arr_var: Variant = (players_var as Dictionary).get("players", [])
	return (arr_var is Array) and not (arr_var as Array).is_empty()


func peek_saved_party(path: String = SAVE_PATH) -> Dictionary:
	var data: Dictionary = read_saved_party_dict(path)
	if data.is_empty():
		return {}
	var players_dict: Dictionary = data.get("players", {}) as Dictionary if data.get("players", null) is Dictionary else {}
	var players_arr: Array = players_dict.get("players", []) as Array if players_dict.get("players", null) is Array else []
	var sb_dict: Dictionary = data.get("scoreboard", {}) as Dictionary if data.get("scoreboard", null) is Dictionary else {}
	var totals_dict: Dictionary = sb_dict.get("totals", {}) as Dictionary if sb_dict.get("totals", null) is Dictionary else {}
	var pl_dict: Dictionary = data.get("playlist", {}) as Dictionary if data.get("playlist", null) is Dictionary else {}

	var pod_counts: Dictionary = {}
	for item: Variant in players_arr:
		if item is Dictionary:
			var pod_id: int = int((item as Dictionary).get("pod_id", 0))
			if pod_id >= 1:
				pod_counts[pod_id] = int(pod_counts.get(pod_id, 0)) + 1
	var full_pods: int = 0
	for cnt_var: Variant in pod_counts.values():
		if int(cnt_var) == Players.SLOTS_PER_POD:
			full_pods += 1

	var top_score: int = 0
	for val_var: Variant in totals_dict.values():
		top_score = maxi(top_score, int(val_var))

	var has_pending_playlist: bool = (pl_dict.get("active", null) is Dictionary) and int(pl_dict.get("index", -1)) >= 0
	return {
		"player_count": players_arr.size(),
		"full_pod_count": full_pods,
		"rounds_played": int(sb_dict.get("rounds_played", 0)),
		"top_score": top_score,
		"saved_at_unix": int(data.get("saved_at_unix", 0)),
		"has_pending_playlist": has_pending_playlist,
	}


func restore_from_save_dict(data: Dictionary) -> bool:
	if data.is_empty():
		return false
	var players_var: Variant = data.get("players", {})
	if not (players_var is Dictionary):
		return false

	_suppress_autosave = true
	_clear_playlist_state()

	Players.from_save_dict(players_var as Dictionary)
	if Players.get_joined_count() <= 0:
		_suppress_autosave = false
		return false

	var sb_var: Variant = data.get("scoreboard", {})
	if sb_var is Dictionary:
		Scoreboard.from_save_dict(sb_var as Dictionary)
	else:
		Scoreboard.reset()
	Scoreboard.ensure_players_tracked(Players.get_joined_players())

	var audio_var: Variant = data.get("audio", {})
	if audio_var is Dictionary:
		var ad: Dictionary = audio_var as Dictionary
		var mode_int: int = int(ad.get("note_mode", int(MusicScale.NoteMode.PER_PLAYER)))
		global_note_mode = MusicScale.NoteMode.PER_POD if mode_int == int(MusicScale.NoteMode.PER_POD) else MusicScale.NoteMode.PER_PLAYER
		var preset_id: String = String(ad.get("scale_preset", "major"))
		party_scale_preset = preset_id if MusicScale.PRESETS.has(preset_id) else "major"
		party_scale_root = posmod(int(ad.get("scale_root", 0)), 12)
	apply_party_audio_settings()

	var pl_var: Variant = data.get("playlist", {})
	if pl_var is Dictionary:
		var pld: Dictionary = pl_var as Dictionary
		var active_var: Variant = pld.get("active", null)
		var idx: int = int(pld.get("index", -1))
		if active_var is Dictionary and idx >= 0:
			var restored_pl: Playlist = Playlist.from_save_dict(active_var as Dictionary)
			if idx < restored_pl.size():
				current_playlist = restored_pl
				playlist_index = idx
				playlist_stage = String(pld.get("stage", "next"))

	party_active = true
	Players.allow_join = false
	_suppress_autosave = false
	party_restored.emit()
	return true


func continue_saved_party(path: String = SAVE_PATH) -> bool:
	var data: Dictionary = read_saved_party_dict(path)
	if not restore_from_save_dict(data):
		return false
	if current_playlist != null and playlist_index >= 0 and playlist_index < current_playlist.size():
		return _launch_current_playlist_entry(false)
	return _change_scene(MENU_SCENE)


func clear_saved_party(path: String = SAVE_PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var tmp_path: String = path + ".tmp"
	if FileAccess.file_exists(tmp_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))


# ---------------------------------------------------------------------------
# Window / Dev Helpers
# ---------------------------------------------------------------------------

func toggle_fullscreen() -> void:
	var current_mode: DisplayServer.WindowMode = DisplayServer.window_get_mode()
	if current_mode == DisplayServer.WINDOW_MODE_FULLSCREEN or current_mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


## Saves a native 3840x2160 PNG screenshot to user://screenshots/ (game-plan Section 2a).
## On a native 4K window it captures directly; on smaller screens it renders a
## fresh 4K SubViewport clone (preserving state via get/restore_screenshot_state)
## so nested SplitScreen SubViewports render at full 2x native 4K pixels.
func capture_4k_screenshot() -> void:
	if _capturing_4k:
		return
	_capturing_4k = true

	var abs_dir: String = ProjectSettings.globalize_path(SCREENSHOT_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)

	var dt: Dictionary = Time.get_datetime_dict_from_system()
	var filename: String = "shot_%04d%02d%02d_%02d%02d%02d_4k.png" % [
		int(dt["year"]), int(dt["month"]), int(dt["day"]),
		int(dt["hour"]), int(dt["minute"]), int(dt["second"]),
	]
	var save_path: String = "%s/%s" % [SCREENSHOT_DIR, filename]
	var abs_path: String = ProjectSettings.globalize_path(save_path)

	var img: Image = null
	var root_vp: Viewport = get_viewport()
	var cur_scene: Node = get_tree().current_scene

	if root_vp != null and root_vp.size.x >= 3840 and root_vp.size.y >= 2160:
		await RenderingServer.frame_post_draw
		img = root_vp.get_texture().get_image()
	elif cur_scene != null and cur_scene.scene_file_path != "" and ResourceLoader.exists(cur_scene.scene_file_path):
		var packed: PackedScene = load(cur_scene.scene_file_path) as PackedScene
		if packed != null:
			var capture_vp: SubViewport = SubViewport.new()
			capture_vp.name = "Capture4KViewport"
			capture_vp.size = Vector2i(3840, 2160)
			capture_vp.size_2d_override = Vector2i(1920, 1080)
			capture_vp.size_2d_override_stretch = true
			capture_vp.disable_3d = true
			capture_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			capture_vp.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			add_child(capture_vp)

			var clone: Node = packed.instantiate()
			capture_vp.add_child(clone)
			if cur_scene.has_method("get_screenshot_state") and clone.has_method("restore_screenshot_state"):
				var state_var: Variant = cur_scene.call("get_screenshot_state")
				if state_var is Dictionary:
					clone.call("restore_screenshot_state", state_var as Dictionary)

			# Wait 3 rendered frames so clone layout + nested SplitScreen SubViewports draw at 4K.
			for _i: int in range(3):
				await RenderingServer.frame_post_draw

			img = capture_vp.get_texture().get_image()
			capture_vp.queue_free()

	if img == null and root_vp != null:
		await RenderingServer.frame_post_draw
		img = root_vp.get_texture().get_image()
		if img != null and (img.get_width() != 3840 or img.get_height() != 2160):
			img.resize(3840, 2160, Image.INTERPOLATE_LANCZOS)

	if img != null:
		var err: Error = img.save_png(save_path)
		if err == OK:
			print("Saved 4K screenshot (%dx%d): %s" % [img.get_width(), img.get_height(), abs_path])
			_show_toast("Saved %dx%d screenshot: %s" % [img.get_width(), img.get_height(), abs_path])
			Sfx.play_degree(4, 5, 0.05)
		else:
			push_warning("GameManager: Failed to save 4K screenshot to '%s' (err %d)" % [abs_path, err])
			_show_toast("Failed to save screenshot (err %d)" % err)
	else:
		_show_toast("Screenshot capture failed")

	_capturing_4k = false


func _show_toast(message: String) -> void:
	if _toast_layer == null:
		_toast_layer = CanvasLayer.new()
		_toast_layer.name = "ToastLayer"
		_toast_layer.layer = 110
		_toast_layer.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(_toast_layer)

		var margin: MarginContainer = MarginContainer.new()
		margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_theme_constant_override("margin_top", 18)
		margin.add_theme_constant_override("margin_left", 40)
		margin.add_theme_constant_override("margin_right", 40)
		_toast_layer.add_child(margin)

		var center: CenterContainer = CenterContainer.new()
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_child(center)

		var st: StyleBoxFlat = StyleBoxFlat.new()
		st.bg_color = Color(0.10, 0.12, 0.16, 0.92)
		st.border_color = Color("#4c9f50")
		st.set_border_width_all(2)
		st.set_corner_radius_all(12)
		st.content_margin_left = 20
		st.content_margin_right = 20
		st.content_margin_top = 10
		st.content_margin_bottom = 10

		_toast_panel = PanelContainer.new()
		_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_toast_panel.add_theme_stylebox_override("panel", st)
		center.add_child(_toast_panel)

		_toast_label = Label.new()
		_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_toast_label.add_theme_font_size_override("font_size", 18)
		_toast_label.add_theme_color_override("font_color", Color(0.95, 0.97, 0.99, 1.0))
		_toast_panel.add_child(_toast_label)

	_toast_label.text = message
	_toast_panel.visible = true
	_toast_panel.modulate.a = 1.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(3.0)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.45)
	_toast_tween.tween_callback(func() -> void:
		if _toast_panel != null:
			_toast_panel.visible = false
	)


# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------

func _launch_current_playlist_entry(skip_before: bool) -> bool:
	if current_playlist == null or playlist_index < 0 or playlist_index >= current_playlist.size():
		_clear_playlist_state()
		return _change_scene(MENU_SCENE)

	var entry: Dictionary = current_playlist.get_entry(playlist_index)
	if not skip_before:
		var before_scene: String = String(entry.get("before_scene", ""))
		if before_scene != "" and ResourceLoader.exists(before_scene):
			playlist_stage = "before"
			save_party()
			return _change_scene(before_scene)

	var mg_id: String = String(entry.get("minigame_id", ""))
	var info: MinigameInfo = MinigameRegistry.get_by_id(mg_id)
	if info == null:
		push_warning("GameManager: Unknown minigame_id '%s' in playlist" % mg_id)
		return _advance_playlist()

	pending_minigame_info = info
	var opts_var: Variant = entry.get("options", {})
	pending_minigame_options = (opts_var as Dictionary).duplicate(true) if opts_var is Dictionary else {}
	playlist_stage = "game"
	save_party()
	return _change_scene(SHELL_SCENE)


func _advance_playlist() -> bool:
	if current_playlist == null:
		return _go_to_menu_checked()
	playlist_index += 1
	if playlist_index < current_playlist.size():
		return _launch_current_playlist_entry(false)
	else:
		_clear_playlist_state()
		save_party()
		playlist_finished.emit()
		return _go_to_menu_checked()


func _go_to_menu_checked() -> bool:
	get_tree().paused = false
	Players.bot_think_callback = Callable()
	Players.allow_join = false
	apply_party_audio_settings()
	return _change_scene(MENU_SCENE)


func _clear_playlist_state() -> void:
	current_playlist = null
	playlist_index = -1
	playlist_stage = "idle"
	pending_minigame_info = null
	pending_minigame_options = {}
	scoreboard_return_to_playlist = false


func _change_scene(scene_path: String) -> bool:
	if not ResourceLoader.exists(scene_path):
		push_warning("GameManager: Scene not found '%s'" % scene_path)
		return false
	var err: Error = get_tree().change_scene_to_file(scene_path)
	return err == OK


func _connect_autosave_signals() -> void:
	if Players == null:
		return
	Players.player_identity_changed.connect(_on_party_data_mutated)
	Players.pod_hat_changed.connect(_on_pod_hat_mutated)


func _on_party_data_mutated(_pid: int) -> void:
	if party_active and not _suppress_autosave:
		save_party()


func _on_pod_hat_mutated(_pod_id: int, _hat_id: String) -> void:
	if party_active and not _suppress_autosave:
		save_party()


func _attach_debug_overlay() -> void:
	if debug_overlay != null:
		return
	debug_overlay = DebugOverlay.new()
	debug_overlay.name = "DebugOverlay"
	debug_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(debug_overlay)
