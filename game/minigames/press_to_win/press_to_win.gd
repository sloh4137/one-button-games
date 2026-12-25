extends Minigame
## Dummy G5 mini-game ("Press to Win" & "Pod Squad Press").
##
## Supports two modes via `options["mode"]`:
##   - "ffa"   : Every active player taps their button as fast as possible after GO!
##               Placement follows press order (simultaneous presses tie).
##   - "teams" : Full pods race to have all 4 pod-mates press their button.
##               First full pod finished wins; partial pods appear as spectators.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const PAPER_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const CARD_BG: Color = Color(0.992, 0.988, 0.976, 1.0)
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const INK_MUTED: Color = Color(0.42, 0.43, 0.47, 1.0)
const BORDER_SUBTLE: Color = Color(0.76, 0.74, 0.70, 1.0)
const ACCENT_GREEN: Color = Color("#4c9f50")
const ACCENT_GOLD: Color = Color("#e2b629")
const ACCENT_CORAL: Color = Color("#ca3c25")

const TIE_WINDOW_SEC: float = 0.03
const GRACE_AFTER_FIRST_SEC: float = 4.5
const FINISH_CELEBRATE_SEC: float = 0.75


class PlayerTile extends RefCounted:
	var player: Player = null
	var panel: PanelContainer = null
	var style: StyleBoxFlat = null
	var mount: Control = null
	var character: PartyCharacter = null
	var badge_label: Label = null
	var time_label: Label = null
	var ready_tween: Tween = null


class PodTeamBox extends RefCounted:
	var pod_id: int = 0
	var panel: PanelContainer = null
	var style: StyleBoxFlat = null
	var status_label: Label = null
	var member_pids: Array[int] = []
	var pressed_count: int = 0
	var finished_time: float = -1.0


var _team_mode: bool = false
var _round_duration: float = 15.0
var _elapsed: float = 0.0
var _first_finish_time: float = -1.0
var _all_finished_timer: float = -1.0

var _headline_label: Label = null
var _timer_label: Label = null
var _arena_container: Control = null

## pid -> PlayerTile
var _tiles: Dictionary = {}
## pid -> float (elapsed seconds when pressed)
var _press_times: Dictionary = {}
## pod_id -> PodTeamBox (team mode only)
var _pod_boxes: Dictionary = {}
## bot pid -> { "delay": float, "triggered": bool, "release_at": float }
var _bot_plan: Dictionary = {}

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	super.setup(players, p_options)
	_rng.randomize()
	_team_mode = String(options.get("mode", "ffa")) == "teams"
	_round_duration = float(options.get("round_seconds", minigame_info.round_seconds if minigame_info != null and minigame_info.round_seconds > 0.0 else 15.0))
	_elapsed = 0.0
	_first_finish_time = -1.0
	_all_finished_timer = -1.0
	_press_times.clear()
	_tiles.clear()
	_pod_boxes.clear()
	_bot_plan.clear()

	for p: Player in active_players:
		if Players.is_bot(p.pid):
			_bot_plan[p.pid] = {
				"delay": _rng.randf_range(0.30, 2.20),
				"triggered": false,
				"release_at": -1.0,
			}

	_build_ui()


func enter_ready_mode() -> void:
	super.enter_ready_mode()
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)
	if _headline_label != null:
		_headline_label.text = "READY CHECK — TAP YOUR BUTTON!"
		_headline_label.add_theme_color_override("font_color", INK_DARK)


func exit_ready_mode() -> void:
	super.exit_ready_mode()
	if _headline_label != null:
		_headline_label.text = "GET READY..."
		_headline_label.add_theme_color_override("font_color", INK_DARK)
	for tile_var: Variant in _tiles.values():
		var tile: PlayerTile = tile_var as PlayerTile
		if tile == null:
			continue
		if tile.ready_tween != null and tile.ready_tween.is_valid():
			tile.ready_tween.kill()
		if tile.character != null and is_instance_valid(tile.character):
			tile.character.position.y = 0.0
			tile.character.play_anim(&"idle")


func get_player_ready_anchor(pid: int) -> Dictionary:
	var tile: PlayerTile = _tiles.get(pid, null) as PlayerTile
	if tile == null or tile.panel == null or tile.mount == null:
		return {}
	var bounds: Rect2 = tile.panel.get_global_rect()
	var mount_rect: Rect2 = tile.mount.get_global_rect()
	if bounds.size.x <= 1.0 or bounds.size.y <= 1.0:
		return {}
	var center: Vector2 = mount_rect.get_center() if (mount_rect.size.x > 1.0 and mount_rect.size.y > 1.0) else bounds.get_center()
	var raw_side: float = minf(mount_rect.size.x, mount_rect.size.y) * 0.88 if (mount_rect.size.x > 1.0 and mount_rect.size.y > 1.0) else minf(bounds.size.x, bounds.size.y) * 0.72
	var side: float = minf(raw_side, 240.0)
	return {
		"center": center,
		"size": side,
		"bounds": bounds,
	}


func start() -> void:
	super.start()
	if not Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.connect(_on_player_pressed)
	if _headline_label != null:
		_headline_label.text = "EVERYONE ON YOUR POD — PRESS NOW!" if _team_mode else "PRESS YOUR BUTTON TO WIN!"
		_headline_label.add_theme_color_override("font_color", ACCENT_CORAL)


func _exit_tree() -> void:
	if Players != null and Players.player_pressed.is_connected(_on_player_pressed):
		Players.player_pressed.disconnect(_on_player_pressed)


func _process(delta: float) -> void:
	if not is_running:
		return

	_elapsed += delta
	if _all_finished_timer >= 0.0:
		_all_finished_timer -= delta
		if _all_finished_timer <= 0.0:
			_conclude_round()
		return

	var remaining: float = maxf(0.0, _round_duration - _elapsed)
	if _first_finish_time >= 0.0:
		var grace_rem: float = maxf(0.0, (_first_finish_time + GRACE_AFTER_FIRST_SEC) - _elapsed)
		remaining = minf(remaining, grace_rem)
		if _timer_label != null:
			_timer_label.text = "Finishing in %.1fs" % remaining
	elif _timer_label != null:
		_timer_label.text = "%.1fs" % remaining

	if remaining <= 0.0:
		_conclude_round()


func bot_think(pid: int, _delta: float) -> void:
	if not is_running or not _bot_plan.has(pid):
		return
	var plan: Dictionary = _bot_plan[pid] as Dictionary
	if not bool(plan["triggered"]):
		if _elapsed >= float(plan["delay"]):
			plan["triggered"] = true
			plan["release_at"] = _elapsed + 0.14
			Players.set_bot_input(pid, true)
	elif float(plan["release_at"]) > 0.0 and _elapsed >= float(plan["release_at"]):
		plan["release_at"] = -1.0
		Players.set_bot_input(pid, false)


func _on_player_pressed(pid: int) -> void:
	if not _tiles.has(pid):
		return
	if is_in_ready_mode:
		var ready_tile: PlayerTile = _tiles[pid] as PlayerTile
		if ready_tile != null and ready_tile.character != null and is_instance_valid(ready_tile.character):
			if ready_tile.ready_tween != null and ready_tile.ready_tween.is_valid():
				ready_tile.ready_tween.kill()
			ready_tile.character.position.y = 0.0
			ready_tile.character.play_anim(&"jump")
			var tw: Tween = create_tween()
			ready_tile.ready_tween = tw
			tw.tween_property(ready_tile.character, "position:y", -32.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_callback(func() -> void:
				if is_instance_valid(ready_tile.character):
					ready_tile.character.play_anim(&"fall")
			)
			tw.tween_property(ready_tile.character, "position:y", 0.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_callback(func() -> void:
				if is_instance_valid(ready_tile.character):
					ready_tile.character.play_anim(&"idle")
			)
		return
	if not is_running:
		return
	if _press_times.has(pid):
		return

	_press_times[pid] = _elapsed
	Sfx.play_note(pid)

	var tile: PlayerTile = _tiles[pid] as PlayerTile
	tile.style.border_color = ACCENT_GREEN
	tile.style.bg_color = Color(0.90, 0.98, 0.91, 1.0)
	tile.time_label.text = "%.2fs" % _elapsed
	tile.time_label.add_theme_color_override("font_color", ACCENT_GREEN)
	if tile.character != null:
		tile.character.play_anim(&"dance")
		var tw: Tween = create_tween()
		tw.tween_property(tile.character, "position:y", -28.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(tile.character, "position:y", 0.0, 0.14).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

	if _team_mode:
		_handle_team_press(tile.player)
	else:
		_handle_ffa_press(pid, tile)


func _handle_ffa_press(_pid: int, tile: PlayerTile) -> void:
	var rank: int = _press_times.size()
	tile.badge_label.text = _ordinal(rank)
	tile.badge_label.add_theme_color_override("font_color", ACCENT_GOLD if rank == 1 else ACCENT_GREEN)

	if _first_finish_time < 0.0:
		_first_finish_time = _elapsed

	if _press_times.size() >= active_players.size():
		_all_finished_timer = FINISH_CELEBRATE_SEC
		if _headline_label != null:
			_headline_label.text = "EVERYONE PRESSED!"
			_headline_label.add_theme_color_override("font_color", ACCENT_GREEN)


func _handle_team_press(p: Player) -> void:
	if p == null or not _pod_boxes.has(p.pod_id):
		return
	var box: PodTeamBox = _pod_boxes[p.pod_id] as PodTeamBox
	box.pressed_count += 1
	var tile: PlayerTile = _tiles[p.pid] as PlayerTile
	tile.badge_label.text = "READY!"
	tile.badge_label.add_theme_color_override("font_color", ACCENT_GREEN)

	var total_members: int = box.member_pids.size()
	if box.pressed_count >= total_members and box.finished_time < 0.0:
		box.finished_time = _elapsed
		box.style.border_color = ACCENT_GREEN
		box.style.bg_color = Color(0.91, 0.98, 0.92, 1.0)
		var finished_teams: int = 0
		for b_var: Variant in _pod_boxes.values():
			if (b_var as PodTeamBox).finished_time >= 0.0:
				finished_teams += 1
		box.status_label.text = "%s TEAM! (%.2fs)" % [_ordinal(finished_teams), _elapsed]
		box.status_label.add_theme_color_override("font_color", ACCENT_GREEN)
		Sfx.play_degree(4, 5, 0.12)
		if _first_finish_time < 0.0:
			_first_finish_time = _elapsed
		if finished_teams >= _pod_boxes.size():
			_all_finished_timer = FINISH_CELEBRATE_SEC
			if _headline_label != null:
				_headline_label.text = "ALL PODS FINISHED!"
				_headline_label.add_theme_color_override("font_color", ACCENT_GREEN)
	else:
		box.status_label.text = "%d / %d pressed" % [box.pressed_count, total_members]


func _conclude_round() -> void:
	if _team_mode:
		_conclude_team_round()
	else:
		_conclude_ffa_round()


func _conclude_ffa_round() -> void:
	var results: MinigameResults = MinigameResults.new()
	results.is_team_game = false
	results.summary = "Fastest button press wins!"

	var pressed_pids: Array[int] = []
	var unpressed_pids: Array[int] = []
	for p: Player in active_players:
		if _press_times.has(p.pid):
			pressed_pids.append(p.pid)
		else:
			unpressed_pids.append(p.pid)

	pressed_pids.sort_custom(func(a: int, b: int) -> bool:
		var ta: float = float(_press_times[a])
		var tb: float = float(_press_times[b])
		if not is_equal_approx(ta, tb):
			return ta < tb
		return a < b
	)

	var current_rank: int = 1
	var group_ref_time: float = -1.0
	for i: int in range(pressed_pids.size()):
		var pid: int = pressed_pids[i]
		var t: float = float(_press_times[pid])
		if i == 0:
			current_rank = 1
			group_ref_time = t
		elif (t - group_ref_time) > TIE_WINDOW_SEC:
			current_rank = i + 1
			group_ref_time = t
		results.set_placement(pid, current_rank, "%.2fs" % t)

	var dnf_rank: int = pressed_pids.size() + 1
	for pid: int in unpressed_pids:
		results.set_placement(pid, dnf_rank, "DNF")

	finish_round(results)


func _conclude_team_round() -> void:
	var boxes: Array[PodTeamBox] = []
	for b_var: Variant in _pod_boxes.values():
		boxes.append(b_var as PodTeamBox)

	# Sort pods: finished pods by earliest finish time, then unfinished by most presses.
	boxes.sort_custom(func(a: PodTeamBox, b: PodTeamBox) -> bool:
		var a_fin: bool = a.finished_time >= 0.0
		var b_fin: bool = b.finished_time >= 0.0
		if a_fin != b_fin:
			return a_fin
		if a_fin and b_fin:
			if not is_equal_approx(a.finished_time, b.finished_time):
				return a.finished_time < b.finished_time
			return a.pod_id < b.pod_id
		if a.pressed_count != b.pressed_count:
			return a.pressed_count > b.pressed_count
		return a.pod_id < b.pod_id
	)

	var team_groups: Array = []
	var results: MinigameResults = MinigameResults.new()
	results.is_team_game = true
	results.summary = "Full-pod team finish!"

	var current_rank: int = 1
	for i: int in range(boxes.size()):
		var b: PodTeamBox = boxes[i]
		if i > 0:
			var prev: PodTeamBox = boxes[i - 1]
			var same_tier: bool = false
			if b.finished_time >= 0.0 and prev.finished_time >= 0.0:
				same_tier = absf(b.finished_time - prev.finished_time) <= TIE_WINDOW_SEC
			elif b.finished_time < 0.0 and prev.finished_time < 0.0:
				same_tier = (b.pressed_count == prev.pressed_count)
			if not same_tier:
				current_rank = i + 1
		team_groups.append({"rank": current_rank, "pids": b.member_pids})
		var detail: String = "Pod %d · %.2fs" % [b.pod_id, b.finished_time] if b.finished_time >= 0.0 else "Pod %d · %d/4" % [b.pod_id, b.pressed_count]
		for pid: int in b.member_pids:
			results.set_placement(pid, current_rank, detail)

	finish_round(results)


# ---------------------------------------------------------------------------
# UI Construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	for child: Node in get_children():
		child.queue_free()

	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 0
	add_child(layer)

	var root_ctrl: Control = Control.new()
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root_ctrl)

	var bg: ColorRect = ColorRect.new()
	bg.color = PAPER_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 24)
	root_ctrl.add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	margin.add_child(vbox)

	# Header bar
	var header: PanelContainer = PanelContainer.new()
	header.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 14, 22, 12))
	vbox.add_child(header)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 16)
	header.add_child(hbox)

	_headline_label = Label.new()
	_headline_label.text = "GET READY..."
	_headline_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_headline_label.add_theme_font_override("font", FONT_BOLD)
	_headline_label.add_theme_font_size_override("font_size", 34)
	_headline_label.add_theme_color_override("font_color", INK_DARK)
	hbox.add_child(_headline_label)

	_timer_label = Label.new()
	_timer_label.text = "%.1fs" % _round_duration
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_timer_label.add_theme_font_override("font", FONT_BOLD)
	_timer_label.add_theme_font_size_override("font_size", 30)
	_timer_label.add_theme_color_override("font_color", INK_MUTED)
	hbox.add_child(_timer_label)

	# Main arena
	if _team_mode:
		vbox.add_child(_build_team_arena())
	else:
		vbox.add_child(_build_ffa_arena())

	# Spectators footer (if any players are sitting out a full-pod game)
	if not spectator_players.is_empty():
		var spec_panel: PanelContainer = PanelContainer.new()
		spec_panel.add_theme_stylebox_override("panel", _make_box(Color(0.94, 0.93, 0.90, 1.0), BORDER_SUBTLE, 2, 12, 18, 8))
		vbox.add_child(spec_panel)

		var spec_lbl: Label = Label.new()
		var names: PackedStringArray = PackedStringArray()
		for sp: Player in spectator_players:
			names.append("#%d (Pod %d)" % [sp.number, sp.pod_id])
		spec_lbl.text = "Spectators (sitting out, 0 pts this round): " + ", ".join(names)
		spec_lbl.add_theme_font_size_override("font_size", 17)
		spec_lbl.add_theme_color_override("font_color", INK_MUTED)
		spec_panel.add_child(spec_lbl)


func _build_ffa_arena() -> Control:
	var count: int = maxi(1, active_players.size())
	var cols: int = 4
	if count <= 4:
		cols = count
	elif count <= 8:
		cols = 4
	elif count <= 18:
		cols = 6
	else:
		cols = 8

	var grid: GridContainer = GridContainer.new()
	grid.columns = cols
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	_arena_container = grid

	var char_scale: float = 0.52 if count <= 8 else (0.38 if count <= 16 else 0.30)
	for p: Player in active_players:
		var tile: PlayerTile = _build_player_tile(p, char_scale)
		_tiles[p.pid] = tile
		grid.add_child(tile.panel)

	return grid


func _build_team_arena() -> Control:
	var by_pod: Dictionary = {}
	for p: Player in active_players:
		if not by_pod.has(p.pod_id):
			by_pod[p.pod_id] = []
		(by_pod[p.pod_id] as Array).append(p)

	var pod_ids: Array = by_pod.keys()
	pod_ids.sort()

	var grid: GridContainer = GridContainer.new()
	grid.columns = 2 if pod_ids.size() >= 2 else 1
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 16)
	_arena_container = grid

	var char_scale: float = 0.46 if pod_ids.size() <= 4 else 0.34
	for pod_var: Variant in pod_ids:
		var pod_id: int = int(pod_var)
		var members: Array = by_pod[pod_id] as Array

		var box: PodTeamBox = PodTeamBox.new()
		box.pod_id = pod_id
		box.style = _make_box(CARD_BG, BORDER_SUBTLE, 3, 14, 16, 12)

		var panel: PanelContainer = PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", box.style)
		box.panel = panel

		var pv: VBoxContainer = VBoxContainer.new()
		pv.add_theme_constant_override("separation", 10)
		panel.add_child(pv)

		var top: HBoxContainer = HBoxContainer.new()
		top.add_theme_constant_override("separation", 10)
		pv.add_child(top)

		var hat_tex: Texture2D = Players.get_hat_texture(Players.get_pod_hat(pod_id))
		if hat_tex != null:
			var icon: TextureRect = TextureRect.new()
			icon.texture = hat_tex
			icon.custom_minimum_size = Vector2(44, 44)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			top.add_child(icon)

		var pod_lbl: Label = Label.new()
		pod_lbl.text = "Pod %d (%s)" % [pod_id, Players.get_hat_display_name(Players.get_pod_hat(pod_id))]
		pod_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pod_lbl.add_theme_font_override("font", FONT_BOLD)
		pod_lbl.add_theme_font_size_override("font_size", 22)
		pod_lbl.add_theme_color_override("font_color", INK_DARK)
		top.add_child(pod_lbl)

		box.status_label = Label.new()
		box.status_label.text = "0 / %d pressed" % members.size()
		box.status_label.add_theme_font_override("font", FONT_BOLD)
		box.status_label.add_theme_font_size_override("font_size", 20)
		box.status_label.add_theme_color_override("font_color", INK_MUTED)
		top.add_child(box.status_label)

		var row: HBoxContainer = HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 10)
		pv.add_child(row)

		for m_var: Variant in members:
			var p: Player = m_var as Player
			box.member_pids.append(p.pid)
			var tile: PlayerTile = _build_player_tile(p, char_scale)
			_tiles[p.pid] = tile
			row.add_child(tile.panel)

		_pod_boxes[pod_id] = box
		grid.add_child(panel)

	return grid


func _build_player_tile(p: Player, char_scale: float) -> PlayerTile:
	var tile: PlayerTile = PlayerTile.new()
	tile.player = p
	tile.style = _make_box(CARD_BG, p.color, 3, 12, 10, 8)

	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", tile.style)
	tile.panel = panel

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	tile.badge_label = Label.new()
	tile.badge_label.text = "#%d [%s]" % [p.number, ButtonHub.get_key_label(p.slot)]
	tile.badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tile.badge_label.add_theme_font_override("font", FONT_BOLD)
	tile.badge_label.add_theme_font_size_override("font_size", 18)
	tile.badge_label.add_theme_color_override("font_color", INK_DARK)
	vbox.add_child(tile.badge_label)

	var mount: Control = Control.new()
	mount.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mount.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mount.custom_minimum_size = Vector2(80, 96)
	vbox.add_child(mount)
	tile.mount = mount

	var anchor: Node2D = Node2D.new()
	anchor.scale = Vector2(char_scale, char_scale)
	mount.add_child(anchor)

	var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
	p.apply_to_character(ch, Players.get_hat_texture(p.hat_id))
	ch.player_number = 0
	ch.play_anim(&"idle")
	anchor.add_child(ch)
	tile.character = ch

	mount.resized.connect(func() -> void:
		if is_instance_valid(anchor) and is_instance_valid(mount):
			anchor.position = Vector2(mount.size.x * 0.5, mount.size.y * 0.90)
	)
	anchor.position = Vector2(40.0, 86.0)

	tile.time_label = Label.new()
	tile.time_label.text = "waiting..."
	tile.time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tile.time_label.add_theme_font_size_override("font_size", 15)
	tile.time_label.add_theme_color_override("font_color", INK_MUTED)
	vbox.add_child(tile.time_label)

	return tile


static func _ordinal(n: int) -> String:
	var mod100: int = n % 100
	if mod100 >= 11 and mod100 <= 13:
		return "%dth" % n
	match n % 10:
		1:
			return "%dst" % n
		2:
			return "%dnd" % n
		3:
			return "%drd" % n
		_:
			return "%dth" % n


func _make_box(
	bg_color: Color,
	border_color: Color,
	border_width: int,
	corner_radius: int,
	pad_h: int,
	pad_v: int,
) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = bg_color
	box.border_color = border_color
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(corner_radius)
	box.content_margin_left = pad_h
	box.content_margin_right = pad_h
	box.content_margin_top = pad_v
	box.content_margin_bottom = pad_v
	return box
