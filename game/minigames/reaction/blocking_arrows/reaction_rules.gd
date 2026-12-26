class_name ReactionRules
extends RefCounted
## Pure rules, timing evaluation, cycle schedule, and ranking logic for
## Reaction: Blocking Arrows (Story #3, Milestone G9).
##
## Kept pure and scene-free so both GDScript EditorScript tests and Python
## checks can verify every edge case deterministically.

const DEFAULT_CYCLES: int = 5
const PRACTICE_CYCLES: int = 3

## Default reaction hit window in milliseconds (Artistic Director decision: 450 ms).
## Tunable directly here or overridden via options["hit_window_ms"].
const DEFAULT_HIT_WINDOW_MS: float = 450.0

## Post-GO window during which a late tap displays "Miss · XXX ms" instead of plain "Miss".
const MISS_TIMING_WINDOW_MS: float = 2000.0

## Cycle pacing constants (seconds).
const IDLE_DURATION_SEC: float = 1.20
const DRAW_MIN_SEC: float = 1.00
const DRAW_MAX_SEC: float = 5.00
const POST_RESOLVE_HOLD_SEC: float = 1.15
const POST_TIMEOUT_HOLD_SEC: float = 0.85

enum CyclePhase {
	IDLE,
	DRAW,
	GO_ACTIVE,
	RESULT_HOLD,
}

enum Outcome {
	PENDING,
	HIT,
	MISS_TIMED,
	MISS_NO_PRESS,
	EARLY,
}


## Generates `cycle_count` randomized draw-hold delays in [DRAW_MIN_SEC, DRAW_MAX_SEC].
## When `seed_val != 0`, the sequence is deterministic for reproducible testing.
static func generate_draw_delays(cycle_count: int = DEFAULT_CYCLES, seed_val: int = 0) -> Array[float]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if seed_val != 0:
		rng.seed = seed_val
	else:
		rng.randomize()

	var delays: Array[float] = []
	var n: int = maxi(1, cycle_count)
	for _i: int in range(n):
		delays.append(rng.randf_range(DRAW_MIN_SEC, DRAW_MAX_SEC))
	return delays


## Evaluates a player press arriving `elapsed_ms` milliseconds after "GO" fired.
static func evaluate_post_go_press(
	elapsed_ms: float,
	hit_window_ms: float = DEFAULT_HIT_WINDOW_MS,
	miss_window_ms: float = MISS_TIMING_WINDOW_MS,
) -> Outcome:
	if elapsed_ms < 0.0:
		return Outcome.EARLY
	if elapsed_ms <= hit_window_ms:
		return Outcome.HIT
	if elapsed_ms <= miss_window_ms:
		return Outcome.MISS_TIMED
	return Outcome.MISS_NO_PRESS


## Formats the per-lane feedback label for an arrow cycle outcome.
static func format_outcome_text(outcome: Outcome, reaction_ms: float = -1.0) -> String:
	match outcome:
		Outcome.HIT:
			return "Hit! %d ms" % roundi(maxf(0.0, reaction_ms))
		Outcome.MISS_TIMED:
			return "Miss · %d ms" % roundi(maxf(0.0, reaction_ms))
		Outcome.MISS_NO_PRESS:
			return "Miss"
		Outcome.EARLY:
			return "Early!"
		_:
			return ""


## Computes a player's tie-breaker average reaction time in ms.
## - If they landed >= 1 hit, returns the mean of their hit timings.
## - Otherwise, if they had >= 1 timed post-GO miss (<= 2000 ms), returns the mean of those.
## - Otherwise returns INF (ranks behind players who had a timed press).
static func compute_tiebreak_avg_ms(stat: Dictionary) -> float:
	var hit_times_var: Variant = stat.get("hit_times_ms", [])
	if hit_times_var is Array and not (hit_times_var as Array).is_empty():
		var total: float = 0.0
		var arr: Array = hit_times_var as Array
		for t_var: Variant in arr:
			total += float(t_var)
		return total / float(arr.size())

	var miss_times_var: Variant = stat.get("miss_times_ms", [])
	if miss_times_var is Array and not (miss_times_var as Array).is_empty():
		var total_m: float = 0.0
		var arr_m: Array = miss_times_var as Array
		for t_var: Variant in arr_m:
			total_m += float(t_var)
		return total_m / float(arr_m.size())

	return INF


## Builds normalized MinigameResults from `active_pids` and `player_stats`.
## Each entry in `player_stats[pid]` is expected to have:
##   { "hits": int, "hit_times_ms": Array[float], "miss_times_ms": Array[float], "early_count": int }
## Ranking rule (Artistic Director decision):
##   1. Most arrows cut (`hits`, descending)
##   2. Fastest average reaction time (`compute_tiebreak_avg_ms`, ascending; rounded to 1 ms for ties)
static func build_results(
	active_pids: Array[int],
	player_stats: Dictionary,
	total_cycles: int = DEFAULT_CYCLES,
) -> MinigameResults:
	var results: MinigameResults = MinigameResults.new()
	results.is_team_game = false

	var entries: Array[Dictionary] = []
	for pid: int in active_pids:
		var st: Dictionary = player_stats.get(pid, {}) as Dictionary
		var hits: int = int(st.get("hits", 0))
		var avg_ms: float = compute_tiebreak_avg_ms(st)
		var sort_avg: int = 999999 if is_inf(avg_ms) else roundi(avg_ms)
		entries.append({
			"pid": pid,
			"hits": hits,
			"avg_ms": avg_ms,
			"sort_avg": sort_avg,
		})

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ha: int = int(a["hits"])
		var hb: int = int(b["hits"])
		if ha != hb:
			return ha > hb
		var aa: int = int(a["sort_avg"])
		var ab: int = int(b["sort_avg"])
		if aa != ab:
			return aa < ab
		return int(a["pid"]) < int(b["pid"])
	)

	var current_rank: int = 1
	for i: int in range(entries.size()):
		var e: Dictionary = entries[i]
		if i > 0:
			var prev: Dictionary = entries[i - 1]
			var same_hits: bool = int(e["hits"]) == int(prev["hits"])
			var same_avg: bool = int(e["sort_avg"]) == int(prev["sort_avg"])
			if not (same_hits and same_avg):
				current_rank = i + 1

		var pid: int = int(e["pid"])
		var hits: int = int(e["hits"])
		var avg_ms: float = float(e["avg_ms"])
		var detail: String
		if is_inf(avg_ms):
			detail = "%d/%d · no tap" % [hits, total_cycles]
		elif hits > 0:
			detail = "%d/%d · avg %d ms" % [hits, total_cycles, roundi(avg_ms)]
		else:
			detail = "%d/%d · miss avg %d ms" % [hits, total_cycles, roundi(avg_ms)]
		results.set_placement(pid, current_rank, detail)

	if not entries.is_empty():
		var top: Dictionary = entries[0]
		var top_hits: int = int(top["hits"])
		if top_hits > 0:
			results.summary = "Best reflex: %d/%d arrows cut (avg %d ms)!" % [
				top_hits,
				total_cycles,
				roundi(float(top["avg_ms"])),
			]
		else:
			results.summary = "Tough arrows — no clean cuts this round!"
	else:
		results.summary = "Blocking Arrows complete!"

	return results
