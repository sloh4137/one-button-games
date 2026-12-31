class_name Basketball
extends Minigame
## Stage 9 — Post-Celebration Basketball Tournament (G13).
##
## Supports two modes via `options["mode"]`:
##   - "1v1": 1 full pod vs 1 full pod per court (2-8 pods)
##   - "2v2": 2 full pods vs 2 full pods per court (4-8 pods)
##
## Competition structure:
##   1. Full Round Robin — every team plays every other team once, with ALL
##      matches of each round running simultaneously in split-screen!
##   2. Seeded Knockout Tournament — Round Robin standings seed a single-
##      elimination bracket (Quarterfinals -> Semifinals -> full-screen Final),
##      with all simultaneous bracket matches per round!
##   3. Each match runs 60 seconds with sudden-death overtime on ties.
##   4. Solid pod-to-pod collision physics force pods to jump over rivals!

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const BG_DARK: Color = Color(0.09, 0.10, 0.14, 1.0)
const CARD_BG: Color = Color(0.13, 0.14, 0.20, 0.96)
const GOLD_TEXT: Color = Color("#f2c94c")
const TEXT_WHITE: Color = Color(0.97, 0.97, 0.98, 1.0)
const TEXT_MUTED: Color = Color(0.72, 0.76, 0.84, 1.0)
const BORDER_SUBTLE: Color = Color(0.36, 0.40, 0.50, 0.92)
const READY_WAIT_BG: Color = Color(0.99, 0.98, 0.95, 0.28)
const READY_WAIT_BORDER: Color = Color(0.99, 0.98, 0.95, 0.92)
const READY_DONE_BG: Color = Color(0.22, 0.82, 0.34, 0.40)
const READY_DONE_BORDER: Color = Color("#4c9f50")
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const ACCENT_GREEN: Color = Color("#4c9f50")
const READY_ALL_DONE_HOLD_SEC: float = 0.65
const COUNTDOWN_STEP_SEC: float = 0.60

enum TourneyPhase {
	ROUND_ROBIN,
	RR_TRANSITION,
	KNOCKOUT,
	KO_TRANSITION,
	ROUND_READY,
	ROUND_COUNTDOWN,
	CHAMPION_CELEBRATION,
}


class RoundReadyWidget extends RefCounted:
	var pid: int = -1
	var player: Player = null
	var square: Panel = null
	var style: StyleBoxFlat = null
	var top_label: Label = null
	var status_label: Label = null
	var is_ready: bool = false


class CourtSlot extends RefCounted:
	var match_index: int = 0
	var left_team: int = -1
	var right_team: int = -1
	var cell_rect: Rect2 = Rect2(0.0, 0.0, 1920.0, 1080.0)
	var panel: PanelContainer = null
	var sub_viewport: SubViewport = null
	var texture_rect: TextureRect = null
	var camera: Camera2D = null
	var court: BasketballCourt = null


var mode: String = BasketballRules.MODE_1V1
var match_seconds: float = BasketballRules.DEFAULT_MATCH_SECONDS
var is_practice_mode: bool = false

## Roster & teams
var pod_players_map: Dictionary = {}   # pod_id -> Array[Player]
var pod_pids: Dictionary = {}          # pod_id -> Array[int]
var pod_hats: Dictionary = {}          # pod_id -> String
var teams: Array[Dictionary] = []
var team_by_id: Dictionary = {}        # team_id -> Dictionary

## Tournament state
var phase: TourneyPhase = TourneyPhase.ROUND_ROBIN
var _pending_play_phase: TourneyPhase = TourneyPhase.ROUND_ROBIN
var _pending_round_headline: String = ""
var rr_rounds: Array[Dictionary] = []
var rr_round_idx: int = 0
var rr_stats: Dictionary = {}
var knockout_state: Dictionary = {}
var current_bye_teams: Array[int] = []
var active_courts: Array[CourtSlot] = []
var pid_to_court_slot: Dictionary = {} # pid -> CourtSlot
var _pod_bots: Dictionary = {}         # pod_id -> BasketballBot

var _rng_seed: int = 0
var _transition_timer: float = 0.0
var _champion_timer: float = 0.0
var _champion_team_id: int = -1
var _last_window_scale: float = -1.0

## Between-round in-place Ready Check & Countdown state
var _round_ready_pids: Dictionary = {}
var _round_ready_widgets: Dictionary = {}       # pid -> RoundReadyWidget
var _round_ready_expected_pids: Array[int] = []
var _round_ready_bot_timers: Dictionary = {}
var _round_ready_bot_release: Dictionary = {}
var _round_ready_all_done_timer: float = -1.0
var _round_ready_rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _countdown_step: int = 0
var _countdown_timer: float = 0.0

## UI layers
var _courts_layer: CanvasLayer = null
var _courts_root: Control = null
var _hud_layer: CanvasLayer = null
var _side_info_panel: PanelContainer = null
var _top_strip_panel: PanelContainer = null
var _bottom_strip_panel: PanelContainer = null
var _transition_overlay: ColorRect = null
var _transition_title: Label = null
var _transition_subtitle: Label = null
var _transition_body: VBoxContainer = null
var _transition_timer_lbl: Label = null
var _round_ready_root: Control = null
var _round_ready_count_lbl: Label = null
var _round_countdown_root: Control = null
var _round_countdown_lbl: Label = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_tween: Tween = null


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)

	mode = String(options.get("mode", BasketballRules.MODE_1V1))
	if mode != BasketballRules.MODE_2V2:
		mode = BasketballRules.MODE_1V1

	is_practice_mode = bool(options.get("practice", false))
	match_seconds = float(options.get("round_seconds", BasketballRules.DEFAULT_MATCH_SECONDS))
	if match_seconds <= 0.0 and minigame_info != null and minigame_info.round_seconds > 0.0:
		match_seconds = minigame_info.round_seconds
	if match_seconds <= 0.0:
		match_seconds = BasketballRules.DEFAULT_MATCH_SECONDS

	_rng_seed = int(options.get("seed", 0))
	_round_ready_rng.randomize()
	if Players != null and not Players.player_pressed.is_connected(_on_round_ready_player_pressed):
		Players.player_pressed.connect(_on_round_ready_player_pressed)
	_build_roster_and_teams()
	_init_tournament_schedule()
	_build_scene_tree()
	_mount_current_round_courts(false)


func _exit_tree() -> void:
	if Players != null and Players.player_pressed.is_connected(_on_round_ready_player_pressed):
		Players.player_pressed.disconnect(_on_round_ready_player_pressed)


func _build_roster_and_teams() -> void:
	pod_players_map.clear()
	pod_pids.clear()
	pod_hats.clear()
	teams.clear()
	team_by_id.clear()
	_pod_bots.clear()

	for p: Player in active_players:
		if p == null or p.pod_id < 1:
			continue
		if not pod_players_map.has(p.pod_id):
			pod_players_map[p.pod_id] = []
			pod_pids[p.pod_id] = []
			pod_hats[p.pod_id] = p.hat_id
		(pod_players_map[p.pod_id] as Array).append(p)
		(pod_pids[p.pod_id] as Array).append(p.pid)

	var pod_ids: Array[int] = []
	for pid_var: Variant in pod_players_map.keys():
		var pod_id: int = int(pid_var)
		pod_ids.append(pod_id)
		var arr: Array = pod_players_map[pod_id] as Array
		arr.sort_custom(func(a: Variant, b: Variant) -> bool:
			return (a as Player).button_index < (b as Player).button_index
		)
		var has_bot: bool = false
		for mp: Variant in arr:
			if mp is Player and Players != null and Players.is_bot((mp as Player).pid):
				has_bot = true
				break
		if has_bot:
			var b_seed: int = _rng_seed * 53 + pod_id * 89 + 17 if _rng_seed != 0 else 0
			_pod_bots[pod_id] = BasketballBot.new(pod_id, b_seed)

	pod_ids.sort()
	teams = BasketballRules.build_teams(pod_ids, mode, pod_hats)
	for t: Dictionary in teams:
		team_by_id[int(t["team_id"])] = t


func _init_tournament_schedule() -> void:
	phase = TourneyPhase.ROUND_ROBIN
	rr_round_idx = 0
	rr_stats = BasketballRules.create_empty_rr_stats(teams.size())
	rr_rounds = BasketballRules.generate_round_robin_rounds(teams.size())
	if is_practice_mode and rr_rounds.size() > 1:
		rr_rounds = [rr_rounds[0]]
	knockout_state = {}
	_champion_team_id = -1
	_transition_timer = 0.0
	_champion_timer = 0.0


func enter_ready_mode() -> void:
	super.enter_ready_mode()
	for slot: CourtSlot in active_courts:
		if slot.court != null:
			slot.court.set_ready_practice(true)
	if _hud_layer != null:
		_hud_layer.visible = false


func exit_ready_mode() -> void:
	super.exit_ready_mode()
	for slot: CourtSlot in active_courts:
		if slot.court != null:
			slot.court.set_ready_practice(false)
	if _hud_layer != null:
		_hud_layer.visible = true


func handles_ready_audio() -> bool:
	return false


func get_player_ready_anchor(pid: int) -> Dictionary:
	var slot: CourtSlot = pid_to_court_slot.get(pid, null) as CourtSlot
	if slot != null and slot.court != null:
		var rig: PodRig = slot.court.get_pod_for_pid(pid)
		if rig != null:
			var seat_idx: int = 0
			for i: int in range(rig.seat_players.size()):
				var sp: Player = rig.seat_players[i]
				if sp != null and sp.pid == pid:
					seat_idx = i
					break
			var sx: float = slot.cell_rect.size.x / BasketballRules.COURT_SIZE.x
			var sy: float = slot.cell_rect.size.y / BasketballRules.COURT_SIZE.y
			var pod_screen: Vector2 = slot.cell_rect.position + Vector2(rig.position.x * sx, (rig.position.y - 54.0) * sy)
			var sq: float = 64.0 if sy >= 0.75 else 50.0
			var pitch: float = 68.0 if sy >= 0.75 else 54.0
			var sc: Vector2 = Vector2(pod_screen.x + (float(seat_idx) - 1.5) * pitch, pod_screen.y)
			var b_pad: float = 4.0
			return {
				"center": sc,
				"size": sq,
				"bounds": Rect2(sc.x - sq * 0.5 - b_pad, sc.y - sq * 0.5 - b_pad, sq + b_pad * 2.0, sq + b_pad * 2.0),
			}

	# Player is on a Round 1 BYE team: place Ready anchor cleanly in the bottom-right info zone.
	var p: Player = Players.get_player(pid) if Players != null else null
	var seat: int = p.button_index if p != null else 0
	var base_x: float = 1520.0 + float(seat) * 74.0
	var base_y: float = 950.0
	return {
		"center": Vector2(base_x, base_y),
		"size": 62.0,
		"bounds": Rect2(base_x - 35.0, base_y - 35.0, 70.0, 70.0),
	}


func start() -> void:
	super.start()
	if _hud_layer != null:
		_hud_layer.visible = true
	for slot: CourtSlot in active_courts:
		if slot.court != null:
			slot.court.start_match()
	if is_practice_mode:
		_show_banner("PRACTICE EXHIBITION · JUMP & SHOOT!", GOLD_TEXT, 1.50)
	else:
		_show_banner("ROUND ROBIN · ROUND 1 / %d" % maxi(1, rr_rounds.size()), GOLD_TEXT, 1.50)


func _input(event: InputEvent) -> void:
	if not is_running:
		return
	if phase == TourneyPhase.RR_TRANSITION or phase == TourneyPhase.KO_TRANSITION:
		if event.is_action_pressed(&"host_confirm", false):
			get_viewport().set_input_as_handled()
			_advance_from_transition()
	elif phase == TourneyPhase.ROUND_READY:
		if event.is_action_pressed(&"host_confirm", false):
			get_viewport().set_input_as_handled()
			Sfx.play_degree(4, 5, 0.06)
			_enter_round_countdown()


func _process(_delta: float) -> void:
	var ws: float = _get_window_pixel_scale()
	if not is_equal_approx(ws, _last_window_scale):
		_refresh_court_viewports()


func _physics_process(delta: float) -> void:
	var held_map: Dictionary = {}
	for p: Player in active_players:
		held_map[p.pid] = Players.is_held(p.pid)

	if is_in_ready_mode:
		for slot: CourtSlot in active_courts:
			if slot.court != null:
				slot.court.step_ready_practice(delta, held_map)
		return

	if phase == TourneyPhase.CHAMPION_CELEBRATION:
		_champion_timer -= delta
		if _champion_timer <= 0.0:
			_emit_final_results()
		return

	if not is_running:
		return

	if phase == TourneyPhase.RR_TRANSITION or phase == TourneyPhase.KO_TRANSITION:
		_transition_timer -= delta
		if _transition_timer_lbl != null:
			_transition_timer_lbl.text = "Next round starts in %ds...  (Host Enter / A to skip)" % maxi(1, ceili(_transition_timer))
		if _transition_timer <= 0.0:
			_advance_from_transition()
		return

	if phase == TourneyPhase.ROUND_READY:
		_tick_round_ready(delta, held_map)
		return

	if phase == TourneyPhase.ROUND_COUNTDOWN:
		_tick_round_countdown(delta)
		return

	# Active simultaneous matches (ROUND_ROBIN or KNOCKOUT)
	var any_scored: int = 0
	var any_three: bool = false
	var any_stolen: bool = false
	var any_blocked: bool = false
	var any_ot: bool = false
	var all_finished: bool = not active_courts.is_empty()

	for slot: CourtSlot in active_courts:
		if slot.court == null:
			continue
		var ev: Dictionary = slot.court.step_live(delta, held_map)
		any_scored = maxi(any_scored, int(ev.get("scored_points", 0)))
		if bool(ev.get("is_three", false)):
			any_three = true
		if bool(ev.get("stolen", false)):
			any_stolen = true
		if bool(ev.get("blocked", false)):
			any_blocked = true
		if bool(ev.get("overtime_started", false)):
			any_ot = true
		if not slot.court.is_finished:
			all_finished = false

	if any_scored > 0:
		Sfx.play_degree(6 if any_three else 4, 5, 0.10)
	elif any_stolen or any_blocked:
		Sfx.play_hit()
	if any_ot:
		Sfx.play_degree(2, 5, 0.16)

	if all_finished:
		_handle_round_complete()


func bot_think(pid: int, delta: float) -> void:
	if not is_running or phase == TourneyPhase.RR_TRANSITION or phase == TourneyPhase.KO_TRANSITION or phase == TourneyPhase.ROUND_READY or phase == TourneyPhase.ROUND_COUNTDOWN or phase == TourneyPhase.CHAMPION_CELEBRATION:
		if phase != TourneyPhase.ROUND_READY:
			Players.set_bot_input(pid, false)
		return
	var slot: CourtSlot = pid_to_court_slot.get(pid, null) as CourtSlot
	if slot == null or slot.court == null or slot.court.is_finished:
		Players.set_bot_input(pid, false)
		return
	var rig: PodRig = slot.court.get_pod_for_pid(pid)
	if rig == null:
		Players.set_bot_input(pid, false)
		return
	var bot: BasketballBot = _pod_bots.get(rig.pod_id, null) as BasketballBot
	if bot == null:
		Players.set_bot_input(pid, false)
		return
	var p: Player = Players.get_player(pid)
	if p == null:
		Players.set_bot_input(pid, false)
		return
	var want_held: bool = bot.get_role_input(p.button_index, rig, slot.court, delta)
	Players.set_bot_input(pid, want_held)


# ---------------------------------------------------------------------------
# Round Progression: Full Round Robin -> Seeded Knockout Bracket -> Champion
# ---------------------------------------------------------------------------

func _handle_round_complete() -> void:
	for p: Player in active_players:
		if Players.is_bot(p.pid):
			Players.set_bot_input(p.pid, false)

	if is_practice_mode:
		if not active_courts.is_empty() and active_courts[0].court != null:
			var c: BasketballCourt = active_courts[0].court
			BasketballRules.record_rr_match(rr_stats, c.left_team_id, c.right_team_id, c.left_score, c.right_score, c.winner_team_id)
			_champion_team_id = c.winner_team_id
		_begin_champion_celebration()
		return

	if phase == TourneyPhase.ROUND_ROBIN:
		var summary_lines: PackedStringArray = PackedStringArray()
		for slot: CourtSlot in active_courts:
			var c: BasketballCourt = slot.court
			BasketballRules.record_rr_match(rr_stats, c.left_team_id, c.right_team_id, c.left_score, c.right_score, c.winner_team_id)
			summary_lines.append("%s  %d - %d  %s" % [c.left_team_name, c.left_score, c.right_score, c.right_team_name])

		if rr_round_idx + 1 < rr_rounds.size():
			rr_round_idx += 1
			phase = TourneyPhase.RR_TRANSITION
			_transition_timer = BasketballRules.ROUND_TRANSITION_SEC
			Sfx.play_degree(4, 5, 0.14)
			_show_transition_screen(
				"ROUND ROBIN · ROUND %d COMPLETE!" % rr_round_idx,
				"Up Next: Round Robin Round %d of %d" % [rr_round_idx + 1, rr_rounds.size()],
				summary_lines,
				false,
			)
		else:
			# Full Round Robin finished! Seed into the Knockout Bracket!
			var all_tids: Array[int] = []
			for t: Dictionary in teams:
				all_tids.append(int(t["team_id"]))
			var seeded: Array[int] = BasketballRules.rank_round_robin_standings(all_tids, rr_stats)
			knockout_state = BasketballRules.build_initial_knockout_state(seeded)
			phase = TourneyPhase.KO_TRANSITION
			_transition_timer = BasketballRules.ROUND_TRANSITION_SEC + 0.6
			Sfx.play_winner_jingle()
			_show_transition_screen(
				"ROUND ROBIN COMPLETE — KNOCKOUT TIME!",
				"Entering %s (Seeded by Round Robin)" % String(knockout_state["round_name"]),
				summary_lines,
				true,
			)
	elif phase == TourneyPhase.KNOCKOUT:
		var winners: Dictionary = {}
		var summary_lines: PackedStringArray = PackedStringArray()
		for slot: CourtSlot in active_courts:
			var c: BasketballCourt = slot.court
			winners[slot.match_index] = c.winner_team_id
			summary_lines.append("%s  %d - %d  %s" % [c.left_team_name, c.left_score, c.right_score, c.right_team_name])

		knockout_state = BasketballRules.advance_knockout_state(knockout_state, winners)
		if bool(knockout_state["done"]):
			_champion_team_id = int(knockout_state["champion"])
			_begin_champion_celebration()
		else:
			phase = TourneyPhase.KO_TRANSITION
			_transition_timer = BasketballRules.ROUND_TRANSITION_SEC
			Sfx.play_degree(5, 5, 0.16)
			_show_transition_screen(
				"BRACKET ADVANCES!",
				"Up Next: %s" % String(knockout_state["round_name"]),
				summary_lines,
				true,
			)


func _advance_from_transition() -> void:
	_hide_transition_screen()
	if phase == TourneyPhase.RR_TRANSITION:
		_pending_play_phase = TourneyPhase.ROUND_ROBIN
		_pending_round_headline = "ROUND ROBIN · ROUND %d / %d" % [rr_round_idx + 1, rr_rounds.size()]
	elif phase == TourneyPhase.KO_TRANSITION:
		_pending_play_phase = TourneyPhase.KNOCKOUT
		var r_name: String = String(knockout_state.get("round_name", "KNOCKOUT"))
		_pending_round_headline = "KNOCKOUT · %s" % r_name
	else:
		return

	# Mount the new round's simultaneous courts BEFORE live tip-off and enter an
	# in-place Ready Check confirmation screen so every player sees their new court & side!
	phase = _pending_play_phase
	_mount_current_round_courts(false)
	_enter_round_ready_confirmation()


# ---------------------------------------------------------------------------
# In-Place Between-Round Confirmation Screen & 3-2-1-GO Countdown
# ---------------------------------------------------------------------------

func _enter_round_ready_confirmation() -> void:
	phase = TourneyPhase.ROUND_READY
	_round_ready_pids.clear()
	_round_ready_widgets.clear()
	_round_ready_expected_pids.clear()
	_round_ready_bot_timers.clear()
	_round_ready_bot_release.clear()
	_round_ready_all_done_timer = -1.0

	for slot: CourtSlot in active_courts:
		if slot.court != null:
			slot.court.set_ready_practice(true)

	# Only players actively placed on this round's courts need to confirm ready
	# (eliminated or BYE teams never block the next round from starting).
	for p: Player in active_players:
		if pid_to_court_slot.has(p.pid):
			_round_ready_expected_pids.append(p.pid)
			if Players != null and Players.is_bot(p.pid):
				_round_ready_bot_timers[p.pid] = _round_ready_rng.randf_range(0.45, 1.35)

	_build_round_ready_overlay()
	_sync_round_ready_positions()
	_sync_round_ready_positions.call_deferred()


func _build_round_ready_overlay() -> void:
	_clear_round_ready_overlay()
	if _hud_layer == null:
		return

	_round_ready_root = Control.new()
	_round_ready_root.name = "RoundReadyOverlay"
	_round_ready_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_round_ready_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_round_ready_root)

	# Translucent rounded-corner Ready squares positioned directly over each player's seat
	for pid: int in _round_ready_expected_pids:
		var p: Player = Players.get_player(pid) if Players != null else null
		if p == null:
			continue
		var w: RoundReadyWidget = _make_round_ready_widget(p)
		_round_ready_widgets[pid] = w
		_round_ready_root.add_child(w.square)

	# Compact floating header bar at top-center (keeps all courts clearly visible)
	var top_margin: MarginContainer = MarginContainer.new()
	top_margin.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_theme_constant_override("margin_top", 8)
	top_margin.add_theme_constant_override("margin_left", 24)
	top_margin.add_theme_constant_override("margin_right", 24)
	_round_ready_root.add_child(top_margin)

	var top_center: CenterContainer = CenterContainer.new()
	top_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_center)

	var hdr_card: PanelContainer = PanelContainer.new()
	hdr_card.add_theme_stylebox_override("panel", _make_box(Color(0.10, 0.11, 0.16, 0.92), GOLD_TEXT, 3, 14, 22, 8))
	top_center.add_child(hdr_card)

	var hdr_h: HBoxContainer = HBoxContainer.new()
	hdr_h.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr_h.add_theme_constant_override("separation", 18)
	hdr_card.add_child(hdr_h)

	var hdr_lbl: Label = Label.new()
	hdr_lbl.text = "%s — FIND YOUR COURT & TAP READY!" % _pending_round_headline
	hdr_lbl.add_theme_font_override("font", FONT_BOLD)
	hdr_lbl.add_theme_font_size_override("font_size", 22)
	hdr_lbl.add_theme_color_override("font_color", TEXT_WHITE)
	hdr_h.add_child(hdr_lbl)

	_round_ready_count_lbl = Label.new()
	_round_ready_count_lbl.text = "0 / %d Ready" % _round_ready_expected_pids.size()
	_round_ready_count_lbl.add_theme_font_override("font", FONT_BOLD)
	_round_ready_count_lbl.add_theme_font_size_override("font_size", 22)
	_round_ready_count_lbl.add_theme_color_override("font_color", GOLD_TEXT)
	hdr_h.add_child(_round_ready_count_lbl)

	var start_btn: Button = Button.new()
	start_btn.text = "Start Now ▶  (Enter / A)"
	start_btn.focus_mode = Control.FOCUS_NONE
	start_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	start_btn.add_theme_font_override("font", FONT_BOLD)
	start_btn.add_theme_font_size_override("font_size", 17)
	start_btn.add_theme_color_override("font_color", Color.WHITE)
	start_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	start_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	start_btn.add_theme_stylebox_override("normal", _make_box(ACCENT_GREEN, INK_DARK, 2, 10, 14, 5))
	start_btn.add_theme_stylebox_override("hover", _make_box(ACCENT_GREEN.lightened(0.08), INK_DARK, 2, 10, 14, 5))
	start_btn.add_theme_stylebox_override("pressed", _make_box(ACCENT_GREEN.darkened(0.08), INK_DARK, 2, 10, 14, 5))
	start_btn.pressed.connect(func() -> void:
		if phase == TourneyPhase.ROUND_READY:
			Sfx.play_degree(4, 5, 0.06)
			_enter_round_countdown()
	)
	hdr_h.add_child(start_btn)


func _make_round_ready_widget(p: Player) -> RoundReadyWidget:
	var w: RoundReadyWidget = RoundReadyWidget.new()
	w.pid = p.pid
	w.player = p

	w.style = StyleBoxFlat.new()
	w.style.bg_color = READY_WAIT_BG
	w.style.border_color = READY_WAIT_BORDER
	w.style.set_border_width_all(3)
	w.style.set_corner_radius_all(14)

	w.square = Panel.new()
	w.square.name = "RoundReadySq_P%d" % p.number
	w.square.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.square.add_theme_stylebox_override("panel", w.style)

	w.top_label = Label.new()
	w.top_label.text = "#%d [%s]" % [p.number, ButtonHub.get_key_label(p.slot)]
	w.top_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.top_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	w.top_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	w.top_label.offset_top = 3.0
	w.top_label.add_theme_font_override("font", FONT_BOLD)
	w.top_label.add_theme_font_size_override("font_size", 14)
	w.top_label.add_theme_color_override("font_color", Color.WHITE)
	w.top_label.add_theme_color_override("font_outline_color", INK_DARK)
	w.top_label.add_theme_constant_override("outline_size", 4)
	w.square.add_child(w.top_label)

	w.status_label = Label.new()
	w.status_label.text = "TAP!"
	w.status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w.status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	w.status_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	w.status_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	w.status_label.offset_top = -24.0
	w.status_label.offset_bottom = -3.0
	w.status_label.add_theme_font_override("font", FONT_BOLD)
	w.status_label.add_theme_font_size_override("font_size", 14)
	w.status_label.add_theme_color_override("font_color", GOLD_TEXT)
	w.status_label.add_theme_color_override("font_outline_color", INK_DARK)
	w.status_label.add_theme_constant_override("outline_size", 4)
	w.square.add_child(w.status_label)

	return w


func _sync_round_ready_positions() -> void:
	if phase != TourneyPhase.ROUND_READY or _round_ready_widgets.is_empty():
		return
	var vp_size: Vector2 = Vector2(1920.0, 1080.0)
	for pid_var: Variant in _round_ready_widgets.keys():
		var pid: int = int(pid_var)
		var w: RoundReadyWidget = _round_ready_widgets[pid] as RoundReadyWidget
		if w == null or w.square == null or not is_instance_valid(w.square):
			continue
		var anchor: Dictionary = get_player_ready_anchor(pid)
		var rect: Rect2 = MinigameShell.compute_ready_square_rect(anchor, vp_size)
		w.square.position = rect.position
		w.square.size = rect.size


func _on_round_ready_player_pressed(pid: int) -> void:
	if phase != TourneyPhase.ROUND_READY:
		return
	if not _round_ready_widgets.has(pid):
		return
	var w: RoundReadyWidget = _round_ready_widgets[pid] as RoundReadyWidget
	var first_time: bool = not _round_ready_pids.has(pid)
	_round_ready_pids[pid] = true
	if w != null:
		w.is_ready = true
		w.style.bg_color = READY_DONE_BG
		w.style.border_color = READY_DONE_BORDER
		w.status_label.text = "READY!"
		w.status_label.add_theme_color_override("font_color", Color.WHITE)
		if first_time:
			Sfx.play_note(pid)

	if _round_ready_count_lbl != null:
		_round_ready_count_lbl.text = "%d / %d Ready" % [_round_ready_pids.size(), _round_ready_expected_pids.size()]

	if _round_ready_pids.size() >= _round_ready_expected_pids.size() and _round_ready_all_done_timer < 0.0:
		_round_ready_all_done_timer = READY_ALL_DONE_HOLD_SEC
		Sfx.play_degree(4, 5, 0.08)


func _tick_round_ready(delta: float, held_map: Dictionary) -> void:
	# Allow players to move & hop on their new court so they can spot themselves!
	for slot: CourtSlot in active_courts:
		if slot.court != null:
			slot.court.step_ready_practice(delta, held_map)
	_sync_round_ready_positions()

	# Auto-ready bot seats naturally
	for pid_var: Variant in _round_ready_bot_timers.keys():
		var pid: int = int(pid_var)
		var t: float = float(_round_ready_bot_timers[pid]) - delta
		if t <= 0.0:
			_round_ready_bot_timers.erase(pid)
			Players.set_bot_input(pid, true)
			_round_ready_bot_release[pid] = 0.14
		else:
			_round_ready_bot_timers[pid] = t

	for pid_var: Variant in _round_ready_bot_release.keys():
		var pid: int = int(pid_var)
		var rt: float = float(_round_ready_bot_release[pid]) - delta
		if rt <= 0.0:
			_round_ready_bot_release.erase(pid)
			Players.set_bot_input(pid, false)
		else:
			_round_ready_bot_release[pid] = rt

	if _round_ready_expected_pids.is_empty():
		_enter_round_countdown()
		return

	if _round_ready_all_done_timer > 0.0:
		_round_ready_all_done_timer -= delta
		if _round_ready_all_done_timer <= 0.0:
			_enter_round_countdown()


func _enter_round_countdown() -> void:
	_clear_round_ready_overlay()
	for p: Player in active_players:
		if Players != null and Players.is_bot(p.pid):
			Players.set_bot_input(p.pid, false)

	for slot: CourtSlot in active_courts:
		if slot.court != null:
			slot.court.set_ready_practice(false)

	phase = TourneyPhase.ROUND_COUNTDOWN
	_countdown_step = 3
	_countdown_timer = COUNTDOWN_STEP_SEC

	_clear_round_countdown_overlay()
	_round_countdown_root = Control.new()
	_round_countdown_root.name = "RoundCountdownOverlay"
	_round_countdown_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_round_countdown_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_round_countdown_root)

	var cc: CenterContainer = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_round_countdown_root.add_child(cc)

	_round_countdown_lbl = Label.new()
	_round_countdown_lbl.text = "3"
	_round_countdown_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_countdown_lbl.add_theme_font_override("font", FONT_BOLD)
	_round_countdown_lbl.add_theme_font_size_override("font_size", 160)
	_round_countdown_lbl.add_theme_color_override("font_color", GOLD_TEXT)
	_round_countdown_lbl.add_theme_color_override("font_outline_color", INK_DARK)
	_round_countdown_lbl.add_theme_constant_override("outline_size", 14)
	cc.add_child(_round_countdown_lbl)
	Sfx.play_countdown_tick(false)


func _tick_round_countdown(delta: float) -> void:
	_countdown_timer -= delta
	if _countdown_timer > 0.0:
		return
	_countdown_step -= 1
	if _countdown_step > 0:
		_countdown_timer = COUNTDOWN_STEP_SEC
		if _round_countdown_lbl != null:
			_round_countdown_lbl.text = "%d" % _countdown_step
		Sfx.play_countdown_tick(false)
	else:
		_clear_round_countdown_overlay()
		phase = _pending_play_phase
		for slot: CourtSlot in active_courts:
			if slot.court != null:
				slot.court.start_match()
		Sfx.play_countdown_tick(true)
		_show_banner("%s · GO!" % _pending_round_headline, GOLD_TEXT, 1.35)


func _clear_round_ready_overlay() -> void:
	if _round_ready_root != null and is_instance_valid(_round_ready_root):
		_round_ready_root.queue_free()
	_round_ready_root = null
	_round_ready_count_lbl = null
	_round_ready_widgets.clear()


func _clear_round_countdown_overlay() -> void:
	if _round_countdown_root != null and is_instance_valid(_round_countdown_root):
		_round_countdown_root.queue_free()
	_round_countdown_root = null
	_round_countdown_lbl = null


func _begin_champion_celebration() -> void:
	phase = TourneyPhase.CHAMPION_CELEBRATION
	is_running = false
	_champion_timer = BasketballRules.CHAMPION_HOLD_SEC
	_hide_transition_screen()

	var champ_name: String = "CHAMPIONS"
	if team_by_id.has(_champion_team_id):
		champ_name = String((team_by_id[_champion_team_id] as Dictionary)["name"])
	var headline: String = "%s WINS PRACTICE!" % champ_name.to_upper() if is_practice_mode else "TOURNAMENT CHAMPION: %s!" % champ_name.to_upper()
	_show_banner(headline, GOLD_TEXT, BasketballRules.CHAMPION_HOLD_SEC)
	Sfx.play_winner_jingle()


func _emit_final_results() -> void:
	var elim_map: Dictionary = knockout_state.get("eliminated_round", {}) as Dictionary if not knockout_state.is_empty() else {}
	var res: MinigameResults = BasketballRules.build_tournament_results(
		teams,
		pod_pids,
		rr_stats,
		_champion_team_id,
		elim_map,
		mode,
		pod_hats,
	)
	finish_round(res)


# ---------------------------------------------------------------------------
# Split-Screen Simultaneous Courts Mounting (1, 2, 3, or 4 16:9 courts)
# ---------------------------------------------------------------------------

## Pure layout math for 1..4 simultaneous 16:9 courts inside 1920x1080.
static func compute_court_rects(court_count: int) -> Array[Rect2]:
	var n: int = clampi(court_count, 1, 4)
	if n == 1:
		return [Rect2(0.0, 0.0, 1920.0, 1080.0)]
	if n == 2:
		return [
			Rect2(0.0, 270.0, 960.0, 540.0),
			Rect2(960.0, 270.0, 960.0, 540.0),
		]
	if n == 3:
		return [
			Rect2(0.0, 0.0, 960.0, 540.0),
			Rect2(960.0, 0.0, 960.0, 540.0),
			Rect2(0.0, 540.0, 960.0, 540.0),
		]
	return [
		Rect2(0.0, 0.0, 960.0, 540.0),
		Rect2(960.0, 0.0, 960.0, 540.0),
		Rect2(0.0, 540.0, 960.0, 540.0),
		Rect2(960.0, 540.0, 960.0, 540.0),
	]


func _mount_current_round_courts(auto_start: bool) -> void:
	for child: Node in _courts_root.get_children():
		child.queue_free()
	active_courts.clear()
	pid_to_court_slot.clear()
	current_bye_teams.clear()
	_side_info_panel = null
	_top_strip_panel = null
	_bottom_strip_panel = null

	var matches: Array = []
	var stage_prefix: String = ""
	if phase == TourneyPhase.ROUND_ROBIN and rr_round_idx < rr_rounds.size():
		var rd: Dictionary = rr_rounds[rr_round_idx]
		matches = rd["matches"] as Array
		var bt: int = int(rd["bye_team"])
		if bt >= 0:
			current_bye_teams.append(bt)
		stage_prefix = "EXHIBITION" if is_practice_mode else ("RR R%d/%d" % [rr_round_idx + 1, rr_rounds.size()])
	elif phase == TourneyPhase.KNOCKOUT and not knockout_state.is_empty():
		matches = knockout_state["matches"] as Array
		for bt_v: Variant in (knockout_state.get("bye_teams", []) as Array):
			current_bye_teams.append(int(bt_v))
		stage_prefix = String(knockout_state["round_name"])

	var rects: Array[Rect2] = compute_court_rects(maxi(1, matches.size()))

	for i: int in range(matches.size()):
		var m: Dictionary = matches[i] as Dictionary
		var lt: int = int(m["left_team"])
		var rt: int = int(m["right_team"])
		var rect: Rect2 = rects[mini(i, rects.size() - 1)]
		var m_label: String = stage_prefix if matches.size() == 1 else "%s · COURT %d" % [stage_prefix, i + 1]
		var slot: CourtSlot = _create_court_slot(i, lt, rt, rect, m_label)
		active_courts.append(slot)

		for pid_var: Variant in slot.court.pid_to_pod.keys():
			pid_to_court_slot[int(pid_var)] = slot
		if auto_start:
			slot.court.start_match()

	# Fill any unused split-screen regions cleanly with live Tournament Standings / Bracket!
	if matches.size() == 1 and not current_bye_teams.is_empty():
		_build_single_court_bye_badge()
	elif matches.size() == 2:
		_build_two_court_strips(stage_prefix)
	elif matches.size() == 3:
		_build_fourth_cell_standings(Rect2(960.0, 540.0, 960.0, 540.0), stage_prefix)

	_refresh_court_viewports()


func _build_single_court_bye_badge() -> void:
	var names: PackedStringArray = PackedStringArray()
	for tid: int in current_bye_teams:
		if team_by_id.has(tid):
			names.append(String((team_by_id[tid] as Dictionary)["name"]))
	if names.is_empty():
		return
	var pill: PanelContainer = PanelContainer.new()
	pill.position = Vector2(1420.0, 1004.0)
	pill.size = Vector2(476.0, 62.0)
	pill.add_theme_stylebox_override("panel", _make_box(CARD_BG, GOLD_TEXT, 3, 14, 18, 10))
	_courts_root.add_child(pill)

	var lbl: Label = Label.new()
	lbl.text = "BYE THIS ROUND: " + ", ".join(names)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", FONT_BOLD)
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.add_theme_color_override("font_color", GOLD_TEXT)
	pill.add_child(lbl)


func _create_court_slot(
	match_idx: int,
	left_team_id: int,
	right_team_id: int,
	cell_rect: Rect2,
	m_label: String,
) -> CourtSlot:
	var slot: CourtSlot = CourtSlot.new()
	slot.match_index = match_idx
	slot.left_team = left_team_id
	slot.right_team = right_team_id
	slot.cell_rect = cell_rect

	var border_w: int = 0 if active_courts.is_empty() and cell_rect.size.x >= 1900.0 else 3
	var st: StyleBoxFlat = StyleBoxFlat.new()
	st.bg_color = BG_DARK
	st.border_color = GOLD_TEXT if (phase == TourneyPhase.KNOCKOUT and cell_rect.size.x >= 1900.0) else BORDER_SUBTLE
	st.set_border_width_all(border_w)

	slot.panel = PanelContainer.new()
	slot.panel.name = "CourtCell_%d" % match_idx
	slot.panel.position = cell_rect.position
	slot.panel.size = cell_rect.size
	slot.panel.clip_contents = true
	slot.panel.add_theme_stylebox_override("panel", st)
	_courts_root.add_child(slot.panel)

	var holder: Control = Control.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.clip_contents = true
	slot.panel.add_child(holder)

	slot.sub_viewport = SubViewport.new()
	slot.sub_viewport.name = "CourtViewport_%d" % match_idx
	slot.sub_viewport.disable_3d = true
	slot.sub_viewport.transparent_bg = false
	slot.sub_viewport.world_2d = World2D.new()
	slot.sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	slot.sub_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	holder.add_child(slot.sub_viewport)

	slot.court = BasketballCourt.new()
	slot.court.name = "BasketballCourt_%d" % match_idx
	slot.sub_viewport.add_child(slot.court)
	var m_seed: int = _rng_seed * 31 + rr_round_idx * 17 + match_idx * 7 + 3 if _rng_seed != 0 else 0
	slot.court.setup_match(
		m_label,
		team_by_id[left_team_id] as Dictionary,
		team_by_id[right_team_id] as Dictionary,
		pod_players_map,
		match_seconds,
		m_seed,
	)

	slot.camera = Camera2D.new()
	slot.camera.position = BasketballRules.COURT_SIZE * 0.5
	slot.camera.enabled = true
	slot.sub_viewport.add_child(slot.camera)
	slot.camera.make_current()

	slot.texture_rect = TextureRect.new()
	slot.texture_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	slot.texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	slot.texture_rect.stretch_mode = TextureRect.STRETCH_SCALE
	slot.texture_rect.texture = slot.sub_viewport.get_texture()
	slot.texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(slot.texture_rect)

	return slot


func _refresh_court_viewports() -> void:
	var ws: float = _get_window_pixel_scale()
	_last_window_scale = ws
	for slot: CourtSlot in active_courts:
		if slot.sub_viewport == null or slot.camera == null:
			continue
		var px_w: int = maxi(1, roundi(slot.cell_rect.size.x * ws))
		var px_h: int = maxi(1, roundi(slot.cell_rect.size.y * ws))
		slot.sub_viewport.size = Vector2i(px_w, px_h)
		var zx: float = float(px_w) / BasketballRules.COURT_SIZE.x
		var zy: float = float(px_h) / BasketballRules.COURT_SIZE.y
		slot.camera.zoom = Vector2(zx, zy)
		slot.camera.position = BasketballRules.COURT_SIZE * 0.5


func _get_window_pixel_scale() -> float:
	var vp: Viewport = get_viewport()
	if vp == null:
		return 1.0
	var tf_s: Vector2 = vp.get_final_transform().get_scale()
	var vis: Vector2 = vp.get_visible_rect().size
	var ratio: float = maxf(float(vp.size.x) / maxf(1.0, vis.x), float(vp.size.y) / maxf(1.0, vis.y))
	return maxf(1.0, maxf(maxf(tf_s.x, tf_s.y), ratio))


func _build_two_court_strips(stage_prefix: String) -> void:
	# Top banner strip (0..270) above the two 960x540 side-by-side courts
	_top_strip_panel = PanelContainer.new()
	_top_strip_panel.position = Vector2(24.0, 24.0)
	_top_strip_panel.size = Vector2(1872.0, 222.0)
	_top_strip_panel.add_theme_stylebox_override("panel", _make_box(CARD_BG, GOLD_TEXT, 3, 18, 28, 18))
	_courts_root.add_child(_top_strip_panel)

	var tv: VBoxContainer = VBoxContainer.new()
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_theme_constant_override("separation", 8)
	_top_strip_panel.add_child(tv)

	var mode_str: String = "2v2" if mode == BasketballRules.MODE_2V2 else "1v1"
	var hdr: Label = Label.new()
	hdr.text = "POST-CELEBRATION BASKETBALL (%s)  ·  %s" % [mode_str, stage_prefix]
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_override("font", FONT_BOLD)
	hdr.add_theme_font_size_override("font_size", 40)
	hdr.add_theme_color_override("font_color", GOLD_TEXT)
	tv.add_child(hdr)

	var sub: Label = Label.new()
	sub.text = "Both games play simultaneously! Solid pod collisions — JUMP over blocking rivals, HOLD Shoot for parabolic arc, TAP Shoot on defense to STEAL!"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 22)
	sub.add_theme_color_override("font_color", TEXT_MUTED)
	tv.add_child(sub)

	# Bottom strip (810..1080): compact live standings / bye indicator
	_bottom_strip_panel = PanelContainer.new()
	_bottom_strip_panel.position = Vector2(24.0, 834.0)
	_bottom_strip_panel.size = Vector2(1872.0, 222.0)
	_bottom_strip_panel.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 18, 28, 16))
	_courts_root.add_child(_bottom_strip_panel)

	var bv: VBoxContainer = VBoxContainer.new()
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 10)
	_bottom_strip_panel.add_child(bv)

	var sh: Label = Label.new()
	sh.text = "TOURNAMENT STANDINGS" if phase == TourneyPhase.ROUND_ROBIN else "KNOCKOUT BRACKET STATUS"
	sh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sh.add_theme_font_override("font", FONT_BOLD)
	sh.add_theme_font_size_override("font_size", 26)
	sh.add_theme_color_override("font_color", GOLD_TEXT)
	bv.add_child(sh)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	bv.add_child(row)

	var all_tids: Array[int] = []
	for t: Dictionary in teams:
		all_tids.append(int(t["team_id"]))
	var ranked: Array[int] = BasketballRules.rank_round_robin_standings(all_tids, rr_stats)
	for rank_i: int in range(ranked.size()):
		var tid: int = ranked[rank_i]
		var td: Dictionary = team_by_id[tid] as Dictionary
		var st: Dictionary = rr_stats.get(tid, {}) as Dictionary
		var pill: PanelContainer = PanelContainer.new()
		var is_bye: bool = current_bye_teams.has(tid)
		pill.add_theme_stylebox_override("panel", _make_box(Color(0.18, 0.20, 0.28, 0.95), GOLD_TEXT if is_bye else BORDER_SUBTLE, 2, 12, 16, 10))
		row.add_child(pill)

		var lbl: Label = Label.new()
		var bye_tag: String = "  (BYE)" if is_bye else ""
		lbl.text = "#%d %s · %dW-%dL%s" % [rank_i + 1, String(td["name"]), int(st.get("wins", 0)), int(st.get("losses", 0)), bye_tag]
		lbl.add_theme_font_override("font", FONT_BOLD)
		lbl.add_theme_font_size_override("font_size", 20)
		lbl.add_theme_color_override("font_color", GOLD_TEXT if is_bye else TEXT_WHITE)
		pill.add_child(lbl)


func _build_fourth_cell_standings(rect: Rect2, stage_prefix: String) -> void:
	_side_info_panel = PanelContainer.new()
	_side_info_panel.position = rect.position + Vector2(8.0, 8.0)
	_side_info_panel.size = rect.size - Vector2(16.0, 16.0)
	_side_info_panel.add_theme_stylebox_override("panel", _make_box(CARD_BG, GOLD_TEXT, 3, 16, 26, 20))
	_courts_root.add_child(_side_info_panel)

	var v: VBoxContainer = VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_side_info_panel.add_child(v)

	var hdr: Label = Label.new()
	hdr.text = "%s · STANDINGS" % stage_prefix
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_override("font", FONT_BOLD)
	hdr.add_theme_font_size_override("font_size", 30)
	hdr.add_theme_color_override("font_color", GOLD_TEXT)
	v.add_child(hdr)

	var all_tids: Array[int] = []
	for t: Dictionary in teams:
		all_tids.append(int(t["team_id"]))
	var ranked: Array[int] = BasketballRules.rank_round_robin_standings(all_tids, rr_stats)
	for rank_i: int in range(ranked.size()):
		var tid: int = ranked[rank_i]
		var td: Dictionary = team_by_id[tid] as Dictionary
		var st: Dictionary = rr_stats.get(tid, {}) as Dictionary
		var diff: int = int(st.get("points_for", 0)) - int(st.get("points_against", 0))
		var is_bye: bool = current_bye_teams.has(tid)
		var lbl: Label = Label.new()
		lbl.text = "#%d  %s   —   %dW - %dL   (%+d)%s" % [
			rank_i + 1,
			String(td["name"]),
			int(st.get("wins", 0)),
			int(st.get("losses", 0)),
			diff,
			"   [BYE THIS ROUND]" if is_bye else "",
		]
		lbl.add_theme_font_override("font", FONT_BOLD)
		lbl.add_theme_font_size_override("font_size", 22)
		lbl.add_theme_color_override("font_color", GOLD_TEXT if is_bye else TEXT_WHITE)
		v.add_child(lbl)


# ---------------------------------------------------------------------------
# HUD, Transition Standings / Bracket Screen & Banner
# ---------------------------------------------------------------------------

func _build_scene_tree() -> void:
	for child: Node in get_children():
		child.queue_free()

	_courts_layer = CanvasLayer.new()
	_courts_layer.name = "CourtsLayer"
	_courts_layer.layer = 0
	add_child(_courts_layer)

	var bg: ColorRect = ColorRect.new()
	bg.color = BG_DARK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_courts_layer.add_child(bg)

	_courts_root = Control.new()
	_courts_root.name = "CourtsRoot"
	_courts_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_courts_layer.add_child(_courts_root)

	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "BasketballHUD"
	_hud_layer.layer = 5
	add_child(_hud_layer)

	# Full-screen semi-opaque Round Transition / Standings / Bracket overlay
	_transition_overlay = ColorRect.new()
	_transition_overlay.name = "TransitionOverlay"
	_transition_overlay.color = Color(0.06, 0.07, 0.11, 0.88)
	_transition_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_transition_overlay.visible = false
	_hud_layer.add_child(_transition_overlay)

	var tc: CenterContainer = CenterContainer.new()
	tc.set_anchors_preset(Control.PRESET_FULL_RECT)
	_transition_overlay.add_child(tc)

	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(1180.0, 0.0)
	card.add_theme_stylebox_override("panel", _make_box(CARD_BG, GOLD_TEXT, 4, 22, 42, 32))
	tc.add_child(card)

	var cv: VBoxContainer = VBoxContainer.new()
	cv.add_theme_constant_override("separation", 16)
	card.add_child(cv)

	_transition_title = Label.new()
	_transition_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_transition_title.add_theme_font_override("font", FONT_BOLD)
	_transition_title.add_theme_font_size_override("font_size", 46)
	_transition_title.add_theme_color_override("font_color", GOLD_TEXT)
	cv.add_child(_transition_title)

	_transition_subtitle = Label.new()
	_transition_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_transition_subtitle.add_theme_font_override("font", FONT_BOLD)
	_transition_subtitle.add_theme_font_size_override("font_size", 26)
	_transition_subtitle.add_theme_color_override("font_color", TEXT_WHITE)
	cv.add_child(_transition_subtitle)

	_transition_body = VBoxContainer.new()
	_transition_body.add_theme_constant_override("separation", 8)
	cv.add_child(_transition_body)

	_transition_timer_lbl = Label.new()
	_transition_timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_transition_timer_lbl.add_theme_font_size_override("font_size", 21)
	_transition_timer_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	cv.add_child(_transition_timer_lbl)

	# Floating live round announcement banner
	var mid_center: CenterContainer = CenterContainer.new()
	mid_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(mid_center)

	_banner_panel = PanelContainer.new()
	_banner_panel.visible = false
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.add_theme_stylebox_override("panel", _make_box(Color(0.09, 0.10, 0.15, 0.94), GOLD_TEXT, 4, 18, 36, 18))
	mid_center.add_child(_banner_panel)

	_banner_label = Label.new()
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.add_theme_font_override("font", FONT_BOLD)
	_banner_label.add_theme_font_size_override("font_size", 46)
	_banner_label.add_theme_color_override("font_color", GOLD_TEXT)
	_banner_panel.add_child(_banner_label)


func _show_transition_screen(
	title: String,
	subtitle: String,
	last_results: PackedStringArray,
	show_knockout_matchups: bool,
) -> void:
	if _transition_overlay == null:
		return
	_transition_title.text = title
	_transition_subtitle.text = subtitle
	for child: Node in _transition_body.get_children():
		child.queue_free()

	if not last_results.is_empty():
		var res_hdr: Label = Label.new()
		res_hdr.text = "ROUND RESULTS:  " + "   |   ".join(last_results)
		res_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		res_hdr.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		res_hdr.add_theme_font_size_override("font_size", 22)
		res_hdr.add_theme_color_override("font_color", Color("#7be0a8"))
		_transition_body.add_child(res_hdr)

	if show_knockout_matchups and not knockout_state.is_empty():
		var kh: Label = Label.new()
		kh.text = "UPCOMING %s MATCHUPS" % String(knockout_state["round_name"])
		kh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		kh.add_theme_font_override("font", FONT_BOLD)
		kh.add_theme_font_size_override("font_size", 26)
		kh.add_theme_color_override("font_color", GOLD_TEXT)
		_transition_body.add_child(kh)

		for m_var: Variant in (knockout_state["matches"] as Array):
			var m: Dictionary = m_var as Dictionary
			var ln: String = String((team_by_id[int(m["left_team"])] as Dictionary)["name"])
			var rn: String = String((team_by_id[int(m["right_team"])] as Dictionary)["name"])
			var ml: Label = Label.new()
			ml.text = "%s   vs   %s" % [ln, rn]
			ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			ml.add_theme_font_override("font", FONT_BOLD)
			ml.add_theme_font_size_override("font_size", 30)
			ml.add_theme_color_override("font_color", TEXT_WHITE)
			_transition_body.add_child(ml)

		var byes: Array = knockout_state.get("bye_teams", []) as Array
		if not byes.is_empty():
			var b_names: PackedStringArray = PackedStringArray()
			for b_v: Variant in byes:
				b_names.append(String((team_by_id[int(b_v)] as Dictionary)["name"]))
			var bl: Label = Label.new()
			bl.text = "Top-Seed Bye into Next Round: " + ", ".join(b_names)
			bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			bl.add_theme_font_size_override("font_size", 22)
			bl.add_theme_color_override("font_color", GOLD_TEXT)
			_transition_body.add_child(bl)
	else:
		var sh: Label = Label.new()
		sh.text = "ROUND ROBIN STANDINGS"
		sh.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sh.add_theme_font_override("font", FONT_BOLD)
		sh.add_theme_font_size_override("font_size", 24)
		sh.add_theme_color_override("font_color", GOLD_TEXT)
		_transition_body.add_child(sh)

		var all_tids: Array[int] = []
		for t: Dictionary in teams:
			all_tids.append(int(t["team_id"]))
		var ranked: Array[int] = BasketballRules.rank_round_robin_standings(all_tids, rr_stats)
		for idx: int in range(ranked.size()):
			var tid: int = ranked[idx]
			var td: Dictionary = team_by_id[tid] as Dictionary
			var st: Dictionary = rr_stats.get(tid, {}) as Dictionary
			var diff: int = int(st.get("points_for", 0)) - int(st.get("points_against", 0))
			var rl: Label = Label.new()
			rl.text = "#%d   %s   —   %dW - %dL   (%+d pts)" % [
				idx + 1,
				String(td["name"]),
				int(st.get("wins", 0)),
				int(st.get("losses", 0)),
				diff,
			]
			rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rl.add_theme_font_override("font", FONT_BOLD)
			rl.add_theme_font_size_override("font_size", 24)
			rl.add_theme_color_override("font_color", GOLD_TEXT if idx == 0 else TEXT_WHITE)
			_transition_body.add_child(rl)

	_transition_overlay.visible = true


func _hide_transition_screen() -> void:
	if _transition_overlay != null:
		_transition_overlay.visible = false


func _show_banner(text: String, accent: Color, hold_sec: float = 1.40) -> void:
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
