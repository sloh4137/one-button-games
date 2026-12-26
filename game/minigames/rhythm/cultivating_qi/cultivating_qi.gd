class_name CultivatingQi
extends Minigame
## Rhythm: Cultivating Qi — Story #4 (game-plan Section 6b & Milestone G8).
##
## - Layout: One giant shared screen (1920x1080) with every active player seated
##   on their own individual meditation mat overlooking a central stage.
## - Mechanic: Tap-only converging circles shrink inward toward each player's
##   center target ring on a 4/4 measure-aligned beat (waits 8 beats before starting).
## - Feedback: Orbiting Qi swirls on Good/Perfect, grimace overlay on Bad/Miss,
##   and floating "PERFECT" / "GOOD" / "BAD" / "MISS" labels over heads.
## - Scoring: Individual cumulative timing score (PERFECT +3, GOOD +2, BAD +1, MISS 0).
## - Audio: Ready Check keeps player musical notes (`handles_ready_audio() -> false`),
##   while live rhythm gameplay keeps button taps silent so the beat stays pure.

const DEFAULT_TRACK: RhythmTrack = preload("res://minigames/rhythm/cultivating_qi/default_track.tres")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const DEFAULT_ROUND_SECONDS: float = 45.0
const DEFAULT_BPM: float = 100.0
const DEFAULT_TRAVEL_BEATS: float = 4.0
const FINISH_HOLD_SEC: float = 1.15

const TEXT_GOLD: Color = Color("#f2c94c")

var track: RhythmTrack = null
var chart: RhythmChart = null
var clock: RhythmClock = null
var stage: CultivatingQiStage = null

var _hud_layer: CanvasLayer = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null

var _round_duration: float = DEFAULT_ROUND_SECONDS
var _is_practice: bool = false
var _round_concluding: bool = false
var _finish_timer: float = -1.0

## pid -> RhythmBot
var _bots: Dictionary = {}


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	_is_practice = bool(options.get("practice", false))
	var default_secs: float = minigame_info.round_seconds if (minigame_info != null and minigame_info.round_seconds > 0.0) else DEFAULT_ROUND_SECONDS
	_round_duration = maxf(14.0, float(options.get("round_seconds", default_secs)))

	var opt_track: Variant = options.get("track", null)
	if opt_track is RhythmTrack:
		track = (opt_track as RhythmTrack).duplicate(true) as RhythmTrack
	elif DEFAULT_TRACK != null:
		track = DEFAULT_TRACK.duplicate(true) as RhythmTrack
	else:
		track = RhythmTrack.create_default(DEFAULT_BPM, 4, RhythmChart.DEFAULT_WAIT_BEATS)
	if options.has("bpm"):
		track.bpm = clampf(float(options["bpm"]), 40.0, 300.0)

	var total_beats: float = track.compute_total_beats(_round_duration)
	var chart_seed: int = int(options.get("seed", 0))
	var travel_beats: float = float(options.get("travel_beats", DEFAULT_TRAVEL_BEATS))
	chart = RhythmChart.generate_cultivating_qi_chart(chart_seed, total_beats, track.count_in_beats, travel_beats)

	_round_concluding = false
	_finish_timer = -1.0
	_bots.clear()

	_build_scene_tree()
	stage.setup_stage(active_players)
	stage.configure_chart(chart)

	for p: Player in active_players:
		if Players.is_bot(p.pid):
			var bot_seed: int = chart.chart_seed * 41 + p.pid * 73 + 29 if chart_seed != 0 else 0
			_bots[p.pid] = RhythmBot.new(p.pid, 0, bot_seed)


func enter_ready_mode() -> void:
	super.enter_ready_mode()
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)
	if stage != null:
		stage.set_ready_practice(true)
	if _hud_layer != null:
		_hud_layer.visible = false


func exit_ready_mode() -> void:
	super.exit_ready_mode()
	if stage != null:
		stage.set_ready_practice(false)
	if _hud_layer != null:
		_hud_layer.visible = true


func handles_ready_audio() -> bool:
	# Keep per-player musical notes during Ready Check, silent during live gameplay.
	return false


func get_player_ready_anchor(pid: int) -> Dictionary:
	if stage == null:
		return {}
	return stage.get_player_ready_anchor(pid)


func start() -> void:
	super.start()
	if _hud_layer != null:
		_hud_layer.visible = true
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)
	if stage != null:
		stage.start_round()
	clock.start_clock(track, _round_duration)


func _exit_tree() -> void:
	if clock != null:
		clock.stop_clock()
	if Players != null and Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.disconnect(_on_player_pressed)


func _physics_process(delta: float) -> void:
	if _round_concluding:
		if stage != null:
			stage.step_stage(delta, clock.current_sec, clock.current_beat, 0.0, track)
		_finish_timer -= delta
		if _finish_timer <= 0.0:
			_emit_final_results()
		return

	if is_in_ready_mode:
		if stage != null:
			stage.step_stage(delta, 0.0, 0.0, 0.0, track)
		return

	if not is_running:
		return

	clock.step(delta)
	if stage != null:
		stage.step_stage(delta, clock.current_sec, clock.current_beat, clock.get_beat_phase(), track)

	var chart_done_sec: float = track.beat_to_sec(chart.last_hit_beat) + RhythmJudge.BAD_WINDOW_SEC + 0.65
	if clock.is_finished or clock.current_sec >= chart_done_sec:
		_begin_round_finish()


func bot_think(pid: int, delta: float) -> void:
	if not is_running or _round_concluding or clock == null or chart == null or track == null or stage == null:
		Players.set_bot_input(pid, false)
		return
	var bot: RhythmBot = _bots.get(pid, null) as RhythmBot
	if bot == null:
		Players.set_bot_input(pid, false)
		return
	var shared_notes: Array = chart.get_lane_notes(0)
	var want_held: bool = bot.decide_held(clock.current_sec, shared_notes, stage.get_resolved_map(pid), track, delta)
	Players.set_bot_input(pid, want_held)


## Ranks individual players by score descending; equal scores tie cleanly.
static func build_results(player_stats: Array[Dictionary]) -> MinigameResults:
	var results: MinigameResults = MinigameResults.new()
	results.is_team_game = false
	if player_stats.is_empty():
		return results

	var sorted: Array[Dictionary] = player_stats.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: int = int(a.get("score", 0))
		var sb: int = int(b.get("score", 0))
		if sa != sb:
			return sa > sb
		return int(a.get("pid", 0)) < int(b.get("pid", 0))
	)

	var current_rank: int = 1
	for i: int in range(sorted.size()):
		var st: Dictionary = sorted[i]
		var score: int = int(st.get("score", 0))
		if i > 0 and score < int(sorted[i - 1].get("score", 0)):
			current_rank = i + 1
		var pid: int = int(st.get("pid", -1))
		var perf: int = int(st.get("perfects", 0))
		var goods: int = int(st.get("goods", 0))
		var detail: String = "%d pts · %dP %dG" % [score, perf, goods]
		results.set_placement(pid, current_rank, detail)

	var top_score: int = int(sorted[0].get("score", 0))
	var winners: int = 0
	for st: Dictionary in sorted:
		if int(st.get("score", 0)) == top_score:
			winners += 1
	if winners > 1:
		results.summary = "%d cultivators tied for 1st with %d pts!" % [winners, top_score]
	else:
		results.summary = "Peak Qi: %d pts!" % top_score
	return results


func _on_player_pressed(pid: int) -> void:
	if (not is_running and not is_in_ready_mode) or _round_concluding or stage == null:
		return
	var cur_sec: float = clock.current_sec if clock != null else 0.0
	stage.handle_player_press(pid, cur_sec, track)


func _begin_round_finish() -> void:
	if _round_concluding:
		return
	_round_concluding = true
	is_running = false
	_finish_timer = FINISH_HOLD_SEC
	if clock != null:
		clock.stop_clock()

	for pid_var: Variant in _bots.keys():
		Players.set_bot_input(int(pid_var), false)

	if stage != null:
		stage.trigger_finish()

	_show_banner("ENLIGHTENMENT!", TEXT_GOLD)
	Sfx.play_degree(4, 5, 0.16)


func _emit_final_results() -> void:
	var stats: Array[Dictionary] = []
	for p: Player in active_players:
		var s: CultivatingQiStage.SeatState = stage.get_seat_state(p.pid) if stage != null else null
		stats.append({
			"pid": p.pid,
			"score": s.score if s != null else 0,
			"perfects": s.perfects if s != null else 0,
			"goods": s.goods if s != null else 0,
		})
	finish_round(build_results(stats))


func _build_scene_tree() -> void:
	for child: Node in get_children():
		child.queue_free()

	clock = RhythmClock.new()
	clock.name = "RhythmClock"
	add_child(clock)

	var stage_layer: CanvasLayer = CanvasLayer.new()
	stage_layer.name = "StageLayer"
	stage_layer.layer = 0
	add_child(stage_layer)

	stage = CultivatingQiStage.new()
	stage.name = "CultivatingQiStage"
	stage_layer.add_child(stage)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "CultivatingQiHUD"
	_hud_layer.layer = 5
	add_child(_hud_layer)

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
	_banner_tween.tween_interval(1.4)
	_banner_tween.tween_property(_banner_panel, "modulate:a", 0.0, 0.45)
	_banner_tween.tween_callback(func() -> void:
		if _banner_panel != null:
			_banner_panel.visible = false
	)
