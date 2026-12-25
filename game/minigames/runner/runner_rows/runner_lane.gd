class_name RunnerLane
extends Node2D
## One player's private Runner Rows lane inside a SplitScreen SubViewport
## (game-plan Section 6a).
##
## Authored at a fixed vertical height (270 units) so SplitScreen's Camera2D
## zoom scales cleanly across 1-32 players and 1080p/4K displays.
## Uses placeholder art from res://art/background/ and res://art/objects/ so
## dropping in final Procreate exports updates the game automatically.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const TEX_BG: Texture2D = preload("res://art/background/runner_row_bg.png")
const TEX_GROUND: Texture2D = preload("res://art/background/runner_ground.png")
const TEX_OBS_LOW: Texture2D = preload("res://art/objects/runner_obstacle_low.png")
const TEX_OBS_HIGH: Texture2D = preload("res://art/objects/runner_obstacle_high.png")

const INK_COLOR: Color = Color(0.14, 0.14, 0.18, 1.0)
const BASE_CHAR_SCALE: float = 0.42
const GROUND_Y_FRAC: float = 0.355   # In a 270u lane (-135..+135), ground sits at +96u -> 231u sky headroom


class DustPuff extends RefCounted:
	var track_x: float = 0.0    # World track X so landing dust stays on the ground spot
	var y: float = 0.0
	var vel: Vector2 = Vector2.ZERO
	var radius: float = 6.0
	var age: float = 0.0
	var lifetime: float = 0.28
	var color: Color = Color.WHITE


var player: Player = null
var course: RunnerCourse = null
var body: RunnerBody = RunnerBody.new()

var lane_height: float = 270.0
var visible_width: float = 960.0
var is_alive: bool = true
var is_running: bool = false
var is_ready_practice: bool = false
var is_victory: bool = false
var is_finishing_runout: bool = false

var _camera: Camera2D = null
var _character: PartyCharacter = null
var _ground_y: float = 96.0
var _char_screen_x: float = -270.0
var _track_x: float = 0.0
var _current_speed: float = 300.0
var _bg_tint: Color = Color.WHITE
var _runout_hold_rem: float = 0.0
var _runout_triggered_obs_id: int = -1

var _squash_timer: float = 0.0
var _squash_kind: int = 0   # 0 = none, 1 = takeoff stretch, 2 = land squash
var _tumble_vel: Vector2 = Vector2.ZERO
var _tumble_pos: Vector2 = Vector2.ZERO
var _tumble_rot: float = 0.0
var _tumble_ang_vel: float = 0.0
var _hit_flash: float = 0.0
var _puffs: Array[DustPuff] = []
var _fx_rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_fx_rng.randomize()
	_ensure_nodes()


func setup_lane(p_player: Player, p_lane_height: float, p_visible_width: float) -> void:
	player = p_player
	lane_height = maxf(120.0, p_lane_height)
	visible_width = maxf(240.0, p_visible_width)
	_ensure_nodes()

	body.reset()
	is_alive = true
	is_running = false
	is_ready_practice = false
	is_victory = false
	is_finishing_runout = false
	_track_x = 0.0
	_current_speed = 300.0
	_runout_hold_rem = 0.0
	_runout_triggered_obs_id = -1
	_squash_timer = 0.0
	_squash_kind = 0
	_tumble_pos = Vector2.ZERO
	_tumble_vel = Vector2.ZERO
	_tumble_rot = 0.0
	_tumble_ang_vel = 0.0
	_hit_flash = 0.0
	_puffs.clear()

	_ground_y = lane_height * GROUND_Y_FRAC
	_update_char_anchor()

	if player != null:
		_bg_tint = Color.WHITE.lerp(player.color, 0.08)
		player.apply_to_character(_character, Players.get_hat_texture(player.hat_id) if Players != null else null)
		_character.player_number = 0
	else:
		_bg_tint = Color.WHITE

	_character.rotation = 0.0
	_character.scale = Vector2(BASE_CHAR_SCALE, BASE_CHAR_SCALE)
	_character.position = Vector2(_char_screen_x, _ground_y)
	_character.play_anim(&"idle")
	queue_redraw()


func configure_course(p_course: RunnerCourse) -> void:
	course = p_course
	queue_redraw()


func on_lane_viewport_resized(vis_w: float, vis_h: float) -> void:
	visible_width = maxf(240.0, vis_w)
	lane_height = maxf(120.0, vis_h)
	_ground_y = lane_height * GROUND_Y_FRAC
	_update_char_anchor()
	if _character != null and is_alive:
		_character.position = Vector2(_char_screen_x, _ground_y + body.y)
	queue_redraw()


func get_lane_camera() -> Camera2D:
	_ensure_nodes()
	return _camera


func start_running() -> void:
	is_ready_practice = false
	is_running = true
	body.jump_buffer_timer = 0.0
	if is_alive and _character != null:
		_character.play_anim(body.get_anim_name(&"run"))


func set_ready_practice(enabled: bool) -> void:
	is_ready_practice = enabled
	if not enabled:
		body.jump_buffer_timer = 0.0
		body.notify_release()


func get_ready_world_center() -> Vector2:
	return Vector2(_char_screen_x, _ground_y - 44.0)


func get_ready_world_square_size() -> float:
	return 126.0


func notify_button_pressed() -> void:
	if is_alive and (is_running or is_ready_practice):
		body.notify_press()


func notify_button_released() -> void:
	if is_alive and (is_running or is_ready_practice):
		body.notify_release()


## Steps in-place jumping during Ready Check (idle pose when grounded, full low/high jump physics).
func step_ready_practice(delta: float, is_held: bool) -> void:
	_update_puffs(delta)
	if not is_alive:
		return
	body.step(delta, is_held)
	if body.just_jumped:
		_squash_kind = 1
		_squash_timer = 0.12
	elif body.just_landed:
		_squash_kind = 2
		_squash_timer = 0.10
		_spawn_puff_burst(_track_x, _ground_y, 5, Color(0.86, 0.82, 0.75, 0.85))
	_sync_character_visual(delta, 0.0)
	queue_redraw()


## Smoothly lands any runner still mid-air after Ready Check ends during the 3-2-1 countdown.
func step_ready_settle(delta: float) -> void:
	_update_puffs(delta)
	if not is_alive:
		return
	if not body.on_ground or body.land_timer > 0.0:
		body.step(delta, false)
		if body.just_landed:
			_squash_kind = 2
			_squash_timer = 0.10
			_spawn_puff_burst(_track_x, _ground_y, 5, Color(0.86, 0.82, 0.75, 0.85))
	_sync_character_visual(delta, 0.0)
	queue_redraw()


## Advances this lane by `delta`. Returns true on the exact tick the runner hits an obstacle.
func step_lane(delta: float, track_x: float, speed: float, is_held: bool) -> bool:
	_update_puffs(delta)
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta * 3.5)

	if not is_alive:
		_update_tumble(delta)
		queue_redraw()
		return false

	_track_x = track_x
	_current_speed = speed
	if is_running:
		body.step(delta, is_held)

		if body.just_jumped:
			_squash_kind = 1
			_squash_timer = 0.12
		elif body.just_landed:
			_squash_kind = 2
			_squash_timer = 0.10
			_spawn_puff_burst(_track_x, _ground_y, 5, Color(0.86, 0.82, 0.75, 0.85))

	_sync_character_visual(delta, speed)

	# Check obstacle collision in track coordinates.
	if is_running and course != null:
		var player_rect: Rect2 = body.get_hitbox(_track_x, _ground_y)
		var nearby: Array[RunnerCourse.Obstacle] = course.get_obstacles_in_range(_track_x - 220.0, _track_x + 220.0)
		for obs: RunnerCourse.Obstacle in nearby:
			if player_rect.intersects(obs.get_hitbox(_ground_y)):
				queue_redraw()
				return true

	queue_redraw()
	return false


func trigger_hit() -> void:
	if not is_alive:
		return
	is_alive = false
	is_running = false
	_hit_flash = 1.0
	_tumble_pos = Vector2(_char_screen_x, _ground_y + body.y)
	_tumble_vel = Vector2(-135.0, -290.0)
	_tumble_rot = 0.0
	_tumble_ang_vel = -8.5
	if _character != null:
		_character.play_anim(&"flail")
		_character.scale = Vector2(BASE_CHAR_SCALE * 1.18, BASE_CHAR_SCALE * 0.82)
	var puff_col: Color = player.color.lightened(0.35) if player != null else Color(0.95, 0.72, 0.45, 0.95)
	_spawn_puff_burst(_track_x, _ground_y + body.y - 24.0, 10, puff_col)
	queue_redraw()


## Begins post-round run-out: surviving runners keep running & finish clearing
## any obstacle they are jumping over or right next to instead of stopping inside one.
func begin_finish_runout() -> void:
	if not is_alive:
		return
	is_running = false
	is_finishing_runout = true
	is_victory = false
	_runout_hold_rem = 0.0
	_runout_triggered_obs_id = -1
	if not body.on_ground and body.is_holding_jump:
		_runout_hold_rem = maxf(0.0, body.max_hold_time - body.hold_elapsed)


## Returns true once this surviving runner is safely on open ground past any obstacle.
func is_clear_for_victory(track_x: float) -> bool:
	if not is_alive or is_victory:
		return true
	if not body.on_ground:
		return false
	if course == null:
		return true
	var nearby: Array[RunnerCourse.Obstacle] = course.get_obstacles_in_range(track_x - 240.0, track_x + 240.0)
	for obs: RunnerCourse.Obstacle in nearby:
		# Not clear if still overlapping/just past an obstacle or right in front of one.
		if track_x > obs.get_front_x() - 95.0 and track_x < obs.get_trail_x() + 45.0:
			return false
	return true


## Advances a surviving runner smoothly through post-round obstacle clearance.
## Returns true once the runner has landed on clear ground past the obstacle.
func step_victory_runout(delta: float, track_x: float, speed: float) -> bool:
	_update_puffs(delta)
	if _hit_flash > 0.0:
		_hit_flash = maxf(0.0, _hit_flash - delta * 3.5)

	if not is_alive:
		_update_tumble(delta)
		queue_redraw()
		return true

	_track_x = track_x
	_current_speed = speed
	if is_victory:
		_sync_character_visual(delta, 0.0)
		queue_redraw()
		return true

	# If an obstacle is immediately ahead during run-out, cleanly auto-hop over it
	# so the winner never collides with a box while coasting to a stop.
	var want_held: bool = false
	if _runout_hold_rem > 0.0:
		_runout_hold_rem -= delta
		if _runout_hold_rem > 0.0:
			want_held = true
		else:
			body.notify_release()
	elif course != null:
		var obs: RunnerCourse.Obstacle = course.get_next_obstacle(track_x)
		if obs != null and obs.id != _runout_triggered_obs_id:
			var dist_to_front: float = obs.get_front_x() - track_x
			var lead_s: float = 0.22 if obs.kind == RunnerCourse.ObstacleKind.HIGH else 0.14
			if dist_to_front <= speed * lead_s and dist_to_front >= -obs.width * 0.5 and (body.on_ground or (body.vel_y > 0.0 and absf(body.y) < 38.0)):
				_runout_triggered_obs_id = obs.id
				body.notify_press()
				if obs.kind == RunnerCourse.ObstacleKind.HIGH or obs.count >= 4:
					_runout_hold_rem = 0.30
				elif obs.count >= 2:
					_runout_hold_rem = 0.18
				else:
					_runout_hold_rem = 0.04
				want_held = true

	body.step(delta, want_held)
	if body.just_jumped:
		_squash_kind = 1
		_squash_timer = 0.12
	elif body.just_landed:
		_squash_kind = 2
		_squash_timer = 0.10
		_spawn_puff_burst(_track_x, _ground_y, 5, Color(0.86, 0.82, 0.75, 0.85))

	_sync_character_visual(delta, speed)
	queue_redraw()
	return is_clear_for_victory(track_x)


func trigger_victory() -> void:
	is_running = false
	is_finishing_runout = false
	is_victory = true
	if is_alive and _character != null:
		body.y = 0.0
		body.vel_y = 0.0
		body.on_ground = true
		_character.rotation = 0.0
		_character.scale = Vector2(BASE_CHAR_SCALE, BASE_CHAR_SCALE)
		_character.position = Vector2(_char_screen_x, _ground_y)
		_character.play_anim(&"dance")
	queue_redraw()


func _sync_character_visual(delta: float, speed: float) -> void:
	if _character == null:
		return

	var target_anim: StringName = &"idle"
	if is_victory:
		target_anim = &"dance"
	elif is_running or is_finishing_runout:
		target_anim = body.get_anim_name(&"run")
	elif is_ready_practice or not body.on_ground or body.land_timer > 0.0:
		target_anim = body.get_anim_name(&"idle")

	if _character.body_sprite != null and _character.body_sprite.animation != target_anim:
		_character.play_anim(target_anim)

	# Speed up run animation as track speed ramps up to 5x.
	if target_anim == &"run" and _character.body_sprite != null:
		_character.body_sprite.speed_scale = clampf(speed / 300.0, 0.95, 3.2)
	elif _character.body_sprite != null:
		_character.body_sprite.speed_scale = 1.0

	var sx: float = BASE_CHAR_SCALE
	var sy: float = BASE_CHAR_SCALE
	if _squash_timer > 0.0:
		_squash_timer = maxf(0.0, _squash_timer - delta)
		var t: float = _squash_timer / 0.12
		if _squash_kind == 1:
			# Takeoff vertical stretch
			sx = BASE_CHAR_SCALE * (1.0 - 0.14 * t)
			sy = BASE_CHAR_SCALE * (1.0 + 0.18 * t)
		elif _squash_kind == 2:
			# Landing squash
			sx = BASE_CHAR_SCALE * (1.0 + 0.18 * t)
			sy = BASE_CHAR_SCALE * (1.0 - 0.15 * t)
	elif not body.on_ground and body.is_holding_jump and body.vel_y < -200.0:
		sx = BASE_CHAR_SCALE * 0.94
		sy = BASE_CHAR_SCALE * 1.07

	_character.scale = Vector2(sx, sy)
	_character.position = Vector2(_char_screen_x, _ground_y + body.y)


func _update_tumble(delta: float) -> void:
	if _character == null:
		return
	_tumble_vel.y += 1450.0 * delta
	_tumble_pos += _tumble_vel * delta
	_tumble_rot += _tumble_ang_vel * delta
	if _tumble_pos.y > _ground_y + 12.0:
		_tumble_pos.y = _ground_y + 12.0
		_tumble_vel.y = -absf(_tumble_vel.y) * 0.36
		_tumble_vel.x *= 0.65
		_tumble_ang_vel *= 0.55
	_character.position = _tumble_pos
	_character.rotation = _tumble_rot


func _spawn_puff_burst(origin_track_x: float, origin_y: float, count: int, col: Color) -> void:
	for i: int in range(count):
		var p: DustPuff = DustPuff.new()
		var spread: float = (float(i) / maxf(1.0, float(count - 1)) - 0.5) * 2.0
		p.track_x = origin_track_x + spread * 12.0
		p.y = origin_y - 3.0 - float(i % 2) * 3.0
		p.vel = Vector2(spread * 38.0, -22.0 - float(i % 3) * 14.0)
		p.radius = 5.0 + float(i % 4) * 2.0
		p.lifetime = 0.28 + float(i % 3) * 0.08
		p.color = col
		_puffs.append(p)


func _update_puffs(delta: float) -> void:
	for i: int in range(_puffs.size() - 1, -1, -1):
		var p: DustPuff = _puffs[i]
		p.age += delta
		if p.age >= p.lifetime:
			_puffs.remove_at(i)
		else:
			p.track_x += p.vel.x * delta
			p.y += p.vel.y * delta
			p.vel *= exp(-5.0 * delta)


func _draw() -> void:
	var half_w: float = maxf(visible_width * 0.5 + 90.0, 340.0)
	var half_h: float = maxf(lane_height * 0.5 + 30.0, 165.0)
	var sky_top: float = -half_h
	var sky_h: float = _ground_y - sky_top

	# 1. Tiled scrolling placeholder background (parallax 0.35x)
	if TEX_BG != null:
		var bg_tile_h: float = maxf(160.0, sky_h)
		var bg_tile_w: float = bg_tile_h * (float(TEX_BG.get_width()) / maxf(1.0, float(TEX_BG.get_height())))
		var bg_offset: float = fposmod(_track_x * 0.35, bg_tile_w)
		var x_bg: float = -half_w - bg_offset
		while x_bg < half_w + bg_tile_w:
			draw_texture_rect(TEX_BG, Rect2(x_bg, sky_top, bg_tile_w, bg_tile_h), false, _bg_tint)
			x_bg += bg_tile_w
	else:
		draw_rect(Rect2(-half_w, sky_top, half_w * 2.0, sky_h), _bg_tint, true)

	# 2. Tiled scrolling placeholder ground strip (1.0x track speed)
	var ground_h: float = maxf(48.0, half_h - _ground_y + 18.0)
	if TEX_GROUND != null:
		var g_tile_w: float = ground_h * (float(TEX_GROUND.get_width()) / maxf(1.0, float(TEX_GROUND.get_height())))
		var g_offset: float = fposmod(_track_x, g_tile_w)
		var x_g: float = -half_w - g_offset
		while x_g < half_w + g_tile_w:
			draw_texture_rect(TEX_GROUND, Rect2(x_g, _ground_y, g_tile_w, ground_h), false, Color.WHITE)
			x_g += g_tile_w
	else:
		draw_rect(Rect2(-half_w, _ground_y, half_w * 2.0, ground_h), Color(0.86, 0.83, 0.77, 1.0), true)
		draw_line(Vector2(-half_w, _ground_y), Vector2(half_w, _ground_y), INK_COLOR, 4.0, true)

	# 3. Ground shadow directly beneath the runner
	if is_alive:
		var height_ratio: float = clampf(1.0 + body.y / 190.0, 0.32, 1.0)
		var shadow_rx: float = 24.0 * height_ratio
		var shadow_col: Color = Color(0.14, 0.14, 0.18, 0.24 * height_ratio)
		draw_set_transform(Vector2(_char_screen_x, _ground_y + 4.0), 0.0, Vector2(shadow_rx, 5.5 * height_ratio))
		draw_circle(Vector2.ZERO, 1.0, shadow_col)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 3b. Speed lines trailing behind the character as track speed ramps up
	if is_alive and (is_running or is_finishing_runout) and not is_victory:
		_draw_speed_lines()

	# 4. Obstacles (low jump & high jump placeholder boxes, including 2x/4x clusters)
	if course != null:
		var min_track_x: float = _track_x + (-half_w - _char_screen_x) - 220.0
		var max_track_x: float = _track_x + (half_w - _char_screen_x) + 220.0
		var visible_obs: Array[RunnerCourse.Obstacle] = course.get_obstacles_in_range(min_track_x, max_track_x)
		for obs: RunnerCourse.Obstacle in visible_obs:
			var tex: Texture2D = TEX_OBS_HIGH if obs.kind == RunnerCourse.ObstacleKind.HIGH else TEX_OBS_LOW
			var fallback_col: Color = Color("#ca3c25") if obs.kind == RunnerCourse.ObstacleKind.HIGH else Color("#e6aa68")
			for idx: int in range(obs.count):
				var r: Rect2 = obs.get_unit_visual_rect(idx, _ground_y)
				r.position.x += (_char_screen_x - _track_x)
				if tex != null:
					draw_texture_rect(tex, r, false, Color.WHITE)
				else:
					draw_rect(r, fallback_col, true)
					draw_rect(r, INK_COLOR, false, 3.0)

	# 5. Particle puffs anchored in track coordinates (landing & hit)
	for p: DustPuff in _puffs:
		var alpha: float = clampf(1.0 - (p.age / maxf(0.01, p.lifetime)), 0.0, 1.0)
		var col: Color = Color(p.color.r, p.color.g, p.color.b, p.color.a * alpha)
		var sx: float = _char_screen_x + (p.track_x - _track_x)
		draw_circle(Vector2(sx, p.y), p.radius * (0.6 + 0.5 * alpha), col)

	# 6. Brief hit flash tint on collision
	if _hit_flash > 0.0:
		draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), Color(1.0, 0.32, 0.25, 0.28 * _hit_flash), true)


func _draw_speed_lines() -> void:
	var base_spd: float = course.base_speed if course != null else 300.0
	var speed_mult: float = _current_speed / maxf(1.0, base_spd)
	if speed_mult <= 1.08:
		return

	# Ease-in quadratic speed-driven single-frame black speed lines:
	# - Track speed increases linearly (1x -> 5x), while speed-line frequency & length
	#   follow t^2 so lines stay sparse/short at low speeds and ramp dramatically near 5x.
	var speed_t: float = clampf((speed_mult - 1.0) / 4.0, 0.0, 1.0)
	var quad: float = speed_t * speed_t  # 0.06 at 2x, 0.25 at 3x, 0.56 at 4x, 1.0 at 5x

	var expected_lines: float = lerpf(0.05, 9.0, quad)
	var whole: int = int(floor(expected_lines))
	var frac: float = expected_lines - float(whole)
	var line_count: int = mini(12, whole + (1 if _fx_rng.randf() < frac else 0))
	if line_count <= 0:
		return

	var min_len: float = lerpf(8.0, 110.0, quad)
	var max_len: float = lerpf(18.0, 195.0, quad)
	var char_feet_y: float = _ground_y + body.y

	for _i: int in range(line_count):
		var y_line: float = char_feet_y - _fx_rng.randf_range(6.0, 72.0)
		var x_right: float = _char_screen_x - _fx_rng.randf_range(14.0, lerpf(26.0, 74.0, quad))
		var seg_len: float = _fx_rng.randf_range(min_len, max_len)
		var x_left: float = x_right - seg_len
		var alpha: float = _fx_rng.randf_range(0.50, 0.92) * lerpf(0.60, 1.0, quad)
		var width: float = lerpf(1.6, 3.2, quad) * _fx_rng.randf_range(0.8, 1.2)
		draw_line(Vector2(x_left, y_line), Vector2(x_right, y_line), Color(0.05, 0.05, 0.06, alpha), width, true)


func _update_char_anchor() -> void:
	# Place runner on the left side with generous sightline ahead even at high
	# speed while staying clear of the top-left PlayerBadge.
	var left_edge: float = -visible_width * 0.5
	var desired_offset: float = clampf(visible_width * 0.18, 72.0, 320.0)
	_char_screen_x = left_edge + desired_offset


func _ensure_nodes() -> void:
	if _camera == null:
		_camera = Camera2D.new()
		_camera.name = "LaneCamera"
		_camera.position = Vector2.ZERO
		add_child(_camera)
		_camera.make_current()

	if _character == null:
		_character = CHARACTER_SCENE.instantiate() as PartyCharacter
		_character.name = "RunnerChar"
		_character.player_number = 0
		_character.z_index = 5
		add_child(_character)
