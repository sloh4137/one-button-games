class_name PodRig
extends Node2D
## Reusable 4-player cooperative Chinese lion dance pod rig (Stages 6-9).
##
## Fixed roles per pod:
##   Seat 0 (P1): Move Left (hold)
##   Seat 1 (P2): Move Right (hold)
##   Seat 2 (P3): Jump (tap / hold for higher jump)
##   Seat 3 (P4): Shoot / Aim (hold to sweep aiming ray & align swords; release to fire)
##
## Visuals:
##   - 4 PartyCharacters standing visibly inside a slightly transparent Chinese
##     lion dance costume overlay, wearing their individual colors and shared pod hat.
##   - 3 floating swords circling around the lion's head (horizontal/slightly tilted,
##     tips matching auto-face direction).
##   - Holding Shoot stops sword circling, displays the sweeping aiming ray, tilts
##     all ready swords along the ray, and highlights the next sword to fire.
##   - Releasing Shoot fires the highlighted sword along the ray (consuming it into
##     a 5-second Qi-forming recharge animation in that circling slot).
##   - Getting hit by another pod's sword stuns this pod for 2.0 seconds.

signal sword_fired(pod: PodRig, origin_pos: Vector2, direction: Vector2, shooter_pid: int)
signal basketball_shot(pod: PodRig, origin_pos: Vector2, launch_vel: Vector2, shooter_pid: int)
signal pump_faked(pod: PodRig, fake_pos: Vector2, faker_pid: int)
signal steal_swiped(pod: PodRig, swipe_origin: Vector2, swipe_facing: int, swiper_pid: int)
signal pod_jumped(pod: PodRig, jumper_pid: int)
signal empty_shoot_clicked(pod: PodRig, shooter_pid: int)
signal ghost_note_pressed(pod: PodRig, seat_idx: int, pid: int)

enum RigMode {
	SWORDS,
	BASKETBALL,
}

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_LION_VEHICLE: Texture2D = preload("res://art/objects/pod_lion_vehicle.png")
const TEX_LION_STUNNED: Texture2D = preload("res://art/objects/pod_lion_stunned.png")
const TEX_SWORD_IDLE: Texture2D = preload("res://art/objects/pod_sword_idle.png")
const TEX_QI_01: Texture2D = preload("res://art/objects/pod_sword_qi_01.png")
const TEX_QI_02: Texture2D = preload("res://art/objects/pod_sword_qi_02.png")
const TEX_QI_03: Texture2D = preload("res://art/objects/pod_sword_qi_03.png")
const TEX_STUN_STARS: Texture2D = preload("res://art/objects/pod_stun_stars.png")
const TEX_BASKETBALL: Texture2D = preload("res://art/objects/bball_ball.png")
const TEX_SWIPE_FX: Texture2D = preload("res://art/objects/bball_swipe_fx.png")
const TEX_HEART_FULL: Texture2D = preload("res://art/objects/waves_heart_full.png")
const TEX_HEART_EMPTY: Texture2D = preload("res://art/objects/waves_heart_empty.png")

const GHOST_NOTE_SYMBOLS: Array[String] = ["♪", "♫", "♬", "♪ ♫"]

const INK_DARK: Color = Color(0.11, 0.12, 0.16, 1.0)
const GOLD_GLOW: Color = Color(1.0, 0.88, 0.34, 1.0)
const QI_CYAN: Color = Color(0.42, 0.88, 0.96, 1.0)
const RAY_COLOR: Color = Color(1.0, 0.86, 0.28, 0.92)
const BALL_ORANGE: Color = Color(0.92, 0.45, 0.15, 1.0)


class SwordSlot extends RefCounted:
	var index: int = 0
	var is_ready: bool = true
	var recharge_elapsed: float = 0.0
	var ready_pop: float = 0.0


class OverlayCanvas extends Node2D:
	var owner_rig: PodRig = null

	func _draw() -> void:
		if owner_rig != null:
			owner_rig._draw_foreground_overlay(self)


var pod_id: int = 1
var hat_id: String = ""
var pod_accent: Color = Color("#ca3c25")
var rig_mode: RigMode = RigMode.SWORDS
var team_side: int = 0
var team_accent: Color = Color.TRANSPARENT

## 4 players ordered by button_index 0..3 (Left, Right, Jump, Shoot).
var seat_players: Array[Player] = []
var seat_characters: Array[PartyCharacter] = []

## Physics state (position is feet-center in 1920x1080 arena coords).
var prev_position: Vector2 = Vector2.ZERO
var velocity: Vector2 = Vector2.ZERO
var on_ground: bool = true
var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var facing_dir: int = 1  # +1 right, -1 left

## Floating sword & aiming state (RigMode.SWORDS).
var sword_slots: Array[SwordSlot] = []
var orbit_phase: float = 0.0
var is_aiming: bool = false
var aim_elev_deg: float = PodPlatformerRules.AIM_START_ELEV_DEG
var aim_sweep_dir: float = 1.0
var highlighted_slot_idx: int = -1

## Basketball possession, power-charge shooting, pump fake & steal lunge state.
var has_ball: bool = false
var ball_aim_phase: float = BasketballRules.BALL_AIM_START_PHASE
var ball_aim_dir: float = 1.0
var ball_aim_velocity: Vector2 = Vector2.ZERO
var ball_launch_dir: Vector2 = Vector2(0.45, -0.89)
var shoot_hold_time: float = 0.0
var _shoot_pressed_with_ball: bool = false
var pump_fake_timer: float = 0.0
var pump_fake_cooldown: float = 0.0
var steal_cooldown: float = 0.0
var steal_swing_timer: float = 0.0
var steal_swing_hit: bool = false
var whiff_recovery_timer: float = 0.0
var steal_immunity_timer: float = 0.0
var pickup_lockout_timer: float = 0.0

## Stun state (2.0s on rival sword hit).
var stun_timer: float = 0.0

## Optional hearts, post-hit invulnerability, and Ghost state (used by Stage 8 Boss Fight).
var max_hearts: int = 0
var hearts: int = 0
var invuln_timer: float = 0.0
var is_ghost: bool = false
var play_bounds_x: Vector2 = Vector2(PodPlatformerRules.ARENA_LEFT_X, PodPlatformerRules.ARENA_RIGHT_X)

## Previous-frame button edges for jump, shoot, and per-seat ghost notes.
var _prev_jump_held: bool = false
var _prev_shoot_held: bool = false
var _prev_seat_held: Array[bool] = [false, false, false, false]
var _ghost_bubbles: Array[Dictionary] = []
var _ghost_note_counter: int = 0

## Visual animation state.
var _elapsed: float = 0.0
var _empty_shake_timer: float = 0.0
var _auto_face_cooldown: float = 0.0
var _hat_texture: Texture2D = null
var _chars_root: Node2D = null
var _overlay_canvas: OverlayCanvas = null
var _cached_platforms: Array[Rect2] = []


func setup_pod(p_pod_id: int, p_players: Array[Player], start_pos: Vector2, initial_facing: int = 1) -> void:
	pod_id = p_pod_id
	position = start_pos
	facing_dir = 1 if initial_facing >= 0 else -1

	seat_players.clear()
	seat_players.resize(4)
	for p: Player in p_players:
		if p != null and p.button_index >= 0 and p.button_index < 4:
			seat_players[p.button_index] = p
			if hat_id == "" and p.hat_id != "":
				hat_id = p.hat_id
	if hat_id != "" and Players != null:
		_hat_texture = Players.get_hat_texture(hat_id)
	if seat_players[3] != null:
		pod_accent = seat_players[3].color
	elif seat_players[0] != null:
		pod_accent = seat_players[0].color

	sword_slots.clear()
	for i: int in range(PodPlatformerRules.MAX_SWORDS):
		var s: SwordSlot = SwordSlot.new()
		s.index = i
		s.is_ready = true
		s.recharge_elapsed = 0.0
		sword_slots.append(s)

	_build_visuals()
	reset_state(start_pos, initial_facing)


func reset_state(start_pos: Vector2, initial_facing: int = 1) -> void:
	position = start_pos
	prev_position = start_pos
	velocity = Vector2.ZERO
	on_ground = true
	coyote_timer = PodPlatformerRules.COYOTE_TIME_SEC
	jump_buffer_timer = 0.0
	facing_dir = 1 if initial_facing >= 0 else -1
	is_aiming = false
	aim_elev_deg = PodPlatformerRules.AIM_START_ELEV_DEG
	aim_sweep_dir = 1.0
	highlighted_slot_idx = -1
	has_ball = false
	ball_aim_phase = BasketballRules.BALL_AIM_START_PHASE
	ball_aim_dir = 1.0
	ball_aim_velocity = Vector2.ZERO
	ball_launch_dir = Vector2(0.45 * float(facing_dir), -0.89).normalized()
	shoot_hold_time = 0.0
	_shoot_pressed_with_ball = false
	pump_fake_timer = 0.0
	pump_fake_cooldown = 0.0
	steal_cooldown = 0.0
	steal_swing_timer = 0.0
	steal_swing_hit = false
	whiff_recovery_timer = 0.0
	steal_immunity_timer = 0.0
	pickup_lockout_timer = 0.0
	stun_timer = 0.0
	invuln_timer = 0.0
	is_ghost = false
	if max_hearts > 0:
		hearts = max_hearts
	_empty_shake_timer = 0.0
	_auto_face_cooldown = 0.0
	_prev_jump_held = false
	_prev_shoot_held = false
	_prev_seat_held = [false, false, false, false]
	_ghost_bubbles.clear()
	for s: SwordSlot in sword_slots:
		s.is_ready = true
		s.recharge_elapsed = 0.0
		s.ready_pop = 0.0
	_update_character_visuals()
	_queue_overlay_redraw()


func set_basketball_mode(p_team_side: int, p_team_accent: Color) -> void:
	rig_mode = RigMode.BASKETBALL
	team_side = -1 if p_team_side < 0 else 1
	team_accent = p_team_accent
	_queue_overlay_redraw()


func give_ball(with_steal_immunity: bool = true) -> void:
	has_ball = true
	is_aiming = false
	ball_aim_phase = BasketballRules.BALL_AIM_START_PHASE
	ball_aim_dir = 1.0
	shoot_hold_time = 0.0
	_shoot_pressed_with_ball = false
	pickup_lockout_timer = 0.0
	whiff_recovery_timer = 0.0
	steal_immunity_timer = BasketballRules.STEAL_IMMUNITY_SEC if with_steal_immunity else 0.0
	_queue_overlay_redraw()


func clear_ball(p_pickup_lockout: float = 0.0) -> void:
	has_ball = false
	is_aiming = false
	shoot_hold_time = 0.0
	_shoot_pressed_with_ball = false
	pickup_lockout_timer = maxf(pickup_lockout_timer, p_pickup_lockout)
	_queue_overlay_redraw()


func apply_steal_whiff_recovery(duration: float = BasketballRules.STEAL_WHIFF_RECOVERY_SEC) -> void:
	whiff_recovery_timer = maxf(whiff_recovery_timer, duration)
	_queue_overlay_redraw()


func get_ball_hold_local_pos() -> Vector2:
	var dribble_bob: float = 0.0
	var lift_y: float = 0.0
	if pump_fake_timer > 0.0:
		var u: float = clampf(pump_fake_timer / BasketballRules.PUMP_FAKE_DURATION_SEC, 0.0, 1.0)
		lift_y = -sin(u * PI) * 40.0
	elif _shoot_pressed_with_ball or is_aiming:
		lift_y = -14.0
	elif on_ground:
		dribble_bob = absf(sin(_elapsed * 7.5)) * 18.0
	var fx: float = 1.0 if facing_dir >= 0 else -1.0
	return Vector2(BasketballRules.BALL_HOLD_OFFSET_X * fx, BasketballRules.BALL_HOLD_OFFSET_Y + dribble_bob + lift_y)


func get_ball_hold_world_pos() -> Vector2:
	return position + get_ball_hold_local_pos()


func is_stunned() -> bool:
	return stun_timer > 0.0


func configure_hearts(p_max_hearts: int) -> void:
	max_hearts = maxi(0, p_max_hearts)
	hearts = max_hearts
	invuln_timer = 0.0
	is_ghost = false
	_ghost_bubbles.clear()
	_update_character_visuals()
	_queue_overlay_redraw()


## Applies `amount` heart damage (respects ghost state and post-hit invuln frames).
## Returns { "damaged": bool, "became_ghost": bool, "hearts_left": int }.
func take_damage(amount: int = 1, p_invuln_sec: float = 1.5) -> Dictionary:
	if is_ghost or invuln_timer > 0.0 or max_hearts <= 0 or amount <= 0:
		return {"damaged": false, "became_ghost": false, "hearts_left": hearts}
	hearts = maxi(0, hearts - amount)
	var became_ghost: bool = false
	if hearts <= 0:
		is_ghost = true
		became_ghost = true
		invuln_timer = 0.0
		is_aiming = false
		highlighted_slot_idx = -1
		stun_timer = 0.0
		velocity = Vector2(0.0, maxf(0.0, velocity.y))
		on_ground = position.y >= PodPlatformerRules.GROUND_Y - 1.0
		_prev_seat_held = [false, false, false, false]
	else:
		invuln_timer = maxf(0.0, p_invuln_sec)
	_update_character_visuals()
	_queue_overlay_redraw()
	return {"damaged": true, "became_ghost": became_ghost, "hearts_left": hearts}


## Revives a ghost pod back into living combat (e.g., via Golden Revival Lotus).
func revive_from_ghost(p_hearts: int = 1, p_invuln_sec: float = 2.0) -> bool:
	if not is_ghost:
		return false
	is_ghost = false
	hearts = clampi(p_hearts, 1, maxi(1, max_hearts))
	invuln_timer = maxf(0.0, p_invuln_sec)
	velocity = Vector2.ZERO
	on_ground = position.y >= PodPlatformerRules.GROUND_Y - 1.0
	is_aiming = false
	highlighted_slot_idx = -1
	stun_timer = 0.0
	_ghost_bubbles.clear()
	_prev_jump_held = false
	_prev_shoot_held = false
	_prev_seat_held = [false, false, false, false]
	for s: SwordSlot in sword_slots:
		s.is_ready = true
		s.recharge_elapsed = 0.0
		s.ready_pop = 1.0
	_update_character_visuals()
	_queue_overlay_redraw()
	return true


## Steps a ghost pod: lion settles onto the ground, ghost characters hover above it,
## and every button press emits a musical note + pops a music-note-only dialogue box!
func step_ghost(delta: float, held_map: Dictionary) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	is_aiming = false
	highlighted_slot_idx = -1

	# Gently settle the translucent lion straight down until it touches GROUND_Y
	if position.y < PodPlatformerRules.GROUND_Y:
		velocity.x = move_toward(velocity.x, 0.0, 1200.0 * dt)
		velocity.y = minf(PodPlatformerRules.MAX_FALL_SPEED * 0.65, velocity.y + PodPlatformerRules.GRAVITY * 0.72 * dt)
		position += velocity * dt
		position.x = clampf(position.x, play_bounds_x.x + PodPlatformerRules.POD_HALF_W, play_bounds_x.y - PodPlatformerRules.POD_HALF_W)
		if position.y >= PodPlatformerRules.GROUND_Y:
			position.y = PodPlatformerRules.GROUND_Y
			velocity = Vector2.ZERO
			on_ground = true
	else:
		position.y = PodPlatformerRules.GROUND_Y
		velocity = Vector2.ZERO
		on_ground = true

	# Detect per-seat button presses -> emit ghost_note_pressed + spawn music-note dialogue box
	for i: int in range(4):
		var held: bool = _is_role_held(i, held_map)
		if held and not _prev_seat_held[i]:
			var pid: int = get_seat_pid(i)
			if pid >= 0:
				_spawn_ghost_music_bubble(i)
				ghost_note_pressed.emit(self, i, pid)
		_prev_seat_held[i] = held

	_step_ghost_bubbles(dt)
	_update_character_visuals()
	_queue_overlay_redraw()


## Steps visual idle/bobbing/bubbles while movement is frozen (e.g., Pill Clash or victory).
func step_frozen(delta: float, held_map: Dictionary = {}) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if is_ghost:
		step_ghost(dt, held_map)
		return
	_elapsed += dt
	is_aiming = false
	highlighted_slot_idx = -1
	if invuln_timer > 0.0:
		invuln_timer = maxf(0.0, invuln_timer - dt)
	orbit_phase = fmod(orbit_phase + PodPlatformerRules.SWORD_ORBIT_SPEED * dt, TAU)
	_step_ghost_bubbles(dt)
	_update_character_visuals()
	_queue_overlay_redraw()


func _spawn_ghost_music_bubble(seat_idx: int) -> void:
	var sym: String = GHOST_NOTE_SYMBOLS[_ghost_note_counter % GHOST_NOTE_SYMBOLS.size()]
	_ghost_note_counter += 1
	var p: Player = seat_players[seat_idx] if (seat_idx >= 0 and seat_idx < seat_players.size()) else null
	var col: Color = p.color if p != null else QI_CYAN
	# Keep at most one active bubble per seat (refresh crisply on rapid taps)
	for j: int in range(_ghost_bubbles.size() - 1, -1, -1):
		if int(_ghost_bubbles[j]["seat"]) == seat_idx:
			_ghost_bubbles.remove_at(j)
	_ghost_bubbles.append({
		"seat": seat_idx,
		"symbol": sym,
		"age": 0.0,
		"lifetime": 0.95,
		"color": col,
	})


func _step_ghost_bubbles(dt: float) -> void:
	for i: int in range(_ghost_bubbles.size() - 1, -1, -1):
		var b: Dictionary = _ghost_bubbles[i]
		b["age"] = float(b["age"]) + dt
		if float(b["age"]) >= float(b["lifetime"]):
			_ghost_bubbles.remove_at(i)


func ready_sword_count() -> int:
	var count: int = 0
	for s: SwordSlot in sword_slots:
		if s.is_ready:
			count += 1
	return count


func get_seat_pid(role_idx: int) -> int:
	if role_idx < 0 or role_idx >= seat_players.size():
		return -1
	var p: Player = seat_players[role_idx]
	return p.pid if p != null else -1


func get_head_local_pos() -> Vector2:
	var y_off: float = PodPlatformerRules.HEAD_OFFSET_Y
	if is_stunned() and on_ground:
		y_off += 18.0
	return Vector2(PodPlatformerRules.HEAD_OFFSET_X * float(facing_dir), y_off)


func get_head_world_pos() -> Vector2:
	return position + get_head_local_pos()


func get_aim_direction() -> Vector2:
	return PodPlatformerRules.aim_direction_vector(facing_dir, aim_elev_deg)


## World-space hitbox Rect2 for sword-vs-pod stun checks.
## When stunned and grounded, the lion slumps slightly lower so overhead shots
## toward elevated targets clear it cleanly.
func get_hitbox_rect() -> Rect2:
	var h: float = PodPlatformerRules.POD_STUNNED_GROUND_HEIGHT if (is_stunned() and on_ground) else PodPlatformerRules.POD_HEIGHT
	var w: float = PodPlatformerRules.POD_WIDTH * 0.86
	return Rect2(position.x - w * 0.5, position.y - h, w, h)


## Computes the local orbit position of sword slot `slot_idx` around the lion's head.
func get_sword_slot_local_pos(slot_idx: int) -> Vector2:
	var head: Vector2 = get_head_local_pos()
	var base_angle: float = orbit_phase + (TAU / float(PodPlatformerRules.MAX_SWORDS)) * float(slot_idx)
	var ox: float = cos(base_angle) * PodPlatformerRules.SWORD_ORBIT_RX
	var oy: float = sin(base_angle) * PodPlatformerRules.SWORD_ORBIT_RY
	return head + Vector2(ox, oy)


func get_sword_slot_world_pos(slot_idx: int) -> Vector2:
	return position + get_sword_slot_local_pos(slot_idx)


## Applies the 2-second stun when hit by another pod's sword.
## Returns true if this hit newly stunned an active pod (does not infinitely
## stun-lock an already stunned pod).
func apply_stun(duration: float = PodPlatformerRules.STUN_DURATION_SEC) -> bool:
	var was_stunned: bool = is_stunned()
	if was_stunned:
		return false
	stun_timer = duration
	is_aiming = false
	highlighted_slot_idx = -1
	_update_character_visuals()
	_queue_overlay_redraw()
	return true


## Returns the Ready Check overlay anchor for seat `button_index` (0..3) in
## 1920x1080 layout coordinates — cleanly fanned into 4 non-overlapping squares.
func get_seat_ready_anchor(button_index: int) -> Dictionary:
	var idx: int = clampi(button_index, 0, 3)
	var sq_side: float = 64.0
	var pitch: float = 68.0
	var cx: float = position.x + (float(idx) - 1.5) * pitch
	var cy: float = position.y - 54.0
	var bounds: Rect2 = Rect2(cx - sq_side * 0.5 - 6.0, cy - sq_side * 0.5 - 6.0, sq_side + 12.0, sq_side + 12.0)
	return {
		"center": Vector2(cx, cy),
		"size": sq_side,
		"bounds": bounds,
	}


## Steps physics, auto-facing, sword orbit/recharge, aiming ray, and firing.
## `held_map`: pid -> bool
## `target_positions`: Array[Vector2] of active/forming target world positions for auto-face
func step_pod(
	delta: float,
	held_map: Dictionary,
	platforms: Array[Rect2],
	target_positions: Array[Vector2],
	allow_shooting: bool = true,
) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	if is_ghost:
		step_ghost(dt, held_map)
		return
	_elapsed += dt
	_cached_platforms = platforms

	if invuln_timer > 0.0:
		invuln_timer = maxf(0.0, invuln_timer - dt)
	if _empty_shake_timer > 0.0:
		_empty_shake_timer = maxf(0.0, _empty_shake_timer - dt)
	if _auto_face_cooldown > 0.0:
		_auto_face_cooldown = maxf(0.0, _auto_face_cooldown - dt)

	# 1. Tick stun timer
	if stun_timer > 0.0:
		stun_timer = maxf(0.0, stun_timer - dt)

	# 2. Read the 4 fixed role inputs
	var left_held: bool = _is_role_held(PodPlatformerRules.ROLE_LEFT, held_map)
	var right_held: bool = _is_role_held(PodPlatformerRules.ROLE_RIGHT, held_map)
	var jump_held: bool = _is_role_held(PodPlatformerRules.ROLE_JUMP, held_map)
	var shoot_held: bool = allow_shooting and _is_role_held(PodPlatformerRules.ROLE_SHOOT, held_map)

	var jump_just_pressed: bool = jump_held and not _prev_jump_held
	var shoot_just_pressed: bool = shoot_held and not _prev_shoot_held
	var shoot_just_released: bool = (not shoot_held) and _prev_shoot_held

	_prev_jump_held = jump_held
	_prev_shoot_held = shoot_held

	# 3. Step platformer physics
	prev_position = position
	var phys: Dictionary = PodPlatformerRules.step_pod_physics(
		position,
		velocity,
		on_ground,
		coyote_timer,
		jump_buffer_timer,
		left_held,
		right_held,
		jump_held,
		jump_just_pressed,
		is_stunned(),
		platforms,
		dt,
		play_bounds_x.x,
		play_bounds_x.y,
	)
	position = phys["pos"] as Vector2
	velocity = phys["vel"] as Vector2
	on_ground = bool(phys["on_ground"])
	coyote_timer = float(phys["coyote_timer"])
	jump_buffer_timer = float(phys["jump_buffer_timer"])

	if bool(phys["jumped"]):
		pod_jumped.emit(self, get_seat_pid(PodPlatformerRules.ROLE_JUMP))

	# 4. Auto-face toward the nearest target (locked while actively aiming so the ray never flips mid-aim)
	if not is_aiming and not is_stunned():
		_update_auto_face(target_positions, left_held, right_held)

	# 5. Recharge missing swords (5.0s per sword, Qi forming animation in that slot)
	for s: SwordSlot in sword_slots:
		if s.ready_pop > 0.0:
			s.ready_pop = maxf(0.0, s.ready_pop - dt * 3.2)
		if not s.is_ready:
			s.recharge_elapsed += dt
			if s.recharge_elapsed >= PodPlatformerRules.SWORD_RECHARGE_SEC:
				s.is_ready = true
				s.recharge_elapsed = 0.0
				s.ready_pop = 1.0

	# 6. Aiming ray & sword firing
	if is_stunned():
		is_aiming = false
		highlighted_slot_idx = -1
	else:
		if shoot_just_pressed:
			if ready_sword_count() > 0:
				is_aiming = true
				aim_elev_deg = PodPlatformerRules.AIM_START_ELEV_DEG
				aim_sweep_dir = 1.0
				highlighted_slot_idx = _pick_next_fire_slot()
			else:
				_empty_shake_timer = 0.30
				empty_shoot_clicked.emit(self, get_seat_pid(PodPlatformerRules.ROLE_SHOOT))

		if is_aiming:
			if shoot_held and ready_sword_count() > 0:
				# Ensure highlighted slot stays valid
				if highlighted_slot_idx < 0 or not sword_slots[highlighted_slot_idx].is_ready:
					highlighted_slot_idx = _pick_next_fire_slot()
				var sweep: Dictionary = PodPlatformerRules.step_aim_sweep(aim_elev_deg, aim_sweep_dir, dt)
				aim_elev_deg = float(sweep["elev_deg"])
				aim_sweep_dir = float(sweep["sweep_dir"])
			elif shoot_just_released or not shoot_held:
				_fire_highlighted_sword()
			else:
				is_aiming = false
				highlighted_slot_idx = -1

	# 7. Orbit swords around lion head ONLY when NOT aiming
	if not is_aiming:
		orbit_phase = fmod(orbit_phase + PodPlatformerRules.SWORD_ORBIT_SPEED * dt, TAU)

	_update_character_visuals()
	_queue_overlay_redraw()


## Basketball mode step:
##   - Off-ball defenders move faster (~1.16x); ball-carrier slows while charging (0.32x grounded).
##   - With ball: quick tap (<0.16s) = Pump Fake; hold (>=0.16s) = Power-Charge Shot along
##     the short launch arrow (true physics launch speed, no auto-aim arc).
##   - Without ball: Shoot = Steal Lunge (with whiff recovery if it misses; blocks use your body!).
func step_basketball_pod(
	delta: float,
	held_map: Dictionary,
	target_hoop_pos: Vector2,
	ball_world_pos: Vector2,
	allow_actions: bool = true,
	ground_y: float = BasketballRules.GROUND_Y,
	left_x: float = BasketballRules.COURT_LEFT_X,
	right_x: float = BasketballRules.COURT_RIGHT_X,
) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	prev_position = position

	if pump_fake_timer > 0.0:
		pump_fake_timer = maxf(0.0, pump_fake_timer - dt)
	if pump_fake_cooldown > 0.0:
		pump_fake_cooldown = maxf(0.0, pump_fake_cooldown - dt)
	if steal_cooldown > 0.0:
		steal_cooldown = maxf(0.0, steal_cooldown - dt)
	if steal_swing_timer > 0.0:
		steal_swing_timer = maxf(0.0, steal_swing_timer - dt)
	if whiff_recovery_timer > 0.0:
		whiff_recovery_timer = maxf(0.0, whiff_recovery_timer - dt)
	if steal_immunity_timer > 0.0:
		steal_immunity_timer = maxf(0.0, steal_immunity_timer - dt)
	if pickup_lockout_timer > 0.0:
		pickup_lockout_timer = maxf(0.0, pickup_lockout_timer - dt)

	var left_held: bool = _is_role_held(PodPlatformerRules.ROLE_LEFT, held_map)
	var right_held: bool = _is_role_held(PodPlatformerRules.ROLE_RIGHT, held_map)
	var jump_held: bool = _is_role_held(PodPlatformerRules.ROLE_JUMP, held_map)
	var shoot_held: bool = allow_actions and _is_role_held(PodPlatformerRules.ROLE_SHOOT, held_map)

	var jump_just_pressed: bool = jump_held and not _prev_jump_held
	var shoot_just_pressed: bool = shoot_held and not _prev_shoot_held
	var shoot_just_released: bool = (not shoot_held) and _prev_shoot_held

	_prev_jump_held = jump_held
	_prev_shoot_held = shoot_held

	# Movement speed multiplier: equal base speed; slow feet as soon as you start to shoot (or whiff)!
	var in_whiff: bool = whiff_recovery_timer > 0.0
	var speed_mult: float = BasketballRules.OFF_BALL_SPEED_MULT
	if in_whiff:
		speed_mult = BasketballRules.WHIFF_MOVE_SPEED_MULT
	elif has_ball:
		if (_shoot_pressed_with_ball or is_aiming) and on_ground:
			speed_mult = BasketballRules.CHARGE_MOVE_SPEED_MULT
		else:
			speed_mult = BasketballRules.BALL_CARRIER_SPEED_MULT

	var empty_plats: Array[Rect2] = []
	var phys: Dictionary = PodPlatformerRules.step_pod_physics(
		position,
		velocity,
		on_ground,
		coyote_timer,
		jump_buffer_timer,
		left_held,
		right_held,
		jump_held and not in_whiff,
		jump_just_pressed and not in_whiff,
		false,
		empty_plats,
		dt,
		left_x,
		right_x,
		ground_y,
		BasketballRules.COURT_TOP_Y,
		speed_mult,
	)
	position = phys["pos"] as Vector2
	velocity = phys["vel"] as Vector2
	on_ground = bool(phys["on_ground"])
	coyote_timer = float(phys["coyote_timer"])
	jump_buffer_timer = float(phys["jump_buffer_timer"])

	if bool(phys["jumped"]):
		pod_jumped.emit(self, get_seat_pid(PodPlatformerRules.ROLE_JUMP))

	# Auto-face: always face target hoop while holding the ball; otherwise face the ball (or movement).
	if has_ball:
		facing_dir = 1 if (target_hoop_pos.x >= position.x) else -1
		ball_launch_dir = BasketballRules.compute_launch_direction(get_ball_hold_world_pos(), target_hoop_pos)
	else:
		var dx_ball: float = ball_world_pos.x - position.x
		if absf(dx_ball) > 36.0:
			facing_dir = 1 if dx_ball > 0.0 else -1
		elif right_held and not left_held:
			facing_dir = 1
		elif left_held and not right_held:
			facing_dir = -1

	# Shoot / Pump Fake (with ball) OR Steal Lunge (defending)
	if has_ball:
		if shoot_just_pressed:
			_shoot_pressed_with_ball = true
			shoot_hold_time = 0.0
			is_aiming = false
			ball_aim_phase = 0.0
			ball_aim_dir = 1.0

		if _shoot_pressed_with_ball:
			if shoot_held:
				shoot_hold_time += dt
				if shoot_hold_time >= BasketballRules.PUMP_FAKE_MAX_HOLD_SEC:
					if not is_aiming:
						is_aiming = true
						ball_aim_phase = 0.0
						ball_aim_dir = 1.0
					else:
						var sw: Dictionary = BasketballRules.step_ball_aim_sweep(ball_aim_phase, ball_aim_dir, dt)
						ball_aim_phase = float(sw["phase"])
						ball_aim_dir = float(sw["sweep_dir"])
					var hold_pos: Vector2 = get_ball_hold_world_pos()
					ball_launch_dir = BasketballRules.compute_launch_direction(hold_pos, target_hoop_pos)
					ball_aim_velocity = BasketballRules.compute_shot_velocity(hold_pos, target_hoop_pos, ball_aim_phase)
			elif shoot_just_released or not shoot_held:
				_shoot_pressed_with_ball = false
				if is_aiming:
					var launch_pos: Vector2 = get_ball_hold_world_pos()
					var launch_vel: Vector2 = BasketballRules.compute_shot_velocity(launch_pos, target_hoop_pos, ball_aim_phase)
					has_ball = false
					is_aiming = false
					shoot_hold_time = 0.0
					pickup_lockout_timer = BasketballRules.SHOOTER_SELF_IGNORE_SEC
					basketball_shot.emit(self, launch_pos, launch_vel, get_seat_pid(PodPlatformerRules.ROLE_SHOOT))
				else:
					# Quick tap (< 0.16s) -> Pump Fake!
					shoot_hold_time = 0.0
					if pump_fake_cooldown <= 0.0:
						pump_fake_timer = BasketballRules.PUMP_FAKE_DURATION_SEC
						pump_fake_cooldown = BasketballRules.PUMP_FAKE_COOLDOWN_SEC
						pump_faked.emit(self, get_ball_hold_world_pos(), get_seat_pid(PodPlatformerRules.ROLE_SHOOT))
	else:
		is_aiming = false
		_shoot_pressed_with_ball = false
		shoot_hold_time = 0.0
		if shoot_just_pressed and not in_whiff and steal_cooldown <= 0.0:
			steal_cooldown = BasketballRules.STEAL_COOLDOWN_SEC
			steal_swing_timer = BasketballRules.STEAL_SWING_DURATION_SEC
			steal_swing_hit = false
			velocity.x = float(facing_dir) * BasketballRules.STEAL_LUNGE_SPEED
			steal_swiped.emit(self, get_head_world_pos(), facing_dir, get_seat_pid(PodPlatformerRules.ROLE_SHOOT))

	_update_character_visuals()
	_queue_overlay_redraw()


## Refreshes basketball short launch arrow direction after solid pod collision adjustments.
func refresh_basketball_preview(target_hoop_pos: Vector2) -> void:
	if rig_mode != RigMode.BASKETBALL:
		return
	if has_ball:
		var hold_pos: Vector2 = get_ball_hold_world_pos()
		ball_launch_dir = BasketballRules.compute_launch_direction(hold_pos, target_hoop_pos)
		if is_aiming:
			ball_aim_velocity = BasketballRules.compute_shot_velocity(hold_pos, target_hoop_pos, ball_aim_phase)
	_queue_overlay_redraw()


func _fire_highlighted_sword() -> void:
	is_aiming = false
	var fire_idx: int = highlighted_slot_idx
	if fire_idx < 0 or fire_idx >= sword_slots.size() or not sword_slots[fire_idx].is_ready:
		fire_idx = _pick_next_fire_slot()
	highlighted_slot_idx = -1
	if fire_idx < 0:
		return

	var slot: SwordSlot = sword_slots[fire_idx]
	var launch_pos: Vector2 = get_sword_slot_world_pos(fire_idx)
	var dir: Vector2 = get_aim_direction()
	slot.is_ready = false
	slot.recharge_elapsed = 0.0
	slot.ready_pop = 0.0

	sword_fired.emit(self, launch_pos, dir, get_seat_pid(PodPlatformerRules.ROLE_SHOOT))


func _pick_next_fire_slot() -> int:
	# Prefer the ready sword farthest forward in facing_dir so launch looks crisp.
	var best_idx: int = -1
	var best_forward: float = -INF
	for s: SwordSlot in sword_slots:
		if not s.is_ready:
			continue
		var lp: Vector2 = get_sword_slot_local_pos(s.index)
		var forward_score: float = lp.x * float(facing_dir)
		if forward_score > best_forward:
			best_forward = forward_score
			best_idx = s.index
	return best_idx


func _update_auto_face(target_positions: Array[Vector2], left_held: bool, right_held: bool) -> void:
	var move_dir: int = (1 if right_held else 0) - (1 if left_held else 0)
	# Use pod center at head height as a stable pivot so flipping never shifts the reference point.
	var pivot: Vector2 = position + Vector2(0.0, PodPlatformerRules.HEAD_OFFSET_Y)
	var decision: Dictionary = PodPlatformerRules.choose_auto_face_direction(
		pivot,
		facing_dir,
		target_positions,
		move_dir,
		_auto_face_cooldown,
	)
	facing_dir = int(decision["facing_dir"])
	if bool(decision["flipped"]):
		_auto_face_cooldown = PodPlatformerRules.AUTO_FACE_FLIP_COOLDOWN_SEC


func _is_role_held(role_idx: int, held_map: Dictionary) -> bool:
	var pid: int = get_seat_pid(role_idx)
	if pid < 0:
		return false
	return bool(held_map.get(pid, false))


# ---------------------------------------------------------------------------
# Visuals & Drawing
# ---------------------------------------------------------------------------

func _build_visuals() -> void:
	for child: Node in get_children():
		child.queue_free()
	seat_characters.clear()

	_chars_root = Node2D.new()
	_chars_root.name = "Characters"
	add_child(_chars_root)

	for i: int in range(4):
		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		ch.name = "Seat_%d" % i
		var p: Player = seat_players[i]
		if p != null:
			p.apply_to_character(ch, _hat_texture)
		else:
			ch.player_color = Color.WHITE
		ch.player_number = 0
		ch.scale = Vector2(0.32, 0.32)
		ch.position = Vector2(PodPlatformerRules.SEAT_X_OFFSETS[i], 0.0)
		ch.play_anim(&"idle")
		_chars_root.add_child(ch)
		seat_characters.append(ch)

	# Translucent lion costume + swords + aiming ray + stun stars drawn ABOVE characters
	_overlay_canvas = OverlayCanvas.new()
	_overlay_canvas.name = "LionAndWeaponsOverlay"
	_overlay_canvas.owner_rig = self
	add_child(_overlay_canvas)


func _update_character_visuals() -> void:
	if is_ghost:
		for i: int in range(seat_characters.size()):
			var ch: PartyCharacter = seat_characters[i]
			if ch == null:
				continue
			var hover_bob: float = sin(_elapsed * 3.4 + float(i) * 1.4) * 7.0
			ch.position = Vector2(PodPlatformerRules.SEAT_X_OFFSETS[i], -96.0 + hover_bob)
			ch.scale = Vector2(0.30, 0.30)
			ch.modulate = Color(0.80, 0.96, 1.0, 0.70)
			ch.set_facing(facing_dir < 0)
			if ch.body_sprite != null and ch.body_sprite.animation != &"idle":
				ch.play_anim(&"idle")
		return

	var target_anim: StringName = &"idle"
	if is_stunned():
		target_anim = &"flail"
	elif not on_ground:
		target_anim = &"jump" if velocity.y < 0.0 else &"fall"
	elif absf(velocity.x) > 35.0:
		target_anim = &"run"

	var slump_y: float = 10.0 if (is_stunned() and on_ground) else 0.0
	var slump_sc_y: float = 0.27 if (is_stunned() and on_ground) else 0.32
	var blink_alpha: float = 0.45 if (invuln_timer > 0.0 and int(floor(_elapsed * 16.0)) % 2 == 0) else 1.0

	for i: int in range(seat_characters.size()):
		var ch: PartyCharacter = seat_characters[i]
		if ch == null:
			continue
		ch.position = Vector2(PodPlatformerRules.SEAT_X_OFFSETS[i], slump_y)
		ch.scale = Vector2(0.32, slump_sc_y)
		ch.modulate = Color(1.0, 1.0, 1.0, blink_alpha)
		ch.set_facing(facing_dir < 0)
		if ch.body_sprite != null and ch.body_sprite.animation != target_anim:
			ch.play_anim(target_anim)


func _queue_overlay_redraw() -> void:
	if _overlay_canvas != null:
		_overlay_canvas.queue_redraw()


func _draw_foreground_overlay(canvas: Node2D) -> void:
	if is_ghost:
		_draw_ghost_overlay(canvas)
		return

	var blink_alpha: float = 0.45 if (invuln_timer > 0.0 and int(floor(_elapsed * 16.0)) % 2 == 0) else 1.0
	var tint_mod: Color = Color(1.0, 1.0, 1.0, blink_alpha)

	# 1. Subtle ground contact shadow
	if on_ground:
		canvas.draw_rect(Rect2(-PodPlatformerRules.POD_HALF_W * 0.85, -4.0, PodPlatformerRules.POD_WIDTH * 0.85, 8.0), Color(0.08, 0.09, 0.12, 0.22), true)

	# 2. Translucent Chinese lion dance vehicle overlay over all 4 characters + pod hat on the lion's head
	var lion_tex: Texture2D = TEX_LION_STUNNED if is_stunned() else TEX_LION_VEHICLE
	var lion_w: float = 204.0
	var lion_h: float = 115.0
	var bob_y: float = sin(_elapsed * 12.0) * 3.0 if (absf(velocity.x) > 35.0 and on_ground and not is_stunned()) else 0.0
	var center_y: float = -lion_h * 0.5 + 4.0 + bob_y
	var flip_x: float = 1.0 if facing_dir >= 0 else -1.0
	if lion_tex != null:
		canvas.draw_set_transform(Vector2(0.0, center_y), 0.0, Vector2(flip_x, 1.0))
		canvas.draw_texture_rect(lion_tex, Rect2(-lion_w * 0.5, -lion_h * 0.5, lion_w, lion_h), false, tint_mod)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if _hat_texture != null:
		var hat_sz: float = 78.0
		var head_top_y: float = (center_y - 22.0) if (is_stunned() and on_ground) else (center_y - 42.0)
		var head_hat_pos: Vector2 = Vector2(64.0 * flip_x, head_top_y)
		var hat_tilt: float = (0.24 * flip_x) if is_stunned() else (sin(_elapsed * 12.0) * 0.05 if absf(velocity.x) > 35.0 else 0.0)
		canvas.draw_set_transform(head_hat_pos, hat_tilt, Vector2(flip_x, 1.0))
		var hat_rect: Rect2 = Players.get_hat_head_draw_rect(_hat_texture, hat_sz, Vector2(0.0, -hat_sz * 0.03))
		canvas.draw_texture_rect(_hat_texture, hat_rect, false, tint_mod)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 3. Crisp role micro-badges under the 4 seats so every player spots their role at a glance
	for i: int in range(4):
		var sx: float = PodPlatformerRules.SEAT_X_OFFSETS[i]
		var p: Player = seat_players[i]
		var badge_col: Color = p.color if p != null else Color.WHITE
		var pill_rect: Rect2 = Rect2(sx - 13.0, 2.0, 26.0, 18.0)
		canvas.draw_rect(pill_rect, badge_col, true)
		canvas.draw_rect(pill_rect, INK_DARK, false, 2.0)
		var role_txt: String = PodPlatformerRules.ROLE_LABELS[i]
		if rig_mode == RigMode.BASKETBALL and i == PodPlatformerRules.ROLE_SHOOT:
			role_txt = "O" if has_ball else "!"
		canvas.draw_string(
			FONT_BOLD,
			Vector2(sx - 13.0, 16.0),
			role_txt,
			HORIZONTAL_ALIGNMENT_CENTER,
			26.0,
			12,
			Color.WHITE,
		)

	# 4. Compact pod hat & ID tag floating cleanly above the lion's back (clear of the large lion head hat)
	var tag_y: float = -124.0 if not (is_stunned() and on_ground) else -102.0
	var tag_x: float = -24.0 * flip_x
	var tag_pill: Rect2 = Rect2(tag_x - 36.0, tag_y - 17.0, 72.0, 26.0)
	var tag_bg: Color = Color(team_accent.r, team_accent.g, team_accent.b, 0.90) if team_accent.a > 0.05 else Color(0.11, 0.12, 0.16, 0.78)
	var tag_border: Color = Color.WHITE if team_accent.a > 0.05 else GOLD_GLOW
	canvas.draw_rect(tag_pill, tag_bg, true)
	canvas.draw_rect(tag_pill, tag_border, false, 2.2)
	if _hat_texture != null:
		var badge_tex: Texture2D = Players.crop_hat_texture(_hat_texture)
		var badge_rect: Rect2 = Players.fit_texture_rect(badge_tex, Rect2(tag_x - 32.0, tag_y - 16.0, 24.0, 24.0))
		canvas.draw_texture_rect(badge_tex, badge_rect, false, Color.WHITE)
	canvas.draw_string(
		FONT_BOLD,
		Vector2(tag_x - 4.0, tag_y + 2.0),
		"P%d" % pod_id,
		HORIZONTAL_ALIGNMENT_LEFT,
		38.0,
		15,
		Color.WHITE,
	)

	# 5. Optional pod hearts row (Stage 8 Boss Fight)
	if max_hearts > 0:
		var heart_sz: float = 20.0
		var heart_gap: float = 23.0
		var hx0: float = tag_x - (float(max_hearts - 1) * heart_gap) * 0.5
		var hy: float = tag_y - 31.0
		for hi: int in range(max_hearts):
			var htex: Texture2D = TEX_HEART_FULL if hi < hearts else TEX_HEART_EMPTY
			if htex != null:
				canvas.draw_texture_rect(
					htex,
					Rect2(hx0 + float(hi) * heart_gap - heart_sz * 0.5, hy - heart_sz * 0.5, heart_sz, heart_sz),
					false,
					Color.WHITE,
				)

	if rig_mode == RigMode.BASKETBALL:
		_draw_basketball_overlay(canvas)
	else:
		# 6. Sweeping aiming ray (when holding Shoot with >= 1 sword ready)
		if is_aiming and ready_sword_count() > 0:
			_draw_aiming_ray(canvas)

		# 7. 3 Floating sword slots (ready swords OR Qi-forming recharge animation)
		_draw_sword_slots(canvas)

		# 8. Stun stars halo & 2.0s countdown bar when stunned
		if is_stunned():
			_draw_stun_overlay(canvas)


func _draw_basketball_overlay(canvas: Node2D) -> void:
	var hold_local: Vector2 = get_ball_hold_local_pos()

	# 1. Short launch arrow + compact Power Meter while charging (NO full arc!)
	if has_ball and is_aiming:
		var p: float = clampf(ball_aim_phase, 0.0, 1.0)
		var arrow_col: Color = GOLD_GLOW.lerp(Color(1.0, 0.48, 0.14, 1.0), clampf(p * 1.4, 0.0, 1.0)).lerp(Color(1.0, 0.24, 0.20, 1.0), clampf((p - 0.55) / 0.45, 0.0, 1.0))
		var arrow_len: float = lerpf(64.0, 140.0, p)
		var dir: Vector2 = ball_launch_dir.normalized()
		var tip: Vector2 = hold_local + dir * arrow_len
		var perp: Vector2 = Vector2(-dir.y, dir.x)

		# Bold outlined short launch arrow
		canvas.draw_line(hold_local, tip, INK_DARK, 12.0, true)
		canvas.draw_line(hold_local, tip, arrow_col, 7.0, true)
		var head_back: Vector2 = tip - dir * 20.0
		var tri: PackedVector2Array = PackedVector2Array([
			tip + dir * 4.0,
			head_back + perp * 14.0,
			head_back - perp * 14.0,
		])
		canvas.draw_colored_polygon(tri, arrow_col)
		canvas.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), INK_DARK, 3.0, true)

		# Compact segmented Power Meter above the lion (no cheat sweet-spot marker!)
		var bar_w: float = 104.0
		var bar_h: float = 16.0
		var bar_rect: Rect2 = Rect2(-bar_w * 0.5, -162.0, bar_w, bar_h)
		canvas.draw_rect(bar_rect, Color(0.10, 0.11, 0.16, 0.90), true)
		var fill_w: float = (bar_w - 4.0) * p
		if fill_w > 0.5:
			canvas.draw_rect(Rect2(bar_rect.position + Vector2(2.0, 2.0), Vector2(fill_w, bar_h - 4.0)), arrow_col, true)
		for tick_i: int in range(1, 4):
			var tx: float = bar_rect.position.x + bar_w * (float(tick_i) * 0.25)
			canvas.draw_line(Vector2(tx, bar_rect.position.y + 1.0), Vector2(tx, bar_rect.end.y - 1.0), Color(0.10, 0.11, 0.16, 0.65), 2.0)
		canvas.draw_rect(bar_rect, Color.WHITE, false, 2.2)

	# 2. Held basketball near the lion's snout (plus Pump Fake flash ring!)
	if has_ball:
		if pump_fake_timer > 0.0:
			var fu: float = 1.0 - clampf(pump_fake_timer / BasketballRules.PUMP_FAKE_DURATION_SEC, 0.0, 1.0)
			canvas.draw_arc(hold_local, lerpf(26.0, 56.0, fu), 0.0, TAU, 24, Color(1.0, 0.96, 0.68, 1.0 - fu), 4.0, true)
		elif is_aiming:
			var pulse: float = 0.72 + 0.28 * sin(_elapsed * 14.0)
			canvas.draw_circle(hold_local, 28.0, Color(GOLD_GLOW.r, GOLD_GLOW.g, GOLD_GLOW.b, 0.30 * pulse))
		var b_sz: float = BasketballRules.BALL_RADIUS * 2.0
		if TEX_BASKETBALL != null:
			canvas.draw_texture_rect(TEX_BASKETBALL, Rect2(hold_local - Vector2(b_sz, b_sz) * 0.5, Vector2(b_sz, b_sz)), false, Color.WHITE)
		else:
			canvas.draw_circle(hold_local, BasketballRules.BALL_RADIUS, BALL_ORANGE)

	# 3. Steal lunge swipe FX
	if steal_swing_timer > 0.0:
		var fx: float = 1.0 if facing_dir >= 0 else -1.0
		var swing_pos: Vector2 = get_head_local_pos() + Vector2(68.0 * fx, 0.0)
		var alpha_s: float = clampf(steal_swing_timer / BasketballRules.STEAL_SWING_DURATION_SEC, 0.0, 1.0)
		canvas.draw_set_transform(swing_pos, 0.0, Vector2(fx, 1.0))
		if TEX_SWIPE_FX != null:
			canvas.draw_texture_rect(TEX_SWIPE_FX, Rect2(-56.0, -56.0, 112.0, 112.0), false, Color(1.0, 1.0, 1.0, alpha_s))
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 4. Steal-lunge whiff recovery indicator
	if whiff_recovery_timer > 0.0:
		var w_frac: float = clampf(whiff_recovery_timer / BasketballRules.STEAL_WHIFF_RECOVERY_SEC, 0.0, 1.0)
		var wr: Rect2 = Rect2(-38.0, -152.0, 76.0, 8.0)
		canvas.draw_rect(wr, Color(0.10, 0.11, 0.16, 0.82), true)
		canvas.draw_rect(Rect2(wr.position + Vector2(1.5, 1.5), Vector2((73.0) * w_frac, 5.0)), Color(1.0, 0.50, 0.34, 0.95), true)
		canvas.draw_rect(wr, INK_DARK, false, 1.5)


func _draw_ghost_overlay(canvas: Node2D) -> void:
	# Grounded translucent lion costume resting on the floor
	var lion_w: float = 204.0
	var lion_h: float = 96.0
	var flip_x: float = 1.0 if facing_dir >= 0 else -1.0
	var ghost_lion_mod: Color = Color(0.76, 0.90, 1.0, 0.34)
	canvas.draw_rect(Rect2(-PodPlatformerRules.POD_HALF_W * 0.85, -4.0, PodPlatformerRules.POD_WIDTH * 0.85, 8.0), Color(0.45, 0.78, 0.95, 0.22), true)
	if TEX_LION_STUNNED != null:
		canvas.draw_set_transform(Vector2(0.0, -lion_h * 0.5 + 8.0), 0.0, Vector2(flip_x, 1.0))
		canvas.draw_texture_rect(TEX_LION_STUNNED, Rect2(-lion_w * 0.5, -lion_h * 0.5, lion_w, lion_h), false, ghost_lion_mod)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _hat_texture != null:
		var hat_sz: float = 70.0
		var head_hat_pos: Vector2 = Vector2(62.0 * flip_x, -lion_h * 0.5 - 14.0)
		canvas.draw_set_transform(head_hat_pos, 0.16 * flip_x, Vector2(flip_x, 1.0))
		var hat_rect: Rect2 = Players.get_hat_head_draw_rect(_hat_texture, hat_sz, Vector2(0.0, -hat_sz * 0.03))
		canvas.draw_texture_rect(_hat_texture, hat_rect, false, Color(0.84, 0.95, 1.0, 0.44))
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Soft ghostly aura wisps beneath the 4 hovering ghost characters
	for i: int in range(4):
		var sx: float = PodPlatformerRules.SEAT_X_OFFSETS[i]
		var bob: float = sin(_elapsed * 3.4 + float(i) * 1.4) * 7.0
		canvas.draw_circle(Vector2(sx, -110.0 + bob), 18.0, Color(0.65, 0.92, 1.0, 0.16))

	# Compact ghost pod tag
	var tag_pill: Rect2 = Rect2(-36.0, 2.0, 72.0, 22.0)
	canvas.draw_rect(tag_pill, Color(0.10, 0.14, 0.22, 0.72), true)
	canvas.draw_rect(tag_pill, Color(0.62, 0.90, 1.0, 0.75), false, 1.6)
	canvas.draw_string(
		FONT_BOLD,
		Vector2(-36.0, 18.0),
		"P%d ♪" % pod_id,
		HORIZONTAL_ALIGNMENT_CENTER,
		72.0,
		13,
		Color(0.82, 0.96, 1.0, 0.95),
	)

	# Little music-note-only dialogue boxes above ghost characters who pressed their button!
	for b: Dictionary in _ghost_bubbles:
		var seat_i: int = int(b["seat"])
		var age: float = float(b["age"])
		var life: float = maxf(0.1, float(b["lifetime"]))
		var u: float = clampf(age / life, 0.0, 1.0)
		var alpha: float = clampf(1.0 - maxf(0.0, (u - 0.65) / 0.35), 0.0, 1.0)
		var pop: float = minf(1.0, age / 0.10)
		var sx: float = PodPlatformerRules.SEAT_X_OFFSETS[clampi(seat_i, 0, 3)]
		var bob: float = sin(_elapsed * 3.4 + float(seat_i) * 1.4) * 7.0
		var bx: float = sx
		var by: float = -168.0 + bob - u * 18.0
		var bw: float = 48.0 * (0.75 + 0.25 * pop)
		var bh: float = 30.0 * (0.75 + 0.25 * pop)
		var col: Color = b["color"] as Color
		var box: Rect2 = Rect2(bx - bw * 0.5, by - bh * 0.5, bw, bh)

		# Rounded speech bubble + pointer tail
		canvas.draw_rect(box, Color(1.0, 1.0, 1.0, 0.94 * alpha), true)
		canvas.draw_rect(box, Color(col.r, col.g, col.b, 0.95 * alpha), false, 2.4)
		var tail: PackedVector2Array = PackedVector2Array([
			Vector2(bx - 6.0, box.end.y - 1.0),
			Vector2(bx + 6.0, box.end.y - 1.0),
			Vector2(bx, box.end.y + 8.0),
		])
		canvas.draw_colored_polygon(tail, Color(1.0, 1.0, 1.0, 0.94 * alpha))
		canvas.draw_line(tail[0], tail[2], Color(col.r, col.g, col.b, 0.95 * alpha), 2.0, true)
		canvas.draw_line(tail[1], tail[2], Color(col.r, col.g, col.b, 0.95 * alpha), 2.0, true)
		canvas.draw_string(
			FONT_BOLD,
			Vector2(box.position.x, box.position.y + bh * 0.72),
			String(b["symbol"]),
			HORIZONTAL_ALIGNMENT_CENTER,
			bw,
			17,
			Color(col.r * 0.75, col.g * 0.75, col.b * 0.75, alpha),
		)


func _draw_aiming_ray(canvas: Node2D) -> void:
	var origin: Vector2 = get_head_local_pos()
	var dir: Vector2 = get_aim_direction()
	var max_len: float = PodPlatformerRules.AIM_RAY_LENGTH
	var ray_len: float = PodPlatformerRules.clip_ray_to_platforms(position + origin, dir, max_len, _cached_platforms)
	var clipped: bool = ray_len < max_len - 2.0

	# Soft outer beam glow
	canvas.draw_line(origin, origin + dir * ray_len, Color(RAY_COLOR.r, RAY_COLOR.g, RAY_COLOR.b, 0.24), 12.0, true)

	# Crisp animated dashed core ray
	var dash_len: float = 22.0
	var gap_len: float = 14.0
	var step: float = dash_len + gap_len
	var scroll: float = fmod(_elapsed * 180.0, step)
	var dist: float = scroll
	while dist < ray_len:
		var seg_end: float = minf(dist + dash_len, ray_len)
		var alpha: float = clampf(1.0 - (dist / maxf(1.0, max_len)) * 0.45, 0.35, 0.96)
		canvas.draw_line(
			origin + dir * dist,
			origin + dir * seg_end,
			Color(1.0, 0.96, 0.62, alpha),
			4.0,
			true,
		)
		dist += step

	# Directional arrowhead at mid-ray and tip (or blocked impact dot if clipped by a platform)
	if ray_len > 60.0:
		for frac: float in [0.45, 0.98]:
			var tip: Vector2 = origin + dir * (ray_len * frac)
			var perp: Vector2 = Vector2(-dir.y, dir.x)
			var back: Vector2 = tip - dir * 16.0
			canvas.draw_line(tip, back + perp * 9.0, GOLD_GLOW, 3.5, true)
			canvas.draw_line(tip, back - perp * 9.0, GOLD_GLOW, 3.5, true)
	if clipped:
		canvas.draw_circle(origin + dir * ray_len, 6.5, Color(1.0, 0.50, 0.35, 0.92))


func _draw_sword_slots(canvas: Node2D) -> void:
	var aim_dir: Vector2 = get_aim_direction()
	var aim_angle: float = aim_dir.angle()
	var shake_x: float = sin(_elapsed * 52.0) * 5.0 if _empty_shake_timer > 0.0 else 0.0

	for s: SwordSlot in sword_slots:
		var slot_pos: Vector2 = get_sword_slot_local_pos(s.index) + Vector2(shake_x, 0.0)
		if s.is_ready:
			var is_hl: bool = is_aiming and (s.index == highlighted_slot_idx)
			var draw_pos: Vector2 = slot_pos + (aim_dir * 9.0 if is_hl else Vector2.ZERO)

			var rot: float
			var flip_y: float
			if is_aiming:
				rot = aim_angle
				flip_y = -1.0 if aim_dir.x < 0.0 else 1.0
			else:
				var gentle_tilt: float = sin(_elapsed * 2.8 + float(s.index) * 2.1) * 0.11
				if facing_dir >= 0:
					rot = gentle_tilt
					flip_y = 1.0
				else:
					rot = PI - gentle_tilt
					flip_y = -1.0

			var pop_scale: float = 1.0 + s.ready_pop * 0.25
			var sc: float = (1.20 if is_hl else 0.96) * pop_scale
			var sw_w: float = 68.0 * sc
			var sw_h: float = sw_w * (96.0 / 256.0)

			# Highlight aura behind the next sword to be fired
			if is_hl:
				var pulse: float = 0.72 + 0.28 * sin(_elapsed * 14.0)
				canvas.draw_circle(draw_pos, 26.0, Color(GOLD_GLOW.r, GOLD_GLOW.g, GOLD_GLOW.b, 0.34 * pulse))
				canvas.draw_arc(draw_pos, 27.0, 0.0, TAU, 20, Color(1.0, 0.96, 0.65, 0.90 * pulse), 3.0, true)

			var mod: Color = Color(1.22, 1.18, 0.96, 1.0) if is_hl else (Color(0.84, 0.86, 0.92, 0.86) if is_aiming else Color.WHITE)
			canvas.draw_set_transform(draw_pos, rot, Vector2(1.0, flip_y))
			if TEX_SWORD_IDLE != null:
				canvas.draw_texture_rect(TEX_SWORD_IDLE, Rect2(-sw_w * 0.5, -sw_h * 0.5, sw_w, sw_h), false, mod)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			# 5-second Qi forming animation at the circling slot position
			var progress: float = clampf(s.recharge_elapsed / PodPlatformerRules.SWORD_RECHARGE_SEC, 0.0, 1.0)
			var qi_tex: Texture2D = TEX_QI_01
			if progress >= 0.66:
				qi_tex = TEX_QI_03
			elif progress >= 0.33:
				qi_tex = TEX_QI_02
			var qi_size: float = lerpf(28.0, 48.0, progress)
			var spin: float = _elapsed * (2.6 + progress * 3.2) if progress < 0.66 else (0.0 if facing_dir >= 0 else PI)
			var flip_y_qi: float = -1.0 if (progress >= 0.66 and facing_dir < 0) else 1.0
			canvas.draw_set_transform(slot_pos, spin, Vector2(1.0, flip_y_qi))
			if qi_tex != null:
				canvas.draw_texture_rect(qi_tex, Rect2(-qi_size * 0.5, -qi_size * 0.5, qi_size, qi_size), false, Color(1.0, 1.0, 1.0, 0.88))
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

			# Crisp Qi recharge progress arc around the forming orb
			var arc_r: float = 18.0
			canvas.draw_arc(slot_pos, arc_r, 0.0, TAU, 18, Color(0.10, 0.14, 0.20, 0.45), 3.0, true)
			canvas.draw_arc(slot_pos, arc_r, -PI * 0.5, -PI * 0.5 + TAU * progress, 20, QI_CYAN if progress < 0.75 else GOLD_GLOW, 3.2, true)


func _draw_stun_overlay(canvas: Node2D) -> void:
	var halo_pos: Vector2 = Vector2(0.0, -86.0 if on_ground else -108.0)
	var wobble: float = sin(_elapsed * 10.0) * 0.16
	if TEX_STUN_STARS != null:
		canvas.draw_set_transform(halo_pos, wobble, Vector2(1.0, 1.0))
		canvas.draw_texture_rect(TEX_STUN_STARS, Rect2(-52.0, -24.0, 104.0, 48.0), false, Color.WHITE)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 2.0s stun duration bar
	var frac: float = clampf(stun_timer / PodPlatformerRules.STUN_DURATION_SEC, 0.0, 1.0)
	var bar_w: float = 78.0
	var bar_rect: Rect2 = Rect2(-bar_w * 0.5, halo_pos.y - 26.0, bar_w, 9.0)
	canvas.draw_rect(bar_rect, Color(0.10, 0.10, 0.14, 0.85), true)
	canvas.draw_rect(Rect2(bar_rect.position + Vector2(1.5, 1.5), Vector2((bar_w - 3.0) * frac, 6.0)), GOLD_GLOW, true)
	canvas.draw_rect(bar_rect, INK_DARK, false, 2.0)
