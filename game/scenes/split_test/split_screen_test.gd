class_name SplitScreenTest
extends Control
## G6 Split-Screen Verification & 4K Benchmark Harness (opened with F6).
##
## Lets you test both ROWS and GRID strategies across all milestone counts
## (1, 2, 4, 8, 9, 16, 20, 32 players), toggle Full-Res (1.0x) vs Half-Res
## (0.5x) fallback, preview elimination overlays, monitor live FPS / frame time
## / SubViewport pixel sizes, and capture a 3840x2160 screenshot via F12.

const DUMMY_LANE_SCENE: PackedScene = preload("res://scenes/split_test/dummy_lane.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEST_COUNTS: Array[int] = [1, 2, 4, 8, 9, 16, 20, 32]

const HUD_BG: Color = Color(0.10, 0.11, 0.15, 0.88)
const HUD_BORDER: Color = Color(0.36, 0.42, 0.52, 0.95)
const TEXT_LIGHT: Color = Color(0.95, 0.96, 0.98, 1.0)
const TEXT_ACCENT: Color = Color(0.55, 0.84, 1.0, 1.0)
const TEXT_OK: Color = Color(0.45, 0.88, 0.52, 1.0)
const TEXT_WARN: Color = Color(0.98, 0.72, 0.32, 1.0)

var _split: SplitScreen = null
var _hud_layer: CanvasLayer = null
var _hud_panel: PanelContainer = null
var _hud_title: Label = null
var _hud_metrics: Label = null
var _hud_perf: Label = null
var _hud_controls: Label = null

var _count_idx: int = 3   # Start at 8 players (or nearest to joined players)
var _strategy: SplitScreen.Strategy = SplitScreen.Strategy.ROWS
var _res_scale: float = 1.0
var _hud_visible: bool = true
var _eliminated_order: Array[int] = []
var _preview_players: Array[Player] = []
var _perf_accum: float = 0.0
var _avg_delta: float = 1.0 / 60.0


func _ready() -> void:
	_split = SplitScreen.new()
	_split.name = "SplitScreen"
	_split.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_split)

	_build_hud()

	# Pick default count near current joined count (or 8 if none joined yet)
	var joined: int = Players.get_joined_count() if Players != null else 0
	if joined > 0:
		_count_idx = _nearest_count_index(joined)
	else:
		_count_idx = TEST_COUNTS.find(8)

	_rebuild_split()


func _process(delta: float) -> void:
	_avg_delta = lerpf(_avg_delta, delta, 0.08)
	_perf_accum += delta
	if _perf_accum >= 0.15:
		_perf_accum = 0.0
		_refresh_hud()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"host_right", false):
		get_viewport().set_input_as_handled()
		_count_idx = (_count_idx + 1) % TEST_COUNTS.size()
		_rebuild_split()
		Sfx.play_degree(2, 5, 0.04)
		return

	if event.is_action_pressed(&"host_left", false):
		get_viewport().set_input_as_handled()
		_count_idx = posmod(_count_idx - 1, TEST_COUNTS.size())
		_rebuild_split()
		Sfx.play_degree(0, 5, 0.04)
		return

	if event.is_action_pressed(&"host_up", false) or event.is_action_pressed(&"host_down", false):
		get_viewport().set_input_as_handled()
		_strategy = SplitScreen.Strategy.GRID if _strategy == SplitScreen.Strategy.ROWS else SplitScreen.Strategy.ROWS
		_rebuild_split()
		Sfx.play_degree(4, 5, 0.05)
		return

	if event.is_action_pressed(&"host_confirm", false):
		get_viewport().set_input_as_handled()
		_res_scale = 0.5 if _res_scale > 0.75 else 1.0
		_split.resolution_scale = _res_scale
		_refresh_hud()
		Sfx.play_degree(3, 5, 0.05)
		return

	if event.is_action_pressed(&"host_back", false):
		get_viewport().set_input_as_handled()
		Sfx.play_degree(0, 4, 0.04)
		if GameManager.party_active:
			GameManager.go_to_menu()
		else:
			GameManager.go_to_join()
		return

	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.is_echo():
			if ke.physical_keycode == KEY_F8:
				get_viewport().set_input_as_handled()
				_toggle_sample_elimination()
			elif ke.physical_keycode == KEY_F9:
				get_viewport().set_input_as_handled()
				_hud_visible = not _hud_visible
				if _hud_panel != null:
					_hud_panel.visible = _hud_visible


## Snapshot state for GameManager's F12 offscreen 4K screenshot clone.
func get_screenshot_state() -> Dictionary:
	return {
		"count_idx": _count_idx,
		"strategy": int(_strategy),
		"res_scale": _res_scale,
		"hud_visible": _hud_visible,
		"eliminated_order": _eliminated_order.duplicate(),
	}


func restore_screenshot_state(state: Dictionary) -> void:
	_count_idx = clampi(int(state.get("count_idx", _count_idx)), 0, TEST_COUNTS.size() - 1)
	_strategy = SplitScreen.Strategy.GRID if int(state.get("strategy", 0)) == int(SplitScreen.Strategy.GRID) else SplitScreen.Strategy.ROWS
	_res_scale = float(state.get("res_scale", 1.0))
	_hud_visible = bool(state.get("hud_visible", true))
	_rebuild_split()
	var elim_var: Variant = state.get("eliminated_order", [])
	if elim_var is Array:
		var total: int = _preview_players.size()
		for i: int in range((elim_var as Array).size()):
			var pid: int = int((elim_var as Array)[i])
			_eliminated_order.append(pid)
			_split.mark_eliminated(pid, maxi(1, total - i), "KNOCKED OUT")
	if _hud_panel != null:
		_hud_panel.visible = _hud_visible
	_refresh_hud()


# ---------------------------------------------------------------------------
# Preview Roster & Split-Screen Setup
# ---------------------------------------------------------------------------

func _rebuild_split() -> void:
	var target_count: int = TEST_COUNTS[_count_idx]
	_eliminated_order.clear()
	_preview_players = _build_preview_players(target_count)
	_split.resolution_scale = _res_scale
	_split.setup_split_screen(_preview_players, DUMMY_LANE_SCENE, _strategy)
	_split.set_leftover_info(
		"G6 SPLIT-SCREEN",
		PackedStringArray([
			"%d Players · %s" % [target_count, "ROWS" if _strategy == SplitScreen.Strategy.ROWS else "GRID"],
			"Press player buttons to bounce!",
		]),
	)
	_refresh_hud()


## Builds `count` Players: keeps currently joined party players first, then fills
## any remaining slots with deterministic temporary Players obeying all 3e rules.
func _build_preview_players(count: int) -> Array[Player]:
	var out: Array[Player] = []
	var used_slots: Dictionary = {}
	var pod_hats: Dictionary = {}
	var pod_used_colors: Dictionary = {}

	if Players != null:
		for p: Player in Players.get_joined_players():
			if out.size() >= count:
				break
			out.append(p)
			used_slots[p.slot] = true
			pod_hats[p.pod_id] = p.hat_id
			if not pod_used_colors.has(p.pod_id):
				pod_used_colors[p.pod_id] = {}
			(pod_used_colors[p.pod_id] as Dictionary)[p.color_id] = true

	var used_hats: Dictionary = {}
	for h_var: Variant in pod_hats.values():
		used_hats[String(h_var)] = true

	for slot: int in range(Players.MAX_SLOTS):
		if out.size() >= count:
			break
		if used_slots.has(slot):
			continue
		@warning_ignore("integer_division")
		var pod_id: int = (slot / Players.SLOTS_PER_POD) + 1
		var btn_idx: int = posmod(slot, Players.SLOTS_PER_POD)

		if not pod_hats.has(pod_id):
			var chosen_hat: String = String(Players.HAT_CATALOG[0]["id"])
			for h_entry: Dictionary in Players.HAT_CATALOG:
				var hid: String = String(h_entry["id"])
				if not used_hats.has(hid):
					chosen_hat = hid
					break
			pod_hats[pod_id] = chosen_hat
			used_hats[chosen_hat] = true

		if not pod_used_colors.has(pod_id):
			pod_used_colors[pod_id] = {}
		var used_c: Dictionary = pod_used_colors[pod_id] as Dictionary
		var color_entry: Dictionary = Players.COLOR_PALETTE[(slot * 3) % Players.COLOR_PALETTE.size()]
		for offset: int in range(Players.COLOR_PALETTE.size()):
			var cand: Dictionary = Players.COLOR_PALETTE[(pod_id * 3 + btn_idx + offset) % Players.COLOR_PALETTE.size()]
			if not used_c.has(String(cand["id"])):
				color_entry = cand
				break
		used_c[String(color_entry["id"])] = true

		var p: Player = Player.new()
		p.pid = slot
		p.slot = slot
		p.pod_id = pod_id
		p.button_index = btn_idx
		p.number = slot + 1
		p.color_id = String(color_entry["id"])
		p.color = Color(String(color_entry["hex"]))
		p.hat_id = String(pod_hats[pod_id])
		p.join_order = out.size()
		p.pod_join_order = pod_id - 1
		out.append(p)

	return out


func _toggle_sample_elimination() -> void:
	if _preview_players.is_empty():
		return
	# Eliminate the next still-alive player; once 3 are eliminated, clear all.
	if _eliminated_order.size() >= mini(3, _preview_players.size()):
		for pid: int in _eliminated_order:
			_split.clear_eliminated(pid)
		_eliminated_order.clear()
		Sfx.play_degree(4, 4, 0.05)
	else:
		for p: Player in _preview_players:
			if not _split.is_eliminated(p.pid):
				var place: int = _preview_players.size() - _eliminated_order.size()
				_eliminated_order.append(p.pid)
				_split.mark_eliminated(p.pid, place, "KNOCKED OUT")
				Sfx.play_hit()
				break
	_split.set_leftover_info(
		"G6 SPLIT-SCREEN",
		PackedStringArray([
			"%d / %d Alive" % [_preview_players.size() - _eliminated_order.size(), _preview_players.size()],
			"ROWS" if _strategy == SplitScreen.Strategy.ROWS else "GRID",
		]),
	)


func _nearest_count_index(val: int) -> int:
	var best_idx: int = 0
	var best_diff: int = 999
	for i: int in range(TEST_COUNTS.size()):
		var diff: int = absi(TEST_COUNTS[i] - val)
		if diff < best_diff:
			best_diff = diff
			best_idx = i
	return best_idx


# ---------------------------------------------------------------------------
# Benchmark HUD
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "BenchmarkHUD"
	_hud_layer.layer = 15
	add_child(_hud_layer)

	var anchor: MarginContainer = MarginContainer.new()
	anchor.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	anchor.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	anchor.grow_vertical = Control.GROW_DIRECTION_BEGIN
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.add_theme_constant_override("margin_right", 18)
	anchor.add_theme_constant_override("margin_bottom", 16)
	_hud_layer.add_child(anchor)

	var st: StyleBoxFlat = StyleBoxFlat.new()
	st.bg_color = HUD_BG
	st.border_color = HUD_BORDER
	st.set_border_width_all(2)
	st.set_corner_radius_all(12)
	st.content_margin_left = 16
	st.content_margin_right = 16
	st.content_margin_top = 10
	st.content_margin_bottom = 10

	_hud_panel = PanelContainer.new()
	_hud_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_panel.add_theme_stylebox_override("panel", st)
	anchor.add_child(_hud_panel)

	var v: VBoxContainer = VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 3)
	_hud_panel.add_child(v)

	_hud_title = Label.new()
	_hud_title.add_theme_font_override("font", FONT_BOLD)
	_hud_title.add_theme_font_size_override("font_size", 20)
	_hud_title.add_theme_color_override("font_color", TEXT_ACCENT)
	v.add_child(_hud_title)

	_hud_metrics = Label.new()
	_hud_metrics.add_theme_font_size_override("font_size", 15)
	_hud_metrics.add_theme_color_override("font_color", TEXT_LIGHT)
	v.add_child(_hud_metrics)

	_hud_perf = Label.new()
	_hud_perf.add_theme_font_override("font", FONT_BOLD)
	_hud_perf.add_theme_font_size_override("font_size", 16)
	_hud_perf.add_theme_color_override("font_color", TEXT_OK)
	v.add_child(_hud_perf)

	_hud_controls = Label.new()
	_hud_controls.text = "◀/▶ Players (1..32)  ·  ▲/▼ ROWS/GRID  ·  Enter Res 1.0×/0.5×  ·  F8 Elim  ·  F9 HUD  ·  F12 4K Shot  ·  Back Exit"
	_hud_controls.add_theme_font_size_override("font_size", 13)
	_hud_controls.add_theme_color_override("font_color", Color(0.74, 0.78, 0.86, 1.0))
	v.add_child(_hud_controls)


func _refresh_hud() -> void:
	if _split == null or _hud_title == null:
		return
	var m: Dictionary = _split.get_metrics()
	var cell_sz: Vector2 = m["cell_layout_size"] as Vector2
	var px_sz: Vector2i = m["viewport_pixel_size"] as Vector2i
	var zoom: Vector2 = m["camera_zoom"] as Vector2
	var fps: int = Engine.get_frames_per_second()
	var ms: float = _avg_delta * 1000.0
	var mpix: float = float(int(m["total_shaded_pixels"])) / 1_000_000.0

	_hud_title.text = "G6 SPLIT-SCREEN  ·  %s  ·  %d Players (%d×%d, %d leftover)" % [
		String(m["strategy"]),
		int(m["player_count"]),
		int(m["cols"]),
		int(m["rows"]),
		int(m["leftover_cells"]),
	]
	_hud_metrics.text = "Cell: %dx%d units  ·  SubViewport: %dx%d px (win %.2f×, res %.1f×)  ·  Cam zoom: %.2f×  ·  %.2f MP total" % [
		roundi(cell_sz.x),
		roundi(cell_sz.y),
		px_sz.x,
		px_sz.y,
		float(m["window_scale"]),
		float(m["resolution_scale"]),
		zoom.y,
		mpix,
	]
	_hud_perf.text = "FPS: %d  (%.1f ms/frame)" % [fps, ms]
	_hud_perf.add_theme_color_override("font_color", TEXT_OK if fps >= 55 else TEXT_WARN)
