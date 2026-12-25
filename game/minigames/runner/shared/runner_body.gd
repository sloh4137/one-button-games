class_name RunnerBody
extends RefCounted
## Shared one-button runner jump physics (game-plan Section 6).
##
## Features:
##   - Variable jump height: quick tap -> LOW jump (~61-78 u), holding -> HIGH jump (~145 u)
##     by applying upward hold boost for up to `max_hold_time` (~0.30 s), then gravity wins.
##   - Releasing early cuts the upward boost immediately so low jumps stay crisp and quick.
##   - Jump buffering (`jump_buffer_sec = 0.12` s, ~7 frames at 60 FPS): pressing a few frames
##     before touching the ground triggers a jump on the exact landing frame (and preserves
##     high-jump hold if the button is still held on touchdown).
##   - Midpoint integration for framerate-independent peak height across 30/60/120/144 Hz.

## Vertical physics constants (authored for a 270-unit lane height).
var gravity: float = 2400.0
var fall_gravity_multiplier: float = 1.25
var low_jump_velocity: float = -540.0
var hold_boost_accel: float = 1600.0
var max_hold_time: float = 0.30
var jump_buffer_sec: float = 0.12
var coyote_time_sec: float = 0.07
var land_anim_sec: float = 0.08

## Hitbox size relative to feet at (x_center, ground_y + y), intentionally forgiving.
var hitbox_width: float = 34.0
var hitbox_height: float = 54.0
var hitbox_foot_inset: float = 4.0

## Runtime kinematic state (y == 0.0 is on the ground; negative is upward).
var y: float = 0.0
var vel_y: float = 0.0
var on_ground: bool = true
var is_jumping: bool = false
var is_holding_jump: bool = false
var is_high_jump_active: bool = false
var hold_elapsed: float = 0.0
var jump_buffer_timer: float = 0.0
var coyote_timer: float = 0.0
var land_timer: float = 0.0

## Single-step event flags refreshed on every `step()` call.
var just_jumped: bool = false
var just_landed: bool = false
var just_released_hold: bool = false
var jumped_from_buffer: bool = false

var _release_pending: bool = false


func reset() -> void:
	y = 0.0
	vel_y = 0.0
	on_ground = true
	is_jumping = false
	is_holding_jump = false
	is_high_jump_active = false
	hold_elapsed = 0.0
	jump_buffer_timer = 0.0
	coyote_timer = 0.0
	land_timer = 0.0
	just_jumped = false
	just_landed = false
	just_released_hold = false
	jumped_from_buffer = false
	_release_pending = false


## Call when the player presses their button (edge-triggered).
## Arms the jump buffer so presses a few frames before landing still trigger on touchdown.
func notify_press() -> void:
	jump_buffer_timer = jump_buffer_sec
	_release_pending = false


## Call when the player releases their button (edge-triggered).
## Ends active jump-hold boost immediately without cancelling a pre-landing jump buffer.
func notify_release() -> void:
	if is_holding_jump:
		_release_pending = true


## Advances jump physics by `delta` seconds given whether the player's button is currently held.
func step(delta: float, is_held: bool) -> void:
	just_jumped = false
	just_landed = false
	just_released_hold = false
	jumped_from_buffer = false

	var dt: float = maxf(0.0, delta)
	if dt <= 0.0:
		return

	if land_timer > 0.0:
		land_timer = maxf(0.0, land_timer - dt)

	if on_ground:
		coyote_timer = coyote_time_sec
	else:
		coyote_timer = maxf(0.0, coyote_timer - dt)

	# Handle explicit release while actively holding a jump.
	if is_holding_jump and (not is_held or _release_pending):
		is_holding_jump = false
		_release_pending = false
		just_released_hold = true

	# Grounded (or coyote) jump trigger before vertical integration.
	if (on_ground or coyote_timer > 0.0) and jump_buffer_timer > 0.0:
		_begin_jump(is_held, false)
	else:
		# Advance jump buffer countdown while airborne.
		if jump_buffer_timer > 0.0:
			jump_buffer_timer = maxf(0.0, jump_buffer_timer - dt)

	# Integrate vertical motion when airborne.
	if not on_ground:
		var remaining_dt: float = dt
		# Split frame cleanly if hold boost expires mid-frame for framerate invariance.
		if is_jumping and is_holding_jump and is_held and hold_elapsed < max_hold_time and vel_y < 0.0:
			var hold_dt: float = minf(remaining_dt, max_hold_time - hold_elapsed)
			var accel_hold: float = gravity - hold_boost_accel
			var next_vy: float = vel_y + accel_hold * hold_dt
			y += (vel_y + next_vy) * 0.5 * hold_dt
			vel_y = next_vy
			hold_elapsed += hold_dt
			if hold_elapsed >= 0.09:
				is_high_jump_active = true
			remaining_dt -= hold_dt
			if hold_elapsed >= max_hold_time - 0.00001:
				is_holding_jump = false
				just_released_hold = true

		if remaining_dt > 0.0:
			var g: float = gravity * fall_gravity_multiplier if vel_y > 0.0 else gravity
			var next_vy2: float = vel_y + g * remaining_dt
			y += (vel_y + next_vy2) * 0.5 * remaining_dt
			vel_y = next_vy2

		# Ground touchdown check.
		if y >= 0.0:
			y = 0.0
			vel_y = 0.0
			on_ground = true
			is_jumping = false
			if is_holding_jump:
				is_holding_jump = false
				just_released_hold = true
			is_high_jump_active = false
			land_timer = land_anim_sec
			just_landed = true

			# Jump buffer: if the player pressed within `jump_buffer_sec` before landing,
			# immediately launch into the next jump! Holding continues into a high jump.
			if jump_buffer_timer > 0.0:
				_begin_jump(is_held, true)


func _begin_jump(is_held: bool, from_buffer: bool) -> void:
	on_ground = false
	is_jumping = true
	is_holding_jump = is_held
	is_high_jump_active = false
	hold_elapsed = 0.0
	vel_y = low_jump_velocity
	jump_buffer_timer = 0.0
	coyote_timer = 0.0
	land_timer = 0.0
	_release_pending = false
	just_jumped = true
	jumped_from_buffer = from_buffer


## Returns the runner's forgiving collision box in lane coordinates.
func get_hitbox(x_center: float, ground_y: float) -> Rect2:
	var foot_y: float = ground_y + y - hitbox_foot_inset
	return Rect2(
		x_center - hitbox_width * 0.5,
		foot_y - hitbox_height,
		hitbox_width,
		hitbox_height,
	)


## Returns the matching PartyCharacter animation name for the current kinematic state.
## Pass `grounded_anim = &"idle"` during Ready Check so runners idle until GO!
func get_anim_name(grounded_anim: StringName = &"run") -> StringName:
	if on_ground:
		if land_timer > 0.0:
			return &"land"
		return grounded_anim
	if absf(vel_y) < 105.0:
		return &"peak"
	if vel_y < 0.0:
		return &"jump"
	return &"fall"


## Theoretical peak jump height in world units for a given hold duration (seconds).
func estimate_peak_height(hold_sec: float) -> float:
	var h_dur: float = clampf(hold_sec, 0.0, max_hold_time)
	var a_hold: float = gravity - hold_boost_accel
	var v_end: float = low_jump_velocity + a_hold * h_dur
	var rise_hold: float = -(low_jump_velocity * h_dur + 0.5 * a_hold * h_dur * h_dur)
	var rise_coast: float = (v_end * v_end) / (2.0 * gravity) if v_end < 0.0 else 0.0
	return rise_hold + rise_coast
