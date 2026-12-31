class_name MinigameShell
extends Control
## Wraps every mini-game in the standard party flow (game-plan Section 4c):
##   1. Title card + how-to-play + looping demo
##   2. Ready check (every active player taps to hop; host can force-start)
##   3. Countdown (3 - 2 - 1 - GO with in-key beeps)
##   4. Active mini-game (with Pause Menu on host_back and gamepad disconnect)
##   5. Results (Top-3 podium + every placement + round points + spectators)
##   6. Hands off to GameManager -> Scoreboard

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")
const TEX_LION_VEHICLE: Texture2D = preload("res://art/objects/pod_lion_vehicle.png")
const TEX_HEART_EMPTY: Texture2D = preload("res://art/objects/waves_heart_empty.png")

const PAPER_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const CARD_BG: Color = Color(0.992, 0.988, 0.976, 1.0)
const SUBCARD_BG: Color = Color(0.952, 0.942, 0.916, 1.0)
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const INK_MUTED: Color = Color(0.42, 0.43, 0.47, 1.0)
const BORDER_SUBTLE: Color = Color(0.76, 0.74, 0.70, 1.0)
const ACCENT_BLUE: Color = Color("#4d7298")
const ACCENT_GREEN: Color = Color("#4c9f50")
const ACCENT_GOLD: Color = Color("#e2b629")
const ACCENT_SILVER: Color = Color("#9aa3ad")
const ACCENT_BRONZE: Color = Color("#b87342")
const ACCENT_CORAL: Color = Color("#ca3c25")

const READY_HUD_BG: Color = Color(0.10, 0.11, 0.15, 0.88)
const READY_HUD_BORDER: Color = Color(0.42, 0.48, 0.60, 0.95)
const READY_WAIT_BG: Color = Color(0.99, 0.98, 0.95, 0.28)
const READY_WAIT_BORDER: Color = Color(0.99, 0.98, 0.95, 0.90)
const READY_DONE_BG: Color = Color(0.22, 0.82, 0.34, 0.36)
const READY_DONE_BORDER: Color = Color("#4c9f50")
const READY_ALL_DONE_HOLD_SEC: float = 0.75

enum Phase {
	TITLE,
	READY,
	COUNTDOWN,
	PLAYING,
	RESULTS,
}


class ReadyOverlayWidget extends RefCounted:
	var pid: int = -1
	var player: Player = null
	var square: Panel = null
	var style: StyleBoxFlat = null
	var top_label: Label = null
	var status_label: Label = null
	var fallback_anchor: Node2D = null
	var fallback_char: PartyCharacter = null
	var pop_tween: Tween = null
	var is_ready: bool = false
	var uses_live_anchor: bool = false

var _phase: Phase = Phase.TITLE
var _info: MinigameInfo = null
var _options: Dictionary = {}
var _is_practice: bool = false
var _active_players: Array[Player] = []
var _spectators: Array[Player] = []

var _game_host: Node = null
var _minigame: Minigame = null
var _results: MinigameResults = null

var _ui_layer: CanvasLayer = null
var _ui_root: Control = null
var _pause_menu: PauseMenu = null

## Title phase looping demo state
var _demo_char: PartyCharacter = null
var _runner_demo: RunnerDemo = null
var _logs_demo: CuttingLogsDemo = null
var _qi_demo: CultivatingQiDemo = null
var _arrows_demo: BlockingArrowsDemo = null
var _flappy_demo: FlappySwordDemo = null
var _pod_target_demo: PodTargetArenaDemo = null
var _arena_waves_demo: ArenaWavesDemo = null
var _arena_boss_demo: ArenaBossDemo = null
var _basketball_demo: BasketballDemo = null
var _demo_badge: Label = null
var _demo_timer: float = 0.0
var _demo_jumping: bool = false

## Ready check state
var _ready_pids: Dictionary = {}
var _ready_overlays: Dictionary = {}          # pid -> ReadyOverlayWidget
var _ready_overlay_layer: Control = null
var _ready_count_label: Label = null
var _ready_bot_timers: Dictionary = {}
var _ready_bot_release_timers: Dictionary = {}
var _ready_all_done_timer: float = -1.0
var _ready_rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Countdown overlay state
var _countdown_backdrop: ColorRect = null
var _countdown_label: Label = null
var _countdown_step: int = 0
var _countdown_timer: float = 0.0
var _countdown_go_fade: float = -1.0


func _ready() -> void:
	_info = GameManager.pending_minigame_info
	_options = GameManager.pending_minigame_options.duplicate(true)
	_is_practice = bool(_options.get("practice", false))
	if _is_practice:
		_options["round_seconds"] = GameManager.PRACTICE_DURATION_SEC
	if _info == null:
		var all_games: Array[MinigameInfo] = MinigameRegistry.get_all()
		if not all_games.is_empty():
			_info = all_games[0]
		else:
			GameManager.go_to_menu()
			return

	var split: Dictionary = _info.split_participants(Players.get_joined_players(), Players.get_full_pods())
	_active_players.assign(split["active"] as Array)
	_spectators.assign(split["spectators"] as Array)

	GameManager.apply_minigame_audio_settings(_info)

	_game_host = Node.new()
	_game_host.name = "MinigameHost"
	add_child(_game_host)

	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "ShellUILayer"
	_ui_layer.layer = 10
	add_child(_ui_layer)

	_ui_root = Control.new()
	_ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_layer.add_child(_ui_root)

	_pause_menu = PauseMenu.new()
	_pause_menu.name = "PauseMenu"
	add_child(_pause_menu)
	_pause_menu.restart_requested.connect(_on_pause_restart)
	_pause_menu.skip_requested.connect(_on_pause_skip)
	_pause_menu.quit_to_menu_requested.connect(_on_pause_quit)

	Players.player_pressed.connect(_on_player_pressed)
	ButtonHub.host_gamepad_disconnected.connect(_on_gamepad_disconnected)
	ButtonHub.host_gamepad_changed.connect(_on_gamepad_changed)

	_enter_title_phase()


func _exit_tree() -> void:
	Players.bot_think_callback = Callable()
	if Players != null and Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.disconnect(_on_player_pressed)
	if ButtonHub != null:
		if ButtonHub.host_gamepad_disconnected.is_connected(_on_gamepad_disconnected):
			ButtonHub.host_gamepad_disconnected.disconnect(_on_gamepad_disconnected)
		if ButtonHub.host_gamepad_changed.is_connected(_on_gamepad_changed):
			ButtonHub.host_gamepad_changed.disconnect(_on_gamepad_changed)


func _process(delta: float) -> void:
	match _phase:
		Phase.TITLE:
			_tick_title_demo(delta)
		Phase.READY:
			_tick_ready_check(delta)
		Phase.COUNTDOWN:
			_tick_countdown(delta)
		Phase.PLAYING:
			if _countdown_go_fade > 0.0:
				_countdown_go_fade -= delta
				if _countdown_go_fade <= 0.0:
					_clear_ui()


func _input(event: InputEvent) -> void:
	if _pause_menu != null and _pause_menu.is_open:
		return

	if event.is_action_pressed(&"host_back", false):
		if _phase != Phase.RESULTS:
			get_viewport().set_input_as_handled()
			_pause_menu.open()
			return
		elif _is_practice:
			get_viewport().set_input_as_handled()
			Sfx.play_degree(0, 4, 0.05)
			GameManager.complete_practice_round(_info, "menu")
			return
		elif _is_defeat_restart_required():
			get_viewport().set_input_as_handled()
			Sfx.play_degree(0, 4, 0.05)
			GameManager.quit_playlist_to_menu()
			return

	if event.is_action_pressed(&"host_practice", false):
		match _phase:
			Phase.TITLE:
				get_viewport().set_input_as_handled()
				_is_practice = true
				_options["practice"] = true
				_options["round_seconds"] = GameManager.PRACTICE_DURATION_SEC
				GameManager.pending_minigame_options = _options.duplicate(true)
				Sfx.play_degree(2, 5, 0.05)
				_enter_ready_phase()
				return
			Phase.RESULTS:
				if _is_practice:
					get_viewport().set_input_as_handled()
					Sfx.play_degree(2, 5, 0.05)
					GameManager.complete_practice_round(_info, "practice_again")
					return

	if event.is_action_pressed(&"host_confirm", false):
		match _phase:
			Phase.TITLE:
				get_viewport().set_input_as_handled()
				Sfx.play_degree(2, 5, 0.05)
				_enter_ready_phase()
			Phase.READY:
				get_viewport().set_input_as_handled()
				Sfx.play_degree(4, 5, 0.06)
				_enter_countdown_phase()
			Phase.RESULTS:
				get_viewport().set_input_as_handled()
				Sfx.play_degree(4, 5, 0.06)
				if _is_practice:
					GameManager.complete_practice_round(_info, "play_real")
				elif _is_defeat_restart_required():
					GameManager.restart_current_minigame()
				else:
					GameManager.complete_minigame_round(_info, _results)


# ---------------------------------------------------------------------------
# Phase 1: Title Card + How-to-Play + Looping Demo
# ---------------------------------------------------------------------------

func _enter_title_phase() -> void:
	_phase = Phase.TITLE
	_clear_ui()

	var bg: ColorRect = ColorRect.new()
	bg.color = PAPER_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 64)
	margin.add_theme_constant_override("margin_right", 64)
	margin.add_theme_constant_override("margin_top", 44)
	margin.add_theme_constant_override("margin_bottom", 40)
	_ui_root.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 22)
	margin.add_child(vbox)

	# Top title banner
	var top_card: PanelContainer = PanelContainer.new()
	top_card.add_theme_stylebox_override("panel", _make_box(CARD_BG, INK_DARK, 3, 18, 30, 22))
	vbox.add_child(top_card)

	var top_h: HBoxContainer = HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 20)
	top_card.add_child(top_h)

	var title_v: VBoxContainer = VBoxContainer.new()
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_v.add_theme_constant_override("separation", 6)
	top_h.add_child(title_v)

	var title_lbl: Label = Label.new()
	title_lbl.text = _info.title
	title_lbl.add_theme_font_override("font", FONT_BOLD)
	title_lbl.add_theme_font_size_override("font_size", 56)
	title_lbl.add_theme_color_override("font_color", INK_DARK)
	title_v.add_child(title_lbl)

	var tag_lbl: Label = Label.new()
	tag_lbl.text = _info.tagline
	tag_lbl.add_theme_font_size_override("font_size", 24)
	tag_lbl.add_theme_color_override("font_color", INK_MUTED)
	title_v.add_child(tag_lbl)

	var meta_v: VBoxContainer = VBoxContainer.new()
	meta_v.alignment = BoxContainer.ALIGNMENT_CENTER
	meta_v.add_theme_constant_override("separation", 8)
	top_h.add_child(meta_v)

	if _is_practice:
		meta_v.add_child(_make_pill("PRACTICE · 30s · NO POINTS", ACCENT_CORAL))
	meta_v.add_child(_make_pill(_info.layout_label(), ACCENT_BLUE))
	var mode_str: String = "PER_POD" if Sfx.note_mode == MusicScale.NoteMode.PER_POD else "PER_PLAYER"
	meta_v.add_child(_make_pill("%s · %s" % [Sfx.current_scale.display_name(), mode_str], ACCENT_GREEN))

	# Middle row: How to Play + Looping Demo
	var mid_h: HBoxContainer = HBoxContainer.new()
	mid_h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_h.add_theme_constant_override("separation", 24)
	vbox.add_child(mid_h)

	var how_card: PanelContainer = PanelContainer.new()
	how_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	how_card.size_flags_stretch_ratio = 1.35
	how_card.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 18, 28, 24))
	mid_h.add_child(how_card)

	var how_v: VBoxContainer = VBoxContainer.new()
	how_v.add_theme_constant_override("separation", 16)
	how_card.add_child(how_v)

	var how_hdr: Label = Label.new()
	how_hdr.text = "HOW TO PLAY"
	how_hdr.add_theme_font_override("font", FONT_BOLD)
	how_hdr.add_theme_font_size_override("font_size", 30)
	how_hdr.add_theme_color_override("font_color", ACCENT_BLUE)
	how_v.add_child(how_hdr)

	if _info.title_card != null:
		var tc_rect: TextureRect = TextureRect.new()
		tc_rect.texture = _info.title_card
		tc_rect.custom_minimum_size = Vector2(0, 185)
		tc_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tc_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tc_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		how_v.add_child(tc_rect)

	var how_body: Label = Label.new()
	how_body.text = _info.how_to_play if _info.how_to_play != "" else "Tap your button to play!"
	how_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	how_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	how_body.add_theme_font_size_override("font_size", 28)
	how_body.add_theme_color_override("font_color", INK_DARK)
	how_v.add_child(how_body)

	var roster_lbl: Label = Label.new()
	if _spectators.is_empty():
		roster_lbl.text = "Playing this round: %d player%s" % [_active_players.size(), "" if _active_players.size() == 1 else "s"]
	else:
		roster_lbl.text = "Playing: %d players (%d full pods)  ·  Spectators: %d (0 pts this round)" % [
			_active_players.size(),
			Players.get_full_pods().size(),
			_spectators.size(),
		]
	roster_lbl.add_theme_font_size_override("font_size", 20)
	roster_lbl.add_theme_color_override("font_color", INK_MUTED)
	how_v.add_child(roster_lbl)

	# Right: Looping bot demo box
	var demo_card: PanelContainer = PanelContainer.new()
	demo_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	demo_card.size_flags_stretch_ratio = 0.85
	demo_card.add_theme_stylebox_override("panel", _make_box(SUBCARD_BG, BORDER_SUBTLE, 2, 18, 22, 20))
	mid_h.add_child(demo_card)

	var demo_v: VBoxContainer = VBoxContainer.new()
	demo_v.alignment = BoxContainer.ALIGNMENT_CENTER
	demo_v.add_theme_constant_override("separation", 10)
	demo_card.add_child(demo_v)

	var demo_hdr: Label = Label.new()
	demo_hdr.text = "DEMO"
	demo_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	demo_hdr.add_theme_font_override("font", FONT_BOLD)
	demo_hdr.add_theme_font_size_override("font_size", 22)
	demo_hdr.add_theme_color_override("font_color", INK_MUTED)
	demo_v.add_child(demo_hdr)

	var demo_mount: Control = Control.new()
	demo_mount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	demo_mount.size_flags_vertical = Control.SIZE_EXPAND_FILL
	demo_mount.custom_minimum_size = Vector2(260, 220)
	demo_v.add_child(demo_mount)

	_demo_badge = Label.new()
	if _uses_runner_demo():
		_demo_badge.text = "Tap = Low  ·  Hold = High"
	elif _uses_cutting_logs_demo():
		_demo_badge.text = "Tap on the beat to slice logs!"
	elif _uses_cultivating_qi_demo():
		_demo_badge.text = "Breathe in... wait for the ring"
	elif _uses_blocking_arrows_demo():
		_demo_badge.text = "Wait for GO, then tap fast!"
	elif _uses_flappy_sword_demo():
		_demo_badge.text = "Hold to rise · Release to descend"
	elif _uses_pod_target_arena_demo():
		_demo_badge.text = "1:◀  2:▶  3:▲  4:⚔  Work together!"
	elif _uses_arena_waves_demo():
		_demo_badge.text = "Defend the instructor · Slay monster waves!"
	elif _uses_arena_boss_demo():
		_demo_badge.text = "Dodge 3x3 Qi waves · Shatter Qi Nodes!"
	elif _uses_basketball_demo():
		_demo_badge.text = "Pods collide — JUMP over rivals & shoot!"
	else:
		_demo_badge.text = "Wait for GO..."
	_demo_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_demo_badge.add_theme_font_override("font", FONT_BOLD)
	_demo_badge.add_theme_font_size_override("font_size", 26)
	_demo_badge.add_theme_color_override("font_color", INK_DARK)

	var sample_p: Player = _active_players[0] if not _active_players.is_empty() else null
	if _uses_runner_demo():
		_runner_demo = RunnerDemo.new()
		_runner_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_runner_demo)
		_runner_demo.setup_player(sample_p)
		_runner_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	elif _uses_cutting_logs_demo():
		_logs_demo = CuttingLogsDemo.new()
		_logs_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_logs_demo)
		_logs_demo.setup_player(sample_p)
		_logs_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	elif _uses_cultivating_qi_demo():
		_qi_demo = CultivatingQiDemo.new()
		_qi_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_qi_demo)
		_qi_demo.setup_player(sample_p)
		_qi_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	elif _uses_blocking_arrows_demo():
		_arrows_demo = BlockingArrowsDemo.new()
		_arrows_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_arrows_demo)
		_arrows_demo.setup_player(sample_p)
		_arrows_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	elif _uses_flappy_sword_demo():
		_flappy_demo = FlappySwordDemo.new()
		_flappy_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_flappy_demo)
		_flappy_demo.setup_player(sample_p)
		_flappy_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	elif _uses_pod_target_arena_demo():
		_pod_target_demo = PodTargetArenaDemo.new()
		_pod_target_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_pod_target_demo)
		_pod_target_demo.setup_player(sample_p)
		_pod_target_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	elif _uses_arena_waves_demo():
		_arena_waves_demo = ArenaWavesDemo.new()
		_arena_waves_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_arena_waves_demo)
		_arena_waves_demo.setup_player(sample_p)
		_arena_waves_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	elif _uses_arena_boss_demo():
		_arena_boss_demo = ArenaBossDemo.new()
		_arena_boss_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_arena_boss_demo)
		_arena_boss_demo.setup_player(sample_p)
		_arena_boss_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	elif _uses_basketball_demo():
		_basketball_demo = BasketballDemo.new()
		_basketball_demo.set_anchors_preset(Control.PRESET_FULL_RECT)
		demo_mount.add_child(_basketball_demo)
		_basketball_demo.setup_player(sample_p)
		_basketball_demo.prompt_changed.connect(func(txt: String, col: Color) -> void:
			if _demo_badge != null and is_instance_valid(_demo_badge):
				_demo_badge.text = txt
				_demo_badge.add_theme_color_override("font_color", col)
		)
	else:
		var anchor: Node2D = Node2D.new()
		anchor.scale = Vector2(0.85, 0.85)
		demo_mount.add_child(anchor)
		demo_mount.resized.connect(func() -> void:
			if is_instance_valid(anchor) and is_instance_valid(demo_mount):
				anchor.position = Vector2(demo_mount.size.x * 0.5, demo_mount.size.y * 0.86)
		)
		anchor.position = Vector2(180.0, 210.0)

		_demo_char = CHARACTER_SCENE.instantiate() as PartyCharacter
		if sample_p != null:
			sample_p.apply_to_character(_demo_char, Players.get_hat_texture(sample_p.hat_id))
		else:
			_demo_char.player_color = Color("#ca3c25")
			_demo_char.set_hat_by_name("party")
		_demo_char.player_number = 0
		_demo_char.play_anim(&"idle")
		anchor.add_child(_demo_char)

	demo_v.add_child(_demo_badge)

	_demo_timer = 0.0
	_demo_jumping = false

	# Footer host actions (clickable with mouse or driven by host controller)
	var foot_row: HBoxContainer = HBoxContainer.new()
	foot_row.add_theme_constant_override("separation", 14)
	vbox.add_child(foot_row)

	if _is_practice:
		var start_btn: Button = _make_action_button(
			"Start Practice Ready Check ▶  (Enter / A)",
			ACCENT_BLUE,
			Color.WHITE,
			func() -> void:
				Sfx.play_degree(2, 5, 0.05)
				_enter_ready_phase()
		)
		start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot_row.add_child(start_btn)
	else:
		var play_btn: Button = _make_action_button(
			"Play ▶  (Enter / A)",
			ACCENT_GREEN,
			Color.WHITE,
			func() -> void:
				Sfx.play_degree(2, 5, 0.05)
				_enter_ready_phase()
		)
		play_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot_row.add_child(play_btn)

		var prac_btn: Button = _make_action_button(
			"Practice · 30s, No Points  (X / P)",
			ACCENT_BLUE,
			Color.WHITE,
			func() -> void:
				_is_practice = true
				_options["practice"] = true
				_options["round_seconds"] = GameManager.PRACTICE_DURATION_SEC
				GameManager.pending_minigame_options = _options.duplicate(true)
				Sfx.play_degree(2, 5, 0.05)
				_enter_ready_phase()
		)
		prac_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot_row.add_child(prac_btn)

	var pause_btn: Button = _make_action_button(
		"Pause  (Backspace / B)",
		CARD_BG,
		INK_DARK,
		func() -> void:
			_pause_menu.open()
	)
	foot_row.add_child(pause_btn)


func _tick_title_demo(delta: float) -> void:
	if _demo_char == null or not is_instance_valid(_demo_char):
		return
	_demo_timer += delta
	var cycle: float = fmod(_demo_timer, 2.2)
	if cycle >= 1.0 and not _demo_jumping:
		_demo_jumping = true
		if _demo_badge != null:
			_demo_badge.text = "TAP!"
			_demo_badge.add_theme_color_override("font_color", ACCENT_CORAL)
		_demo_char.play_anim(&"jump")
		var tw: Tween = create_tween()
		tw.tween_property(_demo_char, "position:y", -52.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func() -> void:
			if is_instance_valid(_demo_char):
				_demo_char.play_anim(&"fall")
		)
		tw.tween_property(_demo_char, "position:y", 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func() -> void:
			if is_instance_valid(_demo_char):
				_demo_char.play_anim(&"dance")
		)
	elif cycle < 1.0 and _demo_jumping:
		_demo_jumping = false
		_demo_char.play_anim(&"idle")
		if _demo_badge != null:
			_demo_badge.text = "Wait for GO..."
			_demo_badge.add_theme_color_override("font_color", INK_DARK)


# ---------------------------------------------------------------------------
# Phase 2: Ready Check (Overlaid Live Over the Mounted Game Screen)
# ---------------------------------------------------------------------------

## Pure geometry helper: computes the rounded-square overlay Rect2 for a player's
## starting anchor `{ "center": Vector2, "size": float, "bounds": Rect2 }` inside
## `viewport_size`. Always returns a square clamped cleanly inside its bounds.
static func compute_ready_square_rect(anchor: Dictionary, viewport_size: Vector2) -> Rect2:
	var vp_rect: Rect2 = Rect2(Vector2.ZERO, Vector2(maxf(64.0, viewport_size.x), maxf(64.0, viewport_size.y)))
	var bounds_var: Variant = anchor.get("bounds", vp_rect)
	var bounds: Rect2 = bounds_var as Rect2 if bounds_var is Rect2 else vp_rect
	if bounds.size.x <= 1.0 or bounds.size.y <= 1.0:
		bounds = vp_rect
	var margin: float = clampf(minf(bounds.size.x, bounds.size.y) * 0.04, 4.0, 14.0)
	var inner: Rect2 = Rect2(
		bounds.position + Vector2(margin, margin),
		Vector2(maxf(32.0, bounds.size.x - margin * 2.0), maxf(32.0, bounds.size.y - margin * 2.0)),
	)
	var max_side: float = minf(inner.size.x, inner.size.y)
	var desired: float = float(anchor.get("size", max_side * 0.65))
	var min_side: float = minf(84.0, max_side)
	var side: float = clampf(desired, min_side, max_side)
	var center_var: Variant = anchor.get("center", inner.get_center())
	var center: Vector2 = center_var as Vector2 if center_var is Vector2 else inner.get_center()
	var pos: Vector2 = center - Vector2(side * 0.5, side * 0.5)
	pos.x = clampf(pos.x, inner.position.x, inner.end.x - side)
	pos.y = clampf(pos.y, inner.position.y, inner.end.y - side)
	return Rect2(pos, Vector2(side, side))


func _enter_ready_phase() -> void:
	_phase = Phase.READY
	_ready_pids.clear()
	_ready_overlays.clear()
	_ready_bot_timers.clear()
	_ready_bot_release_timers.clear()
	_ready_all_done_timer = -1.0
	_ready_rng.randomize()
	_clear_ui()

	# Mount the actual mini-game now so players see their real starting spot on screen
	# and can practice their real in-game action (starting in idle pose) during Ready Check.
	_mount_minigame()
	if _minigame == null:
		return
	_minigame.enter_ready_mode()

	for p: Player in _active_players:
		if Players.is_bot(p.pid):
			_ready_bot_timers[p.pid] = _ready_rng.randf_range(0.45, 1.35)

	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Full-rect transparent layer holding each player's translucent rounded-corner square.
	_ready_overlay_layer = Control.new()
	_ready_overlay_layer.name = "ReadySquareOverlayLayer"
	_ready_overlay_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ready_overlay_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.add_child(_ready_overlay_layer)

	for p: Player in _active_players:
		var widget: ReadyOverlayWidget = _build_ready_square(p)
		_ready_overlays[p.pid] = widget
		_ready_overlay_layer.add_child(widget.square)

	# Compact floating header bar at top-center (doesn't obscure player rows underneath).
	var top_margin: MarginContainer = MarginContainer.new()
	top_margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_theme_constant_override("margin_top", 8)
	top_margin.add_theme_constant_override("margin_left", 24)
	top_margin.add_theme_constant_override("margin_right", 24)
	_ui_root.add_child(top_margin)

	var top_center: CenterContainer = CenterContainer.new()
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_center)

	var hdr_card: PanelContainer = PanelContainer.new()
	hdr_card.add_theme_stylebox_override("panel", _make_box(READY_HUD_BG, READY_HUD_BORDER, 2, 14, 20, 8))
	top_center.add_child(hdr_card)

	var hdr_h: HBoxContainer = HBoxContainer.new()
	hdr_h.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr_h.add_theme_constant_override("separation", 18)
	hdr_card.add_child(hdr_h)

	var hdr_lbl: Label = Label.new()
	hdr_lbl.text = "PRACTICE READY CHECK — TAP YOUR BUTTON!" if _is_practice else "TAP YOUR BUTTON TO READY UP!"
	hdr_lbl.add_theme_font_override("font", FONT_BOLD)
	hdr_lbl.add_theme_font_size_override("font_size", 22)
	hdr_lbl.add_theme_color_override("font_color", Color.WHITE)
	hdr_h.add_child(hdr_lbl)

	_ready_count_label = Label.new()
	_ready_count_label.text = "0 / %d Ready" % _active_players.size()
	_ready_count_label.add_theme_font_override("font", FONT_BOLD)
	_ready_count_label.add_theme_font_size_override("font_size", 22)
	_ready_count_label.add_theme_color_override("font_color", ACCENT_GOLD)
	hdr_h.add_child(_ready_count_label)

	var start_now_btn: Button = _make_action_button(
		"Start Now ▶  (Enter / A)",
		ACCENT_GREEN,
		Color.WHITE,
		func() -> void:
			if _phase == Phase.READY:
				Sfx.play_degree(4, 5, 0.06)
				_enter_countdown_phase()
	)
	start_now_btn.add_theme_font_size_override("font_size", 17)
	start_now_btn.add_theme_stylebox_override("normal", _make_box(ACCENT_GREEN, INK_DARK, 2, 10, 14, 5))
	start_now_btn.add_theme_stylebox_override("hover", _make_box(ACCENT_GREEN.lightened(0.08), INK_DARK, 2, 10, 14, 5))
	start_now_btn.add_theme_stylebox_override("pressed", _make_box(ACCENT_GREEN.darkened(0.08), INK_DARK, 2, 10, 14, 5))
	hdr_h.add_child(start_now_btn)

	if not _spectators.is_empty():
		var bot_margin: MarginContainer = MarginContainer.new()
		bot_margin.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		bot_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bot_margin.add_theme_constant_override("margin_bottom", 8)
		_ui_root.add_child(bot_margin)

		var bot_center: CenterContainer = CenterContainer.new()
		bot_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bot_margin.add_child(bot_center)

		var spec_pill: PanelContainer = PanelContainer.new()
		spec_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spec_pill.add_theme_stylebox_override("panel", _make_box(READY_HUD_BG, READY_HUD_BORDER, 2, 12, 16, 6))
		bot_center.add_child(spec_pill)

		var spec_lbl: Label = Label.new()
		var names: PackedStringArray = PackedStringArray()
		for sp: Player in _spectators:
			names.append("#%d" % sp.number)
		spec_lbl.text = "Spectators sitting out: " + ", ".join(names)
		spec_lbl.add_theme_font_size_override("font_size", 16)
		spec_lbl.add_theme_color_override("font_color", Color(0.90, 0.92, 0.96, 0.95))
		spec_pill.add_child(spec_lbl)

	_sync_ready_overlays()
	_sync_ready_overlays.call_deferred()


func _build_ready_square(p: Player) -> ReadyOverlayWidget:
	var w: ReadyOverlayWidget = ReadyOverlayWidget.new()
	w.pid = p.pid
	w.player = p

	w.style = StyleBoxFlat.new()
	w.style.bg_color = READY_WAIT_BG
	w.style.border_color = READY_WAIT_BORDER
	w.style.set_border_width_all(3)
	w.style.set_corner_radius_all(18)
	w.style.shadow_color = Color(0.06, 0.08, 0.12, 0.32)
	w.style.shadow_size = 6
	w.style.shadow_offset = Vector2(0, 2)

	w.square = Panel.new()
	w.square.name = "ReadySquare_P%d" % p.number
	w.square.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.square.add_theme_stylebox_override("panel", w.style)

	# Top edge label: player number + key hint (keeps center open over live character).
	w.top_label = Label.new()
	w.top_label.text = "#%d [%s]" % [p.number, ButtonHub.get_key_label(p.slot)]
	w.top_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.top_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	w.top_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	w.top_label.offset_top = 4.0
	w.top_label.add_theme_font_override("font", FONT_BOLD)
	w.top_label.add_theme_font_size_override("font_size", 16)
	w.top_label.add_theme_color_override("font_color", Color.WHITE)
	w.top_label.add_theme_color_override("font_outline_color", INK_DARK)
	w.top_label.add_theme_constant_override("outline_size", 4)
	w.square.add_child(w.top_label)

	# Bottom edge label: TAP! -> READY (keeps center open over live character).
	w.status_label = Label.new()
	w.status_label.text = "TAP!"
	w.status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	w.status_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	w.status_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	w.status_label.offset_top = -28.0
	w.status_label.offset_bottom = -4.0
	w.status_label.add_theme_font_override("font", FONT_BOLD)
	w.status_label.add_theme_font_size_override("font_size", 16)
	w.status_label.add_theme_color_override("font_color", Color("#ffe169"))
	w.status_label.add_theme_color_override("font_outline_color", INK_DARK)
	w.status_label.add_theme_constant_override("outline_size", 4)
	w.square.add_child(w.status_label)

	return w


func _sync_ready_overlays() -> void:
	if _phase != Phase.READY or _ready_overlays.is_empty():
		return
	var vp_size: Vector2 = get_viewport_rect().size
	if vp_size.x < 64.0 or vp_size.y < 64.0:
		vp_size = Vector2(1920.0, 1080.0)

	var count: int = maxi(1, _active_players.size())
	var fb_cols: int = 4 if count <= 8 else (6 if count <= 18 else 8)
	var fb_rows: int = maxi(1, ceili(float(count) / float(fb_cols)))
	var fb_area: Rect2 = Rect2(Vector2(48.0, 74.0), Vector2(vp_size.x - 96.0, vp_size.y - 120.0))
	var fb_cell_w: float = fb_area.size.x / float(fb_cols)
	var fb_cell_h: float = fb_area.size.y / float(fb_rows)

	for i: int in range(_active_players.size()):
		var p: Player = _active_players[i]
		var w: ReadyOverlayWidget = _ready_overlays.get(p.pid, null) as ReadyOverlayWidget
		if w == null or w.square == null or not is_instance_valid(w.square):
			continue

		var anchor: Dictionary = _minigame.get_player_ready_anchor(p.pid) if _minigame != null else {}
		var has_live: bool = not anchor.is_empty()
		w.uses_live_anchor = has_live

		var target_rect: Rect2
		if has_live:
			target_rect = compute_ready_square_rect(anchor, vp_size)
			if w.fallback_anchor != null:
				w.fallback_anchor.visible = false
		else:
			@warning_ignore("integer_division")
			var r_idx: int = i / fb_cols
			var c_idx: int = i % fb_cols
			var cell_rect: Rect2 = Rect2(
				fb_area.position + Vector2(float(c_idx) * fb_cell_w, float(r_idx) * fb_cell_h),
				Vector2(fb_cell_w, fb_cell_h),
			)
			target_rect = compute_ready_square_rect({
				"center": cell_rect.get_center(),
				"size": minf(fb_cell_w, fb_cell_h) * 0.78,
				"bounds": cell_rect,
			}, vp_size)
			_ensure_fallback_ready_character(w, target_rect.size.x)

		if not w.square.position.is_equal_approx(target_rect.position):
			w.square.position = target_rect.position
		if not w.square.size.is_equal_approx(target_rect.size):
			w.square.size = target_rect.size
			w.square.pivot_offset = target_rect.size * 0.5
			_apply_ready_square_metrics(w, target_rect.size.x)


func _ensure_fallback_ready_character(w: ReadyOverlayWidget, side: float) -> void:
	if w.fallback_anchor == null:
		w.fallback_anchor = Node2D.new()
		w.square.add_child(w.fallback_anchor)
		w.fallback_char = CHARACTER_SCENE.instantiate() as PartyCharacter
		if w.player != null:
			w.player.apply_to_character(w.fallback_char, Players.get_hat_texture(w.player.hat_id))
		w.fallback_char.player_number = 0
		w.fallback_char.play_anim(&"idle")
		w.fallback_anchor.add_child(w.fallback_char)
	w.fallback_anchor.visible = true
	var sc: float = clampf(side / 260.0, 0.22, 0.58)
	w.fallback_anchor.scale = Vector2(sc, sc)
	w.fallback_anchor.position = Vector2(side * 0.5, side * 0.78)


func _apply_ready_square_metrics(w: ReadyOverlayWidget, side: float) -> void:
	var radius: int = clampi(roundi(side * 0.22), 12, 28)
	w.style.set_corner_radius_all(radius)

	var compact: bool = side < 105.0
	var font_sz: int = clampi(roundi(side * 0.145), 12, 22)
	if w.top_label != null and w.player != null:
		w.top_label.text = "#%d" % w.player.number if compact else "#%d [%s]" % [w.player.number, ButtonHub.get_key_label(w.player.slot)]
		w.top_label.add_theme_font_size_override("font_size", font_sz)
		w.top_label.offset_top = 2.0 if compact else 5.0
	if w.status_label != null:
		w.status_label.add_theme_font_size_override("font_size", font_sz)
		w.status_label.offset_top = -(float(font_sz) + 10.0)
		w.status_label.offset_bottom = -2.0 if compact else -5.0
	if w.fallback_anchor != null and w.fallback_anchor.visible:
		var sc: float = clampf(side / 260.0, 0.22, 0.58)
		w.fallback_anchor.scale = Vector2(sc, sc)
		w.fallback_anchor.position = Vector2(side * 0.5, side * 0.78)


func _tick_ready_check(delta: float) -> void:
	_sync_ready_overlays()

	# Release any bot ready-tap inputs after their brief hold duration.
	var rel_keys: Array = _ready_bot_release_timers.keys()
	for pid_var: Variant in rel_keys:
		var pid: int = int(pid_var)
		var rem: float = float(_ready_bot_release_timers[pid]) - delta
		if rem <= 0.0:
			_ready_bot_release_timers.erase(pid)
			Players.set_bot_input(pid, false)
		else:
			_ready_bot_release_timers[pid] = rem

	if _ready_all_done_timer >= 0.0:
		_ready_all_done_timer -= delta
		if _ready_all_done_timer <= 0.0:
			_enter_countdown_phase()
		return

	var bot_keys: Array = _ready_bot_timers.keys()
	for pid_var: Variant in bot_keys:
		var pid: int = int(pid_var)
		if _ready_pids.has(pid):
			continue
		var t: float = float(_ready_bot_timers[pid]) - delta
		_ready_bot_timers[pid] = t
		if t <= 0.0:
			# Trigger a real bot button press so the bot performs the actual game action
			# (e.g., jumping in RunnerRows) while turning its translucent square green.
			if Players.is_held(pid):
				_mark_player_ready(pid)
			else:
				Players.set_bot_input(pid, true)
				_ready_bot_release_timers[pid] = _ready_rng.randf_range(0.06, 0.26)
				if not _ready_pids.has(pid):
					_mark_player_ready(pid)


func _on_player_pressed(pid: int) -> void:
	if _phase != Phase.READY:
		return
	if not _ready_overlays.has(pid):
		return
	_mark_player_ready(pid)


func _mark_player_ready(pid: int) -> void:
	var w: ReadyOverlayWidget = _ready_overlays.get(pid, null) as ReadyOverlayWidget
	if w == null:
		return

	if _minigame == null or not _minigame.handles_ready_audio():
		Sfx.play_note(pid)

	# If using a fallback character (minigame didn't supply a live anchor), hop it here.
	if not w.uses_live_anchor and w.fallback_char != null and is_instance_valid(w.fallback_char):
		w.fallback_char.play_anim(&"jump")
		var ch_ref: PartyCharacter = w.fallback_char
		var tw_c: Tween = create_tween()
		tw_c.tween_property(ch_ref, "position:y", -32.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw_c.tween_property(ch_ref, "position:y", 0.0, 0.16).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw_c.tween_callback(func() -> void:
			if is_instance_valid(ch_ref):
				ch_ref.play_anim(&"idle")
		)

	var first_tap: bool = not _ready_pids.has(pid)
	if first_tap:
		_ready_pids[pid] = true
		w.is_ready = true
		w.style.bg_color = READY_DONE_BG
		w.style.border_color = READY_DONE_BORDER
		w.style.set_border_width_all(4)
		w.style.shadow_color = Color(0.16, 0.65, 0.26, 0.42)
		if w.status_label != null:
			w.status_label.text = "✓ READY"
			w.status_label.add_theme_color_override("font_color", Color("#d9ffdf"))

		if _ready_count_label != null:
			_ready_count_label.text = "%d / %d Ready" % [_ready_pids.size(), _active_players.size()]
			if _ready_pids.size() >= _active_players.size():
				_ready_count_label.add_theme_color_override("font_color", Color("#7bf287"))
		if _active_players.size() > 0 and _ready_pids.size() >= _active_players.size() and _ready_all_done_timer < 0.0:
			_ready_all_done_timer = READY_ALL_DONE_HOLD_SEC

	# Pop the translucent rounded square on first ready tap (and gently pulse on repeat actions).
	if w.square != null and is_instance_valid(w.square):
		if w.pop_tween != null and w.pop_tween.is_valid():
			w.pop_tween.kill()
		w.square.pivot_offset = w.square.size * 0.5
		var peak_sc: float = 1.14 if first_tap else 1.06
		w.square.scale = Vector2(peak_sc, peak_sc)
		w.pop_tween = create_tween()
		w.pop_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		w.pop_tween.tween_property(w.square, "scale", Vector2.ONE, 0.22 if first_tap else 0.14)


func _idle_bot_think(pid: int, _delta: float) -> void:
	Players.set_bot_input(pid, false)


# ---------------------------------------------------------------------------
# Phase 3 & 4: Countdown (3 - 2 - 1 - GO) -> Playing
# ---------------------------------------------------------------------------

func _enter_countdown_phase() -> void:
	_phase = Phase.COUNTDOWN
	# Release any bot inputs triggered during Ready Check and keep bots calm during 3-2-1.
	for pid_var: Variant in _ready_bot_release_timers.keys():
		Players.set_bot_input(int(pid_var), false)
	_ready_bot_release_timers.clear()
	_ready_bot_timers.clear()
	_ready_overlays.clear()
	_ready_overlay_layer = null
	_ready_count_label = null
	Players.bot_think_callback = Callable(self, &"_idle_bot_think")

	_clear_ui()
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _minigame == null:
		_mount_minigame()
	elif _minigame.is_in_ready_mode:
		_minigame.exit_ready_mode()

	_countdown_backdrop = ColorRect.new()
	_countdown_backdrop.color = Color(0.10, 0.11, 0.15, 0.42)
	_countdown_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(_countdown_backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(center)

	_countdown_label = Label.new()
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.add_theme_font_override("font", FONT_BOLD)
	_countdown_label.add_theme_font_size_override("font_size", 180)
	_countdown_label.add_theme_color_override("font_color", Color.WHITE)
	_countdown_label.add_theme_color_override("font_outline_color", INK_DARK)
	_countdown_label.add_theme_constant_override("outline_size", 16)
	center.add_child(_countdown_label)

	_countdown_step = 3
	_countdown_timer = 0.80
	_show_countdown_text("3", ACCENT_GOLD)
	Sfx.play_countdown_tick(false)


func _mount_minigame() -> void:
	for child: Node in _game_host.get_children():
		child.queue_free()
	_minigame = null

	if _info == null or _info.scene == null:
		push_error("MinigameShell: Missing PackedScene on MinigameInfo '%s'" % (_info.id if _info != null else ""))
		GameManager.go_to_menu()
		return

	var inst: Node = _info.scene.instantiate()
	if not (inst is Minigame):
		push_error("MinigameShell: Scene root for '%s' does not extend Minigame" % _info.id)
		inst.queue_free()
		GameManager.go_to_menu()
		return

	_minigame = inst as Minigame
	_minigame.minigame_info = _info
	_minigame.spectator_players = _spectators.duplicate()
	_minigame.finished.connect(_on_minigame_finished)
	_game_host.add_child(_minigame)
	_minigame.setup(_active_players, _options)


func _tick_countdown(delta: float) -> void:
	_countdown_timer -= delta
	if _countdown_timer > 0.0:
		return

	_countdown_step -= 1
	if _countdown_step >= 1:
		_countdown_timer = 0.80
		_show_countdown_text(str(_countdown_step), ACCENT_GOLD)
		Sfx.play_countdown_tick(false)
	else:
		_show_countdown_text("GO!", ACCENT_GREEN)
		Sfx.play_countdown_tick(true)
		_enter_playing_phase()


func _show_countdown_text(txt: String, col: Color) -> void:
	if _countdown_label == null:
		return
	_countdown_label.text = txt
	_countdown_label.add_theme_color_override("font_color", col)
	_countdown_label.pivot_offset = _countdown_label.size * 0.5
	_countdown_label.scale = Vector2(1.45, 1.45)
	var tw: Tween = create_tween()
	tw.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_countdown_label, "scale", Vector2.ONE, 0.28)


func _enter_playing_phase() -> void:
	_phase = Phase.PLAYING
	_countdown_go_fade = 0.55
	if _countdown_backdrop != null:
		var tw: Tween = create_tween()
		tw.tween_property(_countdown_backdrop, "color:a", 0.0, 0.45)
	if _countdown_label != null:
		var tw2: Tween = create_tween()
		tw2.tween_property(_countdown_label, "modulate:a", 0.0, 0.50)

	if _minigame != null:
		Players.bot_think_callback = Callable(_minigame, &"bot_think")
		_minigame.start()


func _on_minigame_finished(results: MinigameResults) -> void:
	if _phase == Phase.RESULTS:
		return
	Players.bot_think_callback = Callable()
	_results = results if results != null else MinigameResults.new()
	_enter_results_phase()


# ---------------------------------------------------------------------------
# Phase 5: Results (Top-3 Podium + Full Placements + Round Points)
# ---------------------------------------------------------------------------

func _enter_results_phase() -> void:
	_phase = Phase.RESULTS
	_clear_ui()
	var is_defeat: bool = _is_defeat_restart_required()
	if is_defeat:
		Sfx.play_hit()
	else:
		Sfx.play_winner_jingle()

	var norm_places: Dictionary = _results.get_normalized_placements()
	var round_points: Dictionary = _results.compute_points()

	var ordered_pids: Array[int] = []
	for pid_var: Variant in norm_places.keys():
		ordered_pids.append(int(pid_var))
	ordered_pids.sort_custom(func(a: int, b: int) -> bool:
		var ra: int = int(norm_places[a])
		var rb: int = int(norm_places[b])
		if ra != rb:
			return ra < rb
		return a < b
	)

	var bg: ColorRect = ColorRect.new()
	bg.color = PAPER_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 24)
	_ui_root.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	margin.add_child(vbox)

	# Header
	var title_lbl: Label = Label.new()
	if is_defeat:
		title_lbl.text = "%s — DEFEAT!" % _info.title.to_upper()
	elif _is_practice:
		title_lbl.text = "%s — PRACTICE COMPLETE!" % _info.title.to_upper()
	else:
		title_lbl.text = "%s — RESULTS!" % _info.title.to_upper()
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_override("font", FONT_BOLD)
	title_lbl.add_theme_font_size_override("font_size", 46)
	title_lbl.add_theme_color_override("font_color", ACCENT_CORAL if is_defeat else INK_DARK)
	vbox.add_child(title_lbl)

	if _is_practice:
		var prac_lbl: Label = Label.new()
		prac_lbl.text = "PRACTICE ROUND — No points were added to the Scoreboard"
		prac_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prac_lbl.add_theme_font_override("font", FONT_BOLD)
		prac_lbl.add_theme_font_size_override("font_size", 22)
		prac_lbl.add_theme_color_override("font_color", ACCENT_BLUE)
		vbox.add_child(prac_lbl)
	elif _results.summary != "":
		var sum_lbl: Label = Label.new()
		sum_lbl.text = _results.summary
		sum_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sum_lbl.add_theme_font_override("font", FONT_BOLD)
		sum_lbl.add_theme_font_size_override("font_size", 22)
		sum_lbl.add_theme_color_override("font_color", ACCENT_BLUE if _results.stage_cleared else ACCENT_CORAL)
		vbox.add_child(sum_lbl)

	# Top-3 Podium (or Defeat Banner when everyone loses)
	if is_defeat:
		vbox.add_child(_build_defeat_banner())
	else:
		vbox.add_child(_build_podium(ordered_pids, norm_places, round_points))

	# Full placement list card
	var list_card: PanelContainer = PanelContainer.new()
	list_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_card.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 16, 20, 14))
	vbox.add_child(list_card)

	var cols: int = 2 if (ordered_pids.size() + _results.spectator_pids.size()) > 6 else 1
	var grid: GridContainer = GridContainer.new()
	grid.columns = cols
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	list_card.add_child(grid)

	for pid: int in ordered_pids:
		var place: int = int(norm_places[pid])
		var pts: int = int(round_points.get(pid, 0))
		var detail: String = String(_results.detail_text.get(pid, ""))
		var place_lbl: String = "LOSS" if is_defeat else _ordinal(place)
		grid.add_child(_build_result_row(pid, place_lbl, pts, detail, is_defeat))

	for sp_pid: int in _results.spectator_pids:
		if not norm_places.has(sp_pid):
			grid.add_child(_build_result_row(sp_pid, "SPEC", 0, "Sat out", true))

	# Host actions (clickable with mouse or driven by host controller)
	var foot_row: HBoxContainer = HBoxContainer.new()
	foot_row.add_theme_constant_override("separation", 14)
	vbox.add_child(foot_row)

	if _is_practice:
		var real_btn: Button = _make_action_button(
			"Play for Real ▶  (Enter / A)",
			ACCENT_GREEN,
			Color.WHITE,
			func() -> void:
				Sfx.play_degree(4, 5, 0.06)
				GameManager.complete_practice_round(_info, "play_real")
		)
		real_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot_row.add_child(real_btn)

		var again_btn: Button = _make_action_button(
			"Practice Again  (X / P)",
			ACCENT_BLUE,
			Color.WHITE,
			func() -> void:
				Sfx.play_degree(2, 5, 0.05)
				GameManager.complete_practice_round(_info, "practice_again")
		)
		again_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot_row.add_child(again_btn)

		var menu_btn: Button = _make_action_button(
			"Menu  (Backspace / B)",
			CARD_BG,
			INK_DARK,
			func() -> void:
				Sfx.play_degree(0, 4, 0.05)
				GameManager.complete_practice_round(_info, "menu")
		)
		foot_row.add_child(menu_btn)
	elif is_defeat:
		var retry_btn: Button = _make_action_button(
			"Restart Round ↻  (Click / Enter / A)",
			ACCENT_CORAL,
			Color.WHITE,
			func() -> void:
				Sfx.play_degree(2, 5, 0.06)
				GameManager.restart_current_minigame()
		)
		retry_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot_row.add_child(retry_btn)

		var menu_btn_d: Button = _make_action_button(
			"Back to Menu  (Backspace / B)",
			CARD_BG,
			INK_DARK,
			func() -> void:
				Sfx.play_degree(0, 4, 0.05)
				GameManager.quit_playlist_to_menu()
		)
		foot_row.add_child(menu_btn_d)
	else:
		var cont_btn: Button = _make_action_button(
			"Continue to Running Scoreboard ▶  (Click / Enter / A)",
			ACCENT_GREEN,
			Color.WHITE,
			func() -> void:
				Sfx.play_degree(4, 5, 0.06)
				GameManager.complete_minigame_round(_info, _results)
		)
		cont_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		foot_row.add_child(cont_btn)


func _is_defeat_restart_required() -> bool:
	return _results != null and _results.require_restart and not _is_practice


func _build_defeat_banner() -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 180)
	card.add_theme_stylebox_override("panel", _make_box(Color(0.99, 0.92, 0.91, 1.0), ACCENT_CORAL, 3, 18, 28, 20))

	var v: VBoxContainer = VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)

	var hearts_row: HBoxContainer = HBoxContainer.new()
	hearts_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hearts_row.add_theme_constant_override("separation", 18)
	v.add_child(hearts_row)
	for _i: int in range(3):
		var hr: TextureRect = TextureRect.new()
		hr.texture = TEX_HEART_EMPTY
		hr.custom_minimum_size = Vector2(64, 64)
		hr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		hr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hearts_row.add_child(hr)

	var msg: Label = Label.new()
	msg.text = "EVERYONE LOSES — 0 POINTS AWARDED · RESTART TO TRY AGAIN!"
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.add_theme_font_override("font", FONT_BOLD)
	msg.add_theme_font_size_override("font_size", 28)
	msg.add_theme_color_override("font_color", ACCENT_CORAL)
	v.add_child(msg)

	return card


func _build_podium(ordered_pids: Array[int], norm_places: Dictionary, round_points: Dictionary) -> Control:
	if _uses_pod_podium():
		return _build_pod_podium(ordered_pids, norm_places, round_points)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 24)
	hbox.custom_minimum_size = Vector2(0, 290)

	# Visual podium order: 2nd (left), 1st (center tall), 3rd (right)
	var slots_spec: Array[Dictionary] = [
		{"idx": 1, "height": 110, "color": ACCENT_SILVER, "scale": 0.62},
		{"idx": 0, "height": 150, "color": ACCENT_GOLD, "scale": 0.74},
		{"idx": 2, "height": 84, "color": ACCENT_BRONZE, "scale": 0.56},
	]

	for spec: Dictionary in slots_spec:
		var idx: int = int(spec["idx"])
		if idx >= ordered_pids.size():
			continue
		var pid: int = ordered_pids[idx]
		var p: Player = Players.get_player(pid)
		var place: int = int(norm_places[pid])
		var pts: int = int(round_points.get(pid, 0))

		var col_v: VBoxContainer = VBoxContainer.new()
		col_v.alignment = BoxContainer.ALIGNMENT_END
		col_v.custom_minimum_size = Vector2(230, 280)
		col_v.add_theme_constant_override("separation", 6)
		hbox.add_child(col_v)

		var char_mount: Control = Control.new()
		char_mount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		char_mount.custom_minimum_size = Vector2(200, 125)
		col_v.add_child(char_mount)

		var anchor: Node2D = Node2D.new()
		var sc: float = float(spec["scale"])
		anchor.scale = Vector2(sc, sc)
		anchor.position = Vector2(115.0, 120.0)
		char_mount.add_child(anchor)

		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		if p != null:
			p.apply_to_character(ch, Players.get_hat_texture(p.hat_id))
		ch.player_number = 0
		ch.play_anim(&"dance" if place == 1 else &"idle")
		anchor.add_child(ch)

		var step_panel: PanelContainer = PanelContainer.new()
		step_panel.custom_minimum_size = Vector2(220, int(spec["height"]))
		step_panel.add_theme_stylebox_override("panel", _make_box(spec["color"] as Color, INK_DARK, 3, 14, 14, 10))
		col_v.add_child(step_panel)

		var sv: VBoxContainer = VBoxContainer.new()
		sv.alignment = BoxContainer.ALIGNMENT_CENTER
		sv.add_theme_constant_override("separation", 2)
		step_panel.add_child(sv)

		var pl_lbl: Label = Label.new()
		pl_lbl.text = "%s  ·  #%d" % [_ordinal(place), p.number if p != null else (pid + 1)]
		pl_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pl_lbl.add_theme_font_override("font", FONT_BOLD)
		pl_lbl.add_theme_font_size_override("font_size", 26)
		pl_lbl.add_theme_color_override("font_color", INK_DARK)
		sv.add_child(pl_lbl)

		var pts_lbl: Label = Label.new()
		pts_lbl.text = "PRACTICE" if _is_practice else "+%d pts" % pts
		pts_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pts_lbl.add_theme_font_override("font", FONT_BOLD)
		pts_lbl.add_theme_font_size_override("font_size", 22)
		pts_lbl.add_theme_color_override("font_color", Color.WHITE)
		pts_lbl.add_theme_color_override("font_outline_color", INK_DARK)
		pts_lbl.add_theme_constant_override("outline_size", 4)
		sv.add_child(pts_lbl)

	return hbox


func _build_pod_podium(ordered_pids: Array[int], norm_places: Dictionary, round_points: Dictionary) -> Control:
	# Group ordered active players by pod, preserving team placement order.
	var pod_entries: Array[Dictionary] = []
	var by_pod: Dictionary = {}
	for pid: int in ordered_pids:
		var p: Player = Players.get_player(pid)
		if p == null or p.pod_id < 1:
			continue
		if not by_pod.has(p.pod_id):
			var entry: Dictionary = {
				"pod_id": p.pod_id,
				"raw_place": int(norm_places.get(pid, 1)),
				"pts": int(round_points.get(pid, 0)),
				"hat_id": p.hat_id,
				"players": [],
			}
			by_pod[p.pod_id] = entry
			pod_entries.append(entry)
		(by_pod[p.pod_id]["players"] as Array).append(p)

	# Assign clean pod-level competition ranks (1st, 2nd, 3rd; ties share rank).
	var prev_raw: int = -1
	var pod_rank: int = 1
	for i: int in range(pod_entries.size()):
		var raw_p: int = int(pod_entries[i]["raw_place"])
		if i == 0:
			pod_rank = 1
			prev_raw = raw_p
		elif raw_p != prev_raw:
			pod_rank = i + 1
			prev_raw = raw_p
		pod_entries[i]["pod_place"] = pod_rank

		var members: Array = pod_entries[i]["players"] as Array
		members.sort_custom(func(a: Variant, b: Variant) -> bool:
			return (a as Player).button_index < (b as Player).button_index
		)

	var show_lion: bool = _uses_lion_podium()

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 26)
	hbox.custom_minimum_size = Vector2(0, 300)

	# Visual podium order: 2nd (left), 1st (center tall), 3rd (right)
	var slots_spec: Array[Dictionary] = [
		{"idx": 1, "height": 106, "color": ACCENT_SILVER, "scale": 0.92},
		{"idx": 0, "height": 146, "color": ACCENT_GOLD, "scale": 1.06},
		{"idx": 2, "height": 82, "color": ACCENT_BRONZE, "scale": 0.84},
	]

	for spec: Dictionary in slots_spec:
		var idx: int = int(spec["idx"])
		if idx >= pod_entries.size():
			continue
		var entry: Dictionary = pod_entries[idx]
		var pod_id: int = int(entry["pod_id"])
		var place: int = int(entry["pod_place"])
		var pts: int = int(entry["pts"])
		var hat_id: String = String(entry["hat_id"])
		var members: Array = entry["players"] as Array

		var col_w: float = 330.0 if idx == 0 else 290.0
		var col_v: VBoxContainer = VBoxContainer.new()
		col_v.alignment = BoxContainer.ALIGNMENT_END
		col_v.custom_minimum_size = Vector2(col_w, 290)
		col_v.add_theme_constant_override("separation", 6)
		hbox.add_child(col_v)

		var char_mount: Control = Control.new()
		char_mount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		char_mount.custom_minimum_size = Vector2(col_w, 136)
		col_v.add_child(char_mount)

		var anchor: Node2D = Node2D.new()
		var sc: float = float(spec["scale"])
		anchor.scale = Vector2(sc, sc)
		anchor.position = Vector2(col_w * 0.5, 132.0)
		char_mount.add_child(anchor)

		var seat_offsets: Array[float] = [-69.0, -23.0, 23.0, 69.0]
		var hat_tex: Texture2D = Players.get_hat_texture(hat_id) if hat_id != "" else null
		for m_idx: int in range(members.size()):
			var mp: Player = members[m_idx] as Player
			var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
			mp.apply_to_character(ch, hat_tex)
			ch.player_number = 0
			ch.scale = Vector2(0.40, 0.40)
			var ox: float = seat_offsets[m_idx] if m_idx < seat_offsets.size() else (float(m_idx) - 1.5) * 46.0
			ch.position = Vector2(ox, 0.0)
			ch.play_anim(&"dance" if place == 1 else &"idle")
			anchor.add_child(ch)

		if show_lion and TEX_LION_VEHICLE != null:
			var lion_sp: Sprite2D = Sprite2D.new()
			lion_sp.texture = TEX_LION_VEHICLE
			var target_w: float = 256.0
			var tex_sz: Vector2 = TEX_LION_VEHICLE.get_size()
			var l_sc: float = target_w / maxf(1.0, tex_sz.x)
			var lion_h: float = tex_sz.y * l_sc
			lion_sp.scale = Vector2(l_sc, l_sc)
			lion_sp.position = Vector2(0.0, -lion_h * 0.5 + 6.0)
			anchor.add_child(lion_sp)

			if hat_tex != null:
				var lion_hat: Sprite2D = Sprite2D.new()
				lion_hat.texture = hat_tex
				var h_sc: float = 96.0 / 256.0
				lion_hat.scale = Vector2(h_sc, h_sc)
				lion_hat.offset = PartyCharacter.hat_offset_for_texture(hat_tex)
				lion_hat.position = Vector2(target_w * 0.316, -lion_h * 0.86)
				anchor.add_child(lion_hat)

		var step_panel: PanelContainer = PanelContainer.new()
		step_panel.custom_minimum_size = Vector2(col_w - 10.0, int(spec["height"]))
		step_panel.add_theme_stylebox_override("panel", _make_box(spec["color"] as Color, INK_DARK, 3, 14, 14, 10))
		col_v.add_child(step_panel)

		var sv: VBoxContainer = VBoxContainer.new()
		sv.alignment = BoxContainer.ALIGNMENT_CENTER
		sv.add_theme_constant_override("separation", 2)
		step_panel.add_child(sv)

		var title_row: HBoxContainer = HBoxContainer.new()
		title_row.alignment = BoxContainer.ALIGNMENT_CENTER
		title_row.add_theme_constant_override("separation", 8)
		sv.add_child(title_row)

		var hat_icon_tex: Texture2D = Players.get_hat_icon_texture(hat_id) if hat_id != "" else null
		if hat_icon_tex != null:
			var hat_icon: TextureRect = TextureRect.new()
			hat_icon.texture = hat_icon_tex
			hat_icon.custom_minimum_size = Vector2(30, 30)
			hat_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			hat_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			title_row.add_child(hat_icon)

		var pl_lbl: Label = Label.new()
		pl_lbl.text = "%s  ·  Pod %d" % [_ordinal(place), pod_id]
		pl_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pl_lbl.add_theme_font_override("font", FONT_BOLD)
		pl_lbl.add_theme_font_size_override("font_size", 26)
		pl_lbl.add_theme_color_override("font_color", INK_DARK)
		title_row.add_child(pl_lbl)

		var pts_lbl: Label = Label.new()
		pts_lbl.text = "PRACTICE" if _is_practice else "+%d pts each" % pts
		pts_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pts_lbl.add_theme_font_override("font", FONT_BOLD)
		pts_lbl.add_theme_font_size_override("font_size", 21)
		pts_lbl.add_theme_color_override("font_color", Color.WHITE)
		pts_lbl.add_theme_color_override("font_outline_color", INK_DARK)
		pts_lbl.add_theme_constant_override("outline_size", 4)
		sv.add_child(pts_lbl)

	return hbox


func _uses_pod_podium() -> bool:
	return (_results != null and _results.is_team_game) or (_info != null and _info.needs_full_pods)


func _uses_lion_podium() -> bool:
	return _info != null and _info.id.begins_with("pod_") and _info.id != "pod_squad_press"


func _build_result_row(pid: int, place_str: String, pts: int, detail: String, is_spectator: bool) -> Control:
	var p: Player = Players.get_player(pid)
	var row_bg: Color = Color(0.95, 0.94, 0.92, 0.85) if is_spectator else SUBCARD_BG
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _make_box(row_bg, BORDER_SUBTLE, 1, 10, 12, 6))

	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	panel.add_child(h)

	var rank_lbl: Label = Label.new()
	rank_lbl.text = place_str
	rank_lbl.custom_minimum_size = Vector2(58, 0)
	rank_lbl.add_theme_font_override("font", FONT_BOLD)
	rank_lbl.add_theme_font_size_override("font_size", 20)
	rank_lbl.add_theme_color_override("font_color", INK_MUTED if is_spectator else INK_DARK)
	h.add_child(rank_lbl)

	var swatch: Panel = Panel.new()
	swatch.custom_minimum_size = Vector2(22, 22)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.add_theme_stylebox_override("panel", _make_box(p.color if p != null else Color.GRAY, INK_DARK, 2, 11, 0, 0))
	h.add_child(swatch)

	if p != null and p.hat_id != "":
		var hat_tex: Texture2D = Players.get_hat_icon_texture(p.hat_id)
		if hat_tex != null:
			var icon: TextureRect = TextureRect.new()
			icon.texture = hat_tex
			icon.custom_minimum_size = Vector2(28, 28)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			h.add_child(icon)

	var name_lbl: Label = Label.new()
	name_lbl.text = "Player #%d" % (p.number if p != null else (pid + 1))
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_override("font", FONT_BOLD)
	name_lbl.add_theme_font_size_override("font_size", 20)
	name_lbl.add_theme_color_override("font_color", INK_MUTED if is_spectator else INK_DARK)
	h.add_child(name_lbl)

	if detail != "":
		var det_lbl: Label = Label.new()
		det_lbl.text = detail
		det_lbl.add_theme_font_size_override("font_size", 17)
		det_lbl.add_theme_color_override("font_color", INK_MUTED)
		h.add_child(det_lbl)

	var pts_lbl: Label = Label.new()
	pts_lbl.text = "PRACTICE" if _is_practice else "+%d pts" % pts
	pts_lbl.custom_minimum_size = Vector2(110, 0)
	pts_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pts_lbl.add_theme_font_override("font", FONT_BOLD)
	pts_lbl.add_theme_font_size_override("font_size", 20 if _is_practice else 22)
	pts_lbl.add_theme_color_override("font_color", INK_MUTED if (is_spectator or _is_practice) else ACCENT_GREEN)
	h.add_child(pts_lbl)

	return panel


# ---------------------------------------------------------------------------
# Pause & Gamepad Disconnect Handlers
# ---------------------------------------------------------------------------

func _on_gamepad_disconnected(device_name: String) -> void:
	if not is_inside_tree() or _phase == Phase.RESULTS:
		return
	if is_instance_valid(_pause_menu):
		_pause_menu.open("Host controller disconnected (%s) — reconnect gamepad or use keyboard arrows / Enter / Backspace." % device_name, true)


func _on_gamepad_changed(connected: bool, device_name: String) -> void:
	if not is_inside_tree():
		return
	if connected and is_instance_valid(_pause_menu) and _pause_menu.is_open:
		_pause_menu.set_notice("Host controller reconnected (%s)!" % device_name, false)


func _on_pause_restart() -> void:
	GameManager.restart_current_minigame()


func _on_pause_skip() -> void:
	GameManager.skip_current_minigame()


func _on_pause_quit() -> void:
	GameManager.quit_playlist_to_menu()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _uses_runner_demo() -> bool:
	return _info != null and (_info.id.begins_with("runner") or _info.id == "hurdle_race")


func _uses_cutting_logs_demo() -> bool:
	return _info != null and _info.id == "cutting_logs"


func _uses_cultivating_qi_demo() -> bool:
	return _info != null and _info.id == "cultivating_qi"


func _uses_blocking_arrows_demo() -> bool:
	return _info != null and _info.id == "blocking_arrows"


func _uses_flappy_sword_demo() -> bool:
	return _info != null and _info.id == "flappy_sword"


func _uses_pod_target_arena_demo() -> bool:
	return _info != null and _info.id == "pod_target_arena"


func _uses_arena_waves_demo() -> bool:
	return _info != null and _info.id == "pod_arena_waves"


func _uses_arena_boss_demo() -> bool:
	return _info != null and _info.id == "pod_arena_boss"


func _uses_basketball_demo() -> bool:
	return _info != null and _info.id.begins_with("pod_basketball_")


func _clear_ui() -> void:
	if _ui_root == null:
		return
	for child: Node in _ui_root.get_children():
		child.queue_free()
	_demo_char = null
	_runner_demo = null
	_logs_demo = null
	_qi_demo = null
	_arrows_demo = null
	_flappy_demo = null
	_pod_target_demo = null
	_arena_waves_demo = null
	_arena_boss_demo = null
	_basketball_demo = null
	_demo_badge = null
	_countdown_backdrop = null
	_countdown_label = null


func _make_action_button(text: String, bg_color: Color, text_color: Color, on_press: Callable) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", FONT_BOLD)
	btn.add_theme_font_size_override("font_size", 22)
	btn.add_theme_color_override("font_color", text_color)
	btn.add_theme_color_override("font_hover_color", text_color)
	btn.add_theme_color_override("font_pressed_color", text_color)
	btn.add_theme_stylebox_override("normal", _make_box(bg_color, INK_DARK, 3, 14, 22, 12))
	btn.add_theme_stylebox_override("hover", _make_box(bg_color.lightened(0.08), INK_DARK, 3, 14, 22, 12))
	btn.add_theme_stylebox_override("pressed", _make_box(bg_color.darkened(0.08), INK_DARK, 3, 14, 22, 12))
	btn.pressed.connect(on_press)
	return btn


func _make_pill(text: String, accent: Color) -> PanelContainer:
	var pill: PanelContainer = PanelContainer.new()
	pill.add_theme_stylebox_override("panel", _make_box(Color(accent.r, accent.g, accent.b, 0.14), accent, 2, 12, 14, 5))
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", FONT_BOLD)
	lbl.add_theme_font_size_override("font_size", 17)
	lbl.add_theme_color_override("font_color", accent)
	pill.add_child(lbl)
	return pill


static func _ordinal(n: int) -> String:
	var mod100: int = n % 100
	if mod100 >= 11 and mod100 <= 13:
		return "%dth" % n
	match n % 10:
		1:
			return "%dst" % n
		2:
			return "%dnd" % n
		3:
			return "%drd" % n
		_:
			return "%dth" % n


func _make_box(
	bg_color: Color,
	border_color: Color,
	border_width: int,
	corner_radius: int,
	pad_h: int,
	pad_v: int,
) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = bg_color
	box.border_color = border_color
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(corner_radius)
	box.content_margin_left = pad_h
	box.content_margin_right = pad_h
	box.content_margin_top = pad_v
	box.content_margin_bottom = pad_v
	return box
