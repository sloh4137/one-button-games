@tool
extends EditorScript
## G3 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. Across 100 random rolls of 32 players, no two pod-mates ever share a color,
##      no two pods ever share a hat, and every pod-mate wears their pod's hat.
##   2. Join-on-press only: slots that never press are never added.
##   3. Full-pod tracking accurately tracks partial vs 4/4 pods.
##   4. Color & hat swaps preserve all 3e invariants.
##   5. PER_PLAYER and PER_POD produce the expected scale note names.

const PLAYERS_SCRIPT: GDScript = preload("res://autoload/players.gd")

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_100_random_rolls_32_players()
	_test_join_on_press_only_and_full_pods()
	_test_swaps_preserve_invariants()
	_test_note_modes()

	if _failures == 0:
		print("test_players_g3: ALL CHECKS PASSED (including 100 x 32-player random rolls)")
	else:
		push_error("test_players_g3: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _new_players_instance(seed_val: int) -> Node:
	var inst: Node = PLAYERS_SCRIPT.new()
	inst.call("set_rng_seed", seed_val)
	return inst


func _test_100_random_rolls_32_players() -> void:
	for roll: int in range(100):
		var inst: Node = _new_players_instance(1000 + roll)
		# Join all 32 slots in randomized order to stress pod/color assignment
		var order: Array[int] = []
		for s: int in range(32):
			order.append(s)
		order.shuffle()
		for s: int in order:
			inst.call("join_slot", s, true)

		_expect(int(inst.call("get_joined_count")) == 32, "Roll %d: expected 32 players" % roll)
		_expect((inst.call("get_full_pods") as Array).size() == 8, "Roll %d: expected 8 full pods" % roll)
		var errors: Array[String] = inst.call("validate_identity_invariants") as Array[String]
		_expect(errors.is_empty(), "Roll %d invariant failure: %s" % [roll, ", ".join(errors)])
		inst.free()


func _test_join_on_press_only_and_full_pods() -> void:
	var inst: Node = _new_players_instance(42)
	# Join Pod 1 completely (slots 0..3) and Pod 3 partially (slots 8, 10)
	for s: int in [0, 1, 2, 3, 8, 10]:
		inst.call("join_slot", s, false)

	_expect(int(inst.call("get_joined_count")) == 6, "Only pressed slots should join")
	_expect(not bool(inst.call("has_player", 4)), "Unpressed slot 4 must never be added")
	_expect(not bool(inst.call("has_player", 9)), "Unpressed slot 9 must never be added")
	_expect(bool(inst.call("is_pod_full", 1)), "Pod 1 should be full")
	_expect(not bool(inst.call("is_pod_full", 2)), "Pod 2 should not be full")
	_expect(not bool(inst.call("is_pod_full", 3)), "Pod 3 (2/4) should not be full")
	_expect((inst.call("get_full_pods") as Array) == [1], "Full pods should be [1]")
	_expect((inst.call("get_active_pods") as Array) == [1, 3], "Active pods should be [1, 3]")
	_expect((inst.call("validate_identity_invariants") as Array).is_empty(), "Partial roster invariants")
	inst.free()


func _test_swaps_preserve_invariants() -> void:
	var inst: Node = _new_players_instance(77)
	for s: int in range(8):
		inst.call("join_slot", s, true)

	# Give slot 0 the color of pod-mate slot 1 -> should swap
	var p0: Player = inst.call("get_player", 0) as Player
	var p1: Player = inst.call("get_player", 1) as Player
	var c0: String = p0.color_id
	var c1: String = p1.color_id
	var swapped_pid: int = int(inst.call("set_player_color", 0, c1))
	_expect(swapped_pid == 1, "Color collision in same pod should swap with slot 1")
	_expect(p0.color_id == c1 and p1.color_id == c0, "Colors should be swapped cleanly")

	# Give Pod 1 the hat of Pod 2 -> should swap pods' hats
	var h1: String = String(inst.call("get_pod_hat", 1))
	var h2: String = String(inst.call("get_pod_hat", 2))
	var swapped_pod: int = int(inst.call("set_pod_hat", 1, h2))
	_expect(swapped_pod == 2, "Hat collision should swap with Pod 2")
	_expect(String(inst.call("get_pod_hat", 1)) == h2 and String(inst.call("get_pod_hat", 2)) == h1, "Pod hats swapped")
	_expect((inst.call("validate_identity_invariants") as Array).is_empty(), "Post-swap invariants")
	inst.free()


func _test_note_modes() -> void:
	var inst: Node = _new_players_instance(99)
	var c_major: MusicScale = MusicScale.preset("major", 0)
	for s: int in range(16):
		inst.call("join_slot", s, true)

	# PER_PLAYER: slots 0..6 = C4..B4, slot 7 = C5, slot 14 = C3
	var want_pp: Array[String] = ["C4", "D4", "E4", "F4", "G4", "A4", "B4", "C5"]
	for s: int in range(want_pp.size()):
		var got: String = String(inst.call("get_player_note_name", s, c_major, int(MusicScale.NoteMode.PER_PLAYER)))
		_expect(got == want_pp[s], "PER_PLAYER slot %d: expected %s, got %s" % [s, want_pp[s], got])
	var got14: String = String(inst.call("get_player_note_name", 14, c_major, int(MusicScale.NoteMode.PER_PLAYER)))
	_expect(got14 == "C3", "PER_PLAYER slot 14: expected C3, got %s" % got14)

	# PER_POD: Pod 1 (0..3) = C4 C5 C3 C6, Pod 2 (4..7) = D4 D5 D3 D6, Pod 3 (8..11) = E4 E5 E3 E6
	var want_pod1: Array[String] = ["C4", "C5", "C3", "C6"]
	var want_pod2: Array[String] = ["D4", "D5", "D3", "D6"]
	var want_pod3: Array[String] = ["E4", "E5", "E3", "E6"]
	for b: int in range(4):
		_expect(String(inst.call("get_player_note_name", b, c_major, int(MusicScale.NoteMode.PER_POD))) == want_pod1[b], "PER_POD pod 1 btn %d" % b)
		_expect(String(inst.call("get_player_note_name", 4 + b, c_major, int(MusicScale.NoteMode.PER_POD))) == want_pod2[b], "PER_POD pod 2 btn %d" % b)
		_expect(String(inst.call("get_player_note_name", 8 + b, c_major, int(MusicScale.NoteMode.PER_POD))) == want_pod3[b], "PER_POD pod 3 btn %d" % b)
	inst.free()
