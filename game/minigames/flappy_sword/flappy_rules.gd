class_name FlappyRules
extends RefCounted
## Pure rules, layout math, jetpack physics, deterministic course generation,
## and course-distance ranking for Flappy Sword Flying (Story #5 — G10).
##
## Locked-in Artistic Director design:
##   - Dedicated top scenery strip (~15.5% height) where the giant monster peeks,
##     roars, and stays onscreen during Act 2 pouring purple Qi into the maze.
##   - 2 bordered tiers (Top & Bottom) for 2-8 pods; 1 bordered tier when only 1 pod joins.
##   - Identical deterministic wall generation across both tiers.
##   - Pod-grouped X columns in the left ~30% of each tier with randomized pod order
##     within each half and per-seat micro-stagger so no two players share an X.
##   - Jetpack hold-to-rise physics + elimination on wall hit.
##   - Ranked strictly by course distance (`scroll_x + player_x`, never wall-clock time);
##     all survivors who reach the Chinese Lion Dance Vehicle Cache tie for 1st and set
##     `results.stage_cleared = true` for Story Mode gating.

const SCREEN_SIZE: Vector2 = Vector2(1920.0, 1080.0)
const TOP_SCENERY_RECT: Rect2 = Rect2(0.0, 0.0, 1920.0, 168.0)
const SINGLE_TIER_RECT: Rect2 = Rect2(20.0, 176.0, 1880.0, 884.0)
const TOP_TIER_RECT: Rect2 = Rect2(20.0, 176.0, 1880.0, 434.0)
const BOTTOM_TIER_RECT: Rect2 = Rect2(20.0, 626.0, 1880.0, 434.0)

## Horizontal pod-column placement inside each 1880-wide tier (keeps >= 1300 px lookahead!)
const POD_ZONE_LEFT_X: float = 135.0
const POD_ZONE_RIGHT_X: float = 535.0
const SEAT_MICRO_STAGGER_X: float = 18.0

## Jetpack physics in normalized tier Y coordinates (0.0 = top border, 1.0 = bottom border).
## Using normalized Y ensures 1-tier and 2-tier modes feel 100% identical.
const GRAVITY_NORM: float = 2.15
const THRUST_ACCEL_NORM: float = 4.55
const MAX_RISE_SPEED_NORM: float = -0.92
const MAX_FALL_SPEED_NORM: float = 0.96
const MIN_Y_NORM: float = 0.06
const MAX_Y_NORM: float = 0.94

## Forgiving center hitbox around the rider on their flying sword.
const PLAYER_HIT_RADIUS_NORM: float = 0.036
const PLAYER_HIT_HALF_W: float = 16.0

## Course pacing & two-act geometry (world X units, same for both tiers).
## Default full round is ~60s total (~30s first half + ~30s second half + open finish clearing).
const ACT1_SPEED: float = 340.0
const ACT2_SPEED: float = 415.0
const WALL_WIDTH: float = 76.0
const FIRST_WALL_WORLD_X: float = 1520.0
const ACT1_WALL_COUNT: int = 17
const ACT2_WALL_COUNT: int = 19
const PRACTICE_ACT1_WALL_COUNT: int = 6
const PRACTICE_ACT2_WALL_COUNT: int = 6
const ACT1_WALL_SPACING: float = 560.0
const ROAR_CORRIDOR_LEN: float = 1080.0
const ACT2_WALL_SPACING: float = 510.0
## Long open clearing with zero walls after the final wall before reaching the finish,
## plus extra rightward offset so the Lion Dance Vehicle Cache scrolls in on the right!
const FINISH_CLEARING_LEN: float = 2150.0
const CACHE_OFFSET_BEYOND_FINISH: float = 620.0

## Progressive gap sizing across the full course: starts at 2x the minimum gap (0.80)
## and progressively narrows down to the tightest gap (0.40) on the final wall.
const GAP_MIN_NORM: float = 0.40
const GAP_MAX_NORM: float = GAP_MIN_NORM * 2.0
const GAP_CENTER_MIN_NORM: float = 0.23
const GAP_CENTER_MAX_NORM: float = 0.77
const ACT1_MAX_STEP_NORM: float = 0.28
const ACT2_MAX_STEP_NORM: float = 0.33

const START_Y_OFFSETS_NORM: Array[float] = [0.41, 0.47, 0.53, 0.59]


class WallSpec extends RefCounted:
	var index: int = 0
	var world_x: float = 0.0
	var width: float = WALL_WIDTH
	var gap_center_norm: float = 0.5
	var gap_height_norm: float = 0.56
	var is_act2_qi: bool = false

	func gap_top_norm() -> float:
		return clampf(gap_center_norm - gap_height_norm * 0.5, 0.02, 0.94)

	func gap_bottom_norm() -> float:
		return clampf(gap_center_norm + gap_height_norm * 0.5, 0.06, 0.98)


class CourseData extends RefCounted:
	var course_seed: int = 0
	var is_practice: bool = false
	var walls: Array[WallSpec] = []
	var act1_count: int = 0
	var act2_count: int = 0
	var peek_start_x: float = 0.0
	var roar_start_x: float = 0.0
	var act2_start_x: float = 0.0
	var finish_world_x: float = 0.0
	var cache_world_x: float = 0.0


## Returns the bordered tier Rect2 list (1 tier for 1 pod, 2 stacked tiers for 2+ pods).
static func get_tier_rects(pod_count: int) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if pod_count <= 1:
		out.append(SINGLE_TIER_RECT)
	else:
		out.append(TOP_TIER_RECT)
		out.append(BOTTOM_TIER_RECT)
	return out


## Advances one physics step of jetpack hold-to-rise motion in normalized tier Y.
static func step_jetpack_y(y_norm: float, vy_norm: float, is_held: bool, delta: float) -> Dictionary:
	var accel: float = GRAVITY_NORM - (THRUST_ACCEL_NORM if is_held else 0.0)
	var next_vy: float = clampf(vy_norm + accel * delta, MAX_RISE_SPEED_NORM, MAX_FALL_SPEED_NORM)
	var next_y: float = y_norm + next_vy * delta
	if next_y < MIN_Y_NORM:
		next_y = MIN_Y_NORM
		if next_vy < 0.0:
			next_vy = 0.0
	elif next_y > MAX_Y_NORM:
		next_y = MAX_Y_NORM
		if next_vy > 0.0:
			next_vy = 0.0
	return {
		"y_norm": next_y,
		"vy_norm": next_vy,
	}


## Returns true if a player at `(player_x, y_norm)` collides with the solid upper or
## lower segment of a vertical wall centered at `wall_screen_x`.
static func check_wall_collision(
	player_x: float,
	y_norm: float,
	wall_screen_x: float,
	wall_width: float,
	gap_center_norm: float,
	gap_height_norm: float,
) -> bool:
	var half_w: float = wall_width * 0.5
	if player_x + PLAYER_HIT_HALF_W <= wall_screen_x - half_w:
		return false
	if player_x - PLAYER_HIT_HALF_W >= wall_screen_x + half_w:
		return false
	var gap_top: float = clampf(gap_center_norm - gap_height_norm * 0.5, 0.02, 0.94)
	var gap_bottom: float = clampf(gap_center_norm + gap_height_norm * 0.5, 0.06, 0.98)
	return (y_norm - PLAYER_HIT_RADIUS_NORM) < gap_top or (y_norm + PLAYER_HIT_RADIUS_NORM) > gap_bottom


## Computes the X centers for `pod_count_in_tier` pods (1..4) inside the left zone of a tier.
static func compute_pod_column_xs(pod_count_in_tier: int) -> Array[float]:
	var k: int = maxi(1, pod_count_in_tier)
	var out: Array[float] = []
	if k == 1:
		out.append(260.0)
		return out
	if k == 2:
		out.append(185.0)
		out.append(385.0)
		return out
	if k == 3:
		out.append(150.0)
		out.append(325.0)
		out.append(500.0)
		return out
	var step: float = (POD_ZONE_RIGHT_X - POD_ZONE_LEFT_X) / float(k - 1)
	for i: int in range(k):
		out.append(POD_ZONE_LEFT_X + float(i) * step)
	return out


## Splits active players by pod into 1 tier (if 1 pod) or 2 tiers (if 2-8 pods),
## randomizes the order of pods within each half, and assigns non-overlapping X slots.
static func assign_tier_slots(players: Array[Player], rng_seed: int = 0) -> Dictionary:
	var by_pod: Dictionary = {}
	var pod_ids: Array[int] = []
	for p: Player in players:
		if p == null:
			continue
		var key: int = p.pod_id if p.pod_id > 0 else (1000 + p.pid)
		if not by_pod.has(key):
			by_pod[key] = []
			pod_ids.append(key)
		(by_pod[key] as Array).append(p)

	pod_ids.sort()
	for pod_key: int in pod_ids:
		var members: Array = by_pod[pod_key] as Array
		members.sort_custom(func(a: Player, b: Player) -> bool:
			if a.button_index != b.button_index:
				return a.button_index < b.button_index
			return a.pid < b.pid
		)

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if rng_seed != 0:
		rng.seed = rng_seed
	else:
		rng.randomize()

	var tier_rects: Array[Rect2] = get_tier_rects(pod_ids.size())
	var tier_count: int = tier_rects.size()
	var tier_pod_orders: Array = []

	if tier_count == 1:
		var only_half: Array[int] = []
		only_half.assign(pod_ids)
		_shuffle_ints(only_half, rng)
		tier_pod_orders.append(only_half)
	else:
		var top_count: int = ceili(float(pod_ids.size()) * 0.5)
		var top_half: Array[int] = []
		var bot_half: Array[int] = []
		for i: int in range(pod_ids.size()):
			if i < top_count:
				top_half.append(pod_ids[i])
			else:
				bot_half.append(pod_ids[i])
		_shuffle_ints(top_half, rng)
		_shuffle_ints(bot_half, rng)
		tier_pod_orders.append(top_half)
		tier_pod_orders.append(bot_half)

	var slots: Dictionary = {}
	var pod_columns: Array = []   # per tier: Array of { "pod_key", "pod_id", "hat_id", "center_x" }
	for t_idx: int in range(tier_count):
		var half: Array = tier_pod_orders[t_idx] as Array
		var col_xs: Array[float] = compute_pod_column_xs(half.size())
		var t_rect: Rect2 = tier_rects[t_idx]
		var cols_meta: Array[Dictionary] = []

		for c_idx: int in range(half.size()):
			var pod_key: int = int(half[c_idx])
			var members: Array = by_pod[pod_key] as Array
			var center_x: float = col_xs[c_idx]
			var first_p: Player = members[0] as Player
			cols_meta.append({
				"pod_key": pod_key,
				"pod_id": first_p.pod_id,
				"hat_id": first_p.hat_id,
				"center_x": center_x,
			})

			var m_count: int = members.size()
			for s_idx: int in range(m_count):
				var p: Player = members[s_idx] as Player
				var seat_offset: float = (float(s_idx) - float(m_count - 1) * 0.5) * SEAT_MICRO_STAGGER_X
				var px: float = center_x + seat_offset
				var y_idx: int = posmod(s_idx, START_Y_OFFSETS_NORM.size())
				slots[p.pid] = {
					"pid": p.pid,
					"pod_id": p.pod_id,
					"tier_index": t_idx,
					"pod_column_index": c_idx,
					"seat_in_pod": s_idx,
					"pod_center_x": center_x,
					"x": px,
					"start_y_norm": START_Y_OFFSETS_NORM[y_idx],
					"tier_rect": t_rect,
				}
		pod_columns.append(cols_meta)

	return {
		"tier_count": tier_count,
		"tier_rects": tier_rects,
		"tier_pod_orders": tier_pod_orders,
		"pod_columns": pod_columns,
		"slots": slots,
	}


## Generates the deterministic two-act wall course shared identically by both tiers.
static func generate_course(rng_seed: int = 0, is_practice: bool = false) -> CourseData:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var effective_seed: int = rng_seed
	if effective_seed == 0:
		rng.randomize()
		effective_seed = int(rng.randi())
		if effective_seed == 0:
			effective_seed = 10101
	rng.seed = effective_seed

	var data: CourseData = CourseData.new()
	data.course_seed = effective_seed
	data.is_practice = is_practice
	data.act1_count = PRACTICE_ACT1_WALL_COUNT if is_practice else ACT1_WALL_COUNT
	data.act2_count = PRACTICE_ACT2_WALL_COUNT if is_practice else ACT2_WALL_COUNT

	var total_walls: int = data.act1_count + data.act2_count
	var prev_center: float = 0.50
	var cur_x: float = FIRST_WALL_WORLD_X
	var wall_idx: int = 0

	# First half: Normal walls (gap progressively narrows from 3x min -> min across full course)
	for i: int in range(data.act1_count):
		var prog: float = float(wall_idx) / float(maxi(1, total_walls - 1))
		var gap_h: float = lerpf(GAP_MAX_NORM, GAP_MIN_NORM, prog)
		var half_g: float = gap_h * 0.5
		var lo: float = minf(0.50, maxf(GAP_CENTER_MIN_NORM, half_g + 0.04))
		var hi: float = maxf(0.50, minf(GAP_CENTER_MAX_NORM, 1.0 - half_g - 0.04))
		var center: float
		if i == 0:
			center = clampf(0.50 + rng.randf_range(-0.04, 0.04), lo, hi)
		else:
			var step_lo: float = maxf(lo, prev_center - ACT1_MAX_STEP_NORM)
			var step_hi: float = minf(hi, prev_center + ACT1_MAX_STEP_NORM)
			center = rng.randf_range(step_lo, step_hi)
			if hi - lo > 0.16 and absf(center - prev_center) < 0.07:
				var alt: float = prev_center + (0.14 if prev_center < 0.5 else -0.14)
				center = clampf(alt, step_lo, step_hi)

		var spec: WallSpec = WallSpec.new()
		spec.index = wall_idx
		spec.world_x = cur_x
		spec.width = WALL_WIDTH
		spec.gap_center_norm = center
		spec.gap_height_norm = gap_h
		spec.is_act2_qi = false
		data.walls.append(spec)
		prev_center = center
		wall_idx += 1
		if i < data.act1_count - 1:
			cur_x += ACT1_WALL_SPACING

	var last_act1_x: float = cur_x
	# Monster starts peeking ~2 walls before the roar so players notice it ominously!
	var peek_wall_idx: int = maxi(0, data.act1_count - 3)
	data.peek_start_x = maxf(0.0, data.walls[peek_wall_idx].world_x - 620.0)
	# Roar begins as the last normal wall clears the front column, opening a safe corridor.
	data.roar_start_x = maxf(data.peek_start_x + 360.0, last_act1_x - 360.0)

	# Second half: Corrupted purple-Qi walls after the safe roar corridor
	cur_x = last_act1_x + ROAR_CORRIDOR_LEN
	data.act2_start_x = cur_x - 380.0

	for j: int in range(data.act2_count):
		var prog2: float = float(wall_idx) / float(maxi(1, total_walls - 1))
		var gap_h2: float = lerpf(GAP_MAX_NORM, GAP_MIN_NORM, prog2)
		var half_g2: float = gap_h2 * 0.5
		var lo2: float = minf(0.50, maxf(GAP_CENTER_MIN_NORM, half_g2 + 0.04))
		var hi2: float = maxf(0.50, minf(GAP_CENTER_MAX_NORM, 1.0 - half_g2 - 0.04))
		var step_lo2: float = maxf(lo2, prev_center - ACT2_MAX_STEP_NORM)
		var step_hi2: float = minf(hi2, prev_center + ACT2_MAX_STEP_NORM)
		var center2: float = rng.randf_range(step_lo2, step_hi2)
		if hi2 - lo2 > 0.18 and absf(center2 - prev_center) < 0.09:
			var alt2: float = prev_center + (0.18 if prev_center < 0.5 else -0.18)
			center2 = clampf(alt2, step_lo2, step_hi2)

		var spec2: WallSpec = WallSpec.new()
		spec2.index = wall_idx
		spec2.world_x = cur_x
		spec2.width = WALL_WIDTH
		spec2.gap_center_norm = center2
		spec2.gap_height_norm = gap_h2
		spec2.is_act2_qi = true
		data.walls.append(spec2)
		prev_center = center2
		wall_idx += 1
		if j < data.act2_count - 1:
			cur_x += ACT2_WALL_SPACING

	# Open wall-free clearing after the final wall, with the vehicle cache further right
	data.finish_world_x = cur_x + FINISH_CLEARING_LEN
	data.cache_world_x = data.finish_world_x + CACHE_OFFSET_BEYOND_FINISH
	return data


## Returns the active horizontal scroll speed at `world_scroll_x` (smoothly ramps during roar corridor).
static func scroll_speed_at(world_scroll_x: float, course: CourseData) -> float:
	if course == null:
		return ACT1_SPEED
	if world_scroll_x <= course.roar_start_x:
		return ACT1_SPEED
	if world_scroll_x >= course.act2_start_x:
		return ACT2_SPEED
	var span: float = maxf(1.0, course.act2_start_x - course.roar_start_x)
	var t: float = clampf((world_scroll_x - course.roar_start_x) / span, 0.0, 1.0)
	return lerpf(ACT1_SPEED, ACT2_SPEED, t)


## Builds final MinigameResults ranked strictly by course distance traveled.
##   - All finishers who reach the Chinese Lion Dance Vehicle Cache tie for 1st!
##   - Eliminated players rank by rounded course_distance descending (never wall-clock time).
##   - Sets `stage_cleared = (finisher_count > 0)` for Story Mode Stage 5 gating.
static func build_results(
	active_pids: Array[int],
	stats: Dictionary,
	total_walls: int,
	finish_world_x: float,
) -> MinigameResults:
	var results: MinigameResults = MinigameResults.new()
	results.is_team_game = false
	if active_pids.is_empty():
		results.stage_cleared = false
		results.finisher_count = 0
		return results

	var entries: Array[Dictionary] = []
	var finishers: int = 0
	var best_walls: int = 0

	for pid: int in active_pids:
		var st: Dictionary = stats.get(pid, {}) as Dictionary
		var finished: bool = bool(st.get("finished", false))
		var dist: float = float(st.get("course_distance", 0.0))
		var walls_cleared: int = int(st.get("walls_cleared", 0))
		if finished:
			finishers += 1
			dist = maxf(dist, finish_world_x)
			walls_cleared = total_walls
		best_walls = maxi(best_walls, walls_cleared)
		entries.append({
			"pid": pid,
			"finished": finished,
			"sort_dist": roundi(finish_world_x) if finished else roundi(maxf(0.0, dist)),
			"walls_cleared": walls_cleared,
		})

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var fa: bool = bool(a["finished"])
		var fb: bool = bool(b["finished"])
		if fa != fb:
			return fa
		var da: int = int(a["sort_dist"])
		var db: int = int(b["sort_dist"])
		if da != db:
			return da > db
		return int(a["pid"]) < int(b["pid"])
	)

	var current_rank: int = 1
	for i: int in range(entries.size()):
		var e: Dictionary = entries[i]
		if i > 0:
			var prev: Dictionary = entries[i - 1]
			var same_tie: bool = (
				bool(e["finished"]) == bool(prev["finished"])
				and int(e["sort_dist"]) == int(prev["sort_dist"])
			)
			if not same_tie:
				current_rank = i + 1
		var pid: int = int(e["pid"])
		var detail: String
		if bool(e["finished"]):
			detail = "Reached the end!"
		else:
			var pct: int = clampi(roundi((float(e["sort_dist"]) / maxf(1.0, finish_world_x)) * 100.0), 0, 99)
			detail = "%d / %d walls · %d%%" % [int(e["walls_cleared"]), total_walls, pct]
		results.set_placement(pid, current_rank, detail)

	results.finisher_count = finishers
	results.stage_cleared = (finishers > 0)
	if finishers > 0:
		results.summary = "%d cultivator%s reached the end!" % [
			finishers,
			"" if finishers == 1 else "s",
		]
	else:
		results.summary = "No one reached the end! (Best: %d/%d walls)" % [
			best_walls,
			total_walls,
		]
	return results


static func _shuffle_ints(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
