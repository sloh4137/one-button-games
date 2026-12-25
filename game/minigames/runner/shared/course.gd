class_name RunnerCourse
extends RefCounted
## Deterministic, seed-based obstacle course shared across all Mass Runner lanes
## (game-plan Section 6 & 6a).
##
## Every player sees the exact same obstacles at the exact same track distances.
## Speed ramps aggressively across the 60-second round, spacing varies between
## tight (rewarding low jumps!), medium, and wide breathers, and grouped
## obstacle variants unlock over time:
##   -  0s+: Single LOW and single HIGH obstacles (with occasional tight follow-ups)
##   - 15s+: 2 LOW obstacles generated together
##   - 30s+: 4 LOW obstacles generated together
##   - 45s+: 2 HIGH obstacles generated together

enum ObstacleKind {
	LOW = 0,   # Tap / low jump variant
	HIGH = 1,  # Hold / high jump variant
	GAP = 2,   # Reserved for future expansion
}

enum GapStyle {
	TIGHT = 0,   # Short follow-up after a single LOW — rewards a quick low jump!
	MEDIUM = 1,  # Standard cadence
	WIDE = 2,    # Breather / varied rhythm
}

## Single-obstacle unit dimensions in authored lane units (270-unit tall lane).
const LOW_WIDTH: float = 48.0
const LOW_HEIGHT: float = 44.0
const HIGH_WIDTH: float = 52.0
const HIGH_HEIGHT: float = 94.0

## Timed unlock thresholds (seconds into the 60s round).
const UNLOCK_DOUBLE_LOW_SEC: float = 15.0
const UNLOCK_QUAD_LOW_SEC: float = 30.0
const UNLOCK_DOUBLE_HIGH_SEC: float = 45.0
const ROUND_LENGTH_SEC: float = 60.0

## Tight-gap probability ramps quickly from start (0s) to max speed (concave curve).
const TIGHT_GAP_START_PROB: float = 0.35
const TIGHT_GAP_END_PROB: float = 0.92
const TIGHT_GAP_RAMP_EXP: float = 0.65

## Forgiving inset on obstacle collision boxes so grazing the outer outline feels fair.
const HITBOX_INSET_X: float = 5.0
const HITBOX_INSET_TOP: float = 5.0


class Obstacle extends RefCounted:
	var id: int = 0
	var kind: ObstacleKind = ObstacleKind.LOW
	var count: int = 1              # 1, 2, or 4 identical obstacles placed together
	var unit_width: float = LOW_WIDTH
	var x: float = 0.0              # Center X of the full obstacle cluster along the track
	var width: float = LOW_WIDTH    # Total cluster width (unit_width * count)
	var height: float = LOW_HEIGHT
	var spawn_time: float = 0.0     # Elapsed round time (s) when runner reaches this obstacle
	var required_hold: float = 0.0  # Recommended hold duration (s) for bots/tuning
	var gap_after_style: GapStyle = GapStyle.MEDIUM
	var gap_after_dist: float = 0.0 # Trail-to-lead distance to the next obstacle

	func get_front_x() -> float:
		return x - width * 0.5

	func get_trail_x() -> float:
		return x + width * 0.5

	func get_visual_rect(ground_y: float) -> Rect2:
		return Rect2(x - width * 0.5, ground_y - height, width, height)

	## Visual Rect2 for the i-th box (0 .. count-1) in this obstacle cluster.
	func get_unit_visual_rect(index: int, ground_y: float) -> Rect2:
		var left_x: float = x - width * 0.5 + float(index) * unit_width
		return Rect2(left_x, ground_y - height, unit_width, height)

	func get_hitbox(ground_y: float) -> Rect2:
		var w: float = maxf(8.0, width - HITBOX_INSET_X * 2.0)
		var h: float = maxf(8.0, height - HITBOX_INSET_TOP)
		return Rect2(x - w * 0.5, ground_y - h, w, h)


var course_seed: int = 1
var base_speed: float = 300.0
var max_speed: float = 1500.0
var speed_ramp_per_sec: float = 20.0
var first_obstacle_x: float = 540.0

var obstacles: Array[Obstacle] = []

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _next_lead_x: float = 540.0
var _next_id: int = 0
var _last_kind: ObstacleKind = ObstacleKind.LOW
var _high_streak: int = 0
var _tight_streak: int = 0
var _introduced_double_low: bool = false
var _introduced_quad_low: bool = false
var _introduced_double_high: bool = false
var _pending_choice: Dictionary = {}


func _init(p_seed: int = 0) -> void:
	reset(p_seed)


func reset(p_seed: int = 0) -> void:
	if p_seed == 0:
		var tmp: RandomNumberGenerator = RandomNumberGenerator.new()
		tmp.randomize()
		course_seed = maxi(1, absi(tmp.randi()))
	else:
		course_seed = p_seed

	_rng = RandomNumberGenerator.new()
	_rng.seed = course_seed
	obstacles.clear()
	_next_lead_x = first_obstacle_x
	_next_id = 0
	_last_kind = ObstacleKind.LOW
	_high_streak = 0
	_tight_streak = 0
	_introduced_double_low = false
	_introduced_quad_low = false
	_introduced_double_high = false
	_pending_choice.clear()


## Track scrolling speed (world units/sec) at elapsed round time `t` seconds.
func speed_at_time(t: float) -> float:
	var safe_t: float = maxf(0.0, t)
	return minf(max_speed, base_speed + speed_ramp_per_sec * safe_t)


## Exact distance traveled along the track at elapsed round time `t` seconds.
func distance_at_time(t: float) -> float:
	var safe_t: float = maxf(0.0, t)
	if speed_ramp_per_sec <= 0.0:
		return base_speed * safe_t
	var ramp_time: float = (max_speed - base_speed) / speed_ramp_per_sec
	if safe_t <= ramp_time:
		return base_speed * safe_t + 0.5 * speed_ramp_per_sec * safe_t * safe_t
	var ramp_dist: float = base_speed * ramp_time + 0.5 * speed_ramp_per_sec * ramp_time * ramp_time
	return ramp_dist + max_speed * (safe_t - ramp_time)


## Exact elapsed round time (s) when the runner reaches track distance `dist_x`.
func time_at_distance(dist_x: float) -> float:
	var d: float = maxf(0.0, dist_x)
	if speed_ramp_per_sec <= 0.0:
		return d / maxf(1.0, base_speed)
	var ramp_time: float = (max_speed - base_speed) / speed_ramp_per_sec
	var ramp_dist: float = base_speed * ramp_time + 0.5 * speed_ramp_per_sec * ramp_time * ramp_time
	if d <= ramp_dist:
		var disc: float = base_speed * base_speed + 2.0 * speed_ramp_per_sec * d
		return (-base_speed + sqrt(maxf(0.0, disc))) / speed_ramp_per_sec
	return ramp_time + (d - ramp_dist) / maxf(1.0, max_speed)


## Estimates track speed at a given track distance `dist_x` (for fair spacing).
func speed_at_distance(dist_x: float) -> float:
	var d: float = maxf(0.0, dist_x)
	if speed_ramp_per_sec <= 0.0:
		return base_speed
	var v_sq: float = base_speed * base_speed + 2.0 * speed_ramp_per_sec * d
	return minf(max_speed, sqrt(v_sq))


## Generates deterministic obstacles lazily up to at least `target_x`.
func ensure_generated_until(target_x: float) -> void:
	while _next_lead_x <= target_x:
		var obs: Obstacle = _spawn_next_obstacle()
		obstacles.append(obs)


## Returns all obstacles overlapping track window [min_x, max_x].
func get_obstacles_in_range(min_x: float, max_x: float) -> Array[Obstacle]:
	ensure_generated_until(max_x + 400.0)
	var out: Array[Obstacle] = []
	for obs: Obstacle in obstacles:
		if obs.x + obs.width * 0.5 < min_x:
			continue
		if obs.x - obs.width * 0.5 > max_x:
			break
		out.append(obs)
	return out


## Returns the nearest obstacle ahead of (or overlapping) `track_x`.
func get_next_obstacle(track_x: float) -> Obstacle:
	ensure_generated_until(track_x + 1200.0)
	for obs: Obstacle in obstacles:
		if obs.x + obs.width * 0.5 >= track_x - 10.0:
			return obs
	return null


## Returns the obstacle immediately following `obs_id`, if already generated (generating if needed).
func get_obstacle_after(obs_id: int) -> Obstacle:
	var target_idx: int = obs_id + 1
	while obstacles.size() <= target_idx:
		obstacles.append(_spawn_next_obstacle())
	if target_idx >= 0 and target_idx < obstacles.size():
		return obstacles[target_idx]
	return null


func _spawn_next_obstacle() -> Obstacle:
	var approx_time: float = time_at_distance(_next_lead_x)
	var choice: Dictionary
	if not _pending_choice.is_empty():
		choice = _pending_choice.duplicate()
		_pending_choice.clear()
	else:
		choice = _choose_next_variant(approx_time, _next_id)

	var kind: ObstacleKind = choice["kind"] as ObstacleKind
	var count: int = int(choice["count"])

	var unit_w: float = HIGH_WIDTH if kind == ObstacleKind.HIGH else LOW_WIDTH
	var total_w: float = unit_w * float(count)
	var obs_h: float = HIGH_HEIGHT if kind == ObstacleKind.HIGH else LOW_HEIGHT
	var center_x: float = _next_lead_x + total_w * 0.5
	var trailing_x: float = _next_lead_x + total_w

	var obs: Obstacle = Obstacle.new()
	obs.id = _next_id
	obs.kind = kind
	obs.count = count
	obs.unit_width = unit_w
	obs.x = center_x
	obs.width = total_w
	obs.height = obs_h
	obs.spawn_time = time_at_distance(center_x)

	if kind == ObstacleKind.HIGH:
		obs.required_hold = 0.29 if count >= 2 else 0.24
		_high_streak += 1
	else:
		if count >= 4:
			obs.required_hold = 0.28
		elif count == 2:
			obs.required_hold = 0.14
		else:
			obs.required_hold = 0.0
		_high_streak = 0

	var local_speed: float = speed_at_distance(center_x)
	var difficulty: float = clampf((local_speed - base_speed) / maxf(1.0, max_speed - base_speed), 0.0, 1.0)

	# Decide varied spacing rhythm after this obstacle:
	# - TIGHT gaps are available right after the 3-obstacle opener (_next_id >= 3) and
	#   ramp up smoothly in probability as speed/difficulty rises. They ONLY follow a
	#   single LOW obstacle (count == 1): a quick low jump (~0.43-0.49s airtime) lands
	#   early with room to clear the follow-up, whereas holding max jump (~0.74s) drops
	#   onto or too close to it!
	# - MEDIUM and WIDE gaps create varied, non-uniform pacing throughout the round.
	var max_tight_streak: int = 3 if difficulty >= 0.25 else 2
	var can_be_tight: bool = (_next_id >= 3) and (kind == ObstacleKind.LOW) and (count == 1) and (_tight_streak < max_tight_streak)
	var gap_style: GapStyle = GapStyle.MEDIUM
	var spacing_from_trail: float = 0.0

	var tight_prob: float = lerpf(TIGHT_GAP_START_PROB, TIGHT_GAP_END_PROB, pow(difficulty, TIGHT_GAP_RAMP_EXP))
	if can_be_tight and _rng.randf() < tight_prob:
		gap_style = GapStyle.TIGHT
		_tight_streak += 1
		# Peek/lock the next obstacle so tight spacing matches whether follow-up is LOW or HIGH.
		var est_next_t: float = time_at_distance(trailing_x + local_speed * 0.56)
		var next_choice: Dictionary = _choose_next_variant(est_next_t, _next_id + 1)
		_pending_choice = next_choice
		var next_kind: ObstacleKind = next_choice["kind"] as ObstacleKind
		if next_kind == ObstacleKind.HIGH:
			# Low jump lands ~0.24-0.31s before tall obstacle (plenty for 0.22s hold lead);
			# max-hold jump lands right on top of / right in front of it!
			spacing_from_trail = local_speed * _rng.randf_range(0.57, 0.63)
		else:
			# Low jump lands ~0.16-0.23s before next box (crisp tap/buffer rhythm);
			# max-hold jump comes down straight onto the box!
			spacing_from_trail = local_speed * _rng.randf_range(0.47, 0.54)
	else:
		_tight_streak = 0
		var needs_long_air: bool = (kind == ObstacleKind.HIGH) or (count >= 2)
		var base_airtime: float = 0.86 if needs_long_air else 0.64
		var roll_pace: float = _rng.randf()
		if roll_pace < 0.24:
			# Wide breather stretch so timing feels genuinely varied.
			gap_style = GapStyle.WIDE
			var extra_wide: float = _rng.randf_range(lerpf(260.0, 175.0, difficulty), lerpf(430.0, 290.0, difficulty))
			spacing_from_trail = local_speed * base_airtime + 110.0 + extra_wide
		else:
			gap_style = GapStyle.MEDIUM
			var min_extra: float = lerpf(45.0, 10.0, difficulty)
			var max_extra: float = lerpf(185.0, 85.0, difficulty)
			spacing_from_trail = local_speed * base_airtime + (110.0 if needs_long_air else 75.0) + _rng.randf_range(min_extra, max_extra)

	obs.gap_after_style = gap_style
	obs.gap_after_dist = spacing_from_trail

	_last_kind = kind
	_next_id += 1
	_next_lead_x = trailing_x + spacing_from_trail
	return obs


func _choose_next_variant(t: float, obs_idx: int) -> Dictionary:
	# Opening tutorial rhythm: 2 single LOWs, then 1 single HIGH.
	if obs_idx < 2:
		return {"kind": ObstacleKind.LOW, "count": 1}
	if obs_idx == 2:
		return {"kind": ObstacleKind.HIGH, "count": 1}

	# Showcase each newly unlocked cluster variant right after its threshold so
	# players reliably experience every tier within the 60-second round.
	if t >= UNLOCK_DOUBLE_HIGH_SEC and not _introduced_double_high:
		_introduced_double_high = true
		return {"kind": ObstacleKind.HIGH, "count": 2}
	if t >= UNLOCK_QUAD_LOW_SEC and not _introduced_quad_low:
		_introduced_quad_low = true
		return {"kind": ObstacleKind.LOW, "count": 4}
	if t >= UNLOCK_DOUBLE_LOW_SEC and not _introduced_double_low:
		_introduced_double_low = true
		return {"kind": ObstacleKind.LOW, "count": 2}

	# Build weighted pool based on unlocked time tier.
	var pool: Array[Dictionary] = []
	var can_high: bool = _high_streak < 2

	if t < UNLOCK_DOUBLE_LOW_SEC:
		# 0s - 15s: Single LOW and single HIGH only.
		pool.append({"kind": ObstacleKind.LOW, "count": 1, "w": 62.0})
		if can_high:
			pool.append({"kind": ObstacleKind.HIGH, "count": 1, "w": 38.0 if _last_kind != ObstacleKind.HIGH else 24.0})
	elif t < UNLOCK_QUAD_LOW_SEC:
		# 15s - 30s: + 2 LOW together (keep plenty of 1x LOW for tight combos).
		pool.append({"kind": ObstacleKind.LOW, "count": 1, "w": 42.0})
		pool.append({"kind": ObstacleKind.LOW, "count": 2, "w": 28.0})
		if can_high:
			pool.append({"kind": ObstacleKind.HIGH, "count": 1, "w": 30.0 if _last_kind != ObstacleKind.HIGH else 20.0})
	elif t < UNLOCK_DOUBLE_HIGH_SEC:
		# 30s - 45s: + 4 LOW together.
		pool.append({"kind": ObstacleKind.LOW, "count": 1, "w": 34.0})
		pool.append({"kind": ObstacleKind.LOW, "count": 2, "w": 20.0})
		pool.append({"kind": ObstacleKind.LOW, "count": 4, "w": 22.0})
		if can_high:
			pool.append({"kind": ObstacleKind.HIGH, "count": 1, "w": 24.0 if _last_kind != ObstacleKind.HIGH else 16.0})
	else:
		# 45s - 60s: + 2 HIGH together (all variants active, high intensity!).
		pool.append({"kind": ObstacleKind.LOW, "count": 1, "w": 28.0})
		pool.append({"kind": ObstacleKind.LOW, "count": 2, "w": 16.0})
		pool.append({"kind": ObstacleKind.LOW, "count": 4, "w": 20.0})
		if can_high:
			pool.append({"kind": ObstacleKind.HIGH, "count": 1, "w": 16.0 if _last_kind != ObstacleKind.HIGH else 12.0})
			pool.append({"kind": ObstacleKind.HIGH, "count": 2, "w": 20.0 if _last_kind != ObstacleKind.HIGH else 14.0})

	var total_w: float = 0.0
	for item: Dictionary in pool:
		total_w += float(item["w"])

	var roll: float = _rng.randf_range(0.0, total_w)
	var acc: float = 0.0
	for item: Dictionary in pool:
		acc += float(item["w"])
		if roll <= acc:
			return {"kind": item["kind"], "count": int(item["count"])}
	return {"kind": ObstacleKind.LOW, "count": 1}
