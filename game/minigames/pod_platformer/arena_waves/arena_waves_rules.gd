class_name ArenaWavesRules
extends RefCounted
## Pure rules, platform geometry, 12 side spawn points with pre-set monster paths,
## herb countdown timing, wave generation, and team kill scoring for Stage 7
## (Pill-Refining Platform Waves).

enum EnemyKind {
	GROUND,
	FLYING,
}

const DEFAULT_SPAWN_DURATION_SEC: float = 120.0
const PORTAL_TELEGRAPH_SEC: float = 1.0
const MONSTER_WINK_IN_SEC: float = 0.24
const PILL_SUCCESS_ANIM_SEC: float = 2.40
const DEFEAT_ANIM_SEC: float = 1.85
const INSTRUCTOR_MAX_HEARTS: int = 3

## Central Instructor & Pill-Refining Cauldron (right in the middle of 1920x1080).
const CENTER_DAIS_Y: float = 616.0
const INSTRUCTOR_POS: Vector2 = Vector2(960.0, 616.0)
const CAULDRON_POS: Vector2 = Vector2(960.0, 594.0)
const CAULDRON_MOUTH_POS: Vector2 = Vector2(960.0, 558.0)
const BARRIER_RADIUS: float = 86.0

## Countdown herbs surrounding the instructor that fly one-by-one into the pot.
const HERB_COUNT: int = 12
const HERB_FLIGHT_SEC: float = 0.85

## Monster speeds, hitboxes, and spawn mix.
const GROUND_ENEMY_SPEED: float = 86.0
const FLYING_ENEMY_SPEED: float = 156.0
const GROUND_ENEMY_RADIUS: float = 34.0
const FLYING_ENEMY_RADIUS: float = 30.0
const FLYING_SPAWN_RATIO: float = 0.26
const SPAWN_COUNT_SCALE: float = 0.90
const SPAWN_POINT_COUNT: int = 12


class SpawnPointSpec extends RefCounted:
	var index: int = 0
	var side: int = -1                  # -1 left, +1 right
	var kind: EnemyKind = EnemyKind.GROUND
	var portal_pos: Vector2 = Vector2.ZERO
	## Pre-set waypoints: Array of Dictionary { "pos": Vector2, "arc_height": float }
	var waypoints: Array[Dictionary] = []


class WaveSpawnEvent extends RefCounted:
	var wave_index: int = 1
	var trigger_time: float = 0.0
	var spawn_index: int = 0
	var kind: EnemyKind = EnemyKind.GROUND


## Fixed 14-platform stepped courtyard surrounding the Central Alchemy Dais (y = 616).
## All vertical tier steps are 120-160 px, comfortably navigable with the 206 px pod jump.
static func get_platforms() -> Array[Rect2]:
	return [
		# Tier 1 (140 px above GROUND_Y = 1016)
		Rect2(90.0, 876.0, 330.0, 24.0),
		Rect2(500.0, 876.0, 320.0, 24.0),
		Rect2(1100.0, 876.0, 320.0, 24.0),
		Rect2(1500.0, 876.0, 330.0, 24.0),
		# Tier 2 (140 px above Tier 1)
		Rect2(270.0, 736.0, 370.0, 24.0),
		Rect2(1280.0, 736.0, 370.0, 24.0),
		# Center Alchemy Dais (120 px above Tier 2 — Instructor & Cauldron sit here!)
		Rect2(750.0, CENTER_DAIS_Y, 420.0, 28.0),
		# Tier 3 outer wings (140 px above Tier 2)
		Rect2(70.0, 596.0, 310.0, 24.0),
		Rect2(1540.0, 596.0, 310.0, 24.0),
		# Tier 4 upper flanks (140 px above Tier 3, 160 px above Center Dais)
		Rect2(310.0, 456.0, 350.0, 24.0),
		Rect2(1260.0, 456.0, 350.0, 24.0),
		# Tier 5 top bridges (140 px above Tier 4)
		Rect2(80.0, 316.0, 290.0, 24.0),
		Rect2(780.0, 316.0, 360.0, 24.0),
		Rect2(1550.0, 316.0, 290.0, 24.0),
	]


## Returns the 12 side spawn points (6 left, 6 right: 8 ground jumpers + 4 fast flyers),
## each with a pre-set waypoint path leading straight to the central Instructor/Cauldron.
static func get_spawn_points() -> Array[SpawnPointSpec]:
	var specs: Array[SpawnPointSpec] = []

	# 0: Left Ground -> open gap [420..500] -> Mid-Left Tier 1 -> around right edge of Tier 2 (x=640) -> Center Dais -> Instructor
	specs.append(_make_spawn(0, -1, EnemyKind.GROUND, Vector2(185.0, 976.0), [
		{"pos": Vector2(185.0, 1016.0), "arc_height": 0.0},
		{"pos": Vector2(460.0, 1016.0), "arc_height": 0.0},
		{"pos": Vector2(545.0, 876.0), "arc_height": 95.0},
		{"pos": Vector2(695.0, 876.0), "arc_height": 0.0},
		{"pos": Vector2(605.0, 736.0), "arc_height": 95.0},
		{"pos": Vector2(635.0, 736.0), "arc_height": 0.0},
		{"pos": Vector2(790.0, 616.0), "arc_height": 95.0},
		{"pos": Vector2(896.0, 616.0), "arc_height": 0.0},
	]))

	# 1: Right Ground (mirror of 0)
	specs.append(_mirror_spawn(1, specs[0]))

	# 2: Left Tier 1 -> around left edge of Tier 2 (x=270) -> Tier 2 -> around Center Dais edge -> Instructor
	specs.append(_make_spawn(2, -1, EnemyKind.GROUND, Vector2(124.0, 836.0), [
		{"pos": Vector2(124.0, 876.0), "arc_height": 0.0},
		{"pos": Vector2(215.0, 876.0), "arc_height": 0.0},
		{"pos": Vector2(305.0, 736.0), "arc_height": 95.0},
		{"pos": Vector2(630.0, 736.0), "arc_height": 0.0},
		{"pos": Vector2(790.0, 616.0), "arc_height": 95.0},
		{"pos": Vector2(896.0, 616.0), "arc_height": 0.0},
	]))

	# 3: Right Tier 1 (mirror of 2)
	specs.append(_mirror_spawn(3, specs[2]))

	# 4: Left Tier 3 -> off right edge (x=380) down to Tier 2 -> around Center Dais edge -> Instructor
	specs.append(_make_spawn(4, -1, EnemyKind.GROUND, Vector2(108.0, 556.0), [
		{"pos": Vector2(108.0, 596.0), "arc_height": 0.0},
		{"pos": Vector2(372.0, 596.0), "arc_height": 0.0},
		{"pos": Vector2(470.0, 736.0), "arc_height": 48.0},
		{"pos": Vector2(630.0, 736.0), "arc_height": 0.0},
		{"pos": Vector2(792.0, 616.0), "arc_height": 95.0},
		{"pos": Vector2(896.0, 616.0), "arc_height": 0.0},
	]))

	# 5: Right Tier 3 (mirror of 4)
	specs.append(_mirror_spawn(5, specs[4]))

	# 6: Left Tier 5 -> off right edge (x=370) down to Tier 4 -> off right edge (x=660) down to Center Dais -> Instructor
	specs.append(_make_spawn(6, -1, EnemyKind.GROUND, Vector2(118.0, 276.0), [
		{"pos": Vector2(118.0, 316.0), "arc_height": 0.0},
		{"pos": Vector2(365.0, 316.0), "arc_height": 0.0},
		{"pos": Vector2(455.0, 456.0), "arc_height": 48.0},
		{"pos": Vector2(652.0, 456.0), "arc_height": 0.0},
		{"pos": Vector2(795.0, 616.0), "arc_height": 48.0},
		{"pos": Vector2(896.0, 616.0), "arc_height": 0.0},
	]))

	# 7: Right Tier 5 (mirror of 6)
	specs.append(_mirror_spawn(7, specs[6]))

	# 8: Top-Left Corner Flyer -> swoops through Tier 5 gap [370..780] & right of Tier 4 (x>660) to Cauldron
	specs.append(_make_spawn(8, -1, EnemyKind.FLYING, Vector2(84.0, 148.0), [
		{"pos": Vector2(84.0, 148.0), "arc_height": 0.0},
		{"pos": Vector2(475.0, 185.0), "arc_height": 0.0},
		{"pos": Vector2(705.0, 355.0), "arc_height": 0.0},
		{"pos": Vector2(896.0, 554.0), "arc_height": 0.0},
	]))

	# 9: Top-Right Corner Flyer (mirror of 8)
	specs.append(_mirror_spawn(9, specs[8]))

	# 10: Bottom-Left Corner Flyer -> skims low beneath Tier 1, rises past P1, threads gap [640..750] to Cauldron
	specs.append(_make_spawn(10, -1, EnemyKind.FLYING, Vector2(84.0, 956.0), [
		{"pos": Vector2(84.0, 956.0), "arc_height": 0.0},
		{"pos": Vector2(885.0, 956.0), "arc_height": 0.0},
		{"pos": Vector2(885.0, 815.0), "arc_height": 0.0},
		{"pos": Vector2(695.0, 680.0), "arc_height": 0.0},
		{"pos": Vector2(695.0, 558.0), "arc_height": 0.0},
		{"pos": Vector2(896.0, 566.0), "arc_height": 0.0},
	]))

	# 11: Bottom-Right Corner Flyer (mirror of 10)
	specs.append(_mirror_spawn(11, specs[10]))

	return specs


## Surrounding rest positions for the 12 countdown herbs around the central Instructor & Cauldron.
static func get_herb_rest_positions() -> Array[Vector2]:
	var pts: Array[Vector2] = []
	# Clean upper/side arch around the instructor so every herb is clearly visible and
	# flies smoothly down into the cauldron mouth one by one.
	for i: int in range(HERB_COUNT):
		var frac: float = float(i) / float(HERB_COUNT - 1)
		var angle: float = lerpf(PI * 1.12, -PI * 0.12, frac)
		var rx: float = 158.0
		var ry: float = 128.0
		pts.append(CAULDRON_MOUTH_POS + Vector2(cos(angle) * rx, -sin(angle) * ry - 26.0))
	return pts


## Time (in seconds from round start) when herb `index` (0..HERB_COUNT-1) begins flying
## into the cauldron so the final herb lands cleanly right as `spawn_duration_sec` hits 0.
static func get_herb_launch_time(herb_index: int, spawn_duration_sec: float) -> float:
	var step: float = spawn_duration_sec / float(HERB_COUNT)
	var land_time: float = step * float(herb_index + 1)
	return maxf(0.15, land_time - HERB_FLIGHT_SEC)


## Evaluates a monster's position along its pre-set waypoint path given segment index & progress [0..1].
## Ground monsters walk steadily along flat surfaces and only jump when moving to the next platform;
## flying monsters glide with a light wing-bob wave.
static func evaluate_path_position(
	waypoints: Array[Dictionary],
	seg_index: int,
	seg_t: float,
	kind: EnemyKind,
	elapsed: float,
) -> Vector2:
	if waypoints.is_empty():
		return INSTRUCTOR_POS
	if seg_index >= waypoints.size() - 1:
		return waypoints[waypoints.size() - 1]["pos"] as Vector2

	var a: Vector2 = waypoints[seg_index]["pos"] as Vector2
	var b: Vector2 = waypoints[seg_index + 1]["pos"] as Vector2
	var u: float = clampf(seg_t, 0.0, 1.0)
	var base: Vector2 = a.lerp(b, u)

	if kind == EnemyKind.GROUND:
		var arc_h: float = float(waypoints[seg_index + 1].get("arc_height", 0.0))
		if arc_h > 0.0:
			base.y -= 4.0 * arc_h * u * (1.0 - u)
	else:
		base.y += sin(elapsed * 6.5 + u * PI) * 14.0
	return base


## Deterministically generates escalating enemy waves across `spawn_duration_sec`.
## Guarantees:
##   - Zero portal triggers after `spawn_duration_sec - PORTAL_TELEGRAPH_SEC`
##   - Draws from all 12 side spawn points (never duplicating a spawn point inside a wave)
##   - Flying enemies spawn strictly less often than ground enemies (~25-28%)
static func generate_wave_schedule(
	pod_count: int,
	spawn_duration_sec: float = DEFAULT_SPAWN_DURATION_SEC,
	rng_seed: int = 0,
) -> Array[WaveSpawnEvent]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if rng_seed != 0:
		rng.seed = rng_seed
	else:
		rng.randomize()

	var pods: int = clampi(pod_count, 1, 8)
	var ground_indices: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
	var flying_indices: Array[int] = [8, 9, 10, 11]

	var events: Array[WaveSpawnEvent] = []
	var wave_num: int = 1
	var wave_time: float = 0.85
	var last_allowed_trigger: float = maxf(2.0, spawn_duration_sec - 2.2)

	while wave_time <= last_allowed_trigger:
		@warning_ignore("integer_division")
		var raw_wave_size: int = clampi(pods + 1 + ((wave_num - 1) / 2), 3, SPAWN_POINT_COUNT)
		var wave_size: int = clampi(roundi(float(raw_wave_size) * SPAWN_COUNT_SCALE), 2, SPAWN_POINT_COUNT)
		# Keep flying enemies strictly less common (~25%, capped by 4 flying spawn points)
		var max_flyers: int = mini(flying_indices.size(), maxi(1, int(floor(float(wave_size) * FLYING_SPAWN_RATIO))))
		var flyer_count: int = 0 if (wave_num == 1 and wave_size <= 3) else mini(max_flyers, maxi(1, roundi(float(wave_size) * FLYING_SPAWN_RATIO)))
		if flyer_count * 2 >= wave_size:
			flyer_count = maxi(0, (wave_size - 1) / 2)
		var ground_count: int = mini(ground_indices.size(), wave_size - flyer_count)

		var g_pool: Array[int] = ground_indices.duplicate()
		var f_pool: Array[int] = flying_indices.duplicate()
		_shuffle_ints(g_pool, rng)
		_shuffle_ints(f_pool, rng)

		var chosen_spawns: Array[Dictionary] = []
		for gi: int in range(ground_count):
			chosen_spawns.append({"idx": g_pool[gi], "kind": EnemyKind.GROUND})
		for fi: int in range(flyer_count):
			chosen_spawns.append({"idx": f_pool[fi], "kind": EnemyKind.FLYING})
		_shuffle_dicts(chosen_spawns, rng)

		var stagger_step: float = 0.32 if chosen_spawns.size() <= 6 else 0.22
		for j: int in range(chosen_spawns.size()):
			var trig: float = wave_time + float(j) * stagger_step
			if trig > last_allowed_trigger:
				break
			var ev: WaveSpawnEvent = WaveSpawnEvent.new()
			ev.wave_index = wave_num
			ev.trigger_time = trig
			ev.spawn_index = int(chosen_spawns[j]["idx"])
			ev.kind = int(chosen_spawns[j]["kind"]) as EnemyKind
			events.append(ev)

		# Escalate cadence gently from 17.2s -> 13.6s across the 2-minute refining timer
		var interval: float = clampf(17.2 - float(wave_num - 1) * 0.60, 13.6, 17.2)
		wave_time += interval
		wave_num += 1

	events.sort_custom(func(a: WaveSpawnEvent, b: WaveSpawnEvent) -> bool:
		if not is_equal_approx(a.trigger_time, b.trigger_time):
			return a.trigger_time < b.trigger_time
		return a.spawn_index < b.spawn_index
	)
	return events


## Symmetric pod starting positions arranged around the central Instructor & Cauldron
## across Ground, Tier 1, Tier 2, and Tier 4 with generous spacing for Ready Check.
static func get_pod_spawn_positions(pod_count: int) -> Array[Vector2]:
	var count: int = clampi(pod_count, 1, 8)
	match count:
		1:
			return [Vector2(660.0, 876.0)]
		2:
			return [Vector2(660.0, 876.0), Vector2(1260.0, 876.0)]
		3:
			return [Vector2(255.0, 876.0), Vector2(960.0, 1016.0), Vector2(1665.0, 876.0)]
		4:
			return [
				Vector2(255.0, 876.0),
				Vector2(1665.0, 876.0),
				Vector2(455.0, 736.0),
				Vector2(1465.0, 736.0),
			]
		5:
			return [
				Vector2(255.0, 876.0),
				Vector2(960.0, 1016.0),
				Vector2(1665.0, 876.0),
				Vector2(455.0, 736.0),
				Vector2(1465.0, 736.0),
			]
		6:
			return [
				Vector2(255.0, 876.0),
				Vector2(660.0, 876.0),
				Vector2(1260.0, 876.0),
				Vector2(1665.0, 876.0),
				Vector2(455.0, 736.0),
				Vector2(1465.0, 736.0),
			]
		7:
			return [
				Vector2(255.0, 876.0),
				Vector2(960.0, 1016.0),
				Vector2(1665.0, 876.0),
				Vector2(455.0, 736.0),
				Vector2(1465.0, 736.0),
				Vector2(485.0, 456.0),
				Vector2(1435.0, 456.0),
			]
		_:
			return [
				Vector2(255.0, 876.0),
				Vector2(660.0, 876.0),
				Vector2(1260.0, 876.0),
				Vector2(1665.0, 876.0),
				Vector2(455.0, 736.0),
				Vector2(1465.0, 736.0),
				Vector2(485.0, 456.0),
				Vector2(1435.0, 456.0),
			]


## Ranks full pods by most monsters killed (ties share rank) using team Mario Kart scoring.
static func build_results(
	pod_pids: Dictionary,
	pod_kills: Dictionary,
	pod_hats: Dictionary = {},
) -> MinigameResults:
	var pod_ids: Array[int] = []
	for pod_var: Variant in pod_pids.keys():
		pod_ids.append(int(pod_var))

	pod_ids.sort_custom(func(a: int, b: int) -> bool:
		var ka: int = int(pod_kills.get(a, 0))
		var kb: int = int(pod_kills.get(b, 0))
		if ka != kb:
			return ka > kb
		return a < b
	)

	var ranked_groups: Array = []
	var prev_kills: int = -1
	var current_rank: int = 1
	var top_pods: Array[int] = []
	var top_kills: int = -1

	for i: int in range(pod_ids.size()):
		var pod_id: int = pod_ids[i]
		var kc: int = int(pod_kills.get(pod_id, 0))
		if i == 0:
			current_rank = 1
			top_kills = kc
			prev_kills = kc
		elif kc != prev_kills:
			current_rank = i + 1
			prev_kills = kc
		if kc == top_kills:
			top_pods.append(pod_id)

		var pids_arr: Array = pod_pids[pod_id] as Array
		ranked_groups.append({
			"rank": current_rank,
			"pids": pids_arr.duplicate(),
		})

	var results: MinigameResults = MinigameResults.from_team_groups(ranked_groups)
	for pod_id: int in pod_ids:
		var kc: int = int(pod_kills.get(pod_id, 0))
		var noun: String = "monster" if kc == 1 else "monsters"
		var pids_arr: Array = pod_pids[pod_id] as Array
		for pid_var: Variant in pids_arr:
			results.detail_text[int(pid_var)] = "Pod %d · %d %s" % [pod_id, kc, noun]

	if top_pods.size() == 1:
		var win_pod: int = top_pods[0]
		var hat_id: String = String(pod_hats.get(win_pod, ""))
		var hat_label: String = " (%s)" % Players.get_hat_display_name(hat_id) if (hat_id != "" and Players != null) else ""
		var noun: String = "monster" if top_kills == 1 else "monsters"
		results.summary = "Purifying Pill Complete! Pod %d%s led with %d %s!" % [win_pod, hat_label, top_kills, noun]
	elif top_pods.size() > 1:
		var noun: String = "monster" if top_kills == 1 else "monsters"
		results.summary = "Purifying Pill Complete! Tie for 1st with %d %s each!" % [top_kills, noun]
	else:
		results.summary = "Purifying Pill Complete!"

	return results


## Builds a zero-point Defeat result when the Instructor loses all 3 hearts.
## Everyone loses (0 pts) and MinigameShell prompts to restart the round.
static func build_defeat_results(
	pod_pids: Dictionary,
	pod_kills: Dictionary,
) -> MinigameResults:
	var pod_ids: Array[int] = []
	for pod_var: Variant in pod_pids.keys():
		pod_ids.append(int(pod_var))
	pod_ids.sort()

	var ranked_groups: Array = []
	for pod_id: int in pod_ids:
		var pids_arr: Array = pod_pids[pod_id] as Array
		ranked_groups.append({
			"rank": 1,
			"pids": pids_arr.duplicate(),
		})

	var results: MinigameResults = MinigameResults.from_team_groups(ranked_groups)
	results.stage_cleared = false
	results.award_points = false
	results.require_restart = true
	results.summary = "The Instructor lost all 3 hearts! Everyone loses (0 pts) — restart the round!"
	for pod_id: int in pod_ids:
		var kc: int = int(pod_kills.get(pod_id, 0))
		var noun: String = "monster" if kc == 1 else "monsters"
		var pids_arr: Array = pod_pids[pod_id] as Array
		for pid_var: Variant in pids_arr:
			results.detail_text[int(pid_var)] = "Pod %d · %d %s (Failed)" % [pod_id, kc, noun]
	return results


# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------

static func _make_spawn(
	idx: int,
	side: int,
	kind: EnemyKind,
	portal_pos: Vector2,
	waypoints: Array[Dictionary],
) -> SpawnPointSpec:
	var s: SpawnPointSpec = SpawnPointSpec.new()
	s.index = idx
	s.side = side
	s.kind = kind
	s.portal_pos = portal_pos
	s.waypoints = waypoints
	return s


static func _mirror_spawn(idx: int, left_spec: SpawnPointSpec) -> SpawnPointSpec:
	var w: float = PodPlatformerRules.ARENA_SIZE.x
	var mirrored_wps: Array[Dictionary] = []
	for wp: Dictionary in left_spec.waypoints:
		var p: Vector2 = wp["pos"] as Vector2
		mirrored_wps.append({
			"pos": Vector2(w - p.x, p.y),
			"arc_height": float(wp.get("arc_height", 0.0)),
		})
	return _make_spawn(
		idx,
		1,
		left_spec.kind,
		Vector2(w - left_spec.portal_pos.x, left_spec.portal_pos.y),
		mirrored_wps,
	)


static func _shuffle_ints(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


static func _shuffle_dicts(arr: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Dictionary = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
