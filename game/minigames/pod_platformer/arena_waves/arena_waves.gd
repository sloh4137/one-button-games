class_name ArenaWaves
extends Minigame
## Stage 7 — Pill-Refining Platform Waves (G12a).
##
## All full pods defend the Instructor refining the Purifying Pill in the middle
## of the arena while competing for the most monster kills!
##   - 12 surrounding herbs fly one-by-one into the cauldron as the 60s countdown.
##   - Waves of monsters teleport in from 12 side portals (1s portal -> wink-in):
##     slow jumping ground monsters & rarer fast flying monsters on pre-set paths.
##   - After 60 seconds, enemies stop appearing; when the last monster falls,
##     everyone stops moving and the Purifying Pill Success animation plays!

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")
const TEXT_GOLD: Color = Color("#f2c94c")
const TEXT_JADE: Color = Color("#4fd1a5")
const TEXT_PURPLE: Color = Color("#d291ff")
const TEXT_CORAL: Color = Color("#e0533c")

var stage: ArenaWavesStage = null

var _hud_layer: CanvasLayer = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null

var _pill_celebrating: bool = false
var _defeat_ending: bool = false
var _pod_bots: Dictionary = {}


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	var spawn_sec: float = float(options.get("round_seconds", ArenaWavesRules.DEFAULT_SPAWN_DURATION_SEC))
	if spawn_sec <= 0.0 and minigame_info != null and minigame_info.round_seconds > 0.0:
		spawn_sec = minigame_info.round_seconds
	if spawn_sec <= 0.0:
		spawn_sec = ArenaWavesRules.DEFAULT_SPAWN_DURATION_SEC
	var rng_seed: int = int(options.get("seed", 0))

	_pill_celebrating = false
	_defeat_ending = false
	_pod_bots.clear()

	_build_scene_tree()
	stage.setup_stage(active_players, spawn_sec, rng_seed)

	for rig: PodRig in stage.pods:
		var has_bot: bool = false
		for p: Player in rig.seat_players:
			if p != null and Players != null and Players.is_bot(p.pid):
				has_bot = true
				break
		if has_bot:
			var bot_seed: int = rng_seed * 47 + rig.pod_id * 101 + 19 if rng_seed != 0 else 0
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
	_show_banner("DEFEND THE INSTRUCTOR!", TEXT_JADE, 1.35)


func _physics_process(delta: float) -> void:
	if _pill_celebrating:
		if stage != null and stage.step_pill_success(delta):
			_emit_final_results()
		return
	if _defeat_ending:
		if stage != null and stage.step_defeat(delta):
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

	var wave_num: int = int(events.get("wave_started", 0))
	if wave_num > 1:
		_show_banner("WAVE %d!" % wave_num, TEXT_PURPLE, 1.05)

	if bool(events.get("herb_dropped", false)):
		Sfx.play_degree(2, 5, 0.07)

	var kills: Array = events.get("kills", []) as Array
	if not kills.is_empty():
		Sfx.play_degree(4, 5, 0.06)

	var hearts_lost: int = int(events.get("hearts_lost", 0))
	if bool(events.get("instructor_defeated", false)):
		_begin_defeat()
		return
	if hearts_lost > 0:
		Sfx.play_hit()
		var rem_hearts: int = int(events.get("instructor_hearts", 0))
		var h_noun: String = "HEART" if rem_hearts == 1 else "HEARTS"
		_show_banner("INSTRUCTOR HIT! %d %s LEFT!" % [rem_hearts, h_noun], TEXT_CORAL, 1.25)

	if bool(events.get("spawning_just_stopped", false)) and not bool(events.get("all_cleared", false)):
		_show_banner("FINAL HERB IN — CLEAR THE LAST MONSTERS!", TEXT_GOLD, 1.65)
		Sfx.play_degree(4, 5, 0.14)

	if bool(events.get("all_cleared", false)):
		_begin_pill_success()


func bot_think(pid: int, delta: float) -> void:
	if not is_running or _pill_celebrating or _defeat_ending or stage == null:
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
		stage.get_enemy_snapshot_for_bots(),
		stage.pods,
		stage.platforms,
		delta,
	)
	Players.set_bot_input(pid, want_held)


func _begin_pill_success() -> void:
	if _pill_celebrating or _defeat_ending:
		return
	_pill_celebrating = true
	is_running = false

	for p: Player in active_players:
		if Players.is_bot(p.pid):
			Players.set_bot_input(p.pid, false)

	if stage != null:
		stage.start_pill_success_animation()
	_show_banner("PURIFYING PILL COMPLETE!", TEXT_GOLD, 2.25)
	Sfx.play_winner_jingle()


func _begin_defeat() -> void:
	if _defeat_ending or _pill_celebrating:
		return
	_defeat_ending = true
	is_running = false

	for p: Player in active_players:
		if Players.is_bot(p.pid):
			Players.set_bot_input(p.pid, false)

	if stage != null:
		stage.start_defeat_animation()
	_show_banner("ALL 3 HEARTS LOST — EVERYONE LOSES!", TEXT_CORAL, 1.75)
	Sfx.play_monster_roar()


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

	stage = ArenaWavesStage.new()
	stage.name = "ArenaWavesStage"
	stage_layer.add_child(stage)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "ArenaWavesHUD"
	_hud_layer.layer = 5
	add_child(_hud_layer)

	var top_margin: MarginContainer = MarginContainer.new()
	top_margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_theme_constant_override("margin_top", 92)
	_hud_layer.add_child(top_margin)

	var center: CenterContainer = CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(center)

	var b_style: StyleBoxFlat = StyleBoxFlat.new()
	b_style.bg_color = Color(0.10, 0.12, 0.16, 0.90)
	b_style.border_color = TEXT_GOLD
	b_style.set_border_width_all(3)
	b_style.set_corner_radius_all(16)
	b_style.content_margin_left = 30
	b_style.content_margin_right = 30
	b_style.content_margin_top = 12
	b_style.content_margin_bottom = 12

	_banner_panel = PanelContainer.new()
	_banner_panel.visible = false
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.add_theme_stylebox_override("panel", b_style)
	center.add_child(_banner_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_override("font", FONT_BOLD)
	_banner_label.add_theme_font_size_override("font_size", 36)
	_banner_label.add_theme_color_override("font_color", TEXT_GOLD)
	_banner_panel.add_child(_banner_label)


func _show_banner(text: String, accent: Color, hold_sec: float = 1.25) -> void:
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
	_banner_tween.tween_property(_banner_panel, "modulate:a", 0.0, 0.38)
	_banner_tween.tween_callback(func() -> void:
		if _banner_panel != null:
			_banner_panel.visible = false
	)
