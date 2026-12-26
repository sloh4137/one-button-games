class_name CuttingLogsPod
extends Node2D
## One pod's rectangular SubViewport for Cutting Logs (game-plan Section 6b & G8).
##
## Layout inside each pod rectangle (authored at fixed height = 450 units):
##   - Left side: 1 to 4 stacked neutral horizontal lanes (one per joined player
##     in this pod), each holding that player's PartyCharacter, chopping block,
##     pulsing beat hit-zone, sword slash effect, cached score label, and pooled
##     floating judgment label.
##   - Right side: one NPC thrower character launching player-colored logs (and
##     distinct bombs) along player-colored parabolic arcs into each player's lane.
##
## Performance notes:
##   - Zero `draw_string` / `draw_string_outline` calls inside `_draw()`: score
##     HUDs and floating judgment popups use pre-allocated cached `Label` nodes
##     with drop shadows (avoiding per-frame variable-font outline rasterization
##     across 8 zoomed SubViewports when 32 players hit simultaneously).
##   - `_draw()` groups draw calls by texture/primitive with `antialiased = false`
##     and uses a per-lane active-note cursor for O(active) per-frame work.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_BG: Texture2D = preload("res://art/background/cutting_logs_bg.png")
const TEX_LANE: Texture2D = preload("res://art/objects/cutting_logs_lane.png")
const TEX_BLOCK: Texture2D = preload("res://art/objects/cutting_logs_block.png")
const TEX_HIT_ZONE: Texture2D = preload("res://art/objects/cutting_logs_hit_zone.png")
const TEX_LOG: Texture2D = preload("res://art/objects/cutting_logs_log.png")
const TEX_LOG_HALF: Texture2D = preload("res://art/objects/cutting_logs_log_half.png")
const TEX_BOMB: Texture2D = preload("res://art/objects/cutting_logs_bomb.png")
const TEX_EXPLOSION: Texture2D = preload("res://art/objects/cutting_logs_explosion.png")
const TEX_SLASH: Texture2D = preload("res://art/objects/cutting_logs_slash.png")
const TEX_NPC_IDLE: Texture2D = preload("res://art/objects/cutting_logs_npc_idle.png")
const TEX_NPC_THROW: Texture2D = preload("res://art/objects/cutting_logs_npc_throw.png")

const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const LANE_BORDER_NEUTRAL: Color = Color(0.56, 0.54, 0.50, 0.90)
const BOMB_RED: Color = Color("#e04538")
const BOMB_GOLD: Color = Color("#f6ba3e")


class LaneState extends RefCounted:
	var player: Player = null
	var pid: int = -1
	var canonical_lane: int = 0    # 0..3 matching player.button_index
	var row_index: int = 0         # 0..(K-1) stacked vertically inside this pod
	var lane_y: float = 0.0
	var lane_height: float = 100.0
	var character: PartyCharacter = null
	var hud_label: Label = null
	var popup_label: Label = null
	var popup_age: float = 99.0
	var popup_lifetime: float = 0.62
	var popup_base_pos: Vector2 = Vector2.ZERO
	var score: int = 0
	var combo: int = 0
	var max_combo: int = 0
	var perfects: int = 0
	var goods: int = 0
	var bads: int = 0
	var misses: int = 0
	var bomb_hits: int = 0
	var resolved_notes: Dictionary = {}   # note.id -> RhythmJudge.Grade
	var next_note_idx: int = 0            # Cursor into chart.get_lane_notes(canonical_lane)
	var slash_timer: float = 0.0
	var slash_accent: Color = Color.WHITE
	var recoil_timer: float = 0.0
	var lunge_timer: float = 0.0
	var hit_flash_timer: float = 0.0
	var hit_flash_color: Color = Color.WHITE


class SlicedHalf extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var rot: float = 0.0
	var ang_vel: float = 0.0
	var color: Color = Color.WHITE
	var size: float = 28.0
	var age: float = 0.0
	var lifetime: float = 0.48


class ExplosionFx extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var age: float = 0.0
	var lifetime: float = 0.40
	var max_size: float = 78.0


var pod_id: int = 0
var pod_height: float = 450.0
var visible_width: float = 800.0
var chart: RhythmChart = null

var is_running: bool = false
var is_ready_practice: bool = false
var is_victory: bool = false

var _camera: Camera2D = null
var _lanes: Array[LaneState] = []
## pid -> LaneState
var _lanes_by_pid: Dictionary = {}
var _spawned_note_ids: Dictionary = {}

var _current_beat: float = 0.0
var _current_sec: float = 0.0
var _beat_phase: float = 0.0
var _npc_throw_timer: float = 0.0

var _char_x: float = -290.0
var _hit_zone_x: float = -182.0
var _npc_x: float = 308.0
var _npc_y: float = 14.0
var _npc_hand_pos: Vector2 = Vector2(268.0, -8.0)

var _sliced_halves: Array[SlicedHalf] = []
var _explosions: Array[ExplosionFx] = []


func _ready() -> void:
	_ensure_camera()


func setup_pod(p_pod_id: int, players: Array[Player], p_height: float, p_visible_width: float) -> void:
	pod_id = p_pod_id
	pod_height = maxf(240.0, p_height)
	visible_width = maxf(360.0, p_visible_width)
	_ensure_camera()

	# Clear any previous lane characters & cached labels
	for ls: LaneState in _lanes:
		if ls.character != null and is_instance_valid(ls.character):
			ls.character.queue_free()
		if ls.hud_label != null and is_instance_valid(ls.hud_label):
			ls.hud_label.queue_free()
		if ls.popup_label != null and is_instance_valid(ls.popup_label):
			ls.popup_label.queue_free()
	_lanes.clear()
	_lanes_by_pid.clear()
	_spawned_note_ids.clear()
	_sliced_halves.clear()
	_explosions.clear()

	is_running = false
	is_ready_practice = false
	is_victory = false
	_current_beat = 0.0
	_current_sec = 0.0
	_beat_phase = 0.0
	_npc_throw_timer = 0.0

	var sorted: Array[Player] = players.duplicate()
	sorted.sort_custom(func(a: Player, b: Player) -> bool:
		if a.button_index != b.button_index:
			return a.button_index < b.button_index
		return a.pid < b.pid
	)

	for i: int in range(sorted.size()):
		var p: Player = sorted[i]
		var ls: LaneState = LaneState.new()
		ls.player = p
		ls.pid = p.pid
		ls.canonical_lane = clampi(p.button_index, 0, 3)
		ls.row_index = i

		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		ch.name = "LogChar_P%d" % p.number
		p.apply_to_character(ch, Players.get_hat_texture(p.hat_id) if Players != null else null)
		ch.player_number = 0
		ch.z_index = 4
		ch.play_anim(&"idle")
		add_child(ch)
		ls.character = ch

		ls.hud_label = _make_cached_label(16, INK_DARK, Color(1.0, 1.0, 1.0, 0.85))
		ls.hud_label.name = "HudLabel_P%d" % p.number
		ls.hud_label.z_index = 6
		add_child(ls.hud_label)

		ls.popup_label = _make_cached_label(20, Color.WHITE, Color(0.08, 0.08, 0.12, 0.92))
		ls.popup_label.name = "PopupLabel_P%d" % p.number
		ls.popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ls.popup_label.size = Vector2(150.0, 30.0)
		ls.popup_label.visible = false
		ls.popup_label.z_index = 8
		add_child(ls.popup_label)

		_lanes.append(ls)
		_lanes_by_pid[p.pid] = ls
		_refresh_lane_hud_text(ls)

	_recompute_geometry()
	queue_redraw()


func configure_chart(p_chart: RhythmChart) -> void:
	chart = p_chart
	_spawned_note_ids.clear()
	for ls: LaneState in _lanes:
		ls.resolved_notes.clear()
		ls.next_note_idx = 0
		ls.score = 0
		ls.combo = 0
		ls.max_combo = 0
		ls.perfects = 0
		ls.goods = 0
		ls.bads = 0
		ls.misses = 0
		ls.bomb_hits = 0
		ls.popup_age = 99.0
		if ls.popup_label != null:
			ls.popup_label.visible = false
		_refresh_lane_hud_text(ls)
	queue_redraw()


func on_pod_viewport_resized(vis_w: float, vis_h: float) -> void:
	visible_width = maxf(360.0, vis_w)
	pod_height = maxf(240.0, vis_h)
	_recompute_geometry()
	queue_redraw()


func get_lane_camera() -> Camera2D:
	_ensure_camera()
	return _camera


func set_ready_practice(enabled: bool) -> void:
	is_ready_practice = enabled
	if enabled:
		for ls: LaneState in _lanes:
			if ls.character != null:
				ls.character.play_anim(&"idle")


func start_round() -> void:
	is_ready_practice = false
	is_running = true
	is_victory = false
	for ls: LaneState in _lanes:
		if ls.character != null:
			ls.character.play_anim(&"idle")


func trigger_finish() -> void:
	is_running = false
	is_victory = true
	for ls: LaneState in _lanes:
		if ls.character != null:
			ls.character.play_anim(&"dance")


## Pure parabolic arc evaluator from `start_pos` (NPC hand) to `target_pos` (player hit zone).
## u = 0.0 -> start_pos; u = 0.5 -> elevated midpoint; u = 1.0 -> target_pos.
static func evaluate_throw_arc(start_pos: Vector2, target_pos: Vector2, u: float, arc_height: float) -> Vector2:
	var base: Vector2 = start_pos.lerp(target_pos, u)
	var lift: float = -4.0 * arc_height * u * (1.0 - u)
	return Vector2(base.x, base.y + lift)


## Returns the world-space anchor and vertical bounds for player `pid` inside
## this pod rectangle so MinigameShell places their Ready square right over them.
func get_player_ready_anchor_world(pid: int) -> Dictionary:
	var ls: LaneState = _lanes_by_pid.get(pid, null) as LaneState
	if ls == null:
		return {}
	var half_w: float = visible_width * 0.5
	var center: Vector2 = Vector2(_char_x, ls.lane_y)
	var side: float = clampf(ls.lane_height * 0.94, 62.0, 124.0)
	return {
		"center": center,
		"size": side,
		"lane_top_left": Vector2(-half_w, ls.lane_y - ls.lane_height * 0.5),
		"lane_bottom_right": Vector2(half_w, ls.lane_y + ls.lane_height * 0.5),
	}


func get_lane_state(pid: int) -> LaneState:
	return _lanes_by_pid.get(pid, null) as LaneState


func get_resolved_map(pid: int) -> Dictionary:
	var ls: LaneState = _lanes_by_pid.get(pid, null) as LaneState
	return ls.resolved_notes if ls != null else {}


## Handles a live or ready-practice button press from player `pid`.
func handle_player_press(pid: int, current_sec: float, track: RhythmTrack) -> Dictionary:
	var ls: LaneState = _lanes_by_pid.get(pid, null) as LaneState
	if ls == null:
		return { "matched": false, "grade": RhythmJudge.Grade.NONE, "points": 0 }

	ls.slash_timer = 0.16
	ls.slash_accent = ls.player.color.lightened(0.28) if ls.player != null else Color.WHITE
	ls.lunge_timer = 0.14

	if is_ready_practice:
		if ls.character != null:
			ls.character.play_anim(&"jump")
		return { "matched": false, "grade": RhythmJudge.Grade.NONE, "points": 0 }

	if not is_running or chart == null or track == null:
		return { "matched": false, "grade": RhythmJudge.Grade.NONE, "points": 0 }

	var lane_notes: Array = chart.get_lane_notes(ls.canonical_lane)
	var res: Dictionary = RhythmJudge.evaluate_lane_press(lane_notes, ls.resolved_notes, current_sec, track)
	if not bool(res["matched"]):
		return res

	var note: RhythmChart.Note = res["note"] as RhythmChart.Note
	var grade: RhythmJudge.Grade = res["grade"] as RhythmJudge.Grade
	var pts: int = int(res["points"])
	ls.resolved_notes[note.id] = grade

	var hit_pos: Vector2 = _lane_hit_pos(ls)

	if grade == RhythmJudge.Grade.BOMB_HIT:
		ls.score += pts
		ls.combo = 0
		ls.bomb_hits += 1
		ls.recoil_timer = 0.34
		ls.hit_flash_timer = 0.24
		ls.hit_flash_color = BOMB_RED
		if ls.character != null:
			ls.character.play_anim(&"flail")
		_spawn_explosion(hit_pos)
		_show_lane_popup(ls, RhythmJudge.label_for_grade(grade), hit_pos + Vector2(0.0, -28.0), RhythmJudge.color_for_grade(grade))
		_refresh_lane_hud_text(ls)
	else:
		ls.score += pts
		ls.combo += 1
		ls.max_combo = maxi(ls.max_combo, ls.combo)
		match grade:
			RhythmJudge.Grade.PERFECT:
				ls.perfects += 1
			RhythmJudge.Grade.GOOD:
				ls.goods += 1
			RhythmJudge.Grade.BAD:
				ls.bads += 1
		ls.hit_flash_timer = 0.20
		ls.hit_flash_color = RhythmJudge.color_for_grade(grade)
		if ls.character != null:
			ls.character.play_anim(&"jump")
		var log_col: Color = ls.player.color if ls.player != null else Color.WHITE
		_spawn_sliced_halves(hit_pos, log_col)
		var label_txt: String = "%s +%d" % [RhythmJudge.label_for_grade(grade), pts]
		_show_lane_popup(ls, label_txt, hit_pos + Vector2(0.0, -28.0), RhythmJudge.color_for_grade(grade))
		_refresh_lane_hud_text(ls)

	return res


## Advances animations, NPC throw triggers, miss/bomb-safe expiry, and particles.
func step_pod(delta: float, current_sec: float, current_beat: float, beat_phase: float, track: RhythmTrack) -> void:
	_current_sec = current_sec
	_current_beat = current_beat
	_beat_phase = beat_phase

	if _npc_throw_timer > 0.0:
		_npc_throw_timer = maxf(0.0, _npc_throw_timer - delta)

	# Advance per-lane note cursors in O(active) time: trigger NPC throws and expire
	# missed logs / avoided bombs cleanly without rescanning already-finished notes.
	if is_running and chart != null and track != null:
		for ls: LaneState in _lanes:
			var lane_notes: Array = chart.get_lane_notes(ls.canonical_lane)
			var total_n: int = lane_notes.size()
			var idx: int = ls.next_note_idx
			while idx < total_n:
				var note: RhythmChart.Note = lane_notes[idx] as RhythmChart.Note
				if note == null:
					idx += 1
					continue
				if note.spawn_beat > current_beat + 0.05:
					break

				if current_beat >= note.spawn_beat and not _spawned_note_ids.has(note.id):
					_spawned_note_ids[note.id] = true
					_npc_throw_timer = 0.20

				if not ls.resolved_notes.has(note.id):
					var note_sec: float = track.beat_to_sec(note.hit_beat)
					if note.kind == RhythmChart.NoteKind.LOG:
						if current_sec - note_sec > RhythmJudge.BAD_WINDOW_SEC:
							ls.resolved_notes[note.id] = RhythmJudge.Grade.MISS
							ls.combo = 0
							ls.misses += 1
							ls.recoil_timer = 0.16
							_show_lane_popup(ls, "MISS", _lane_hit_pos(ls) + Vector2(0.0, -24.0), RhythmJudge.COLOR_MISS)
							_refresh_lane_hud_text(ls)
					else:
						if current_sec - note_sec > RhythmJudge.BOMB_HIT_WINDOW_SEC:
							ls.resolved_notes[note.id] = RhythmJudge.Grade.BOMB_SAFE

				var u_end: float = (current_beat - note.spawn_beat) / maxf(0.25, note.travel_beats)
				if idx == ls.next_note_idx and ls.resolved_notes.has(note.id) and u_end > 1.24:
					ls.next_note_idx += 1
				idx += 1

	# Update per-lane character & pooled popup animations
	for ls: LaneState in _lanes:
		if ls.slash_timer > 0.0:
			ls.slash_timer = maxf(0.0, ls.slash_timer - delta)
		if ls.lunge_timer > 0.0:
			ls.lunge_timer = maxf(0.0, ls.lunge_timer - delta)
		if ls.recoil_timer > 0.0:
			ls.recoil_timer = maxf(0.0, ls.recoil_timer - delta)
		if ls.hit_flash_timer > 0.0:
			ls.hit_flash_timer = maxf(0.0, ls.hit_flash_timer - delta)

		if ls.popup_label != null and ls.popup_label.visible:
			ls.popup_age += delta
			if ls.popup_age >= ls.popup_lifetime:
				ls.popup_label.visible = false
			else:
				var pt: float = ls.popup_age / ls.popup_lifetime
				ls.popup_label.position = ls.popup_base_pos + Vector2(0.0, -28.0 * pt)
				ls.popup_label.modulate.a = clampf(1.0 - pt * pt, 0.0, 1.0)

		_sync_lane_character(ls)

	# Update sliced log halves
	for i: int in range(_sliced_halves.size() - 1, -1, -1):
		var h: SlicedHalf = _sliced_halves[i]
		h.age += delta
		if h.age >= h.lifetime:
			_sliced_halves.remove_at(i)
		else:
			h.vel.y += 720.0 * delta
			h.pos += h.vel * delta
			h.rot += h.ang_vel * delta

	# Update bomb explosions
	for i: int in range(_explosions.size() - 1, -1, -1):
		var ex: ExplosionFx = _explosions[i]
		ex.age += delta
		if ex.age >= ex.lifetime:
			_explosions.remove_at(i)

	queue_redraw()


# ---------------------------------------------------------------------------
# Batched Drawing: Dojo BG, Neutral Lanes, NPC Thrower, Color-Matched Logs & Arcs
# ---------------------------------------------------------------------------

func _draw() -> void:
	var half_w: float = visible_width * 0.5 + 8.0
	var half_h: float = pod_height * 0.5 + 8.0
	var full_rect: Rect2 = Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0)
	var beat_pulse: float = pow(maxf(0.0, 1.0 - _beat_phase * 2.8), 2.0)

	# Pass 1: Pod dojo placeholder background
	if TEX_BG != null:
		draw_texture_rect(TEX_BG, full_rect, false, Color.WHITE)
	else:
		draw_rect(full_rect, Color(0.95, 0.93, 0.89, 1.0), true)

	var lane_left: float = -visible_width * 0.5 + 8.0
	var lane_right: float = _npc_x - 58.0
	var lane_w: float = maxf(180.0, lane_right - lane_left)

	# Pass 2: Neutral untinted horizontal lane strips (batched with TEX_LANE)
	for ls: LaneState in _lanes:
		var strip_h: float = ls.lane_height - 8.0
		var strip_rect: Rect2 = Rect2(lane_left, ls.lane_y - strip_h * 0.5, lane_w, strip_h)
		if TEX_LANE != null:
			draw_texture_rect(TEX_LANE, strip_rect, false, Color.WHITE)
		else:
			draw_rect(strip_rect, Color(0.97, 0.96, 0.94, 1.0), true)

	# Pass 3: Chopping blocks (batched with TEX_BLOCK)
	if TEX_BLOCK != null:
		for ls: LaneState in _lanes:
			var hit_pos: Vector2 = _lane_hit_pos(ls)
			var block_sz: float = clampf(ls.lane_height * 0.48, 34.0, 56.0)
			var block_rect: Rect2 = Rect2(
				hit_pos.x - block_sz * 0.5,
				ls.lane_y + ls.lane_height * 0.40 - block_sz * 0.78,
				block_sz,
				block_sz * 0.85,
			)
			draw_texture_rect(TEX_BLOCK, block_rect, false, Color.WHITE)

	# Pass 4: Pulsing player-colored beat hit-zones (batched with TEX_HIT_ZONE)
	if TEX_HIT_ZONE != null:
		for ls: LaneState in _lanes:
			var p_col: Color = ls.player.color if ls.player != null else Color.WHITE
			var hit_pos: Vector2 = _lane_hit_pos(ls)
			var zone_sz: float = clampf(ls.lane_height * 0.54, 38.0, 62.0) * (1.0 + 0.10 * beat_pulse)
			var zone_rect: Rect2 = Rect2(hit_pos - Vector2(zone_sz * 0.5, zone_sz * 0.5), Vector2(zone_sz, zone_sz))
			draw_texture_rect(TEX_HIT_ZONE, zone_rect, false, p_col.lightened(0.10))

	# Pass 5: Collect active in-flight projectiles once (O(active) using per-lane cursor)
	var active_logs: Array[Dictionary] = []
	var active_bombs: Array[Dictionary] = []
	if is_running and chart != null:
		_collect_active_projectiles(active_logs, active_bombs)

	# Pass 6: All untextured 2D primitives batched together (neutral lane borders,
	# hit flashes, target rings, and player-colored dashed throw arcs — antialiased=false)
	for ls: LaneState in _lanes:
		var p_col: Color = ls.player.color if ls.player != null else Color.WHITE
		var strip_h: float = ls.lane_height - 8.0
		var strip_rect: Rect2 = Rect2(lane_left, ls.lane_y - strip_h * 0.5, lane_w, strip_h)
		draw_rect(strip_rect, LANE_BORDER_NEUTRAL, false, 2.0)
		if ls.hit_flash_timer > 0.0:
			var fa: float = clampf(ls.hit_flash_timer / 0.24, 0.0, 1.0) * 0.22
			draw_rect(strip_rect, Color(ls.hit_flash_color.r, ls.hit_flash_color.g, ls.hit_flash_color.b, fa), true)
		var hit_pos: Vector2 = _lane_hit_pos(ls)
		var zone_r: float = clampf(ls.lane_height * 0.54, 38.0, 62.0) * (1.0 + 0.10 * beat_pulse) * 0.42
		draw_arc(hit_pos, zone_r, 0.0, TAU, 18, Color(p_col.r, p_col.g, p_col.b, 0.65 + 0.30 * beat_pulse), 2.5, false)

	_draw_throw_arcs(active_logs, false)
	_draw_throw_arcs(active_bombs, true)

	# Pass 7: NPC thrower on the right side
	_draw_npc_thrower(beat_pulse)

	# Pass 8: Flying color-matched logs (batched with TEX_LOG)
	for item: Dictionary in active_logs:
		var ls: LaneState = item["lane"] as LaneState
		var u: float = float(item["u"])
		var pos: Vector2 = item["pos"] as Vector2
		var p_col: Color = ls.player.color if ls.player != null else Color.WHITE
		var fade_out: float = 1.0 if u <= 1.0 else clampf(1.0 - (u - 1.0) / 0.24, 0.0, 1.0)
		var log_w: float = clampf(ls.lane_height * 0.68, 44.0, 68.0)
		var log_h: float = log_w * 0.64
		var spin: float = -u * TAU * 1.1
		draw_set_transform(pos, spin, Vector2.ONE)
		var l_rect: Rect2 = Rect2(-log_w * 0.5, -log_h * 0.5, log_w, log_h)
		var log_tint: Color = Color(p_col.r, p_col.g, p_col.b, fade_out)
		if TEX_LOG != null:
			draw_texture_rect(TEX_LOG, l_rect, false, log_tint)
		else:
			draw_rect(l_rect, log_tint, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Pass 9: Flying bombs (pulsing warning halo + TEX_BOMB)
	for item: Dictionary in active_bombs:
		var ls: LaneState = item["lane"] as LaneState
		var u: float = float(item["u"])
		var pos: Vector2 = item["pos"] as Vector2
		var fade_out: float = 1.0 if u <= 1.0 else clampf(1.0 - (u - 1.0) / 0.24, 0.0, 1.0)
		var b_sz: float = clampf(ls.lane_height * 0.56, 38.0, 58.0)
		var pulse_r: float = b_sz * (0.58 + 0.08 * sin(_current_sec * 24.0))
		draw_circle(pos, pulse_r, Color(BOMB_RED.r, BOMB_RED.g, BOMB_RED.b, 0.24 * fade_out))
		draw_arc(pos, pulse_r, 0.0, TAU, 16, Color(BOMB_GOLD.r, BOMB_GOLD.g, BOMB_GOLD.b, 0.85 * fade_out), 2.5, false)
	for item: Dictionary in active_bombs:
		var ls: LaneState = item["lane"] as LaneState
		var u: float = float(item["u"])
		var pos: Vector2 = item["pos"] as Vector2
		var fade_out: float = 1.0 if u <= 1.0 else clampf(1.0 - (u - 1.0) / 0.24, 0.0, 1.0)
		var b_sz: float = clampf(ls.lane_height * 0.56, 38.0, 58.0)
		var spin: float = -u * TAU * 0.75
		draw_set_transform(pos, spin, Vector2.ONE)
		var b_rect: Rect2 = Rect2(-b_sz * 0.5, -b_sz * 0.5, b_sz, b_sz)
		if TEX_BOMB != null:
			draw_texture_rect(TEX_BOMB, b_rect, false, Color(1.0, 1.0, 1.0, fade_out))
		else:
			draw_circle(Vector2.ZERO, b_sz * 0.45, Color(0.18, 0.16, 0.20, fade_out))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Pass 10: Sword slashes (batched with TEX_SLASH)
	if TEX_SLASH != null:
		for ls: LaneState in _lanes:
			if ls.slash_timer > 0.0:
				var t_slash: float = clampf(ls.slash_timer / 0.16, 0.0, 1.0)
				var hit_pos: Vector2 = _lane_hit_pos(ls)
				var slash_sz: float = clampf(ls.lane_height * 0.82, 54.0, 96.0) * (1.15 - 0.15 * t_slash)
				var s_rect: Rect2 = Rect2(hit_pos - Vector2(slash_sz * 0.5, slash_sz * 0.5), Vector2(slash_sz, slash_sz))
				var col: Color = Color(ls.slash_accent.r, ls.slash_accent.g, ls.slash_accent.b, t_slash)
				draw_texture_rect(TEX_SLASH, s_rect, false, col)

	# Pass 11: Tumbling sliced log halves (batched with TEX_LOG_HALF)
	if not _sliced_halves.is_empty():
		for h: SlicedHalf in _sliced_halves:
			var alpha: float = clampf(1.0 - (h.age / maxf(0.01, h.lifetime)), 0.0, 1.0)
			var mod_col: Color = Color(h.color.r, h.color.g, h.color.b, alpha)
			draw_set_transform(h.pos, h.rot, Vector2.ONE)
			var r: Rect2 = Rect2(-h.size * 0.5, -h.size * 0.5, h.size, h.size)
			if TEX_LOG_HALF != null:
				draw_texture_rect(TEX_LOG_HALF, r, false, mod_col)
			else:
				draw_rect(r, mod_col, true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Pass 12: Bomb explosion bursts (batched with TEX_EXPLOSION)
	if TEX_EXPLOSION != null:
		for ex: ExplosionFx in _explosions:
			var prog: float = clampf(ex.age / maxf(0.01, ex.lifetime), 0.0, 1.0)
			var sz: float = ex.max_size * (0.55 + 0.65 * sin(prog * PI * 0.75))
			var alpha: float = clampf(1.0 - prog * prog, 0.0, 1.0)
			var r: Rect2 = Rect2(ex.pos - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz))
			draw_texture_rect(TEX_EXPLOSION, r, false, Color(1.0, 1.0, 1.0, alpha))


func _collect_active_projectiles(out_logs: Array[Dictionary], out_bombs: Array[Dictionary]) -> void:
	for ls: LaneState in _lanes:
		var lane_notes: Array = chart.get_lane_notes(ls.canonical_lane)
		var total_n: int = lane_notes.size()
		var target_pos: Vector2 = _lane_hit_pos(ls)
		var arc_h: float = _arc_height_for_lane(ls)
		var idx: int = ls.next_note_idx
		while idx < total_n:
			var note: RhythmChart.Note = lane_notes[idx] as RhythmChart.Note
			idx += 1
			if note == null:
				continue
			var u: float = (_current_beat - note.spawn_beat) / maxf(0.25, note.travel_beats)
			if u < -0.02:
				break
			if u > 1.24:
				continue
			if ls.resolved_notes.has(note.id):
				var g: RhythmJudge.Grade = ls.resolved_notes[note.id] as RhythmJudge.Grade
				if g != RhythmJudge.Grade.MISS and g != RhythmJudge.Grade.BOMB_SAFE:
					continue
			var item: Dictionary = {
				"lane": ls,
				"note": note,
				"u": u,
				"target": target_pos,
				"arc_h": arc_h,
				"pos": evaluate_throw_arc(_npc_hand_pos, target_pos, u, arc_h),
			}
			if note.kind == RhythmChart.NoteKind.BOMB:
				out_bombs.append(item)
			else:
				out_logs.append(item)


func _draw_throw_arcs(items: Array[Dictionary], is_bomb: bool) -> void:
	const STEPS: int = 12
	for item: Dictionary in items:
		var ls: LaneState = item["lane"] as LaneState
		var u: float = float(item["u"])
		var target_pos: Vector2 = item["target"] as Vector2
		var arc_h: float = float(item["arc_h"])
		var p_col: Color = ls.player.color if ls.player != null else Color.WHITE
		var fade_out: float = 1.0 if u <= 1.0 else clampf(1.0 - (u - 1.0) / 0.24, 0.0, 1.0)

		for s: int in range(0, STEPS, 2):
			var u0: float = float(s) / float(STEPS)
			var u1: float = float(s + 1) / float(STEPS)
			var p0: Vector2 = evaluate_throw_arc(_npc_hand_pos, target_pos, u0, arc_h)
			var p1: Vector2 = evaluate_throw_arc(_npc_hand_pos, target_pos, u1, arc_h)
			var ahead: bool = u0 >= maxf(0.0, u - 0.06)
			var base_c: Color = BOMB_RED if (is_bomb and ((s >> 1) % 2) == 0) else p_col
			var alpha: float = (0.88 if ahead else 0.26) * fade_out
			var width: float = 4.0 if ahead else 2.2
			draw_line(p0, p1, Color(base_c.r, base_c.g, base_c.b, alpha), width, false)

		if u >= 0.0 and u <= 1.08:
			var ring_t: float = clampf(1.0 - u, 0.0, 1.0)
			var ring_r: float = lerpf(16.0, 44.0, ring_t)
			var ring_col: Color = BOMB_RED if is_bomb else p_col
			draw_arc(target_pos, ring_r, 0.0, TAU, 16, Color(ring_col.r, ring_col.g, ring_col.b, 0.88 * fade_out), 3.0, false)


func _draw_npc_thrower(beat_pulse: float) -> void:
	var throwing: bool = _npc_throw_timer > 0.0
	var tex: Texture2D = TEX_NPC_THROW if throwing else TEX_NPC_IDLE
	var bob_y: float = -5.0 * beat_pulse
	var lean_x: float = -8.0 if throwing else 0.0
	var npc_w: float = clampf(visible_width * 0.125, 68.0, 102.0)
	var npc_h: float = npc_w * 1.48
	var pos: Vector2 = Vector2(_npc_x + lean_x, _npc_y + bob_y)

	var rect: Rect2 = Rect2(pos.x - npc_w * 0.5, pos.y - npc_h * 0.5, npc_w, npc_h)
	if tex != null:
		draw_texture_rect(tex, rect, false, Color.WHITE)
	else:
		draw_rect(rect, Color("#4d7298"), true)
		draw_rect(rect, INK_DARK, false, 3.0)


# ---------------------------------------------------------------------------
# Internal Layout, Cached Labels & FX Helpers
# ---------------------------------------------------------------------------

func _make_cached_label(font_sz: int, font_col: Color, shadow_col: Color) -> Label:
	var lbl: Label = Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_override("font", FONT_BOLD)
	lbl.add_theme_font_size_override("font_size", font_sz)
	lbl.add_theme_color_override("font_color", font_col)
	lbl.add_theme_color_override("font_shadow_color", shadow_col)
	lbl.add_theme_constant_override("shadow_offset_x", 2)
	lbl.add_theme_constant_override("shadow_offset_y", 2)
	return lbl


func _refresh_lane_hud_text(ls: LaneState) -> void:
	if ls.hud_label == null:
		return
	var p_num: int = ls.player.number if ls.player != null else 0
	var tag: String = "#%d · %d pts" % [p_num, ls.score]
	if ls.combo >= 3:
		tag += "  x%d" % ls.combo
	ls.hud_label.text = tag


func _show_lane_popup(ls: LaneState, text: String, pos: Vector2, col: Color) -> void:
	if ls.popup_label == null:
		return
	ls.popup_label.text = text
	ls.popup_label.add_theme_color_override("font_color", col)
	ls.popup_base_pos = pos - Vector2(75.0, 14.0)
	ls.popup_label.position = ls.popup_base_pos
	ls.popup_label.modulate.a = 1.0
	ls.popup_label.visible = true
	ls.popup_age = 0.0


func _recompute_geometry() -> void:
	var half_w: float = visible_width * 0.5
	# Leave clean top-left breathing room for the centered Pod Hat square badge
	_char_x = -half_w + clampf(visible_width * 0.145, 76.0, 118.0)
	_hit_zone_x = -half_w + clampf(visible_width * 0.285, 142.0, 226.0)
	_npc_x = half_w - clampf(visible_width * 0.105, 54.0, 92.0)
	_npc_y = 14.0
	_npc_hand_pos = Vector2(_npc_x - clampf(visible_width * 0.055, 28.0, 46.0), _npc_y - 22.0)

	var k: int = maxi(1, _lanes.size())
	var top_pad: float = 20.0
	var bot_pad: float = 12.0
	var usable_h: float = pod_height - top_pad - bot_pad
	var slot_h: float = minf(usable_h / float(k), 126.0)
	var total_stack_h: float = slot_h * float(k)
	var start_y: float = -pod_height * 0.5 + top_pad + (usable_h - total_stack_h) * 0.5

	for i: int in range(_lanes.size()):
		var ls: LaneState = _lanes[i]
		ls.lane_height = slot_h
		ls.lane_y = start_y + (float(i) + 0.5) * slot_h
		if ls.hud_label != null:
			ls.hud_label.position = Vector2(_hit_zone_x + 42.0, ls.lane_y - (ls.lane_height - 8.0) * 0.5 + 4.0)
		_sync_lane_character(ls)


func _sync_lane_character(ls: LaneState) -> void:
	if ls.character == null:
		return
	var base_sc: float = clampf(ls.lane_height / 255.0, 0.26, 0.44)
	var feet_y: float = ls.lane_y + ls.lane_height * 0.40
	var x_off: float = 0.0
	var y_off: float = 0.0
	var sx: float = base_sc
	var sy: float = base_sc

	if ls.recoil_timer > 0.0:
		var rt: float = ls.recoil_timer / 0.34
		x_off = -10.0 * sin(rt * PI * 3.0)
		sx = base_sc * (1.0 + 0.12 * rt)
		sy = base_sc * (1.0 - 0.12 * rt)
	elif ls.lunge_timer > 0.0:
		var lt: float = ls.lunge_timer / 0.14
		x_off = 14.0 * sin(lt * PI)
		y_off = -6.0 * sin(lt * PI)
		sx = base_sc * (1.0 + 0.12 * lt)
		sy = base_sc * (1.0 - 0.08 * lt)
	elif is_running:
		var bob: float = pow(maxf(0.0, 1.0 - _beat_phase * 3.0), 2.0)
		sy = base_sc * (1.0 - 0.04 * bob)
		sx = base_sc * (1.0 + 0.03 * bob)

	if not is_victory and ls.recoil_timer <= 0.0 and ls.lunge_timer <= 0.0:
		if ls.character.body_sprite != null and ls.character.body_sprite.animation != &"idle":
			ls.character.play_anim(&"idle")

	ls.character.set_facing(false)
	ls.character.position = Vector2(_char_x + x_off, feet_y + y_off)
	ls.character.scale = Vector2(sx, sy)


func _lane_hit_pos(ls: LaneState) -> Vector2:
	return Vector2(_hit_zone_x, ls.lane_y + ls.lane_height * 0.04)


func _arc_height_for_lane(ls: LaneState) -> float:
	var top_clearance: float = maxf(28.0, (ls.lane_y - (-pod_height * 0.5)) * 0.58)
	return clampf(minf(46.0 + float(ls.row_index) * 18.0, top_clearance), 28.0, 96.0)


func _spawn_sliced_halves(origin: Vector2, col: Color) -> void:
	for dir: int in [-1, 1]:
		var h: SlicedHalf = SlicedHalf.new()
		h.pos = origin + Vector2(float(dir) * 6.0, -4.0)
		h.vel = Vector2(float(dir) * 78.0 - 20.0, -180.0 - (25.0 if dir < 0 else 0.0))
		h.rot = 0.0
		h.ang_vel = float(dir) * 9.5
		h.color = col
		h.size = 28.0
		h.lifetime = 0.48
		_sliced_halves.append(h)


func _spawn_explosion(origin: Vector2) -> void:
	var ex: ExplosionFx = ExplosionFx.new()
	ex.pos = origin
	ex.lifetime = 0.40
	ex.max_size = 86.0
	_explosions.append(ex)


func _ensure_camera() -> void:
	if _camera == null:
		_camera = Camera2D.new()
		_camera.name = "PodCamera"
		_camera.position = Vector2.ZERO
		add_child(_camera)
		_camera.make_current()
