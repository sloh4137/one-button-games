class_name ArenaBossRules
extends RefCounted
## Pure rules, 3x3 grid geometry, escalating boss attacks, moving Qi Nodes,
## Golden Revival Lotus rules, Rule-of-Three Purifying Pill Clash math, and
## co-op MVP scoring for Stage 8 — Giant Monster Boss Fight (G12b).

enum AttackKind {
	ROW_WAVE,
	COL_WAVE,
	CROSS_WAVE,
	DOUBLE_ROW,
	MINIONS,
}

## 3x3 Combat Grid Bounds filling almost the entire 1920x1080 screen
## (framed by slim ornate pillars on left 0..64 and right 1856..1920).
const GRID_LEFT_X: float = 64.0
const GRID_RIGHT_X: float = 1856.0
const GRID_TOP_Y: float = 436.0
const GRID_BOTTOM_Y: float = PodPlatformerRules.GROUND_Y  # 1016.0
const GRID_COLS: int = 3
const GRID_ROWS: int = 3
const COL_WIDTH: float = (GRID_RIGHT_X - GRID_LEFT_X) / float(GRID_COLS)  # 597.333...
## Exact row Y bands aligned cleanly to Ground (1016), Bottom Tier (836), and Top Tier (656):
##   Row 0 (Top):    [436 .. 668] (232 px) — 2 staggered platforms at y = 656
##   Row 1 (Middle): [668 .. 848] (180 px) — 3 bottom-tier platforms at y = 836
##   Row 2 (Bottom): [848 .. 1016] (168 px) — Ground floor at y = 1016
const ROW_BOUNDS_Y: Array[float] = [436.0, 668.0, 848.0, 1016.0]
const TIER1_PLATFORM_Y: float = 836.0
const TIER0_PLATFORM_Y: float = 656.0
const PLATFORM_WIDTH: float = 360.0
const PLATFORM_HEIGHT: float = 24.0

## Giant Boss anchor centered prominently above the 3x3 combat grid.
const BOSS_POS: Vector2 = Vector2(960.0, 256.0)
const BOSS_MOUTH_POS: Vector2 = Vector2(960.0, 304.0)
const PILL_START_POS: Vector2 = Vector2(960.0, 580.0)

## Pod health & invulnerability.
const POD_MAX_HEARTS: int = 3
const POD_INVULN_SEC: float = 1.5
const POD_REVIVE_INVULN_SEC: float = 2.0

## Boss attack timings & hit forgiveness.
const TELEGRAPH_SEC: float = 2.0
const WAVE_ACTIVE_SEC: float = 0.65
## Brief lethal impact window right as the Qi wave appears; the remainder is a safe visual fade-out.
const WAVE_HITBOX_SEC: float = 0.10
const ROW_HIT_MARGIN_Y: float = 10.0
const COL_HIT_MARGIN_X: float = 42.0
const MINION_PORTAL_SEC: float = 0.75
const MINION_SPEED: float = 128.0
const MINION_RADIUS: float = 30.0

## Escalating Moving Qi Nodes (Phase 1: 1 HP drift, Phase 2: 2 HP armored drift, Phase 3: 2 HP healing armored drift).
const MAX_PHASES: int = 3
const ATTACKS_BEFORE_QI_NODES: int = 3
const QI_NODE_RADIUS: float = 38.0
const QI_NODE_HEAL_SEC: float = 5.0

## Rare Golden Revival Lotus (Phases 2 & 3 only: spawns every 30s, stays onscreen 5s).
const LOTUS_COOLDOWN_SEC: float = 30.0
const LOTUS_LIFETIME_SEC: float = 5.0
const LOTUS_RADIUS: float = 38.0

## Purifying Pill Clash (fail twice at 80% and 95%, succeed at 100% on 3rd try!).
const PILL_CAP_PHASE_1: float = 0.80
const PILL_CAP_PHASE_2: float = 0.95
const PILL_CAP_PHASE_3: float = 1.00
const PILL_CLASH_FAIL_HOLD_SEC: float = 0.55
const PILL_CLASH_MAX_FAIL_SEC: float = 5.5
const PILL_ROAR_REJECT_SEC: float = 1.95
const VICTORY_TRANSFORM_SEC: float = 3.20
const DEFEAT_ANIM_SEC: float = 1.90

## Co-op MVP scoring weights.
const PTS_QI_NODE_HIT: int = 3
const PTS_MINION_KILL: int = 2
const PTS_LOTUS_REVIVE: int = 5
const PTS_HEART_SURVIVED: int = 2


## Returns the 5 staggered one-way platforms for the full-screen 3x3 arena:
##   - Bottom elevated tier (y = 836): 3 platforms centered in Columns 0, 1, 2
##   - Top elevated tier (y = 656): 2 platforms centered in between the bottom 3
## Both vertical steps are 180 px (comfortably cleared by the 206.4 px pod jump),
## and the staggered 237 px gaps make dropping down between tiers effortless.
static func get_platforms() -> Array[Rect2]:
	var plats: Array[Rect2] = []
	# Bottom elevated tier: 3 platforms (one centered in each column)
	for col: int in range(GRID_COLS):
		var col_cx: float = GRID_LEFT_X + (float(col) + 0.5) * COL_WIDTH
		plats.append(Rect2(col_cx - PLATFORM_WIDTH * 0.5, TIER1_PLATFORM_Y, PLATFORM_WIDTH, PLATFORM_HEIGHT))
	# Top elevated tier: 2 platforms in between (centered on the two column dividers)
	for gap_idx: int in [1, 2]:
		var gap_cx: float = GRID_LEFT_X + float(gap_idx) * COL_WIDTH
		plats.append(Rect2(gap_cx - PLATFORM_WIDTH * 0.5, TIER0_PLATFORM_Y, PLATFORM_WIDTH, PLATFORM_HEIGHT))
	return plats


static func get_row_rect(row: int) -> Rect2:
	var r: int = clampi(row, 0, GRID_ROWS - 1)
	var y0: float = ROW_BOUNDS_Y[r]
	var y1: float = ROW_BOUNDS_Y[r + 1]
	return Rect2(GRID_LEFT_X, y0, GRID_RIGHT_X - GRID_LEFT_X, y1 - y0)


static func get_col_rect(col: int) -> Rect2:
	var c: int = clampi(col, 0, GRID_COLS - 1)
	return Rect2(GRID_LEFT_X + float(c) * COL_WIDTH, GRID_TOP_Y, COL_WIDTH, GRID_BOTTOM_Y - GRID_TOP_Y)


static func get_cell_center(row: int, col: int) -> Vector2:
	var r: int = clampi(row, 0, GRID_ROWS - 1)
	var c: int = clampi(col, 0, GRID_COLS - 1)
	var y_mid: float = (ROW_BOUNDS_Y[r] + ROW_BOUNDS_Y[r + 1]) * 0.5
	return Vector2(
		GRID_LEFT_X + (float(c) + 0.5) * COL_WIDTH,
		y_mid,
	)


## Returns true if a pod whose feet are at `pod_pos` occupies `row` (0=top, 1=mid, 2=bottom).
static func is_pod_in_row(pod_pos: Vector2, row: int) -> bool:
	var rect: Rect2 = get_row_rect(row)
	var body_cy: float = pod_pos.y - PodPlatformerRules.POD_HEIGHT * 0.48
	return body_cy >= (rect.position.y + ROW_HIT_MARGIN_Y) and body_cy <= (rect.end.y - ROW_HIT_MARGIN_Y)


## Returns true if a pod whose feet are at `pod_pos` occupies `col` (0=left, 1=center, 2=right).
static func is_pod_in_col(pod_pos: Vector2, col: int) -> bool:
	var rect: Rect2 = get_col_rect(col)
	var left_edge: float = rect.position.x + (COL_HIT_MARGIN_X if col > 0 else 0.0)
	var right_edge: float = rect.end.x - (COL_HIT_MARGIN_X if col < GRID_COLS - 1 else 0.0)
	return pod_pos.x >= left_edge and pod_pos.x <= right_edge


## Always spawns # pods / 2 minions (minimum 1), identical across all 3 phases.
@warning_ignore("integer_division")
static func minion_count_for_pods(pod_count: int) -> int:
	return maxi(1, pod_count / 2)


## Returns the number of moving Qi Nodes that must be shattered to trigger the Pill Clash in `phase`.
static func qi_node_count_for_phase(pod_count: int, _phase: int) -> int:
	return clampi(pod_count + 1, 3, 6)


## Phase 1: 1 HP drifting; Phase 2: 2 HP armored drifting; Phase 3: 2 HP healing armored drifting.
static func qi_node_max_hp_for_phase(phase: int) -> int:
	return 1 if phase <= 1 else 2


static func qi_node_heals_in_phase(phase: int) -> bool:
	return phase >= 3


static func can_lotus_spawn_in_phase(phase: int) -> bool:
	return phase >= 2


static func get_attack_interval(phase: int) -> float:
	match phase:
		1:
			return 3.55
		2:
			return 3.10
		_:
			return 2.65


## Progress cap for each Purifying Pill Clash attempt (0.80 -> 0.95 -> 1.00).
static func pill_clash_cap_for_attempt(attempt: int) -> float:
	match attempt:
		1:
			return PILL_CAP_PHASE_1
		2:
			return PILL_CAP_PHASE_2
		_:
			return PILL_CAP_PHASE_3


## Per-button-press push strength scaled smoothly for 1..8 living pods so mashing feels heroic.
static func pill_push_per_note(living_pod_count: int) -> float:
	var n: float = float(maxi(1, living_pod_count))
	return 0.044 / sqrt(n)


static func pill_pushback_rate(attempt: int) -> float:
	match attempt:
		1:
			return 0.075
		2:
			return 0.095
		_:
			return 0.110


## Selects the next boss attack with phase-appropriate escalation while keeping minion count fixed.
## Returns { "kind": AttackKind, "rows": Array[int], "cols": Array[int], "minion_count": int }.
static func pick_boss_attack(
	phase: int,
	pod_count: int,
	last_kind: int,
	rng: RandomNumberGenerator,
) -> Dictionary:
	var pool: Array[int] = []
	if phase <= 1:
		pool = [AttackKind.ROW_WAVE, AttackKind.COL_WAVE, AttackKind.MINIONS]
	elif phase == 2:
		pool = [AttackKind.ROW_WAVE, AttackKind.COL_WAVE, AttackKind.CROSS_WAVE, AttackKind.CROSS_WAVE, AttackKind.MINIONS]
	else:
		pool = [AttackKind.DOUBLE_ROW, AttackKind.DOUBLE_ROW, AttackKind.CROSS_WAVE, AttackKind.COL_WAVE, AttackKind.MINIONS]

	# Avoid repeating identical attack kind back-to-back when alternatives exist
	var filtered: Array[int] = []
	for k: int in pool:
		if k != last_kind:
			filtered.append(k)
	if filtered.is_empty():
		filtered = pool

	var chosen: int = filtered[rng.randi_range(0, filtered.size() - 1)]
	var rows: Array[int] = []
	var cols: Array[int] = []
	var minions: int = 0

	match chosen:
		AttackKind.ROW_WAVE:
			rows.append(rng.randi_range(0, GRID_ROWS - 1))
		AttackKind.COL_WAVE:
			cols.append(rng.randi_range(0, GRID_COLS - 1))
		AttackKind.CROSS_WAVE:
			rows.append(rng.randi_range(0, GRID_ROWS - 1))
			cols.append(rng.randi_range(0, GRID_COLS - 1))
		AttackKind.DOUBLE_ROW:
			var safe_r: int = rng.randi_range(0, GRID_ROWS - 1)
			for r: int in range(GRID_ROWS):
				if r != safe_r:
					rows.append(r)
		AttackKind.MINIONS:
			minions = minion_count_for_pods(pod_count)

	return {
		"kind": chosen,
		"rows": rows,
		"cols": cols,
		"minion_count": minions,
	}


## Generates drifting Qi Node path specs distributed cleanly across the 3x3 grid.
static func build_phase_qi_nodes(
	pod_count: int,
	phase: int,
	rng: RandomNumberGenerator,
) -> Array[Dictionary]:
	var count: int = qi_node_count_for_phase(pod_count, phase)
	var max_hp: int = qi_node_max_hp_for_phase(phase)
	var speed_mult: float = 1.0 + float(maxi(0, phase - 1)) * 0.24
	var out: Array[Dictionary] = []

	# Well-spaced centers spanning the wide 3x3 combat arena so nodes weave through all 3 rows & columns
	var base_centers: Array[Vector2] = [
		Vector2(420.0, 540.0),
		Vector2(1500.0, 540.0),
		Vector2(960.0, 560.0),
		Vector2(480.0, 750.0),
		Vector2(1440.0, 750.0),
		Vector2(960.0, 780.0),
	]
	for i: int in range(count):
		var c: Vector2 = base_centers[i % base_centers.size()]
		var amp_x: float = rng.randf_range(190.0, 320.0)
		var amp_y: float = rng.randf_range(75.0, 140.0)
		var freq_x: float = rng.randf_range(0.55, 0.85) * speed_mult
		var freq_y: float = rng.randf_range(0.75, 1.15) * speed_mult
		var phase_x: float = rng.randf_range(0.0, TAU)
		var phase_y: float = rng.randf_range(0.0, TAU)
		out.append({
			"center": c,
			"amp_x": amp_x,
			"amp_y": amp_y,
			"freq_x": freq_x,
			"freq_y": freq_y,
			"phase_x": phase_x,
			"phase_y": phase_y,
			"max_hp": max_hp,
			"can_heal": qi_node_heals_in_phase(phase),
		})
	return out


static func evaluate_qi_node_pos(spec: Dictionary, elapsed: float) -> Vector2:
	var c: Vector2 = spec["center"] as Vector2
	var x: float = c.x + sin(elapsed * float(spec["freq_x"]) + float(spec["phase_x"])) * float(spec["amp_x"])
	var y: float = c.y + cos(elapsed * float(spec["freq_y"]) + float(spec["phase_y"])) * float(spec["amp_y"])
	return Vector2(
		clampf(x, GRID_LEFT_X + 76.0, GRID_RIGHT_X - 76.0),
		clampf(y, GRID_TOP_Y - 12.0, GRID_BOTTOM_Y - 96.0),
	)


## Returns candidate elevated spawn positions for the rare Golden Revival Lotus.
static func get_lotus_spawn_anchors() -> Array[Vector2]:
	return [
		Vector2(360.0, 520.0),
		Vector2(960.0, 505.0),
		Vector2(1560.0, 520.0),
		Vector2(660.0, 720.0),
		Vector2(1260.0, 720.0),
	]


## Returns candidate spawn positions along the upper/side borders of the 3x3 grid for minions.
static func get_minion_spawn_anchors() -> Array[Vector2]:
	return [
		Vector2(150.0, 490.0),
		Vector2(1770.0, 490.0),
		Vector2(960.0, 475.0),
		Vector2(150.0, 735.0),
		Vector2(1770.0, 735.0),
		Vector2(660.0, 490.0),
		Vector2(1260.0, 490.0),
	]


## Symmetric pod starting positions inside the full-screen 3x3 grid for 1..8 full pods.
static func get_pod_spawn_positions(pod_count: int) -> Array[Vector2]:
	var count: int = clampi(pod_count, 1, 8)
	var row1_y: float = TIER1_PLATFORM_Y  # 836.0 (3 platforms)
	var row0_y: float = TIER0_PLATFORM_Y  # 656.0 (2 platforms in between)
	var col0_x: float = GRID_LEFT_X + 0.5 * COL_WIDTH  # ~362.7
	var col1_x: float = GRID_LEFT_X + 1.5 * COL_WIDTH  # 960.0
	var col2_x: float = GRID_LEFT_X + 2.5 * COL_WIDTH  # ~1557.3
	var top_left_x: float = GRID_LEFT_X + 1.0 * COL_WIDTH   # ~661.3
	var top_right_x: float = GRID_LEFT_X + 2.0 * COL_WIDTH  # ~1258.7
	match count:
		1:
			return [Vector2(col1_x, GRID_BOTTOM_Y)]
		2:
			return [Vector2(col0_x, GRID_BOTTOM_Y), Vector2(col2_x, GRID_BOTTOM_Y)]
		3:
			return [Vector2(col0_x, GRID_BOTTOM_Y), Vector2(col1_x, GRID_BOTTOM_Y), Vector2(col2_x, GRID_BOTTOM_Y)]
		4:
			return [
				Vector2(col0_x, GRID_BOTTOM_Y),
				Vector2(col2_x, GRID_BOTTOM_Y),
				Vector2(col0_x, row1_y),
				Vector2(col2_x, row1_y),
			]
		5:
			return [
				Vector2(col0_x, GRID_BOTTOM_Y),
				Vector2(col1_x, GRID_BOTTOM_Y),
				Vector2(col2_x, GRID_BOTTOM_Y),
				Vector2(col0_x, row1_y),
				Vector2(col2_x, row1_y),
			]
		6:
			return [
				Vector2(col0_x, GRID_BOTTOM_Y),
				Vector2(col1_x, GRID_BOTTOM_Y),
				Vector2(col2_x, GRID_BOTTOM_Y),
				Vector2(col0_x, row1_y),
				Vector2(col1_x, row1_y),
				Vector2(col2_x, row1_y),
			]
		7:
			return [
				Vector2(col0_x, GRID_BOTTOM_Y),
				Vector2(col1_x, GRID_BOTTOM_Y),
				Vector2(col2_x, GRID_BOTTOM_Y),
				Vector2(col0_x, row1_y),
				Vector2(col1_x, row1_y),
				Vector2(col2_x, row1_y),
				Vector2(top_left_x, row0_y),
			]
		_:
			return [
				Vector2(col0_x, GRID_BOTTOM_Y),
				Vector2(col1_x, GRID_BOTTOM_Y),
				Vector2(col2_x, GRID_BOTTOM_Y),
				Vector2(col0_x, row1_y),
				Vector2(col1_x, row1_y),
				Vector2(col2_x, row1_y),
				Vector2(top_left_x, row0_y),
				Vector2(top_right_x, row0_y),
			]


static func compute_pod_mvp_score(stats: Dictionary, hearts_left: int) -> int:
	var node_hits: int = int(stats.get("node_hits", 0))
	var minion_kills: int = int(stats.get("minion_kills", 0))
	var revives: int = int(stats.get("revives", 0))
	return (
		node_hits * PTS_QI_NODE_HIT
		+ minion_kills * PTS_MINION_KILL
		+ revives * PTS_LOTUS_REVIVE
		+ maxi(0, hearts_left) * PTS_HEART_SURVIVED
	)


## Builds co-op Victory results with individual pod MVP ranking (ties share rank).
static func build_results(
	pod_pids: Dictionary,
	pod_stats: Dictionary,
	pod_hearts: Dictionary,
	pod_hats: Dictionary = {},
) -> MinigameResults:
	var pod_ids: Array[int] = []
	var scores: Dictionary = {}
	for pod_var: Variant in pod_pids.keys():
		var pod_id: int = int(pod_var)
		pod_ids.append(pod_id)
		var st: Dictionary = pod_stats.get(pod_id, {}) as Dictionary
		var h: int = int(pod_hearts.get(pod_id, 0))
		scores[pod_id] = compute_pod_mvp_score(st, h)

	pod_ids.sort_custom(func(a: int, b: int) -> bool:
		var sa: int = int(scores.get(a, 0))
		var sb: int = int(scores.get(b, 0))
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
		var sc: int = int(scores[pod_id])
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
		var st: Dictionary = pod_stats.get(pod_id, {}) as Dictionary
		var h: int = int(pod_hearts.get(pod_id, 0))
		var nh: int = int(st.get("node_hits", 0))
		var mk: int = int(st.get("minion_kills", 0))
		var rv: int = int(st.get("revives", 0))
		var sc: int = int(scores[pod_id])
		var revive_part: String = (" · %d revive" % rv) if rv == 1 else ((" · %d revives" % rv) if rv > 1 else "")
		var detail: String = "Pod %d · %d MVP (%d Qi · %d foes%s · %d♥)" % [pod_id, sc, nh, mk, revive_part, h]
		var pids_arr: Array = pod_pids[pod_id] as Array
		for pid_var: Variant in pids_arr:
			results.detail_text[int(pid_var)] = detail

	if top_pods.size() == 1:
		var win_pod: int = top_pods[0]
		var hat_id: String = String(pod_hats.get(win_pod, ""))
		var hat_label: String = " (%s)" % Players.get_hat_display_name(hat_id) if (hat_id != "" and Players != null) else ""
		results.summary = "Giant Monster Purified! MVP: Pod %d%s (%d pts)!" % [win_pod, hat_label, top_score]
	elif top_pods.size() > 1:
		results.summary = "Giant Monster Purified! Tied MVPs with %d pts!" % top_score
	else:
		results.summary = "Giant Monster Purified!"

	return results


## Builds a zero-point Defeat result when all pods become ghosts and must restart.
static func build_defeat_results(
	pod_pids: Dictionary,
	pod_stats: Dictionary,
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
	results.summary = "All pods fell and became ghosts! Everyone loses (0 pts) — restart to try again!"
	for pod_id: int in pod_ids:
		var st: Dictionary = pod_stats.get(pod_id, {}) as Dictionary
		var nh: int = int(st.get("node_hits", 0))
		var mk: int = int(st.get("minion_kills", 0))
		var pids_arr: Array = pod_pids[pod_id] as Array
		for pid_var: Variant in pids_arr:
			results.detail_text[int(pid_var)] = "Pod %d · %d Qi · %d foes (Ghost)" % [pod_id, nh, mk]
	return results
