class_name BasketballBot
extends RefCounted
## Cooperative 4-player basketball pod AI (Left / Right / Jump / Shoot-or-Steal).
##
## Coordinates all 4 seats of a pod so bot pods:
##   - Chase loose balls & jump cleanly over blocking pods
##   - Drive toward the hoop (or hunting a nearby Hot Zone), jump over blockers,
##     hold Shoot past the pump-fake window to charge the power meter, and release
##     near the ballistic target power (with realistic human-like error for rebounds)
##   - Defend actively with steal lunges (from front/above), jump body-blocks,
##     and realistic reactions to rival pump fakes!

var pod_id: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _desired_roles: Array[bool] = [false, false, false, false]
var _last_think_frame: int = -1

var _power_error_bias: float = 0.0
var _power_tolerance: float = 0.055
var _preferred_shot_dist: float = 480.0
var _jump_cooldown: float = 0.0
var _shoot_wait_timer: float = 0.0
var _steal_tap_timer: float = 0.0
var _fake_bite_cooldown: float = 0.0


func _init(p_pod_id: int, seed_value: int = 0) -> void:
	pod_id = p_pod_id
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_power_tolerance = _rng.randf_range(0.038, 0.082)
	_power_error_bias = _rng.randf_range(-0.045, 0.045)
	_preferred_shot_dist = _rng.randf_range(260.0, 620.0)
	_shoot_wait_timer = _rng.randf_range(0.22, 0.60)


func get_role_input(
	role_idx: int,
	pod: PodRig,
	court: BasketballCourt,
	delta: float,
) -> bool:
	var frame: int = Engine.get_process_frames()
	if frame != _last_think_frame:
		_last_think_frame = frame
		_compute_intent(pod, court, delta)
	if role_idx < 0 or role_idx >= 4:
		return false
	return _desired_roles[role_idx]


func _compute_intent(pod: PodRig, court: BasketballCourt, delta: float) -> void:
	_desired_roles.fill(false)
	if pod == null or court == null or court.is_finished:
		return

	_jump_cooldown = maxf(0.0, _jump_cooldown - delta)
	_shoot_wait_timer = maxf(0.0, _shoot_wait_timer - delta)
	_steal_tap_timer = maxf(0.0, _steal_tap_timer - delta)
	_fake_bite_cooldown = maxf(0.0, _fake_bite_cooldown - delta)

	if pod.whiff_recovery_timer > 0.0:
		return

	var want_left: bool = false
	var want_right: bool = false
	var want_jump: bool = false
	var want_shoot: bool = false

	var target_rim: Vector2 = BasketballRules.target_rim_for_team(pod.team_side)
	var own_rim: Vector2 = BasketballRules.target_rim_for_team(-pod.team_side)

	if pod.has_ball:
		var dx_hoop: float = target_rim.x - pod.position.x
		var dist_hoop: float = absf(dx_hoop)
		var toward_dir: int = 1 if dx_hoop >= 0.0 else -1

		if pod.is_aiming or pod._shoot_pressed_with_ball:
			var ideal_p: float = clampf(
				BasketballRules.ideal_power_for_shot(pod.get_ball_hold_world_pos(), target_rim) + _power_error_bias,
				0.08,
				0.96,
			)
			# Keep holding past pump-fake threshold until the power meter reaches our target power!
			if not pod.is_aiming:
				want_shoot = true
			elif absf(pod.ball_aim_phase - ideal_p) <= _power_tolerance:
				want_shoot = false
				_shoot_wait_timer = _rng.randf_range(0.42, 0.85)
				_power_error_bias = _rng.randf_range(-0.055, 0.055)
			else:
				want_shoot = true
				# Occasional jump-shot if a defender is right in front of us while charging
				if _has_pod_blocking_in_dir(pod, court.pods, toward_dir, 210.0) and pod.on_ground and _jump_cooldown <= 0.0:
					want_jump = true
					_jump_cooldown = 0.90
		else:
			# Favor shooting if we're inside the current 2D 3PT Hot Zone!
			var in_hot: bool = BasketballRules.is_body_in_hot_zone(pod.get_hitbox_rect(), court.hot_zone_index) and dist_hoop <= 920.0
			if not in_hot and dist_hoop > _preferred_shot_dist:
				want_right = toward_dir > 0
				want_left = toward_dir < 0
				if _has_pod_blocking_in_dir(pod, court.pods, toward_dir, 200.0) and pod.on_ground and _jump_cooldown <= 0.0:
					want_jump = true
					_jump_cooldown = _rng.randf_range(0.48, 0.82)
			elif dist_hoop < 155.0:
				want_left = toward_dir > 0
				want_right = toward_dir < 0

			if (in_hot or (dist_hoop <= _preferred_shot_dist + 140.0 and dist_hoop >= 150.0)) and _shoot_wait_timer <= 0.0:
				want_shoot = true
	else:
		var holder: PodRig = court.ball_holder
		if holder != null and holder.team_side == pod.team_side:
			# 2v2 off-ball teammate: hover between carrier and target hoop for rebounds/picks
			var desired_x: float = lerpf(holder.position.x, target_rim.x, 0.45)
			var dx_spot: float = desired_x - pod.position.x
			if absf(dx_spot) > 90.0:
				var d: int = 1 if dx_spot > 0.0 else -1
				want_right = d > 0
				want_left = d < 0
				if _has_pod_blocking_in_dir(pod, court.pods, d, 190.0) and pod.on_ground and _jump_cooldown <= 0.0:
					want_jump = true
					_jump_cooldown = 0.65
		elif holder != null and holder.team_side != pod.team_side:
			# Defending against rival ball carrier!
			var dx_opp: float = holder.position.x - pod.position.x
			var abs_dx: float = absf(dx_opp)
			var chase_dir: int = 1 if dx_opp >= 0.0 else -1
			if abs_dx > 125.0:
				want_right = chase_dir > 0
				want_left = chase_dir < 0
				if _has_pod_blocking_in_dir(pod, court.pods, chase_dir, 185.0, holder) and pod.on_ground and _jump_cooldown <= 0.0:
					want_jump = true
					_jump_cooldown = 0.55

			# Can only steal from in front or from on top — if chasing from behind, jump over/onto them!
			var valid_steal_angle: bool = BasketballRules.can_steal_from_carrier(pod.position, holder.position, holder.facing_dir)

			# Bite realistically on nearby Pump Fakes (jump or whiff lunge!)
			if court.last_pump_fake_pod == holder and court.last_pump_fake_age < 0.22 and abs_dx < 290.0 and _fake_bite_cooldown <= 0.0:
				_fake_bite_cooldown = 0.90
				if _rng.randf() < 0.55:
					if _rng.randf() < 0.50 and pod.on_ground:
						want_jump = true
						_jump_cooldown = 0.75
					elif pod.steal_cooldown <= 0.0:
						want_shoot = true
						_steal_tap_timer = 0.65
			elif not valid_steal_angle:
				# Behind the carrier: leap up over/onto them to lunge from the top or get in front!
				if abs_dx < 240.0 and pod.on_ground and _jump_cooldown <= 0.0:
					want_jump = true
					_jump_cooldown = 0.55
			elif abs_dx <= BasketballRules.STEAL_REACH_X + 18.0 and pod.steal_cooldown <= 0.0 and _steal_tap_timer <= 0.0:
				want_shoot = true
				_steal_tap_timer = _rng.randf_range(0.45, 0.85)
			elif holder.is_aiming and abs_dx < 270.0 and pod.on_ground and _jump_cooldown <= 0.0:
				if _rng.randf() < 0.09:
					want_jump = true
					_jump_cooldown = 0.85
		else:
			# Loose ball or airborne shot: chase rebounds and jump to body-block shots!
			var dx_ball: float = court.ball_pos.x - pod.position.x
			var abs_dx: float = absf(dx_ball)
			var dir_b: int = 1 if dx_ball >= 0.0 else -1
			if abs_dx > 36.0:
				want_right = dir_b > 0
				want_left = dir_b < 0
				if _has_pod_blocking_in_dir(pod, court.pods, dir_b, 195.0) and pod.on_ground and _jump_cooldown <= 0.0:
					want_jump = true
					_jump_cooldown = 0.50

			var ball_above_head: bool = court.ball_pos.y < pod.position.y - 105.0 and court.ball_pos.y > pod.position.y - 330.0
			var near_own_hoop: bool = absf(court.ball_pos.x - own_rim.x) < 460.0
			if ((abs_dx < 150.0 and ball_above_head) or (near_own_hoop and abs_dx < 200.0 and ball_above_head)) and pod.on_ground and _jump_cooldown <= 0.0:
				want_jump = true
				_jump_cooldown = 0.55

	if not pod.on_ground and pod.velocity.y < -120.0:
		want_jump = true

	_desired_roles[PodPlatformerRules.ROLE_LEFT] = want_left
	_desired_roles[PodPlatformerRules.ROLE_RIGHT] = want_right
	_desired_roles[PodPlatformerRules.ROLE_JUMP] = want_jump
	_desired_roles[PodPlatformerRules.ROLE_SHOOT] = want_shoot


func _has_pod_blocking_in_dir(
	pod: PodRig,
	all_pods: Array[PodRig],
	move_dir: int,
	lookahead_x: float,
	ignore_pod: PodRig = null,
) -> bool:
	for other: PodRig in all_pods:
		if other == null or other == pod or other == ignore_pod:
			continue
		var dx: float = (other.position.x - pod.position.x) * float(move_dir)
		var dy: float = absf(other.position.y - pod.position.y)
		if dx > 20.0 and dx <= lookahead_x and dy < PodPlatformerRules.POD_COLLISION_HEIGHT:
			return true
	return false
