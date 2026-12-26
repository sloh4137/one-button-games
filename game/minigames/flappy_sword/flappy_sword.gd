class_name FlappySword
extends Minigame
## Flappy Sword Flying — Story #5 (game-plan Section 6d & Milestone G10).
##
## - Layout: Dedicated top scenery strip (where the giant monster peeks, roars,
##   and stays onscreen during Act 2) above 2 bordered flight tiers for 2-8 pods
##   (or 1 bordered tier when only 1 pod joins), sharing identical wall generation.
## - Fairness: Pod-grouped X columns randomized within each half, generous right-side
##   lookahead, and strict course-distance scoring (`scroll_x + player_x`) so players
##   closest to incoming walls are never disadvantaged.
## - Controls: Jetpack hold-to-rise, release-to-descend; hitting any wall eliminates you.
## - Story Bridge: Reaching the finish arrives at the cache of Chinese lion dance
##   vehicles and sets `results.stage_cleared = (finisher_count > 0)` for Story Mode.

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")
const FINISH_HOLD_SEC: float = 1.45

const TEXT_GOLD: Color = Color("#f2c94c")
const TEXT_PURPLE: Color = Color("#d291ff")
const TEXT_CORAL: Color = Color("#ff6b57")

var course: FlappyRules.CourseData = null
var stage: FlappySwordStage = null
var slot_assignment: Dictionary = {}

var _hud_layer: CanvasLayer = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null

var _is_practice: bool = false
var _round_concluding: bool = false
var _finish_timer: float = -1.0

## pid -> FlappyBot
var _bots: Dictionary = {}


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	_is_practice = bool(options.get("practice", false))
	var course_seed: int = int(options.get("seed", 0))
	var pod_order_seed: int = int(options.get("pod_order_seed", course_seed))

	course = FlappyRules.generate_course(course_seed, _is_practice)
	slot_assignment = FlappyRules.assign_tier_slots(active_players, pod_order_seed)

	_round_concluding = false
	_finish_timer = -1.0
	_bots.clear()

	_build_scene_tree()
	stage.setup_stage(active_players, course, slot_assignment)

	for p: Player in active_players:
		if Players.is_bot(p.pid):
			var bot_seed: int = course.course_seed * 37 + p.pid * 89 + 17 if course_seed != 0 else 0
			_bots[p.pid] = FlappyBot.new(p.pid, bot_seed)


func enter_ready_mode() -> void:
	super.enter_ready_mode()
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
	# Keep per-player musical notes during Ready Check.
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


func _exit_tree() -> void:
	if Players != null and Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.disconnect(_on_player_pressed)


func _physics_process(delta: float) -> void:
	if _round_concluding:
		if stage != null:
			stage.step_post_finish(delta)
		_finish_timer -= delta
		if _finish_timer <= 0.0:
			_emit_final_results()
		return

	var held_map: Dictionary = {}
	for p: Player in active_players:
		held_map[p.pid] = Players.is_held(p.pid)

	if is_in_ready_mode:
		if stage != null:
			stage.step_ready_practice(delta, held_map)
		return

	if not is_running or stage == null:
		return

	var events: Dictionary = stage.step_live(delta, held_map)
	if bool(events.get("roar_started", false)):
		Sfx.play_monster_roar()
		_show_banner("WATCH OUT! DODGE THE PURPLE QI!", TEXT_PURPLE, 1.55)

	var elim_pids: Array = events.get("eliminated_pids", []) as Array
	if not elim_pids.is_empty():
		Sfx.play_hit()

	var fin_pids: Array = events.get("finished_pids", []) as Array
	if not fin_pids.is_empty():
		var first_fin: int = int(fin_pids[0])
		Sfx.play_note(first_fin)
		if stage.count_finishers() == fin_pids.size():
			_show_banner("REACHED THE END!", TEXT_GOLD, 1.4)

	# End round once every active player has either reached the Lion Cache or been eliminated.
	if stage.count_alive_flying() == 0:
		_begin_round_finish()


func bot_think(pid: int, delta: float) -> void:
	if not is_running or _round_concluding or stage == null or course == null:
		Players.set_bot_input(pid, false)
		return
	var r: FlappySwordStage.RiderState = stage.get_rider(pid)
	if r == null or not r.alive or r.finished:
		Players.set_bot_input(pid, false)
		return
	var bot: FlappyBot = _bots.get(pid, null) as FlappyBot
	if bot == null:
		Players.set_bot_input(pid, false)
		return
	var want_held: bool = bot.decide_held(r.x, r.y_norm, r.vy_norm, stage.world_scroll_x, course.walls, delta)
	Players.set_bot_input(pid, want_held)


func _on_player_pressed(pid: int) -> void:
	if not is_running or _round_concluding or stage == null:
		return
	var r: FlappySwordStage.RiderState = stage.get_rider(pid)
	if r != null and r.alive and not r.finished:
		# Subtle in-key musical pulse when igniting sword thrust (voice-limited in Sfx)
		Sfx.play_note(pid)


func _begin_round_finish() -> void:
	if _round_concluding:
		return
	_round_concluding = true
	is_running = false
	_finish_timer = FINISH_HOLD_SEC

	for pid_var: Variant in _bots.keys():
		Players.set_bot_input(int(pid_var), false)

	var finishers: int = stage.count_finishers() if stage != null else 0
	if finishers > 0:
		_show_banner("MADE IT TO THE END!", TEXT_GOLD, 1.45)
		Sfx.play_winner_jingle()
	else:
		_show_banner("ALL CULTIVATORS FELL!", TEXT_CORAL, 1.45)
		Sfx.play_hit()


func _emit_final_results() -> void:
	var pids: Array[int] = []
	for p: Player in active_players:
		pids.append(p.pid)
	var stats: Dictionary = stage.build_stats_dict() if stage != null else {}
	var total_walls: int = course.walls.size() if course != null else 0
	var finish_x: float = course.finish_world_x if course != null else 1.0
	finish_round(FlappyRules.build_results(pids, stats, total_walls, finish_x))


func _build_scene_tree() -> void:
	for child: Node in get_children():
		child.queue_free()

	var stage_layer: CanvasLayer = CanvasLayer.new()
	stage_layer.name = "StageLayer"
	stage_layer.layer = 0
	add_child(stage_layer)

	stage = FlappySwordStage.new()
	stage.name = "FlappySwordStage"
	stage_layer.add_child(stage)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "FlappySwordHUD"
	_hud_layer.layer = 5
	add_child(_hud_layer)

	var mid_center: CenterContainer = CenterContainer.new()
	mid_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(mid_center)

	var b_style: StyleBoxFlat = StyleBoxFlat.new()
	b_style.bg_color = Color(0.10, 0.08, 0.16, 0.90)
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
	_banner_label.add_theme_font_size_override("font_size", 38)
	_banner_label.add_theme_color_override("font_color", TEXT_GOLD)
	_banner_panel.add_child(_banner_label)


func _show_banner(text: String, accent: Color, hold_sec: float = 1.35) -> void:
	if _banner_panel == null or _banner_label == null:
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", accent)
	var style: StyleBoxFlat = _banner_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if style != null:
		style.border_color = accent
	_banner_panel.visible = true
	_banner_panel.modulate.a = 1.0
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_interval(hold_sec)
	_banner_tween.tween_property(_banner_panel, "modulate:a", 0.0, 0.40)
	_banner_tween.tween_callback(func() -> void:
		if _banner_panel != null:
			_banner_panel.visible = false
	)
