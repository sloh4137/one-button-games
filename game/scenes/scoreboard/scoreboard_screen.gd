class_name ScoreboardScreen
extends Control
## Running Party Scoreboard (game-plan Section 4e).
##
## Shows every joined player's character (color + hat + number) and total score,
## animates score count-ups and rank slides from the previous round, highlights
## the biggest climber, and displays a Pod Totals strip for team rivalry.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const PAPER_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const CARD_BG: Color = Color(0.992, 0.988, 0.976, 1.0)
const ROW_BG: Color = Color(1.0, 0.997, 0.988, 1.0)
const CLIMBER_BG: Color = Color(0.90, 0.98, 0.91, 1.0)
const LEADER_BG: Color = Color(1.0, 0.97, 0.84, 1.0)
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const INK_MUTED: Color = Color(0.42, 0.43, 0.47, 1.0)
const BORDER_SUBTLE: Color = Color(0.76, 0.74, 0.70, 1.0)
const ACCENT_GREEN: Color = Color("#4c9f50")
const ACCENT_GOLD: Color = Color("#d9a416")
const ACCENT_BLUE: Color = Color("#4d7298")

const COUNTUP_DURATION: float = 0.85
const SLIDE_DURATION: float = 0.70


class PlayerRowWidget extends RefCounted:
	var pid: int = -1
	var panel: PanelContainer = null
	var style: StyleBoxFlat = null
	var rank_label: Label = null
	var character: PartyCharacter = null
	var delta_label: Label = null
	var climber_badge: PanelContainer = null
	var score_label: Label = null
	var prev_score: int = 0
	var new_score: int = 0
	var delta_pts: int = 0
	var prev_rank: int = 1
	var new_rank: int = 1
	var is_biggest_climber: bool = false


var _stage: Control = null
var _rows: Dictionary = {}            # pid -> PlayerRowWidget
var _prev_order: Array[int] = []
var _new_order: Array[int] = []
var _has_round_delta: bool = false
var _anim_done: bool = false
var _anim_tween: Tween = null
var _countup_t: float = 0.0
var _counting_up: bool = false
var _prompt_label: Label = null


func _ready() -> void:
	Scoreboard.ensure_players_tracked(Players.get_joined_players())
	_prepare_orders()
	_build_ui()
	_begin_after_layout()


func _begin_after_layout() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if _has_round_delta:
		_start_animations()
	else:
		_layout_rows(true)
		_anim_done = true


func _process(delta: float) -> void:
	if not _counting_up:
		return
	_countup_t = minf(1.0, _countup_t + delta / COUNTUP_DURATION)
	var eased: float = 1.0 - pow(1.0 - _countup_t, 3.0)
	for row_var: Variant in _rows.values():
		var row: PlayerRowWidget = row_var as PlayerRowWidget
		var shown: int = roundi(lerpf(float(row.prev_score), float(row.new_score), eased))
		row.score_label.text = "%d" % shown
	if _countup_t >= 1.0:
		_counting_up = false
		_animate_rank_slides()


func _input(event: InputEvent) -> void:
	var confirm: bool = event.is_action_pressed(&"host_confirm", false)
	var back: bool = event.is_action_pressed(&"host_back", false) and not GameManager.scoreboard_return_to_playlist
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed:
			if mb.button_index == MOUSE_BUTTON_LEFT:
				confirm = true
			elif mb.button_index == MOUSE_BUTTON_RIGHT and not GameManager.scoreboard_return_to_playlist:
				back = true
	if not confirm and not back:
		return

	get_viewport().set_input_as_handled()
	if not _anim_done:
		_skip_to_final_state()
		return

	Sfx.play_degree(4, 5, 0.06)
	GameManager.finish_scoreboard()


# ---------------------------------------------------------------------------
# Ordering & Data Setup
# ---------------------------------------------------------------------------

func _prepare_orders() -> void:
	var lr: Dictionary = Scoreboard.last_round
	_has_round_delta = GameManager.scoreboard_return_to_playlist and not lr.is_empty()

	var pids: Array[int] = Scoreboard.get_ranked_pids()
	_new_order = pids.duplicate()

	if _has_round_delta:
		var prev_totals: Dictionary = lr.get("prev_totals", {}) as Dictionary
		_prev_order = pids.duplicate()
		_prev_order.sort_custom(func(a: int, b: int) -> bool:
			var sa: int = int(prev_totals.get(a, 0))
			var sb: int = int(prev_totals.get(b, 0))
			if sa != sb:
				return sa > sb
			return a < b
		)
	else:
		_prev_order = _new_order.duplicate()


# ---------------------------------------------------------------------------
# UI Construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.color = PAPER_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 42)
	margin.add_theme_constant_override("margin_right", 42)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	margin.add_child(vbox)

	# Header
	var header: PanelContainer = PanelContainer.new()
	header.add_theme_stylebox_override("panel", _make_box(CARD_BG, INK_DARK, 3, 16, 24, 14))
	vbox.add_child(header)

	var hdr_h: HBoxContainer = HBoxContainer.new()
	hdr_h.add_theme_constant_override("separation", 16)
	header.add_child(hdr_h)

	var title_v: VBoxContainer = VBoxContainer.new()
	title_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_v.add_theme_constant_override("separation", 2)
	hdr_h.add_child(title_v)

	var title: Label = Label.new()
	title.text = "RUNNING SCOREBOARD"
	title.add_theme_font_override("font", FONT_BOLD)
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", INK_DARK)
	title_v.add_child(title)

	var sub: Label = Label.new()
	var round_txt: String = "Round %d" % Scoreboard.rounds_played if Scoreboard.rounds_played > 0 else "No rounds played yet"
	if _has_round_delta:
		var last_title: String = String(Scoreboard.last_round.get("title", ""))
		sub.text = "After %s  ·  %s  ·  Party progress saved!" % [last_title, round_txt]
	else:
		sub.text = "%s  ·  %d players" % [round_txt, _new_order.size()]
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", INK_MUTED)
	title_v.add_child(sub)

	# Biggest climber callout in header (when applicable)
	if _has_round_delta:
		var climbers: Array = Scoreboard.last_round.get("biggest_climber_pids", []) as Array
		var climb_amt: int = int(Scoreboard.last_round.get("biggest_climb", 0))
		if not climbers.is_empty() and climb_amt > 0:
			var tags: PackedStringArray = PackedStringArray()
			for pid_var: Variant in climbers:
				var p: Player = Players.get_player(int(pid_var))
				tags.append("#%d" % (p.number if p != null else (int(pid_var) + 1)))
			var badge: PanelContainer = PanelContainer.new()
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			badge.add_theme_stylebox_override("panel", _make_box(CLIMBER_BG, ACCENT_GREEN, 2, 12, 16, 8))
			hdr_h.add_child(badge)
			var blbl: Label = Label.new()
			blbl.text = "BIGGEST CLIMBER: %s (↑%d)" % [", ".join(tags), climb_amt]
			blbl.add_theme_font_override("font", FONT_BOLD)
			blbl.add_theme_font_size_override("font_size", 20)
			blbl.add_theme_color_override("font_color", ACCENT_GREEN)
			badge.add_child(blbl)

	# Stage for smoothly sliding ranked player rows
	var stage_card: PanelContainer = PanelContainer.new()
	stage_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage_card.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 16, 16, 14))
	vbox.add_child(stage_card)

	_stage = Control.new()
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.clip_contents = true
	stage_card.add_child(_stage)
	_stage.resized.connect(func() -> void:
		if _anim_done:
			_layout_rows(true)
	)

	_build_player_rows()

	# Pod totals strip (team rivalry)
	vbox.add_child(_build_pod_totals_strip())

	# Host footer prompt
	var foot: PanelContainer = PanelContainer.new()
	foot.add_theme_stylebox_override("panel", _make_box(ACCENT_GREEN, INK_DARK, 3, 14, 24, 12))
	vbox.add_child(foot)

	_prompt_label = Label.new()
	if GameManager.scoreboard_return_to_playlist:
		_prompt_label.text = "HOST: Click or press Enter / A to continue ▶"
	else:
		_prompt_label.text = "HOST: Click or press Enter / A / Backspace / B to return to Menu"
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_override("font", FONT_BOLD)
	_prompt_label.add_theme_font_size_override("font_size", 24)
	_prompt_label.add_theme_color_override("font_color", Color.WHITE)
	foot.add_child(_prompt_label)


func _build_player_rows() -> void:
	var lr: Dictionary = Scoreboard.last_round
	var prev_totals: Dictionary = lr.get("prev_totals", {}) as Dictionary if _has_round_delta else {}
	var deltas: Dictionary = lr.get("deltas", {}) as Dictionary if _has_round_delta else {}
	var prev_ranks: Dictionary = lr.get("prev_ranks", {}) as Dictionary if _has_round_delta else {}
	var new_ranks: Dictionary = lr.get("new_ranks", {}) as Dictionary if _has_round_delta else Scoreboard.compute_ranks_from_scores(Scoreboard.totals)
	var climbers: Array = lr.get("biggest_climber_pids", []) as Array if _has_round_delta else []
	var climb_amt: int = int(lr.get("biggest_climb", 0)) if _has_round_delta else 0

	var compact: bool = _new_order.size() > 16
	var char_scale: float = 0.24 if compact else 0.32

	for pid: int in _new_order:
		var p: Player = Players.get_player(pid)
		var row: PlayerRowWidget = PlayerRowWidget.new()
		row.pid = pid
		row.new_score = Scoreboard.get_score(pid)
		row.prev_score = int(prev_totals.get(pid, row.new_score)) if _has_round_delta else row.new_score
		row.delta_pts = int(deltas.get(pid, 0)) if _has_round_delta else 0
		row.new_rank = int(new_ranks.get(pid, 1))
		row.prev_rank = int(prev_ranks.get(pid, row.new_rank)) if _has_round_delta else row.new_rank
		row.is_biggest_climber = _has_round_delta and climb_amt > 0 and climbers.has(pid)

		var bg_col: Color = ROW_BG
		var border_col: Color = p.color if p != null else BORDER_SUBTLE
		if row.is_biggest_climber:
			bg_col = CLIMBER_BG
		elif row.new_rank == 1 and Scoreboard.rounds_played > 0:
			bg_col = LEADER_BG

		row.style = _make_box(bg_col, border_col, 3, 12, 12, 4)
		row.panel = PanelContainer.new()
		row.panel.add_theme_stylebox_override("panel", row.style)
		_stage.add_child(row.panel)

		var h: HBoxContainer = HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		row.panel.add_child(h)

		row.rank_label = Label.new()
		row.rank_label.text = "#%d" % (row.prev_rank if _has_round_delta else row.new_rank)
		row.rank_label.custom_minimum_size = Vector2(46, 0)
		row.rank_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.rank_label.add_theme_font_override("font", FONT_BOLD)
		row.rank_label.add_theme_font_size_override("font_size", 20 if compact else 24)
		row.rank_label.add_theme_color_override("font_color", ACCENT_GOLD if row.new_rank == 1 and Scoreboard.rounds_played > 0 else INK_DARK)
		h.add_child(row.rank_label)

		# Mini character
		var mount: Control = Control.new()
		mount.custom_minimum_size = Vector2(48 if compact else 64, 42 if compact else 56)
		mount.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(mount)

		var anchor: Node2D = Node2D.new()
		anchor.scale = Vector2(char_scale, char_scale)
		anchor.position = Vector2(mount.custom_minimum_size.x * 0.5, mount.custom_minimum_size.y * 0.94)
		mount.add_child(anchor)

		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		if p != null:
			p.apply_to_character(ch, Players.get_hat_texture(p.hat_id))
		ch.player_number = 0
		ch.play_anim(&"dance" if row.new_rank == 1 and Scoreboard.rounds_played > 0 else &"idle")
		anchor.add_child(ch)
		row.character = ch

		var name_lbl: Label = Label.new()
		name_lbl.text = "Player #%d" % (p.number if p != null else (pid + 1))
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_override("font", FONT_BOLD)
		name_lbl.add_theme_font_size_override("font_size", 18 if compact else 22)
		name_lbl.add_theme_color_override("font_color", INK_DARK)
		h.add_child(name_lbl)

		if row.is_biggest_climber:
			row.climber_badge = PanelContainer.new()
			row.climber_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.climber_badge.add_theme_stylebox_override("panel", _make_box(ACCENT_GREEN, INK_DARK, 1, 8, 8, 2))
			var cl: Label = Label.new()
			cl.text = "↑%d" % climb_amt
			cl.add_theme_font_override("font", FONT_BOLD)
			cl.add_theme_font_size_override("font_size", 15)
			cl.add_theme_color_override("font_color", Color.WHITE)
			row.climber_badge.add_child(cl)
			h.add_child(row.climber_badge)

		row.delta_label = Label.new()
		if _has_round_delta:
			row.delta_label.text = "+%d" % row.delta_pts if row.delta_pts > 0 else "+0"
		else:
			row.delta_label.text = ""
		row.delta_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.delta_label.add_theme_font_override("font", FONT_BOLD)
		row.delta_label.add_theme_font_size_override("font_size", 18 if compact else 20)
		row.delta_label.add_theme_color_override("font_color", ACCENT_GREEN if row.delta_pts > 0 else INK_MUTED)
		h.add_child(row.delta_label)

		row.score_label = Label.new()
		row.score_label.text = "%d" % (row.prev_score if _has_round_delta else row.new_score)
		row.score_label.custom_minimum_size = Vector2(70, 0)
		row.score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.score_label.add_theme_font_override("font", FONT_BOLD)
		row.score_label.add_theme_font_size_override("font_size", 24 if compact else 28)
		row.score_label.add_theme_color_override("font_color", INK_DARK)
		h.add_child(row.score_label)

		_rows[pid] = row


func _build_pod_totals_strip() -> Control:
	var pod_totals: Array[Dictionary] = Scoreboard.get_pod_totals()
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 14, 18, 10))

	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	card.add_child(h)

	var hdr: Label = Label.new()
	hdr.text = "POD TOTALS:"
	hdr.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hdr.add_theme_font_override("font", FONT_BOLD)
	hdr.add_theme_font_size_override("font_size", 18)
	hdr.add_theme_color_override("font_color", INK_MUTED)
	h.add_child(hdr)

	if pod_totals.is_empty():
		var none_lbl: Label = Label.new()
		none_lbl.text = "—"
		none_lbl.add_theme_font_size_override("font_size", 18)
		none_lbl.add_theme_color_override("font_color", INK_MUTED)
		h.add_child(none_lbl)
		return card

	for i: int in range(pod_totals.size()):
		var pt: Dictionary = pod_totals[i]
		var pod_id: int = int(pt["pod_id"])
		var hat_id: String = String(pt["hat_id"])
		var total_pts: int = int(pt["total"])

		var pill: PanelContainer = PanelContainer.new()
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pill_bg: Color = LEADER_BG if i == 0 and total_pts > 0 else PAPER_BG
		pill.add_theme_stylebox_override("panel", _make_box(pill_bg, ACCENT_GOLD if i == 0 and total_pts > 0 else BORDER_SUBTLE, 2, 10, 10, 5))
		h.add_child(pill)

		var ph: HBoxContainer = HBoxContainer.new()
		ph.alignment = BoxContainer.ALIGNMENT_CENTER
		ph.add_theme_constant_override("separation", 6)
		pill.add_child(ph)

		var tex: Texture2D = Players.get_hat_icon_texture(hat_id)
		if tex != null:
			var icon: TextureRect = TextureRect.new()
			icon.texture = tex
			icon.custom_minimum_size = Vector2(28, 28)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			ph.add_child(icon)

		var lbl: Label = Label.new()
		lbl.text = "Pod %d: %d" % [pod_id, total_pts]
		lbl.add_theme_font_override("font", FONT_BOLD)
		lbl.add_theme_font_size_override("font_size", 17)
		lbl.add_theme_color_override("font_color", INK_DARK)
		ph.add_child(lbl)

	return card


# ---------------------------------------------------------------------------
# Layout & Rank Slide Animations
# ---------------------------------------------------------------------------

func _slot_rect_for_index(index: int, total_items: int) -> Rect2:
	var area: Vector2 = _stage.size
	if area.x < 10.0 or area.y < 10.0:
		area = Vector2(1800.0, 620.0)
	var cols: int = 1
	if total_items > 16:
		cols = 4
	elif total_items > 8:
		cols = 2
	var rows_per_col: int = ceili(float(maxi(1, total_items)) / float(cols))
	var gap_x: float = 16.0
	var gap_y: float = 8.0
	var col_w: float = (area.x - gap_x * float(cols - 1)) / float(cols)
	var row_h: float = minf(84.0, (area.y - gap_y * float(rows_per_col - 1)) / float(rows_per_col))

	@warning_ignore("integer_division")
	var col_idx: int = index / rows_per_col
	var row_idx: int = index % rows_per_col
	var x: float = float(col_idx) * (col_w + gap_x)
	var y: float = float(row_idx) * (row_h + gap_y)
	return Rect2(x, y, col_w, row_h)


func _layout_rows(use_final_order: bool) -> void:
	var order: Array[int] = _new_order if use_final_order else _prev_order
	var n: int = order.size()
	for i: int in range(n):
		var pid: int = order[i]
		var row: PlayerRowWidget = _rows.get(pid, null) as PlayerRowWidget
		if row == null or row.panel == null:
			continue
		var r: Rect2 = _slot_rect_for_index(i, n)
		row.panel.position = r.position
		row.panel.size = r.size


func _start_animations() -> void:
	_layout_rows(false)
	_countup_t = 0.0
	_counting_up = true
	Sfx.play_degree(0, 4, 0.05)
	Sfx.play_degree(2, 4, 0.05, 0.14)
	Sfx.play_degree(4, 4, 0.07, 0.28)


func _animate_rank_slides() -> void:
	var n: int = _new_order.size()
	if _anim_tween != null and _anim_tween.is_valid():
		_anim_tween.kill()
	_anim_tween = create_tween()
	_anim_tween.set_parallel(true)
	_anim_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)

	for i: int in range(n):
		var pid: int = _new_order[i]
		var row: PlayerRowWidget = _rows.get(pid, null) as PlayerRowWidget
		if row == null or row.panel == null:
			continue
		row.rank_label.text = "#%d" % row.new_rank
		row.score_label.text = "%d" % row.new_score
		var target_r: Rect2 = _slot_rect_for_index(i, n)
		_anim_tween.tween_property(row.panel, "position", target_r.position, SLIDE_DURATION)
		_anim_tween.tween_property(row.panel, "size", target_r.size, SLIDE_DURATION)

	_anim_tween.chain().tween_callback(func() -> void:
		_anim_done = true
		Sfx.play_degree(0, 5, 0.10)
	)


func _skip_to_final_state() -> void:
	_counting_up = false
	if _anim_tween != null and _anim_tween.is_valid():
		_anim_tween.kill()
	for row_var: Variant in _rows.values():
		var row: PlayerRowWidget = row_var as PlayerRowWidget
		row.rank_label.text = "#%d" % row.new_rank
		row.score_label.text = "%d" % row.new_score
	_layout_rows(true)
	_anim_done = true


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
