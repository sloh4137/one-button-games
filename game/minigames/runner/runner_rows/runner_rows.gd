class_name RunnerRows
extends Minigame
## Mass Runner — Runner Rows (game-plan Section 6a & Milestone G7).
##
## Every active player runs in their own horizontal row (SplitScreen ROWS,
## grouped by pod, max 8 rows per column, up to 4x8 for 32 players).
## Everyone faces the exact same seeded obstacle course (low + high jump
## obstacles) with ramping speed. Last runner standing wins; everyone else is
## placed in reverse elimination order (simultaneous KOs tie; survivors at time
## limit tie for 1st).

const RUNNER_LANE_SCENE: PackedScene = preload("res://minigames/runner/runner_rows/runner_lane.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const HUD_BG: Color = Color(0.10, 0.11, 0.15, 0.86)
const HUD_BORDER: Color = Color(0.38, 0.44, 0.56, 0.95)
const TEXT_LIGHT: Color = Color(0.96, 0.97, 0.99, 1.0)
const TEXT_GOLD: Color = Color("#f2c94c")
const TEXT_CORAL: Color = Color("#ff6b57")
const TEXT_GREEN: Color = Color("#6be072")

const FINISH_HOLD_SEC: float = 0.90
const MAX_FINISH_RUNOUT_SEC: float = 2.60
const DEFAULT_ROUND_SECONDS: float = 60.0

var course: RunnerCourse = null

var _split: SplitScreen = null
var _hud_layer: CanvasLayer = null
var _hud_status_label: Label = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null

var _round_duration: float = DEFAULT_ROUND_SECONDS
var _is_practice: bool = false
var _elapsed: float = 0.0
var _finish_elapsed: float = 0.0
var _finish_time_up: bool = false
var _track_x: float = 0.0
var _speed: float = 300.0
var _finish_timer: float = -1.0
var _runout_elapsed: float = 0.0
var _all_survivors_settled: bool = false
var _round_concluding: bool = false
var _last3_announced: bool = false

## pid -> RunnerLane
var _lanes: Dictionary = {}
## pid -> RunnerBot
var _bots: Dictionary = {}
## pid -> bool (currently alive)
var _alive: Dictionary = {}
## pid -> bool (currently sustaining a high-jump audio note)
var _sustained_notes: Dictionary = {}
## Ordered elimination batches: Array of { "pids": Array[int], "rank": int, "time": float }
var _elim_batches: Array[Dictionary] = []


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	_is_practice = bool(options.get("practice", false))
	var default_secs: float = minigame_info.round_seconds if (minigame_info != null and minigame_info.round_seconds > 0.0) else DEFAULT_ROUND_SECONDS
	_round_duration = minf(DEFAULT_ROUND_SECONDS, float(options.get("round_seconds", default_secs)))
	var course_seed: int = int(options.get("seed", 0))
	course = RunnerCourse.new(course_seed)

	_elapsed = 0.0
	_finish_elapsed = 0.0
	_finish_time_up = false
	_track_x = 0.0
	_speed = course.speed_at_time(0.0)
	_finish_timer = -1.0
	_runout_elapsed = 0.0
	_all_survivors_settled = false
	_round_concluding = false
	_last3_announced = false
	_lanes.clear()
	_bots.clear()
	_alive.clear()
	_sustained_notes.clear()
	_elim_batches.clear()

	_build_scene_tree()

	for p: Player in active_players:
		_alive[p.pid] = true
		var lane: RunnerLane = _split.get_lane(p.pid) as RunnerLane
		if lane != null:
			lane.configure_course(course)
			_lanes[p.pid] = lane
		if Players.is_bot(p.pid):
			var bot_seed: int = course.course_seed * 31 + p.pid * 97 + 13 if course_seed != 0 else 0
			_bots[p.pid] = RunnerBot.new(p.pid, bot_seed)

	_refresh_hud()
	_refresh_leftover()


func enter_ready_mode() -> void:
	super.enter_ready_mode()
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)
	if not Players.player_released.is_connected(_on_player_released):
		Players.player_released.connect(_on_player_released)
	for lane_var: Variant in _lanes.values():
		var lane: RunnerLane = lane_var as RunnerLane
		if lane != null:
			lane.set_ready_practice(true)
	if _hud_layer != null:
		_hud_layer.visible = false


func exit_ready_mode() -> void:
	super.exit_ready_mode()
	_release_all_sustained_notes()
	for lane_var: Variant in _lanes.values():
		var lane: RunnerLane = lane_var as RunnerLane
		if lane != null:
			lane.set_ready_practice(false)
	if _hud_layer != null:
		_hud_layer.visible = true


func handles_ready_audio() -> bool:
	return true


func get_player_ready_anchor(pid: int) -> Dictionary:
	if _split == null:
		return {}
	var lane: RunnerLane = _lanes.get(pid, null) as RunnerLane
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
	if not Players.player_released.is_connected(_on_player_released):
		Players.player_released.connect(_on_player_released)

	for lane_var: Variant in _lanes.values():
		var lane: RunnerLane = lane_var as RunnerLane
		if lane != null:
			lane.start_running()

	# If a player was already holding their button right as GO fired, arm nothing
	# until a fresh press (consistent with jump-buffer no-auto-pogo rule).
	_refresh_hud()


func _exit_tree() -> void:
	_release_all_sustained_notes()
	if Players != null:
		if Players.player_pressed.is_connected(_on_player_pressed):
			Players.player_pressed.disconnect(_on_player_pressed)
		if Players.player_released.is_connected(_on_player_released):
			Players.player_released.disconnect(_on_player_released)


func _physics_process(delta: float) -> void:
	if _round_concluding:
		_step_round_conclusion(delta)
		return

	if is_in_ready_mode:
		for p: Player in active_players:
			var pid: int = p.pid
			var lane: RunnerLane = _lanes.get(pid, null) as RunnerLane
			if lane == null:
				continue
			var held: bool = Players.is_held(pid)
			lane.step_ready_practice(delta, held)
			if lane.body.just_jumped:
				if lane.body.is_holding_jump:
					Sfx.note_on(pid)
					_sustained_notes[pid] = true
				else:
					Sfx.play_note(pid)
			if lane.body.just_released_hold and _sustained_notes.has(pid):
				Sfx.note_off(pid)
				_sustained_notes.erase(pid)
		return

	if not is_running:
		for p: Player in active_players:
			var lane: RunnerLane = _lanes.get(p.pid, null) as RunnerLane
			if lane != null:
				lane.step_ready_settle(delta)
		return

	_elapsed += delta
	_track_x = course.distance_at_time(_elapsed)
	_speed = course.speed_at_time(_elapsed)
	course.ensure_generated_until(_track_x + 2600.0)

	var tick_hits: Array[int] = []
	for p: Player in active_players:
		var pid: int = p.pid
		var lane: RunnerLane = _lanes.get(pid, null) as RunnerLane
		if lane == null:
			continue

		if not bool(_alive.get(pid, false)):
			lane.step_lane(delta, _track_x, _speed, false)
			continue

		var held: bool = Players.is_held(pid)
		var hit: bool = lane.step_lane(delta, _track_x, _speed, held)

		# Musical jump feedback (Section 6d): sustained note while holding, short note on tap.
		if lane.body.just_jumped:
			if lane.body.is_holding_jump:
				Sfx.note_on(pid)
				_sustained_notes[pid] = true
			else:
				Sfx.play_note(pid)
		if lane.body.just_released_hold and _sustained_notes.has(pid):
			Sfx.note_off(pid)
			_sustained_notes.erase(pid)

		if hit:
			tick_hits.append(pid)

	if not tick_hits.is_empty():
		_process_eliminations(tick_hits)

	_refresh_hud()

	# Check round-end conditions (Section 6a).
	var alive_count: int = _get_alive_count()
	var time_up: bool = _elapsed >= _round_duration
	var done: bool = false
	if active_players.size() <= 1:
		done = (alive_count == 0) or time_up
	else:
		done = (alive_count <= 1) or time_up

	if done:
		_begin_round_finish(time_up)


func bot_think(pid: int, delta: float) -> void:
	if not is_running or _round_concluding:
		Players.set_bot_input(pid, false)
		return
	if not bool(_alive.get(pid, false)):
		Players.set_bot_input(pid, false)
		return
	var bot: RunnerBot = _bots.get(pid, null) as RunnerBot
	var lane: RunnerLane = _lanes.get(pid, null) as RunnerLane
	if bot == null or lane == null:
		return
	var want_held: bool = bot.decide_held(_track_x, _speed, lane.body, course, delta)
	Players.set_bot_input(pid, want_held)


# ---------------------------------------------------------------------------
# Pure Placement Builder (unit-tested in G7)
# ---------------------------------------------------------------------------

## Builds normalized MinigameResults from active players and ordered elimination
## batches. Survivors tie for 1st; simultaneous KOs share their competition rank.
static func build_results(
	active_pids: Array[int],
	elim_batches: Array[Dictionary],
	final_elapsed: float,
	time_limit_reached: bool,
) -> MinigameResults:
	var results: MinigameResults = MinigameResults.new()
	results.is_team_game = false

	var eliminated_set: Dictionary = {}
	for batch: Dictionary in elim_batches:
		var rank_val: int = int(batch.get("rank", active_pids.size()))
		var t_val: float = float(batch.get("time", 0.0))
		var pids_var: Variant = batch.get("pids", [])
		if pids_var is Array:
			for pid_var: Variant in (pids_var as Array):
				var pid: int = int(pid_var)
				eliminated_set[pid] = true
				results.set_placement(pid, rank_val, "%.1fs" % t_val)

	var survivors: Array[int] = []
	for pid: int in active_pids:
		if not eliminated_set.has(pid):
			survivors.append(pid)

	for pid: int in survivors:
		var detail: String = "SURVIVED!" if time_limit_reached else "WINNER (%.1fs)" % final_elapsed
		results.set_placement(pid, 1, detail)

	if time_limit_reached and survivors.size() > 1:
		results.summary = "%d runners survived the full %.0fs!" % [survivors.size(), final_elapsed]
	elif survivors.size() == 1:
		results.summary = "Last runner standing!"
	else:
		results.summary = "Photo-finish knockout!"

	return results


# ---------------------------------------------------------------------------
# Input & Elimination Handling
# ---------------------------------------------------------------------------

func _on_player_pressed(pid: int) -> void:
	if (not is_running and not is_in_ready_mode) or _round_concluding:
		return
	if not bool(_alive.get(pid, false)):
		return
	var lane: RunnerLane = _lanes.get(pid, null) as RunnerLane
	if lane != null:
		lane.notify_button_pressed()


func _on_player_released(pid: int) -> void:
	if _sustained_notes.has(pid):
		Sfx.note_off(pid)
		_sustained_notes.erase(pid)
	if (not is_running and not is_in_ready_mode) or _round_concluding:
		return
	var lane: RunnerLane = _lanes.get(pid, null) as RunnerLane
	if lane != null:
		lane.notify_button_released()


func _process_eliminations(hit_pids: Array[int]) -> void:
	for pid: int in hit_pids:
		_alive[pid] = false
		if _sustained_notes.has(pid):
			Sfx.note_off(pid)
			_sustained_notes.erase(pid)
		if _bots.has(pid):
			Players.set_bot_input(pid, false)

	var remaining_alive: int = _get_alive_count()
	var elim_rank: int = remaining_alive + 1
	var batch_pids: Array[int] = hit_pids.duplicate()
	batch_pids.sort()

	_elim_batches.append({
		"pids": batch_pids,
		"rank": elim_rank,
		"time": _elapsed,
	})

	for pid: int in batch_pids:
		var lane: RunnerLane = _lanes.get(pid, null) as RunnerLane
		if lane != null:
			lane.trigger_hit()
		if _split != null:
			_split.mark_eliminated(pid, elim_rank, "OUT @ %.1fs" % _elapsed)

	Sfx.play_hit()
	_refresh_leftover()

	# "Last 3 left" fanfare (Section 6d) when a larger crowd narrows to 2-3 survivors.
	if not _last3_announced and active_players.size() >= 5 and remaining_alive <= 3 and remaining_alive > 1:
		_last3_announced = true
		Sfx.play_degree(0, 5, 0.06, 0.0)
		Sfx.play_degree(2, 5, 0.06, 0.08)
		Sfx.play_degree(4, 5, 0.14, 0.16)
		_show_banner("LAST %d RUNNERS LEFT!" % remaining_alive, TEXT_GOLD)


func _begin_round_finish(time_up: bool) -> void:
	if _round_concluding:
		return
	_round_concluding = true
	is_running = false
	_finish_elapsed = minf(_elapsed, _round_duration) if time_up else _elapsed
	_finish_time_up = time_up
	_runout_elapsed = 0.0
	_finish_timer = FINISH_HOLD_SEC
	_release_all_sustained_notes()

	for pid_var: Variant in _bots.keys():
		Players.set_bot_input(int(pid_var), false)

	var survivors: Array[int] = []
	for p: Player in active_players:
		if bool(_alive.get(p.pid, false)):
			survivors.append(p.pid)
			var lane: RunnerLane = _lanes.get(p.pid, null) as RunnerLane
			if lane != null:
				lane.begin_finish_runout()

	# If nobody survived (e.g. solo crash or simultaneous final KO), no run-out is needed.
	_all_survivors_settled = survivors.is_empty()

	if time_up and survivors.size() > 1:
		_show_banner("TIME UP — %d SURVIVORS TIE FOR 1ST!" % survivors.size(), TEXT_GREEN)
	elif survivors.size() == 1:
		var win_p: Player = Players.get_player(survivors[0])
		var label_str: String = "PLAYER #%d WINS!" % win_p.number if win_p != null else "WINNER!"
		_show_banner(label_str, TEXT_GOLD)
	else:
		_show_banner("FINISH!", TEXT_CORAL)

	Sfx.play_degree(4, 5, 0.16)


func _step_round_conclusion(delta: float) -> void:
	_runout_elapsed += delta

	if not _all_survivors_settled:
		# Keep scrolling forward while surviving runners finish clearing any obstacle
		# they're jumping over or next to, so nobody freezes inside or crashes into a box.
		_track_x += _speed * delta
		course.ensure_generated_until(_track_x + 1200.0)

		var all_clear: bool = true
		for p: Player in active_players:
			var lane: RunnerLane = _lanes.get(p.pid, null) as RunnerLane
			if lane == null:
				continue
			if bool(_alive.get(p.pid, false)):
				if not lane.step_victory_runout(delta, _track_x, _speed):
					all_clear = false
			else:
				lane.step_lane(delta, _track_x, 0.0, false)

		if all_clear or _runout_elapsed >= MAX_FINISH_RUNOUT_SEC:
			_all_survivors_settled = true
			for p: Player in active_players:
				if bool(_alive.get(p.pid, false)):
					var lane: RunnerLane = _lanes.get(p.pid, null) as RunnerLane
					if lane != null and not lane.is_victory:
						lane.trigger_victory()
		return

	# All survivors are safely on clear ground celebrating; hold briefly then show results.
	for pid_var: Variant in _lanes.keys():
		var lane: RunnerLane = _lanes[pid_var] as RunnerLane
		if lane != null:
			if lane.is_alive:
				lane.step_victory_runout(delta, _track_x, 0.0)
			else:
				lane.step_lane(delta, _track_x, 0.0, false)

	_finish_timer -= delta
	if _finish_timer <= 0.0:
		_emit_final_results()


func _emit_final_results() -> void:
	var active_pids: Array[int] = []
	for p: Player in active_players:
		active_pids.append(p.pid)
	var results: MinigameResults = build_results(active_pids, _elim_batches, _finish_elapsed, _finish_time_up)
	finish_round(results)


func _release_all_sustained_notes() -> void:
	var keys: Array = _sustained_notes.keys()
	for pid_var: Variant in keys:
		Sfx.note_off(int(pid_var))
	_sustained_notes.clear()


func _get_alive_count() -> int:
	var cnt: int = 0
	for v: Variant in _alive.values():
		if bool(v):
			cnt += 1
	return cnt


# ---------------------------------------------------------------------------
# Scene Tree & Compact HUD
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
	_split.setup_split_screen(active_players, RUNNER_LANE_SCENE, SplitScreen.Strategy.ROWS)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "RunnerHUD"
	_hud_layer.layer = 5
	add_child(_hud_layer)

	# Compact top-center pill so all rows remain visible edge-to-edge.
	var top_margin: MarginContainer = MarginContainer.new()
	top_margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_theme_constant_override("margin_top", 8)
	_hud_layer.add_child(top_margin)

	var top_center: CenterContainer = CenterContainer.new()
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_center)

	var pill_style: StyleBoxFlat = StyleBoxFlat.new()
	pill_style.bg_color = HUD_BG
	pill_style.border_color = HUD_BORDER
	pill_style.set_border_width_all(2)
	pill_style.set_corner_radius_all(12)
	pill_style.content_margin_left = 18
	pill_style.content_margin_right = 18
	pill_style.content_margin_top = 5
	pill_style.content_margin_bottom = 5

	var pill: PanelContainer = PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override("panel", pill_style)
	top_center.add_child(pill)

	_hud_status_label = Label.new()
	_hud_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_status_label.add_theme_font_override("font", FONT_BOLD)
	_hud_status_label.add_theme_font_size_override("font_size", 20)
	_hud_status_label.add_theme_color_override("font_color", TEXT_LIGHT)
	pill.add_child(_hud_status_label)

	# Center announcement banner (hidden until "LAST 3 LEFT!" or finish).
	var mid_center: CenterContainer = CenterContainer.new()
	mid_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(mid_center)

	var b_style: StyleBoxFlat = StyleBoxFlat.new()
	b_style.bg_color = Color(0.10, 0.11, 0.15, 0.90)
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
	_banner_label.add_theme_font_size_override("font_size", 42)
	_banner_label.add_theme_color_override("font_color", TEXT_GOLD)
	_banner_panel.add_child(_banner_label)


func _refresh_hud() -> void:
	if _hud_status_label == null:
		return
	var rem: float = maxf(0.0, _round_duration - _elapsed)
	var alive_count: int = _get_alive_count()
	var spd_mult: float = _speed / maxf(1.0, course.base_speed)
	var mode_tag: String = "RUNNER ROWS (PRACTICE · NO PTS)" if _is_practice else "RUNNER ROWS"
	_hud_status_label.text = "%s   ·   Alive: %d / %d   ·   Time: %.1fs   ·   Speed: %.2f×" % [
		mode_tag,
		alive_count,
		active_players.size(),
		rem,
		spd_mult,
	]


func _refresh_leftover() -> void:
	if _split == null:
		return
	var alive_count: int = _get_alive_count()
	var lines: PackedStringArray = PackedStringArray([
		"%d / %d Alive" % [alive_count, active_players.size()],
		"Tap = Low Jump · Hold = High Jump",
	])
	_split.set_leftover_info("RUNNER ROWS", lines)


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
