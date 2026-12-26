@tool
extends EditorScript
## G10 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. 1-pod single-tier vs. 2..8-pod two-tier bordered layout & randomized pod order per half.
##   2. No two players in the same tier share the exact same X, and front-most lookahead >= 1300 px.
##   3. Jetpack hold-to-rise / release-to-descend physics & wall gap collision bounds.
##   4. Deterministic two-act course generation (Act 1 -> Monster Peek -> Safe Roar Corridor -> Act 2 Qi -> Finish).
##   5. Course-distance fairness: finishers tie for 1st, same-wall crashes tie regardless of X,
##      and `stage_cleared` flips cleanly for Story Mode gating.
##   6. All G10 scenes, resources, and placeholder PNGs load cleanly.

const INFO_PATH: String = "res://minigames/flappy_sword/info.tres"
const SCENE_PATH: String = "res://minigames/flappy_sword/flappy_sword.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_tier_assignment_and_randomization()
	_test_jetpack_physics_and_collision()
	_test_two_act_course_generation()
	_test_course_distance_ranking_and_story_gate()
	_test_resources_and_placeholders()

	if _failures == 0:
		print("test_flappy_sword_g10: ALL CHECKS PASSED")
	else:
		push_error("test_flappy_sword_g10: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _make_players(count: int) -> Array[Player]:
	var out: Array[Player] = []
	for i: int in range(count):
		var p: Player = Player.new()
		p.pid = i
		p.slot = i
		@warning_ignore("integer_division")
		p.pod_id = (i / 4) + 1
		p.button_index = i % 4
		p.number = i + 1
		p.hat_id = "party"
		out.append(p)
	return out


func _test_tier_assignment_and_randomization() -> void:
	# 1 pod (4 players) -> 1 single tier
	var p4: Array[Player] = _make_players(4)
	var a4: Dictionary = FlappyRules.assign_tier_slots(p4, 101)
	_expect(int(a4["tier_count"]) == 1, "1 pod uses a single tier")
	_expect((a4["tier_rects"] as Array).size() == 1, "1 pod has 1 tier rect")

	# 8 pods (32 players) -> 2 bordered tiers, 4 pods each, unique X within each tier
	var p32: Array[Player] = _make_players(32)
	var a32_a: Dictionary = FlappyRules.assign_tier_slots(p32, 1001)
	var a32_b: Dictionary = FlappyRules.assign_tier_slots(p32, 2002)
	var a32_c: Dictionary = FlappyRules.assign_tier_slots(p32, 3003)
	_expect(int(a32_a["tier_count"]) == 2, "8 pods use 2 stacked tiers")

	var orders_a: Array = a32_a["tier_pod_orders"] as Array
	var orders_b: Array = a32_b["tier_pod_orders"] as Array
	var orders_c: Array = a32_c["tier_pod_orders"] as Array
	_expect((orders_a[0] as Array).size() == 4 and (orders_a[1] as Array).size() == 4, "8 pods split 4+4 across tiers")
	var order_changed: bool = (orders_a[0] != orders_b[0]) or (orders_a[1] != orders_b[1]) or (orders_a[0] != orders_c[0])
	_expect(order_changed, "Pod order within each half randomizes across seeds")

	var slots: Dictionary = a32_a["slots"] as Dictionary
	for t_idx: int in range(2):
		var seen_x: Array[int] = []
		var max_x: float = 0.0
		for pid_var: Variant in slots.keys():
			var s: Dictionary = slots[pid_var] as Dictionary
			if int(s["tier_index"]) != t_idx:
				continue
			var x_val: float = float(s["x"])
			max_x = maxf(max_x, x_val)
			var rounded_x: int = roundi(x_val)
			_expect(not seen_x.has(rounded_x), "Tier %d players have distinct X positions (dup %d)" % [t_idx, rounded_x])
			seen_x.append(rounded_x)
		var lookahead: float = FlappyRules.TOP_TIER_RECT.size.x - max_x
		_expect(lookahead >= 1300.0, "Tier %d front-most player keeps >= 1300px lookahead (got %.1f)" % [t_idx, lookahead])


func _test_jetpack_physics_and_collision() -> void:
	# Holding button accelerates upward (smaller y_norm)
	var y: float = 0.55
	var vy: float = 0.0
	for _i: int in range(15):
		var res: Dictionary = FlappyRules.step_jetpack_y(y, vy, true, 1.0 / 60.0)
		y = float(res["y_norm"])
		vy = float(res["vy_norm"])
	_expect(y < 0.50 and vy < 0.0, "Holding button rises upward on flying sword")

	# Releasing button accelerates downward (larger y_norm)
	var y2: float = 0.45
	var vy2: float = 0.0
	for _i: int in range(15):
		var res2: Dictionary = FlappyRules.step_jetpack_y(y2, vy2, false, 1.0 / 60.0)
		y2 = float(res2["y_norm"])
		vy2 = float(res2["vy_norm"])
	_expect(y2 > 0.50 and vy2 > 0.0, "Releasing button descends with gravity")

	# Collision check: center of gap is safe, solid upper/lower walls hit
	_expect(not FlappyRules.check_wall_collision(300.0, 0.50, 300.0, 76.0, 0.50, 0.34), "Flying through gap center does not collide")
	_expect(FlappyRules.check_wall_collision(300.0, 0.20, 300.0, 76.0, 0.50, 0.34), "Hitting upper wall collides")
	_expect(FlappyRules.check_wall_collision(300.0, 0.82, 300.0, 76.0, 0.50, 0.34), "Hitting lower wall collides")
	_expect(not FlappyRules.check_wall_collision(180.0, 0.15, 300.0, 76.0, 0.50, 0.34), "Clear horizontally does not collide")


func _test_two_act_course_generation() -> void:
	var c1: FlappyRules.CourseData = FlappyRules.generate_course(5050, false)
	var c2: FlappyRules.CourseData = FlappyRules.generate_course(5050, false)
	_expect(c1.walls.size() == FlappyRules.ACT1_WALL_COUNT + FlappyRules.ACT2_WALL_COUNT, "Full course has Act 1 + Act 2 wall counts")
	_expect(c1.walls.size() == c2.walls.size(), "Seeded course generation is deterministic")
	_expect(c1.peek_start_x < c1.roar_start_x and c1.roar_start_x < c1.act2_start_x, "Peek -> Roar -> second half order is valid")
	_expect(c1.finish_world_x > c1.walls[c1.walls.size() - 1].world_x + 1500.0, "Open wall-free clearing sits after the last wall")
	_expect(c1.cache_world_x > c1.finish_world_x + 400.0, "Lion cache sits further right beyond finish line")
	_expect(is_equal_approx(c1.walls[0].gap_height_norm, FlappyRules.GAP_MAX_NORM), "First wall starts at 2x min gap (0.80)")
	_expect(is_equal_approx(c1.walls[c1.walls.size() - 1].gap_height_norm, FlappyRules.GAP_MIN_NORM), "Final wall narrows to min gap (0.40)")
	for i: int in range(1, c1.walls.size()):
		_expect(c1.walls[i].gap_height_norm <= c1.walls[i - 1].gap_height_norm + 0.0001, "Wall gaps shrink progressively")

	for i: int in range(c1.walls.size()):
		var w1: FlappyRules.WallSpec = c1.walls[i]
		var w2: FlappyRules.WallSpec = c2.walls[i]
		_expect(is_equal_approx(w1.world_x, w2.world_x) and is_equal_approx(w1.gap_center_norm, w2.gap_center_norm), "Wall %d matches deterministically" % i)
		var expect_qi: bool = i >= c1.act1_count
		_expect(w1.is_act2_qi == expect_qi, "Wall %d Act 2 purple-Qi flag matches" % i)


func _test_course_distance_ranking_and_story_gate() -> void:
	# Case 1: 2 finishers tie for 1st; 2 players who crashed at the exact same course_distance tie for 3rd
	var stats: Dictionary = {
		0: {"finished": true, "course_distance": 12000.0, "walls_cleared": 19},
		1: {"finished": true, "course_distance": 12000.0, "walls_cleared": 19},
		2: {"finished": false, "course_distance": 4500.2, "walls_cleared": 6},
		3: {"finished": false, "course_distance": 4499.8, "walls_cleared": 6},
	}
	var res: MinigameResults = FlappyRules.build_results([0, 1, 2, 3], stats, 19, 12000.0)
	_expect(res.stage_cleared == true and res.finisher_count == 2, "Stage cleared when >= 1 player reaches Lion Cache")
	var norm: Dictionary = res.get_normalized_placements()
	_expect(int(norm[0]) == 1 and int(norm[1]) == 1, "All finishers tie for 1st regardless of X column")
	_expect(int(norm[2]) == 3 and int(norm[3]) == 3, "Same course-distance crashes tie cleanly")

	# Case 2: Total wipeout -> stage_cleared == false for Story Mode retry gate
	var wipe_stats: Dictionary = {
		0: {"finished": false, "course_distance": 3200.0, "walls_cleared": 4},
		1: {"finished": false, "course_distance": 5800.0, "walls_cleared": 8},
	}
	var wipe_res: MinigameResults = FlappyRules.build_results([0, 1], wipe_stats, 19, 12000.0)
	_expect(wipe_res.stage_cleared == false and wipe_res.finisher_count == 0, "Total wipeout sets stage_cleared = false")
	var wipe_norm: Dictionary = wipe_res.get_normalized_placements()
	_expect(int(wipe_norm[1]) == 1 and int(wipe_norm[0]) == 2, "Farther course distance wins on wipeout")


func _test_resources_and_placeholders() -> void:
	for p: String in [
		INFO_PATH,
		SCENE_PATH,
		"res://art/background/flappy_sword_sky_bg.png",
		"res://art/background/flappy_sword_top_scenery.png",
		"res://art/objects/flappy_sword_sword.png",
		"res://art/objects/flappy_sword_wall_normal.png",
		"res://art/objects/flappy_sword_wall_qi.png",
		"res://art/objects/flappy_sword_qi_stream.png",
		"res://art/objects/flappy_sword_monster_peek.png",
		"res://art/objects/flappy_sword_monster_idle.png",
		"res://art/objects/flappy_sword_monster_roar.png",
		"res://art/objects/flappy_sword_lion_cache.png",
		"res://art/ui/flappy_sword_title_card.png",
		"res://art/ui/flappy_sword_icon.png",
	]:
		_expect(ResourceLoader.exists(p), "Resource exists: %s" % p)
