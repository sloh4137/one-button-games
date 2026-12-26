class_name CuttingLogs
extends Minigame
## Rhythm: Cutting Logs — Story #2 (game-plan Section 6b & Milestone G8).
##
## - Layout: SplitScreen pod sub-windows (one rectangle per active pod).
##   Inside each pod rectangle, each joined player owns their own horizontal lane,
##   and one NPC thrower on the right tosses player-colored logs (and distinct bombs)
##   along player-colored parabolic arcs into each player's chopping zone.
## - Shared seed: every pod receives the exact same 4/4 RhythmChart and patterns
##   (ALL, 1 2 3 4, 4 3 2 1, 1 1 3 3, 3 3 1 1, 1 3 1 3, 3 1 3 1), waiting 8 beats
##   before throwing the first log.
## - Music-adaptable: driven in BEATS by RhythmClock + RhythmTrack (works with
##   synthesized scale ticks today and syncs automatically to any music AudioStream
##   + BPM attached later in G16).
## - Scoring: individual points (PERFECT +3, GOOD +2, BAD +1, MISS 0, BOMB -1).

const POD_SCENE: PackedScene = preload("res://minigames/rhythm/cutting_logs/cutting_logs_pod.tscn")
const DEFAULT_TRACK: RhythmTrack = preload("res://minigames/rhythm/cutting_logs/default_track.tres")
const TEX_CENTER_ART: Texture2D = preload("res://art/ui/cutting_logs_center_art.png")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const DEFAULT_ROUND_SECONDS: float = 54.0
const DEFAULT_BPM: float = 180.0
const POD_WORLD_HEIGHT: float = 450.0
const FINISH_HOLD_SEC: float = 1.15

const TEXT_GOLD: Color = Color("#f2c94c")
const TEXT_GREEN: Color = Color("#6be072")

var track: RhythmTrack = null
var chart: RhythmChart = null
var clock: RhythmClock = null

var _split: SplitScreen = null
var _hud_layer: CanvasLayer = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null

var _round_duration: float = DEFAULT_ROUND_SECONDS
var _is_practice: bool = false
var _round_concluding: bool = false
var _finish_timer: float = -1.0

## pod_id -> CuttingLogsPod
var _pods: Dictionary = {}
## pid -> CuttingLogsPod
var _pid_to_pod: Dictionary = {}
## pid -> RhythmBot
var _bots: Dictionary = {}


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	_is_practice = bool(options.get("practice", false))
	var default_secs: float = minigame_info.round_seconds if (minigame_info != null and minigame_info.round_seconds > 0.0) else DEFAULT_ROUND_SECONDS
	_round_duration = maxf(14.0, float(options.get("round_seconds", default_secs)))

	# Music-adaptable track: load `default_track.tres` (or an override via options["track"]),
	# and allow quick BPM overrides via options["bpm"] (e.g. in info.tres default_options).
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
	var travel_beats: float = float(options.get("travel_beats", RhythmChart.DEFAULT_TRAVEL_BEATS))
	chart = RhythmChart.generate_cutting_logs_chart(chart_seed, total_beats, track.count_in_beats, travel_beats)

	_round_concluding = false
	_finish_timer = -1.0
	_pods.clear()
	_pid_to_pod.clear()
	_bots.clear()

	_build_scene_tree()

	for pod_var: Variant in _split.get_all_pod_nodes().keys():
		var pod_id: int = int(pod_var)
		var pod_node: CuttingLogsPod = _split.get_pod_node(pod_id) as CuttingLogsPod
		if pod_node != null:
			pod_node.configure_chart(chart)
			_pods[pod_id] = pod_node

	for p: Player in active_players:
		var pod_node: CuttingLogsPod = _pods.get(p.pod_id, null) as CuttingLogsPod
		if pod_node != null:
			_pid_to_pod[p.pid] = pod_node
		if Players.is_bot(p.pid):
			var bot_seed: int = chart.chart_seed * 37 + p.pid * 89 + 17 if chart_seed != 0 else 0
			_bots[p.pid] = RhythmBot.new(p.pid, p.button_index, bot_seed)

	_refresh_leftover()


func enter_ready_mode() -> void:
	super.enter_ready_mode()
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)
	for pod_var: Variant in _pods.values():
		var pod: CuttingLogsPod = pod_var as CuttingLogsPod
		if pod != null:
			pod.set_ready_practice(true)
	if _hud_layer != null:
		_hud_layer.visible = false


func exit_ready_mode() -> void:
	super.exit_ready_mode()
	for pod_var: Variant in _pods.values():
		var pod: CuttingLogsPod = pod_var as CuttingLogsPod
		if pod != null:
			pod.set_ready_practice(false)
	if _hud_layer != null:
		_hud_layer.visible = true


func handles_ready_audio() -> bool:
	# Let MinigameShell play each player's musical note during the Ready Check;
	# live rhythm gameplay keeps button hits silent so notes never clash with the beat.
	return false


func get_player_ready_anchor(pid: int) -> Dictionary:
	if _split == null:
		return {}
	var pod: CuttingLogsPod = _pid_to_pod.get(pid, null) as CuttingLogsPod
	if pod == null:
		return {}
	var pod_rect: Rect2 = _split.get_cell_screen_rect(pid)
	if pod_rect.size.x <= 1.0 or pod_rect.size.y <= 1.0:
		return {}
	var world_anchor: Dictionary = pod.get_player_ready_anchor_world(pid)
	if world_anchor.is_empty():
		return {}

	var center_screen: Vector2 = _split.world_to_screen(pid, world_anchor["center"] as Vector2)
	var scale_px: float = _split.get_world_scale_to_screen(pid)
	var side: float = float(world_anchor["size"]) * scale_px
	var tl: Vector2 = _split.world_to_screen(pid, world_anchor["lane_top_left"] as Vector2)
	var br: Vector2 = _split.world_to_screen(pid, world_anchor["lane_bottom_right"] as Vector2)
	var lane_bounds: Rect2 = Rect2(tl, br - tl).intersection(pod_rect)
	if lane_bounds.size.x <= 1.0 or lane_bounds.size.y <= 1.0:
		lane_bounds = pod_rect

	return {
		"center": center_screen,
		"size": side,
		"bounds": lane_bounds,
	}


func start() -> void:
	super.start()
	if _hud_layer != null:
		_hud_layer.visible = true
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)

	for pod_var: Variant in _pods.values():
		var pod: CuttingLogsPod = pod_var as CuttingLogsPod
		if pod != null:
			pod.start_round()

	clock.start_clock(track, _round_duration)


func _exit_tree() -> void:
	if clock != null:
		clock.stop_clock()
	if Players != null and Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.disconnect(_on_player_pressed)


func _physics_process(delta: float) -> void:
	if _round_concluding:
		for pod_var: Variant in _pods.values():
			var pod: CuttingLogsPod = pod_var as CuttingLogsPod
			if pod != null:
				pod.step_pod(delta, clock.current_sec, clock.current_beat, 0.0, track)
		_finish_timer -= delta
		if _finish_timer <= 0.0:
			_emit_final_results()
		return

	if is_in_ready_mode:
		for pod_var: Variant in _pods.values():
			var pod: CuttingLogsPod = pod_var as CuttingLogsPod
			if pod != null:
				pod.step_pod(delta, 0.0, 0.0, 0.0, track)
		return

	if not is_running:
		return

	clock.step(delta)
	var cur_sec: float = clock.current_sec
	var cur_beat: float = clock.current_beat
	var phase: float = clock.get_beat_phase()

	for pod_var: Variant in _pods.values():
		var pod: CuttingLogsPod = pod_var as CuttingLogsPod
		if pod != null:
			pod.step_pod(delta, cur_sec, cur_beat, phase, track)

	# Finish cleanly once all scheduled notes have passed their late window (or clock ends).
	var chart_done_sec: float = track.beat_to_sec(chart.last_hit_beat) + RhythmJudge.BAD_WINDOW_SEC + 0.65
	if clock.is_finished or cur_sec >= chart_done_sec:
		_begin_round_finish()


func bot_think(pid: int, delta: float) -> void:
	if not is_running or _round_concluding or clock == null or chart == null or track == null:
		Players.set_bot_input(pid, false)
		return
	var bot: RhythmBot = _bots.get(pid, null) as RhythmBot
	var pod: CuttingLogsPod = _pid_to_pod.get(pid, null) as CuttingLogsPod
	if bot == null or pod == null:
		Players.set_bot_input(pid, false)
		return
	var lane_notes: Array = chart.get_lane_notes(bot.lane_index)
	var want_held: bool = bot.decide_held(clock.current_sec, lane_notes, pod.get_resolved_map(pid), track, delta)
	Players.set_bot_input(pid, want_held)


# ---------------------------------------------------------------------------
# Pure Placement Builder (unit-tested in G8)
# ---------------------------------------------------------------------------

## Ranks individual players by score descending; equal scores tie for the same rank.
## `player_stats`: Array of { "pid": int, "score": int, "perfects": int, "goods": int, "bomb_hits": int }.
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
		var bombs: int = int(st.get("bomb_hits", 0))
		var detail: String = "%d pts · %dP" % [score, perf]
		if bombs > 0:
			detail += " · %d💣" % bombs
		results.set_placement(pid, current_rank, detail)

	var top_score: int = int(sorted[0].get("score", 0))
	var winners: int = 0
	for st: Dictionary in sorted:
		if int(st.get("score", 0)) == top_score:
			winners += 1
	if winners > 1:
		results.summary = "%d players tied for 1st with %d pts!" % [winners, top_score]
	else:
		results.summary = "Top score: %d pts!" % top_score
	return results


# ---------------------------------------------------------------------------
# Input & Finish Flow
# ---------------------------------------------------------------------------

func _on_player_pressed(pid: int) -> void:
	if (not is_running and not is_in_ready_mode) or _round_concluding:
		return
	var pod: CuttingLogsPod = _pid_to_pod.get(pid, null) as CuttingLogsPod
	if pod == null:
		return
	var cur_sec: float = clock.current_sec if clock != null else 0.0
	pod.handle_player_press(pid, cur_sec, track)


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

	for pod_var: Variant in _pods.values():
		var pod: CuttingLogsPod = pod_var as CuttingLogsPod
		if pod != null:
			pod.trigger_finish()

	_show_banner("FINISH!", TEXT_GOLD)
	Sfx.play_degree(4, 5, 0.16)


func _emit_final_results() -> void:
	var stats: Array[Dictionary] = []
	for p: Player in active_players:
		var pod: CuttingLogsPod = _pid_to_pod.get(p.pid, null) as CuttingLogsPod
		var ls: CuttingLogsPod.LaneState = pod.get_lane_state(p.pid) if pod != null else null
		stats.append({
			"pid": p.pid,
			"score": ls.score if ls != null else 0,
			"perfects": ls.perfects if ls != null else 0,
			"goods": ls.goods if ls != null else 0,
			"bomb_hits": ls.bomb_hits if ls != null else 0,
		})
	var results: MinigameResults = build_results(stats)
	finish_round(results)


# ---------------------------------------------------------------------------
# Scene Tree & Compact HUD
# ---------------------------------------------------------------------------

func _build_scene_tree() -> void:
	for child: Node in get_children():
		child.queue_free()

	clock = RhythmClock.new()
	clock.name = "RhythmClock"
	add_child(clock)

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
	_split.setup_pod_split_screen(active_players, POD_SCENE, POD_WORLD_HEIGHT, false, true)
	_split.set_leftover_texture(TEX_CENTER_ART)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "CuttingLogsHUD"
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


func _refresh_leftover() -> void:
	if _split == null:
		return
	var title_tag: String = "CUTTING LOGS (PRACTICE)" if _is_practice else "CUTTING LOGS"
	var bpm_val: int = roundi(track.bpm if track != null else DEFAULT_BPM)
	var lines: PackedStringArray = PackedStringArray([
		"%d BPM · Slice Logs on the Beat!" % bpm_val,
		"Avoid Bombs (-1 pt)",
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
	_banner_tween.tween_interval(1.4)
	_banner_tween.tween_property(_banner_panel, "modulate:a", 0.0, 0.45)
	_banner_tween.tween_callback(func() -> void:
		if _banner_panel != null:
			_banner_panel.visible = false
	)
