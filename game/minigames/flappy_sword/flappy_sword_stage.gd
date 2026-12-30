class_name FlappySwordStage
extends Node2D
## Shared 1920x1080 stage renderer for Flappy Sword Flying (Story #5 — G10).
##
## Visual architecture:
##   - Top Scenery Strip (y = 0..168): parallax mountain/cloud ridge where the giant
##     monster peeks out near the end of Act 1, bursts upward to ROAR, and stays
##     onscreen throughout Act 2 pouring purple Qi down into the tier(s).
##   - 1 Bordered Tier (1 pod) or 2 Stacked Bordered Tiers (2-8 pods): each tier clips
##     its own sky, synced walls, pod-column hat anchors, riding swords, and the
##     finish-line cache of slightly transparent Chinese lion dance vehicles.
##   - Foreground FX overlay draws the crisp tier borders and the sweeping purple Qi
##     streams connecting the giant monster above to incoming Act 2 walls below.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_SKY_BG: Texture2D = preload("res://art/background/flappy_sword_sky_bg.png")
const TEX_TOP_SCENERY: Texture2D = preload("res://art/background/flappy_sword_top_scenery.png")
const TEX_SWORD: Texture2D = preload("res://art/objects/flappy_sword_sword.png")
const TEX_WALL_NORMAL: Texture2D = preload("res://art/objects/flappy_sword_wall_normal.png")
const TEX_WALL_QI: Texture2D = preload("res://art/objects/flappy_sword_wall_qi.png")
const TEX_QI_STREAM: Texture2D = preload("res://art/objects/flappy_sword_qi_stream.png")
const TEX_MONSTER_PEEK: Texture2D = preload("res://art/objects/flappy_sword_monster_peek.png")
const TEX_MONSTER_IDLE: Texture2D = preload("res://art/objects/flappy_sword_monster_idle.png")
const TEX_MONSTER_ROAR: Texture2D = preload("res://art/objects/flappy_sword_monster_roar.png")
const TEX_LION_CACHE: Texture2D = preload("res://art/objects/flappy_sword_lion_cache.png")

const INK_DARK: Color = Color(0.11, 0.12, 0.16, 1.0)
const TRIM_ACT1: Color = Color("#e2b629")
const TRIM_ACT2: Color = Color("#b366ff")
const QI_GLOW: Color = Color("#d291ff")
const QI_DEEP: Color = Color("#6f2da8")
const GOLD: Color = Color("#f2c94c")
const JADE: Color = Color("#4fd1a5")

const TRAIL_MAX_POINTS: int = 9
const TRAIL_SAMPLE_INTERVAL: float = 0.032


enum MonsterPhase {
	HIDDEN,
	PEEKING,
	ROARING,
	CHASING,
}


class RiderState extends RefCounted:
	var player: Player = null
	var pid: int = -1
	var tier_index: int = 0
	var x: float = 200.0
	var pod_center_x: float = 200.0
	var start_y_norm: float = 0.5
	var y_norm: float = 0.5
	var vy_norm: float = 0.0
	var is_held: bool = false
	var alive: bool = true
	var finished: bool = false
	var course_distance: float = 0.0
	var walls_cleared: int = 0
	var character: PartyCharacter = null
	var pitch_rad: float = 0.0
	var thrust_glow: float = 0.0
	var trail_points: Array[Vector2] = []
	var trail_timer: float = 0.0
	# Elimination tumble visuals
	var elim_age: float = -1.0
	var elim_pos: Vector2 = Vector2.ZERO
	var elim_vel: Vector2 = Vector2.ZERO
	var elim_rot: float = 0.0
	# Finish celebration offset
	var finish_bob_phase: float = 0.0


class SparkParticle extends RefCounted:
	var tier_index: int = 0
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var color: Color = Color.WHITE
	var size: float = 6.0
	var age: float = 0.0
	var lifetime: float = 0.45


class TierCanvas extends Control:
	var stage: FlappySwordStage = null
	var tier_index: int = 0

	func _draw() -> void:
		if stage != null:
			stage._draw_tier(self, tier_index)


var course: FlappyRules.CourseData = null
var tier_rects: Array[Rect2] = []
var pod_columns: Array = []   # per tier: Array[Dictionary]

var world_scroll_x: float = 0.0
var is_running: bool = false
var is_ready_practice: bool = false
var monster_phase: MonsterPhase = MonsterPhase.HIDDEN
var act2_blend: float = 0.0   # 0.0 = Act 1 palette, 1.0 = Act 2 corrupted Qi palette

var _riders: Array[RiderState] = []
## pid -> RiderState
var _riders_by_pid: Dictionary = {}
var _tier_canvases: Array[TierCanvas] = []
var _tier_char_layers: Array[Node2D] = []
var _tier_fx_layers: Array[Node2D] = []
var _top_fx_overlay: Node2D = null
var _sparks: Array[SparkParticle] = []

## Cached HUD labels in the top-left of the top scenery strip
var _act_label: Label = null
var _count_label: Label = null
var _tier_labels: Array[Label] = []

var _elapsed: float = 0.0
var _flight_elapsed: float = 0.0
var _guide_alpha: float = 1.0
var _roar_timer: float = 0.0
var _shake_timer: float = 0.0
var _shake_offset: Vector2 = Vector2.ZERO
var _qi_pulse_time: float = 0.0


func setup_stage(
	players: Array[Player],
	p_course: FlappyRules.CourseData,
	slot_assignment: Dictionary,
) -> void:
	_clear_stage_nodes()
	course = p_course
	tier_rects.assign(slot_assignment["tier_rects"] as Array)
	pod_columns = (slot_assignment["pod_columns"] as Array).duplicate(true)
	var slots: Dictionary = slot_assignment["slots"] as Dictionary

	world_scroll_x = 0.0
	is_running = false
	is_ready_practice = false
	monster_phase = MonsterPhase.HIDDEN
	act2_blend = 0.0
	_elapsed = 0.0
	_flight_elapsed = 0.0
	_guide_alpha = 1.0
	_roar_timer = 0.0
	_shake_timer = 0.0
	_shake_offset = Vector2.ZERO
	_qi_pulse_time = 0.0
	_sparks.clear()

	# Build 1 or 2 clipped bordered tier containers beneath the top scenery strip.
	for t_idx: int in range(tier_rects.size()):
		var rect: Rect2 = tier_rects[t_idx]
		var tc: TierCanvas = TierCanvas.new()
		tc.name = "FlightTier_%d" % t_idx
		tc.stage = self
		tc.tier_index = t_idx
		tc.clip_contents = true
		tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tc.position = rect.position
		tc.size = rect.size
		add_child(tc)
		_tier_canvases.append(tc)

		var char_layer: Node2D = Node2D.new()
		char_layer.name = "Characters"
		tc.add_child(char_layer)
		_tier_char_layers.append(char_layer)

		var fx_layer: Node2D = Node2D.new()
		fx_layer.name = "TierOverlayFX"
		var captured_idx: int = t_idx
		fx_layer.draw.connect(func() -> void: _draw_tier_foreground(fx_layer, captured_idx))
		tc.add_child(fx_layer)
		_tier_fx_layers.append(fx_layer)

		if tier_rects.size() > 1:
			var t_lbl: Label = _make_cached_label(18, Color(1.0, 1.0, 1.0, 0.92), INK_DARK, 4)
			t_lbl.text = "UPPER SKY" if t_idx == 0 else "LOWER SKY"
			t_lbl.position = Vector2(14.0, 8.0)
			tc.add_child(t_lbl)
			_tier_labels.append(t_lbl)

	# Build rider nodes sorted by X ascending so right-side riders draw cleanly in front
	# while keeping z_index = 0 so Control.clip_contents clips every tier razor-sharply.
	var sorted_players: Array[Player] = []
	for p: Player in players:
		if slots.has(p.pid):
			sorted_players.append(p)
	sorted_players.sort_custom(func(a: Player, b: Player) -> bool:
		var xa: float = float((slots[a.pid] as Dictionary)["x"])
		var xb: float = float((slots[b.pid] as Dictionary)["x"])
		if not is_equal_approx(xa, xb):
			return xa < xb
		return a.pid < b.pid
	)

	for p: Player in sorted_players:
		var slot: Dictionary = slots[p.pid] as Dictionary
		var r: RiderState = RiderState.new()
		r.player = p
		r.pid = p.pid
		r.tier_index = int(slot["tier_index"])
		r.x = float(slot["x"])
		r.pod_center_x = float(slot["pod_center_x"])
		r.start_y_norm = float(slot["start_y_norm"])
		r.y_norm = r.start_y_norm
		r.vy_norm = 0.0
		r.course_distance = r.x
		r.finish_bob_phase = float(p.pid) * 0.85

		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		ch.name = "FlappyChar_P%d" % p.number
		p.apply_to_character(ch, Players.get_hat_texture(p.hat_id) if Players != null else null)
		ch.player_number = 0
		ch.set_facing(false)
		_tier_char_layers[r.tier_index].add_child(ch)
		_play_flight_anim(ch)
		r.character = ch

		_riders.append(r)
		_riders_by_pid[p.pid] = r
		_sync_rider_visual(r)

	# Foreground overlay above tiers: crisp borders + monster Qi streams pouring down into both tiers.
	_top_fx_overlay = Node2D.new()
	_top_fx_overlay.name = "TopBorderAndQiOverlay"
	_top_fx_overlay.draw.connect(_draw_top_overlay)
	add_child(_top_fx_overlay)

	# Compact HUD labels in top-left of top scenery strip.
	_act_label = _make_cached_label(28, Color.WHITE, INK_DARK, 6)
	_act_label.position = Vector2(28.0, 18.0)
	_act_label.size = Vector2(560.0, 38.0)
	add_child(_act_label)

	_count_label = _make_cached_label(21, GOLD, INK_DARK, 5)
	_count_label.position = Vector2(28.0, 58.0)
	_count_label.size = Vector2(520.0, 30.0)
	add_child(_count_label)

	_refresh_hud_labels()
	_queue_all_redraws()


func set_ready_practice(enabled: bool) -> void:
	is_ready_practice = enabled
	if enabled:
		_guide_alpha = 1.0
		for r: RiderState in _riders:
			r.y_norm = r.start_y_norm
			r.vy_norm = 0.0
			r.is_held = false
			r.trail_points.clear()
			if r.character != null:
				r.character.visible = true
				r.character.modulate = Color.WHITE
				r.character.rotation = 0.0
				_play_flight_anim(r.character)
			_sync_rider_visual(r)
	_queue_all_redraws()


func start_round() -> void:
	is_ready_practice = false
	is_running = true
	_flight_elapsed = 0.0
	for r: RiderState in _riders:
		r.y_norm = r.start_y_norm
		r.vy_norm = 0.0
		r.alive = true
		r.finished = false
		r.walls_cleared = 0
		r.course_distance = r.x
		r.elim_age = -1.0
		r.trail_points.clear()
		if r.character != null:
			r.character.visible = true
			r.character.modulate = Color.WHITE
			r.character.rotation = 0.0
			_play_flight_anim(r.character)
		_sync_rider_visual(r)
	_refresh_hud_labels()
	_queue_all_redraws()


func get_rider(pid: int) -> RiderState:
	return _riders_by_pid.get(pid, null) as RiderState


func get_all_riders() -> Array[RiderState]:
	return _riders


## Screen-space anchor for MinigameShell's layout-matched Ready Check square.
func get_player_ready_anchor(pid: int) -> Dictionary:
	var r: RiderState = _riders_by_pid.get(pid, null) as RiderState
	if r == null or r.tier_index < 0 or r.tier_index >= tier_rects.size():
		return {}
	var t_rect: Rect2 = tier_rects[r.tier_index]
	var center: Vector2 = t_rect.position + Vector2(r.x, r.start_y_norm * t_rect.size.y)
	var side: float = clampf(t_rect.size.y * 0.25, 88.0, 136.0)
	return {
		"center": center,
		"size": side,
		"bounds": t_rect,
	}


## Steps Ready Check hover practice: players can hold their button to rise/fall on their sword in place.
func step_ready_practice(delta: float, held_map: Dictionary) -> void:
	_elapsed += delta
	for r: RiderState in _riders:
		r.is_held = bool(held_map.get(r.pid, false))
		if r.is_held or absf(r.vy_norm) > 0.01 or absf(r.y_norm - r.start_y_norm) > 0.005:
			# Soft spring back toward hover height when not actively pressing during Ready Check
			if r.is_held:
				var res: Dictionary = FlappyRules.step_jetpack_y(r.y_norm, r.vy_norm, true, delta)
				r.y_norm = float(res["y_norm"])
				r.vy_norm = float(res["vy_norm"])
				r.thrust_glow = minf(1.0, r.thrust_glow + delta * 8.0)
			else:
				var diff: float = r.start_y_norm - r.y_norm
				r.vy_norm = lerpf(r.vy_norm, clampf(diff * 4.2, -0.65, 0.65), minf(1.0, delta * 7.0))
				r.y_norm = clampf(r.y_norm + r.vy_norm * delta, FlappyRules.MIN_Y_NORM, FlappyRules.MAX_Y_NORM)
				r.thrust_glow = maxf(0.0, r.thrust_glow - delta * 6.0)
			_play_flight_anim(r.character)
		r.pitch_rad = lerpf(r.pitch_rad, clampf(r.vy_norm * 0.34, -0.32, 0.28), minf(1.0, delta * 12.0))
		_sync_rider_visual(r)
	_queue_all_redraws()


## Steps live gameplay: returns event flags { "roar_started": bool, "eliminated_pids": Array[int], "finished_pids": Array[int] }.
func step_live(delta: float, held_map: Dictionary) -> Dictionary:
	_elapsed += delta
	_flight_elapsed += delta
	_qi_pulse_time += delta

	# Fade the initial pod-column dotted guide lines smoothly after takeoff.
	_guide_alpha = clampf(1.0 - maxf(0.0, _flight_elapsed - 1.4) / 1.8, 0.0, 1.0)

	var speed: float = FlappyRules.scroll_speed_at(world_scroll_x, course)
	world_scroll_x += speed * delta

	# Monster state transitions (Act 1 -> Peek -> Roar -> Act 2 Chase)
	var roar_started: bool = false
	if course != null:
		if monster_phase == MonsterPhase.HIDDEN and world_scroll_x >= course.peek_start_x:
			monster_phase = MonsterPhase.PEEKING
		if (monster_phase == MonsterPhase.HIDDEN or monster_phase == MonsterPhase.PEEKING) and world_scroll_x >= course.roar_start_x:
			monster_phase = MonsterPhase.ROARING
			_roar_timer = 1.45
			_shake_timer = 0.90
			roar_started = true
		if monster_phase == MonsterPhase.ROARING:
			_roar_timer -= delta
			if _roar_timer <= 0.0:
				monster_phase = MonsterPhase.CHASING

		var target_blend: float = 0.0
		if monster_phase == MonsterPhase.ROARING or monster_phase == MonsterPhase.CHASING:
			target_blend = 1.0
		elif monster_phase == MonsterPhase.PEEKING:
			target_blend = 0.25
		act2_blend = move_toward(act2_blend, target_blend, delta * 1.15)

	# Screen shake during giant monster roar
	if _shake_timer > 0.0:
		_shake_timer = maxf(0.0, _shake_timer - delta)
		var mag: float = 11.0 * (_shake_timer / 0.90)
		_shake_offset = Vector2(sin(_elapsed * 64.0) * mag, cos(_elapsed * 53.0) * mag * 0.75)
		position = _shake_offset
	elif not position.is_zero_approx():
		_shake_offset = Vector2.ZERO
		position = Vector2.ZERO

	var eliminated_pids: Array[int] = []
	var finished_pids: Array[int] = []

	for r: RiderState in _riders:
		if r.alive and not r.finished:
			r.is_held = bool(held_map.get(r.pid, false))
			var step_res: Dictionary = FlappyRules.step_jetpack_y(r.y_norm, r.vy_norm, r.is_held, delta)
			r.y_norm = float(step_res["y_norm"])
			r.vy_norm = float(step_res["vy_norm"])
			r.course_distance = world_scroll_x + r.x
			r.thrust_glow = minf(1.0, r.thrust_glow + delta * 9.0) if r.is_held else maxf(0.0, r.thrust_glow - delta * 6.5)
			r.pitch_rad = lerpf(r.pitch_rad, clampf(r.vy_norm * 0.36, -0.34, 0.30), minf(1.0, delta * 14.0))
			_play_flight_anim(r.character)

			# Update short comet trail
			r.trail_timer += delta
			for i: int in range(r.trail_points.size()):
				r.trail_points[i].x -= speed * delta
			if r.trail_timer >= TRAIL_SAMPLE_INTERVAL:
				r.trail_timer = 0.0
				var t_rect: Rect2 = tier_rects[r.tier_index]
				r.trail_points.push_front(Vector2(r.x - 16.0, r.y_norm * t_rect.size.y + 8.0))
				while r.trail_points.size() > TRAIL_MAX_POINTS:
					r.trail_points.pop_back()

			# Check walls (synced identically across both tiers)
			var hit_wall: bool = false
			var cleared: int = 0
			if course != null:
				for w: FlappyRules.WallSpec in course.walls:
					var wx: float = w.world_x - world_scroll_x
					if wx + w.width * 0.5 < r.x - FlappyRules.PLAYER_HIT_HALF_W:
						cleared += 1
						continue
					if wx - w.width * 0.5 > r.x + FlappyRules.PLAYER_HIT_HALF_W:
						break
					if FlappyRules.check_wall_collision(r.x, r.y_norm, wx, w.width, w.gap_center_norm, w.gap_height_norm):
						hit_wall = true
						break
			r.walls_cleared = cleared

			if hit_wall:
				r.alive = false
				r.is_held = false
				r.elim_age = 0.0
				var t_rect: Rect2 = tier_rects[r.tier_index]
				r.elim_pos = Vector2(r.x, r.y_norm * t_rect.size.y)
				r.elim_vel = Vector2(-135.0, -180.0)
				r.elim_rot = 0.0
				if r.character != null:
					r.character.play_anim(&"flail")
				_spawn_sparks(r.tier_index, r.elim_pos, r.player.color if r.player != null else Color.WHITE, 10)
				eliminated_pids.append(r.pid)
			elif course != null and r.course_distance >= course.finish_world_x:
				r.finished = true
				r.is_held = false
				r.walls_cleared = course.walls.size()
				r.course_distance = course.finish_world_x
				if r.character != null:
					r.character.play_anim(&"dance")
				var t_rect2: Rect2 = tier_rects[r.tier_index]
				_spawn_sparks(r.tier_index, Vector2(r.x, r.y_norm * t_rect2.size.y), GOLD, 12)
				finished_pids.append(r.pid)

		elif r.finished:
			# Glide cheerfully near the Lion Dance Cache
			r.pitch_rad = lerpf(r.pitch_rad, 0.0, minf(1.0, delta * 8.0))
			r.y_norm = lerpf(r.y_norm, 0.52 + sin(_elapsed * 4.5 + r.finish_bob_phase) * 0.06, minf(1.0, delta * 5.0))
			for i: int in range(r.trail_points.size()):
				r.trail_points[i].x -= speed * delta
		elif r.elim_age >= 0.0:
			r.elim_age += delta
			r.elim_vel.y += 980.0 * delta
			r.elim_pos += r.elim_vel * delta
			r.elim_rot += 7.5 * delta
			if r.character != null:
				if r.elim_age > 0.78:
					r.character.visible = false
				else:
					r.character.modulate.a = clampf(1.0 - (r.elim_age / 0.78), 0.0, 1.0)

		_sync_rider_visual(r)

	# Step sparks
	for i: int in range(_sparks.size() - 1, -1, -1):
		var sp: SparkParticle = _sparks[i]
		sp.age += delta
		if sp.age >= sp.lifetime:
			_sparks.remove_at(i)
		else:
			sp.vel.y += 420.0 * delta
			sp.pos += sp.vel * delta

	_refresh_hud_labels()
	_queue_all_redraws()

	return {
		"roar_started": roar_started,
		"eliminated_pids": eliminated_pids,
		"finished_pids": finished_pids,
	}


## Steps visual-only celebration / wind-down after the round concludes.
func step_post_finish(delta: float) -> void:
	_elapsed += delta
	_qi_pulse_time += delta
	if not position.is_zero_approx():
		position = position.lerp(Vector2.ZERO, minf(1.0, delta * 10.0))
	for r: RiderState in _riders:
		if r.finished:
			r.y_norm = lerpf(r.y_norm, 0.52 + sin(_elapsed * 5.0 + r.finish_bob_phase) * 0.05, minf(1.0, delta * 6.0))
			_sync_rider_visual(r)
		elif r.elim_age >= 0.0 and r.elim_age <= 0.85:
			r.elim_age += delta
			r.elim_vel.y += 980.0 * delta
			r.elim_pos += r.elim_vel * delta
			r.elim_rot += 7.5 * delta
			if r.character != null:
				r.character.visible = r.elim_age <= 0.78
				r.character.modulate.a = clampf(1.0 - (r.elim_age / 0.78), 0.0, 1.0)
			_sync_rider_visual(r)
	for i: int in range(_sparks.size() - 1, -1, -1):
		var sp: SparkParticle = _sparks[i]
		sp.age += delta
		if sp.age >= sp.lifetime:
			_sparks.remove_at(i)
		else:
			sp.vel.y += 420.0 * delta
			sp.pos += sp.vel * delta
	_queue_all_redraws()


func count_alive_flying() -> int:
	var n: int = 0
	for r: RiderState in _riders:
		if r.alive and not r.finished:
			n += 1
	return n


func count_finishers() -> int:
	var n: int = 0
	for r: RiderState in _riders:
		if r.finished:
			n += 1
	return n


func build_stats_dict() -> Dictionary:
	var out: Dictionary = {}
	for r: RiderState in _riders:
		out[r.pid] = {
			"finished": r.finished,
			"course_distance": r.course_distance,
			"walls_cleared": r.walls_cleared,
		}
	return out


# ---------------------------------------------------------------------------
# Rendering: Top Scenery + Giant Monster
# ---------------------------------------------------------------------------

func _draw() -> void:
	var scr: Vector2 = FlappyRules.SCREEN_SIZE
	var top_r: Rect2 = FlappyRules.TOP_SCENERY_RECT

	# Full-screen dark ink backdrop behind the bordered tiers (gives crisp gutters).
	var gutter_col: Color = Color(0.11, 0.13, 0.17, 1.0).lerp(Color(0.13, 0.06, 0.19, 1.0), act2_blend)
	draw_rect(Rect2(Vector2.ZERO, scr), gutter_col, true)

	# Top scenery strip with horizontal parallax scroll
	var top_tint: Color = Color.WHITE.lerp(Color(0.76, 0.62, 0.92, 1.0), act2_blend)
	if TEX_TOP_SCENERY != null:
		var scroll_px: float = fposmod(world_scroll_x * 0.18, top_r.size.x)
		draw_texture_rect(TEX_TOP_SCENERY, Rect2(-scroll_px, top_r.position.y, top_r.size.x, top_r.size.y), false, top_tint)
		draw_texture_rect(TEX_TOP_SCENERY, Rect2(top_r.size.x - scroll_px, top_r.position.y, top_r.size.x, top_r.size.y), false, top_tint)
	else:
		draw_rect(top_r, Color(0.78, 0.86, 0.94, 1.0).lerp(Color(0.28, 0.14, 0.40, 1.0), act2_blend), true)

	# Giant Monster in the top scenery strip (peeks -> roars -> stays onscreen during Act 2!)
	_draw_giant_monster(top_r)

	# Compact progress bar in the top-center/left of the top scenery strip
	_draw_progress_bar(top_r)

	# Bottom divider of top scenery strip
	draw_line(Vector2(0.0, top_r.end.y), Vector2(scr.x, top_r.end.y), INK_DARK, 4.0, false)


func _monster_anchor_pos() -> Vector2:
	return Vector2(1500.0, 96.0)


func _draw_giant_monster(top_r: Rect2) -> void:
	if monster_phase == MonsterPhase.HIDDEN:
		return

	var base_w: float = 290.0
	var base_h: float = 178.0
	var anchor: Vector2 = _monster_anchor_pos()
	var tex: Texture2D = TEX_MONSTER_PEEK
	var y_off: float = 0.0
	var scale_mult: float = 1.0

	match monster_phase:
		MonsterPhase.PEEKING:
			tex = TEX_MONSTER_PEEK
			var span: float = maxf(1.0, course.roar_start_x - course.peek_start_x) if course != null else 400.0
			var pt: float = clampf((world_scroll_x - (course.peek_start_x if course != null else 0.0)) / span, 0.0, 1.0)
			# Slowly rises up from behind the mountain ridge!
			y_off = lerpf(88.0, 26.0, pt) + sin(_elapsed * 3.8) * 4.0
			scale_mult = lerpf(0.86, 0.98, pt)
		MonsterPhase.ROARING:
			tex = TEX_MONSTER_ROAR
			var rt: float = clampf(1.0 - (_roar_timer / 1.45), 0.0, 1.0)
			scale_mult = 1.06 + sin(rt * PI) * 0.14
			y_off = -10.0 + sin(_elapsed * 44.0) * 4.5
			# Roar shockwave rings behind the monster
			var ring_r: float = 70.0 + rt * 260.0
			var ring_a: float = (1.0 - rt) * 0.85
			draw_arc(anchor, ring_r, 0.0, TAU, 28, Color(GOLD.r, GOLD.g, GOLD.b, ring_a), 6.0, false)
			draw_arc(anchor, ring_r * 0.72, 0.0, TAU, 28, Color(QI_GLOW.r, QI_GLOW.g, QI_GLOW.b, ring_a), 5.0, false)
		MonsterPhase.CHASING:
			tex = TEX_MONSTER_IDLE
			scale_mult = 1.0 + sin(_elapsed * 4.2) * 0.03
			y_off = -6.0 + sin(_elapsed * 3.1) * 6.0
			# Swirling purple aura behind monster while pouring Qi
			var aura_r: float = 112.0 + sin(_elapsed * 5.0) * 10.0
			draw_circle(anchor + Vector2(0.0, y_off), aura_r, Color(QI_DEEP.r, QI_DEEP.g, QI_DEEP.b, 0.32))
			draw_arc(anchor + Vector2(0.0, y_off), aura_r, 0.0, TAU, 24, Color(QI_GLOW.r, QI_GLOW.g, QI_GLOW.b, 0.55), 3.0, false)

	var w: float = base_w * scale_mult
	var h: float = base_h * scale_mult
	var draw_pos: Vector2 = Vector2(anchor.x - w * 0.5, clampf(anchor.y - h * 0.5 + y_off, 2.0, top_r.end.y - 24.0))
	if tex != null:
		draw_texture_rect(tex, Rect2(draw_pos, Vector2(w, h)), false, Color.WHITE)


func _draw_progress_bar(top_r: Rect2) -> void:
	if course == null:
		return
	var bar_rect: Rect2 = Rect2(28.0, top_r.end.y - 34.0, 520.0, 18.0)
	draw_rect(bar_rect, Color(0.10, 0.11, 0.15, 0.82), true)

	var lead_dist: float = 0.0
	for r: RiderState in _riders:
		lead_dist = maxf(lead_dist, r.course_distance)
	var prog: float = clampf(lead_dist / maxf(1.0, course.finish_world_x), 0.0, 1.0)
	var fill_col: Color = JADE.lerp(QI_GLOW, act2_blend)
	draw_rect(Rect2(bar_rect.position + Vector2(2.0, 2.0), Vector2((bar_rect.size.x - 4.0) * prog, bar_rect.size.y - 4.0)), fill_col, true)

	# Finish gold cap (no mid-bar tick so the monster entrance stays a surprise!)
	draw_rect(Rect2(bar_rect.end.x - 6.0, bar_rect.position.y, 6.0, bar_rect.size.y), GOLD, true)
	draw_rect(bar_rect, INK_DARK, false, 3.0)


# ---------------------------------------------------------------------------
# Rendering: Clipped Flight Tier (Walls, Trails, Swords, Lion Cache)
# ---------------------------------------------------------------------------

func _draw_tier(canvas: TierCanvas, tier_idx: int) -> void:
	var sz: Vector2 = canvas.size
	var w: float = sz.x
	var h: float = sz.y

	# 1. Parallax sky backdrop (shifts into purple Qi atmosphere in Act 2)
	var sky_tint: Color = Color.WHITE.lerp(Color(0.68, 0.56, 0.88, 1.0), act2_blend)
	if TEX_SKY_BG != null:
		var scroll_px: float = fposmod(world_scroll_x * 0.25, w)
		canvas.draw_texture_rect(TEX_SKY_BG, Rect2(-scroll_px, 0.0, w, h), false, sky_tint)
		canvas.draw_texture_rect(TEX_SKY_BG, Rect2(w - scroll_px, 0.0, w, h), false, sky_tint)
	else:
		canvas.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.88, 0.93, 0.97, 1.0).lerp(Color(0.24, 0.14, 0.36, 1.0), act2_blend), true)

	# 2. Subtle pod-column vertical guide lines (visible in Ready Check, fade smoothly after takeoff)
	if tier_idx < pod_columns.size():
		var cols: Array = pod_columns[tier_idx] as Array
		for col_var: Variant in cols:
			var col_d: Dictionary = col_var as Dictionary
			var cx: float = float(col_d["center_x"])
			if _guide_alpha > 0.01:
				var line_col: Color = Color(1.0, 1.0, 1.0, 0.32 * _guide_alpha)
				var dash_y: float = 16.0
				while dash_y < h - 38.0:
					canvas.draw_line(Vector2(cx, dash_y), Vector2(cx, minf(dash_y + 12.0, h - 38.0)), line_col, 2.0, false)
					dash_y += 24.0

	# 3. Synced Walls (Act 1 normal walls + Act 2 corrupted purple Qi walls)
	if course != null:
		for wall: FlappyRules.WallSpec in course.walls:
			var wx: float = wall.world_x - world_scroll_x
			var half_w: float = wall.width * 0.5
			if wx + half_w < -60.0 or wx - half_w > w + 120.0:
				continue

			var gap_top_y: float = wall.gap_top_norm() * h
			var gap_bot_y: float = wall.gap_bottom_norm() * h
			var wall_tex: Texture2D = TEX_WALL_QI if wall.is_act2_qi else TEX_WALL_NORMAL

			# Act 2 walls materialize dramatically out of purple Qi as they enter from the right!
			var alpha: float = 1.0
			var scale_x: float = 1.0
			if wall.is_act2_qi and wx > w - 220.0:
				var form_t: float = clampf((w + 90.0 - wx) / 310.0, 0.0, 1.0)
				alpha = clampf(0.28 + form_t * 0.72, 0.28, 1.0)
				scale_x = lerpf(0.55, 1.0, form_t)

			var draw_w: float = wall.width * scale_x
			var x0: float = wx - draw_w * 0.5
			var tint: Color = Color(1.0, 1.0, 1.0, alpha)

			# Upper wall segment (0 -> gap_top_y)
			if gap_top_y > 2.0:
				var top_seg: Rect2 = Rect2(x0, 0.0, draw_w, gap_top_y)
				if wall_tex != null:
					canvas.draw_texture_rect(wall_tex, top_seg, false, tint)
				else:
					canvas.draw_rect(top_seg, QI_DEEP if wall.is_act2_qi else Color(0.52, 0.65, 0.45, alpha), true)
				# Crisp mouth lip so the safe opening reads instantly from the couch
				var lip_col: Color = QI_GLOW if wall.is_act2_qi else GOLD
				canvas.draw_rect(Rect2(x0 - 4.0, gap_top_y - 10.0, draw_w + 8.0, 10.0), Color(lip_col.r, lip_col.g, lip_col.b, alpha), true)
				canvas.draw_rect(Rect2(x0 - 4.0, gap_top_y - 10.0, draw_w + 8.0, 10.0), Color(INK_DARK.r, INK_DARK.g, INK_DARK.b, alpha), false, 3.0)

			# Lower wall segment (gap_bot_y -> h)
			if gap_bot_y < h - 2.0:
				var bot_seg: Rect2 = Rect2(x0, gap_bot_y, draw_w, h - gap_bot_y)
				if wall_tex != null:
					canvas.draw_texture_rect(wall_tex, bot_seg, false, tint)
				else:
					canvas.draw_rect(bot_seg, QI_DEEP if wall.is_act2_qi else Color(0.52, 0.65, 0.45, alpha), true)
				var lip_col2: Color = QI_GLOW if wall.is_act2_qi else GOLD
				canvas.draw_rect(Rect2(x0 - 4.0, gap_bot_y, draw_w + 8.0, 10.0), Color(lip_col2.r, lip_col2.g, lip_col2.b, alpha), true)
				canvas.draw_rect(Rect2(x0 - 4.0, gap_bot_y, draw_w + 8.0, 10.0), Color(INK_DARK.r, INK_DARK.g, INK_DARK.b, alpha), false, 3.0)

			# Swirling purple Qi orbs feeding newly formed Act 2 walls on the right edge
			if wall.is_act2_qi and wx > w - 260.0 and TEX_QI_STREAM != null:
				var orb_sz: float = 68.0
				var orb_a: float = clampf((wx - (w - 260.0)) / 260.0, 0.0, 0.9)
				canvas.draw_texture_rect(TEX_QI_STREAM, Rect2(wx - orb_sz * 0.5, gap_top_y - orb_sz * 0.5, orb_sz, orb_sz), false, Color(1.0, 1.0, 1.0, orb_a))
				canvas.draw_texture_rect(TEX_QI_STREAM, Rect2(wx - orb_sz * 0.5, gap_bot_y - orb_sz * 0.5, orb_sz, orb_sz), false, Color(1.0, 1.0, 1.0, orb_a))

	# 4. Finish Clearing: Glowing Gate + Cache of slightly transparent Chinese Lion Dance Vehicles
	#    positioned further to the right so players fly through an open wall-free clearing first
	#    and finally see the cache appear on the right as they reach the end!
	if course != null:
		var fin_x: float = course.finish_world_x - world_scroll_x
		if fin_x > -280.0 and fin_x < w + 320.0:
			canvas.draw_rect(Rect2(fin_x - 10.0, 0.0, 20.0, h), Color(GOLD.r, GOLD.g, GOLD.b, 0.42), true)
			canvas.draw_line(Vector2(fin_x, 0.0), Vector2(fin_x, h), GOLD, 5.0, false)

		var cache_x: float = course.cache_world_x - world_scroll_x
		if cache_x > -360.0 and cache_x < w + 420.0:
			var cache_h: float = clampf(h * 0.48, 168.0, 260.0)
			var cache_w: float = cache_h * (512.0 / 320.0)
			var cache_pos: Vector2 = Vector2(
				cache_x,
				h * 0.5 - cache_h * 0.5 + sin(_elapsed * 3.0) * 6.0,
			)
			# Soft golden aura behind cache
			canvas.draw_circle(cache_pos + Vector2(cache_w * 0.5, cache_h * 0.5), cache_h * 0.54, Color(GOLD.r, GOLD.g, GOLD.b, 0.24))
			if TEX_LION_CACHE != null:
				canvas.draw_texture_rect(TEX_LION_CACHE, Rect2(cache_pos, Vector2(cache_w, cache_h)), false, Color(1.0, 1.0, 1.0, 0.88))

	# 5. Short comet trails + flying swords beneath every living / finishing rider in this tier
	var sword_w: float = clampf(h * 0.20, 66.0, 108.0)
	var sword_h: float = sword_w * (96.0 / 256.0)
	for r: RiderState in _riders:
		if r.tier_index != tier_idx:
			continue
		if not r.alive and not r.finished:
			continue
		var p_col: Color = r.player.color if r.player != null else Color.WHITE

		# Short crisp player-colored comet trail
		if r.trail_points.size() >= 2:
			for i: int in range(r.trail_points.size() - 1):
				var frac: float = 1.0 - float(i) / float(r.trail_points.size())
				var c: Color = Color(p_col.r, p_col.g, p_col.b, frac * 0.58)
				canvas.draw_line(r.trail_points[i], r.trail_points[i + 1], c, maxf(2.0, frac * 6.5), false)

		var pos: Vector2 = Vector2(r.x, r.y_norm * h)

		# Input-reactive Qi thrust jet flame behind sword hilt when button is held!
		if r.thrust_glow > 0.05:
			var jet_len: float = (18.0 + 18.0 * r.thrust_glow + sin(_elapsed * 45.0 + float(r.pid)) * 5.0)
			var hilt_pos: Vector2 = pos + Vector2(-sword_w * 0.42, 8.0)
			var tail_pos: Vector2 = hilt_pos + Vector2(-jet_len, jet_len * 0.32)
			canvas.draw_line(hilt_pos, tail_pos, Color(p_col.r, p_col.g, p_col.b, 0.85 * r.thrust_glow), 10.0, false)
			canvas.draw_line(hilt_pos, hilt_pos.lerp(tail_pos, 0.65), Color(1.0, 0.98, 0.82, 0.95 * r.thrust_glow), 5.0, false)

		# Finish golden halo
		if r.finished:
			canvas.draw_arc(pos + Vector2(0.0, -14.0), sword_w * 0.48, 0.0, TAU, 20, GOLD, 3.5, false)

		# Flying sword right beneath the character's feet
		if TEX_SWORD != null:
			var sword_center: Vector2 = pos + Vector2(2.0, 8.0)
			canvas.draw_set_transform(sword_center, r.pitch_rad, Vector2.ONE)
			var sw_tint: Color = Color.WHITE.lerp(p_col, 0.22 + r.thrust_glow * 0.25)
			canvas.draw_texture_rect(TEX_SWORD, Rect2(-sword_w * 0.5, -sword_h * 0.5, sword_w, sword_h), false, sw_tint)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_tier_foreground(fx_layer: Node2D, tier_idx: int) -> void:
	if tier_idx >= tier_rects.size():
		return
	var h: float = tier_rects[tier_idx].size.y

	# Draw sparks on top of characters inside this tier
	for sp: SparkParticle in _sparks:
		if sp.tier_index != tier_idx:
			continue
		var a: float = clampf(1.0 - (sp.age / maxf(0.01, sp.lifetime)), 0.0, 1.0)
		fx_layer.draw_circle(sp.pos, sp.size * (0.45 + 0.55 * a), Color(sp.color.r, sp.color.g, sp.color.b, a))

	# Persistent pod-hat anchor badges pinned along the bottom edge of each tier under each pod column
	if tier_idx < pod_columns.size():
		var cols: Array = pod_columns[tier_idx] as Array
		var badge_r: float = 16.0
		var badge_y: float = h - 22.0
		for col_var: Variant in cols:
			var col_d: Dictionary = col_var as Dictionary
			var cx: float = float(col_d["center_x"])
			var hat_id: String = String(col_d.get("hat_id", ""))
			fx_layer.draw_circle(Vector2(cx, badge_y), badge_r + 2.5, Color(0.10, 0.11, 0.15, 0.78))
			fx_layer.draw_arc(Vector2(cx, badge_y), badge_r + 2.5, 0.0, TAU, 16, TRIM_ACT1.lerp(TRIM_ACT2, act2_blend), 2.5, false)
			var hat_tex: Texture2D = Players.get_hat_icon_texture(hat_id) if (Players != null and hat_id != "") else null
			if hat_tex != null:
				var hs: float = badge_r * 1.75
				var hat_rect: Rect2 = Players.fit_texture_rect(hat_tex, Rect2(cx - hs * 0.5, badge_y - hs * 0.5, hs, hs))
				fx_layer.draw_texture_rect(hat_tex, hat_rect, false, Color.WHITE)


func _draw_top_overlay() -> void:
	if _top_fx_overlay == null:
		return

	# 1. Crisp double borders around each flight tier (reads as two groups in their own mazes!)
	var trim_col: Color = TRIM_ACT1.lerp(TRIM_ACT2, act2_blend)
	for rect: Rect2 in tier_rects:
		_top_fx_overlay.draw_rect(rect, INK_DARK, false, 7.0)
		var inner: Rect2 = Rect2(rect.position + Vector2(3.5, 3.5), rect.size - Vector2(7.0, 7.0))
		_top_fx_overlay.draw_rect(inner, trim_col, false, 3.0)

	# 2. Purple Qi streams visibly pouring down from the giant monster while Act 2 walls are forming
	#    (fades smoothly out once the final wall has spawned so the finish clearing feels wide open!)
	if monster_phase == MonsterPhase.ROARING or monster_phase == MonsterPhase.CHASING:
		var stream_fade: float = 1.0
		if course != null and not course.walls.is_empty():
			var last_wall_screen_x: float = course.walls[course.walls.size() - 1].world_x - world_scroll_x
			stream_fade = clampf((last_wall_screen_x - 1350.0) / 450.0, 0.0, 1.0)
		if stream_fade <= 0.01:
			return
		var origin: Vector2 = _monster_anchor_pos() + Vector2(0.0, 56.0)
		var stream_alpha: float = (0.92 if monster_phase == MonsterPhase.ROARING else 0.72) * stream_fade
		for t_idx: int in range(tier_rects.size()):
			var rect: Rect2 = tier_rects[t_idx]
			var target: Vector2 = Vector2(rect.end.x - 16.0, rect.position.y + rect.size.y * 0.45)
			var ctrl: Vector2 = Vector2(rect.end.x + 12.0, (origin.y + target.y) * 0.5)

			var prev_pt: Vector2 = origin
			var segs: int = 12
			for i: int in range(1, segs + 1):
				var u: float = float(i) / float(segs)
				var inv: float = 1.0 - u
				var pt: Vector2 = inv * inv * origin + 2.0 * inv * u * ctrl + u * u * target
				pt.x += sin(_qi_pulse_time * 9.0 + u * 8.0 + float(t_idx) * 2.1) * 14.0
				_top_fx_overlay.draw_line(prev_pt, pt, Color(QI_DEEP.r, QI_DEEP.g, QI_DEEP.b, stream_alpha * 0.75), 14.0, false)
				_top_fx_overlay.draw_line(prev_pt, pt, Color(QI_GLOW.r, QI_GLOW.g, QI_GLOW.b, stream_alpha), 6.0, false)
				prev_pt = pt

			# Flowing purple Qi orbs sliding along the curve into the tier
			if TEX_QI_STREAM != null:
				for k: int in range(3):
					var u2: float = fposmod(_qi_pulse_time * 0.85 + float(k) / 3.0 + float(t_idx) * 0.17, 1.0)
					var inv2: float = 1.0 - u2
					var orb_p: Vector2 = inv2 * inv2 * origin + 2.0 * inv2 * u2 * ctrl + u2 * u2 * target
					var orb_s: float = lerpf(42.0, 62.0, sin(u2 * PI))
					_top_fx_overlay.draw_texture_rect(
						TEX_QI_STREAM,
						Rect2(orb_p - Vector2(orb_s * 0.5, orb_s * 0.5), Vector2(orb_s, orb_s)),
						false,
						Color(1.0, 1.0, 1.0, stream_alpha * 0.85),
					)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _sync_rider_visual(r: RiderState) -> void:
	if r.character == null or r.tier_index >= tier_rects.size():
		return
	var h: float = tier_rects[r.tier_index].size.y
	# Scale crisply to tier height (in 2-tier mode ~66 px tall -> 132 real px at 4K; capped nicely in 1-tier)
	var sc: float = clampf(h / 1450.0, 0.24, 0.38)
	r.character.scale = Vector2(sc, sc)
	if r.alive or r.finished:
		r.character.position = Vector2(r.x, r.y_norm * h + 4.0)
		r.character.rotation = r.pitch_rad * 0.55
	elif r.elim_age >= 0.0:
		r.character.position = r.elim_pos
		r.character.rotation = r.elim_rot


func _spawn_sparks(tier_idx: int, pos: Vector2, col: Color, count: int) -> void:
	for i: int in range(count):
		var sp: SparkParticle = SparkParticle.new()
		sp.tier_index = tier_idx
		sp.pos = pos
		var ang: float = (TAU * float(i) / float(maxi(1, count))) + sin(_elapsed * 19.0 + float(i)) * 0.35
		var spd: float = 110.0 + float((i * 47) % 130)
		sp.vel = Vector2(cos(ang) * spd, sin(ang) * spd - 60.0)
		sp.color = col
		sp.size = 5.5 + float(i % 4)
		sp.lifetime = 0.36 + float(i % 3) * 0.08
		_sparks.append(sp)


func _play_flight_anim(ch: PartyCharacter) -> void:
	if ch == null:
		return
	var target_anim: StringName = &"idle"
	if ch.body_sprite != null and ch.body_sprite.sprite_frames != null and ch.body_sprite.sprite_frames.has_animation(&"sword_flying"):
		target_anim = &"sword_flying"
	if ch.body_sprite != null and ch.body_sprite.animation == target_anim and ch.body_sprite.is_playing():
		return
	ch.play_anim(target_anim)


func _refresh_hud_labels() -> void:
	if _act_label != null:
		match monster_phase:
			MonsterPhase.HIDDEN, MonsterPhase.PEEKING:
				_act_label.text = "FLYING SWORD TRIAL"
				_act_label.add_theme_color_override("font_color", Color.WHITE)
			MonsterPhase.ROARING:
				_act_label.text = "ROAR!!"
				_act_label.add_theme_color_override("font_color", QI_GLOW)
			MonsterPhase.CHASING:
				_act_label.text = "ESCAPE THE BEAST!"
				_act_label.add_theme_color_override("font_color", QI_GLOW)

	if _count_label != null:
		var total: int = _riders.size()
		var flying: int = count_alive_flying()
		var fin: int = count_finishers()
		if fin > 0:
			_count_label.text = "%d Reached the End!  ·  %d Still Flying" % [fin, flying]
			_count_label.add_theme_color_override("font_color", GOLD)
		else:
			_count_label.text = "%d / %d Still Flying  ·  Hold Button to Rise" % [flying, total]
			_count_label.add_theme_color_override("font_color", Color(0.95, 0.96, 1.0, 0.95))


func _queue_all_redraws() -> void:
	queue_redraw()
	for tc: TierCanvas in _tier_canvases:
		tc.queue_redraw()
	for fx: Node2D in _tier_fx_layers:
		fx.queue_redraw()
	if _top_fx_overlay != null:
		_top_fx_overlay.queue_redraw()


func _clear_stage_nodes() -> void:
	for child: Node in get_children():
		child.queue_free()
	_riders.clear()
	_riders_by_pid.clear()
	_tier_canvases.clear()
	_tier_char_layers.clear()
	_tier_fx_layers.clear()
	_tier_labels.clear()
	_top_fx_overlay = null
	_act_label = null
	_count_label = null


func _make_cached_label(font_sz: int, color: Color, outline_col: Color, outline_sz: int) -> Label:
	var lbl: Label = Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_override("font", FONT_BOLD)
	lbl.add_theme_font_size_override("font_size", font_sz)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_color_override("font_outline_color", outline_col)
	lbl.add_theme_constant_override("outline_size", outline_sz)
	return lbl
