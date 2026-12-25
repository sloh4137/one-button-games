class_name RhythmBot
extends RefCounted
## Rhythm-aware bot for testing 1-32 players in Cutting Logs & Cultivating Qi.
##
## Each bot receives a distinct skill profile (timing precision, occasional miss
## chance, and small bomb-bait chance) so large bot parties produce realistic
## point spreads on the scoreboard.

var pid: int = -1
var lane_index: int = 0
var timing_sigma_sec: float = 0.055
var miss_prob: float = 0.06
var bomb_bait_prob: float = 0.08

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## note.id -> float (planned press time in seconds, or -1.0 to intentionally skip)
var _plan: Dictionary = {}
var _triggered_ids: Dictionary = {}
var _hold_rem: float = 0.0


func _init(p_pid: int, p_lane_index: int = 0, p_seed: int = 0) -> void:
	pid = p_pid
	lane_index = clampi(p_lane_index, 0, 3)
	if p_seed != 0:
		_rng.seed = p_seed
	else:
		_rng.randomize()

	# Varied skill distribution across bots so podium & rankings feel authentic.
	var skill: float = _rng.randf()
	timing_sigma_sec = lerpf(0.028, 0.095, 1.0 - skill)
	miss_prob = lerpf(0.02, 0.14, 1.0 - skill)
	bomb_bait_prob = lerpf(0.03, 0.18, 1.0 - skill)


## Returns whether this bot should currently be holding its button at `current_sec`.
func decide_held(
	current_sec: float,
	lane_notes: Array,
	resolved_map: Dictionary,
	track: RhythmTrack,
	delta: float,
) -> bool:
	if _hold_rem > 0.0:
		_hold_rem = maxf(0.0, _hold_rem - delta)
		if _hold_rem > 0.0:
			return true

	for n_var: Variant in lane_notes:
		var note: RhythmChart.Note = n_var as RhythmChart.Note
		if note == null or resolved_map.has(note.id) or _triggered_ids.has(note.id):
			continue
		var note_sec: float = track.beat_to_sec(note.hit_beat)
		if note_sec > current_sec + 0.35:
			break
		if note_sec < current_sec - 0.22:
			continue

		if not _plan.has(note.id):
			_plan[note.id] = _plan_press_time(note, note_sec)

		var target_sec: float = float(_plan[note.id])
		if target_sec < 0.0:
			continue
		if current_sec >= target_sec:
			_triggered_ids[note.id] = true
			_hold_rem = 0.075
			return true

	return false


func _plan_press_time(note: RhythmChart.Note, note_sec: float) -> float:
	if note.kind == RhythmChart.NoteKind.BOMB:
		if _rng.randf() < bomb_bait_prob:
			var jitter: float = _rng.randf_range(-0.08, 0.08)
			return note_sec + jitter
		return -1.0

	if _rng.randf() < miss_prob:
		return -1.0

	# Approximate Gaussian via Box-Muller / sum of uniforms, clamped to playable window.
	var u: float = (_rng.randf() + _rng.randf() + _rng.randf()) / 3.0 - 0.5
	var offset: float = clampf(u * timing_sigma_sec * 3.8, -0.18, 0.18)
	return note_sec + offset
