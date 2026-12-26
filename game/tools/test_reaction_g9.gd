@tool
extends EditorScript
## G9 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. ReactionRules draw-delay schedule bounds [1.0s, 5.0s] and determinism.
##   2. Post-GO press evaluation: <= 450ms HIT, 450..2000ms MISS_TIMED, > 2000ms MISS_NO_PRESS.
##   3. Outcome formatting ("Hit! 214 ms", "Miss · 412 ms", "Miss", "Early!").
##   4. Ranking by most arrows cut, breaking ties by fastest average reaction time,
##      and exact Mario Kart points computation.
##   5. Embedded wall arrows persist across multiple cycles in BlockingArrowsLane.
##   6. All G9 scenes, resources, and placeholder PNGs load cleanly.

const INFO_PATH: String = "res://minigames/reaction/blocking_arrows/info.tres"
const SCENE_PATH: String = "res://minigames/reaction/blocking_arrows/blocking_arrows.tscn"
const LANE_PATH: String = "res://minigames/reaction/blocking_arrows/blocking_arrows_lane.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_draw_schedule()
	_test_timing_evaluation_and_formatting()
	_test_ranking_and_points()
	_test_embedded_wall_persistence()
	_test_resources_and_placeholders()

	if _failures == 0:
		print("test_reaction_g9: ALL CHECKS PASSED")
	else:
		push_error("test_reaction_g9: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_draw_schedule() -> void:
	var d1: Array[float] = ReactionRules.generate_draw_delays(5, 2027)
	var d2: Array[float] = ReactionRules.generate_draw_delays(5, 2027)
	_expect(d1.size() == 5 and d2.size() == 5, "Default draw schedule produces 5 cycles")
	for i: int in range(5):
		_expect(is_equal_approx(d1[i], d2[i]), "Seeded draw delay %d is deterministic" % i)
		_expect(d1[i] >= ReactionRules.DRAW_MIN_SEC and d1[i] <= ReactionRules.DRAW_MAX_SEC, "Delay %.2fs is in [1.0, 5.0]" % d1[i])


func _test_timing_evaluation_and_formatting() -> void:
	_expect(ReactionRules.evaluate_post_go_press(0.0) == ReactionRules.Outcome.HIT, "0 ms is HIT")
	_expect(ReactionRules.evaluate_post_go_press(320.0) == ReactionRules.Outcome.HIT, "320 ms is HIT")
	_expect(ReactionRules.evaluate_post_go_press(450.0) == ReactionRules.Outcome.HIT, "450 ms boundary is HIT")
	_expect(ReactionRules.evaluate_post_go_press(451.0) == ReactionRules.Outcome.MISS_TIMED, "451 ms is MISS_TIMED")
	_expect(ReactionRules.evaluate_post_go_press(2000.0) == ReactionRules.Outcome.MISS_TIMED, "2000 ms boundary is MISS_TIMED")
	_expect(ReactionRules.evaluate_post_go_press(2001.0) == ReactionRules.Outcome.MISS_NO_PRESS, "2001 ms is MISS_NO_PRESS")
	_expect(ReactionRules.evaluate_post_go_press(-10.0) == ReactionRules.Outcome.EARLY, "Negative ms is EARLY")

	_expect(ReactionRules.format_outcome_text(ReactionRules.Outcome.HIT, 214.4) == "Hit! 214 ms", "Hit label includes timing")
	_expect(ReactionRules.format_outcome_text(ReactionRules.Outcome.MISS_TIMED, 412.6) == "Miss · 413 ms", "Timed miss label includes timing")
	_expect(ReactionRules.format_outcome_text(ReactionRules.Outcome.MISS_NO_PRESS) == "Miss", "No-press miss omits timing")
	_expect(ReactionRules.format_outcome_text(ReactionRules.Outcome.EARLY) == "Early!", "Early label is 'Early!'")


func _test_ranking_and_points() -> void:
	# 4 players:
	# - pid 0: 4 hits, avg 240 ms -> 2nd (beaten on tiebreak by pid 1!)
	# - pid 1: 4 hits, avg 195 ms -> 1st
	# - pid 2: 2 hits, avg 210 ms -> 3rd
	# - pid 3: 0 hits, no presses -> 4th
	var stats: Dictionary = {
		0: {"hits": 4, "hit_times_ms": [230.0, 250.0, 240.0, 240.0], "miss_times_ms": [], "early_count": 0},
		1: {"hits": 4, "hit_times_ms": [190.0, 200.0, 195.0, 195.0], "miss_times_ms": [], "early_count": 0},
		2: {"hits": 2, "hit_times_ms": [200.0, 220.0], "miss_times_ms": [450.0], "early_count": 1},
		3: {"hits": 0, "hit_times_ms": [], "miss_times_ms": [], "early_count": 0},
	}
	var res: MinigameResults = ReactionRules.build_results([0, 1, 2, 3], stats, 5)
	var norm: Dictionary = res.get_normalized_placements()
	var pts: Dictionary = res.compute_points()

	_expect(int(norm[1]) == 1 and int(pts[1]) == 7, "Faster 4-hit player takes 1st (7 pts)")
	_expect(int(norm[0]) == 2 and int(pts[0]) == 4, "Slower 4-hit player takes 2nd (4 pts)")
	_expect(int(norm[2]) == 3 and int(pts[2]) == 2, "2-hit player takes 3rd (2 pts)")
	_expect(int(norm[3]) == 4 and int(pts[3]) == 1, "0-hit player takes 4th (1 pt)")


func _test_embedded_wall_persistence() -> void:
	var lane: BlockingArrowsLane = BlockingArrowsLane.new()
	lane.configure_cycles(5)
	lane.embed_arrow_in_wall(0, ReactionRules.Outcome.MISS_TIMED, 450.0)
	lane.begin_idle(1)
	lane.embed_arrow_in_wall(1, ReactionRules.Outcome.MISS_NO_PRESS)
	lane.begin_idle(2)
	lane.show_hit_cut(2, 210.0)
	lane.begin_idle(3)
	lane.embed_arrow_in_wall(3, ReactionRules.Outcome.EARLY)
	_expect(lane.get_embedded_arrow_count() == 3, "Missed/early arrows stay embedded in the wall across cycles (got %d)" % lane.get_embedded_arrow_count())
	lane.free()


func _test_resources_and_placeholders() -> void:
	for p: String in [
		INFO_PATH,
		SCENE_PATH,
		LANE_PATH,
		"res://art/background/blocking_arrows_bg.png",
		"res://art/objects/blocking_arrows_wall.png",
		"res://art/objects/blocking_arrows_instructor_idle.png",
		"res://art/objects/blocking_arrows_instructor_draw.png",
		"res://art/objects/blocking_arrows_instructor_fire.png",
		"res://art/objects/blocking_arrows_arrow.png",
		"res://art/objects/blocking_arrows_arrow_half_front.png",
		"res://art/objects/blocking_arrows_arrow_half_back.png",
		"res://art/objects/blocking_arrows_slash.png",
		"res://art/ui/blocking_arrows_title_card.png",
		"res://art/ui/blocking_arrows_icon.png",
	]:
		_expect(ResourceLoader.exists(p), "Resource exists: %s" % p)
