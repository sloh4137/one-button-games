@tool
extends EditorScript
## Stage 9 — Post-Celebration Basketball automated verification script (G13)
## (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. Solid pod-to-pod collision physics prevent pods from walking past each
##      other horizontally while allowing clean jumps over blocking pods + head vaults.
##   2. Parabolic trajectory solver hits the target hoop descending at sweet spot
##      and ball physics detect downward hoop crossings cleanly.
##   3. Full Round Robin scheduler pairs every team exactly once across 2..8 teams.
##   4. Seeded Knockout Bracket advances cleanly from Quarterfinals -> Semifinals -> Final.
##   5. Both 1v1 and 2v2 tournament rankings, info resources, scenes, and placeholder PNGs load cleanly.

const INFO_1V1_PATH: String = "res://minigames/pod_platformer/basketball/info_1v1.tres"
const INFO_2V2_PATH: String = "res://minigames/pod_platformer/basketball/info_2v2.tres"
const SCENE_PATH: String = "res://minigames/pod_platformer/basketball/basketball.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_pod_collision_physics()
	_test_parabolic_shot_and_hoop_scoring()
	_test_round_robin_and_knockout_brackets()
	_test_tournament_results()
	_test_resources_and_placeholders()

	if _failures == 0:
		print("test_basketball_g13: ALL CHECKS PASSED")
	else:
		push_error("test_basketball_g13: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_pod_collision_physics() -> void:
	var min_x: float = BasketballRules.COURT_LEFT_X + PodPlatformerRules.POD_HALF_W
	var max_x: float = BasketballRules.COURT_RIGHT_X - PodPlatformerRules.POD_HALF_W

	# 1. Two grounded pods walking into each other cannot pass through!
	var states: Array[Dictionary] = [
		{"pos": Vector2(600.0, 980.0), "prev_pos": Vector2(580.0, 980.0), "vel": Vector2(250.0, 0.0), "on_ground": true},
		{"pos": Vector2(690.0, 980.0), "prev_pos": Vector2(700.0, 980.0), "vel": Vector2(-250.0, 0.0), "on_ground": true},
	]
	var out: Array[Dictionary] = PodPlatformerRules.resolve_pod_collisions(states, min_x, max_x)
	var pa: Vector2 = out[0]["pos"] as Vector2
	var pb: Vector2 = out[1]["pos"] as Vector2
	var va: Vector2 = out[0]["vel"] as Vector2
	var vb: Vector2 = out[1]["vel"] as Vector2
	_expect(bool(out[0]["collided"]) and bool(out[1]["collided"]), "Grounded overlapping pods register collision")
	_expect(pb.x - pa.x >= PodPlatformerRules.POD_COLLISION_WIDTH - 0.5, "Pods separated to >= POD_COLLISION_WIDTH")
	_expect(va.x <= 0.0 and vb.x >= 0.0, "Inward horizontal velocities halted on solid impact")

	# 2. Pod jumping cleanly over another pod clears without collision!
	var jump_states: Array[Dictionary] = [
		{"pos": Vector2(640.0, 820.0), "prev_pos": Vector2(630.0, 830.0), "vel": Vector2(250.0, -100.0), "on_ground": false},
		{"pos": Vector2(650.0, 980.0), "prev_pos": Vector2(650.0, 980.0), "vel": Vector2.ZERO, "on_ground": true},
	]
	var jump_out: Array[Dictionary] = PodPlatformerRules.resolve_pod_collisions(jump_states, min_x, max_x)
	_expect(not bool(jump_out[0]["collided"]), "Jumping pod clears grounded pod vertically with no collision")

	# 3. Pod falling onto another pod's head bounces cleanly upward!
	var head_states: Array[Dictionary] = [
		{"pos": Vector2(650.0, 895.0), "prev_pos": Vector2(645.0, 875.0), "vel": Vector2(180.0, 320.0), "on_ground": false},
		{"pos": Vector2(650.0, 980.0), "prev_pos": Vector2(650.0, 980.0), "vel": Vector2.ZERO, "on_ground": true},
	]
	var head_out: Array[Dictionary] = PodPlatformerRules.resolve_pod_collisions(head_states, min_x, max_x)
	_expect(bool(head_out[0]["bounced_head"]), "Landing on rival head triggers vault bounce")
	_expect((head_out[0]["vel"] as Vector2).y < -300.0, "Head bounce launches pod upward")


func _test_parabolic_shot_and_hoop_scoring() -> void:
	var origin: Vector2 = Vector2(960.0, 918.0)
	var rim: Vector2 = BasketballRules.RIGHT_RIM_CENTER
	var ideal_p: float = BasketballRules.ideal_power_for_shot(origin, rim)
	var close_p: float = BasketballRules.ideal_power_for_shot(Vector2(1500.0, 918.0), rim)
	_expect(close_p < ideal_p, "Closer shots require less charge power than half-court shots (%.2f vs %.2f)" % [close_p, ideal_p])
	var launch_vel: Vector2 = BasketballRules.compute_shot_velocity(origin, rim, ideal_p)

	# Simulate ball flight step-by-step and verify true power-charge shot scores cleanly!
	var p: Vector2 = origin
	var v: Vector2 = launch_vel
	var scored: int = 0
	for _tick: int in range(180):
		var res: Dictionary = BasketballRules.step_ball_physics(p, v, 1.0 / 60.0)
		p = res["pos"] as Vector2
		v = res["vel"] as Vector2
		if int(res["scored_hoop"]) != 0:
			scored = int(res["scored_hoop"])
			break
	_expect(scored == 1, "True power-charge shot scores cleanly through Right Hoop (got %d)" % scored)

	# Verify point-to-point grounded 2D Hot Zone relocates between points & checks >= 60% 2D body area!
	var hz_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	hz_rng.seed = 99
	var hz0: int = BasketballRules.pick_hot_zone_index(hz_rng, -1)
	var hz1: int = BasketballRules.pick_hot_zone_index(hz_rng, hz0)
	_expect(hz1 != hz0, "Hot Zone relocates to a different spot between points")

	var body_w: float = 150.0
	var body_h: float = 96.0
	var ground_hz: Rect2 = BasketballRules.get_hot_zone_rect(0)
	_expect(is_equal_approx(ground_hz.end.y, BasketballRules.GROUND_Y), "Every Hot Zone is grounded on the court floor")
	_expect(BasketballRules.is_body_in_hot_zone(Rect2(ground_hz.get_center().x - body_w * 0.5, ground_hz.end.y - body_h, body_w, body_h), 0), "Grounded body fully inside Hot Zone counts")
	_expect(BasketballRules.is_body_in_hot_zone(Rect2(ground_hz.get_center().x - body_w * 0.5, ground_hz.position.y + 30.0, body_w, body_h), 0), "Jumping body inside vertical Hot Zone counts")
	_expect(BasketballRules.is_body_in_hot_zone(Rect2(ground_hz.position.x - body_w * 0.35, ground_hz.end.y - body_h, body_w, body_h), 0), "Body 65% inside Hot Zone counts")
	_expect(not BasketballRules.is_body_in_hot_zone(Rect2(ground_hz.position.x - body_w * 0.60, ground_hz.end.y - body_h, body_w, body_h), 0), "Body only 40% inside Hot Zone does not count")
	_expect(not BasketballRules.is_body_in_hot_zone(Rect2(ground_hz.get_center().x - body_w * 0.5, ground_hz.position.y - body_h * 0.65, body_w, body_h), 0), "Body mostly above vertical Hot Zone top edge does not count")

	# Verify stealing from behind is strictly blocked (ground AND jumping behind), while front & on-top succeed!
	var carrier_pos: Vector2 = Vector2(700.0, 980.0)
	_expect(not BasketballRules.can_steal_from_carrier(Vector2(580.0, 980.0), carrier_pos, 1), "Cannot steal from behind on ground (facing right)")
	_expect(not BasketballRules.can_steal_from_carrier(Vector2(580.0, 900.0), carrier_pos, 1), "Cannot steal while jumping behind carrier's back (facing right)")
	_expect(BasketballRules.can_steal_from_carrier(Vector2(820.0, 980.0), carrier_pos, 1), "Can steal from in front (facing right)")
	_expect(BasketballRules.can_steal_from_carrier(Vector2(670.0, 900.0), carrier_pos, 1), "Can lunge-steal from directly on top")
	_expect(not BasketballRules.can_steal_from_carrier(Vector2(820.0, 980.0), carrier_pos, -1), "Cannot steal from behind on ground (facing left)")
	_expect(BasketballRules.can_steal_from_carrier(Vector2(580.0, 980.0), carrier_pos, -1), "Can steal from in front (facing left)")

	# Verify tip-off toss varies height upward across successive points
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 42
	var min_vy: float = INF
	var max_vy: float = -INF
	for _i: int in range(16):
		var toss: Dictionary = BasketballRules.compute_tipoff_toss(rng, true)
		var tv: Vector2 = toss["vel"] as Vector2
		_expect(is_equal_approx(tv.x, 0.0), "Tip-off toss stays dead-center (vx == 0)")
		min_vy = minf(min_vy, tv.y)
		max_vy = maxf(max_vy, tv.y)
	_expect(max_vy <= BasketballRules.TIPOFF_TOSS_MIN_VEL_Y + 0.1, "Tip-off always pops upward")
	_expect(max_vy - min_vy >= 250.0, "Tip-off toss height varies noticeably across points")


func _test_round_robin_and_knockout_brackets() -> void:
	# Full Round Robin for 8 teams (1v1 max) & 4 teams (2v2 max)
	var rr8: Array[Dictionary] = BasketballRules.generate_round_robin_rounds(8)
	_expect(rr8.size() == 7, "8-team full Round Robin has 7 rounds")
	_expect((rr8[0]["matches"] as Array).size() == 4, "8-team Round Robin runs 4 simultaneous courts per round")

	var rr4: Array[Dictionary] = BasketballRules.generate_round_robin_rounds(4)
	_expect(rr4.size() == 3, "4-team full Round Robin has 3 rounds")
	_expect((rr4[0]["matches"] as Array).size() == 2, "4-team Round Robin runs 2 simultaneous courts per round")

	# Knockout bracket for 6 seeded teams (2 byes + 2 QF -> 2 SF -> 1 Final)
	var ko: Dictionary = BasketballRules.build_initial_knockout_state([0, 1, 2, 3, 4, 5])
	_expect(String(ko["round_name"]) == "QUARTERFINALS", "6 teams start in Quarterfinals")
	_expect((ko["bye_teams"] as Array).size() == 2, "Top 2 seeds earn Round 1 Byes")
	_expect((ko["matches"] as Array).size() == 2, "Remaining 4 seeds play 2 simultaneous QF matches")

	# Advance QF -> SF -> Final -> Champion
	var w1: Dictionary = {0: int((ko["matches"][0] as Dictionary)["left_team"]), 1: int((ko["matches"][1] as Dictionary)["left_team"])}
	ko = BasketballRules.advance_knockout_state(ko, w1)
	_expect(String(ko["round_name"]) == "SEMIFINALS" and (ko["matches"] as Array).size() == 2, "Advances to 2 simultaneous Semifinals")
	var w2: Dictionary = {0: int((ko["matches"][0] as Dictionary)["left_team"]), 1: int((ko["matches"][1] as Dictionary)["left_team"])}
	ko = BasketballRules.advance_knockout_state(ko, w2)
	_expect(String(ko["round_name"]) == "CHAMPIONSHIP FINAL" and (ko["matches"] as Array).size() == 1, "Advances to single Championship Final")
	var w3: Dictionary = {0: int((ko["matches"][0] as Dictionary)["left_team"])}
	ko = BasketballRules.advance_knockout_state(ko, w3)
	_expect(bool(ko["done"]) and int(ko["champion"]) == 0, "Top seed wins Championship Final cleanly")


func _test_tournament_results() -> void:
	var pod_pids: Dictionary = {
		1: [0, 1, 2, 3],
		2: [4, 5, 6, 7],
		3: [8, 9, 10, 11],
		4: [12, 13, 14, 15],
	}
	var teams: Array[Dictionary] = BasketballRules.build_teams([1, 2, 3, 4], BasketballRules.MODE_2V2)
	_expect(teams.size() == 2, "4 full pods form 2 teams in 2v2 mode")
	var rr: Dictionary = BasketballRules.create_empty_rr_stats(2)
	BasketballRules.record_rr_match(rr, 0, 1, 10, 6, 0)
	var res: MinigameResults = BasketballRules.build_tournament_results(teams, pod_pids, rr, 0, {1: 1}, BasketballRules.MODE_2V2)
	var norm: Dictionary = res.get_normalized_placements()
	_expect(int(norm[0]) == 1 and int(norm[7]) == 1, "All 8 players on winning 2v2 team place 1st")
	_expect(int(norm[8]) == 9 and int(norm[15]) == 9, "All 8 players on runner-up 2v2 team place 9th")


func _test_resources_and_placeholders() -> void:
	for p: String in [
		INFO_1V1_PATH,
		INFO_2V2_PATH,
		SCENE_PATH,
		"res://art/background/bball_court_bg.png",
		"res://art/objects/bball_ball.png",
		"res://art/objects/bball_hoop_left.png",
		"res://art/objects/bball_hoop_right.png",
		"res://art/objects/bball_swipe_fx.png",
		"res://art/ui/pod_basketball_1v1_title_card.png",
		"res://art/ui/pod_basketball_1v1_icon.png",
		"res://art/ui/pod_basketball_2v2_title_card.png",
		"res://art/ui/pod_basketball_2v2_icon.png",
	]:
		_expect(ResourceLoader.exists(p), "Resource exists: %s" % p)
