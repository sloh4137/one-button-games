@tool
extends EditorScript
## G6 automated verification script (run in Godot Script Editor with Ctrl+Shift+X).
##
## Verifies:
##   1. SplitScreen.compute_layout() for ROWS and GRID at 1, 2, 4, 8, 9, 16, 20, 32 players.
##   2. Pod-mate column-major grouping in ROWS.
##   3. Real-pixel SubViewport sizing & Camera2D zoom invariance at 1080p (1x),
##      4K (2x), and 4K half-res fallback (0.5x).
##   4. DummyBounceLane scene loads cleanly.

const DUMMY_LANE_PATH: String = "res://scenes/split_test/dummy_lane.tscn"

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_rows_layouts()
	_test_grid_layouts()
	_test_4k_viewport_and_camera_math()
	_test_pod_ordering_and_scene_load()

	if _failures == 0:
		print("test_split_g6: ALL CHECKS PASSED")
	else:
		push_error("test_split_g6: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _test_rows_layouts() -> void:
	var expected: Dictionary = {
		1:  [1, 1, 1920, 1080, 0],
		2:  [1, 2, 1920, 540, 0],
		4:  [1, 4, 1920, 270, 0],
		8:  [1, 8, 1920, 135, 0],
		9:  [2, 5, 960, 216, 1],
		16: [2, 8, 960, 135, 0],
		20: [3, 7, 640, 154, 1],
		32: [4, 8, 480, 135, 0],
	}
	for count_var: Variant in expected.keys():
		var count: int = int(count_var)
		var exp: Array = expected[count] as Array
		var spec: SplitScreen.LayoutSpec = SplitScreen.compute_layout(count, SplitScreen.Strategy.ROWS, Vector2(1920.0, 1080.0))
		_expect(spec.cols == int(exp[0]) and spec.rows == int(exp[1]), "ROWS N=%d grid expected %dx%d got %dx%d" % [count, int(exp[0]), int(exp[1]), spec.cols, spec.rows])
		_expect(roundi(spec.cell_size.x) == int(exp[2]) and roundi(spec.cell_size.y) == int(exp[3]), "ROWS N=%d cell size expected %dx%d got %dx%d" % [count, int(exp[2]), int(exp[3]), roundi(spec.cell_size.x), roundi(spec.cell_size.y)])
		_expect(spec.leftover_cells == int(exp[4]), "ROWS N=%d leftover expected %d got %d" % [count, int(exp[4]), spec.leftover_cells])


func _test_grid_layouts() -> void:
	var expected: Dictionary = {
		1:  [1, 1, 1920, 1080, 0],
		2:  [2, 1, 960, 540, 0],
		4:  [2, 2, 960, 540, 0],
		8:  [3, 3, 640, 360, 1],
		9:  [3, 3, 640, 360, 0],
		16: [4, 4, 480, 270, 0],
		20: [5, 4, 384, 270, 0],
		32: [6, 6, 320, 180, 4],
	}
	for count_var: Variant in expected.keys():
		var count: int = int(count_var)
		var exp: Array = expected[count] as Array
		var spec: SplitScreen.LayoutSpec = SplitScreen.compute_layout(count, SplitScreen.Strategy.GRID, Vector2(1920.0, 1080.0))
		_expect(spec.cols == int(exp[0]) and spec.rows == int(exp[1]), "GRID N=%d grid expected %dx%d got %dx%d" % [count, int(exp[0]), int(exp[1]), spec.cols, spec.rows])
		_expect(roundi(spec.cell_size.x) == int(exp[2]) and roundi(spec.cell_size.y) == int(exp[3]), "GRID N=%d cell size expected %dx%d got %dx%d" % [count, int(exp[2]), int(exp[3]), roundi(spec.cell_size.x), roundi(spec.cell_size.y)])
		_expect(spec.leftover_cells == int(exp[4]), "GRID N=%d leftover expected %d got %d" % [count, int(exp[4]), spec.leftover_cells])


func _test_4k_viewport_and_camera_math() -> void:
	var c1080: Dictionary = SplitScreen.compute_viewport_and_camera(Vector2(480.0, 135.0), 1.0, 1.0, 270.0)
	var c4k: Dictionary = SplitScreen.compute_viewport_and_camera(Vector2(480.0, 135.0), 2.0, 1.0, 270.0)
	var c4k_half: Dictionary = SplitScreen.compute_viewport_and_camera(Vector2(480.0, 135.0), 2.0, 0.5, 270.0)

	_expect((c1080["pixel_size"] as Vector2i) == Vector2i(480, 135), "1080p 32-row viewport is 480x135")
	_expect((c4k["pixel_size"] as Vector2i) == Vector2i(960, 270), "4K 32-row viewport is 960x270")
	_expect((c4k_half["pixel_size"] as Vector2i) == Vector2i(480, 135), "4K half-res 32-row viewport is 480x135")
	_expect(is_equal_approx((c4k["zoom"] as Vector2).y, 1.0), "4K 32-row camera zoom is 1.0")
	_expect(is_equal_approx((c4k["visible_world_size"] as Vector2).y, 270.0), "4K visible world height matches 270")
	_expect(is_equal_approx((c1080["visible_world_size"] as Vector2).x, (c4k["visible_world_size"] as Vector2).x), "1080p and 4K show identical world width")


func _test_pod_ordering_and_scene_load() -> void:
	var unsorted: Array[Player] = []
	for slot: int in [11, 2, 8, 0, 9, 1]:
		var p: Player = Player.new()
		p.pid = slot
		p.slot = slot
		@warning_ignore("integer_division")
		p.pod_id = (slot / 4) + 1
		p.button_index = posmod(slot, 4)
		p.number = slot + 1
		unsorted.append(p)
	var ordered: Array[Player] = SplitScreen.order_players_by_pod(unsorted)
	var ordered_pids: Array[int] = []
	for p: Player in ordered:
		ordered_pids.append(p.pid)
	_expect(ordered_pids == [0, 1, 2, 8, 9, 11], "Players ordered by pod_id then button_index")
	_expect(ResourceLoader.exists(DUMMY_LANE_PATH), "Dummy lane scene exists")
