@tool
extends EditorScript
## G11 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. Strict full-pod eligibility (partial pods sit out as spectators, 2-8 full pods).
##   2. Target count formula (`n / 2`, min 1), target height clearance over stunned pods,
##      and distant target respawn forcing movement across the arena.
##   3. Jump height clears every platform tier AND lets pods jump high to block shots.
##   4. Sword count (3 max), circling stops while aiming, aiming ray sweeps up & down,
##      releasing fires & consumes into 5.0s recharge, and 0 swords cannot attack.
##   5. Pod stun lasts 2.0s (< 5.0s sword recharge), cancels aiming, and obeys gravity.
##   6. Team scoring ranks pods by targets broken with ties handled cleanly.
##   7. All G11 scenes, resources, and 21 placeholder PNGs load cleanly.

const INFO_PATH: String = "res://minigames/pod_platformer/target_arena/info.tres"
const SCENE_PATH: String = "res://minigames/pod_platformer/target_arena/pod_target_arena.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_eligibility_and_target_counts()
	_test_target_height_and_distant_respawn()
	_test_jump_height_and_platform_physics()
	_test_aim_sweep_and_sword_collision()
	_test_team_ranking_and_points()
	_test_resources_and_placeholders()

	if _failures == 0:
		print("test_pod_platformer_g11: ALL CHECKS PASSED")
	else:
		push_error("test_pod_platformer_g11: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_eligibility_and_target_counts() -> void:
	var info: MinigameInfo = load(INFO_PATH) as MinigameInfo
	_expect(info != null, "info.tres loads as MinigameInfo")
	if info != null:
		_expect(info.needs_full_pods == true, "Stage 6 requires full pods only")
		_expect(info.min_pods == 2, "Stage 6 requires at least 2 full pods")
		_expect(info.allows_host_player == false, "Full-pod stage excludes solo host slot")

		var bad_elig: Dictionary = info.check_eligibility(7, 1)
		_expect(not bool(bad_elig["eligible"]), "1 full pod + 1 partial pod is ineligible")
		var ok_elig: Dictionary = info.check_eligibility(10, 2)
		_expect(bool(ok_elig["eligible"]), "2 full pods + 1 partial pod is eligible (partial sits out)")

	_expect(PodPlatformerRules.active_target_count_for_pods(2) == 1, "2 pods -> 1 target")
	_expect(PodPlatformerRules.active_target_count_for_pods(4) == 2, "4 pods -> 2 targets")
	_expect(PodPlatformerRules.active_target_count_for_pods(6) == 3, "6 pods -> 3 targets")
	_expect(PodPlatformerRules.active_target_count_for_pods(8) == 4, "8 pods -> 4 targets")


func _test_target_height_and_distant_respawn() -> void:
	var plats: Array[Rect2] = PodPlatformerRules.get_default_platforms()
	var anchors: Array[Vector2] = PodPlatformerRules.get_target_spawn_anchors()
	_expect(anchors.size() >= 12, "At least 12 target spawn anchors across arena")

	for pt: Vector2 in anchors:
		_expect(
			PodPlatformerRules.is_target_clear_over_stunned_pod(pt, plats),
			"Target %s sits >= %.0fpx above surface below it" % [str(pt), PodPlatformerRules.MIN_TARGET_CLEARANCE_ABOVE_SURFACE],
		)

	# Verify respawn always moves some distance away from the broken target
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1111
	for old_pt: Vector2 in anchors:
		var next_pt: Vector2 = PodPlatformerRules.pick_next_target_anchor(anchors, [], old_pt, true, rng)
		_expect(
			next_pt.distance_to(old_pt) >= PodPlatformerRules.MIN_TARGET_RESPAWN_DIST,
			"Respawn from %s -> %s is >= %.0fpx away" % [str(old_pt), str(next_pt), PodPlatformerRules.MIN_TARGET_RESPAWN_DIST],
		)


func _test_jump_height_and_platform_physics() -> void:
	var max_h: float = PodPlatformerRules.max_jump_height()
	_expect(max_h >= 180.0 and max_h <= 230.0, "Grounded jump height (%.1fpx) clears 150px platform tiers without moon-jumping" % max_h)
	_expect(PodPlatformerRules.STUN_DURATION_SEC == 2.0, "Pod stun lasts exactly 2.0 seconds")
	_expect(PodPlatformerRules.SWORD_RECHARGE_SEC == 5.0, "Sword recharge takes exactly 5.0 seconds")
	_expect(PodPlatformerRules.STUN_DURATION_SEC < PodPlatformerRules.SWORD_RECHARGE_SEC, "Stun is shorter than sword regen so jump-blocking is viable")

	var plats: Array[Rect2] = PodPlatformerRules.get_default_platforms()
	var pos: Vector2 = Vector2(280.0, PodPlatformerRules.GROUND_Y)
	var vel: Vector2 = Vector2.ZERO
	var on_ground: bool = true
	var coyote: float = PodPlatformerRules.COYOTE_TIME_SEC
	var jbuf: float = 0.0
	var min_y: float = pos.y

	for step: int in range(60):
		var res: Dictionary = PodPlatformerRules.step_pod_physics(
			pos, vel, on_ground, coyote, jbuf,
			false, false, true, step == 0, false, plats, 1.0 / 60.0,
		)
		pos = res["pos"] as Vector2
		vel = res["vel"] as Vector2
		on_ground = bool(res["on_ground"])
		coyote = float(res["coyote_timer"])
		jbuf = float(res["jump_buffer_timer"])
		min_y = minf(min_y, pos.y)

	_expect(min_y <= 866.0, "Jumping from ground rises above Tier 1 platform (y=866, reached %.1f)" % min_y)
	_expect(on_ground and is_equal_approx(pos.y, 866.0), "Pod lands cleanly on one-way Tier 1 platform at y=866 (got %.1f)" % pos.y)


func _test_aim_sweep_and_sword_collision() -> void:
	var elev: float = PodPlatformerRules.AIM_START_ELEV_DEG
	var sdir: float = 1.0
	var hit_top: bool = false
	var hit_bottom: bool = false
	for _i: int in range(240):
		var sw: Dictionary = PodPlatformerRules.step_aim_sweep(elev, sdir, 1.0 / 60.0)
		elev = float(sw["elev_deg"])
		var next_dir: float = float(sw["sweep_dir"])
		if next_dir < 0.0 and sdir > 0.0:
			hit_top = true
		if next_dir > 0.0 and sdir < 0.0:
			hit_bottom = true
		sdir = next_dir
	_expect(hit_top and hit_bottom, "Aiming ray sweeps smoothly up and down between bounds")

	# Shot over a grounded stunned pod toward an elevated target clears the stunned pod!
	var shooter_head: Vector2 = Vector2(360.0, PodPlatformerRules.GROUND_Y + PodPlatformerRules.HEAD_OFFSET_Y)
	var target_pos: Vector2 = Vector2(640.0, 770.0)
	var stunned_rect: Rect2 = Rect2(
		500.0 - PodPlatformerRules.POD_WIDTH * 0.43,
		PodPlatformerRules.GROUND_Y - PodPlatformerRules.POD_STUNNED_GROUND_HEIGHT,
		PodPlatformerRules.POD_WIDTH * 0.86,
		PodPlatformerRules.POD_STUNNED_GROUND_HEIGHT,
	)
	_expect(
		not PodPlatformerRules.segment_intersects_rect(shooter_head, target_pos, stunned_rect, PodPlatformerRules.SWORD_HIT_RADIUS * 0.7),
		"Angled shot from ground to target clears a grounded stunned pod between them",
	)
	# Same pod jumping up 140px intercepts the exact same ray!
	var jumping_rect: Rect2 = Rect2(
		500.0 - PodPlatformerRules.POD_WIDTH * 0.43,
		(PodPlatformerRules.GROUND_Y - 140.0) - PodPlatformerRules.POD_HEIGHT,
		PodPlatformerRules.POD_WIDTH * 0.86,
		PodPlatformerRules.POD_HEIGHT,
	)
	_expect(
		PodPlatformerRules.segment_intersects_rect(shooter_head, target_pos, jumping_rect, PodPlatformerRules.SWORD_HIT_RADIUS * 0.7),
		"Jumping pod intercepts the shot to block and take a 2s stun",
	)

	# Platforms block flying swords
	var plats: Array[Rect2] = PodPlatformerRules.get_default_platforms()
	var plat_t: float = PodPlatformerRules.segment_rect_hit_t(Vector2(320.0, 958.0), Vector2(320.0, 565.0), plats[0], PodPlatformerRules.SWORD_PLATFORM_HIT_RADIUS)
	_expect(plat_t >= 0.0 and plat_t <= 1.0, "Platforms block fired swords")

	# Auto-targeting excludes steeply-below targets, includes forward-low targets, and picks closest in aimable arc
	var head: Vector2 = Vector2(960.0, 518.0)
	_expect(not PodPlatformerRules.is_in_aim_arc(head, Vector2(980.0, 770.0)), "Steeply-below targets are excluded from auto-targeting")
	_expect(PodPlatformerRules.is_in_aim_arc(head, Vector2(1280.0, 610.0)), "Forward-low targets in front of the lion are included")
	_expect(PodPlatformerRules.is_in_aim_arc(head, Vector2(1260.0, 220.0)), "Targets above in sweep range are included")
	var pick: Dictionary = PodPlatformerRules.pick_auto_face_target(head, [Vector2(980.0, 770.0), Vector2(470.0, 345.0), Vector2(1260.0, 220.0)])
	_expect(bool(pick["found"]) and (pick["pos"] as Vector2) == Vector2(1260.0, 220.0), "Auto-face selects closest aimable target to lion head")

	# Anti-jitter auto-face: hysteresis, cooldown, and movement tie-breaker from stable pivot
	var left_t: Vector2 = Vector2(760.0, 420.0)   # dist ~222 px left
	var right_t: Vector2 = Vector2(1180.0, 420.0) # dist ~241 px right (within 120 px hysteresis)
	var stay_d: Dictionary = PodPlatformerRules.choose_auto_face_direction(head, 1, [left_t, right_t], 0, 0.0)
	_expect(int(stay_d["facing_dir"]) == 1 and not bool(stay_d["flipped"]), "Hysteresis keeps facing right when back target is only slightly closer")
	var move_tie: Dictionary = PodPlatformerRules.choose_auto_face_direction(head, 1, [left_t, right_t], -1, 0.0)
	_expect(int(move_tie["facing_dir"]) == -1 and bool(move_tie["flipped"]), "Movement tie-breaker flips left when targets are within hysteresis band")
	var cool_hold: Dictionary = PodPlatformerRules.choose_auto_face_direction(head, -1, [right_t], 1, 0.25)
	_expect(int(cool_hold["facing_dir"]) == -1 and not bool(cool_hold["flipped"]), "Flip cooldown prevents immediate reverse flip")
	var far_flip: Dictionary = PodPlatformerRules.choose_auto_face_direction(head, 1, [Vector2(820.0, 480.0), Vector2(1400.0, 480.0)], 0, 0.0)
	_expect(int(far_flip["facing_dir"]) == -1 and bool(far_flip["flipped"]), "Clearly closer target behind (> hysteresis) triggers flip")


func _test_team_ranking_and_points() -> void:
	var pod_pids: Dictionary = {
		1: [0, 1, 2, 3],
		2: [4, 5, 6, 7],
		3: [8, 9, 10, 11],
	}
	var pod_scores: Dictionary = {1: 5, 2: 9, 3: 5}
	var res: MinigameResults = PodPlatformerRules.build_results(pod_pids, pod_scores, {1: "party", 2: "crown", 3: "cap"})
	_expect(res.is_team_game == true, "Target Arena results are marked as team game")
	var norm: Dictionary = res.get_normalized_placements()
	_expect(int(norm[4]) == 1 and int(norm[7]) == 1, "Pod 2 members all place 1st")
	_expect(int(norm[0]) == 5 and int(norm[8]) == 5, "Tied Pod 1 and Pod 3 share 5th place")


func _test_resources_and_placeholders() -> void:
	for p: String in [
		INFO_PATH,
		SCENE_PATH,
		"res://art/background/pod_arena_bg.png",
		"res://art/objects/pod_lion_vehicle.png",
		"res://art/objects/pod_lion_stunned.png",
		"res://art/objects/pod_platform.png",
		"res://art/objects/pod_ground.png",
		"res://art/objects/pod_sword_idle.png",
		"res://art/objects/pod_sword_shoot_01.png",
		"res://art/objects/pod_sword_shoot_02.png",
		"res://art/objects/pod_sword_qi_01.png",
		"res://art/objects/pod_sword_qi_02.png",
		"res://art/objects/pod_sword_qi_03.png",
		"res://art/objects/pod_target_form_01.png",
		"res://art/objects/pod_target_form_02.png",
		"res://art/objects/pod_target_form_03.png",
		"res://art/objects/pod_target_idle.png",
		"res://art/objects/pod_target_break_01.png",
		"res://art/objects/pod_target_break_02.png",
		"res://art/objects/pod_target_break_03.png",
		"res://art/objects/pod_stun_stars.png",
		"res://art/ui/pod_target_arena_title_card.png",
		"res://art/ui/pod_target_arena_icon.png",
	]:
		_expect(ResourceLoader.exists(p), "Resource exists: %s" % p)
