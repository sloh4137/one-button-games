class_name ArenaBoss
extends Minigame
## Stage 8 — Giant Monster Boss Fight (G12b).
##
## All full 4-player pods team up on a 3x3 platform grid to purify the giant monster!
##   - Dodge 1.5s telegraphed Row & Column Qi waves and shoot homing minions (# pods / 2).
##   - Every pod has 3 hearts; at 0 hearts they become musical ghosts (translucent grounded
##     lion + hovering ghost characters who emit notes & music-note dialogue boxes).
##   - Shoot escalating moving Qi Nodes (drifting -> 2-hit armored -> healing 2-hit armored)
##     to trigger the Purifying Pill Clash where living players mash buttons to shoot music
##     notes into the pill (80% fail -> 95% fail -> 100% purify!).
##   - Rare Golden Revival Lotus spawns every 30s for 5s in Phases 2 & 3 to revive 1 ghost pod.

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")
const TEXT_GOLD: Color = Color("#f2c94c")
const TEXT_JADE: Color = Color("#4fd1a5")
const TEXT_PURPLE: Color = Color("#d291ff")
const TEXT_CORAL: Color = Color("#e0533c")
const TEXT_CYAN: Color = Color("#6ce0f2")

var stage: ArenaBossStage = null

var _hud_layer: CanvasLayer = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null

var _pod_bots: Dictionary = {}
var _bot_mash_timers: Dictionary = {}
var _bot_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	var rng_seed: int = int(options.get("seed", 0))
	if rng_seed != 0:
		_bot_rng.seed = rng_seed + 313
	else:
		_bot_rng.randomize()

	_pod_bots.clear()
	_bot_mash_timers.clear()

	_build_scene_tree()
	stage.setup_stage(active_players, rng_seed)

	for rig: PodRig in stage.pods:
		var has_bot: bool = false
		for p: Player in rig.seat_players:
			if p != null and Players != null and Players.is_bot(p.pid):
				has_bot = true
				break
		if has_bot:
			var bot_seed: int = rng_seed * 53 + rig.pod_id * 107 + 29 if rng_seed != 0 else 0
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
	_show_banner("SURVIVE 3 BOSS ATTACKS TO EXPOSE THE QI NODES!", TEXT_GOLD, 1.55)


func _physics_process(delta: float) -> void:
	var held_map: Dictionary = {}
	for p: Player in active_players:
		held_map[p.pid] = Players.is_held(p.pid)

	if is_in_ready_mode:
		if stage != null:
			stage.step_ready_practice(delta, held_map)
		return

	if stage == null:
		return
	if not is_running and stage.mode != ArenaBossStage.StageMode.VICTORY_TRANSFORM and stage.mode != ArenaBossStage.StageMode.DEFEAT:
		return

	var ev: Dictionary = stage.step_live(delta, held_map)

	# Ghost player musical notes (always plays their scale note!)
	for gpid_var: Variant in (ev.get("ghost_notes", []) as Array):
		Sfx.play_note(int(gpid_var))

	# Purifying Pill Clash music notes!
	for ppid_var: Variant in (ev.get("pill_notes", []) as Array):
		Sfx.play_note(int(ppid_var))

	if bool(ev.get("wave_fired", false)):
		Sfx.play_degree(0, 3, 0.14)

	if bool(ev.get("node_broken", false)):
		Sfx.play_degree(4, 5, 0.09)
	elif bool(ev.get("node_hit", false)):
		Sfx.play_degree(2, 5, 0.06)

	if bool(ev.get("minion_killed", false)):
		Sfx.play_degree(3, 5, 0.05)

	if bool(ev.get("pod_damaged", false)):
		Sfx.play_hit()

	if bool(ev.get("lotus_spawned", false)):
		Sfx.play_degree(4, 5, 0.12)
		_show_banner("GOLDEN LOTUS! SHOOT TO REVIVE A GHOST!", TEXT_GOLD, 1.35)

	if bool(ev.get("pod_revived", false)):
		Sfx.play_winner_jingle()
		_show_banner("POD REVIVED!", TEXT_JADE, 1.15)

	if bool(ev.get("nodes_spawned", false)):
		Sfx.play_degree(4, 5, 0.12)
		_show_banner("QI NODES APPEARED — SHATTER THEM!", TEXT_CYAN, 1.35)

	var clash_phase: int = int(ev.get("pill_clash_started", 0))
	if clash_phase > 0:
		Sfx.play_degree(4, 5, 0.15)
		# Per design: NO flashing banner on the 3rd & final Pill Clash!
		if clash_phase < ArenaBossRules.MAX_PHASES:
			_show_banner("FEED THE PURIFYING PILL — MASH YOUR BUTTONS!", TEXT_GOLD, 1.40)

	var rejected_phase: int = int(ev.get("pill_rejected_phase", 0))
	if rejected_phase > 0:
		Sfx.play_monster_roar()
		if rejected_phase == 1:
			_show_banner("THE MONSTER REJECTED THE PILL! PHASE 2!", TEXT_CORAL, 1.65)
		else:
			_show_banner("SO CLOSE! PHASE 3 — HEALING ARMORED QI!", TEXT_CORAL, 1.65)

	var next_phase: int = int(ev.get("phase_started", 0))
	if next_phase == 2:
		_show_banner("PHASE 2 — ARMORED QI NODES & CROSS WAVES!", TEXT_PURPLE, 1.30)
	elif next_phase == 3:
		_show_banner("PHASE 3 — BREAK HEALING QI NODES FAST!", TEXT_CYAN, 1.30)

	if bool(ev.get("victory_started", false)):
		is_running = false
		_release_all_bots()
		Sfx.play_winner_jingle()

	if bool(ev.get("defeat_started", false)):
		is_running = false
		_release_all_bots()
		Sfx.play_monster_roar()
		_show_banner("ALL PODS FELL — RESTART REQUIRED!", TEXT_CORAL, 1.75)

	if bool(ev.get("victory_done", false)) or bool(ev.get("defeat_done", false)):
		var res: MinigameResults = stage.build_results()
		finish_round(res)


func bot_think(pid: int, delta: float) -> void:
	if stage == null:
		Players.set_bot_input(pid, false)
		return
	var rig: PodRig = stage.get_pod_for_pid(pid)
	if rig == null:
		Players.set_bot_input(pid, false)
		return

	# Ghost bot seats occasionally chime a cheerful music note!
	if rig.is_ghost:
		var gt: float = float(_bot_mash_timers.get(pid, _bot_rng.randf_range(0.6, 2.2))) - delta
		if gt <= 0.0:
			_bot_mash_timers[pid] = _bot_rng.randf_range(1.1, 2.6)
			Players.set_bot_input(pid, true)
		else:
			_bot_mash_timers[pid] = gt
			Players.set_bot_input(pid, false)
		return

	# During Pill Clash, living bot seats rapidly mash buttons to shoot music notes!
	if stage.mode == ArenaBossStage.StageMode.PILL_CLASH:
		var mt: float = float(_bot_mash_timers.get(pid, _bot_rng.randf_range(0.05, 0.16))) - delta
		if mt <= 0.0:
			var next_held: bool = not Players.is_held(pid)
			_bot_mash_timers[pid] = _bot_rng.randf_range(0.07, 0.14)
			Players.set_bot_input(pid, next_held)
		else:
			_bot_mash_timers[pid] = mt
		return

	if not is_running or stage.mode != ArenaBossStage.StageMode.COMBAT:
		Players.set_bot_input(pid, false)
		return

	var p: Player = Players.get_player(pid)
	if p == null:
		Players.set_bot_input(pid, false)
		return

	# Smart hazard dodging: if this pod is inside an imminent row/column telegraph, steer to safety!
	var dodge_input: int = _compute_hazard_dodge_role(rig, p.button_index)
	if dodge_input >= 0:
		Players.set_bot_input(pid, dodge_input == 1)
		return

	var bot: PodPlatformerBot = _pod_bots.get(rig.pod_id, null) as PodPlatformerBot
	if bot == null:
		Players.set_bot_input(pid, false)
		return
	var want_held: bool = bot.get_role_input(
		p.button_index,
		rig,
		stage.get_bot_targets_snapshot(),
		[],
		stage.platforms,
		delta,
	)
	Players.set_bot_input(pid, want_held)


## Returns -1 if safe (use normal PodPlatformerBot), 1 if this seat should hold to dodge, 0 if release.
func _compute_hazard_dodge_role(rig: PodRig, role_idx: int) -> int:
	var danger_rows: Array[bool] = [false, false, false]
	var danger_cols: Array[bool] = [false, false, false]
	var in_danger_row: bool = false
	var in_danger_col: bool = false
	for hz: ArenaBossStage.GridHazard in stage.hazards:
		if hz.age >= hz.telegraph_sec + hz.hitbox_sec:
			continue
		if hz.is_row:
			danger_rows[clampi(hz.index, 0, 2)] = true
			if ArenaBossRules.is_pod_in_row(rig.position, hz.index):
				in_danger_row = true
		else:
			danger_cols[clampi(hz.index, 0, 2)] = true
			if ArenaBossRules.is_pod_in_col(rig.position, hz.index):
				in_danger_col = true

	if not in_danger_row and not in_danger_col:
		return -1

	if role_idx == PodPlatformerRules.ROLE_SHOOT:
		return 0

	var want_left: bool = false
	var want_right: bool = false
	var want_jump: bool = false

	if in_danger_col:
		# Move horizontally toward nearest safe column center
		var best_x: float = rig.position.x
		var best_dist: float = INF
		for c: int in range(3):
			if not danger_cols[c]:
				var cx: float = ArenaBossRules.get_cell_center(1, c).x
				var d: float = absf(cx - rig.position.x)
				if d < best_dist:
					best_dist = d
					best_x = cx
		want_left = best_x < rig.position.x - 18.0
		want_right = best_x > rig.position.x + 18.0

	if in_danger_row:
		# Find safe row: if safe row is above, jump toward a higher platform; if below, run off the nearest edge to drop!
		var cur_row: int = 2 if rig.position.y > ArenaBossRules.ROW_BOUNDS_Y[2] else (1 if rig.position.y > ArenaBossRules.ROW_BOUNDS_Y[1] else 0)
		var safe_above: bool = false
		for r: int in range(cur_row):
			if not danger_rows[r]:
				safe_above = true
				break
		if safe_above:
			want_jump = true
			if cur_row == 1:
				# Steer toward nearest of the 2 staggered top-tier platforms
				var t_left: float = ArenaBossRules.GRID_LEFT_X + ArenaBossRules.COL_WIDTH
				var t_right: float = ArenaBossRules.GRID_LEFT_X + 2.0 * ArenaBossRules.COL_WIDTH
				var target_x: float = t_left if absf(rig.position.x - t_left) <= absf(rig.position.x - t_right) else t_right
				want_left = target_x < rig.position.x - 24.0
				want_right = target_x > rig.position.x + 24.0
		else:
			# Walk off the nearest edge of the platform we're standing on to drop down cleanly
			var best_edge_x: float = ArenaBossRules.GRID_LEFT_X + ArenaBossRules.COL_WIDTH
			var best_edge_d: float = INF
			for plat: Rect2 in stage.platforms:
				if absf(rig.position.y - plat.position.y) < 16.0 and rig.position.x >= plat.position.x - 70.0 and rig.position.x <= plat.end.x + 70.0:
					for edge_x: float in [plat.position.x - 72.0, plat.end.x + 72.0]:
						if edge_x >= ArenaBossRules.GRID_LEFT_X + 92.0 and edge_x <= ArenaBossRules.GRID_RIGHT_X - 92.0:
							var d: float = absf(edge_x - rig.position.x)
							if d < best_edge_d:
								best_edge_d = d
								best_edge_x = edge_x
			want_left = best_edge_x < rig.position.x - 10.0
			want_right = best_edge_x > rig.position.x + 10.0

	match role_idx:
		PodPlatformerRules.ROLE_LEFT:
			return 1 if want_left else 0
		PodPlatformerRules.ROLE_RIGHT:
			return 1 if want_right else 0
		PodPlatformerRules.ROLE_JUMP:
			return 1 if want_jump else 0
	return 0


func _release_all_bots() -> void:
	for p: Player in active_players:
		if Players.is_bot(p.pid):
			Players.set_bot_input(p.pid, false)


func _build_scene_tree() -> void:
	for child: Node in get_children():
		child.queue_free()

	var stage_layer: CanvasLayer = CanvasLayer.new()
	stage_layer.name = "StageLayer"
	stage_layer.layer = 0
	add_child(stage_layer)

	stage = ArenaBossStage.new()
	stage.name = "ArenaBossStage"
	stage_layer.add_child(stage)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "ArenaBossHUD"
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
	b_style.bg_color = Color(0.10, 0.09, 0.16, 0.90)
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
	_banner_label.add_theme_font_size_override("font_size", 34)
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
	_banner_tween.tween_property(_banner_panel, "modulate:a", 0.0, 0.36)
	_banner_tween.tween_callback(func() -> void:
		if _banner_panel != null:
			_banner_panel.visible = false
	)
