class_name PodPlatformerRules
extends RefCounted
## Pure rules, physics, arena geometry, sword/target math, and scoring helpers
## shared by the 4-player cooperative pod platformer mini-games (Stages 6-9).
##
## All functions are pure and deterministic so automated tests can validate them
## cleanly without requiring a running scene tree.

const ARENA_SIZE: Vector2 = Vector2(1920.0, 1080.0)
const HUD_TOP_HEIGHT: float = 74.0
const ARENA_LEFT_X: float = 44.0
const ARENA_RIGHT_X: float = 1876.0
const ARENA_TOP_Y: float = 84.0
const GROUND_Y: float = 1016.0

## Pod rig geometry (origin is feet-center on the floor/platform).
const POD_WIDTH: float = 176.0
const POD_HALF_W: float = POD_WIDTH * 0.5
const POD_HEIGHT: float = 96.0
const POD_STUNNED_GROUND_HEIGHT: float = 72.0
const POD_COLLISION_WIDTH: float = 152.0
const POD_COLLISION_HEIGHT: float = 92.0
const POD_HEAD_BOUNCE_VEL_Y: float = -460.0
const POD_HEAD_BOUNCE_PUSH_X: float = 190.0
const HEAD_OFFSET_X: float = 64.0
const HEAD_OFFSET_Y: float = -58.0
const SEAT_X_OFFSETS: Array[float] = [-56.0, -18.0, 20.0, 58.0]

## Fixed roles per pod (button_index 0..3).
const ROLE_LEFT: int = 0
const ROLE_RIGHT: int = 1
const ROLE_JUMP: int = 2
const ROLE_SHOOT: int = 3
const ROLE_LABELS: Array[String] = ["◀", "▶", "▲", "⚔"]
const ROLE_NAMES: Array[String] = ["LEFT", "RIGHT", "JUMP", "SHOOT"]

## Platformer movement & jump physics.
## Max full jump height = JUMP_VELOCITY^2 / (2 * GRAVITY) = 850^2 / 3500 = 206.4 px,
## giving a grounded, controllable jump that clears every 150 px platform tier cleanly.
const MOVE_SPEED: float = 250.0
const GROUND_ACCEL: float = 2200.0
const AIR_ACCEL: float = 1550.0
const GRAVITY: float = 1750.0
const JUMP_VELOCITY: float = -850.0
const JUMP_RELEASE_GRAV_MULT: float = 1.25
const MAX_FALL_SPEED: float = 1100.0
const COYOTE_TIME_SEC: float = 0.10
const JUMP_BUFFER_SEC: float = 0.12

## Floating swords, aiming ray, projectile & Qi recharge.
const MAX_SWORDS: int = 3
const SWORD_RECHARGE_SEC: float = 5.0
const SWORD_ORBIT_RX: float = 50.0
const SWORD_ORBIT_RY: float = 34.0
const SWORD_ORBIT_SPEED: float = 1.95
const AIM_MIN_ELEV_DEG: float = -28.0
const AIM_MAX_ELEV_DEG: float = 84.0
const AIM_START_ELEV_DEG: float = 12.0
const AIM_SWEEP_SPEED_DEG: float = 108.0
const AIM_RAY_LENGTH: float = 580.0
const SWORD_SPEED: float = 1850.0
const SWORD_HIT_RADIUS: float = 18.0
const SWORD_PLATFORM_HIT_RADIUS: float = 6.0
const SWORD_MAX_LIFETIME: float = 2.0
const AUTO_FACE_DEADZONE_X: float = 28.0
const AUTO_FACE_HYSTERESIS_PX: float = 120.0
const AUTO_FACE_FLIP_COOLDOWN_SEC: float = 0.40

## Pod-vs-pod stun duration (2s stun < 5s sword regen -> tactical jump blocking!).
const STUN_DURATION_SEC: float = 2.0

## Target arena rules.
const DEFAULT_ROUND_SECONDS: float = 60.0
const TARGET_RADIUS: float = 38.0
const TARGET_FORM_SEC: float = 0.55
const TARGET_BREAK_SEC: float = 0.42
const MIN_TARGET_CLEARANCE_ABOVE_SURFACE: float = 195.0
const MIN_TARGET_RESPAWN_DIST: float = 520.0
const MIN_TARGET_SEPARATION: float = 270.0


## Returns the fixed one-way platforms for the Stage 6 Target Arena.
## 4 staggered tiers spaced 150 px apart (Ground 1016 -> 866 -> 716 -> 566 -> 416)
## so pods with a grounded ~206 px jump can traverse the entire arena smoothly.
static func get_default_platforms() -> Array[Rect2]:
	return [
		# Tier 1 (150 px above ground)
		Rect2(100.0, 866.0, 360.0, 24.0),
		Rect2(780.0, 866.0, 360.0, 24.0),
		Rect2(1460.0, 866.0, 360.0, 24.0),
		# Tier 2 (150 px above Tier 1)
		Rect2(400.0, 716.0, 360.0, 24.0),
		Rect2(1160.0, 716.0, 360.0, 24.0),
		# Tier 3 (150 px above Tier 2)
		Rect2(110.0, 566.0, 320.0, 24.0),
		Rect2(790.0, 566.0, 340.0, 24.0),
		Rect2(1490.0, 566.0, 320.0, 24.0),
		# Tier 4 (150 px above Tier 3)
		Rect2(430.0, 416.0, 320.0, 24.0),
		Rect2(1170.0, 416.0, 320.0, 24.0),
	]


## Returns 15 symmetric target spawn anchors scattered across the fixed arena.
## Every anchor sits >= 200 px above the nearest ground/platform surface directly
## below it so players can always shoot over a grounded stunned pod to hit it.
static func get_target_spawn_anchors() -> Array[Vector2]:
	return [
		# Above Tier 1 (210 px above y = 866, clear below Tier 3)
		Vector2(260.0, 656.0),
		Vector2(960.0, 656.0),
		Vector2(1660.0, 656.0),
		# Above Tier 2 (206 px above y = 716, clear below Tier 4)
		Vector2(580.0, 510.0),
		Vector2(1340.0, 510.0),
		# Open sky above Tier 3 outer wings (221 px above y = 566)
		Vector2(210.0, 345.0),
		Vector2(1710.0, 345.0),
		# Open sky above Tier 3 center (226 px above y = 566)
		Vector2(960.0, 340.0),
		# High-mid sky between Tier 3 & Tier 4
		Vector2(770.0, 250.0),
		Vector2(1150.0, 250.0),
		# High wings (356 px above Tier 3 y = 566)
		Vector2(190.0, 210.0),
		Vector2(1730.0, 210.0),
		# Above Tier 4 (216 px above y = 416)
		Vector2(590.0, 200.0),
		Vector2(1330.0, 200.0),
		# Grand central high peak (396 px above Tier 3 center)
		Vector2(960.0, 170.0),
	]


## Number of simultaneous targets on the field for `pod_count` participating pods: n / 2 (min 1).
@warning_ignore("integer_division")
static func active_target_count_for_pods(pod_count: int) -> int:
	return maxi(1, pod_count / 2)


static func max_jump_height() -> float:
	return (JUMP_VELOCITY * JUMP_VELOCITY) / (2.0 * GRAVITY)


## Finds the Y coordinate of the highest walkable surface (platform top or GROUND_Y)
## directly beneath `pos`.
static func get_surface_below(pos: Vector2, platforms: Array[Rect2]) -> float:
	var best_y: float = GROUND_Y
	for plat: Rect2 in platforms:
		if pos.x >= plat.position.x - 16.0 and pos.x <= plat.end.x + 16.0:
			if plat.position.y >= pos.y and plat.position.y < best_y:
				best_y = plat.position.y
	return best_y


## Verifies that a target at `target_pos` is positioned high enough above the
## surface directly beneath it to shoot cleanly over a grounded stunned pod.
static func is_target_clear_over_stunned_pod(target_pos: Vector2, platforms: Array[Rect2]) -> bool:
	var surface_y: float = get_surface_below(target_pos, platforms)
	return (surface_y - target_pos.y) >= MIN_TARGET_CLEARANCE_ABOVE_SURFACE


## Chooses the next target spawn anchor well separated from other active targets
## and far enough from `previous_pos` to force pods to move across the arena.
static func pick_next_target_anchor(
	anchors: Array[Vector2],
	occupied_positions: Array[Vector2],
	previous_pos: Vector2,
	has_previous: bool,
	rng: RandomNumberGenerator,
) -> Vector2:
	if anchors.is_empty():
		return Vector2(960.0, 560.0)

	# 1. Candidates satisfying both separation from active targets and respawn distance.
	var far_candidates: Array[Vector2] = []
	var separated_candidates: Array[Vector2] = []
	for pt: Vector2 in anchors:
		var too_close_other: bool = false
		for occ: Vector2 in occupied_positions:
			if pt.distance_to(occ) < MIN_TARGET_SEPARATION:
				too_close_other = true
				break
		if too_close_other:
			continue
		separated_candidates.append(pt)
		if not has_previous or pt.distance_to(previous_pos) >= MIN_TARGET_RESPAWN_DIST:
			far_candidates.append(pt)

	if not far_candidates.is_empty():
		if has_previous and far_candidates.size() > 3:
			# Bias toward the farther half of valid anchors so players move across the map.
			far_candidates.sort_custom(func(a: Vector2, b: Vector2) -> bool:
				return a.distance_to(previous_pos) > b.distance_to(previous_pos)
			)
			var top_k: int = maxi(2, ceili(float(far_candidates.size()) * 0.65))
			return far_candidates[rng.randi_range(0, mini(top_k, far_candidates.size()) - 1)]
		return far_candidates[rng.randi_range(0, far_candidates.size() - 1)]

	if not separated_candidates.is_empty():
		if has_previous:
			separated_candidates.sort_custom(func(a: Vector2, b: Vector2) -> bool:
				return a.distance_to(previous_pos) > b.distance_to(previous_pos)
			)
			return separated_candidates[0]
		return separated_candidates[rng.randi_range(0, separated_candidates.size() - 1)]

	# Final fallback: farthest anchor from previous_pos (or random).
	if has_previous:
		var best: Vector2 = anchors[0]
		var best_d: float = -1.0
		for pt: Vector2 in anchors:
			var d: float = pt.distance_to(previous_pos)
			if d > best_d:
				best_d = d
				best = pt
		return best
	return anchors[rng.randi_range(0, anchors.size() - 1)]


## Symmetric pod starting positions across Ground, Tier 1, and Tier 2 so up to
## 8 pods have generous breathing room both in Ready Check and at GO!
static func get_pod_spawn_positions(pod_count: int) -> Array[Vector2]:
	var count: int = clampi(pod_count, 1, 8)
	match count:
		1:
			return [Vector2(960.0, GROUND_Y)]
		2:
			return [Vector2(420.0, GROUND_Y), Vector2(1500.0, GROUND_Y)]
		3:
			return [Vector2(360.0, GROUND_Y), Vector2(960.0, GROUND_Y), Vector2(1560.0, GROUND_Y)]
		4:
			return [
				Vector2(360.0, GROUND_Y),
				Vector2(1560.0, GROUND_Y),
				Vector2(280.0, 866.0),
				Vector2(1640.0, 866.0),
			]
		5:
			return [
				Vector2(360.0, GROUND_Y),
				Vector2(960.0, GROUND_Y),
				Vector2(1560.0, GROUND_Y),
				Vector2(280.0, 866.0),
				Vector2(1640.0, 866.0),
			]
		6:
			return [
				Vector2(360.0, GROUND_Y),
				Vector2(960.0, GROUND_Y),
				Vector2(1560.0, GROUND_Y),
				Vector2(280.0, 866.0),
				Vector2(960.0, 866.0),
				Vector2(1640.0, 866.0),
			]
		7:
			return [
				Vector2(360.0, GROUND_Y),
				Vector2(960.0, GROUND_Y),
				Vector2(1560.0, GROUND_Y),
				Vector2(280.0, 866.0),
				Vector2(1640.0, 866.0),
				Vector2(580.0, 716.0),
				Vector2(1340.0, 716.0),
			]
		_:
			return [
				Vector2(360.0, GROUND_Y),
				Vector2(960.0, GROUND_Y),
				Vector2(1560.0, GROUND_Y),
				Vector2(280.0, 866.0),
				Vector2(960.0, 866.0),
				Vector2(1640.0, 866.0),
				Vector2(580.0, 716.0),
				Vector2(1340.0, 716.0),
			]


## Pure 2D platformer physics step for a 4-player pod rig.
## Handles left/right acceleration, one-way platform landing, coyote time,
## jump buffering, hold-height bonus, and stun movement lockout (still falls).
static func step_pod_physics(
	pos: Vector2,
	vel: Vector2,
	on_ground: bool,
	coyote_timer: float,
	jump_buffer_timer: float,
	left_held: bool,
	right_held: bool,
	jump_held: bool,
	jump_just_pressed: bool,
	stunned: bool,
	platforms: Array[Rect2],
	delta: float,
	ground_y_override: float = GROUND_Y,
	left_x_override: float = ARENA_LEFT_X,
	right_x_override: float = ARENA_RIGHT_X,
	top_y_override: float = ARENA_TOP_Y,
	move_speed_mult: float = 1.0,
) -> Dictionary:
	var dt: float = clampf(delta, 0.0, 0.05)
	var next_pos: Vector2 = pos
	var next_vel: Vector2 = vel
	var next_coyote: float = COYOTE_TIME_SEC if on_ground else maxf(0.0, coyote_timer - dt)
	var next_jump_buf: float = maxf(0.0, jump_buffer_timer - dt)
	var jumped: bool = false
	var landed: bool = false

	if not stunned and jump_just_pressed:
		next_jump_buf = JUMP_BUFFER_SEC
	elif stunned:
		next_jump_buf = 0.0

	# Horizontal movement
	var move_dir: float = 0.0
	if not stunned:
		if left_held:
			move_dir -= 1.0
		if right_held:
			move_dir += 1.0
	var target_vx: float = move_dir * MOVE_SPEED * maxf(0.0, move_speed_mult)
	var accel: float = GROUND_ACCEL if on_ground else AIR_ACCEL
	if stunned and on_ground:
		accel = GROUND_ACCEL * 1.15
	next_vel.x = move_toward(next_vel.x, target_vx, accel * dt)

	# Jump initiation (with coyote time + jump buffer)
	if not stunned and next_jump_buf > 0.0 and next_coyote > 0.0:
		next_vel.y = JUMP_VELOCITY
		next_coyote = 0.0
		next_jump_buf = 0.0
		on_ground = false
		jumped = true

	# Gravity (mildly stronger if rising after early jump release so hold reaches slightly higher)
	var grav: float = GRAVITY
	if next_vel.y < -320.0 and (not jump_held or stunned):
		grav *= JUMP_RELEASE_GRAV_MULT
	next_vel.y = minf(MAX_FALL_SPEED, next_vel.y + grav * dt)

	var prev_y: float = next_pos.y
	next_pos += next_vel * dt

	# Horizontal arena bounds
	var min_x: float = left_x_override + POD_HALF_W
	var max_x: float = right_x_override - POD_HALF_W
	if next_pos.x < min_x:
		next_pos.x = min_x
		if next_vel.x < 0.0:
			next_vel.x = 0.0
	elif next_pos.x > max_x:
		next_pos.x = max_x
		if next_vel.x > 0.0:
			next_vel.x = 0.0

	# Ceiling clamp
	var min_feet_y: float = top_y_override + POD_HEIGHT
	if next_pos.y < min_feet_y:
		next_pos.y = min_feet_y
		if next_vel.y < 0.0:
			next_vel.y = 0.0

	# One-way platform & ground landing (only when moving downward or standing)
	var now_grounded: bool = false
	if next_vel.y >= 0.0:
		var best_land_y: float = INF
		var foot_half_w: float = POD_HALF_W * 0.72
		for plat: Rect2 in platforms:
			if (next_pos.x + foot_half_w) >= plat.position.x and (next_pos.x - foot_half_w) <= plat.end.x:
				if prev_y <= plat.position.y + 8.0 and next_pos.y >= plat.position.y:
					if plat.position.y < best_land_y:
						best_land_y = plat.position.y
		if next_pos.y >= ground_y_override and ground_y_override < best_land_y:
			best_land_y = ground_y_override

		if best_land_y < INF:
			if not on_ground and next_vel.y > 140.0:
				landed = true
			next_pos.y = best_land_y
			next_vel.y = 0.0
			now_grounded = true
			next_coyote = COYOTE_TIME_SEC

	return {
		"pos": next_pos,
		"vel": next_vel,
		"on_ground": now_grounded,
		"coyote_timer": next_coyote,
		"jump_buffer_timer": next_jump_buf,
		"jumped": jumped,
		"landed": landed,
	}


## Solid pod-to-pod collision solver (used by Basketball and future collision arenas).
## Prevents pods from walking past each other horizontally — they collide solidly
## and must jump over each other. Landing on top of another pod triggers a crisp
## head-bounce vault so pods never snag awkwardly on each other's heads.
##
## Each entry in `states` must contain:
##   { "pos": Vector2, "prev_pos": Vector2, "vel": Vector2, "on_ground": bool }
## Returns a new Array of updated state Dictionaries with added flags
## `"collided"` (bool) and `"bounced_head"` (bool).
static func resolve_pod_collisions(
	states: Array[Dictionary],
	min_x: float = ARENA_LEFT_X + POD_HALF_W,
	max_x: float = ARENA_RIGHT_X - POD_HALF_W,
	top_y: float = ARENA_TOP_Y + POD_HEIGHT,
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: Dictionary in states:
		out.append({
			"pos": s["pos"] as Vector2,
			"prev_pos": s.get("prev_pos", s["pos"]) as Vector2,
			"vel": s["vel"] as Vector2,
			"on_ground": bool(s.get("on_ground", false)),
			"collided": false,
			"bounced_head": false,
		})

	var n: int = out.size()
	if n < 2:
		return out

	var min_sep_x: float = POD_COLLISION_WIDTH
	var col_h: float = POD_COLLISION_HEIGHT

	# Run 3 separation passes so 3-4 pods bunched up in 2v2 never overlap or clip walls.
	for _pass: int in range(3):
		for i: int in range(n):
			for j: int in range(i + 1, n):
				var a: Dictionary = out[i]
				var b: Dictionary = out[j]
				var pa: Vector2 = a["pos"] as Vector2
				var pb: Vector2 = b["pos"] as Vector2
				var va: Vector2 = a["vel"] as Vector2
				var vb: Vector2 = b["vel"] as Vector2
				var prev_a: Vector2 = a["prev_pos"] as Vector2
				var prev_b: Vector2 = b["prev_pos"] as Vector2

				var dx: float = pb.x - pa.x
				var abs_dx: float = absf(dx)
				if abs_dx >= min_sep_x:
					continue

				# Vertical overlap check: pod spans [feet.y - col_h, feet.y].
				# If one pod's feet are above the other's head, it is jumping cleanly over!
				if pa.y <= pb.y - col_h + 4.0 or pb.y <= pa.y - col_h + 4.0:
					continue

				# Check for head-landing vault (A landing on B's head, or B on A's head).
				var a_was_above_b: bool = prev_a.y <= (prev_b.y - col_h + 24.0) and va.y >= -40.0
				var b_was_above_a: bool = prev_b.y <= (prev_a.y - col_h + 24.0) and vb.y >= -40.0

				if a_was_above_b and not b_was_above_a:
					pa.y = maxf(top_y, pb.y - col_h)
					va.y = minf(va.y, POD_HEAD_BOUNCE_VEL_Y)
					var hop_dir: float = signf(va.x) if absf(va.x) > 25.0 else (-1.0 if dx >= 0.0 else 1.0)
					va.x = hop_dir * maxf(absf(va.x), POD_HEAD_BOUNCE_PUSH_X)
					a["pos"] = pa
					a["vel"] = va
					a["on_ground"] = false
					a["collided"] = true
					a["bounced_head"] = true
					b["collided"] = true
					continue

				if b_was_above_a and not a_was_above_b:
					pb.y = maxf(top_y, pa.y - col_h)
					vb.y = minf(vb.y, POD_HEAD_BOUNCE_VEL_Y)
					var hop_dir_b: float = signf(vb.x) if absf(vb.x) > 25.0 else (1.0 if dx >= 0.0 else -1.0)
					vb.x = hop_dir_b * maxf(absf(vb.x), POD_HEAD_BOUNCE_PUSH_X)
					b["pos"] = pb
					b["vel"] = vb
					b["on_ground"] = false
					b["collided"] = true
					b["bounced_head"] = true
					a["collided"] = true
					continue

				# Solid horizontal collision: separate cleanly and halt inward horizontal velocity.
				var dir: float = 1.0 if dx > 0.001 else (-1.0 if dx < -0.001 else (1.0 if i < j else -1.0))
				var overlap: float = min_sep_x - abs_dx
				var half_push: float = overlap * 0.5
				pa.x -= dir * half_push
				pb.x += dir * half_push

				# Keep both pods strictly inside walls; transfer wall-blocked push to the other pod.
				if pa.x < min_x:
					var extra_l: float = min_x - pa.x
					pa.x = min_x
					pb.x = minf(max_x, pb.x + extra_l)
				elif pa.x > max_x:
					var extra_r: float = pa.x - max_x
					pa.x = max_x
					pb.x = maxf(min_x, pb.x - extra_r)

				if pb.x < min_x:
					var extra_bl: float = min_x - pb.x
					pb.x = min_x
					pa.x = minf(max_x, pa.x + extra_bl)
				elif pb.x > max_x:
					var extra_br: float = pb.x - max_x
					pb.x = max_x
					pa.x = maxf(min_x, pa.x - extra_br)

				if va.x * dir > 0.0:
					va.x = 0.0
				if vb.x * dir < 0.0:
					vb.x = 0.0

				a["pos"] = pa
				b["pos"] = pb
				a["vel"] = va
				b["vel"] = vb
				a["collided"] = true
				b["collided"] = true

	return out


## Steps the sweeping aiming elevation angle (ping-pong between AIM_MIN_ELEV_DEG and AIM_MAX_ELEV_DEG).
static func step_aim_sweep(elev_deg: float, sweep_dir: float, delta: float) -> Dictionary:
	var dir: float = 1.0 if sweep_dir >= 0.0 else -1.0
	var next_deg: float = elev_deg + dir * AIM_SWEEP_SPEED_DEG * maxf(0.0, delta)
	if next_deg >= AIM_MAX_ELEV_DEG:
		next_deg = AIM_MAX_ELEV_DEG - (next_deg - AIM_MAX_ELEV_DEG)
		dir = -1.0
	elif next_deg <= AIM_MIN_ELEV_DEG:
		next_deg = AIM_MIN_ELEV_DEG + (AIM_MIN_ELEV_DEG - next_deg)
		dir = 1.0
	next_deg = clampf(next_deg, AIM_MIN_ELEV_DEG, AIM_MAX_ELEV_DEG)
	return {"elev_deg": next_deg, "sweep_dir": dir}


## Unit vector along the aiming ray (facing_dir = +1 right or -1 left, elev_deg positive = upward).
static func aim_direction_vector(facing_dir: int, elev_deg: float) -> Vector2:
	var rad: float = deg_to_rad(elev_deg)
	var sx: float = 1.0 if facing_dir >= 0 else -1.0
	return Vector2(cos(rad) * sx, -sin(rad)).normalized()


## Returns true if `target_pos` lies inside the lion head's aimable arc (facing either
## left or right), strictly excluding targets below the head where a sword cannot aim.
static func is_in_aim_arc(head_pos: Vector2, target_pos: Vector2) -> bool:
	var rise: float = head_pos.y - target_pos.y
	if rise < 0.0 and AIM_MIN_ELEV_DEG >= 0.0:
		return false
	var horiz: float = absf(target_pos.x - head_pos.x)
	var elev_deg: float = rad_to_deg(atan2(rise, maxf(0.001, horiz)))
	return elev_deg >= AIM_MIN_ELEV_DEG and elev_deg <= AIM_MAX_ELEV_DEG


## Picks the target closest to `pivot` that lies within the lion's aimable arc
## (ignoring targets steeply below the head or outside the elevation sweep range).
static func pick_auto_face_target(pivot: Vector2, target_positions: Array[Vector2]) -> Dictionary:
	var found: bool = false
	var best_pos: Vector2 = Vector2.ZERO
	var best_d2: float = INF
	for pt: Vector2 in target_positions:
		if not is_in_aim_arc(pivot, pt):
			continue
		var d2: float = pivot.distance_squared_to(pt)
		if d2 < best_d2:
			best_d2 = d2
			best_pos = pt
			found = true
	return {"found": found, "pos": best_pos}


## Chooses a stable auto-face direction (+1 right / -1 left) using:
##   1. A flip-invariant `pivot` (pod center at head height) so flipping never shifts the reference.
##   2. Facing hysteresis (`AUTO_FACE_HYSTERESIS_PX`) so a target behind must be clearly closer.
##   3. A flip cooldown (`flip_cooldown > 0`) to debounce rapid back-and-forth turns.
##   4. A movement-direction tie-breaker (`move_dir` = -1 / 0 / +1) when targets on both
##      sides are roughly equidistant within the hysteresis band.
static func choose_auto_face_direction(
	pivot: Vector2,
	current_facing: int,
	target_positions: Array[Vector2],
	move_dir: int,
	flip_cooldown: float,
) -> Dictionary:
	var cur: int = 1 if current_facing >= 0 else -1
	if flip_cooldown > 0.0:
		return {"facing_dir": cur, "flipped": false}

	var best_front_dist: float = INF
	var best_back_dist: float = INF
	for pt: Vector2 in target_positions:
		if not is_in_aim_arc(pivot, pt):
			continue
		var dx: float = pt.x - pivot.x
		var dist: float = pivot.distance_to(pt)
		if dx * float(cur) >= -AUTO_FACE_DEADZONE_X:
			if dist < best_front_dist:
				best_front_dist = dist
		if dx * float(-cur) > AUTO_FACE_DEADZONE_X:
			if dist < best_back_dist:
				best_back_dist = dist

	var desired: int = cur
	if best_front_dist == INF and best_back_dist == INF:
		if move_dir != 0:
			desired = 1 if move_dir > 0 else -1
	elif best_front_dist == INF:
		desired = -cur
	elif best_back_dist == INF:
		desired = cur
	else:
		if best_back_dist + AUTO_FACE_HYSTERESIS_PX < best_front_dist:
			desired = -cur
		elif absf(best_front_dist - best_back_dist) <= AUTO_FACE_HYSTERESIS_PX and move_dir != 0:
			desired = 1 if move_dir > 0 else -1
		else:
			desired = cur

	return {"facing_dir": desired, "flipped": desired != cur}


## Parametric entry hit fraction t in [0.0, 1.0] for segment [p0 -> p1] vs circle, or -1.0 if miss.
static func segment_circle_hit_t(p0: Vector2, p1: Vector2, center: Vector2, radius: float) -> float:
	var d: Vector2 = p1 - p0
	var f: Vector2 = p0 - center
	var r2: float = radius * radius
	if f.length_squared() <= r2:
		return 0.0
	var a: float = d.length_squared()
	if a <= 0.00001:
		return -1.0
	var b: float = 2.0 * f.dot(d)
	var c: float = f.length_squared() - r2
	var disc: float = b * b - 4.0 * a * c
	if disc < 0.0:
		return -1.0
	var sqrt_disc: float = sqrt(disc)
	var t1: float = (-b - sqrt_disc) / (2.0 * a)
	if t1 >= 0.0 and t1 <= 1.0:
		return t1
	var t2: float = (-b + sqrt_disc) / (2.0 * a)
	if t2 >= 0.0 and t2 <= 1.0:
		return t2
	return -1.0


## Swept segment-vs-circle intersection (prevents fast swords from tunneling through targets).
static func segment_intersects_circle(p0: Vector2, p1: Vector2, center: Vector2, radius: float) -> bool:
	return segment_circle_hit_t(p0, p1, center, radius) >= 0.0


## Parametric entry hit fraction t in [0.0, 1.0] for segment [p0 -> p1] vs expanded AABB, or -1.0 if miss.
static func segment_rect_hit_t(p0: Vector2, p1: Vector2, rect: Rect2, expand_radius: float = 0.0) -> float:
	var r: Rect2 = rect.grow(expand_radius)
	var t_min: float = 0.0
	var t_max: float = 1.0
	var d: Vector2 = p1 - p0

	if absf(d.x) < 0.00001:
		if p0.x < r.position.x or p0.x > r.end.x:
			return -1.0
	else:
		var tx1: float = (r.position.x - p0.x) / d.x
		var tx2: float = (r.end.x - p0.x) / d.x
		t_min = maxf(t_min, minf(tx1, tx2))
		t_max = minf(t_max, maxf(tx1, tx2))
		if t_max < t_min:
			return -1.0

	if absf(d.y) < 0.00001:
		if p0.y < r.position.y or p0.y > r.end.y:
			return -1.0
	else:
		var ty1: float = (r.position.y - p0.y) / d.y
		var ty2: float = (r.end.y - p0.y) / d.y
		t_min = maxf(t_min, minf(ty1, ty2))
		t_max = minf(t_max, maxf(ty1, ty2))
		if t_max < t_min:
			return -1.0

	if t_max >= 0.0 and t_min <= 1.0:
		return clampf(t_min, 0.0, 1.0)
	return -1.0


## Swept segment-vs-AABB intersection (expanded by hit radius) for sword-vs-pod & sword-vs-platform hits.
static func segment_intersects_rect(p0: Vector2, p1: Vector2, rect: Rect2, expand_radius: float = 0.0) -> bool:
	return segment_rect_hit_t(p0, p1, rect, expand_radius) >= 0.0


## Clips an aiming ray starting at `origin` along unit `dir` against platforms and ground.
static func clip_ray_to_platforms(origin: Vector2, dir: Vector2, max_len: float, platforms: Array[Rect2]) -> float:
	var end_pt: Vector2 = origin + dir * max_len
	var best_t: float = 1.0
	for plat: Rect2 in platforms:
		var t: float = segment_rect_hit_t(origin, end_pt, plat, SWORD_PLATFORM_HIT_RADIUS)
		if t >= 0.0 and t < best_t:
			best_t = t
	var ground_rect: Rect2 = Rect2(0.0, GROUND_Y, ARENA_SIZE.x, 140.0)
	var gt: float = segment_rect_hit_t(origin, end_pt, ground_rect, SWORD_PLATFORM_HIT_RADIUS)
	if gt >= 0.0 and gt < best_t:
		best_t = gt
	return max_len * best_t


## Computes pod-team MinigameResults ranked by targets broken (ties share rank).
## `pod_pids`: pod_id (int) -> Array[int] (the 4 pids in that full pod)
## `pod_scores`: pod_id (int) -> int (targets broken)
## `pod_hats`: pod_id (int) -> String (hat_id for summary copy)
static func build_results(
	pod_pids: Dictionary,
	pod_scores: Dictionary,
	pod_hats: Dictionary = {},
) -> MinigameResults:
	var pod_ids: Array[int] = []
	for pod_var: Variant in pod_pids.keys():
		pod_ids.append(int(pod_var))

	pod_ids.sort_custom(func(a: int, b: int) -> bool:
		var sa: int = int(pod_scores.get(a, 0))
		var sb: int = int(pod_scores.get(b, 0))
		if sa != sb:
			return sa > sb
		return a < b
	)

	var ranked_groups: Array = []
	var prev_score: int = -1
	var current_rank: int = 1
	var top_pods: Array[int] = []
	var top_score: int = -1

	for i: int in range(pod_ids.size()):
		var pod_id: int = pod_ids[i]
		var sc: int = int(pod_scores.get(pod_id, 0))
		if i == 0:
			current_rank = 1
			top_score = sc
			prev_score = sc
		elif sc != prev_score:
			current_rank = i + 1
			prev_score = sc
		if sc == top_score:
			top_pods.append(pod_id)

		var pids_arr: Array = pod_pids[pod_id] as Array
		ranked_groups.append({
			"rank": current_rank,
			"pids": pids_arr.duplicate(),
		})

	var results: MinigameResults = MinigameResults.from_team_groups(ranked_groups)
	for pod_id: int in pod_ids:
		var sc: int = int(pod_scores.get(pod_id, 0))
		var noun: String = "target" if sc == 1 else "targets"
		var pids_arr: Array = pod_pids[pod_id] as Array
		for pid_var: Variant in pids_arr:
			results.detail_text[int(pid_var)] = "Pod %d · %d %s" % [pod_id, sc, noun]

	if top_pods.size() == 1:
		var win_pod: int = top_pods[0]
		var hat_id: String = String(pod_hats.get(win_pod, ""))
		var hat_label: String = " (%s)" % Players.get_hat_display_name(hat_id) if (hat_id != "" and Players != null) else ""
		var noun: String = "target" if top_score == 1 else "targets"
		results.summary = "Pod %d%s wins with %d %s!" % [win_pod, hat_label, top_score, noun]
	elif top_pods.size() > 1:
		var noun: String = "target" if top_score == 1 else "targets"
		results.summary = "Tie for 1st! %d pods broke %d %s each!" % [top_pods.size(), top_score, noun]
	else:
		results.summary = "Target Practice Complete!"

	return results
