@tool
extends EditorScript
## Stage 7 — Pill-Refining Platform Waves automated verification script
## (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. 12 side spawn points (6 left + 6 right; 8 ground jumpers + 4 fast flyers)
##      with pre-set waypoint paths leading to the central Instructor & Cauldron.
##   2. Wave schedule stops before 60s, spreads across spawn points, and spawns
##      flying enemies strictly less often than ground enemies.
##   3. 12 countdown herbs launch across the 60s timer and land cleanly at 60s.
##   4. Team kill ranking & scoreboard points work cleanly with ties.
##   5. All Stage 7 scenes, resources, and 20 placeholder PNGs load cleanly.

const INFO_PATH: String = "res://minigames/pod_platformer/arena_waves/info.tres"
const SCENE_PATH: String = "res://minigames/pod_platformer/arena_waves/arena_waves.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_spawn_points_and_preset_paths()
	_test_wave_schedule_and_herb_timing()
	_test_team_kill_ranking()
	_test_resources_and_placeholders()

	if _failures == 0:
		print("test_arena_waves_g12: ALL CHECKS PASSED")
	else:
		push_error("test_arena_waves_g12: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_spawn_points_and_preset_paths() -> void:
	var spawns: Array[ArenaWavesRules.SpawnPointSpec] = ArenaWavesRules.get_spawn_points()
	_expect(spawns.size() == 12, "Exactly 12 side spawn points exist")
	var left_cnt: int = 0
	var right_cnt: int = 0
	var ground_cnt: int = 0
	var flying_cnt: int = 0

	for s: ArenaWavesRules.SpawnPointSpec in spawns:
		if s.side < 0:
			left_cnt += 1
			_expect(s.portal_pos.x < 220.0, "Left spawn %d near left edge" % s.index)
		else:
			right_cnt += 1
			_expect(s.portal_pos.x > 1700.0, "Right spawn %d near right edge" % s.index)
		if s.kind == ArenaWavesRules.EnemyKind.GROUND:
			ground_cnt += 1
		else:
			flying_cnt += 1
		_expect(s.waypoints.size() >= 4, "Spawn %d has pre-set multi-step path" % s.index)
		var last_pt: Vector2 = s.waypoints[s.waypoints.size() - 1]["pos"] as Vector2
		_expect(last_pt.distance_to(ArenaWavesRules.INSTRUCTOR_POS) <= 130.0, "Spawn %d pre-set path reaches the Instructor" % s.index)

	_expect(left_cnt == 6 and right_cnt == 6, "6 left + 6 right side spawn points")
	_expect(ground_cnt == 8 and flying_cnt == 4, "8 ground jumper + 4 fast flyer spawn points")
	_expect(ArenaWavesRules.FLYING_ENEMY_SPEED > ArenaWavesRules.GROUND_ENEMY_SPEED, "Flying enemies move faster than ground enemies")


func _test_wave_schedule_and_herb_timing() -> void:
	var events: Array[ArenaWavesRules.WaveSpawnEvent] = ArenaWavesRules.generate_wave_schedule(8, 60.0, 777)
	_expect(events.size() >= 30, "8-pod 60s match generates rich multi-wave spawns")
	var g_count: int = 0
	var f_count: int = 0
	var used_spawns: Dictionary = {}
	for ev: ArenaWavesRules.WaveSpawnEvent in events:
		_expect(ev.trigger_time < 60.0, "No spawns scheduled at/after 60s")
		used_spawns[ev.spawn_index] = true
		if ev.kind == ArenaWavesRules.EnemyKind.GROUND:
			g_count += 1
		else:
			f_count += 1
	_expect(used_spawns.size() == 12, "8-pod wave schedule exercises all 12 side spawn points")
	_expect(f_count > 0 and f_count < g_count, "Flying enemies spawn less often than ground enemies (%d vs %d)" % [f_count, g_count])

	var herbs: Array[Vector2] = ArenaWavesRules.get_herb_rest_positions()
	_expect(herbs.size() == ArenaWavesRules.HERB_COUNT, "12 countdown herbs surround the instructor")
	var last_launch: float = ArenaWavesRules.get_herb_launch_time(ArenaWavesRules.HERB_COUNT - 1, 60.0)
	_expect(is_equal_approx(last_launch + ArenaWavesRules.HERB_FLIGHT_SEC, 60.0), "Final herb lands in pot right at 60s")


func _test_team_kill_ranking() -> void:
	var pod_pids: Dictionary = {1: [0, 1, 2, 3], 2: [4, 5, 6, 7], 3: [8, 9, 10, 11]}
	var pod_kills: Dictionary = {1: 11, 2: 18, 3: 11}
	var res: MinigameResults = ArenaWavesRules.build_results(pod_pids, pod_kills, {1: "party", 2: "crown", 3: "cap"})
	_expect(res.is_team_game == true, "Stage 7 results are marked as team game")
	var norm: Dictionary = res.get_normalized_placements()
	_expect(int(norm[4]) == 1 and int(norm[7]) == 1, "Highest-kill Pod 2 places 1st")
	_expect(int(norm[0]) == 5 and int(norm[8]) == 5, "Tied pods share 5th place")


func _test_resources_and_placeholders() -> void:
	for p: String in [
		INFO_PATH,
		SCENE_PATH,
		"res://art/background/waves_arena_bg.png",
		"res://art/objects/waves_instructor_refine.png",
		"res://art/objects/waves_cauldron.png",
		"res://art/objects/waves_herb_01.png",
		"res://art/objects/waves_herb_02.png",
		"res://art/objects/waves_herb_03.png",
		"res://art/objects/waves_herb_04.png",
		"res://art/objects/waves_portal_01.png",
		"res://art/objects/waves_portal_02.png",
		"res://art/objects/waves_portal_03.png",
		"res://art/objects/waves_enemy_ground_01.png",
		"res://art/objects/waves_enemy_ground_02.png",
		"res://art/objects/waves_enemy_flying_01.png",
		"res://art/objects/waves_enemy_flying_02.png",
		"res://art/objects/waves_enemy_defeat.png",
		"res://art/objects/waves_pill_success_01.png",
		"res://art/objects/waves_pill_success_02.png",
		"res://art/objects/waves_pill_success_03.png",
		"res://art/ui/pod_arena_waves_title_card.png",
		"res://art/ui/pod_arena_waves_icon.png",
	]:
		_expect(ResourceLoader.exists(p), "Resource exists: %s" % p)
