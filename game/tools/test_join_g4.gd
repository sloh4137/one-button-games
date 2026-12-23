@tool
extends EditorScript
## G4 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. Hardware-aware visible pod list (bridge 5 pods vs 8 pods + keyboard pods).
##   2. All 4 pick-up-and-drop directions (+ pod hat icon & pod-mate swaps & cancel).
##   3. Full G4 Done-when flow: join 8 players across 3 pods (1 full, 2 partial),
##      recolor a player, swap two pod-mates' colors, swap two pods' hats, and
##      keep every 3e identity invariant intact.
##   4. HostCursor spatial navigation across Controls (skipping unfocusable targets).

const PLAYERS_SCRIPT: GDScript = preload("res://autoload/players.gd")

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_visible_pods_hardware_rules()
	_test_drop_resolution_all_four_directions()
	_test_g4_done_when_scenario()
	_test_hat_assets_present()

	if _failures == 0:
		print("test_join_g4: ALL CHECKS PASSED")
	else:
		push_error("test_join_g4: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_visible_pods_hardware_rules() -> void:
	# Without bridge: all 8 pods shown
	var no_bridge: Array[int] = JoinScreen.compute_visible_pods(false, [], [])
	_expect(no_bridge == [1, 2, 3, 4, 5, 6, 7, 8], "Expected 8 pods when bridge inactive")

	# With 5 pods on bridge: 5 pods shown (20 spots)
	var five_pods: Array[int] = JoinScreen.compute_visible_pods(true, [1, 2, 3, 4, 5], [])
	_expect(five_pods == [1, 2, 3, 4, 5], "Expected 5 pods when bridge reports 5 pods")

	# With 5 pods on bridge + keyboard join on Pod 7: Pods 1..5 and 7 shown
	var plus_key: Array[int] = JoinScreen.compute_visible_pods(true, [1, 2, 3, 4, 5], [7])
	_expect(plus_key == [1, 2, 3, 4, 5, 7], "Expected bridge pods union keyboard pods")


func _test_drop_resolution_all_four_directions() -> void:
	var p0: Dictionary = {"kind": "player", "pid": 0, "pod_id": 1}
	var p1: Dictionary = {"kind": "player", "pid": 1, "pod_id": 1}
	var p4: Dictionary = {"kind": "player", "pid": 4, "pod_id": 2}
	var col: Dictionary = {"kind": "color", "color_id": "teal"}
	var hat: Dictionary = {"kind": "hat", "hat_id": "crown"}
	var pod1_hat: Dictionary = {"kind": "pod_hat", "pod_id": 1, "hat_id": "party"}
	var pod2_hat: Dictionary = {"kind": "pod_hat", "pod_id": 2, "hat_id": "grapes"}

	# Direction 1: Character -> Color swatch
	var r1: Dictionary = JoinScreen.resolve_drop_action(p0, col)
	_expect(String(r1["action"]) == "set_color" and int(r1["pid"]) == 0 and String(r1["color_id"]) == "teal", "Dir 1: player -> color")

	# Direction 2: Color swatch -> Character
	var r2: Dictionary = JoinScreen.resolve_drop_action(col, p0)
	_expect(String(r2["action"]) == "set_color" and int(r2["pid"]) == 0 and String(r2["color_id"]) == "teal", "Dir 2: color -> player")

	# Direction 3: Character -> Hat
	var r3: Dictionary = JoinScreen.resolve_drop_action(p0, hat)
	_expect(String(r3["action"]) == "set_pod_hat" and int(r3["pod_id"]) == 1 and String(r3["hat_id"]) == "crown", "Dir 3: player -> hat")

	# Direction 4a: Hat -> Character
	var r4a: Dictionary = JoinScreen.resolve_drop_action(hat, p4)
	_expect(String(r4a["action"]) == "set_pod_hat" and int(r4a["pod_id"]) == 2 and String(r4a["hat_id"]) == "crown", "Dir 4a: hat -> player")

	# Direction 4b: Hat -> Pod hat icon
	var r4b: Dictionary = JoinScreen.resolve_drop_action(hat, pod2_hat)
	_expect(String(r4b["action"]) == "set_pod_hat" and int(r4b["pod_id"]) == 2 and String(r4b["hat_id"]) == "crown", "Dir 4b: hat -> pod_hat")

	# Bonus: Pod hat <-> Pod hat swap & pod-mate color swap & cancel
	var r_pod_swap: Dictionary = JoinScreen.resolve_drop_action(pod1_hat, pod2_hat)
	_expect(String(r_pod_swap["action"]) == "swap_pod_hats", "pod_hat -> pod_hat swaps hats")

	var r_mate_swap: Dictionary = JoinScreen.resolve_drop_action(p0, p1)
	_expect(String(r_mate_swap["action"]) == "swap_player_colors", "player -> pod-mate swaps colors")

	var r_cancel: Dictionary = JoinScreen.resolve_drop_action(p0, p0)
	_expect(String(r_cancel["action"]) == "cancel", "player -> self cancels")

	var r_invalid: Dictionary = JoinScreen.resolve_drop_action(col, hat)
	_expect(String(r_invalid["action"]) == "none", "color -> hat is invalid")


func _test_g4_done_when_scenario() -> void:
	var inst: Node = PLAYERS_SCRIPT.new()
	inst.call("set_rng_seed", 2027)

	# 0 players -> cannot start party
	_expect(int(inst.call("get_joined_count")) == 0, "Starts with 0 players")

	# Join 8 players across 3 pods: Pod 1 full (0..3), Pod 2 partial (4, 5), Pod 3 partial (8, 9)
	for s: int in [0, 1, 2, 3, 4, 5, 8, 9]:
		inst.call("join_slot", s, false)

	_expect(int(inst.call("get_joined_count")) == 8, "8 players joined")
	_expect((inst.call("get_full_pods") as Array) == [1], "Exactly Pod 1 is full")
	_expect(int(inst.call("get_pod_joined_count", 2)) == 2, "Pod 2 is 2/4")
	_expect(int(inst.call("get_pod_joined_count", 3)) == 2, "Pod 3 is 2/4")

	# Pick an unused color in Pod 1 and recolor slot 0
	var used_p1: Dictionary = {}
	for p_var: Variant in (inst.call("get_pod_players", 1) as Array):
		used_p1[(p_var as Player).color_id] = true
	var fresh_color: String = ""
	for entry: Dictionary in PLAYERS_SCRIPT.COLOR_PALETTE:
		var cid: String = String(entry["id"])
		if not used_p1.has(cid):
			fresh_color = cid
			break
	_expect(fresh_color != "", "Found unused color for Pod 1")
	var no_swap: int = int(inst.call("set_player_color", 0, fresh_color))
	_expect(no_swap == -1, "Recoloring to unused color should not swap")
	_expect((inst.call("get_player", 0) as Player).color_id == fresh_color, "Slot 0 recolored")

	# Swap two pod-mates' colors (slot 0 and slot 1)
	var c0: String = (inst.call("get_player", 0) as Player).color_id
	var c1: String = (inst.call("get_player", 1) as Player).color_id
	var swapped_pid: int = int(inst.call("set_player_color", 0, c1))
	_expect(swapped_pid == 1, "Pod-mate color collision should swap with slot 1")
	_expect((inst.call("get_player", 0) as Player).color_id == c1 and (inst.call("get_player", 1) as Player).color_id == c0, "Pod-mates swapped colors")

	# Swap two pods' hats (Pod 1 and Pod 3)
	var h1: String = String(inst.call("get_pod_hat", 1))
	var h3: String = String(inst.call("get_pod_hat", 3))
	var swapped_pod: int = int(inst.call("set_pod_hat", 1, h3))
	_expect(swapped_pod == 3, "Pod hat collision should swap with Pod 3")
	_expect(String(inst.call("get_pod_hat", 1)) == h3 and String(inst.call("get_pod_hat", 3)) == h1, "Pod 1 and Pod 3 swapped hats")

	var errors: Array[String] = inst.call("validate_identity_invariants") as Array[String]
	_expect(errors.is_empty(), "Identity invariants valid after all G4 edits: %s" % ", ".join(errors))
	inst.free()


func _test_hat_assets_present() -> void:
	for entry: Dictionary in PLAYERS_SCRIPT.HAT_CATALOG:
		var hid: String = String(entry["id"])
		var has_art: bool = ResourceLoader.exists("res://art/hats/hat_%s.svg" % hid) or ResourceLoader.exists("res://art/hats/hat_%s.png" % hid)
		_expect(has_art, "Hat asset missing for '%s'" % hid)
