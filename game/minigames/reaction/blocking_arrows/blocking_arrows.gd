class_name BlockingArrows
extends Minigame
## Reaction: Blocking Arrows — Story #3 (game-plan Section 6c & Milestone G9).
##
## - Layout: SplitScreen ROWS (exact same lane layout as Runner Rows, grouped by
##   pod, max 8 rows per column, up to 4x8 for 32 players, with layout-matched Ready Check).
## - Cycle (repeated 5 times):
##     1. IDLE (brief calm period — button presses ignored)
##     2. DRAW BOW (1.0s to 5.0s randomized hold — pressing early locks player out
##        for that cycle with "Early!" and embeds the arrow when fired)
##     3. "GO" appears in each lane + audio cue (no flying arrow path shown, instant result):
##        - Tap within hit window (default 450 ms, configurable) -> arrow cut in half,
##          "Hit! XXX ms"
##        - Otherwise -> arrow embeds in wall behind player (and stays for all later cycles!)
##        - Late tap within 2000 ms -> "Miss · XXX ms"
##        - No tap within 2000 ms -> "Miss"
## - Ranking: Most arrows cut (0-5), breaking ties by fastest average reaction time.

const LANE_SCENE: PackedScene = preload("res://minigames/reaction/blocking_arrows/blocking_arrows_lane.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const TEXT_GOLD: Color = Color("#f2c94c")
const TEXT_GREEN: Color = Color("#6be072")
const TEXT_CORAL: Color = Color("#ff6b57")
const HUD_BG: Color = Color(0.10, 0.11, 0.15, 0.88)

const FINISH_HOLD_SEC: float = 1.25

var total_cycles: int = ReactionRules.DEFAULT_CYCLES
var hit_window_ms: float = ReactionRules.DEFAULT_HIT_WINDOW_MS
var draw_delays: Array[float] = []

var _split: SplitScreen = null
var _hud_layer: CanvasLayer = null
var _cycle_pill: PanelContainer = null
var _cycle_label: Label = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null

var _is_practice: bool = false
var _phase: ReactionRules.CyclePhase = ReactionRules.CyclePhase.IDLE
var _cycle_index: int = 0
var _phase_elapsed: float = 0.0
var _phase_target: float = ReactionRules.IDLE_DURATION_SEC
var _frame_tick_usec: int = 0
var _miss_wall_embedded_this_cycle: bool = false
var _round_concluding: bool = false
var _finish_timer: float = -1.0

## pid -> BlockingArrowsLane
var _lanes: Dictionary = {}
## pid -> ReactionBot
var _bots: Dictionary = {}
## pid -> { "hits": int, "hit_times_ms": Array[float], "miss_times_ms": Array[float], "early_count": int }
var _stats: Dictionary = {}
## pid -> ReactionRules.Outcome for the current cycle
var _cycle_state: Dictionary = {}


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	_is_practice = bool(options.get("practice", false))
	var default_c: int = ReactionRules.PRACTICE_CYCLES if _is_practice else ReactionRules.DEFAULT_CYCLES
	total_cycles = maxi(1, int(options.get("cycles", default_c)))
	hit_window_ms = clampf(float(options.get("hit_window_ms", ReactionRules.DEFAULT_HIT_WINDOW_MS)), 10.0, 1500.0)

	var seed_val: int = int(options.get("seed", 0))
	draw_delays = ReactionRules.generate_draw_delays(total_cycles, seed_val)

	_phase = ReactionRules.CyclePhase.IDLE
	_cycle_index = 0
	_phase_elapsed = 0.0
	_phase_target = ReactionRules.IDLE_DURATION_SEC
	_frame_tick_usec = Time.get_ticks_usec()
	_miss_wall_embedded_this_cycle = false
	_round_concluding = false
	_finish_timer = -1.0

	_lanes.clear()
	_bots.clear()
	_stats.clear()
	_cycle_state.clear()

	_build_scene_tree()

	for p: Player in active_players:
		_stats[p.pid] = {
			"hits": 0,
			"hit_times_ms": [],
			"miss_times_ms": [],
			"early_count": 0,
		}
		_cycle_state[p.pid] = ReactionRules.Outcome.PENDING
		var lane: BlockingArrowsLane = _split.get_lane(p.pid) as BlockingArrowsLane
		if lane != null:
			lane.configure_cycles(total_cycles)
			_lanes[p.pid] = lane
		if Players.is_bot(p.pid):
			var bot_seed: int = seed_val * 41 + p.pid * 101 + 29 if seed_val != 0 else 0
			_bots[p.pid] = ReactionBot.new(p.pid, bot_seed)

	_refresh_hud_cycle()
	_refresh_leftover()


func enter_ready_mode() -> void:
	super.enter_ready_mode()
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)
	for lane_var: Variant in _lanes.values():
		var lane: BlockingArrowsLane = lane_var as BlockingArrowsLane
		if lane != null:
			lane.set_ready_practice(true)
	if _hud_layer != null:
		_hud_layer.visible = false


func exit_ready_mode() -> void:
	super.exit_ready_mode()
	for lane_var: Variant in _lanes.values():
		var lane: BlockingArrowsLane = lane_var as BlockingArrowsLane
		if lane != null:
			lane.set_ready_practice(false)
	if _hud_layer != null:
		_hud_layer.visible = true


func handles_ready_audio() -> bool:
	return false


func get_player_ready_anchor(pid: int) -> Dictionary:
	if _split == null:
		return {}
	var lane: BlockingArrowsLane = _lanes.get(pid, null) as BlockingArrowsLane
	if lane == null:
		return {}
	var bounds: Rect2 = _split.get_cell_screen_rect(pid)
	if bounds.size.x <= 1.0 or bounds.size.y <= 1.0:
		return {}
	var center: Vector2 = _split.world_to_screen(pid, lane.get_ready_world_center())
	var side: float = lane.get_ready_world_square_size() * _split.get_world_scale_to_screen(pid)
	return {
		"center": center,
		"size": side,
		"bounds": bounds,
	}


func start() -> void:
	super.start()
	if _hud_layer != null:
		_hud_layer.visible = true
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)
	_begin_cycle(0)


func _exit_tree() -> void:
	if Players != null and Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.disconnect(_on_player_pressed)


func _physics_process(delta: float) -> void:
	_frame_tick_usec = Time.get_ticks_usec()

	for lane_var: Variant in _lanes.values():
		var lane: BlockingArrowsLane = lane_var as BlockingArrowsLane
		if lane != null:
			lane.step_visuals(delta)

	if _round_concluding:
		_finish_timer -= delta
		if _finish_timer <= 0.0:
			_emit_final_results()
		return

	if not is_running:
		return

	_phase_elapsed += delta

	match _phase:
		ReactionRules.CyclePhase.IDLE:
			if _phase_elapsed >= _phase_target:
				_enter_draw_phase()

		ReactionRules.CyclePhase.DRAW:
			if _phase_elapsed >= _phase_target:
				_enter_go_phase()

		ReactionRules.CyclePhase.GO_ACTIVE:
			var elapsed_ms: float = _phase_elapsed * 1000.0
			# Right when the hit window expires, every unresolved player's arrow
			# instantaneously appears embedded in the wall behind them!
			if not _miss_wall_embedded_this_cycle and elapsed_ms > hit_window_ms:
				_miss_wall_embedded_this_cycle = true
				_embed_wall_arrows_for_unresolved()

			# If every active player has already resolved (hit, early, or late tap),
			# advance smoothly into the brief result hold without waiting the full 2s.
			if _all_players_resolved():
				_enter_result_hold(ReactionRules.POST_RESOLVE_HOLD_SEC)
			elif elapsed_ms >= ReactionRules.MISS_TIMING_WINDOW_MS:
				_finalize_no_press_misses()
				_enter_result_hold(ReactionRules.POST_TIMEOUT_HOLD_SEC)

		ReactionRules.CyclePhase.RESULT_HOLD:
			if _phase_elapsed >= _phase_target:
				if _cycle_index + 1 < total_cycles:
					_begin_cycle(_cycle_index + 1)
				else:
					_begin_round_finish()


func bot_think(pid: int, delta: float) -> void:
	if not is_running or _round_concluding:
		Players.set_bot_input(pid, false)
		return
	var bot: ReactionBot = _bots.get(pid, null) as ReactionBot
	if bot == null:
		return
	var want_held: bool = bot.decide_held(_cycle_index, _phase, _phase_elapsed, delta)
	Players.set_bot_input(pid, want_held)


# ---------------------------------------------------------------------------
# Cycle State Machine
# ---------------------------------------------------------------------------

func _begin_cycle(idx: int) -> void:
	_cycle_index = idx
	_phase = ReactionRules.CyclePhase.IDLE
	_phase_elapsed = 0.0
	_phase_target = ReactionRules.IDLE_DURATION_SEC
	_miss_wall_embedded_this_cycle = false

	var delay_for_cycle: float = draw_delays[_cycle_index] if _cycle_index < draw_delays.size() else 2.5
	for p: Player in active_players:
		_cycle_state[p.pid] = ReactionRules.Outcome.PENDING
		var lane: BlockingArrowsLane = _lanes.get(p.pid, null) as BlockingArrowsLane
		if lane != null:
			lane.begin_idle(_cycle_index)
		var bot: ReactionBot = _bots.get(p.pid, null) as ReactionBot
		if bot != null:
			bot.plan_cycle(_cycle_index, delay_for_cycle, hit_window_ms)

	_refresh_hud_cycle()
	_refresh_leftover()


func _enter_draw_phase() -> void:
	_phase = ReactionRules.CyclePhase.DRAW
	_phase_elapsed = 0.0
	_phase_target = draw_delays[_cycle_index] if _cycle_index < draw_delays.size() else 2.5

	for p: Player in active_players:
		var lane: BlockingArrowsLane = _lanes.get(p.pid, null) as BlockingArrowsLane
		if lane != null:
			lane.begin_draw(_cycle_index)

	# Subtle low bow-draw tension tone in the active scale.
	Sfx.play_degree(0, 3, 0.14)
	_refresh_hud_cycle()


func _enter_go_phase() -> void:
	_phase = ReactionRules.CyclePhase.GO_ACTIVE
	_phase_elapsed = 0.0
	_phase_target = ReactionRules.MISS_TIMING_WINDOW_MS / 1000.0
	_frame_tick_usec = Time.get_ticks_usec()
	_miss_wall_embedded_this_cycle = false

	var any_early_embed: bool = false
	for p: Player in active_players:
		var lane: BlockingArrowsLane = _lanes.get(p.pid, null) as BlockingArrowsLane
		if lane != null:
			lane.begin_fire_go(_cycle_index)
		# Players who false-started during bow draw immediately get the arrow embedded
		# in the wall behind them the moment the arrow fires!
		if int(_cycle_state.get(p.pid, ReactionRules.Outcome.PENDING)) == ReactionRules.Outcome.EARLY:
			any_early_embed = true
			if lane != null:
				lane.embed_arrow_in_wall(_cycle_index, ReactionRules.Outcome.EARLY)

	Sfx.play_countdown_tick(true)
	if any_early_embed:
		Sfx.play_hit()
	_refresh_hud_cycle()


func _embed_wall_arrows_for_unresolved() -> void:
	var any_embedded: bool = false
	for p: Player in active_players:
		var cur: int = int(_cycle_state.get(p.pid, ReactionRules.Outcome.PENDING))
		if cur == ReactionRules.Outcome.PENDING:
			any_embedded = true
			var lane: BlockingArrowsLane = _lanes.get(p.pid, null) as BlockingArrowsLane
			if lane != null:
				# Embed arrow immediately with no label yet so late taps <= 2s can add timing!
				lane.embed_arrow_in_wall(_cycle_index, ReactionRules.Outcome.PENDING)
	if any_embedded:
		Sfx.play_hit()


func _finalize_no_press_misses() -> void:
	for p: Player in active_players:
		var cur: int = int(_cycle_state.get(p.pid, ReactionRules.Outcome.PENDING))
		if cur == ReactionRules.Outcome.PENDING:
			_cycle_state[p.pid] = ReactionRules.Outcome.MISS_NO_PRESS
			var lane: BlockingArrowsLane = _lanes.get(p.pid, null) as BlockingArrowsLane
			if lane != null:
				lane.embed_arrow_in_wall(_cycle_index, ReactionRules.Outcome.MISS_NO_PRESS)
				lane.show_no_press_miss(_cycle_index)


func _enter_result_hold(hold_sec: float) -> void:
	_phase = ReactionRules.CyclePhase.RESULT_HOLD
	_phase_elapsed = 0.0
	_phase_target = hold_sec
	for p: Player in active_players:
		var lane: BlockingArrowsLane = _lanes.get(p.pid, null) as BlockingArrowsLane
		if lane != null:
			lane.enter_result_hold()
	_refresh_leftover()


func _all_players_resolved() -> bool:
	for p: Player in active_players:
		if int(_cycle_state.get(p.pid, ReactionRules.Outcome.PENDING)) == ReactionRules.Outcome.PENDING:
			return false
	return true


# ---------------------------------------------------------------------------
# Player Input Handling
# ---------------------------------------------------------------------------

func _on_player_pressed(pid: int) -> void:
	if _round_concluding:
		return

	if is_in_ready_mode:
		var ready_lane: BlockingArrowsLane = _lanes.get(pid, null) as BlockingArrowsLane
		if ready_lane != null:
			ready_lane.trigger_ready_tap()
		return

	if not is_running or not _cycle_state.has(pid):
		return

	var lane: BlockingArrowsLane = _lanes.get(pid, null) as BlockingArrowsLane
	var cur: int = int(_cycle_state[pid])

	match _phase:
		ReactionRules.CyclePhase.IDLE:
			# Artistic Director decision: ignore button presses during IDLE.
			return

		ReactionRules.CyclePhase.DRAW:
			# False start during bow draw locks player out for this cycle!
			if cur != ReactionRules.Outcome.PENDING:
				return
			_cycle_state[pid] = ReactionRules.Outcome.EARLY
			var st_early: Dictionary = _stats[pid] as Dictionary
			st_early["early_count"] = int(st_early["early_count"]) + 1
			if lane != null:
				lane.show_early_flinch(_cycle_index)
			Sfx.play_degree(0, 3, 0.06)

		ReactionRules.CyclePhase.GO_ACTIVE:
			if cur != ReactionRules.Outcome.PENDING:
				return
			# True millisecond precision using pause-safe physics accumulator + sub-frame offset.
			var sub_ms: float = clampf(float(Time.get_ticks_usec() - _frame_tick_usec) / 1000.0, 0.0, 35.0)
			var reaction_ms: float = maxf(0.0, _phase_elapsed * 1000.0 + sub_ms)
			var outcome: ReactionRules.Outcome = ReactionRules.evaluate_post_go_press(
				reaction_ms,
				hit_window_ms,
				ReactionRules.MISS_TIMING_WINDOW_MS,
			)
			var st: Dictionary = _stats[pid] as Dictionary

			if outcome == ReactionRules.Outcome.HIT:
				_cycle_state[pid] = ReactionRules.Outcome.HIT
				st["hits"] = int(st["hits"]) + 1
				(st["hit_times_ms"] as Array).append(reaction_ms)
				if lane != null:
					lane.show_hit_cut(_cycle_index, reaction_ms)
				Sfx.play_note(pid)
			elif outcome == ReactionRules.Outcome.MISS_TIMED:
				_cycle_state[pid] = ReactionRules.Outcome.MISS_TIMED
				(st["miss_times_ms"] as Array).append(reaction_ms)
				if lane != null:
					lane.embed_arrow_in_wall(_cycle_index, ReactionRules.Outcome.MISS_TIMED, reaction_ms)
					lane.show_late_miss_timing(_cycle_index, reaction_ms)
				Sfx.play_hit()
			else:
				_cycle_state[pid] = ReactionRules.Outcome.MISS_NO_PRESS
				if lane != null:
					lane.embed_arrow_in_wall(_cycle_index, ReactionRules.Outcome.MISS_NO_PRESS)
					lane.show_no_press_miss(_cycle_index)
				Sfx.play_hit()

		ReactionRules.CyclePhase.RESULT_HOLD:
			return


# ---------------------------------------------------------------------------
# Round Conclusion & Results
# ---------------------------------------------------------------------------

func _begin_round_finish() -> void:
	if _round_concluding:
		return
	_round_concluding = true
	is_running = false
	_finish_timer = FINISH_HOLD_SEC

	for pid_var: Variant in _bots.keys():
		Players.set_bot_input(int(pid_var), false)

	var active_pids: Array[int] = []
	for p: Player in active_players:
		active_pids.append(p.pid)
	var preview: MinigameResults = ReactionRules.build_results(active_pids, _stats, total_cycles)
	var norm: Dictionary = preview.get_normalized_placements()

	for p: Player in active_players:
		var lane: BlockingArrowsLane = _lanes.get(p.pid, null) as BlockingArrowsLane
		if lane != null:
			lane.trigger_victory_celebration(int(norm.get(p.pid, 99)) == 1)

	_show_banner(preview.summary, TEXT_GOLD)
	Sfx.play_degree(4, 5, 0.16)


func _emit_final_results() -> void:
	var active_pids: Array[int] = []
	for p: Player in active_players:
		active_pids.append(p.pid)
	var results: MinigameResults = ReactionRules.build_results(active_pids, _stats, total_cycles)
	finish_round(results)


# ---------------------------------------------------------------------------
# Scene Tree & Shared HUD ("GO!" + Cycle Pill)
# ---------------------------------------------------------------------------

func _build_scene_tree() -> void:
	for child: Node in get_children():
		child.queue_free()

	var game_layer: CanvasLayer = CanvasLayer.new()
	game_layer.name = "SplitScreenLayer"
	game_layer.layer = 0
	add_child(game_layer)

	_split = SplitScreen.new()
	_split.name = "SplitScreen"
	_split.set_anchors_preset(Control.PRESET_FULL_RECT)
	if options.has("resolution_scale"):
		_split.resolution_scale = float(options["resolution_scale"])
	game_layer.add_child(_split)
	_split.setup_split_screen(active_players, LANE_SCENE, SplitScreen.Strategy.ROWS)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "ReactionHUD"
	_hud_layer.layer = 5
	add_child(_hud_layer)

	# Compact top-center Cycle pill
	var top_margin: MarginContainer = MarginContainer.new()
	top_margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_theme_constant_override("margin_top", 8)
	_hud_layer.add_child(top_margin)

	var top_center: CenterContainer = CenterContainer.new()
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_center)

	var pill_st: StyleBoxFlat = StyleBoxFlat.new()
	pill_st.bg_color = HUD_BG
	pill_st.border_color = TEXT_GOLD
	pill_st.set_border_width_all(2)
	pill_st.set_corner_radius_all(12)
	pill_st.content_margin_left = 18
	pill_st.content_margin_right = 18
	pill_st.content_margin_top = 4
	pill_st.content_margin_bottom = 4

	_cycle_pill = PanelContainer.new()
	_cycle_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cycle_pill.add_theme_stylebox_override("panel", pill_st)
	top_center.add_child(_cycle_pill)

	_cycle_label = Label.new()
	_cycle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cycle_label.add_theme_font_override("font", FONT_BOLD)
	_cycle_label.add_theme_font_size_override("font_size", 22)
	_cycle_label.add_theme_color_override("font_color", Color.WHITE)
	_cycle_pill.add_child(_cycle_label)

	# Finish summary banner
	var mid_center: CenterContainer = CenterContainer.new()
	mid_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(mid_center)

	var b_style: StyleBoxFlat = StyleBoxFlat.new()
	b_style.bg_color = Color(0.10, 0.11, 0.15, 0.92)
	b_style.border_color = TEXT_GOLD
	b_style.set_border_width_all(3)
	b_style.set_corner_radius_all(16)
	b_style.content_margin_left = 30
	b_style.content_margin_right = 30
	b_style.content_margin_top = 14
	b_style.content_margin_bottom = 14

	_banner_panel = PanelContainer.new()
	_banner_panel.visible = false
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.add_theme_stylebox_override("panel", b_style)
	mid_center.add_child(_banner_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_override("font", FONT_BOLD)
	_banner_label.add_theme_font_size_override("font_size", 40)
	_banner_label.add_theme_color_override("font_color", TEXT_GOLD)
	_banner_panel.add_child(_banner_label)


func _refresh_hud_cycle() -> void:
	if _cycle_label == null:
		return
	var phase_hint: String = "WAIT..."
	match _phase:
		ReactionRules.CyclePhase.IDLE:
			phase_hint = "GET READY"
		ReactionRules.CyclePhase.DRAW:
			phase_hint = "HOLD STEADY..."
		ReactionRules.CyclePhase.GO_ACTIVE:
			phase_hint = "GO!"
		ReactionRules.CyclePhase.RESULT_HOLD:
			phase_hint = "RESULTS"
	var prefix: String = "PRACTICE · " if _is_practice else ""
	_cycle_label.text = "%sARROW %d / %d  ·  %s" % [prefix, mini(_cycle_index + 1, total_cycles), total_cycles, phase_hint]


func _refresh_leftover() -> void:
	if _split == null:
		return
	var title_tag: String = "BLOCKING ARROWS (PRACTICE)" if _is_practice else "BLOCKING ARROWS"
	var lines: PackedStringArray = PackedStringArray([
		"Arrow %d of %d" % [mini(_cycle_index + 1, total_cycles), total_cycles],
		"Tap on GO within %d ms!" % roundi(hit_window_ms),
		"Don't press during bow draw!",
	])
	_split.set_leftover_info(title_tag, lines)


func _show_banner(text: String, accent: Color) -> void:
	if _banner_panel == null or _banner_label == null:
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", accent)
	_banner_panel.visible = true
	_banner_panel.modulate.a = 1.0
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_interval(1.6)
	_banner_tween.tween_property(_banner_panel, "modulate:a", 0.0, 0.45)
	_banner_tween.tween_callback(func() -> void:
		if _banner_panel != null:
			_banner_panel.visible = false
	)
