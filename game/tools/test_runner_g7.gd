@tool
extends EditorScript
## G7 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. RunnerBody low jump (tap) vs high jump (hold) heights and obstacle clearances.
##   2. RunnerBody jump buffering (pre-landing tap -> low jump; pre-landing hold -> high jump;
##      expired buffer -> grounded; continuous hold without fresh press -> no auto-pogo).
##   3. RunnerCourse determinism (identical seed -> identical obstacles) and fair spacing.
##   4. RunnerRows.build_results() placements, simultaneous KO ties, and scoreboard points.
##   5. Placeholder art textures & Runner Rows scenes/resources load cleanly.

const RUNNER_INFO_PATH: String = "res://minigames/runner/runner_rows/info.tres"
const RUNNER_SCENE_PATH: String = "res://minigames/runner/runner_rows/runner_rows.tscn"
const RUNNER_LANE_PATH: String = "res://minigames/runner/runner_rows/runner_lane.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_jump_variants()
	_test_jump_buffering()
	_test_course_determinism_and_spacing()
	_test_results_and_points()
	_test_resources_and_placeholders()

	if _failures == 0:
		print("test_runner_g7: ALL CHECKS PASSED")
	else:
		push_error("test_runner_g7: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _simulate_jump_peak(hold_sec: float, fps: float = 60.0) -> float:
	var body: RunnerBody = RunnerBody.new()
	var dt: float = 1.0 / fps
	body.notify_press()
	var t: float = 0.0
	var peak: float = 0.0
	var released: bool = false
	for _i: int in range(int(fps * 2.0)):
		var is_held: bool = t < hold_sec
		if not is_held and not released:
			body.notify_release()
			released = true
		body.step(dt, is_held)
		peak = maxf(peak, -body.y)
		t += dt
		if t > 0.05 and body.on_ground:
			break
	return peak


func _test_jump_variants() -> void:
	var low_instant: float = _simulate_jump_peak(0.0)
	var low_tap: float = _simulate_jump_peak(0.05)
	var mid_hold: float = _simulate_jump_peak(0.16)
	var high_hold: float = _simulate_jump_peak(0.32)

	_expect(low_instant > RunnerCourse.LOW_HEIGHT + 10.0, "Instant tap (%.1f) clears LOW obstacle (%.1f)" % [low_instant, RunnerCourse.LOW_HEIGHT])
	_expect(low_tap < RunnerCourse.HIGH_HEIGHT - 8.0, "Quick tap (%.1f) does NOT clear HIGH obstacle (%.1f)" % [low_tap, RunnerCourse.HIGH_HEIGHT])
	_expect(high_hold > RunnerCourse.HIGH_HEIGHT + 30.0, "Full hold (%.1f) clears HIGH obstacle (%.1f)" % [high_hold, RunnerCourse.HIGH_HEIGHT])
	_expect(low_instant < low_tap and low_tap < mid_hold and mid_hold < high_hold, "Jump height scales monotonically with hold time")

	# Framerate invariance check (30 vs 60 vs 144 Hz)
	var peak_30: float = _simulate_jump_peak(0.30, 30.0)
	var peak_60: float = _simulate_jump_peak(0.30, 60.0)
	var peak_144: float = _simulate_jump_peak(0.30, 144.0)
	_expect(absf(peak_30 - peak_60) < 1.5 and absf(peak_60 - peak_144) < 1.5, "Peak jump height is framerate-independent (30=%.1f, 60=%.1f, 144=%.1f)" % [peak_30, peak_60, peak_144])


func _test_jump_buffering() -> void:
	var dt: float = 1.0 / 60.0

	# Case 1: Press 3 frames before landing and release before touchdown -> buffered LOW jump
	var b1: RunnerBody = RunnerBody.new()
	b1.on_ground = false
	b1.y = -24.0
	b1.vel_y = 480.0
	b1.notify_press()
	b1.step(dt, true)
	b1.notify_release()
	var triggered_buffered: bool = false
	var peak1: float = 0.0
	for _i: int in range(60):
		b1.step(dt, false)
		if b1.just_jumped:
			triggered_buffered = true
		if triggered_buffered:
			peak1 = maxf(peak1, -b1.y)
			if b1.on_ground and peak1 > 10.0:
				break
	_expect(triggered_buffered, "Buffered tap pressed before landing triggers jump on touchdown")
	_expect(peak1 > RunnerCourse.LOW_HEIGHT + 10.0 and peak1 < RunnerCourse.HIGH_HEIGHT, "Buffered tap produces LOW jump (%.1f)" % peak1)

	# Case 2: Press 3 frames before landing and keep holding -> buffered HIGH jump
	var b2: RunnerBody = RunnerBody.new()
	b2.on_ground = false
	b2.y = -24.0
	b2.vel_y = 480.0
	b2.notify_press()
	var triggered_high: bool = false
	var peak2: float = 0.0
	for _i: int in range(90):
		b2.step(dt, true)
		if b2.just_jumped:
			triggered_high = true
		if triggered_high:
			peak2 = maxf(peak2, -b2.y)
			if b2.on_ground and peak2 > 10.0:
				break
	_expect(triggered_high, "Buffered hold pressed before landing triggers jump on touchdown")
	_expect(peak2 > RunnerCourse.HIGH_HEIGHT + 30.0, "Buffered hold produces HIGH jump (%.1f)" % peak2)

	# Case 3: Holding continuously from a jump without a new press must NOT auto-jump on landing
	var b3: RunnerBody = RunnerBody.new()
	b3.notify_press()
	var jump_count: int = 0
	for _i: int in range(90):
		b3.step(dt, true)
		if b3.just_jumped:
			jump_count += 1
	_expect(jump_count == 1, "Continuous hold without a fresh press jumps exactly once (got %d)" % jump_count)

	# Case 4: Grounded animation override for Ready Check idle pose vs running
	var b4: RunnerBody = RunnerBody.new()
	_expect(b4.get_anim_name(&"idle") == &"idle", "Ready mode grounded animation uses idle pose")
	_expect(b4.get_anim_name(&"run") == &"run", "Live running grounded animation uses run pose")
	b4.notify_press()
	b4.step(dt, false)
	_expect(b4.get_anim_name(&"idle") == &"jump", "Jumping from idle pose plays jump animation")


func _test_course_determinism_and_spacing() -> void:
	var c1: RunnerCourse = RunnerCourse.new(4242)
	var c2: RunnerCourse = RunnerCourse.new(4242)
	var dist_60s: float = c1.distance_at_time(60.0)
	c1.ensure_generated_until(dist_60s)
	c2.ensure_generated_until(dist_60s)
	_expect(c1.obstacles.size() == c2.obstacles.size() and c1.obstacles.size() > 25, "Seeded courses generate identical obstacle counts")

	# Verify exact time <-> distance inverse
	for sec: float in [0.0, 15.0, 30.0, 45.0, 60.0]:
		var t_back: float = c1.time_at_distance(c1.distance_at_time(sec))
		_expect(absf(t_back - sec) < 0.01, "time_at_distance(distance_at_time(%.0f)) == %.2f" % [sec, t_back])

	var saw_double_low: bool = false
	var saw_quad_low: bool = false
	var saw_double_high: bool = false
	var saw_tight_gap: bool = false
	var saw_wide_gap: bool = false

	for i: int in range(c1.obstacles.size()):
		var o1: RunnerCourse.Obstacle = c1.obstacles[i]
		var o2: RunnerCourse.Obstacle = c2.obstacles[i]
		_expect(o1.kind == o2.kind and o1.count == o2.count and is_equal_approx(o1.x, o2.x), "Obstacle %d identical across identical seeds" % i)

		if o1.gap_after_style == RunnerCourse.GapStyle.TIGHT:
			saw_tight_gap = true
			_expect(o1.kind == RunnerCourse.ObstacleKind.LOW and o1.count == 1, "TIGHT gap only follows single LOW obstacle")
		elif o1.gap_after_style == RunnerCourse.GapStyle.WIDE:
			saw_wide_gap = true

		# Verify timed unlock thresholds (15s: 2x LOW, 30s: 4x LOW, 45s: 2x HIGH)
		if o1.kind == RunnerCourse.ObstacleKind.LOW and o1.count == 2:
			_expect(o1.spawn_time >= 14.9, "2x LOW must not appear before 15s (got %.2fs)" % o1.spawn_time)
			saw_double_low = true
		elif o1.kind == RunnerCourse.ObstacleKind.LOW and o1.count == 4:
			_expect(o1.spawn_time >= 29.9, "4x LOW must not appear before 30s (got %.2fs)" % o1.spawn_time)
			saw_quad_low = true
		elif o1.kind == RunnerCourse.ObstacleKind.HIGH and o1.count == 2:
			_expect(o1.spawn_time >= 44.9, "2x HIGH must not appear before 45s (got %.2fs)" % o1.spawn_time)
			saw_double_high = true

		if i > 0:
			var prev: RunnerCourse.Obstacle = c1.obstacles[i - 1]
			var gap: float = o1.get_front_x() - prev.get_trail_x()
			var spd: float = c1.speed_at_distance(prev.x)
			var min_expected: float
			if prev.gap_after_style == RunnerCourse.GapStyle.TIGHT:
				min_expected = spd * 0.45
			else:
				var needs_long: bool = (prev.kind == RunnerCourse.ObstacleKind.HIGH) or (prev.count >= 2)
				min_expected = spd * (0.84 if needs_long else 0.62) + 60.0
			_expect(gap >= min_expected, "Obstacle %d trail-to-lead gap %.1f >= safe min %.1f" % [i, gap, min_expected])

	_expect(saw_double_low and saw_quad_low and saw_double_high, "60s course includes 2x LOW (15s+), 4x LOW (30s+), and 2x HIGH (45s+)")
	_expect(saw_tight_gap and saw_wide_gap, "Course varies spacing with both TIGHT and WIDE gaps")


func _test_results_and_points() -> void:
	var pids: Array[int] = [0, 1, 2, 3]
	var batches: Array[Dictionary] = [
		{"pids": [3], "rank": 4, "time": 5.0},
		{"pids": [1, 2], "rank": 2, "time": 12.0},
	]
	var res: MinigameResults = RunnerRows.build_results(pids, batches, 18.0, false)
	var pts: Dictionary = res.compute_points()
	# 1st (pid 0) -> 7 pts; tied 2nd/3rd (pids 1,2) -> ceil((4+2)/2) = 3 pts; 4th (pid 3) -> 1 pt
	_expect(int(pts.get(0, 0)) == 7, "Winner gets 7 pts out of 4")
	_expect(int(pts.get(1, 0)) == 3 and int(pts.get(2, 0)) == 3, "Simultaneous KO tie gets 3 pts each")
	_expect(int(pts.get(3, 0)) == 1, "4th place gets 1 pt")


func _test_resources_and_placeholders() -> void:
	for p: String in [
		RUNNER_INFO_PATH,
		RUNNER_SCENE_PATH,
		RUNNER_LANE_PATH,
		"res://art/objects/runner_obstacle_low.png",
		"res://art/objects/runner_obstacle_high.png",
		"res://art/background/runner_row_bg.png",
		"res://art/background/runner_ground.png",
		"res://art/ui/runner_rows_title_card.png",
		"res://art/ui/runner_rows_icon.png",
	]:
		_expect(ResourceLoader.exists(p), "Resource exists: %s" % p)
