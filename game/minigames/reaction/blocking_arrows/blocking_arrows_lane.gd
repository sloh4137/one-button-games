class_name BlockingArrowsLane
extends Node2D
## One player's private Blocking Arrows lane inside a SplitScreen ROWS SubViewport
## (Story #3, Milestone G9).
##
## Uses the exact same authored lane height (270u) and SplitScreen ROWS strategy
## as RunnerLane:
##   - Left: wooden target wall where missed arrows embed and accumulate across all 5 cycles.
##   - Left-center: player facing right, slashing incoming arrows into two tumbling halves.
##   - Right: archery instructor cycling through IDLE -> DRAW BOW -> FIRE ("GO!").
##   - No flying arrow path is shown — only the instantaneous cut or wall-embedded result.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_BG: Texture2D = preload("res://art/background/blocking_arrows_bg.png")
const TEX_WALL: Texture2D = preload("res://art/objects/blocking_arrows_wall.png")
const TEX_INSTRUCTOR_IDLE: Texture2D = preload("res://art/objects/blocking_arrows_instructor_idle.png")
const TEX_INSTRUCTOR_DRAW: Texture2D = preload("res://art/objects/blocking_arrows_instructor_draw.png")
const TEX_INSTRUCTOR_FIRE: Texture2D = preload("res://art/objects/blocking_arrows_instructor_fire.png")
const TEX_ARROW: Texture2D = preload("res://art/objects/blocking_arrows_arrow.png")
const TEX_ARROW_FRONT: Texture2D = preload("res://art/objects/blocking_arrows_arrow_half_front.png")
const TEX_ARROW_BACK: Texture2D = preload("res://art/objects/blocking_arrows_arrow_half_back.png")
const TEX_SLASH: Texture2D = preload("res://art/objects/blocking_arrows_slash.png")

const INK_COLOR: Color = Color(0.14, 0.14, 0.18, 1.0)
const COLOR_HIT: Color = Color("#45b854")
const COLOR_MISS: Color = Color("#d9483b")
const COLOR_EARLY: Color = Color("#e08b26")
const COLOR_GO: Color = Color("#f2c94c")
const COLOR_PIP_PENDING: Color = Color(0.70, 0.72, 0.76, 0.85)

const BASE_CHAR_SCALE: float = 0.42
const GROUND_Y_FRAC: float = 0.355  # Matches RunnerLane (+96u in a 270u lane)

## Vertical offsets (above ground) and slight tilt angles for up to 5 embedded arrows in the wall.
const WALL_SLOT_HEIGHTS: Array[float] = [44.0, 74.0, 104.0, 58.0, 89.0]
const WALL_SLOT_ANGLES: Array[float] = [-0.07, 0.05, -0.04, 0.09, -0.09]


class EmbeddedArrow extends RefCounted:
	var cycle_index: int = 0
	var height_above_ground: float = 70.0
	var base_angle: float = 0.0
	var wobble_age: float = 0.0
	var wobble_dur: float = 0.28


class CutArrowHalf extends RefCounted:
	var is_front: bool = true
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var rot: float = 0.0
	var ang_vel: float = 0.0
	var age: float = 0.0
	var lifetime: float = 0.75


class SparkPuff extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var radius: float = 5.0
	var age: float = 0.0
	var lifetime: float = 0.32
	var color: Color = Color.WHITE


var player: Player = null
var lane_height: float = 270.0
var visible_width: float = 960.0
var total_cycles: int = ReactionRules.DEFAULT_CYCLES

var is_ready_practice: bool = false
var current_phase: ReactionRules.CyclePhase = ReactionRules.CyclePhase.IDLE
var current_cycle_index: int = 0

## Persistent arrows stuck in the wall behind the player across all cycles.
var embedded_arrows: Array[EmbeddedArrow] = []
## Per-cycle pip status: ReactionRules.Outcome values for cycles 0..total_cycles-1.
var cycle_outcomes: Array[int] = []

var _camera: Camera2D = null
var _character: PartyCharacter = null
var _go_label: Label = null
var _feedback_label: Label = null

var _ground_y: float = 96.0
var _wall_left_x: float = -430.0
var _wall_w: float = 56.0
var _wall_h: float = 178.0
var _player_x: float = -260.0
var _instructor_x: float = 360.0
var _bg_tint: Color = Color.WHITE

var _draw_elapsed: float = 0.0
var _slash_timer: float = 0.0
var _slash_is_whiff: bool = false
var _lunge_timer: float = 0.0
var _flinch_timer: float = 0.0
var _go_flash_timer: float = 0.0
var _go_label_timer: float = 0.0
var _go_label_pop: float = 0.0
var _hit_flash_timer: float = 0.0
var _miss_flash_timer: float = 0.0
var _ready_hop_y: float = 0.0
var _ready_hop_vy: float = 0.0
var _feedback_pop: float = 0.0

var _cut_halves: Array[CutArrowHalf] = []
var _puffs: Array[SparkPuff] = []
var _fx_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_fx_rng.randomize()
	_ensure_nodes()


func setup_lane(p_player: Player, p_lane_height: float, p_visible_width: float) -> void:
	player = p_player
	lane_height = maxf(120.0, p_lane_height)
	visible_width = maxf(240.0, p_visible_width)
	_ensure_nodes()

	is_ready_practice = false
	current_phase = ReactionRules.CyclePhase.IDLE
	current_cycle_index = 0
	embedded_arrows.clear()
	_cut_halves.clear()
	_puffs.clear()
	_reset_cycle_pips(total_cycles)

	_draw_elapsed = 0.0
	_slash_timer = 0.0
	_slash_is_whiff = false
	_lunge_timer = 0.0
	_flinch_timer = 0.0
	_go_flash_timer = 0.0
	_go_label_timer = 0.0
	_go_label_pop = 0.0
	_hit_flash_timer = 0.0
	_miss_flash_timer = 0.0
	_ready_hop_y = 0.0
	_ready_hop_vy = 0.0
	_feedback_pop = 0.0

	_ground_y = lane_height * GROUND_Y_FRAC
	_update_anchors()

	if player != null:
		_bg_tint = Color.WHITE.lerp(player.color, 0.07)
		player.apply_to_character(_character, Players.get_hat_texture(player.hat_id) if Players != null else null)
		_character.player_number = 0
	else:
		_bg_tint = Color.WHITE

	_character.rotation = 0.0
	_character.scale = Vector2(BASE_CHAR_SCALE, BASE_CHAR_SCALE)
	_character.position = Vector2(_player_x, _ground_y)
	_character.set_facing(false)
	_character.play_anim(&"idle")
	_clear_feedback_text()
	_hide_go_label()
	queue_redraw()


func configure_cycles(p_total_cycles: int) -> void:
	total_cycles = maxi(1, p_total_cycles)
	_reset_cycle_pips(total_cycles)
	queue_redraw()


func on_lane_viewport_resized(vis_w: float, vis_h: float) -> void:
	visible_width = maxf(240.0, vis_w)
	lane_height = maxf(120.0, vis_h)
	_ground_y = lane_height * GROUND_Y_FRAC
	_update_anchors()
	_sync_character_transform()
	_position_labels()
	queue_redraw()


func get_lane_camera() -> Camera2D:
	_ensure_nodes()
	return _camera


func set_ready_practice(enabled: bool) -> void:
	is_ready_practice = enabled
	if enabled:
		current_phase = ReactionRules.CyclePhase.IDLE
		_clear_feedback_text()
	else:
		_ready_hop_y = 0.0
		_ready_hop_vy = 0.0
		_slash_timer = 0.0
		_lunge_timer = 0.0
		if _character != null:
			_character.play_anim(&"idle")
	_sync_character_transform()
	queue_redraw()


func get_ready_world_center() -> Vector2:
	return Vector2(_player_x, _ground_y - 44.0)


func get_ready_world_square_size() -> float:
	return 126.0


func trigger_ready_tap() -> void:
	_slash_timer = 0.18
	_slash_is_whiff = false
	_lunge_timer = 0.16
	_ready_hop_vy = -240.0
	if _character != null:
		_character.play_anim(&"jump")
	var col: Color = player.color.lightened(0.35) if player != null else Color.WHITE
	_spawn_sparks(Vector2(_player_x + 42.0, _ground_y - 46.0), 5, col)
	queue_redraw()


func get_embedded_arrow_count() -> int:
	return embedded_arrows.size()


# ---------------------------------------------------------------------------
# Synchronized Cycle Phase Transitions
# ---------------------------------------------------------------------------

func begin_idle(cycle_idx: int) -> void:
	current_cycle_index = cycle_idx
	current_phase = ReactionRules.CyclePhase.IDLE
	_draw_elapsed = 0.0
	_flinch_timer = 0.0
	_hide_go_label()
	_clear_feedback_text()
	if _character != null:
		_character.play_anim(&"idle")
	queue_redraw()


func begin_draw(cycle_idx: int) -> void:
	current_cycle_index = cycle_idx
	current_phase = ReactionRules.CyclePhase.DRAW
	_draw_elapsed = 0.0
	_hide_go_label()
	_clear_feedback_text()
	if _character != null:
		_character.play_anim(&"idle")
	queue_redraw()


func begin_fire_go(cycle_idx: int) -> void:
	current_cycle_index = cycle_idx
	current_phase = ReactionRules.CyclePhase.GO_ACTIVE
	_go_flash_timer = 0.42
	# Show bold "GO" right inside this lane unless the player already flinched early.
	if _feedback_label == null or not _feedback_label.visible:
		_show_go_label()
	queue_redraw()


func enter_result_hold() -> void:
	current_phase = ReactionRules.CyclePhase.RESULT_HOLD
	_hide_go_label()
	queue_redraw()


# ---------------------------------------------------------------------------
# Per-Player Instant Outcomes
# ---------------------------------------------------------------------------

## Player pressed within the hit window: cut the arrow cleanly in half right in front!
func show_hit_cut(cycle_idx: int, reaction_ms: float) -> void:
	_set_cycle_pip(cycle_idx, ReactionRules.Outcome.HIT)
	_slash_timer = 0.24
	_slash_is_whiff = false
	_lunge_timer = 0.20
	_hit_flash_timer = 0.30
	_spawn_cut_halves()
	_spawn_sparks(Vector2(_player_x + 46.0, _ground_y - 54.0), 10, Color("#ffe169"))
	if _character != null:
		_character.play_anim(&"jump")
	_set_feedback_text(ReactionRules.format_outcome_text(ReactionRules.Outcome.HIT, reaction_ms), COLOR_HIT)
	queue_redraw()


## Player flinched early during bow draw (locked out of this cycle).
func show_early_flinch(cycle_idx: int) -> void:
	_set_cycle_pip(cycle_idx, ReactionRules.Outcome.EARLY)
	_flinch_timer = 0.42
	_slash_timer = 0.14
	_slash_is_whiff = true
	if _character != null:
		_character.play_anim(&"flail")
	_set_feedback_text(ReactionRules.format_outcome_text(ReactionRules.Outcome.EARLY), COLOR_EARLY)
	queue_redraw()


## Arrow embeds in the wall behind the player (and stays for all remaining cycles).
func embed_arrow_in_wall(cycle_idx: int, outcome: ReactionRules.Outcome, reaction_ms: float = -1.0) -> void:
	# Guard against double-embedding for the same cycle.
	var already_embedded: bool = false
	for ea: EmbeddedArrow in embedded_arrows:
		if ea.cycle_index == cycle_idx:
			already_embedded = true
			break

	if not already_embedded:
		var slot: int = embedded_arrows.size()
		var ea: EmbeddedArrow = EmbeddedArrow.new()
		ea.cycle_index = cycle_idx
		ea.height_above_ground = WALL_SLOT_HEIGHTS[slot % WALL_SLOT_HEIGHTS.size()]
		ea.base_angle = WALL_SLOT_ANGLES[slot % WALL_SLOT_ANGLES.size()]
		ea.wobble_age = 0.0
		ea.wobble_dur = 0.30
		embedded_arrows.append(ea)

		_miss_flash_timer = 0.32
		var impact_pos: Vector2 = Vector2(_wall_left_x + _wall_w, _ground_y - ea.height_above_ground)
		_spawn_sparks(impact_pos, 7, Color(0.84, 0.66, 0.44, 0.95))

	if outcome != ReactionRules.Outcome.PENDING:
		_set_cycle_pip(cycle_idx, outcome)
		var col: Color = COLOR_EARLY if outcome == ReactionRules.Outcome.EARLY else COLOR_MISS
		_set_feedback_text(ReactionRules.format_outcome_text(outcome, reaction_ms), col)
	queue_redraw()


## Player pressed late (after hit window, within 2 seconds): show late whiff + timing!
func show_late_miss_timing(cycle_idx: int, reaction_ms: float) -> void:
	_set_cycle_pip(cycle_idx, ReactionRules.Outcome.MISS_TIMED)
	_slash_timer = 0.16
	_slash_is_whiff = true
	_lunge_timer = 0.12
	_set_feedback_text(ReactionRules.format_outcome_text(ReactionRules.Outcome.MISS_TIMED, reaction_ms), COLOR_MISS)
	queue_redraw()


## Player did not press within the 2-second window: show plain "Miss".
func show_no_press_miss(cycle_idx: int) -> void:
	_set_cycle_pip(cycle_idx, ReactionRules.Outcome.MISS_NO_PRESS)
	_set_feedback_text(ReactionRules.format_outcome_text(ReactionRules.Outcome.MISS_NO_PRESS), COLOR_MISS)
	queue_redraw()


func trigger_victory_celebration(is_winner: bool) -> void:
	if _character != null:
		_character.play_anim(&"dance" if is_winner else &"idle")
	queue_redraw()


# ---------------------------------------------------------------------------
# Per-Frame Visual Stepping
# ---------------------------------------------------------------------------

func step_visuals(delta: float) -> void:
	var dt: float = maxf(0.0, delta)
	var needs_redraw: bool = false

	if current_phase == ReactionRules.CyclePhase.DRAW:
		_draw_elapsed += dt
		needs_redraw = true

	if _slash_timer > 0.0:
		_slash_timer = maxf(0.0, _slash_timer - dt)
		needs_redraw = true
	if _lunge_timer > 0.0:
		_lunge_timer = maxf(0.0, _lunge_timer - dt)
		needs_redraw = true
	if _flinch_timer > 0.0:
		_flinch_timer = maxf(0.0, _flinch_timer - dt)
		if _flinch_timer <= 0.0 and _character != null and current_phase != ReactionRules.CyclePhase.RESULT_HOLD:
			_character.play_anim(&"idle")
		needs_redraw = true
	if _go_flash_timer > 0.0:
		_go_flash_timer = maxf(0.0, _go_flash_timer - dt)
		needs_redraw = true
	if _go_label_timer > 0.0:
		_go_label_timer = maxf(0.0, _go_label_timer - dt)
		if _go_label_pop > 0.0:
			_go_label_pop = maxf(0.0, _go_label_pop - dt * 6.5)
		_sync_go_label()
	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(0.0, _hit_flash_timer - dt)
		needs_redraw = true
	if _miss_flash_timer > 0.0:
		_miss_flash_timer = maxf(0.0, _miss_flash_timer - dt)
		needs_redraw = true
	if _feedback_pop > 0.0:
		_feedback_pop = maxf(0.0, _feedback_pop - dt * 5.0)
		_sync_label_pop()

	# Ready Check practice hop physics
	if _ready_hop_y < 0.0 or _ready_hop_vy < 0.0:
		_ready_hop_vy += 1200.0 * dt
		_ready_hop_y += _ready_hop_vy * dt
		if _ready_hop_y >= 0.0:
			_ready_hop_y = 0.0
			_ready_hop_vy = 0.0
			if _character != null:
				_character.play_anim(&"idle")
		needs_redraw = true

	# Embedded arrow impact wobble
	for ea: EmbeddedArrow in embedded_arrows:
		if ea.wobble_age < ea.wobble_dur:
			ea.wobble_age = minf(ea.wobble_dur, ea.wobble_age + dt)
			needs_redraw = true

	# Tumbling cut arrow halves
	if not _cut_halves.is_empty():
		needs_redraw = true
		for i: int in range(_cut_halves.size() - 1, -1, -1):
			var h: CutArrowHalf = _cut_halves[i]
			h.age += dt
			if h.age >= h.lifetime:
				_cut_halves.remove_at(i)
			else:
				h.vel.y += 780.0 * dt
				h.pos += h.vel * dt
				h.rot += h.ang_vel * dt

	# Sparks / wood chips
	if not _puffs.is_empty():
		needs_redraw = true
		for i: int in range(_puffs.size() - 1, -1, -1):
			var p: SparkPuff = _puffs[i]
			p.age += dt
			if p.age >= p.lifetime:
				_puffs.remove_at(i)
			else:
				p.pos += p.vel * dt
				p.vel *= exp(-4.5 * dt)

	_sync_character_transform()
	if needs_redraw:
		queue_redraw()


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

func _draw() -> void:
	var half_w: float = maxf(visible_width * 0.5 + 40.0, 260.0)
	var half_h: float = maxf(lane_height * 0.5 + 20.0, 150.0)

	# 1. Lane dojo background (tiled cleanly across any aspect ratio)
	if TEX_BG != null:
		var bg_h: float = half_h * 2.0
		var bg_w: float = bg_h * (float(TEX_BG.get_width()) / maxf(1.0, float(TEX_BG.get_height())))
		var x_bg: float = -half_w
		while x_bg < half_w:
			draw_texture_rect(TEX_BG, Rect2(x_bg, -half_h, bg_w, bg_h), false, _bg_tint)
			x_bg += bg_w
	else:
		draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), _bg_tint, true)

	# Ground line highlight
	draw_line(Vector2(-half_w, _ground_y), Vector2(half_w, _ground_y), INK_COLOR, 3.0, true)

	# 2. Wooden target wall behind the player (on the left)
	var wall_rect: Rect2 = Rect2(_wall_left_x, _ground_y - _wall_h, _wall_w, _wall_h)
	if TEX_WALL != null:
		draw_texture_rect(TEX_WALL, wall_rect, false, Color.WHITE)
	else:
		draw_rect(wall_rect, Color(0.68, 0.52, 0.35, 1.0), true)
		draw_rect(wall_rect, INK_COLOR, false, 3.0)

	# 3. Persistent embedded arrows stuck in the wall from all missed cycles
	var wall_face_x: float = _wall_left_x + _wall_w
	for ea: EmbeddedArrow in embedded_arrows:
		var wobble: float = 0.0
		if ea.wobble_age < ea.wobble_dur:
			var wt: float = ea.wobble_age / maxf(0.01, ea.wobble_dur)
			wobble = sin(wt * TAU * 3.5) * (1.0 - wt) * 0.16
		var pivot: Vector2 = Vector2(wall_face_x - 10.0, _ground_y - ea.height_above_ground)
		var arr_w: float = 68.0
		var arr_h: float = 25.0
		draw_set_transform(pivot, ea.base_angle + wobble, Vector2.ONE)
		var r: Rect2 = Rect2(-6.0, -arr_h * 0.5, arr_w, arr_h)
		if TEX_ARROW != null:
			draw_texture_rect(TEX_ARROW, r, false, Color.WHITE)
		else:
			draw_line(Vector2(-6.0, 0.0), Vector2(arr_w - 6.0, 0.0), INK_COLOR, 5.0, true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 4. Ground shadows under player and instructor
	draw_set_transform(Vector2(_player_x, _ground_y + 4.0), 0.0, Vector2(24.0, 5.5))
	draw_circle(Vector2.ZERO, 1.0, Color(0.14, 0.14, 0.18, 0.24))
	draw_set_transform(Vector2(_instructor_x, _ground_y + 4.0), 0.0, Vector2(30.0, 6.0))
	draw_circle(Vector2.ZERO, 1.0, Color(0.14, 0.14, 0.18, 0.24))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 5. Archery instructor on the right side of the lane
	var inst_tex: Texture2D = TEX_INSTRUCTOR_IDLE
	var inst_jitter: Vector2 = Vector2.ZERO
	match current_phase:
		ReactionRules.CyclePhase.DRAW:
			inst_tex = TEX_INSTRUCTOR_DRAW
			# Subtle growing bowstring tension tremble
			var amp: float = clampf(0.8 + _draw_elapsed * 0.45, 0.8, 2.4)
			inst_jitter = Vector2(sin(_draw_elapsed * 42.0) * amp, cos(_draw_elapsed * 37.0) * amp * 0.5)
		ReactionRules.CyclePhase.GO_ACTIVE, ReactionRules.CyclePhase.RESULT_HOLD:
			inst_tex = TEX_INSTRUCTOR_FIRE
		_:
			inst_tex = TEX_INSTRUCTOR_IDLE

	var inst_w: float = 96.0
	var inst_h: float = 144.0
	var inst_rect: Rect2 = Rect2(
		_instructor_x - inst_w * 0.5 + inst_jitter.x,
		_ground_y - inst_h + inst_jitter.y,
		inst_w,
		inst_h,
	)
	if inst_tex != null:
		draw_texture_rect(inst_tex, inst_rect, false, Color.WHITE)
	else:
		draw_rect(inst_rect, Color(0.58, 0.68, 0.80, 1.0), true)

	# 6. Sword slash arc in front of the player
	if _slash_timer > 0.0 and TEX_SLASH != null:
		var a: float = clampf(_slash_timer / 0.24, 0.0, 1.0)
		var slash_col: Color = Color(0.76, 0.78, 0.84, 0.55 * a) if _slash_is_whiff else Color(1.0, 0.96, 0.72, 0.95 * a)
		if not _slash_is_whiff and player != null:
			slash_col = Color.WHITE.lerp(player.color.lightened(0.35), 0.35)
			slash_col.a = 0.95 * a
		var slash_sz: float = 112.0 * (1.0 + (1.0 - a) * 0.16)
		var slash_center: Vector2 = Vector2(_player_x + 42.0, _ground_y - 52.0)
		draw_texture_rect(
			TEX_SLASH,
			Rect2(slash_center.x - slash_sz * 0.5, slash_center.y - slash_sz * 0.5, slash_sz, slash_sz),
			false,
			slash_col,
		)

	# 7. Cut arrow halves tumbling away (instant result on Hit!)
	for h: CutArrowHalf in _cut_halves:
		var a: float = clampf(1.0 - (h.age / maxf(0.01, h.lifetime)) * 0.75, 0.0, 1.0)
		var tex: Texture2D = TEX_ARROW_FRONT if h.is_front else TEX_ARROW_BACK
		var hw: float = 48.0
		var hh: float = 28.0
		draw_set_transform(h.pos, h.rot, Vector2.ONE)
		if tex != null:
			draw_texture_rect(tex, Rect2(-hw * 0.5, -hh * 0.5, hw, hh), false, Color(1.0, 1.0, 1.0, a))
		else:
			draw_rect(Rect2(-hw * 0.5, -hh * 0.5, hw, hh), Color(0.75, 0.54, 0.32, a), true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 8. Spark / splinter puffs
	for p: SparkPuff in _puffs:
		var a: float = clampf(1.0 - (p.age / maxf(0.01, p.lifetime)), 0.0, 1.0)
		var col: Color = Color(p.color.r, p.color.g, p.color.b, p.color.a * a)
		draw_circle(p.pos, p.radius * (0.5 + 0.6 * a), col)

	# 9. Cycle tracker pips (top-right inside lane, clear of top-left PlayerBadge)
	_draw_cycle_pips()

	# 10. Subtle full-lane reaction flashes
	if _go_flash_timer > 0.0:
		var ga: float = (_go_flash_timer / 0.42) * 0.22
		draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), Color(1.0, 0.88, 0.36, ga), true)
	if _hit_flash_timer > 0.0:
		var ha: float = (_hit_flash_timer / 0.30) * 0.20
		draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), Color(0.32, 0.90, 0.44, ha), true)
	if _miss_flash_timer > 0.0:
		var ma: float = (_miss_flash_timer / 0.32) * 0.24
		draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), Color(0.95, 0.28, 0.22, ma), true)


func _draw_cycle_pips() -> void:
	if cycle_outcomes.is_empty():
		return
	var pip_r: float = 8.0
	var gap: float = 22.0
	var total_w: float = float(cycle_outcomes.size() - 1) * gap
	var right_x: float = visible_width * 0.5 - 22.0
	var start_x: float = right_x - total_w
	var y_pos: float = -lane_height * 0.5 + 22.0

	for i: int in range(cycle_outcomes.size()):
		var cx: float = start_x + float(i) * gap
		var oc: int = cycle_outcomes[i]
		var fill: Color = COLOR_PIP_PENDING
		if oc == ReactionRules.Outcome.HIT:
			fill = COLOR_HIT
		elif oc == ReactionRules.Outcome.EARLY:
			fill = COLOR_EARLY
		elif oc == ReactionRules.Outcome.MISS_TIMED or oc == ReactionRules.Outcome.MISS_NO_PRESS:
			fill = COLOR_MISS
		elif i == current_cycle_index and not is_ready_practice:
			fill = COLOR_GO
		draw_circle(Vector2(cx, y_pos), pip_r + 2.0, INK_COLOR)
		draw_circle(Vector2(cx, y_pos), pip_r, fill)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _reset_cycle_pips(count: int) -> void:
	cycle_outcomes.clear()
	for _i: int in range(maxi(1, count)):
		cycle_outcomes.append(ReactionRules.Outcome.PENDING)


func _set_cycle_pip(cycle_idx: int, outcome: ReactionRules.Outcome) -> void:
	if cycle_idx >= 0 and cycle_idx < cycle_outcomes.size():
		cycle_outcomes[cycle_idx] = outcome


func _spawn_cut_halves() -> void:
	var cut_origin: Vector2 = Vector2(_player_x + 44.0, _ground_y - 54.0)

	var front: CutArrowHalf = CutArrowHalf.new()
	front.is_front = true
	front.pos = cut_origin + Vector2(-14.0, -4.0)
	front.vel = Vector2(-115.0, -175.0)
	front.rot = -0.18
	front.ang_vel = -6.8
	front.lifetime = 0.80
	_cut_halves.append(front)

	var back: CutArrowHalf = CutArrowHalf.new()
	back.is_front = false
	back.pos = cut_origin + Vector2(18.0, 2.0)
	back.vel = Vector2(125.0, -145.0)
	back.rot = 0.22
	back.ang_vel = 7.4
	back.lifetime = 0.80
	_cut_halves.append(back)


func _spawn_sparks(origin: Vector2, count: int, col: Color) -> void:
	for i: int in range(count):
		var p: SparkPuff = SparkPuff.new()
		var ang: float = _fx_rng.randf_range(0.0, TAU)
		var spd: float = _fx_rng.randf_range(45.0, 145.0)
		p.pos = origin + Vector2(_fx_rng.randf_range(-5.0, 5.0), _fx_rng.randf_range(-5.0, 5.0))
		p.vel = Vector2(cos(ang) * spd, sin(ang) * spd - 35.0)
		p.radius = _fx_rng.randf_range(3.5, 7.0)
		p.lifetime = _fx_rng.randf_range(0.22, 0.36)
		p.color = col
		_puffs.append(p)


func _update_anchors() -> void:
	var left_edge: float = -visible_width * 0.5
	var right_edge: float = visible_width * 0.5

	_wall_w = 54.0
	_wall_h = 182.0
	var wall_pad: float = clampf(visible_width * 0.025, 8.0, 72.0)
	_wall_left_x = left_edge + wall_pad

	var wall_right_x: float = _wall_left_x + _wall_w
	var player_gap: float = clampf(visible_width * 0.14, 88.0, 170.0)
	_player_x = wall_right_x + player_gap

	var inst_pad: float = clampf(visible_width * 0.09, 58.0, 170.0)
	_instructor_x = right_edge - inst_pad
	if _instructor_x < _player_x + 150.0:
		_instructor_x = _player_x + 150.0

	_position_labels()


func _sync_character_transform() -> void:
	if _character == null:
		return
	var lunge_x: float = 0.0
	var sx: float = BASE_CHAR_SCALE
	var sy: float = BASE_CHAR_SCALE
	var rot: float = 0.0

	if _lunge_timer > 0.0:
		var lt: float = _lunge_timer / 0.20
		lunge_x = 18.0 * sin(lt * PI)
		sx = BASE_CHAR_SCALE * (1.0 + 0.10 * lt)
		sy = BASE_CHAR_SCALE * (1.0 - 0.08 * lt)
	elif _flinch_timer > 0.0:
		var ft: float = _flinch_timer / 0.42
		lunge_x = -8.0 * ft + sin(ft * TAU * 4.0) * 3.0
		rot = -0.14 * ft

	_character.position = Vector2(_player_x + lunge_x, _ground_y + _ready_hop_y)
	_character.scale = Vector2(sx, sy)
	_character.rotation = rot


func _set_feedback_text(text: String, col: Color) -> void:
	_hide_go_label()
	if _feedback_label == null:
		return
	_feedback_label.text = text
	_feedback_label.add_theme_color_override("font_color", col)
	_feedback_label.visible = text != ""
	_feedback_pop = 1.0
	_position_labels()
	_sync_label_pop()


func _show_go_label() -> void:
	if _go_label == null:
		return
	_go_label_timer = 0.65
	_go_label_pop = 1.0
	_go_label.visible = true
	_go_label.modulate.a = 1.0
	_position_labels()
	_sync_go_label()


func _hide_go_label() -> void:
	_go_label_timer = 0.0
	_go_label_pop = 0.0
	if _go_label != null:
		_go_label.visible = false
		_go_label.modulate.a = 1.0
		_go_label.scale = Vector2.ONE


func _sync_go_label() -> void:
	if _go_label == null or not _go_label.visible:
		return
	var sc: float = 1.0 + 0.35 * _go_label_pop
	_go_label.scale = Vector2(sc, sc)
	if _go_label_timer <= 0.0:
		_go_label.visible = false
	elif _go_label_timer < 0.22:
		_go_label.modulate.a = clampf(_go_label_timer / 0.22, 0.0, 1.0)
	else:
		_go_label.modulate.a = 1.0


func _clear_feedback_text() -> void:
	if _feedback_label != null:
		_feedback_label.text = ""
		_feedback_label.visible = false


func _position_labels() -> void:
	# Anchor GO & feedback prominently between the player and instructor (clamped near player on ultra-wide rows).
	var mid_x: float = minf((_player_x + _instructor_x) * 0.5, _player_x + 220.0)
	if _feedback_label != null:
		var box_w: float = 340.0
		_feedback_label.size = Vector2(box_w, 54.0)
		_feedback_label.position = Vector2(mid_x - box_w * 0.5, _ground_y - 146.0)
		_feedback_label.pivot_offset = _feedback_label.size * 0.5
	if _go_label != null:
		var go_w: float = 240.0
		var go_h: float = 96.0
		_go_label.size = Vector2(go_w, go_h)
		_go_label.position = Vector2(mid_x - go_w * 0.5, _ground_y - 166.0)
		_go_label.pivot_offset = _go_label.size * 0.5


func _sync_label_pop() -> void:
	if _feedback_label == null:
		return
	var sc: float = 1.0 + 0.22 * _feedback_pop
	_feedback_label.scale = Vector2(sc, sc)


func _ensure_nodes() -> void:
	if _camera == null:
		_camera = Camera2D.new()
		_camera.name = "LaneCamera"
		_camera.position = Vector2.ZERO
		add_child(_camera)
		_camera.make_current()

	if _character == null:
		_character = CHARACTER_SCENE.instantiate() as PartyCharacter
		_character.name = "ReactionChar"
		_character.player_number = 0
		_character.z_index = 5
		add_child(_character)

	if _go_label == null:
		_go_label = Label.new()
		_go_label.name = "GoLabel"
		_go_label.text = "GO"
		_go_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_go_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_go_label.z_index = 14
		_go_label.add_theme_font_override("font", FONT_BOLD)
		_go_label.add_theme_font_size_override("font_size", 78)
		_go_label.add_theme_color_override("font_color", COLOR_GO)
		_go_label.add_theme_color_override("font_outline_color", INK_COLOR)
		_go_label.add_theme_constant_override("outline_size", 11)
		_go_label.visible = false
		add_child(_go_label)

	if _feedback_label == null:
		_feedback_label = Label.new()
		_feedback_label.name = "FeedbackLabel"
		_feedback_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_feedback_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_feedback_label.z_index = 12
		_feedback_label.add_theme_font_override("font", FONT_BOLD)
		_feedback_label.add_theme_font_size_override("font_size", 38)
		_feedback_label.add_theme_color_override("font_color", COLOR_HIT)
		_feedback_label.add_theme_color_override("font_outline_color", INK_COLOR)
		_feedback_label.add_theme_constant_override("outline_size", 7)
		_feedback_label.visible = false
		add_child(_feedback_label)
