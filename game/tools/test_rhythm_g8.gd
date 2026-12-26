@tool
extends EditorScript
## G8 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. RhythmTrack beat <-> second conversion across constant BPM, first-beat
##      offset, and mid-song tempo changes.
##   2. RhythmJudge hit windows (PERFECT / GOOD / BAD / MISS / BOMB -1) and
##      closest-unresolved note matching.
##   3. RhythmChart determinism (shared seed), all 7 choreography patterns, and
##      exact fairness across all 4 canonical lanes (identical log & bomb counts).
##   4. CuttingLogsPod parabolic throw arc math (u=0 hand, u=0.5 apex, u=1 hit zone).
##   5. SplitScreen pod grouping & CuttingLogs.build_results() individual scoring.
##   6. Placeholder textures, scenes, and MinigameInfo load cleanly.

const CUTTING_LOGS_INFO_PATH: String = "res://minigames/rhythm/cutting_logs/info.tres"
const CUTTING_LOGS_SCENE_PATH: String = "res://minigames/rhythm/cutting_logs/cutting_logs.tscn"
const CUTTING_LOGS_POD_PATH: String = "res://minigames/rhythm/cutting_logs/cutting_logs_pod.tscn"
const CULTIVATING_QI_INFO_PATH: String = "res://minigames/rhythm/cultivating_qi/info.tres"
const CULTIVATING_QI_SCENE_PATH: String = "res://minigames/rhythm/cultivating_qi/cultivating_qi.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_rhythm_track_bpm_and_tempo_changes()
	_test_rhythm_judge_windows_and_bombs()
	_test_rhythm_chart_patterns_and_fairness()
	_test_throw_arc_geometry()
	_test_cultivating_qi_chart_and_layout()
	_test_pod_grouping_and_results()
	_test_resources_and_placeholders()

	if _failures == 0:
		print("test_rhythm_g8: ALL CHECKS PASSED")
	else:
		push_error("test_rhythm_g8: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_rhythm_track_bpm_and_tempo_changes() -> void:
	var t120: RhythmTrack = RhythmTrack.create_default(120.0, 4, 4.0)
	t120.first_beat_offset_sec = 0.25
	_expect(absf(t120.beat_to_sec(0.0) - 0.25) < 0.0001, "Beat 0 maps to first_beat_offset_sec")
	_expect(absf(t120.beat_to_sec(8.0) - 4.25) < 0.0001, "120 BPM beat 8 -> 4.25s")
	_expect(absf(t120.sec_to_beat(4.25) - 8.0) < 0.0001, "120 BPM sec_to_beat inverse exact")

	# Mid-song tempo change: 100 BPM for beats 0..8 (4.8s), then 150 BPM for beats 8..16 (+3.2s = 8.0s)
	var tvar: RhythmTrack = RhythmTrack.create_default(100.0, 4, 4.0)
	tvar.tempo_changes = [{ "beat": 8.0, "bpm": 150.0 }]
	_expect(absf(tvar.beat_to_sec(8.0) - 4.8) < 0.001, "Tempo change start beat 8 -> 4.8s")
	_expect(absf(tvar.beat_to_sec(16.0) - 8.0) < 0.001, "Tempo change beat 16 -> 8.0s")
	_expect(absf(tvar.sec_to_beat(8.0) - 16.0) < 0.001, "Tempo change inverse exact")


func _test_rhythm_judge_windows_and_bombs() -> void:
	_expect(RhythmJudge.grade_log_offset(0.02) == RhythmJudge.Grade.PERFECT, "20ms -> PERFECT")
	_expect(RhythmJudge.grade_log_offset(-0.09) == RhythmJudge.Grade.GOOD, "-90ms -> GOOD")
	_expect(RhythmJudge.grade_log_offset(0.16) == RhythmJudge.Grade.BAD, "160ms -> BAD")
	_expect(RhythmJudge.grade_log_offset(0.28) == RhythmJudge.Grade.NONE, "280ms -> outside window")
	_expect(RhythmJudge.points_for_grade(RhythmJudge.Grade.BOMB_HIT) == -1, "Bomb hit deducts 1 point")

	var tr: RhythmTrack = RhythmTrack.create_default(120.0)
	var bomb: RhythmChart.Note = RhythmChart.Note.new()
	bomb.id = 99
	bomb.lane_index = 0
	bomb.hit_beat = 4.0
	bomb.kind = RhythmChart.NoteKind.BOMB
	var res: Dictionary = RhythmJudge.evaluate_lane_press([bomb], {}, 2.02, tr)
	_expect(bool(res["matched"]) and res["grade"] == RhythmJudge.Grade.BOMB_HIT and int(res["points"]) == -1, "Pressing on a bomb triggers BOMB_HIT (-1 pt)")


func _test_rhythm_chart_patterns_and_fairness() -> void:
	var c1: RhythmChart = RhythmChart.generate_cutting_logs_chart(2027, 100.0, 8.0, 4.0)
	var c2: RhythmChart = RhythmChart.generate_cutting_logs_chart(2027, 100.0, 8.0, 4.0)
	_expect(c1.notes.size() == c2.notes.size() and c1.notes.size() >= 40, "Shared seed produces deterministic chart")
	_expect(c1.first_spawn_beat >= 8.0, "Waits at least 8 beats before throwing the first log")

	for pat_name: String in ["ALL", "1 2 3 4", "4 3 2 1", "1 1 3 3", "3 3 1 1", "1 3 1 3", "3 1 3 1"]:
		_expect(c1.patterns_used.has(pat_name), "Full round includes 4/4 pattern '%s'" % pat_name)

	for n: RhythmChart.Note in c1.notes:
		_expect(is_equal_approx(n.hit_beat, roundf(n.hit_beat)), "Note hit_beat lands on integer 4/4 beat")
		_expect(is_equal_approx(n.hit_beat - n.spawn_beat, 4.0), "Note flies for 1 full 4-beat measure")

	var counts: Dictionary = c1.get_lane_counts()
	var base_logs: int = int((counts[0] as Dictionary)["logs"])
	var base_bombs: int = int((counts[0] as Dictionary)["bombs"])
	_expect(base_logs > 0 and base_bombs > 0, "Chart contains both logs and bombs")
	for lane_i: int in range(1, 4):
		var d: Dictionary = counts[lane_i] as Dictionary
		_expect(int(d["logs"]) == base_logs, "Lane %d has exact same log count (%d vs %d)" % [lane_i, int(d["logs"]), base_logs])
		_expect(int(d["bombs"]) == base_bombs, "Lane %d has exact same bomb count (%d vs %d)" % [lane_i, int(d["bombs"]), base_bombs])


func _test_throw_arc_geometry() -> void:
	var start_p: Vector2 = Vector2(260.0, -10.0)
	var end_p: Vector2 = Vector2(-190.0, 50.0)
	var p0: Vector2 = CuttingLogsPod.evaluate_throw_arc(start_p, end_p, 0.0, 60.0)
	var p_mid: Vector2 = CuttingLogsPod.evaluate_throw_arc(start_p, end_p, 0.5, 60.0)
	var p1: Vector2 = CuttingLogsPod.evaluate_throw_arc(start_p, end_p, 1.0, 60.0)
	_expect(p0.is_equal_approx(start_p), "Throw arc u=0 equals NPC hand")
	_expect(p1.is_equal_approx(end_p), "Throw arc u=1 equals player hit zone")
	_expect(absf(p_mid.y - (start_p.lerp(end_p, 0.5).y - 60.0)) < 0.01, "Throw arc u=0.5 rises by arc_height")


func _test_cultivating_qi_chart_and_layout() -> void:
	var q1: RhythmChart = RhythmChart.generate_cultivating_qi_chart(2027, 50.0, 8.0, 4.0)
	var q2: RhythmChart = RhythmChart.generate_cultivating_qi_chart(2027, 50.0, 8.0, 4.0)
	_expect(q1.notes.size() == q2.notes.size() and q1.notes.size() >= 8, "Cultivating Qi 30s chart is deterministic")
	_expect(q1.first_spawn_beat >= 8.0, "Cultivating Qi waits at least 8 beats before spawning")
	for n: RhythmChart.Note in q1.notes:
		_expect(n.kind == RhythmChart.NoteKind.LOG, "Cultivating Qi is tap-only with zero bombs")
		_expect(int(roundf(n.hit_beat)) % 4 == 0, "Cultivating Qi breaths align strictly to Beat 1 downbeats")
		_expect(is_equal_approx(n.hit_beat - n.spawn_beat, 4.0), "Converging circles appear a full 4 beats early")

	var lay32: Dictionary = CultivatingQiStage.compute_seat_layout(32)
	var seats32: Array = lay32["seats"] as Array
	_expect(seats32.size() == 32, "Cultivating Qi layout seats all 32 players")
	_expect(absf(CultivatingQiStage.evaluate_ring_radius(90.0, 30.0, 0.0) - 90.0) < 0.01, "Ring starts at outer_radius")
	_expect(absf(CultivatingQiStage.evaluate_ring_radius(90.0, 30.0, 1.0) - 30.0) < 0.01, "Ring converges to target_radius at u=1")


func _test_pod_grouping_and_results() -> void:
	var stats: Array[Dictionary] = [
		{ "pid": 0, "score": 45, "perfects": 12, "goods": 4, "bomb_hits": 0 },
		{ "pid": 1, "score": 38, "perfects": 10, "goods": 4, "bomb_hits": 1 },
		{ "pid": 2, "score": 38, "perfects": 9, "goods": 5, "bomb_hits": 0 },
		{ "pid": 3, "score": -1, "perfects": 0, "goods": 0, "bomb_hits": 1 },
	]
	var res: MinigameResults = CuttingLogs.build_results(stats)
	_expect(int(res.placements[0]) == 1, "Highest score takes 1st")
	_expect(int(res.placements[1]) == 2 and int(res.placements[2]) == 2, "Equal scores tie for 2nd")
	_expect(int(res.placements[3]) == 4, "Negative bomb score places last cleanly")

	var spec8: SplitScreen.LayoutSpec = SplitScreen.compute_layout(8, SplitScreen.Strategy.GRID, Vector2(1920.0, 1080.0), true)
	_expect(spec8.leftover_cells == 1, "8-pod 3x3 grid has 1 leftover cell")
	_expect(spec8.cell_rects[8].position.is_equal_approx(Vector2(640.0, 360.0)), "8-pod leftover cell sits at exact center (640, 360)")


func _test_resources_and_placeholders() -> void:
	_expect(ResourceLoader.exists(CUTTING_LOGS_INFO_PATH), "Cutting Logs info.tres exists")
	_expect(ResourceLoader.exists(CUTTING_LOGS_SCENE_PATH), "Cutting Logs scene exists")
	_expect(ResourceLoader.exists(CUTTING_LOGS_POD_PATH), "Cutting Logs pod scene exists")
	var info: MinigameInfo = load(CUTTING_LOGS_INFO_PATH) as MinigameInfo
	_expect(info != null and info.id == "cutting_logs" and not info.needs_full_pods, "Cutting Logs MinigameInfo valid")

	_expect(ResourceLoader.exists(CULTIVATING_QI_INFO_PATH), "Cultivating Qi info.tres exists")
	_expect(ResourceLoader.exists(CULTIVATING_QI_SCENE_PATH), "Cultivating Qi scene exists")
	var qinfo: MinigameInfo = load(CULTIVATING_QI_INFO_PATH) as MinigameInfo
	_expect(qinfo != null and qinfo.id == "cultivating_qi" and not qinfo.needs_full_pods, "Cultivating Qi MinigameInfo valid")
