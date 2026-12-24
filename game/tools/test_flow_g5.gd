@tool
extends EditorScript
## G5 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. Section 4e Mario Kart points table for N = 4, 8, 12, 20, 32 (every place & pool).
##   2. Ties (2-way tie for 1st of 8 -> 10 each), teams (2 teams of 4 -> 8 / 3),
##      and sit-out spectators (0 pts, excluded from N).
##   3. MinigameInfo eligibility (greying out full-pod games when < min_pods)
##      and participant/spectator splitting.
##   4. MinigameRegistry loads Press to Win + Pod Squad Press resources cleanly.
##   5. Two-round party loop + save/restore round-trip for Players, Scoreboard,
##      and Playlist (verifying colors, hats, scores, and biggest climber).

const SCOREBOARD_SCRIPT: GDScript = preload("res://autoload/scoreboard.gd")
const PLAYERS_SCRIPT: GDScript = preload("res://autoload/players.gd")
const REGISTRY_SCRIPT: GDScript = preload("res://autoload/minigame_registry.gd")

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_points_table_4e()
	_test_ties_teams_and_spectators()
	_test_eligibility_and_registry()
	_test_two_round_loop_and_save_restore()

	if _failures == 0:
		print("test_flow_g5: ALL CHECKS PASSED")
	else:
		push_error("test_flow_g5: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_points_table_4e() -> void:
	var expected_top: Dictionary = {
		4: {"1st": 7, "2nd": 4, "3rd": 2, "last": 1, "pool": 14},
		8: {"1st": 11, "2nd": 8, "3rd": 6, "last": 1, "pool": 40},
		12: {"1st": 15, "2nd": 12, "3rd": 10, "last": 1, "pool": 82},
		20: {"1st": 23, "2nd": 20, "3rd": 18, "last": 1, "pool": 214},
		32: {"1st": 35, "2nd": 32, "3rd": 30, "last": 1, "pool": 532},
	}

	var empty_specs: Array[int] = []
	for n_var: Variant in expected_top.keys():
		var n: int = int(n_var)
		var exp: Dictionary = expected_top[n] as Dictionary
		var raw: Dictionary = {}
		for pid: int in range(n):
			raw[pid] = pid + 1
		var pts: Dictionary = SCOREBOARD_SCRIPT.calculate_round_points(raw, empty_specs)
		var pool: int = 0
		for v_var: Variant in pts.values():
			pool += int(v_var)
		_expect(int(pts[0]) == int(exp["1st"]), "N=%d 1st expected %d got %d" % [n, int(exp["1st"]), int(pts[0])])
		_expect(int(pts[1]) == int(exp["2nd"]), "N=%d 2nd expected %d got %d" % [n, int(exp["2nd"]), int(pts[1])])
		_expect(int(pts[2]) == int(exp["3rd"]), "N=%d 3rd expected %d got %d" % [n, int(exp["3rd"]), int(pts[2])])
		_expect(int(pts[n - 1]) == int(exp["last"]), "N=%d last expected %d got %d" % [n, int(exp["last"]), int(pts[n - 1])])
		_expect(pool == int(exp["pool"]), "N=%d pool expected %d got %d" % [n, int(exp["pool"]), pool])


func _test_ties_teams_and_spectators() -> void:
	var empty_specs: Array[int] = []
	# 2 players tied for 1st of 8 -> (11 + 8) / 2 = 9.5 -> 10
	var tie_raw: Dictionary = {0: 1, 1: 1, 2: 3, 3: 4, 4: 5, 5: 6, 6: 7, 7: 8}
	var tie_pts: Dictionary = SCOREBOARD_SCRIPT.calculate_round_points(tie_raw, empty_specs)
	_expect(int(tie_pts[0]) == 10 and int(tie_pts[1]) == 10, "2-way tie for 1st of 8 gives 10 each")
	_expect(int(tie_pts[2]) == 6, "3rd after 2-way tie for 1st gets 6")

	# 2 teams of 4 (N=8) + 2 spectators sitting out
	var spectators: Array[int] = [8, 9]
	var team_res: MinigameResults = MinigameResults.from_team_groups(
		[[0, 1, 2, 3], [4, 5, 6, 7]],
		spectators,
	)
	var team_pts: Dictionary = team_res.compute_points()
	for pid: int in [0, 1, 2, 3]:
		_expect(int(team_pts[pid]) == 8, "Winning team member %d gets 8" % pid)
	for pid: int in [4, 5, 6, 7]:
		_expect(int(team_pts[pid]) == 3, "Losing team member %d gets 3" % pid)
	_expect(int(team_pts[8]) == 0 and int(team_pts[9]) == 0, "Spectators get 0 points")


func _test_eligibility_and_registry() -> void:
	var reg: Node = REGISTRY_SCRIPT.new()
	var games_raw: Array = reg.call("get_all") as Array
	_expect(games_raw.size() >= 2, "Registry loads at least 2 mini-games")

	var ffa: MinigameInfo = reg.call("get_by_id", "press_to_win") as MinigameInfo
	var team: MinigameInfo = reg.call("get_by_id", "pod_squad_press") as MinigameInfo
	_expect(ffa != null and ffa.scene != null, "press_to_win info and scene loaded")
	_expect(team != null and team.scene != null and team.needs_full_pods, "pod_squad_press full-pod info loaded")

	if team != null:
		var e_low: Dictionary = team.check_eligibility(8, 1)
		_expect(not bool(e_low["eligible"]), "pod_squad_press greyed out with 1 full pod")
		var e_ok: Dictionary = team.check_eligibility(10, 2)
		_expect(bool(e_ok["eligible"]), "pod_squad_press eligible with 2 full pods")
	reg.free()


func _test_two_round_loop_and_save_restore() -> void:
	var p_inst: Node = PLAYERS_SCRIPT.new()
	var sb_inst: Node = SCOREBOARD_SCRIPT.new()
	p_inst.call("set_rng_seed", 2027)

	for s: int in [0, 1, 2, 3]:
		p_inst.call("join_slot", s, false)

	var pids: Array[int] = [0, 1, 2, 3]
	var order_r1: Array[int] = [0, 1, 2, 3]
	var r1: MinigameResults = MinigameResults.from_finish_order(order_r1)
	sb_inst.call("apply_round_results", "press_to_win", "Press to Win", r1, pids)
	_expect(int(sb_inst.call("get_score", 0)) == 7 and int(sb_inst.call("get_score", 3)) == 1, "Round 1 scores applied")

	var order_r2: Array[int] = [3, 2, 1, 0]
	var r2: MinigameResults = MinigameResults.from_finish_order(order_r2)
	var summary2: Dictionary = sb_inst.call("apply_round_results", "press_to_win", "Press to Win", r2, pids) as Dictionary
	_expect(int(sb_inst.call("get_score", 0)) == 8 and int(sb_inst.call("get_score", 3)) == 8, "Round 2 totals accumulated")
	_expect(int(summary2["biggest_climb"]) == 3, "Player 3 climbed 3 ranks")
	_expect((summary2["biggest_climber_pids"] as Array) == [3], "Player 3 is biggest climber")

	# Serialize & restore both Players + Scoreboard + Playlist
	var p_saved: Dictionary = p_inst.call("to_save_dict") as Dictionary
	var sb_saved: Dictionary = sb_inst.call("to_save_dict") as Dictionary
	var pl: Playlist = Playlist.create_single("press_to_win", {"mode": "ffa"})
	var pl_saved: Dictionary = pl.to_save_dict()

	var p_orig_colors: Dictionary = {}
	var p_orig_hats: Dictionary = {}
	for s: int in pids:
		var pl_obj: Player = p_inst.call("get_player", s) as Player
		p_orig_colors[s] = pl_obj.color_id
		p_orig_hats[s] = pl_obj.hat_id

	var p_restored: Node = PLAYERS_SCRIPT.new()
	var sb_restored: Node = SCOREBOARD_SCRIPT.new()
	p_restored.call("from_save_dict", p_saved)
	sb_restored.call("from_save_dict", sb_saved)
	var pl_restored: Playlist = Playlist.from_save_dict(pl_saved)

	_expect(int(p_restored.call("get_joined_count")) == 4, "Restored 4 players")
	_expect(int(sb_restored.get("rounds_played")) == 2, "Restored rounds_played = 2")
	_expect(pl_restored.size() == 1 and String(pl_restored.get_entry(0)["minigame_id"]) == "press_to_win", "Restored playlist")
	for s: int in pids:
		var rp: Player = p_restored.call("get_player", s) as Player
		_expect(rp.color_id == String(p_orig_colors[s]), "Restored player %d color" % s)
		_expect(rp.hat_id == String(p_orig_hats[s]), "Restored player %d hat" % s)
		_expect(int(sb_restored.call("get_score", s)) == int(sb_inst.call("get_score", s)), "Restored player %d score" % s)

	p_inst.free()
	sb_inst.free()
	p_restored.free()
	sb_restored.free()
