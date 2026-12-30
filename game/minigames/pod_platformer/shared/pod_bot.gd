class_name PodPlatformerBot
extends RefCounted
## Reusable pod-level cooperative AI controller for 4-player pod rigs.
##
## Coordinates all 4 fixed seats (0=Left, 1=Right, 2=Jump, 3=Shoot) so bot pods
## traverse platforms, position themselves cleanly relative to targets, hold to
## sweep-aim, release accurately when the ray aligns, and occasionally jump-block
## rival pods who are aiming nearby!

var pod_id: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Current frame's desired button states indexed by role (0..3).
var _desired_roles: Array[bool] = [false, false, false, false]
var _last_think_frame: int = -1

## Tuned per-pod personality so bots feel lively and varied rather than robotic clones.
var _aim_tolerance_deg: float = 5.5
var _preferred_dist_x: float = 340.0
var _jump_cooldown: float = 0.0
var _reposition_timer: float = 0.0
var _shoot_delay_timer: float = 0.0


func _init(p_pod_id: int, seed_value: int = 0) -> void:
	pod_id = p_pod_id
	if seed_value != 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()
	_aim_tolerance_deg = _rng.randf_range(4.0, 7.5)
	_preferred_dist_x = _rng.randf_range(240.0, 460.0)
	_shoot_delay_timer = _rng.randf_range(0.15, 0.55)


## Returns whether seat `role_idx` (0..3) should hold its button this frame.
## Recomputes pod-level intent at most once per process frame.
func get_role_input(
	role_idx: int,
	pod: PodRig,
	targets: Array[Dictionary],
	other_pods: Array[PodRig],
	platforms: Array[Rect2],
	delta: float,
) -> bool:
	var frame: int = Engine.get_process_frames()
	if frame != _last_think_frame:
		_last_think_frame = frame
		_compute_pod_intent(pod, targets, other_pods, platforms, delta)
	if role_idx < 0 or role_idx >= 4:
		return false
	return _desired_roles[role_idx]


func _compute_pod_intent(
	pod: PodRig,
	targets: Array[Dictionary],
	other_pods: Array[PodRig],
	platforms: Array[Rect2],
	delta: float,
) -> void:
	_desired_roles.fill(false)
	if pod == null or pod.is_stunned():
		return

	_jump_cooldown = maxf(0.0, _jump_cooldown - delta)
	_shoot_delay_timer = maxf(0.0, _shoot_delay_timer - delta)
	_reposition_timer = maxf(0.0, _reposition_timer - delta)

	# 1. Pick best target (prefer ACTIVE targets inside the aimable arc, else closest)
	var chosen_target: Dictionary = _pick_target(pod, targets)
	if chosen_target.is_empty():
		return

	var t_pos: Vector2 = chosen_target["pos"] as Vector2
	var t_active: bool = bool(chosen_target.get("is_active", false))
	var head_pos: Vector2 = pod.get_head_world_pos()
	var to_target: Vector2 = t_pos - head_pos
	var dx: float = t_pos.x - pod.position.x
	var abs_dx: float = absf(dx)
	var dy: float = t_pos.y - head_pos.y

	# 2. Check if an opponent nearby is currently aiming across us — opportunistic jump-block!
	if pod.ready_sword_count() == 0 and pod.on_ground and _jump_cooldown <= 0.0:
		for other: PodRig in other_pods:
			if other == null or other == pod or not other.is_aiming:
				continue
			var odist: float = other.position.distance_to(pod.position)
			if odist < 340.0 and signf(pod.position.x - other.position.x) == float(other.facing_dir):
				if _rng.randf() < 0.035:
					_desired_roles[PodPlatformerRules.ROLE_JUMP] = true
					_jump_cooldown = 1.15
					return

	# Check whether line of sight from lion head to target is blocked by a platform
	var line_blocked_by_platform: bool = false
	for plat: Rect2 in platforms:
		if PodPlatformerRules.segment_intersects_rect(head_pos, t_pos, plat, PodPlatformerRules.SWORD_PLATFORM_HIT_RADIUS):
			line_blocked_by_platform = true
			break

	# 3. Movement & platform jumping toward a clear firing vantage (at or below target)
	var want_left: bool = false
	var want_right: bool = false
	var want_jump: bool = false

	if not pod.is_aiming:
		if dy > 10.0:
			# Target is below our head — walk off the current platform edge to drop down!
			want_right = dx >= 0.0
			want_left = dx < 0.0
		elif line_blocked_by_platform:
			# Walk toward the target horizontally to clear the overhanging platform
			want_right = dx >= 0.0
			want_left = dx < 0.0
		elif abs_dx > _preferred_dist_x + 70.0:
			want_right = dx > 0.0
			want_left = dx < 0.0
		elif abs_dx < 110.0:
			want_left = dx >= 0.0
			want_right = dx < 0.0
			if pod.position.x < 220.0:
				want_left = false
				want_right = true
			elif pod.position.x > 1700.0:
				want_right = false
				want_left = true

		# Jump up onto higher platforms when target is above us
		if dy < -140.0 and pod.on_ground and _jump_cooldown <= 0.0:
			want_jump = true
			_jump_cooldown = _rng.randf_range(0.50, 0.95)
		elif not pod.on_ground and pod.velocity.y < -100.0:
			want_jump = true

	# 4. Aiming & firing logic (only shoot if target is inside the head's aim arc & not blocked by a platform)
	var want_shoot: bool = false
	if pod.ready_sword_count() > 0 and t_active:
		var in_arc: bool = PodPlatformerRules.is_in_aim_arc(head_pos, t_pos)
		var desired_facing: int = 1 if to_target.x >= 0.0 else -1
		var horiz_dist: float = maxf(1.0, absf(to_target.x))
		var needed_elev_deg: float = rad_to_deg(atan2(-to_target.y, horiz_dist))
		var good_range: bool = to_target.length() <= 960.0 and abs_dx >= 85.0 and not line_blocked_by_platform

		if pod.is_aiming:
			var facing_matches: bool = (pod.facing_dir == desired_facing)
			if not facing_matches or not in_arc or line_blocked_by_platform:
				want_shoot = false
			else:
				var err: float = absf(pod.aim_elev_deg - needed_elev_deg)
				if err <= _aim_tolerance_deg:
					want_shoot = false
					_shoot_delay_timer = _rng.randf_range(0.30, 0.68)
				else:
					want_shoot = true
		else:
			if in_arc and good_range and pod.facing_dir == desired_facing and _shoot_delay_timer <= 0.0:
				want_shoot = true
				want_left = false
				want_right = false

	_desired_roles[PodPlatformerRules.ROLE_LEFT] = want_left
	_desired_roles[PodPlatformerRules.ROLE_RIGHT] = want_right
	_desired_roles[PodPlatformerRules.ROLE_JUMP] = want_jump
	_desired_roles[PodPlatformerRules.ROLE_SHOOT] = want_shoot


func _pick_target(pod: PodRig, targets: Array[Dictionary]) -> Dictionary:
	var head_pos: Vector2 = pod.get_head_world_pos()
	var best_arc_active: Dictionary = {}
	var best_arc_active_d2: float = INF
	var best_active: Dictionary = {}
	var best_active_d2: float = INF
	var best_any: Dictionary = {}
	var best_any_d2: float = INF

	for t: Dictionary in targets:
		var pos: Vector2 = t["pos"] as Vector2
		var d2: float = head_pos.distance_squared_to(pos)
		var active: bool = bool(t.get("is_active", false))
		var in_arc: bool = PodPlatformerRules.is_in_aim_arc(head_pos, pos)
		if active and in_arc and d2 < best_arc_active_d2:
			best_arc_active_d2 = d2
			best_arc_active = t
		if active and d2 < best_active_d2:
			best_active_d2 = d2
			best_active = t
		if d2 < best_any_d2:
			best_any_d2 = d2
			best_any = t

	if not best_arc_active.is_empty():
		return best_arc_active
	return best_active if not best_active.is_empty() else best_any
