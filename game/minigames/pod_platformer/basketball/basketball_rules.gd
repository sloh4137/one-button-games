class_name BasketballRules
extends RefCounted
## Pure rules, court geometry, parabolic shot math, basketball physics,
## Full Round Robin scheduler, Knockout Bracket engine, and tournament scoring
## for Stage 9 — Post-Celebration Basketball (G13, 1v1 & 2v2).
##
## All functions are pure and deterministic so automated tests can validate them
## cleanly without requiring a running scene tree.

const MODE_1V1: String = "1v1"
const MODE_2V2: String = "2v2"

## Flat 1920x1080 basketball court geometry (scales uniformly to 16:9 split courts).
const COURT_SIZE: Vector2 = Vector2(1920.0, 1080.0)
const COURT_LEFT_X: float = 76.0
const COURT_RIGHT_X: float = 1844.0
const COURT_TOP_Y: float = 92.0
const GROUND_Y: float = 980.0
const CENTER_X: float = 960.0

## Side hoops & backboards (Left team defends Left hoop & attacks Right hoop).
const LEFT_BACKBOARD: Rect2 = Rect2(96.0, 440.0, 22.0, 210.0)
const RIGHT_BACKBOARD: Rect2 = Rect2(1802.0, 440.0, 22.0, 210.0)
const LEFT_RIM_CENTER: Vector2 = Vector2(186.0, 586.0)
const RIGHT_RIM_CENTER: Vector2 = Vector2(1734.0, 586.0)
const RIM_HALF_WIDTH: float = 56.0
const RIM_POST_RADIUS: float = 11.0
const THREE_POINT_DIST_X: float = 520.0

## Basketball physics & true power-charge shooting (short launch arrow + power meter).
const BALL_RADIUS: float = 22.0
const BALL_GRAVITY: float = 1350.0
const BALL_FLOOR_BOUNCE: float = 0.74
const BALL_WALL_BOUNCE: float = 0.74
const BALL_BACKBOARD_BOUNCE: float = 0.72
const BALL_RIM_BOUNCE: float = 0.64
const BALL_FLOOR_FRICTION: float = 0.985
const BALL_MAX_SPEED: float = 2100.0

const BALL_POWER_MIN_SPEED: float = 760.0
const BALL_POWER_MAX_SPEED: float = 1560.0
const BALL_POWER_SWEEP_SPEED: float = 0.85
const BALL_ANGLE_FAR_DEG: float = 63.0
const BALL_ANGLE_CLOSE_DEG: float = 81.0
const BALL_ANGLE_STEEPEN_DIST: float = 580.0
const BALL_AIM_START_PHASE: float = 0.0
const BALL_HOLD_OFFSET_X: float = 82.0
const BALL_HOLD_OFFSET_Y: float = -62.0

## Movement speed balance, pump fake & steal lunge with whiff recovery.
const OFF_BALL_SPEED_MULT: float = 1.0
const BALL_CARRIER_SPEED_MULT: float = 1.0
const CHARGE_MOVE_SPEED_MULT: float = 0.32
const WHIFF_MOVE_SPEED_MULT: float = 0.22

const PUMP_FAKE_MAX_HOLD_SEC: float = 0.16
const PUMP_FAKE_DURATION_SEC: float = 0.28
const PUMP_FAKE_COOLDOWN_SEC: float = 0.45

const STEAL_REACH_X: float = 142.0
const STEAL_REACH_Y: float = 92.0
const STEAL_LUNGE_SPEED: float = 490.0
const STEAL_COOLDOWN_SEC: float = 0.78
const STEAL_SWING_DURATION_SEC: float = 0.22
const STEAL_WHIFF_RECOVERY_SEC: float = 1.0
const STEAL_IMMUNITY_SEC: float = 0.65
const FRONT_STEAL_MARGIN_X: float = 20.0
const TOP_STEAL_MIN_X: float = -60.0
const TOP_STEAL_CLEARANCE_Y: float = 44.0

const PICKUP_LOCKOUT_SEC: float = 0.45
const SHOOTER_SELF_IGNORE_SEC: float = 0.34
const BLOCK_ARM_DELAY_SEC: float = 0.08
const TIPOFF_DROP_POS: Vector2 = Vector2(960.0, 310.0)
const TIPOFF_LAUNCH_POS: Vector2 = Vector2(960.0, 620.0)
const TIPOFF_TOSS_MIN_VEL_Y: float = -420.0
const TIPOFF_TOSS_MAX_VEL_Y: float = -980.0

## Point-to-point grounded 2D 3PT Hot Zone (stays fixed during a point, relocates
## after each basket across grounded court spots; extends vertically through jump
## height so grounded & jump shots inside it count when >= 60% of body overlaps!).
const HOT_ZONE_WIDTH: float = 260.0
const HOT_ZONE_HEIGHT: float = 340.0
const HOT_ZONE_MIN_BODY_OVERLAP: float = 0.60
const HOT_ZONE_POINTS: int = 3

## Match & tournament timing.
const DEFAULT_MATCH_SECONDS: float = 120.0
const SCORE_FREEZE_SEC: float = 1.15
const ROUND_TRANSITION_SEC: float = 3.20
const CHAMPION_HOLD_SEC: float = 2.60

const TEAM_COLOR_LEFT: Color = Color("#d94436")
const TEAM_COLOR_RIGHT: Color = Color("#3674b5")
const TEAM_COLOR_GOLD: Color = Color("#e2b629")


## Returns the target hoop rim center for `team_side` (-1 = Left team attacks Right hoop,
## +1 = Right team attacks Left hoop).
static func target_rim_for_team(team_side: int) -> Vector2:
	return RIGHT_RIM_CENTER if team_side < 0 else LEFT_RIM_CENTER


## Returns true if a shot released from `shoot_origin` toward `target_rim` is
## beyond the 3-point line.
static func is_three_pointer(shoot_origin: Vector2, target_rim: Vector2) -> bool:
	return absf(target_rim.x - shoot_origin.x) >= THREE_POINT_DIST_X


## Ping-pongs power meter `phase` cleanly between 0.0 and 1.0 while holding Shoot.
static func step_ball_aim_sweep(phase: float, sweep_dir: float, delta: float) -> Dictionary:
	var dir: float = 1.0 if sweep_dir >= 0.0 else -1.0
	var next_p: float = phase + dir * BALL_POWER_SWEEP_SPEED * maxf(0.0, delta)
	if next_p >= 1.0:
		next_p = 1.0 - (next_p - 1.0)
		dir = -1.0
	elif next_p <= 0.0:
		next_p = -next_p
		dir = 1.0
	next_p = clampf(next_p, 0.0, 1.0)
	return {"phase": next_p, "sweep_dir": dir}


## Returns the natural upward release angle (degrees) for shooting from `origin`
## toward `target_rim`: 63 deg across most of the court, naturally tilting steeper
## up to 81 deg when right under the rim so close layups clear the rim cleanly.
static func compute_launch_angle_deg(origin: Vector2, target_rim: Vector2) -> float:
	var abs_dx: float = absf(target_rim.x - origin.x)
	var t: float = clampf((BALL_ANGLE_STEEPEN_DIST - abs_dx) / 460.0, 0.0, 1.0)
	return lerpf(BALL_ANGLE_FAR_DEG, BALL_ANGLE_CLOSE_DEG, t)


## Returns the unit launch direction vector pointing along the short launch arrow.
static func compute_launch_direction(origin: Vector2, target_rim: Vector2) -> Vector2:
	var dir_x: float = 1.0 if (target_rim.x >= origin.x) else -1.0
	var rad: float = deg_to_rad(compute_launch_angle_deg(origin, target_rim))
	return Vector2(cos(rad) * dir_x, -sin(rad)).normalized()


## True power-charge shot velocity: launches strictly along the short launch arrow
## at raw physical speed `lerpf(BALL_POWER_MIN_SPEED, BALL_POWER_MAX_SPEED, power)`
## with NO auto-scaling to the hoop! Closer shots need less power & charge faster.
static func compute_shot_velocity(origin: Vector2, target_rim: Vector2, power: float) -> Vector2:
	var p: float = clampf(power, 0.0, 1.0)
	var speed: float = lerpf(BALL_POWER_MIN_SPEED, BALL_POWER_MAX_SPEED, p)
	return compute_launch_direction(origin, target_rim) * speed


## Analytical power value in [0.0, 1.0] that lands dead-center in `target_rim` from
## `origin` under true ballistic physics (used by AI bots & automated tests — never
## drawn as a cheat marker on the player's HUD!).
static func ideal_power_for_shot(origin: Vector2, target_rim: Vector2) -> float:
	var d: float = maxf(60.0, absf(target_rim.x - origin.x))
	var h: float = origin.y - target_rim.y
	var rad: float = deg_to_rad(compute_launch_angle_deg(origin, target_rim))
	var cos_a: float = cos(rad)
	var denom: float = 2.0 * cos_a * cos_a * (d * tan(rad) - h)
	if denom <= 10.0:
		return 0.5
	var v: float = sqrt((BALL_GRAVITY * d * d) / denom)
	return clampf((v - BALL_POWER_MIN_SPEED) / (BALL_POWER_MAX_SPEED - BALL_POWER_MIN_SPEED), 0.0, 1.0)


## Preset grounded 2D 3PT Hot Zone boxes spanning left, mid, and right court spots.
## Every box rests on the floor (y = GROUND_Y - HOT_ZONE_HEIGHT .. GROUND_Y) and extends
## up through jump height so both grounded and jump shots inside the zone count!
static func get_hot_zone_rects() -> Array[Rect2]:
	var top_y: float = GROUND_Y - HOT_ZONE_HEIGHT
	return [
		Rect2(360.0 - HOT_ZONE_WIDTH * 0.5, top_y, HOT_ZONE_WIDTH, HOT_ZONE_HEIGHT),
		Rect2(590.0 - HOT_ZONE_WIDTH * 0.5, top_y, HOT_ZONE_WIDTH, HOT_ZONE_HEIGHT),
		Rect2(830.0 - HOT_ZONE_WIDTH * 0.5, top_y, HOT_ZONE_WIDTH, HOT_ZONE_HEIGHT),
		Rect2(1090.0 - HOT_ZONE_WIDTH * 0.5, top_y, HOT_ZONE_WIDTH, HOT_ZONE_HEIGHT),
		Rect2(1330.0 - HOT_ZONE_WIDTH * 0.5, top_y, HOT_ZONE_WIDTH, HOT_ZONE_HEIGHT),
		Rect2(1560.0 - HOT_ZONE_WIDTH * 0.5, top_y, HOT_ZONE_WIDTH, HOT_ZONE_HEIGHT),
	]


## Picks a new Hot Zone index distinct from `previous_idx` between points.
static func pick_hot_zone_index(rng: RandomNumberGenerator, previous_idx: int = -1) -> int:
	var count: int = get_hot_zone_rects().size()
	if count <= 1:
		return 0
	if rng == null:
		return (previous_idx + 1) % count
	var idx: int = rng.randi_range(0, count - 1)
	if idx == previous_idx:
		idx = (idx + rng.randi_range(1, count - 1)) % count
	return idx


## Returns the 2D 3PT Hot Zone Rect2 for `zone_idx`.
static func get_hot_zone_rect(zone_idx: int = 0) -> Rect2:
	var rects: Array[Rect2] = get_hot_zone_rects()
	var clamped: int = clampi(zone_idx, 0, rects.size() - 1)
	return rects[clamped]


## Returns the fraction in [0.0, 1.0] of `body_rect`'s 2D area overlapping Hot Zone `zone_idx`.
static func body_overlap_ratio_in_hot_zone(body_rect: Rect2, zone_idx: int = 0) -> float:
	var body_area: float = maxf(0.0, body_rect.size.x) * maxf(0.0, body_rect.size.y)
	if body_area <= 0.0001:
		return 0.0
	var inter: Rect2 = body_rect.intersection(get_hot_zone_rect(zone_idx))
	var inter_area: float = maxf(0.0, inter.size.x) * maxf(0.0, inter.size.y)
	return clampf(inter_area / body_area, 0.0, 1.0)


## Returns true when at least 60% of the pod's 2D body area overlaps Hot Zone `zone_idx`.
static func is_body_in_hot_zone(body_rect: Rect2, zone_idx: int = 0) -> bool:
	return body_overlap_ratio_in_hot_zone(body_rect, zone_idx) >= HOT_ZONE_MIN_BODY_OVERLAP


## Returns true if a defender at `defender_pos` is allowed to lunge-steal the ball
## away from a ball-carrier at `victim_pos` facing `victim_facing` (+1 right / -1 left).
## Lunging from behind is strictly disallowed — the defender must either be clearly
## in front of the carrier OR jumping on top of them (not behind their back)!
static func can_steal_from_carrier(
	defender_pos: Vector2,
	victim_pos: Vector2,
	victim_facing: int,
) -> bool:
	var f: float = 1.0 if victim_facing >= 0 else -1.0
	var rel_x: float = (defender_pos.x - victim_pos.x) * f
	var in_front: bool = rel_x >= FRONT_STEAL_MARGIN_X
	var on_top: bool = (defender_pos.y <= (victim_pos.y - TOP_STEAL_CLEARANCE_Y)) and (rel_x >= TOP_STEAL_MIN_X)
	return in_front or on_top


## Steps a free-flying basketball by `delta` seconds using 2 sub-steps for crisp
## rim/backboard/floor bounces and exact downward hoop-crossing detection.
## Returns:
##   { "pos": Vector2, "vel": Vector2, "scored_hoop": int (-1 left, +1 right, 0 none),
##     "bounced_floor": bool, "bounced_rim": bool }
static func step_ball_physics(pos: Vector2, vel: Vector2, delta: float) -> Dictionary:
	var dt_total: float = clampf(delta, 0.0, 0.05)
	var substeps: int = 2
	var dt: float = dt_total / float(substeps)
	var p: Vector2 = pos
	var v: Vector2 = vel
	var scored_hoop: int = 0
	var bounced_floor: bool = false
	var bounced_rim: bool = false

	var rim_posts: Array[Vector2] = [
		Vector2(LEFT_RIM_CENTER.x - RIM_HALF_WIDTH, LEFT_RIM_CENTER.y),
		Vector2(LEFT_RIM_CENTER.x + RIM_HALF_WIDTH, LEFT_RIM_CENTER.y),
		Vector2(RIGHT_RIM_CENTER.x - RIM_HALF_WIDTH, RIGHT_RIM_CENTER.y),
		Vector2(RIGHT_RIM_CENTER.x + RIM_HALF_WIDTH, RIGHT_RIM_CENTER.y),
	]

	for _s: int in range(substeps):
		var prev_p: Vector2 = p
		v.y += BALL_GRAVITY * dt
		if v.length() > BALL_MAX_SPEED:
			v = v.normalized() * BALL_MAX_SPEED
		p += v * dt

		# Ceiling & side walls
		if p.y < COURT_TOP_Y + BALL_RADIUS:
			p.y = COURT_TOP_Y + BALL_RADIUS
			if v.y < 0.0:
				v.y = -v.y * BALL_WALL_BOUNCE
		if p.x < COURT_LEFT_X + BALL_RADIUS:
			p.x = COURT_LEFT_X + BALL_RADIUS
			if v.x < 0.0:
				v.x = -v.x * BALL_WALL_BOUNCE
		elif p.x > COURT_RIGHT_X - BALL_RADIUS:
			p.x = COURT_RIGHT_X - BALL_RADIUS
			if v.x > 0.0:
				v.x = -v.x * BALL_WALL_BOUNCE

		# Hardwood floor bounce
		if p.y >= GROUND_Y - BALL_RADIUS:
			p.y = GROUND_Y - BALL_RADIUS
			if v.y > 120.0:
				v.y = -v.y * BALL_FLOOR_BOUNCE
				bounced_floor = true
			elif v.y > 0.0:
				v.y = 0.0
			v.x *= BALL_FLOOR_FRICTION

		# Backboard collisions (solid AABBs so real bank shots work!)
		for bb: Rect2 in [LEFT_BACKBOARD, RIGHT_BACKBOARD]:
			var res_bb: Dictionary = _resolve_circle_rect(p, v, BALL_RADIUS, bb, BALL_BACKBOARD_BOUNCE)
			if bool(res_bb["hit"]):
				p = res_bb["pos"] as Vector2
				v = res_bb["vel"] as Vector2
				bounced_rim = true

		# Rim edge post collisions (realistic clangs & lucky rim bounces!)
		for post: Vector2 in rim_posts:
			var diff: Vector2 = p - post
			var dist: float = diff.length()
			var min_d: float = BALL_RADIUS + RIM_POST_RADIUS
			if dist < min_d and dist > 0.0001:
				var n: Vector2 = diff / dist
				p = post + n * min_d
				var vn: float = v.dot(n)
				if vn < 0.0:
					v -= (1.0 + BALL_RIM_BOUNCE) * vn * n
					bounced_rim = true

		# Downward hoop crossing check
		if scored_hoop == 0 and v.y > 0.0:
			if _crossed_rim_downward(prev_p, p, LEFT_RIM_CENTER):
				scored_hoop = -1
			elif _crossed_rim_downward(prev_p, p, RIGHT_RIM_CENTER):
				scored_hoop = 1

	return {
		"pos": p,
		"vel": v,
		"scored_hoop": scored_hoop,
		"bounced_floor": bounced_floor,
		"bounced_rim": bounced_rim,
	}


static func _crossed_rim_downward(prev_p: Vector2, next_p: Vector2, rim: Vector2) -> bool:
	if prev_p.y > rim.y or next_p.y <= rim.y:
		return false
	var dy: float = next_p.y - prev_p.y
	if dy <= 0.0001:
		return false
	var t: float = (rim.y - prev_p.y) / dy
	var cross_x: float = lerpf(prev_p.x, next_p.x, clampf(t, 0.0, 1.0))
	var inner_half: float = RIM_HALF_WIDTH - 4.0
	return absf(cross_x - rim.x) <= inner_half


static func _resolve_circle_rect(
	c: Vector2,
	v: Vector2,
	radius: float,
	rect: Rect2,
	restitution: float,
) -> Dictionary:
	var closest: Vector2 = Vector2(
		clampf(c.x, rect.position.x, rect.end.x),
		clampf(c.y, rect.position.y, rect.end.y),
	)
	var diff: Vector2 = c - closest
	var dist2: float = diff.length_squared()
	if dist2 >= radius * radius:
		return {"hit": false, "pos": c, "vel": v}

	var next_c: Vector2 = c
	var next_v: Vector2 = v
	var n: Vector2
	if dist2 > 0.0001:
		var dist: float = sqrt(dist2)
		n = diff / dist
		next_c = closest + n * radius
	else:
		# Center inside rect: push out along nearest edge
		var dl: float = absf(c.x - rect.position.x)
		var dr: float = absf(rect.end.x - c.x)
		var dt_y: float = absf(c.y - rect.position.y)
		var db: float = absf(rect.end.y - c.y)
		var m: float = minf(minf(dl, dr), minf(dt_y, db))
		if m == dl:
			n = Vector2.LEFT
			next_c.x = rect.position.x - radius
		elif m == dr:
			n = Vector2.RIGHT
			next_c.x = rect.end.x + radius
		elif m == dt_y:
			n = Vector2.UP
			next_c.y = rect.position.y - radius
		else:
			n = Vector2.DOWN
			next_c.y = rect.end.y + radius

	var vn: float = next_v.dot(n)
	if vn < 0.0:
		next_v -= (1.0 + restitution) * vn * n
	return {"hit": true, "pos": next_c, "vel": next_v}


## Symmetric starting positions on the flat court (spaced cleanly > POD_COLLISION_WIDTH).
static func get_court_spawn_positions(left_count: int, right_count: int) -> Dictionary:
	var left_pos: Array[Vector2] = []
	var right_pos: Array[Vector2] = []
	if left_count <= 1:
		left_pos.append(Vector2(540.0, GROUND_Y))
	else:
		left_pos.append(Vector2(380.0, GROUND_Y))
		left_pos.append(Vector2(660.0, GROUND_Y))

	if right_count <= 1:
		right_pos.append(Vector2(1380.0, GROUND_Y))
	else:
		right_pos.append(Vector2(1260.0, GROUND_Y))
		right_pos.append(Vector2(1540.0, GROUND_Y))

	return {"left": left_pos, "right": right_pos}


## Computes a straight-vertical tip-off toss right at center court (vx = 0.0) with
## varied vertical height after each point so it stays completely fair and centered.
## When `varied` is false (Ready Check preview), holds the ball steady at center court.
static func compute_tipoff_toss(rng: RandomNumberGenerator, varied: bool = true) -> Dictionary:
	if not varied or rng == null:
		return {
			"pos": Vector2(CENTER_X, 470.0),
			"vel": Vector2.ZERO,
		}
	var toss_vy: float = rng.randf_range(TIPOFF_TOSS_MAX_VEL_Y, TIPOFF_TOSS_MIN_VEL_Y)
	return {
		"pos": TIPOFF_LAUNCH_POS,
		"vel": Vector2(0.0, toss_vy),
	}


# ---------------------------------------------------------------------------
# Tournament Team Formation, Full Round Robin & Seeded Knockout Bracket
# ---------------------------------------------------------------------------

## Groups active full pods into tournament teams for "1v1" (1 pod/team) or
## "2v2" (pairs of 2 pods/team; if an odd pod remains in 2v2, it forms a solo
## challenger team so nobody who joined a full pod is left out).
static func build_teams(
	pod_ids: Array[int],
	mode: String,
	pod_hats: Dictionary = {},
) -> Array[Dictionary]:
	var sorted_pods: Array[int] = pod_ids.duplicate()
	sorted_pods.sort()
	var teams: Array[Dictionary] = []

	if mode == MODE_2V2:
		var idx: int = 0
		var team_num: int = 0
		while idx < sorted_pods.size():
			var group: Array[int] = [sorted_pods[idx]]
			if idx + 1 < sorted_pods.size():
				group.append(sorted_pods[idx + 1])
			var name_parts: PackedStringArray = PackedStringArray()
			var hats: Array[String] = []
			for pid: int in group:
				name_parts.append("P%d" % pid)
				hats.append(String(pod_hats.get(pid, "")))
			teams.append({
				"team_id": team_num,
				"pod_ids": group,
				"hats": hats,
				"name": " & ".join(name_parts) if group.size() > 1 else "Pod %d (Solo)" % group[0],
				"short_name": "+".join(name_parts),
			})
			team_num += 1
			idx += 2
	else:
		for i: int in range(sorted_pods.size()):
			var pid: int = sorted_pods[i]
			var hat_id: String = String(pod_hats.get(pid, ""))
			teams.append({
				"team_id": i,
				"pod_ids": [pid],
				"hats": [hat_id],
				"name": "Pod %d" % pid,
				"short_name": "P%d" % pid,
			})

	return teams


## Generates a complete Full Round Robin schedule using the Berger circle method.
## Every distinct pair of teams plays EXACTLY ONCE, and all matches within each
## round happen simultaneously!
## Returns Array of Dictionaries:
##   { "round_num": int (1-based), "matches": Array[{ "left_team": int, "right_team": int }], "bye_team": int (-1 if none) }
static func generate_round_robin_rounds(team_count: int) -> Array[Dictionary]:
	var n: int = team_count
	if n < 2:
		return []

	var has_bye: bool = (n % 2) == 1
	var slots: Array[int] = []
	for i: int in range(n):
		slots.append(i)
	if has_bye:
		slots.append(-1)

	var m: int = slots.size()
	var total_rounds: int = m - 1
	@warning_ignore("integer_division")
	var half: int = m / 2
	var rounds: Array[Dictionary] = []

	for r: int in range(total_rounds):
		var matches: Array[Dictionary] = []
		var bye_team: int = -1
		for k: int in range(half):
			var t_a: int = slots[k]
			var t_b: int = slots[m - 1 - k]
			if t_a == -1:
				bye_team = t_b
			elif t_b == -1:
				bye_team = t_a
			else:
				# Alternate home/left side across rounds for fair hoop-side variety.
				if (r + k) % 2 == 0:
					matches.append({"left_team": t_a, "right_team": t_b})
				else:
					matches.append({"left_team": t_b, "right_team": t_a})

		rounds.append({
			"round_num": r + 1,
			"matches": matches,
			"bye_team": bye_team,
		})

		# Rotate slots[1..m-1] clockwise while holding slots[0] fixed.
		var last: int = slots[m - 1]
		for idx: int in range(m - 1, 1, -1):
			slots[idx] = slots[idx - 1]
		slots[1] = last

	return rounds


## Initializes a fresh Round Robin statistics table keyed by `team_id`.
static func create_empty_rr_stats(team_count: int) -> Dictionary:
	var stats: Dictionary = {}
	for tid: int in range(team_count):
		stats[tid] = {
			"wins": 0,
			"losses": 0,
			"points_for": 0,
			"points_against": 0,
		}
	return stats


## Records one completed match into `stats` (mutates and returns `stats`).
static func record_rr_match(
	stats: Dictionary,
	left_team: int,
	right_team: int,
	left_score: int,
	right_score: int,
	winner_team: int,
) -> Dictionary:
	var sl: Dictionary = stats.get(left_team, {"wins": 0, "losses": 0, "points_for": 0, "points_against": 0}) as Dictionary
	var sr: Dictionary = stats.get(right_team, {"wins": 0, "losses": 0, "points_for": 0, "points_against": 0}) as Dictionary
	sl["points_for"] = int(sl["points_for"]) + left_score
	sl["points_against"] = int(sl["points_against"]) + right_score
	sr["points_for"] = int(sr["points_for"]) + right_score
	sr["points_against"] = int(sr["points_against"]) + left_score
	if winner_team == left_team:
		sl["wins"] = int(sl["wins"]) + 1
		sr["losses"] = int(sr["losses"]) + 1
	else:
		sr["wins"] = int(sr["wins"]) + 1
		sl["losses"] = int(sl["losses"]) + 1
	stats[left_team] = sl
	stats[right_team] = sr
	return stats


## Ranks team IDs from Round Robin standings:
##   1. Wins (descending)
##   2. Point differential (points_for - points_against, descending)
##   3. Points scored (points_for, descending)
##   4. Team ID (ascending, deterministic tie-break)
static func rank_round_robin_standings(team_ids: Array[int], stats: Dictionary) -> Array[int]:
	var out: Array[int] = team_ids.duplicate()
	out.sort_custom(func(a: int, b: int) -> bool:
		var sa: Dictionary = stats.get(a, {}) as Dictionary
		var sb: Dictionary = stats.get(b, {}) as Dictionary
		var wa: int = int(sa.get("wins", 0))
		var wb: int = int(sb.get("wins", 0))
		if wa != wb:
			return wa > wb
		var da: int = int(sa.get("points_for", 0)) - int(sa.get("points_against", 0))
		var db: int = int(sb.get("points_for", 0)) - int(sb.get("points_against", 0))
		if da != db:
			return da > db
		var pfa: int = int(sa.get("points_for", 0))
		var pfb: int = int(sb.get("points_for", 0))
		if pfa != pfb:
			return pfa > pfb
		return a < b
	)
	return out


## Returns the standard bracket slot order for size 2, 4, or 8 so #1 and #2 seeds
## are placed on opposite halves and can only meet in the Championship Final.
static func _bracket_seed_order(bracket_size: int) -> Array[int]:
	if bracket_size <= 2:
		return [0, 1]
	if bracket_size <= 4:
		return [0, 3, 1, 2]
	return [0, 7, 3, 4, 1, 6, 2, 5]


static func knockout_round_label(slot_count: int) -> String:
	if slot_count <= 2:
		return "CHAMPIONSHIP FINAL"
	if slot_count <= 4:
		return "SEMIFINALS"
	return "QUARTERFINALS"


## Builds the initial seeded Knockout Bracket from `seeded_team_ids` (best seed first).
## Top seeds automatically receive Round 1 BYEs when team count is not a power of 2
## (e.g., 3, 5, 6, or 7 teams). All playable matches in the current bracket round
## run simultaneously!
static func build_initial_knockout_state(seeded_team_ids: Array[int]) -> Dictionary:
	var n: int = seeded_team_ids.size()
	if n < 2:
		return {
			"done": true,
			"champion": seeded_team_ids[0] if n == 1 else -1,
			"round_index": 0,
			"round_name": "CHAMPIONSHIP FINAL",
			"slots": seeded_team_ids.duplicate(),
			"matches": [],
			"bye_teams": [],
			"eliminated_round": {},
			"history": [],
		}

	var b_size: int = 2
	while b_size < n:
		b_size *= 2

	var seed_order: Array[int] = _bracket_seed_order(b_size)
	var slots: Array[int] = []
	for s_idx: int in seed_order:
		if s_idx < n:
			slots.append(seeded_team_ids[s_idx])
		else:
			slots.append(-1)

	return _build_knockout_round_from_slots(slots, 1, {}, [])


## Advances the Knockout Bracket once all active matches in the current round finish.
## `match_winners`: match_index (int, index in `state["matches"]`) -> winning team_id (int)
static func advance_knockout_state(state: Dictionary, match_winners: Dictionary) -> Dictionary:
	var slots: Array[int] = []
	slots.assign(state["slots"] as Array)
	var matches: Array = state["matches"] as Array
	var elim_round: Dictionary = (state["eliminated_round"] as Dictionary).duplicate()
	var history: Array = (state["history"] as Array).duplicate(true)
	var r_idx: int = int(state["round_index"])

	# Map pair_idx -> winner_team_id from active matches
	var pair_winner: Dictionary = {}
	var round_log: Array[Dictionary] = []
	for m_idx: int in range(matches.size()):
		var m: Dictionary = matches[m_idx] as Dictionary
		var p_idx: int = int(m["pair_idx"])
		var lt: int = int(m["left_team"])
		var rt: int = int(m["right_team"])
		var win_t: int = int(match_winners.get(m_idx, lt))
		if win_t != lt and win_t != rt:
			win_t = lt
		var lose_t: int = rt if win_t == lt else lt
		pair_winner[p_idx] = win_t
		elim_round[lose_t] = r_idx
		round_log.append({
			"left_team": lt,
			"right_team": rt,
			"winner": win_t,
		})

	history.append({
		"round_name": String(state["round_name"]),
		"matches": round_log,
	})

	var next_slots: Array[int] = []
	@warning_ignore("integer_division")
	var pair_count: int = slots.size() / 2
	for p_idx: int in range(pair_count):
		var a: int = slots[p_idx * 2]
		var b: int = slots[p_idx * 2 + 1]
		if a >= 0 and b >= 0:
			next_slots.append(int(pair_winner.get(p_idx, a)))
		elif a >= 0:
			next_slots.append(a)
		elif b >= 0:
			next_slots.append(b)
		else:
			next_slots.append(-1)

	if next_slots.size() <= 1:
		return {
			"done": true,
			"champion": next_slots[0] if not next_slots.is_empty() else -1,
			"round_index": r_idx,
			"round_name": "CHAMPION",
			"slots": next_slots,
			"matches": [],
			"bye_teams": [],
			"eliminated_round": elim_round,
			"history": history,
		}

	return _build_knockout_round_from_slots(next_slots, r_idx + 1, elim_round, history)


static func _build_knockout_round_from_slots(
	slots: Array[int],
	round_index: int,
	elim_round: Dictionary,
	history: Array,
) -> Dictionary:
	var matches: Array[Dictionary] = []
	var bye_teams: Array[int] = []
	@warning_ignore("integer_division")
	var pair_count: int = slots.size() / 2
	for p_idx: int in range(pair_count):
		var a: int = slots[p_idx * 2]
		var b: int = slots[p_idx * 2 + 1]
		if a >= 0 and b >= 0:
			matches.append({
				"pair_idx": p_idx,
				"left_team": a,
				"right_team": b,
			})
		elif a >= 0:
			bye_teams.append(a)
		elif b >= 0:
			bye_teams.append(b)

	return {
		"done": false,
		"champion": -1,
		"round_index": round_index,
		"round_name": knockout_round_label(slots.size()),
		"slots": slots,
		"matches": matches,
		"bye_teams": bye_teams,
		"eliminated_round": elim_round,
		"history": history,
	}


## Builds final MinigameResults from the completed Basketball tournament.
## Ranking order:
##   1. Tournament Champion (1st)
##   2. Championship Finalist (2nd)
##   3. Later knockout elimination rounds ahead of earlier rounds
##   4. Within the same elimination round: Round Robin wins -> point diff -> points for
##      (exact RR ties within the same elimination round share placement!).
static func build_tournament_results(
	teams: Array[Dictionary],
	pod_pids: Dictionary,
	rr_stats: Dictionary,
	champion_team_id: int,
	eliminated_round: Dictionary,
	mode: String,
	pod_hats: Dictionary = {},
) -> MinigameResults:
	var team_ids: Array[int] = []
	var team_by_id: Dictionary = {}
	for t: Dictionary in teams:
		var tid: int = int(t["team_id"])
		team_ids.append(tid)
		team_by_id[tid] = t

	team_ids.sort_custom(func(a: int, b: int) -> bool:
		var ka: int = 999 if a == champion_team_id else int(eliminated_round.get(a, 0))
		var kb: int = 999 if b == champion_team_id else int(eliminated_round.get(b, 0))
		if ka != kb:
			return ka > kb
		var sa: Dictionary = rr_stats.get(a, {}) as Dictionary
		var sb: Dictionary = rr_stats.get(b, {}) as Dictionary
		var wa: int = int(sa.get("wins", 0))
		var wb: int = int(sb.get("wins", 0))
		if wa != wb:
			return wa > wb
		var da: int = int(sa.get("points_for", 0)) - int(sa.get("points_against", 0))
		var db: int = int(sb.get("points_for", 0)) - int(sb.get("points_against", 0))
		if da != db:
			return da > db
		var pfa: int = int(sa.get("points_for", 0))
		var pfb: int = int(sb.get("points_for", 0))
		if pfa != pfb:
			return pfa > pfb
		return a < b
	)

	var ranked_groups: Array = []
	var prev_key: Array[int] = []
	var current_rank: int = 1

	for i: int in range(team_ids.size()):
		var tid: int = team_ids[i]
		var st: Dictionary = rr_stats.get(tid, {}) as Dictionary
		var ko_score: int = 999 if tid == champion_team_id else int(eliminated_round.get(tid, 0))
		var wins: int = int(st.get("wins", 0))
		var diff: int = int(st.get("points_for", 0)) - int(st.get("points_against", 0))
		var pf: int = int(st.get("points_for", 0))
		var key: Array[int] = [ko_score, wins, diff, pf]

		if i == 0:
			current_rank = 1
			prev_key = key
		elif key != prev_key:
			current_rank = i + 1
			prev_key = key

		var team_dict: Dictionary = team_by_id[tid] as Dictionary
		var t_pods: Array = team_dict["pod_ids"] as Array
		var pids: Array[int] = []
		for pod_var: Variant in t_pods:
			var p_arr: Array = pod_pids.get(int(pod_var), []) as Array
			for pid_v: Variant in p_arr:
				pids.append(int(pid_v))

		ranked_groups.append({
			"rank": current_rank,
			"pids": pids,
		})

	var results: MinigameResults = MinigameResults.from_team_groups(ranked_groups)
	for tid: int in team_ids:
		var team_dict: Dictionary = team_by_id[tid] as Dictionary
		var t_name: String = String(team_dict["name"])
		var st: Dictionary = rr_stats.get(tid, {}) as Dictionary
		var w: int = int(st.get("wins", 0))
		var l: int = int(st.get("losses", 0))
		var badge: String = "CHAMPION" if tid == champion_team_id else ("RR %d-%d" % [w, l])
		var t_pods: Array = team_dict["pod_ids"] as Array
		for pod_var: Variant in t_pods:
			var p_arr: Array = pod_pids.get(int(pod_var), []) as Array
			for pid_v: Variant in p_arr:
				results.detail_text[int(pid_v)] = "%s · %s" % [t_name, badge]

	var mode_tag: String = "2v2" if mode == MODE_2V2 else "1v1"
	if team_by_id.has(champion_team_id):
		var champ: Dictionary = team_by_id[champion_team_id] as Dictionary
		var champ_name: String = String(champ["name"])
		var c_pods: Array = champ["pod_ids"] as Array
		var hat_suffix: String = ""
		if c_pods.size() == 1:
			var hid: String = String(pod_hats.get(int(c_pods[0]), ""))
			if hid != "" and Players != null:
				hat_suffix = " (%s)" % Players.get_hat_display_name(hid)
		results.summary = "%s%s wins the %s Basketball Tournament!" % [champ_name, hat_suffix, mode_tag]
	else:
		results.summary = "%s Basketball Tournament Complete!" % mode_tag

	return results
