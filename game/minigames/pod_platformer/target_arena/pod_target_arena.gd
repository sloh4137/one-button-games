class_name PodTargetArena
extends Minigame
## Stage 6 — Lion Target Arena (G11).
##
## All full pods share one fixed wuxia courtyard arena and compete to break as
## many targets as they can (`n / 2` targets active at once). Partial pods sit
## out as spectators (`needs_full_pods = true`).
##
## Fixed 4-player pod roles:
##   1 = Left (hold), 2 = Right (hold), 3 = Jump, 4 = Aim/Shoot (hold to sweep ray, release to fire).
## Each pod starts with 3 circling swords (5s Qi recharge per sword); hitting
## another pod stuns it for 2s, enabling tactical jump-blocking!

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")
const FINISH_HOLD_SEC: float = 1.50
const TEXT_GOLD: Color = Color("#f2c94c")

var stage: PodTargetArenaStage = null

var _hud_layer: CanvasLayer = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null

var _round_concluding: bool = false
var _finish_timer: float = -1.0

## pod_id -> PodPlatformerBot
var _pod_bots: Dictionary = {}


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	var round_sec: float = float(options.get("round_seconds", PodPlatformerRules.DEFAULT_ROUND_SECONDS))
	if round_sec <= 0.0 and minigame_info != null and minigame_info.round_seconds > 0.0:
		round_sec = minigame_info.round_seconds
	if round_sec <= 0.0:
		round_sec = PodPlatformerRules.DEFAULT_ROUND_SECONDS
	var rng_seed: int = int(options.get("seed", 0))

	_round_concluding = false
	_finish_timer = -1.0
	_pod_bots.clear()

	_build_scene_tree()
	stage.setup_stage(active_players, round_sec, rng_seed)

	for rig: PodRig in stage.pods:
		var has_bot: bool = false
		for p: Player in rig.seat_players:
			if p != null and Players != null and Players.is_bot(p.pid):
				has_bot = true
				break
		if has_bot:
			var bot_seed: int = rng_seed * 41 + rig.pod_id * 97 + 13 if rng_seed != 0 else 0
			_pod_bots[rig.pod_id] = PodPlatformerBot.new(rig.pod_id, bot_seed)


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
	# Allow shell's per-player ready note feedback during Ready Check.
	return false


func get_player_ready_anchor(pid: int) -> Dictionary:
	if stage == null:
		return {}
	return stage.get_player_ready_anchor(pid)


func start() -> void:
	super.start()
	if _hud_layer != null:
		_hud_layer.visible = true
	if stage != null:
		stage.start_round()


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

	var broken: Array = events.get("targets_broken", []) as Array
	if not broken.is_empty():
		Sfx.play_degree(4, 5, 0.08)

	var stunned: Array = events.get("pods_stunned", []) as Array
	if not stunned.is_empty():
		Sfx.play_hit()

	if bool(events.get("time_up", false)):
		_begin_round_finish()


func bot_think(pid: int, delta: float) -> void:
	if not is_running or _round_concluding or stage == null:
		Players.set_bot_input(pid, false)
		return
	var rig: PodRig = stage.get_pod_for_pid(pid)
	if rig == null:
		Players.set_bot_input(pid, false)
		return
	var bot: PodPlatformerBot = _pod_bots.get(rig.pod_id, null) as PodPlatformerBot
	if bot == null:
		Players.set_bot_input(pid, false)
		return
	var p: Player = Players.get_player(pid)
	if p == null:
		Players.set_bot_input(pid, false)
		return
	var want_held: bool = bot.get_role_input(
		p.button_index,
		rig,
		stage.get_target_snapshot_for_bots(),
		stage.pods,
		stage.platforms,
		delta,
	)
	Players.set_bot_input(pid, want_held)


func _begin_round_finish() -> void:
	if _round_concluding:
		return
	_round_concluding = true
	is_running = false
	_finish_timer = FINISH_HOLD_SEC

	for p: Player in active_players:
		if Players.is_bot(p.pid):
			Players.set_bot_input(p.pid, false)

	_show_banner("TIME'S UP!", TEXT_GOLD, 1.40)
	Sfx.play_winner_jingle()


func _emit_final_results() -> void:
	var res: MinigameResults = stage.build_results() if stage != null else MinigameResults.new()
	finish_round(res)


func _build_scene_tree() -> void:
	for child: Node in get_children():
		child.queue_free()

	var stage_layer: CanvasLayer = CanvasLayer.new()
	stage_layer.name = "StageLayer"
	stage_layer.layer = 0
	add_child(stage_layer)

	stage = PodTargetArenaStage.new()
	stage.name = "PodTargetArenaStage"
	stage_layer.add_child(stage)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "PodTargetArenaHUD"
	_hud_layer.layer = 5
	add_child(_hud_layer)

	var mid_center: CenterContainer = CenterContainer.new()
	mid_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(mid_center)

	var b_style: StyleBoxFlat = StyleBoxFlat.new()
	b_style.bg_color = Color(0.10, 0.11, 0.16, 0.92)
	b_style.border_color = TEXT_GOLD
	b_style.set_border_width_all(4)
	b_style.set_corner_radius_all(18)
	b_style.content_margin_left = 34
	b_style.content_margin_right = 34
	b_style.content_margin_top = 16
	b_style.content_margin_bottom = 16

	_banner_panel = PanelContainer.new()
	_banner_panel.visible = false
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.add_theme_stylebox_override("panel", b_style)
	mid_center.add_child(_banner_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_override("font", FONT_BOLD)
	_banner_label.add_theme_font_size_override("font_size", 46)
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
