class_name CultivatingQiStage
extends Node2D
## Shared-screen courtyard & central stage renderer for Cultivating Qi (Story #4 — G8).
##
## Layout (1920x1080 base units, scales crisply to 4K via canvas_items stretch):
##   - Top ~30%: Elevated central stage with meditating Master pulsing to the 4/4 beat.
##   - Bottom ~68%: Every active player (1-32, grouped by pod) sitting on their own
##     individual meditation mat overlooking the stage.
##   - Converging circles shrink inward toward the center target circle on each player;
##     Good/Perfect spawns orbiting Qi swirls, Bad/Miss triggers a grimace overlay,
##     and cached Labels pop "PERFECT" / "GOOD" / "BAD" / "MISS" above each head.
##
## Performance:
##   - Zero `draw_string` / `draw_string_outline` inside `_draw()` (all text uses
##     pre-allocated cached `Label` nodes with fast drop shadows).
##   - `_draw()` batches textures & primitives cleanly with `antialiased = false`
##     and O(active) note cursor iteration.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_BG: Texture2D = preload("res://art/background/cultivating_qi_bg.png")
const TEX_STAGE: Texture2D = preload("res://art/objects/cultivating_qi_stage.png")
const TEX_MASTER: Texture2D = preload("res://art/objects/cultivating_qi_master.png")
const TEX_MAT: Texture2D = preload("res://art/objects/cultivating_qi_mat.png")
const TEX_RING: Texture2D = preload("res://art/objects/cultivating_qi_ring.png")
const TEX_SWIRL: Texture2D = preload("res://art/objects/cultivating_qi_swirl.png")
const TEX_GRIMACE: Texture2D = preload("res://art/objects/cultivating_qi_grimace.png")

const SCREEN_SIZE: Vector2 = Vector2(1920.0, 1080.0)
const COURTYARD_RECT: Rect2 = Rect2(Vector2(56.0, 336.0), Vector2(1808.0, 712.0))
## Matches `game/art/templates/template_character_sit_512.svg`:
## ground/mat line is y=464, dantian target is (256, 352) -> (352 - 464) * 0.5 = -56.0
## in PartyCharacter local coordinates (Visual.scale = 0.5).
const DANTIAN_SVG_Y: float = 352.0
const DANTIAN_CHAR_LOCAL_Y: float = (DANTIAN_SVG_Y - 464.0) * 0.5
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const QI_JADE: Color = Color("#4fd1a5")
const QI_GOLD: Color = Color("#f2c94c")


class SeatState extends RefCounted:
	var player: Player = null
	var pid: int = -1
	var seat_index: int = 0
	var center: Vector2 = Vector2.ZERO
	var dantian_pos: Vector2 = Vector2.ZERO
	var cell_rect: Rect2 = Rect2()
	var mat_width: float = 160.0
	var mat_height: float = 96.0
	var target_radius: float = 14.0
	var outer_radius: float = 92.0
	var character: PartyCharacter = null
	var tag_label: Label = null
	var popup_label: Label = null
	var popup_age: float = 99.0
	var popup_lifetime: float = 0.65
	var popup_base_pos: Vector2 = Vector2.ZERO
	var score: int = 0
	var combo: int = 0
	var max_combo: int = 0
	var perfects: int = 0
	var goods: int = 0
	var bads: int = 0
	var misses: int = 0
	var resolved_notes: Dictionary = {}   # note.id -> RhythmJudge.Grade
	var next_note_idx: int = 0
	var qi_timer: float = 0.0
	var qi_duration: float = 0.72
	var qi_angle_seed: float = 0.0
	var grimace_timer: float = 0.0
	var pulse_timer: float = 0.0
	var pulse_color: Color = Color.WHITE
	var hop_timer: float = 0.0


var chart: RhythmChart = null
var is_running: bool = false
var is_ready_practice: bool = false
var is_victory: bool = false

var _seats: Array[SeatState] = []
## pid -> SeatState
var _seats_by_pid: Dictionary = {}
var _fx_overlay: Node2D = null

var _current_beat: float = 0.0
var _current_sec: float = 0.0
var _beat_phase: float = 0.0
var _master_pulse_timer: float = 0.0
var _last_stage_beat: int = -1


## Pure static seating helper: lays out 1..32+ meditation mats overlooking the stage
## inside `area` (keeping rows balanced, horizontally centered, with a gentle
## amphitheater arc and generous per-mat dimensions).
## Returns { "cols": int, "rows": int, "cell_size": Vector2, "seats": Array[Dictionary] }
## where each seat dict has { "center": Vector2, "cell_rect": Rect2 }.
static func compute_seat_layout(player_count: int, area: Rect2 = COURTYARD_RECT) -> Dictionary:
	var n: int = maxi(1, player_count)
	var cols: int
	var rows: int
	if n <= 4:
		cols = n
		rows = 1
	elif n <= 8:
		cols = 4
		rows = 2
	elif n <= 16:
		cols = 8
		rows = 2
	elif n <= 24:
		cols = 8
		rows = 3
	else:
		cols = 8
		rows = maxi(4, ceili(float(n) / 8.0))

	var cell_w: float = area.size.x / float(cols)
	var cell_h: float = area.size.y / float(rows)
	var seats_out: Array[Dictionary] = []

	for r: int in range(rows):
		var start_idx: int = r * cols
		var in_row: int = mini(cols, n - start_idx)
		if in_row <= 0:
			break
		var row_w: float = float(in_row) * cell_w
		var row_x0: float = area.position.x + (area.size.x - row_w) * 0.5
		var row_y0: float = area.position.y + float(r) * cell_h

		for c: int in range(in_row):
			var cx: float = row_x0 + (float(c) + 0.5) * cell_w
			# Subtle amphitheater curve (edges sit slightly higher toward the stage)
			var norm_x: float = ((cx - area.get_center().x) / maxf(1.0, area.size.x * 0.5))
			var arc_y: float = -10.0 * (norm_x * norm_x) if in_row >= 3 else 0.0
			var cy: float = row_y0 + cell_h * 0.52 + arc_y
			var rect: Rect2 = Rect2(Vector2(row_x0 + float(c) * cell_w, row_y0), Vector2(cell_w, cell_h))
			seats_out.append({
				"center": Vector2(cx, cy),
				"cell_rect": rect,
			})

	return {
		"cols": cols,
		"rows": rows,
		"cell_size": Vector2(cell_w, cell_h),
		"seats": seats_out,
	}


## Pure converging-ring radius helper: linearly shrinks from `outer_r` at u=0.0
## to `target_r` right at u=1.0 (and slightly inward if u > 1.0 before fading out).
static func evaluate_ring_radius(outer_r: float, target_r: float, u: float) -> float:
	return maxf(target_r * 0.55, lerpf(outer_r, target_r, u))


func setup_stage(players: Array[Player]) -> void:
	_ensure_fx_overlay()
	for s: SeatState in _seats:
		if s.character != null and is_instance_valid(s.character):
			s.character.queue_free()
		if s.tag_label != null and is_instance_valid(s.tag_label):
			s.tag_label.queue_free()
		if s.popup_label != null and is_instance_valid(s.popup_label):
			s.popup_label.queue_free()
	_seats.clear()
	_seats_by_pid.clear()

	is_running = false
	is_ready_practice = false
	is_victory = false
	_current_beat = 0.0
	_current_sec = 0.0
	_beat_phase = 0.0
	_master_pulse_timer = 0.0
	_last_stage_beat = -1

	var ordered: Array[Player] = SplitScreen.order_players_by_pod(players)
	var layout: Dictionary = compute_seat_layout(ordered.size(), COURTYARD_RECT)
	var seat_specs: Array = layout["seats"] as Array
	var cell_sz: Vector2 = layout["cell_size"] as Vector2
	var ref_dim: float = minf(cell_sz.x, cell_sz.y)

	for i: int in range(ordered.size()):
		var p: Player = ordered[i]
		var spec: Dictionary = seat_specs[i] as Dictionary
		var s: SeatState = SeatState.new()
		s.player = p
		s.pid = p.pid
		s.seat_index = i
		s.center = spec["center"] as Vector2
		s.cell_rect = spec["cell_rect"] as Rect2
		s.mat_width = clampf(ref_dim * 0.78, 118.0, 224.0)
		s.mat_height = s.mat_width * 0.56
		# Compact, focused dantian target ring + wide early-appearing converging circle
		s.target_radius = clampf(ref_dim * 0.082, 11.0, 19.0)
		s.outer_radius = clampf(ref_dim * 0.47, 66.0, 126.0)
		s.dantian_pos = s.center
		s.qi_angle_seed = float(i) * 1.37

		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		ch.name = "QiChar_P%d" % p.number
		p.apply_to_character(ch, Players.get_hat_texture(p.hat_id) if Players != null else null)
		ch.player_number = 0
		ch.z_index = 4
		ch.play_anim(&"idle")
		add_child(ch)
		s.character = ch

		var tag_font: int = clampi(roundi(ref_dim * 0.092), 14, 22)
		s.tag_label = _make_cached_label(tag_font, INK_DARK, Color(1.0, 1.0, 1.0, 0.85))
		s.tag_label.name = "QiTag_P%d" % p.number
		s.tag_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		s.tag_label.size = Vector2(s.mat_width + 30.0, 28.0)
		s.tag_label.position = Vector2(s.center.x - (s.mat_width + 30.0) * 0.5, s.center.y + s.mat_height * 0.48)
		s.tag_label.z_index = 6
		add_child(s.tag_label)

		var pop_font: int = clampi(roundi(ref_dim * 0.115), 16, 26)
		s.popup_label = _make_cached_label(pop_font, Color.WHITE, Color(0.08, 0.08, 0.12, 0.94))
		s.popup_label.name = "QiPopup_P%d" % p.number
		s.popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		s.popup_label.size = Vector2(160.0, 34.0)
		s.popup_label.visible = false
		s.popup_label.z_index = 10
		add_child(s.popup_label)

		_seats.append(s)
		_seats_by_pid[p.pid] = s
		_refresh_seat_tag(s)
		_sync_seat_character(s)

	queue_redraw()
	if _fx_overlay != null:
		_fx_overlay.queue_redraw()


func configure_chart(p_chart: RhythmChart) -> void:
	chart = p_chart
	for s: SeatState in _seats:
		s.resolved_notes.clear()
		s.next_note_idx = 0
		s.score = 0
		s.combo = 0
		s.max_combo = 0
		s.perfects = 0
		s.goods = 0
		s.bads = 0
		s.misses = 0
		s.qi_timer = 0.0
		s.grimace_timer = 0.0
		s.pulse_timer = 0.0
		s.popup_age = 99.0
		if s.popup_label != null:
			s.popup_label.visible = false
		_refresh_seat_tag(s)
	queue_redraw()
	if _fx_overlay != null:
		_fx_overlay.queue_redraw()


func set_ready_practice(enabled: bool) -> void:
	is_ready_practice = enabled
	if enabled:
		for s: SeatState in _seats:
			if s.character != null:
				s.character.play_anim(&"idle")


func start_round() -> void:
	is_ready_practice = false
	is_running = true
	is_victory = false
	for s: SeatState in _seats:
		if s.character != null:
			s.character.play_anim(&"idle")


func trigger_finish() -> void:
	is_running = false
	is_victory = true
	for s: SeatState in _seats:
		if s.character != null:
			s.character.play_anim(&"dance")


func get_seat_state(pid: int) -> SeatState:
	return _seats_by_pid.get(pid, null) as SeatState


func get_resolved_map(pid: int) -> Dictionary:
	var s: SeatState = _seats_by_pid.get(pid, null) as SeatState
	return s.resolved_notes if s != null else {}


## Returns screen-space Ready Check anchor directly over player `pid`'s meditation mat.
func get_player_ready_anchor(pid: int) -> Dictionary:
	var s: SeatState = _seats_by_pid.get(pid, null) as SeatState
	if s == null:
		return {}
	var side: float = clampf(minf(s.cell_rect.size.x, s.cell_rect.size.y) * 0.84, 92.0, 176.0)
	return {
		"center": s.center + Vector2(0.0, -8.0),
		"size": side,
		"bounds": s.cell_rect,
	}


## Evaluates a player tap during Ready Check or live meditation rhythm play.
## Live gameplay never plays per-player musical notes so the beat stays crystal-clear.
func handle_player_press(pid: int, current_sec: float, track: RhythmTrack) -> Dictionary:
	var s: SeatState = _seats_by_pid.get(pid, null) as SeatState
	if s == null:
		return { "matched": false, "grade": RhythmJudge.Grade.NONE, "points": 0 }

	if is_ready_practice:
		s.hop_timer = 0.22
		s.qi_timer = 0.45
		s.qi_duration = 0.45
		if s.character != null:
			s.character.play_anim(&"jump")
		return { "matched": false, "grade": RhythmJudge.Grade.NONE, "points": 0 }

	if not is_running or chart == null or track == null:
		return { "matched": false, "grade": RhythmJudge.Grade.NONE, "points": 0 }

	var lane_notes: Array = chart.get_lane_notes(0)
	var res: Dictionary = RhythmJudge.evaluate_lane_press(lane_notes, s.resolved_notes, current_sec, track)
	if not bool(res["matched"]):
		# Pressing far off-beat triggers a quick grimace feedback without breaking an upcoming note
		s.grimace_timer = 0.26
		s.pulse_timer = 0.16
		s.pulse_color = RhythmJudge.COLOR_BAD
		return res

	var note: RhythmChart.Note = res["note"] as RhythmChart.Note
	var grade: RhythmJudge.Grade = res["grade"] as RhythmJudge.Grade
	var pts: int = int(res["points"])
	s.resolved_notes[note.id] = grade
	s.score += pts

	var popup_y: float = s.center.y - s.mat_height * 0.78
	var label_txt: String = RhythmJudge.label_for_grade(grade)
	var label_col: Color = RhythmJudge.color_for_grade(grade)

	match grade:
		RhythmJudge.Grade.PERFECT:
			s.perfects += 1
			s.combo += 1
			s.max_combo = maxi(s.max_combo, s.combo)
			s.qi_duration = 0.78
			s.qi_timer = s.qi_duration
			s.grimace_timer = 0.0
			s.hop_timer = 0.24
			s.pulse_timer = 0.28
			s.pulse_color = QI_GOLD
		RhythmJudge.Grade.GOOD:
			s.goods += 1
			s.combo += 1
			s.max_combo = maxi(s.max_combo, s.combo)
			s.qi_duration = 0.62
			s.qi_timer = s.qi_duration
			s.grimace_timer = 0.0
			s.hop_timer = 0.18
			s.pulse_timer = 0.24
			s.pulse_color = QI_JADE
		_:
			# BAD timing triggers grimace + wobble (game-plan Section 6b)
			s.bads += 1
			s.combo = 0
			s.grimace_timer = 0.48
			s.pulse_timer = 0.20
			s.pulse_color = RhythmJudge.COLOR_BAD

	_show_seat_popup(s, label_txt, Vector2(s.center.x, popup_y), label_col)
	_refresh_seat_tag(s)
	return res


func step_stage(delta: float, current_sec: float, current_beat: float, beat_phase: float, track: RhythmTrack) -> void:
	_current_sec = current_sec
	_current_beat = current_beat
	_beat_phase = beat_phase

	if _master_pulse_timer > 0.0:
		_master_pulse_timer = maxf(0.0, _master_pulse_timer - delta)

	if is_running:
		var whole_b: int = int(floor(current_beat))
		if whole_b > _last_stage_beat:
			_last_stage_beat = whole_b
			_master_pulse_timer = 0.22

	# Advance per-seat note cursors in O(active) time and trigger MISS + grimace on expired notes
	if is_running and chart != null and track != null:
		var shared_notes: Array = chart.get_lane_notes(0)
		var total_n: int = shared_notes.size()
		for s: SeatState in _seats:
			var idx: int = s.next_note_idx
			while idx < total_n:
				var note: RhythmChart.Note = shared_notes[idx] as RhythmChart.Note
				if note == null:
					idx += 1
					continue
				if note.spawn_beat > current_beat + 0.05:
					break
				if not s.resolved_notes.has(note.id):
					var note_sec: float = track.beat_to_sec(note.hit_beat)
					if current_sec - note_sec > RhythmJudge.BAD_WINDOW_SEC:
						s.resolved_notes[note.id] = RhythmJudge.Grade.MISS
						s.combo = 0
						s.misses += 1
						s.grimace_timer = 0.52
						_show_seat_popup(s, "MISS", Vector2(s.center.x, s.center.y - s.mat_height * 0.78), RhythmJudge.COLOR_MISS)
				var u_end: float = (current_beat - note.spawn_beat) / maxf(0.25, note.travel_beats)
				if idx == s.next_note_idx and s.resolved_notes.has(note.id) and u_end > 1.18:
					s.next_note_idx += 1
				idx += 1

	# Update per-seat animations & pooled judgment popups
	for s: SeatState in _seats:
		if s.qi_timer > 0.0:
			s.qi_timer = maxf(0.0, s.qi_timer - delta)
		if s.grimace_timer > 0.0:
			s.grimace_timer = maxf(0.0, s.grimace_timer - delta)
		if s.pulse_timer > 0.0:
			s.pulse_timer = maxf(0.0, s.pulse_timer - delta)
		if s.hop_timer > 0.0:
			s.hop_timer = maxf(0.0, s.hop_timer - delta)

		if s.popup_label != null and s.popup_label.visible:
			s.popup_age += delta
			if s.popup_age >= s.popup_lifetime:
				s.popup_label.visible = false
			else:
				var pt: float = s.popup_age / s.popup_lifetime
				s.popup_label.position = s.popup_base_pos + Vector2(0.0, -26.0 * pt)
				s.popup_label.modulate.a = clampf(1.0 - pt * pt, 0.0, 1.0)

		_sync_seat_character(s)

	queue_redraw()
	if _fx_overlay != null:
		_fx_overlay.queue_redraw()


# ---------------------------------------------------------------------------
# Batched Drawing: Courtyard BG, Central Stage, Mats (z=0) + Circles/Swirls/Grimaces (z=7)
# ---------------------------------------------------------------------------

func _draw() -> void:
	var beat_pulse: float = pow(maxf(0.0, 1.0 - _beat_phase * 2.8), 2.0)

	# Pass 1: Dojo courtyard background
	if TEX_BG != null:
		draw_texture_rect(TEX_BG, Rect2(Vector2.ZERO, SCREEN_SIZE), false, Color.WHITE)
	else:
		draw_rect(Rect2(Vector2.ZERO, SCREEN_SIZE), Color(0.95, 0.93, 0.89, 1.0), true)

	# Pass 2: Central pavilion stage + meditating Master + beat aura
	_draw_central_stage(beat_pulse)

	# Pass 3: Individual meditation mats (batched with TEX_MAT, behind sitting characters)
	for s: SeatState in _seats:
		var mat_rect: Rect2 = Rect2(
			s.center.x - s.mat_width * 0.5,
			s.center.y - s.mat_height * 0.20,
			s.mat_width,
			s.mat_height * 0.72,
		)
		if TEX_MAT != null:
			draw_texture_rect(TEX_MAT, mat_rect, false, Color.WHITE)
		else:
			draw_rect(mat_rect, Color(0.91, 0.84, 0.69, 1.0), true)

	# Pass 4: Subtle player-color mat rims + feedback hit ripples (untextured batch)
	for s: SeatState in _seats:
		var p_col: Color = s.player.color if s.player != null else Color.WHITE
		var mat_rect: Rect2 = Rect2(
			s.center.x - s.mat_width * 0.5,
			s.center.y - s.mat_height * 0.20,
			s.mat_width,
			s.mat_height * 0.72,
		)
		draw_rect(mat_rect, p_col, false, 3.0)
		if s.pulse_timer > 0.0:
			var pt: float = 1.0 - clampf(s.pulse_timer / 0.28, 0.0, 1.0)
			var rip_r: float = lerpf(s.target_radius, s.target_radius * 2.8, pt)
			var col: Color = Color(s.pulse_color.r, s.pulse_color.g, s.pulse_color.b, (1.0 - pt) * 0.85)
			draw_arc(s.dantian_pos, rip_r, 0.0, TAU, 20, col, 3.5, false)


## Drawn on `_fx_overlay` (z_index = 7, in front of sitting characters) so dantian rings,
## converging circles, Qi swirls, and grimace overlays are never hidden behind bodies.
func _draw_foreground_fx() -> void:
	if _fx_overlay == null:
		return
	var beat_pulse: float = pow(maxf(0.0, 1.0 - _beat_phase * 2.8), 2.0)

	# Pass 5: Small stationary dantian target circles aligned to each player's dantian
	if TEX_RING != null:
		for s: SeatState in _seats:
			var p_col: Color = s.player.color if s.player != null else Color.WHITE
			var dp: Vector2 = s.dantian_pos
			var tr: float = s.target_radius * (1.0 + 0.08 * beat_pulse)
			var r_rect: Rect2 = Rect2(dp - Vector2(tr, tr), Vector2(tr * 2.0, tr * 2.0))
			_fx_overlay.draw_circle(dp, tr * 0.36, Color(QI_GOLD.r, QI_GOLD.g, QI_GOLD.b, 0.55 + 0.30 * beat_pulse))
			_fx_overlay.draw_texture_rect(TEX_RING, r_rect, false, Color(p_col.r, p_col.g, p_col.b, 0.90))

	# Pass 6: Early-appearing converging circles breathing inward toward each player's dantian
	if is_running and chart != null and TEX_RING != null:
		var shared_notes: Array = chart.get_lane_notes(0)
		var total_n: int = shared_notes.size()
		for s: SeatState in _seats:
			var p_col: Color = s.player.color if s.player != null else Color.WHITE
			var dp: Vector2 = s.dantian_pos
			var idx: int = s.next_note_idx
			while idx < total_n:
				var note: RhythmChart.Note = shared_notes[idx] as RhythmChart.Note
				idx += 1
				if note == null:
					continue
				var u: float = (_current_beat - note.spawn_beat) / maxf(0.25, note.travel_beats)
				if u < 0.0:
					break
				if u > 1.12:
					continue
				if s.resolved_notes.has(note.id):
					var g: RhythmJudge.Grade = s.resolved_notes[note.id] as RhythmJudge.Grade
					if g != RhythmJudge.Grade.MISS:
						continue
				var rad: float = evaluate_ring_radius(s.outer_radius, s.target_radius, u)
				var alpha: float = clampf(u * 3.0, 0.18, 1.0)
				if u > 1.0:
					alpha *= clampf(1.0 - (u - 1.0) / 0.12, 0.0, 1.0)
				var sweet: float = clampf(1.0 - absf(u - 1.0) * 10.0, 0.0, 1.0)
				var ring_col: Color = p_col.lerp(QI_GOLD, 0.40 + 0.55 * sweet)
				ring_col.a = alpha * 0.92
				var c_rect: Rect2 = Rect2(dp - Vector2(rad, rad), Vector2(rad * 2.0, rad * 2.0))
				_fx_overlay.draw_texture_rect(TEX_RING, c_rect, false, ring_col)

	# Pass 7: Orbiting Qi swirls around the dantian on Good / Perfect (batched with TEX_SWIRL)
	if TEX_SWIRL != null:
		for s: SeatState in _seats:
			if s.qi_timer <= 0.0:
				continue
			var prog: float = 1.0 - clampf(s.qi_timer / maxf(0.01, s.qi_duration), 0.0, 1.0)
			var alpha: float = sin(prog * PI)
			var swirl_count: int = 4 if s.combo >= 3 else 3
			var orbit_r: float = clampf(s.mat_width * lerpf(0.24, 0.42, prog), 28.0, 68.0)
			var sw_sz: float = clampf(s.mat_width * 0.16, 18.0, 32.0) * (0.7 + 0.4 * alpha)
			for k: int in range(swirl_count):
				var ang: float = s.qi_angle_seed + float(k) * (TAU / float(swirl_count)) + prog * 4.2
				var pos: Vector2 = s.dantian_pos + Vector2(cos(ang) * orbit_r, sin(ang) * orbit_r * 0.62 - prog * 20.0)
				var sw_rect: Rect2 = Rect2(pos - Vector2(sw_sz * 0.5, sw_sz * 0.5), Vector2(sw_sz, sw_sz))
				_fx_overlay.draw_texture_rect(TEX_SWIRL, sw_rect, false, Color(1.0, 1.0, 1.0, alpha * 0.95))

	# Pass 8: Grimace overlay on Miss / Bad press (batched with TEX_GRIMACE)
	if TEX_GRIMACE != null:
		for s: SeatState in _seats:
			if s.grimace_timer <= 0.0:
				continue
			var alpha: float = clampf(s.grimace_timer / 0.25, 0.0, 1.0)
			var g_sz: float = clampf(s.mat_width * 0.26, 32.0, 54.0)
			var shake_x: float = sin(s.grimace_timer * 55.0) * 4.0
			var g_pos: Vector2 = s.center + Vector2(shake_x, -s.mat_height * 0.16)
			var g_rect: Rect2 = Rect2(g_pos - Vector2(g_sz * 0.5, g_sz * 0.5), Vector2(g_sz, g_sz))
			_fx_overlay.draw_texture_rect(TEX_GRIMACE, g_rect, false, Color(1.0, 1.0, 1.0, alpha))


func _ensure_fx_overlay() -> void:
	if _fx_overlay == null:
		_fx_overlay = Node2D.new()
		_fx_overlay.name = "QiFxOverlay"
		_fx_overlay.z_index = 7
		_fx_overlay.draw.connect(_draw_foreground_fx)
		add_child(_fx_overlay)


func _draw_central_stage(beat_pulse: float) -> void:
	var stage_rect: Rect2 = Rect2(960.0 - 410.0, 32.0, 820.0, 268.0)
	if TEX_STAGE != null:
		draw_texture_rect(TEX_STAGE, stage_rect, false, Color.WHITE)
	else:
		draw_rect(stage_rect, Color(0.82, 0.72, 0.56, 1.0), true)

	var master_center: Vector2 = Vector2(960.0, 158.0 - 6.0 * beat_pulse)
	# Pulsing Qi halo behind the meditating master on every 4/4 beat
	var aura_r: float = 78.0 + 26.0 * beat_pulse
	draw_circle(master_center, aura_r, Color(QI_JADE.r, QI_JADE.g, QI_JADE.b, 0.16 + 0.16 * beat_pulse))
	draw_arc(master_center, aura_r, 0.0, TAU, 24, Color(QI_GOLD.r, QI_GOLD.g, QI_GOLD.b, 0.55 + 0.35 * beat_pulse), 3.5, false)

	if _master_pulse_timer > 0.0:
		var mp: float = 1.0 - clampf(_master_pulse_timer / 0.22, 0.0, 1.0)
		draw_arc(master_center, lerpf(84.0, 162.0, mp), 0.0, TAU, 24, Color(QI_JADE.r, QI_JADE.g, QI_JADE.b, (1.0 - mp) * 0.65), 3.0, false)

	var m_sz: float = 148.0
	var m_rect: Rect2 = Rect2(master_center - Vector2(m_sz * 0.5, m_sz * 0.5), Vector2(m_sz, m_sz))
	if TEX_MASTER != null:
		draw_texture_rect(TEX_MASTER, m_rect, false, Color.WHITE)


# ---------------------------------------------------------------------------
# Internal Helpers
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


func _refresh_seat_tag(s: SeatState) -> void:
	if s.tag_label == null:
		return
	var p_num: int = s.player.number if s.player != null else 0
	var txt: String = "#%d · %d" % [p_num, s.score]
	if s.combo >= 3:
		txt += " x%d" % s.combo
	s.tag_label.text = txt


func _show_seat_popup(s: SeatState, text: String, pos: Vector2, col: Color) -> void:
	if s.popup_label == null:
		return
	s.popup_label.text = text
	s.popup_label.add_theme_color_override("font_color", col)
	s.popup_base_pos = pos - Vector2(80.0, 18.0)
	s.popup_label.position = s.popup_base_pos
	s.popup_label.modulate.a = 1.0
	s.popup_label.visible = true
	s.popup_age = 0.0


func _sync_seat_character(s: SeatState) -> void:
	if s.character == null:
		return
	var base_sc: float = clampf(s.mat_width / 430.0, 0.27, 0.52)
	var has_sit_anim: bool = (
		s.character.body_sprite != null
		and s.character.body_sprite.sprite_frames != null
		and s.character.body_sprite.sprite_frames.has_animation(&"sit")
	)
	var sx: float = base_sc if has_sit_anim else (base_sc * 1.04)
	var sy: float = base_sc if has_sit_anim else (base_sc * 0.90)
	var x_off: float = 0.0
	var y_off: float = 0.0

	if s.grimace_timer > 0.0:
		var gt: float = clampf(s.grimace_timer / 0.50, 0.0, 1.0)
		x_off = sin(s.grimace_timer * 48.0) * 5.0 * gt
		sx *= 1.06
		sy *= 0.92
	elif s.hop_timer > 0.0:
		var ht: float = clampf(s.hop_timer / 0.24, 0.0, 1.0)
		y_off = -12.0 * sin(ht * PI)
		sx *= (1.0 - 0.06 * sin(ht * PI))
		sy *= (1.0 + 0.10 * sin(ht * PI))
	elif is_running:
		var breath: float = pow(maxf(0.0, 1.0 - _beat_phase * 2.8), 2.0)
		y_off = -3.0 * breath
		sy *= (1.0 + 0.04 * breath)

	var rest_anim: StringName = &"sit" if has_sit_anim else &"idle"
	if not is_victory and s.hop_timer <= 0.0:
		if s.character.body_sprite != null and s.character.body_sprite.animation != rest_anim:
			s.character.play_anim(rest_anim)

	var feet_pos: Vector2 = Vector2(s.center.x + x_off, s.center.y + s.mat_height * 0.32 + y_off)
	s.character.position = feet_pos
	s.character.scale = Vector2(sx, sy)
	# Align dantian ring center directly with (256, 352) from template_character_sit_512.svg
	s.dantian_pos = Vector2(feet_pos.x, feet_pos.y + DANTIAN_CHAR_LOCAL_Y * sy)
