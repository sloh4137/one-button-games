class_name ReactionBot
extends RefCounted
## Realistic per-player AI bot for Blocking Arrows (G9).
##
## Each bot receives a distinct reaction-time profile so 1-32 player bot tests
## produce a natural spread of fast cuts, close timed misses, occasional early
## flinches during long bow draws, and occasional no-press misses.

var pid: int = -1
var base_reaction_ms: float = 270.0
var jitter_ms: float = 55.0
var early_flinch_chance: float = 0.06
var no_press_chance: float = 0.05

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _planned_cycle: int = -1
var _will_flinch_early: bool = false
var _flinch_draw_sec: float = -1.0
var _react_go_sec: float = -1.0
var _pressed_this_cycle: bool = false
var _hold_rem: float = 0.0


func _init(p_pid: int, seed_val: int = 0) -> void:
	pid = p_pid
	if seed_val != 0:
		_rng.seed = seed_val
	else:
		_rng.randomize()

	# Spread skill across fast (~220 ms), medium (~370 ms), and slower (~540 ms) bots.
	base_reaction_ms = _rng.randf_range(220.0, 540.0)
	jitter_ms = _rng.randf_range(30.0, 75.0)
	early_flinch_chance = _rng.randf_range(0.03, 0.09)
	no_press_chance = _rng.randf_range(0.02, 0.07)


func plan_cycle(cycle_index: int, draw_duration_sec: float, hit_window_ms: float = ReactionRules.DEFAULT_HIT_WINDOW_MS) -> void:
	_planned_cycle = cycle_index
	_pressed_this_cycle = false
	_hold_rem = 0.0
	_will_flinch_early = false
	_flinch_draw_sec = -1.0
	_react_go_sec = -1.0

	# Slightly higher chance to flinch early when the bow hold lasts > 3 seconds.
	var flinch_prob: float = early_flinch_chance * (1.35 if draw_duration_sec >= 3.0 else 0.75)
	if draw_duration_sec > 1.2 and _rng.randf() < flinch_prob:
		_will_flinch_early = true
		_flinch_draw_sec = _rng.randf_range(0.45, maxf(0.60, draw_duration_sec - 0.18))
		return

	if _rng.randf() < no_press_chance:
		_react_go_sec = -1.0
		return

	# Scale bot reaction slightly if a custom tighter/wider hit window is configured.
	var window_scale: float = clampf(hit_window_ms / ReactionRules.DEFAULT_HIT_WINDOW_MS, 0.25, 1.4)
	var sample_ms: float = (base_reaction_ms + _rng.randf_range(-jitter_ms, jitter_ms)) * window_scale
	# Occasional sleepy/late tap in the 400-1300 ms range so timed misses are visible.
	if _rng.randf() < 0.14:
		sample_ms = _rng.randf_range(hit_window_ms + 45.0, 1250.0)
	_react_go_sec = clampf(sample_ms, 85.0, ReactionRules.MISS_TIMING_WINDOW_MS - 40.0) / 1000.0


## Returns whether this bot's button should be held on this frame.
func decide_held(
	cycle_index: int,
	phase: ReactionRules.CyclePhase,
	phase_elapsed_sec: float,
	delta: float,
) -> bool:
	if _hold_rem > 0.0:
		_hold_rem -= delta
		return _hold_rem > 0.0

	if cycle_index != _planned_cycle or _pressed_this_cycle:
		return false

	if phase == ReactionRules.CyclePhase.DRAW and _will_flinch_early and _flinch_draw_sec >= 0.0:
		if phase_elapsed_sec >= _flinch_draw_sec:
			_pressed_this_cycle = true
			_hold_rem = 0.07
			return true

	if phase == ReactionRules.CyclePhase.GO_ACTIVE and _react_go_sec >= 0.0:
		if phase_elapsed_sec >= _react_go_sec:
			_pressed_this_cycle = true
			_hold_rem = 0.07
			return true

	return false
