class_name RhythmChart
extends RefCounted
## Seeded, 4/4 measure-aligned beat chart generator (game-plan Section 6b).
##
## Every note is stored in BEATS so the same chart automatically adapts to any
## 4/4 RhythmTrack BPM. All pod sub-windows share the exact same seed/chart.
##
## Measure alignment (4 beats per measure, 1-indexed beats 1, 2, 3, 4):
##   - Waits `wait_beats_before_throw` (default 8 beats = 2 full measures) before
##     the NPC throws the very first log.
##   - `travel_beats = 4.0` (1 full measure): a log thrown on Beat k of Measure M
##     lands right on Beat k of Measure M+1 (classic call-and-response feel!).
##   - Every wave starts strictly on Beat 1 of a 4-beat measure (`measure * 4`).
##
## Choreography patterns across the 4 pod lanes (0=top .. 3=bottom), showing
## which 1-indexed beat of the 4/4 measure each lane lands on:
##   - ALL (1 1 1 1): all 4 lanes on Beat 1               -> offsets [0, 0, 0, 0]
##   - 1 2 3 4:       top-to-bottom across Beats 1-2-3-4  -> offsets [0, 1, 2, 3]
##   - 4 3 2 1:       bottom-to-top across Beats 1-2-3-4  -> offsets [3, 2, 1, 0]
##   - 1 1 3 3:       top pair Beat 1, bottom pair Beat 3 -> offsets [0, 0, 2, 2]
##   - 3 3 1 1:       bottom pair Beat 1, top pair Beat 3 -> offsets [2, 2, 0, 0]
##   - 1 3 1 3:       odd lanes Beat 1, even lanes Beat 3 -> offsets [0, 2, 0, 2]
##   - 3 1 3 1:       even lanes Beat 1, odd lanes Beat 3 -> offsets [2, 0, 2, 0]
##
## Fairness guarantee:
##   Every generated Cutting Logs chart gives all 4 canonical lanes (0..3) the
##   EXACT same total number of logs and the EXACT same total number of bombs,
##   so individual scoring is 100% fair across both full pods and partial pods.

enum NoteKind {
	LOG,
	BOMB,
}

enum PatternKind {
	ALL,
	CASCADE_1234,
	CASCADE_4321,
	PAIRS_1133,
	PAIRS_3311,
	ALT_1313,
	ALT_3131,
}

const PATTERN_NAMES: Dictionary = {
	PatternKind.ALL: "ALL",
	PatternKind.CASCADE_1234: "1 2 3 4",
	PatternKind.CASCADE_4321: "4 3 2 1",
	PatternKind.PAIRS_1133: "1 1 3 3",
	PatternKind.PAIRS_3311: "3 3 1 1",
	PatternKind.ALT_1313: "1 3 1 3",
	PatternKind.ALT_3131: "3 1 3 1",
}

const BEATS_PER_MEASURE: float = 4.0
const DEFAULT_WAIT_BEATS: float = 8.0
const DEFAULT_TRAVEL_BEATS: float = 4.0


class Note extends RefCounted:
	var id: int = 0
	var lane_index: int = 0       # 0..3 canonical slot (matches player.button_index)
	var hit_beat: float = 0.0
	var spawn_beat: float = 0.0
	var travel_beats: float = DEFAULT_TRAVEL_BEATS
	var kind: NoteKind = NoteKind.LOG
	var pattern: PatternKind = PatternKind.ALL
	var pattern_name: String = "ALL"
	var wave_index: int = 0


var chart_seed: int = 0
var wait_beats: float = DEFAULT_WAIT_BEATS
var travel_beats: float = DEFAULT_TRAVEL_BEATS
var notes: Array[Note] = []
## lane_index (0..3) -> Array[Note] sorted by hit_beat ascending
var notes_by_lane: Dictionary = { 0: [], 1: [], 2: [], 3: [] }
var first_spawn_beat: float = INF
var last_hit_beat: float = 0.0
var patterns_used: Dictionary = {}


## Generates a deterministic, 4/4 measure-aligned Cutting Logs chart.
## Waits `p_wait_beats` (default 8 beats = 2 full measures) before the first throw;
## each log flies for `p_travel_beats` (default 4 beats = 1 full measure) so every
## throw and every hit lands squarely on Beats 1, 2, 3, or 4 of its measure.
static func generate_cutting_logs_chart(
	p_seed: int,
	total_beats: float,
	p_wait_beats: float = DEFAULT_WAIT_BEATS,
	p_travel_beats: float = DEFAULT_TRAVEL_BEATS,
) -> RhythmChart:
	var chart: RhythmChart = RhythmChart.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if p_seed == 0:
		rng.randomize()
		chart.chart_seed = int(rng.randi() & 0x7FFFFFFF)
		if chart.chart_seed == 0:
			chart.chart_seed = 1
		rng.seed = chart.chart_seed
	else:
		chart.chart_seed = p_seed
		rng.seed = p_seed

	# Snap wait and travel to clean 4/4 measure phrasing so Beat 1 always stays Beat 1.
	chart.wait_beats = maxf(BEATS_PER_MEASURE, ceilf(p_wait_beats / BEATS_PER_MEASURE) * BEATS_PER_MEASURE)
	chart.travel_beats = maxf(BEATS_PER_MEASURE, roundf(p_travel_beats / BEATS_PER_MEASURE) * BEATS_PER_MEASURE)

	var first_hit_measure_beat: float = chart.wait_beats + chart.travel_beats
	var end_hit_beat: float = maxf(first_hit_measure_beat + 8.0, floorf((total_beats - 1.0) / BEATS_PER_MEASURE) * BEATS_PER_MEASURE)

	var wave_plan: Array[Dictionary] = []
	var mandatory_patterns: Array[PatternKind] = [
		PatternKind.ALL,
		PatternKind.CASCADE_1234,
		PatternKind.CASCADE_4321,
		PatternKind.PAIRS_1133,
		PatternKind.PAIRS_3311,
		PatternKind.ALT_1313,
		PatternKind.ALT_3131,
	]

	# Decide how many early waves use relaxed 2-measure call-and-response spacing
	# before tightening into continuous 1-measure back-to-back grooves.
	var playable_measures: int = maxi(4, int(floor((end_hit_beat - first_hit_measure_beat) / BEATS_PER_MEASURE)))
	var relaxed_wave_count: int = 2 if playable_measures <= 12 else 4

	var cur_measure_beat: float = first_hit_measure_beat
	var wave_idx: int = 0
	var last_pattern: int = -1

	while cur_measure_beat + 3.0 <= end_hit_beat:
		var pat: PatternKind
		if wave_idx < mandatory_patterns.size():
			pat = mandatory_patterns[wave_idx]
		else:
			pat = _pick_weighted_pattern(rng, last_pattern)
		last_pattern = int(pat)

		var offsets: Array[float] = pattern_beat_offsets(pat)
		wave_plan.append({
			"wave_index": wave_idx,
			"start_beat": cur_measure_beat,
			"pattern": pat,
			"offsets": offsets,
		})

		# Early waves: 2 measures (8 beats: throw bar -> slice bar -> next throw bar).
		# Later waves: 1 measure (4 beats: continuous 4/4 measure-by-measure groove!).
		var step_measures: float = 2.0 if wave_idx < relaxed_wave_count else 1.0
		cur_measure_beat += step_measures * BEATS_PER_MEASURE
		wave_idx += 1

	# Assign bomb masks fairly so every canonical lane (0, 1, 2, 3) gets the EXACT
	# same total number of logs and exact same total number of bombs!
	var bomb_masks: Array[Array] = []
	for _i: int in range(wave_plan.size()):
		bomb_masks.append([false, false, false, false])

	var eligible_indices: Array[int] = []
	for i: int in range(2, wave_plan.size()):
		eligible_indices.append(i)

	# 1. Full-pod bomb waves (all 4 lanes get bombs on the 4/4 pattern — dramatic fake-out!)
	var full_bomb_used: Dictionary = {}
	if eligible_indices.size() >= 3:
		var first_full_idx: int = eligible_indices[mini(1, eligible_indices.size() - 1)]
		bomb_masks[first_full_idx] = [true, true, true, true]
		full_bomb_used[first_full_idx] = true
	if eligible_indices.size() >= 10:
		var second_full_idx: int = eligible_indices[int(eligible_indices.size() * 0.68)]
		if not full_bomb_used.has(second_full_idx) and not full_bomb_used.has(second_full_idx - 1):
			bomb_masks[second_full_idx] = [true, true, true, true]
			full_bomb_used[second_full_idx] = true

	# 2. Balanced single-lane bomb cycles in groups of 4 waves (1 bomb per lane 0..3)
	var single_candidates: Array[int] = []
	for idx: int in eligible_indices:
		if not full_bomb_used.has(idx):
			single_candidates.append(idx)

	var num_cycles: int = int(floor(float(single_candidates.size()) * 0.45 / 4.0))
	if num_cycles == 0 and single_candidates.size() >= 4:
		num_cycles = 1

	var chosen_single_waves: Array[int] = _sample_indices(rng, single_candidates, num_cycles * 4)
	for c: int in range(num_cycles):
		var lane_perm: Array[int] = [0, 1, 2, 3]
		_shuffle_ints(rng, lane_perm)
		for k: int in range(4):
			var w_i: int = chosen_single_waves[c * 4 + k]
			var target_lane: int = lane_perm[k]
			(bomb_masks[w_i] as Array)[target_lane] = true

	# Emit concrete Note objects aligned strictly to integer beats of 4/4 measures.
	var next_note_id: int = 0
	for i: int in range(wave_plan.size()):
		var wp: Dictionary = wave_plan[i]
		var w_idx: int = int(wp["wave_index"])
		var start_b: float = float(wp["start_beat"])
		var pat: PatternKind = wp["pattern"] as PatternKind
		var pat_name: String = String(PATTERN_NAMES.get(pat, "ALL"))
		var offsets: Array = wp["offsets"] as Array
		var bmask: Array = bomb_masks[i]

		chart.patterns_used[pat_name] = int(chart.patterns_used.get(pat_name, 0)) + 1

		for lane_i: int in range(4):
			var n: Note = Note.new()
			n.id = next_note_id
			next_note_id += 1
			n.lane_index = lane_i
			n.hit_beat = start_b + float(offsets[lane_i])
			n.travel_beats = chart.travel_beats
			n.spawn_beat = n.hit_beat - n.travel_beats
			n.kind = NoteKind.BOMB if bool(bmask[lane_i]) else NoteKind.LOG
			n.pattern = pat
			n.pattern_name = pat_name
			n.wave_index = w_idx

			chart.notes.append(n)
			(chart.notes_by_lane[lane_i] as Array).append(n)
			chart.first_spawn_beat = minf(chart.first_spawn_beat, n.spawn_beat)
			chart.last_hit_beat = maxf(chart.last_hit_beat, n.hit_beat)

	chart.notes.sort_custom(func(a: Note, b: Note) -> bool:
		if not is_equal_approx(a.hit_beat, b.hit_beat):
			return a.hit_beat < b.hit_beat
		return a.lane_index < b.lane_index
	)
	for lane_i: int in range(4):
		var arr: Array = chart.notes_by_lane[lane_i] as Array
		arr.sort_custom(func(a: Note, b: Note) -> bool:
			return a.hit_beat < b.hit_beat
		)

	return chart


## Generates a calming, deterministic Cultivating Qi chart (Story #4 — 30s break).
## Shared across all players on screen (tap-only, zero bombs, all notes on lane 0):
##   - Breaths align STRICTLY to the downbeat (Beat 1 of every 4/4 measure).
##   - Waits `p_wait_beats` (default 8 beats = 2 full 4/4 measures) before the
##     first converging circle spawns (`spawn_beat = 8.0`).
##   - `p_travel_beats` defaults to 4.0 beats (1 full measure) so circles appear
##     early and breathe smoothly inward from one downbeat to the next!
static func generate_cultivating_qi_chart(
	p_seed: int,
	total_beats: float,
	p_wait_beats: float = DEFAULT_WAIT_BEATS,
	p_travel_beats: float = DEFAULT_TRAVEL_BEATS,
) -> RhythmChart:
	var chart: RhythmChart = RhythmChart.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	if p_seed == 0:
		rng.randomize()
		chart.chart_seed = int(rng.randi() & 0x7FFFFFFF)
		if chart.chart_seed == 0:
			chart.chart_seed = 1
		rng.seed = chart.chart_seed
	else:
		chart.chart_seed = p_seed
		rng.seed = p_seed

	chart.wait_beats = maxf(BEATS_PER_MEASURE, ceilf(p_wait_beats / BEATS_PER_MEASURE) * BEATS_PER_MEASURE)
	chart.travel_beats = maxf(BEATS_PER_MEASURE, roundf(p_travel_beats / BEATS_PER_MEASURE) * BEATS_PER_MEASURE)

	# First downbeat hit lands cleanly on Beat 1 after wait_beats + travel_beats (beat 12.0).
	var first_hit_measure_beat: float = ceilf((chart.wait_beats + chart.travel_beats) / BEATS_PER_MEASURE) * BEATS_PER_MEASURE
	var end_hit_beat: float = maxf(first_hit_measure_beat + 4.0, floorf((total_beats - 1.0) / BEATS_PER_MEASURE) * BEATS_PER_MEASURE)

	var cur_measure_beat: float = first_hit_measure_beat
	var wave_idx: int = 0
	var next_note_id: int = 0

	while cur_measure_beat <= end_hit_beat + 0.001:
		var n: Note = Note.new()
		n.id = next_note_id
		next_note_id += 1
		n.lane_index = 0
		n.hit_beat = cur_measure_beat
		n.travel_beats = chart.travel_beats
		n.spawn_beat = n.hit_beat - n.travel_beats
		n.kind = NoteKind.LOG
		n.pattern = PatternKind.ALL
		n.pattern_name = "DOWNBEAT"
		n.wave_index = wave_idx

		chart.notes.append(n)
		(chart.notes_by_lane[0] as Array).append(n)
		chart.patterns_used["DOWNBEAT"] = int(chart.patterns_used.get("DOWNBEAT", 0)) + 1
		chart.first_spawn_beat = minf(chart.first_spawn_beat, n.spawn_beat)
		chart.last_hit_beat = maxf(chart.last_hit_beat, n.hit_beat)

		cur_measure_beat += BEATS_PER_MEASURE
		wave_idx += 1

	return chart


## Exact 0-indexed beat offsets within a 4-beat measure (Beat 1=0, Beat 2=1, Beat 3=2, Beat 4=3).
static func pattern_beat_offsets(pat: PatternKind) -> Array[float]:
	match pat:
		PatternKind.ALL:
			return [0.0, 0.0, 0.0, 0.0]
		PatternKind.CASCADE_1234:
			return [0.0, 1.0, 2.0, 3.0]
		PatternKind.CASCADE_4321:
			return [3.0, 2.0, 1.0, 0.0]
		PatternKind.PAIRS_1133:
			return [0.0, 0.0, 2.0, 2.0]
		PatternKind.PAIRS_3311:
			return [2.0, 2.0, 0.0, 0.0]
		PatternKind.ALT_1313:
			return [0.0, 2.0, 0.0, 2.0]
		PatternKind.ALT_3131:
			return [2.0, 0.0, 2.0, 0.0]
		_:
			return [0.0, 0.0, 0.0, 0.0]


func get_lane_notes(lane_index: int) -> Array:
	var idx: int = clampi(lane_index, 0, 3)
	return notes_by_lane.get(idx, []) as Array


func get_lane_counts() -> Dictionary:
	var out: Dictionary = {}
	for lane_i: int in range(4):
		var logs: int = 0
		var bombs: int = 0
		for n_var: Variant in (notes_by_lane[lane_i] as Array):
			var n: Note = n_var as Note
			if n.kind == NoteKind.BOMB:
				bombs += 1
			else:
				logs += 1
		out[lane_i] = { "logs": logs, "bombs": bombs }
	return out


static func _pick_weighted_pattern(rng: RandomNumberGenerator, last_pattern: int) -> PatternKind:
	var pool: Array[Dictionary] = [
		{ "pat": PatternKind.ALL, "w": 16.0 },
		{ "pat": PatternKind.CASCADE_1234, "w": 16.0 },
		{ "pat": PatternKind.CASCADE_4321, "w": 16.0 },
		{ "pat": PatternKind.PAIRS_1133, "w": 14.0 },
		{ "pat": PatternKind.PAIRS_3311, "w": 14.0 },
		{ "pat": PatternKind.ALT_1313, "w": 14.0 },
		{ "pat": PatternKind.ALT_3131, "w": 14.0 },
	]
	var total_w: float = 0.0
	for item: Dictionary in pool:
		var w: float = float(item["w"])
		if int(item["pat"]) == last_pattern:
			w *= 0.30
		item["eff_w"] = w
		total_w += w

	var roll: float = rng.randf_range(0.0, total_w)
	var acc: float = 0.0
	for item: Dictionary in pool:
		acc += float(item["eff_w"])
		if roll <= acc:
			return item["pat"] as PatternKind
	return PatternKind.ALL


static func _sample_indices(rng: RandomNumberGenerator, pool: Array[int], count: int) -> Array[int]:
	var copy: Array[int] = pool.duplicate()
	_shuffle_ints(rng, copy)
	var out: Array[int] = []
	for i: int in range(mini(count, copy.size())):
		out.append(copy[i])
	out.sort()
	return out


static func _shuffle_ints(rng: RandomNumberGenerator, arr: Array[int]) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: int = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
