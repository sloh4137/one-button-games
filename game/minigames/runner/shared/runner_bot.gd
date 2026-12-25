class_name RunnerBot
extends RefCounted
## Smart, human-like bot AI for Mass Runner (game-plan Section 6).
##
## Jumps when an obstacle (or 2x/4x cluster) approaches, keeps taps crisp on
## single LOW obstacles (especially before tight follow-ups!), holds longer for
## tall or multi-box obstacles, and makes realistic timing/hold mistakes scaled
## by per-bot skill and track speed.

var pid: int = -1
var skill: float = 0.72          # 0.42 (rookie) .. 0.95 (ace)
var reaction_bias_s: float = 0.0 # Slight personal early/late tendency (seconds)

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _want_held: bool = false
var _hold_remaining: float = 0.0
var _decided_obstacle_id: int = -1
var _planned_trigger_dist: float = 0.0
var _planned_hold_sec: float = 0.0
var _planned_skip: bool = false
var _triggered_obstacle_id: int = -1


func _init(p_pid: int = 0, p_seed: int = 0) -> void:
	pid = p_pid
	_rng = RandomNumberGenerator.new()
	if p_seed != 0:
		_rng.seed = p_seed
	else:
		_rng.randomize()

	# Spread skills across bots so eliminations cascade organically over a 60s round.
	skill = _rng.randf_range(0.42, 0.95)
	reaction_bias_s = _rng.randf_range(-0.020, 0.020)


func reset() -> void:
	_want_held = false
	_hold_remaining = 0.0
	_decided_obstacle_id = -1
	_planned_trigger_dist = 0.0
	_planned_hold_sec = 0.0
	_planned_skip = false
	_triggered_obstacle_id = -1


## Computes whether this bot should hold its button on the current frame.
func decide_held(
	track_x: float,
	speed: float,
	body: RunnerBody,
	course: RunnerCourse,
	delta: float,
) -> bool:
	if body == null or course == null:
		_want_held = false
		return false

	# Continue holding an active jump until the planned hold duration finishes.
	if _want_held:
		_hold_remaining -= delta
		if _hold_remaining <= 0.0:
			_want_held = false
		else:
			return true

	var obs: RunnerCourse.Obstacle = course.get_next_obstacle(track_x)
	if obs == null:
		return false

	# Plan once per upcoming obstacle.
	if obs.id != _decided_obstacle_id:
		_plan_for_obstacle(obs, speed, course)

	if _planned_skip or obs.id == _triggered_obstacle_id:
		return false

	# Measure distance to the cluster's LEADING edge so 2x/4x clusters trigger on time.
	var front_x: float = obs.get_front_x()
	var dist_to_front: float = front_x - track_x
	var can_jump_or_buffer: bool = body.on_ground or (body.vel_y > 0.0 and absf(body.y) < 38.0)
	if dist_to_front <= _planned_trigger_dist and dist_to_front >= -12.0 and can_jump_or_buffer:
		_triggered_obstacle_id = obs.id
		_want_held = true
		_hold_remaining = _planned_hold_sec
		return true

	return false


func _plan_for_obstacle(obs: RunnerCourse.Obstacle, speed: float, course: RunnerCourse) -> void:
	_decided_obstacle_id = obs.id
	_planned_skip = false

	var diff: float = clampf((speed - course.base_speed) / maxf(1.0, course.max_speed - course.base_speed), 0.0, 1.0)
	var cluster_pressure: float = 0.012 * float(maxi(0, obs.count - 1))
	var tight_pressure: float = 0.025 if obs.gap_after_style == RunnerCourse.GapStyle.TIGHT else 0.0
	var mistake_prob: float = lerpf(0.015, 0.14, 1.0 - skill) + diff * 0.045 + cluster_pressure + tight_pressure
	var roll: float = _rng.randf()

	# Ideal lead time before the obstacle's FRONT edge:
	#   1x LOW:  ~0.13 s (short tap — critical when a TIGHT follow-up is right behind!)
	#   2x LOW:  ~0.14 s (medium hold)
	#   4x LOW:  ~0.14 s (full hold to clear all 4 boxes)
	#   1x/2x HIGH: ~0.22 s (full hold so runner rises >93u before front edge)
	var ideal_lead_s: float = 0.22 if obs.kind == RunnerCourse.ObstacleKind.HIGH else 0.13
	var jitter_s: float = _rng.randf_range(-0.024, 0.024) * (1.35 - skill)

	if roll < mistake_prob:
		if obs.kind == RunnerCourse.ObstacleKind.LOW and obs.count == 1 and obs.gap_after_style == RunnerCourse.GapStyle.TIGHT:
			# Classic human mistake: over-held a high jump right before a tight follow-up!
			_planned_trigger_dist = speed * maxf(0.09, ideal_lead_s + jitter_s)
			_planned_hold_sec = 0.29
			return

		var err_kind: int = _rng.randi_range(0, 2)
		if (obs.kind == RunnerCourse.ObstacleKind.HIGH or obs.count >= 2) and err_kind == 0:
			# Accidentally did a short tap instead of holding!
			_planned_trigger_dist = speed * maxf(0.06, ideal_lead_s + jitter_s)
			_planned_hold_sec = 0.03
		elif err_kind == 1:
			# Late reaction
			_planned_trigger_dist = speed * _rng.randf_range(0.01, 0.06)
			_planned_hold_sec = 0.27 if (obs.kind == RunnerCourse.ObstacleKind.HIGH or obs.count >= 4) else 0.06
		else:
			# Jumped way too early (lands on obstacle)
			_planned_trigger_dist = speed * _rng.randf_range(0.42, 0.52)
			_planned_hold_sec = 0.05
		return

	_planned_trigger_dist = speed * clampf(ideal_lead_s + reaction_bias_s + jitter_s, 0.09, 0.29)
	if obs.kind == RunnerCourse.ObstacleKind.HIGH:
		_planned_hold_sec = _rng.randf_range(0.27, 0.31) if obs.count >= 2 else _rng.randf_range(0.24, 0.31)
	elif obs.count >= 4:
		_planned_hold_sec = _rng.randf_range(0.26, 0.31)
	elif obs.count == 2:
		_planned_hold_sec = _rng.randf_range(0.14, 0.22)
	else:
		# Keep single-LOW tap crisp (especially before a tight follow-up!).
		if obs.gap_after_style == RunnerCourse.GapStyle.TIGHT:
			_planned_hold_sec = _rng.randf_range(0.01, 0.04)
		else:
			_planned_hold_sec = _rng.randf_range(0.02, 0.06)
