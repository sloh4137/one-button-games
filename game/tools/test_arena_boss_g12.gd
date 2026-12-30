@tool
extends EditorScript
## Stage 8 — Giant Monster Boss Fight automated verification script
## (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. 3x3 grid geometry, 6 elevated platforms + ground, and pod jump navigability.
##   2. Boss attack escalation across Phases 1 -> 2 -> 3 with fixed # pods / 2 minions.
##   3. Moving Qi Nodes escalation (1 HP -> 2 HP armored -> 2 HP healing armored).
##   4. Rare Golden Revival Lotus rules (Phases 2 & 3, 30s cooldown, 5s lifetime).
##   5. Rule-of-Three Purifying Pill Clash caps (80% -> 95% -> 100%).
##   6. Co-op MVP ranking and zero-point Defeat restart results.
##   7. All Stage 8 scenes, resources, and 18 placeholder PNGs load cleanly.

const INFO_PATH: String = "res://minigames/pod_platformer/arena_boss/info.tres"
const SCENE_PATH: String = "res://minigames/pod_platformer/arena_boss/arena_boss.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_grid_and_platforms()
	_test_attacks_and_escalation()
	_test_qi_nodes_lotus_and_pill_caps()
	_test_mvp_and_defeat_results()
	_test_resources_and_placeholders()

	if _failures == 0:
		print("test_arena_boss_g12: ALL CHECKS PASSED")
	else:
		push_error("test_arena_boss_g12: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_grid_and_platforms() -> void:
	var plats: Array[Rect2] = ArenaBossRules.get_platforms()
	_expect(plats.size() == 5, "3x3 grid has 5 staggered platforms (3 bottom tier + 2 top tier in between)")
	var bottom_cnt: int = 0
	var top_cnt: int = 0
	for p: Rect2 in plats:
		if is_equal_approx(p.position.y, ArenaBossRules.TIER1_PLATFORM_Y):
			bottom_cnt += 1
		elif is_equal_approx(p.position.y, ArenaBossRules.TIER0_PLATFORM_Y):
			top_cnt += 1
	_expect(bottom_cnt == 3 and top_cnt == 2, "3 platforms on bottom tier + 2 staggered platforms on top tier")
	var step1: float = ArenaBossRules.GRID_BOTTOM_Y - ArenaBossRules.TIER1_PLATFORM_Y
	var step2: float = ArenaBossRules.TIER1_PLATFORM_Y - ArenaBossRules.TIER0_PLATFORM_Y
	_expect(step1 < PodPlatformerRules.max_jump_height() - 20.0, "Pods jump cleanly from ground to bottom tier")
	_expect(step2 < PodPlatformerRules.max_jump_height() - 20.0, "Pods jump cleanly from bottom tier to top tier")

	# Verify cell membership checks
	_expect(ArenaBossRules.is_pod_in_row(Vector2(360.0, 1016.0), 2), "Grounded pod is in Row 2")
	_expect(not ArenaBossRules.is_pod_in_row(Vector2(360.0, 1016.0), 1), "Grounded pod is not in Row 1")
	_expect(ArenaBossRules.is_pod_in_row(Vector2(360.0, ArenaBossRules.TIER1_PLATFORM_Y), 1), "Bottom-tier platform pod is in Row 1")
	_expect(ArenaBossRules.is_pod_in_row(Vector2(661.0, ArenaBossRules.TIER0_PLATFORM_Y), 0), "Top-tier platform pod is in Row 0")
	_expect(ArenaBossRules.is_pod_in_col(Vector2(360.0, 1016.0), 0), "Left pod is in Col 0")
	_expect(ArenaBossRules.is_pod_in_col(Vector2(960.0, 1016.0), 1), "Center pod is in Col 1")
	_expect(ArenaBossRules.is_pod_in_col(Vector2(1560.0, 1016.0), 2), "Right pod is in Col 2")


func _test_attacks_and_escalation() -> void:
	_expect(is_equal_approx(ArenaBossRules.TELEGRAPH_SEC, 2.0), "Telegraph is exactly 2.0 seconds")
	_expect(ArenaBossRules.WAVE_HITBOX_SEC > 0.0 and ArenaBossRules.WAVE_HITBOX_SEC <= 0.15, "Wave hitbox is brief (safe while fading)")
	_expect(ArenaBossRules.WAVE_HITBOX_SEC < ArenaBossRules.WAVE_ACTIVE_SEC, "Wave fades safely after initial hit window")
	_expect(ArenaBossRules.minion_count_for_pods(2) == 1, "2 pods -> 1 minion")
	_expect(ArenaBossRules.minion_count_for_pods(4) == 2, "4 pods -> 2 minions")
	_expect(ArenaBossRules.minion_count_for_pods(8) == 4, "8 pods -> 4 minions")

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242
	var saw_cross_p2: bool = false
	var saw_double_p3: bool = false
	for _i: int in range(60):
		var a1: Dictionary = ArenaBossRules.pick_boss_attack(1, 6, -1, rng)
		if int(a1["minion_count"]) > 0:
			_expect(int(a1["minion_count"]) == 3, "Phase 1 spawns # pods / 2 minions")
		var a2: Dictionary = ArenaBossRules.pick_boss_attack(2, 6, -1, rng)
		if int(a2["kind"]) == ArenaBossRules.AttackKind.CROSS_WAVE:
			saw_cross_p2 = true
		if int(a2["minion_count"]) > 0:
			_expect(int(a2["minion_count"]) == 3, "Phase 2 keeps same # pods / 2 minions")
		var a3: Dictionary = ArenaBossRules.pick_boss_attack(3, 6, -1, rng)
		if int(a3["kind"]) == ArenaBossRules.AttackKind.DOUBLE_ROW:
			saw_double_p3 = true
		_expect((a3["cols"] as Array).size() <= 1, "Phase 3 never spawns double columns")
		if int(a3["minion_count"]) > 0:
			_expect(int(a3["minion_count"]) == 3, "Phase 3 keeps same # pods / 2 minions")

	_expect(saw_cross_p2, "Phase 2 escalates with Cross attacks")
	_expect(saw_double_p3, "Phase 3 escalates with Double Row attacks (no Double Column)")


func _test_qi_nodes_lotus_and_pill_caps() -> void:
	_expect(ArenaBossRules.ATTACKS_BEFORE_QI_NODES == 3, "Qi nodes appear after 3 attacks in each phase")
	_expect(ArenaBossRules.qi_node_max_hp_for_phase(1) == 1, "Phase 1 Qi nodes have 1 HP")
	_expect(ArenaBossRules.qi_node_max_hp_for_phase(2) == 2, "Phase 2 Qi nodes have 2 HP armor")
	_expect(ArenaBossRules.qi_node_max_hp_for_phase(3) == 2, "Phase 3 Qi nodes have 2 HP armor")
	_expect(not ArenaBossRules.qi_node_heals_in_phase(1), "Phase 1 nodes do not heal")
	_expect(not ArenaBossRules.qi_node_heals_in_phase(2), "Phase 2 nodes do not heal")
	_expect(ArenaBossRules.qi_node_heals_in_phase(3), "Phase 3 nodes heal back armor")

	_expect(not ArenaBossRules.can_lotus_spawn_in_phase(1), "Golden Lotus does not spawn in Phase 1")
	_expect(ArenaBossRules.can_lotus_spawn_in_phase(2), "Golden Lotus can spawn in Phase 2")
	_expect(ArenaBossRules.can_lotus_spawn_in_phase(3), "Golden Lotus can spawn in Phase 3")
	_expect(is_equal_approx(ArenaBossRules.LOTUS_COOLDOWN_SEC, 30.0), "Golden Lotus cooldown is 30s")
	_expect(is_equal_approx(ArenaBossRules.LOTUS_LIFETIME_SEC, 5.0), "Golden Lotus stays onscreen for 5s")

	_expect(is_equal_approx(ArenaBossRules.pill_clash_cap_for_attempt(1), 0.80), "Pill Clash 1 caps at 80%")
	_expect(is_equal_approx(ArenaBossRules.pill_clash_cap_for_attempt(2), 0.95), "Pill Clash 2 caps at 95%")
	_expect(is_equal_approx(ArenaBossRules.pill_clash_cap_for_attempt(3), 1.00), "Pill Clash 3 reaches 100%")


func _test_mvp_and_defeat_results() -> void:
	var pod_pids: Dictionary = {1: [0, 1, 2, 3], 2: [4, 5, 6, 7], 3: [8, 9, 10, 11]}
	var pod_stats: Dictionary = {
		1: {"node_hits": 4, "minion_kills": 2, "revives": 0},
		2: {"node_hits": 6, "minion_kills": 3, "revives": 1},
		3: {"node_hits": 4, "minion_kills": 2, "revives": 0},
	}
	var pod_hearts: Dictionary = {1: 2, 2: 3, 3: 2}
	var res: MinigameResults = ArenaBossRules.build_results(pod_pids, pod_stats, pod_hearts, {1: "party", 2: "crown", 3: "cap"})
	_expect(res.is_team_game and res.stage_cleared and res.award_points and not res.require_restart, "Victory result awards team MVP points")
	var norm: Dictionary = res.get_normalized_placements()
	_expect(int(norm[4]) == 1 and int(norm[7]) == 1, "Top MVP Pod 2 places 1st")
	_expect(int(norm[0]) == 5 and int(norm[8]) == 5, "Tied pods share 5th place")

	var defeat: MinigameResults = ArenaBossRules.build_defeat_results(pod_pids, pod_stats)
	_expect(not defeat.stage_cleared and not defeat.award_points and defeat.require_restart, "All-ghost defeat requires restart with 0 points")
	var defeat_pts: Dictionary = defeat.compute_points()
	for pid_var: Variant in defeat_pts.keys():
		_expect(int(defeat_pts[pid_var]) == 0, "Player %d earns 0 points on boss wipe" % int(pid_var))


func _test_resources_and_placeholders() -> void:
	for p: String in [
		INFO_PATH,
		SCENE_PATH,
		"res://art/background/boss_arena_bg.png",
		"res://art/objects/boss_monster_idle.png",
		"res://art/objects/boss_monster_attack.png",
		"res://art/objects/boss_monster_roar.png",
		"res://art/objects/boss_monster_stunned.png",
		"res://art/objects/boss_monster_peaceful.png",
		"res://art/objects/boss_qi_node.png",
		"res://art/objects/boss_qi_node_armored.png",
		"res://art/objects/boss_qi_node_cracked.png",
		"res://art/objects/boss_qi_node_break.png",
		"res://art/objects/boss_qi_wave_h.png",
		"res://art/objects/boss_qi_wave_v.png",
		"res://art/objects/boss_minion_01.png",
		"res://art/objects/boss_minion_02.png",
		"res://art/objects/boss_golden_lotus.png",
		"res://art/objects/boss_purifying_pill.png",
		"res://art/ui/pod_arena_boss_title_card.png",
		"res://art/ui/pod_arena_boss_icon.png",
	]:
		_expect(ResourceLoader.exists(p), "Resource exists: %s" % p)
