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

enum Phase {
	TITLE,
	READY,
	COUNTDOWN,
	PLAYING,
	RESULTS,
}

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
var _demo_badge: Label = null
var _demo_timer: float = 0.0
var _demo_jumping: bool = false

## Ready check state
var _ready_pids: Dictionary = {}
var _ready_cards: Dictionary = {}   # pid -> { "style": StyleBoxFlat, "status": Label, "char": PartyCharacter }
var _ready_count_label: Label = null
var _ready_bot_timers: Dictionary = {}
var _ready_all_done_timer: float = -1.0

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
	_demo_badge.text = "Tap = Low  ·  Hold = High" if _uses_runner_demo() else "Wait for GO..."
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
# Phase 2: Ready Check
# ---------------------------------------------------------------------------

func _enter_ready_phase() -> void:
	_phase = Phase.READY
	_ready_pids.clear()
	_ready_cards.clear()
	_ready_bot_timers.clear()
	_ready_all_done_timer = -1.0
	_clear_ui()

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.randomize()
	for p: Player in _active_players:
		if Players.is_bot(p.pid):
			_ready_bot_timers[p.pid] = rng.randf_range(0.35, 1.15)

	var bg: ColorRect = ColorRect.new()
	bg.color = PAPER_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ui_root.add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 42)
	margin.add_theme_constant_override("margin_right", 42)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 24)
	_ui_root.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	margin.add_child(vbox)

	# Header
	var hdr_card: PanelContainer = PanelContainer.new()
	hdr_card.add_theme_stylebox_override("panel", _make_box(CARD_BG, INK_DARK, 2, 14, 22, 12))
	vbox.add_child(hdr_card)

	var hdr_h: HBoxContainer = HBoxContainer.new()
	hdr_h.add_theme_constant_override("separation", 16)
	hdr_card.add_child(hdr_h)

	var hdr_lbl: Label = Label.new()
	hdr_lbl.text = "PRACTICE READY CHECK (30s · NO POINTS) — TAP YOUR BUTTON!" if _is_practice else "READY CHECK — TAP YOUR BUTTON!"
	hdr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_lbl.add_theme_font_override("font", FONT_BOLD)
	hdr_lbl.add_theme_font_size_override("font_size", 36)
	hdr_lbl.add_theme_color_override("font_color", INK_DARK)
	hdr_h.add_child(hdr_lbl)

	_ready_count_label = Label.new()
	_ready_count_label.text = "0 / %d Ready" % _active_players.size()
	_ready_count_label.add_theme_font_override("font", FONT_BOLD)
	_ready_count_label.add_theme_font_size_override("font_size", 30)
	_ready_count_label.add_theme_color_override("font_color", ACCENT_BLUE)
	hdr_h.add_child(_ready_count_label)

	# Grid of active players
	var count: int = maxi(1, _active_players.size())
	var cols: int = 4 if count <= 8 else (6 if count <= 18 else 8)
	var char_scale: float = 0.50 if count <= 8 else (0.38 if count <= 16 else 0.30)

	var grid: GridContainer = GridContainer.new()
	grid.columns = cols
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	vbox.add_child(grid)

	for p: Player in _active_players:
		var st: StyleBoxFlat = _make_box(CARD_BG, BORDER_SUBTLE, 2, 12, 10, 8)
		var panel: PanelContainer = PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", st)
		grid.add_child(panel)

		var pv: VBoxContainer = VBoxContainer.new()
		pv.alignment = BoxContainer.ALIGNMENT_CENTER
		pv.add_theme_constant_override("separation", 4)
		panel.add_child(pv)

		var id_lbl: Label = Label.new()
		id_lbl.text = "#%d [%s]" % [p.number, ButtonHub.get_key_label(p.slot)]
		id_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		id_lbl.add_theme_font_override("font", FONT_BOLD)
		id_lbl.add_theme_font_size_override("font_size", 18)
		id_lbl.add_theme_color_override("font_color", INK_DARK)
		pv.add_child(id_lbl)

		var mount: Control = Control.new()
		mount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mount.size_flags_vertical = Control.SIZE_EXPAND_FILL
		mount.custom_minimum_size = Vector2(80, 92)
		pv.add_child(mount)

		var anchor: Node2D = Node2D.new()
		anchor.scale = Vector2(char_scale, char_scale)
		mount.add_child(anchor)
		mount.resized.connect(func() -> void:
			if is_instance_valid(anchor) and is_instance_valid(mount):
				anchor.position = Vector2(mount.size.x * 0.5, mount.size.y * 0.90)
		)
		anchor.position = Vector2(40.0, 82.0)

		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		p.apply_to_character(ch, Players.get_hat_texture(p.hat_id))
		ch.player_number = 0
		ch.play_anim(&"idle")
		anchor.add_child(ch)

		var status_lbl: Label = Label.new()
		status_lbl.text = "Tap button"
		status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		status_lbl.add_theme_font_size_override("font_size", 16)
		status_lbl.add_theme_color_override("font_color", INK_MUTED)
		pv.add_child(status_lbl)

		_ready_cards[p.pid] = {"style": st, "status": status_lbl, "char": ch}

	if not _spectators.is_empty():
		var spec_lbl: Label = Label.new()
		var names: PackedStringArray = PackedStringArray()
		for sp: Player in _spectators:
			names.append("#%d" % sp.number)
		spec_lbl.text = "Spectators sitting out (not in a full pod): " + ", ".join(names)
		spec_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		spec_lbl.add_theme_font_size_override("font_size", 17)
		spec_lbl.add_theme_color_override("font_color", INK_MUTED)
		vbox.add_child(spec_lbl)

	var foot: Label = Label.new()
	foot.text = "Starts automatically once everyone taps  ·  HOST: Press Enter / A to force-start now"
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	foot.add_theme_font_size_override("font_size", 20)
	foot.add_theme_color_override("font_color", ACCENT_BLUE)
	vbox.add_child(foot)


func _tick_ready_check(delta: float) -> void:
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
			_mark_player_ready(pid)


func _on_player_pressed(pid: int) -> void:
	if _phase != Phase.READY:
		return
	if not _ready_cards.has(pid):
		return
	_mark_player_ready(pid)


func _mark_player_ready(pid: int) -> void:
	if not _ready_cards.has(pid):
		return
	Sfx.play_note(pid)
	var card: Dictionary = _ready_cards[pid] as Dictionary
	var ch: PartyCharacter = card["char"] as PartyCharacter
	if ch != null and is_instance_valid(ch):
		ch.play_anim(&"jump")
		var tw: Tween = create_tween()
		tw.tween_property(ch, "position:y", -32.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(ch, "position:y", 0.0, 0.16).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tw.tween_callback(func() -> void:
			if is_instance_valid(ch):
				ch.play_anim(&"idle")
		)

	if not _ready_pids.has(pid):
		_ready_pids[pid] = true
		var st: StyleBoxFlat = card["style"] as StyleBoxFlat
		var lbl: Label = card["status"] as Label
		st.border_color = ACCENT_GREEN
		st.set_border_width_all(3)
		st.bg_color = Color(0.90, 0.98, 0.91, 1.0)
		lbl.text = "READY!"
		lbl.add_theme_color_override("font_color", ACCENT_GREEN)

		if _ready_count_label != null:
			_ready_count_label.text = "%d / %d Ready" % [_ready_pids.size(), _active_players.size()]
		if _ready_pids.size() >= _active_players.size() and _ready_all_done_timer < 0.0:
			_ready_all_done_timer = 0.65


# ---------------------------------------------------------------------------
# Phase 3 & 4: Countdown (3 - 2 - 1 - GO) -> Playing
# ---------------------------------------------------------------------------

func _enter_countdown_phase() -> void:
	_phase = Phase.COUNTDOWN
	_clear_ui()
	_mount_minigame()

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
	title_lbl.text = "%s — PRACTICE COMPLETE!" % _info.title.to_upper() if _is_practice else "%s — RESULTS!" % _info.title.to_upper()
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_override("font", FONT_BOLD)
	title_lbl.add_theme_font_size_override("font_size", 46)
	title_lbl.add_theme_color_override("font_color", INK_DARK)
	vbox.add_child(title_lbl)

	if _is_practice:
		var prac_lbl: Label = Label.new()
		prac_lbl.text = "PRACTICE ROUND — No points were added to the Scoreboard"
		prac_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prac_lbl.add_theme_font_override("font", FONT_BOLD)
		prac_lbl.add_theme_font_size_override("font_size", 22)
		prac_lbl.add_theme_color_override("font_color", ACCENT_BLUE)
		vbox.add_child(prac_lbl)

	# Top-3 Podium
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
		grid.add_child(_build_result_row(pid, _ordinal(place), pts, detail, false))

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


func _build_podium(ordered_pids: Array[int], norm_places: Dictionary, round_points: Dictionary) -> Control:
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
		var hat_tex: Texture2D = Players.get_hat_texture(p.hat_id)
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
	if _phase == Phase.RESULTS:
		return
	_pause_menu.open("Host controller disconnected (%s) — reconnect gamepad or use keyboard arrows / Enter / Backspace." % device_name, true)


func _on_gamepad_changed(connected: bool, device_name: String) -> void:
	if connected and _pause_menu != null and _pause_menu.is_open:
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


func _clear_ui() -> void:
	if _ui_root == null:
		return
	for child: Node in _ui_root.get_children():
		child.queue_free()
	_demo_char = null
	_runner_demo = null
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
