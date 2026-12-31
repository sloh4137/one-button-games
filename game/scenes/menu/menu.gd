class_name MainMenu
extends Control
## Host-only Main Menu & Mini-Game Picker (game-plan Sections 3a, 4a, 4d, 4e, G5).
##
## Driven by the host controller (mouse, keyboard arrows/Enter/Backspace,
## or Bluetooth gamepad D-pad/stick + A/B) via HostCursor.
##   - Lists every MinigameInfo registered in MinigameRegistry
##   - Greys out games whose player count or full-pod count requirements aren't met
##   - Shows live full-pod count for `needs_full_pods` games
##   - Provides Join/Edit Players, Scoreboard, and Settings (note mode, scale,
##     Reset Scoreboard with confirmation, and New Party with confirmation)

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const PAPER_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const CARD_BG: Color = Color(0.992, 0.988, 0.976, 1.0)
const CARD_HOVER_BG: Color = Color(0.93, 0.97, 1.0, 1.0)
const CARD_DISABLED_BG: Color = Color(0.91, 0.90, 0.88, 0.85)
const BTN_BG: Color = Color(0.96, 0.95, 0.93, 1.0)
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const INK_MUTED: Color = Color(0.42, 0.43, 0.47, 1.0)
const INK_DISABLED: Color = Color(0.55, 0.54, 0.52, 1.0)
const BORDER_SUBTLE: Color = Color(0.76, 0.74, 0.70, 1.0)
const ACCENT_BLUE: Color = Color("#4d7298")
const ACCENT_GREEN: Color = Color("#4c9f50")
const ACCENT_CORAL: Color = Color("#ca3c25")
const ACCENT_GOLD: Color = Color("#d9a416")

const GAMES_PER_PAGE: int = 4

static var _saved_page_index: int = 0

const SCALE_CHOICES: Array[Dictionary] = [
	{"preset": "major", "root": 0, "label": "C Major (Default)"},
	{"preset": "major_pentatonic", "root": 0, "label": "C Major Pentatonic"},
	{"preset": "minor_pentatonic", "root": 2, "label": "D Minor Pentatonic"},
	{"preset": "mixolydian", "root": 7, "label": "G Mixolydian"},
	{"preset": "blues", "root": 0, "label": "C Blues"},
	{"preset": "natural_minor", "root": 9, "label": "A Natural Minor"},
	{"preset": "whole_tone", "root": 0, "label": "C Whole Tone"},
]


class GameCardWidget extends RefCounted:
	var info: MinigameInfo = null
	var eligible: bool = true
	var reason: String = ""
	var panel: PanelContainer = null
	var style: StyleBoxFlat = null
	var status_badge: Label = null
	var practice_btn: PanelContainer = null
	var practice_style: StyleBoxFlat = null
	var practice_hovered: bool = false


var _cursor: HostCursor = null
var _summary_label: Label = null
var _status_label: Label = null
var _gamepad_banner: Label = null

var _all_games: Array[MinigameInfo] = []
var _current_page: int = 0
var _total_pages: int = 1
var _games_grid: GridContainer = null
var _page_bar: HBoxContainer = null
var _page_label: Label = null
var _page_panels: Dictionary = {}     # "page_prev" | "page_next" -> { "panel": PanelContainer, "style": StyleBoxFlat }

var _game_cards: Array[GameCardWidget] = []
var _action_panels: Dictionary = {}   # id -> { "panel": PanelContainer, "style": StyleBoxFlat }

## Settings / confirmation modal state
var _modal_layer: Control = null
var _settings_card: PanelContainer = null
var _confirm_card: PanelContainer = null
var _confirm_title: Label = null
var _confirm_body: Label = null
var _settings_mode_val: Label = null
var _settings_scale_val: Label = null
var _settings_gamepad_val: Label = null
var _settings_panels: Dictionary = {}
var _confirm_panels: Dictionary = {}
var _pending_confirm_action: String = ""
var _modal_mode: String = "none"      # "none" | "settings" | "confirm"


func _ready() -> void:
	Players.allow_join = false
	GameManager.apply_party_audio_settings()
	_build_ui()
	_connect_signals()
	_refresh_all()
	_snap_initial_cursor.call_deferred()


func _exit_tree() -> void:
	if ButtonHub != null:
		if ButtonHub.host_gamepad_disconnected.is_connected(_on_gamepad_disconnected):
			ButtonHub.host_gamepad_disconnected.disconnect(_on_gamepad_disconnected)
		if ButtonHub.host_gamepad_changed.is_connected(_on_gamepad_changed):
			ButtonHub.host_gamepad_changed.disconnect(_on_gamepad_changed)
	if Players != null and Players.bots_changed.is_connected(_on_roster_changed):
		Players.bots_changed.disconnect(_on_roster_changed)
	if Sfx != null:
		if Sfx.note_mode_changed.is_connected(_on_audio_changed):
			Sfx.note_mode_changed.disconnect(_on_audio_changed)
		if Sfx.scale_changed.is_connected(_on_scale_changed):
			Sfx.scale_changed.disconnect(_on_scale_changed)


func _connect_signals() -> void:
	ButtonHub.host_gamepad_disconnected.connect(_on_gamepad_disconnected)
	ButtonHub.host_gamepad_changed.connect(_on_gamepad_changed)
	Players.bots_changed.connect(_on_roster_changed)
	Sfx.note_mode_changed.connect(_on_audio_changed)
	Sfx.scale_changed.connect(_on_scale_changed)

	_cursor.focus_changed.connect(_on_cursor_focus_changed)
	_cursor.confirm_pressed.connect(_on_cursor_confirm_pressed)
	_cursor.back_pressed.connect(_on_cursor_back_pressed)
	_cursor.practice_pressed.connect(_on_cursor_practice_pressed)
	_cursor.outside_clicked.connect(_on_cursor_outside_clicked)


## Pure pagination helpers (tested in test_g5_checks.py).
static func compute_page_count(item_count: int, per_page: int = GAMES_PER_PAGE) -> int:
	if item_count <= 0:
		return 1
	var page_sz: int = maxi(1, per_page)
	@warning_ignore("integer_division")
	return (item_count + page_sz - 1) / page_sz


static func get_page_slice(item_count: int, page_index: int, per_page: int = GAMES_PER_PAGE) -> Dictionary:
	var page_sz: int = maxi(1, per_page)
	var total: int = compute_page_count(item_count, page_sz)
	var clamped_page: int = clampi(page_index, 0, total - 1)
	var start_idx: int = clamped_page * page_sz
	var end_idx: int = mini(item_count, start_idx + page_sz)
	return {
		"page": clamped_page,
		"total_pages": total,
		"start": start_idx,
		"end": end_idx,
	}


func _input(event: InputEvent) -> void:
	if _modal_mode == "none" and _total_pages > 1:
		if event is InputEventKey:
			var kev: InputEventKey = event as InputEventKey
			if kev.pressed and not kev.echo:
				if kev.keycode == KEY_PAGEUP:
					get_viewport().set_input_as_handled()
					_change_page(-1, "")
					return
				elif kev.keycode == KEY_PAGEDOWN:
					get_viewport().set_input_as_handled()
					_change_page(1, "")
					return
		elif event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if mb.pressed:
				if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
					get_viewport().set_input_as_handled()
					_change_page(-1, "")
					return
				elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
					get_viewport().set_input_as_handled()
					_change_page(1, "")
					return

	if event is InputEventMouseMotion and _modal_mode == "none":
		var changed: bool = false
		for gc: GameCardWidget in _game_cards:
			var over: bool = (
				gc.eligible
				and gc.practice_btn != null
				and gc.practice_btn.is_visible_in_tree()
				and Rect2(Vector2.ZERO, gc.practice_btn.size).has_point(gc.practice_btn.get_local_mouse_position())
			)
			if gc.practice_hovered != over:
				gc.practice_hovered = over
				changed = true
		if changed:
			_refresh_focus_styles()


func _snap_initial_cursor() -> void:
	_register_targets()
	var first_id: String = "act_join"
	for gc: GameCardWidget in _game_cards:
		if gc.eligible:
			first_id = "game_%s" % gc.info.id
			break
	if first_id == "act_join" and not _game_cards.is_empty():
		first_id = "game_%s" % _game_cards[0].info.id
	_cursor.focus_target(first_id, true)
	_refresh_focus_styles()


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
	margin.add_theme_constant_override("margin_left", 44)
	margin.add_theme_constant_override("margin_right", 44)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	margin.add_child(vbox)

	vbox.add_child(_build_header())

	# Gamepad warning banner (hidden unless gamepad disconnects)
	_gamepad_banner = Label.new()
	_gamepad_banner.visible = false
	_gamepad_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gamepad_banner.add_theme_font_override("font", FONT_BOLD)
	_gamepad_banner.add_theme_font_size_override("font_size", 20)
	_gamepad_banner.add_theme_color_override("font_color", ACCENT_CORAL)
	vbox.add_child(_gamepad_banner)

	# Picker section title + pagination bar
	var pick_row: HBoxContainer = HBoxContainer.new()
	pick_row.add_theme_constant_override("separation", 16)
	vbox.add_child(pick_row)

	var pick_lbl: Label = Label.new()
	pick_lbl.text = "PICK A MINI-GAME (FREE PLAY)"
	pick_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pick_lbl.add_theme_font_override("font", FONT_BOLD)
	pick_lbl.add_theme_font_size_override("font_size", 24)
	pick_lbl.add_theme_color_override("font_color", ACCENT_BLUE)
	pick_row.add_child(pick_lbl)

	_page_bar = _build_page_bar()
	pick_row.add_child(_page_bar)

	# Mini-game cards grid (renders only the current page's cards)
	_games_grid = GridContainer.new()
	_games_grid.columns = 2
	_games_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_games_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_games_grid.add_theme_constant_override("h_separation", 20)
	_games_grid.add_theme_constant_override("v_separation", 16)
	vbox.add_child(_games_grid)

	_all_games = MinigameRegistry.get_all()
	_total_pages = compute_page_count(_all_games.size(), GAMES_PER_PAGE)
	_current_page = clampi(_saved_page_index, 0, _total_pages - 1)
	_rebuild_page_cards()

	# Bottom action bar + status
	vbox.add_child(_build_action_bar())

	_status_label = Label.new()
	_status_label.text = "Host: Mouse / Arrows / D-pad to choose  ·  Click / Enter / A: Play  ·  Practice / X / P: Practice (30s, No Points)"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 18)
	_status_label.add_theme_color_override("font_color", INK_MUTED)
	vbox.add_child(_status_label)

	# Settings & confirmation modal overlay
	_build_modals()

	# Host cursor sits above both main menu and modal overlays
	_cursor = HostCursor.new()
	_cursor.name = "MenuHostCursor"
	_cursor.z_index = 80
	add_child(_cursor)


func _build_header() -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_box(CARD_BG, INK_DARK, 3, 16, 26, 16))

	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	card.add_child(h)

	var left: VBoxContainer = VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 4)
	h.add_child(left)

	var title: Label = Label.new()
	title.text = "ONE-BUTTON PARTY MENU"
	title.add_theme_font_override("font", FONT_BOLD)
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", INK_DARK)
	left.add_child(title)

	_summary_label = Label.new()
	_summary_label.add_theme_font_size_override("font_size", 19)
	_summary_label.add_theme_color_override("font_color", INK_MUTED)
	left.add_child(_summary_label)

	var right: Label = Label.new()
	right.text = "HOST ONLY\nClick / Enter / A: Play  ·  X / P: Practice"
	right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	right.add_theme_font_override("font", FONT_BOLD)
	right.add_theme_font_size_override("font_size", 18)
	right.add_theme_color_override("font_color", ACCENT_BLUE)
	h.add_child(right)

	return card


func _build_page_bar() -> HBoxContainer:
	var h: HBoxContainer = HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_END
	h.add_theme_constant_override("separation", 10)
	_page_panels.clear()

	_add_page_btn(h, "page_prev", "◀ Prev")

	var pill: PanelContainer = PanelContainer.new()
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 12, 16, 6))
	h.add_child(pill)

	_page_label = Label.new()
	_page_label.text = "Page 1 / 1"
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.add_theme_font_override("font", FONT_BOLD)
	_page_label.add_theme_font_size_override("font_size", 18)
	_page_label.add_theme_color_override("font_color", INK_DARK)
	pill.add_child(_page_label)

	_add_page_btn(h, "page_next", "Next ▶")
	return h


func _add_page_btn(parent: HBoxContainer, id: String, text: String) -> void:
	var st: StyleBoxFlat = _make_box(CARD_BG, ACCENT_BLUE, 2, 12, 16, 6)
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel", st)
	parent.add_child(panel)

	var lbl: Label = Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", FONT_BOLD)
	lbl.add_theme_font_size_override("font_size", 18)
	lbl.add_theme_color_override("font_color", ACCENT_BLUE)
	panel.add_child(lbl)

	_page_panels[id] = {"panel": panel, "style": st}


func _rebuild_page_cards() -> void:
	if _games_grid == null:
		return
	for child: Node in _games_grid.get_children():
		_games_grid.remove_child(child)
		child.queue_free()
	_game_cards.clear()

	var sl: Dictionary = get_page_slice(_all_games.size(), _current_page, GAMES_PER_PAGE)
	_current_page = int(sl["page"])
	_total_pages = int(sl["total_pages"])
	var start_idx: int = int(sl["start"])
	var end_idx: int = int(sl["end"])

	for i: int in range(start_idx, end_idx):
		var gc: GameCardWidget = _build_game_card(_all_games[i])
		_game_cards.append(gc)
		_games_grid.add_child(gc.panel)

	# Keep remaining grid slots filled with invisible spacers so partial last pages
	# preserve the exact same card size & alignment as full pages.
	var missing: int = GAMES_PER_PAGE - _game_cards.size()
	for _s: int in range(missing):
		var spacer: Control = Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_games_grid.add_child(spacer)

	if _page_bar != null:
		_page_bar.visible = _total_pages > 1
	if _page_label != null:
		var dots: PackedStringArray = PackedStringArray()
		for p_idx: int in range(_total_pages):
			dots.append("●" if p_idx == _current_page else "○")
		_page_label.text = "Page %d / %d   %s" % [_current_page + 1, _total_pages, " ".join(dots)]


func _change_page(delta_pages: int, keep_focus_id: String) -> void:
	if _total_pages <= 1:
		return
	_current_page = posmod(_current_page + delta_pages, _total_pages)
	_saved_page_index = _current_page
	Sfx.play_degree(2 if delta_pages > 0 else 0, 5, 0.04)
	_rebuild_page_cards()
	_refresh_all()
	_register_targets()
	var focus_id: String = keep_focus_id
	if focus_id == "":
		if not _game_cards.is_empty():
			focus_id = "game_%s" % _game_cards[0].info.id
		else:
			focus_id = "act_join"
	_apply_page_focus.call_deferred(focus_id)


func _apply_page_focus(focus_id: String) -> void:
	if _cursor == null or not is_inside_tree():
		return
	_cursor.focus_target(focus_id, true)
	_refresh_focus_styles()


func _build_game_card(info: MinigameInfo) -> GameCardWidget:
	var gc: GameCardWidget = GameCardWidget.new()
	gc.info = info
	gc.style = _make_box(CARD_BG, BORDER_SUBTLE, 3, 18, 22, 16)

	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(0, 220)
	panel.clip_contents = true
	panel.add_theme_stylebox_override("panel", gc.style)
	gc.panel = panel

	var card_row: HBoxContainer = HBoxContainer.new()
	card_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_row.add_theme_constant_override("separation", 16)
	panel.add_child(card_row)

	if info.icon != null:
		var icon_rect: TextureRect = TextureRect.new()
		icon_rect.texture = info.icon
		icon_rect.custom_minimum_size = Vector2(144, 108)
		icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		card_row.add_child(icon_rect)

	var pv: VBoxContainer = VBoxContainer.new()
	pv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.clip_contents = true
	pv.add_theme_constant_override("separation", 6)
	card_row.add_child(pv)

	var top: HBoxContainer = HBoxContainer.new()
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_theme_constant_override("separation", 10)
	pv.add_child(top)

	var t_lbl: Label = Label.new()
	t_lbl.text = info.title
	t_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t_lbl.clip_text = true
	t_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t_lbl.add_theme_font_override("font", FONT_BOLD)
	t_lbl.add_theme_font_size_override("font_size", 30)
	t_lbl.add_theme_color_override("font_color", INK_DARK)
	top.add_child(t_lbl)

	var layout_pill: PanelContainer = PanelContainer.new()
	layout_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	layout_pill.add_theme_stylebox_override("panel", _make_box(Color(0.30, 0.45, 0.60, 0.14), ACCENT_BLUE, 2, 10, 12, 4))
	var ll: Label = Label.new()
	ll.text = info.layout_label()
	ll.add_theme_font_override("font", FONT_BOLD)
	ll.add_theme_font_size_override("font_size", 15)
	ll.add_theme_color_override("font_color", ACCENT_BLUE)
	layout_pill.add_child(ll)
	top.add_child(layout_pill)

	var tag_lbl: Label = Label.new()
	tag_lbl.text = info.tagline
	tag_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tag_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tag_lbl.clip_text = true
	tag_lbl.max_lines_visible = 2
	tag_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tag_lbl.add_theme_font_size_override("font_size", 19)
	tag_lbl.add_theme_color_override("font_color", INK_MUTED)
	pv.add_child(tag_lbl)

	var how_lbl: Label = Label.new()
	how_lbl.text = info.how_to_play
	how_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	how_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	how_lbl.clip_text = true
	how_lbl.max_lines_visible = 3
	how_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	how_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	how_lbl.add_theme_font_size_override("font_size", 16)
	how_lbl.add_theme_color_override("font_color", INK_DARK)
	pv.add_child(how_lbl)

	var bottom: HBoxContainer = HBoxContainer.new()
	bottom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_theme_constant_override("separation", 12)
	pv.add_child(bottom)

	var range_lbl: Label = Label.new()
	var scale_str: String = info.scale.display_name() if info.scale != null else "Party Scale"
	range_lbl.text = "%d–%d players  ·  %s" % [info.min_players, info.max_players, scale_str]
	range_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	range_lbl.clip_text = true
	range_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	range_lbl.add_theme_font_size_override("font_size", 15)
	range_lbl.add_theme_color_override("font_color", INK_MUTED)
	bottom.add_child(range_lbl)

	gc.practice_style = _make_box(Color(0.30, 0.45, 0.60, 0.14), ACCENT_BLUE, 2, 10, 12, 4)
	gc.practice_btn = PanelContainer.new()
	gc.practice_btn.name = "PracticeBtn_%s" % info.id
	gc.practice_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gc.practice_btn.add_theme_stylebox_override("panel", gc.practice_style)
	var prac_lbl: Label = Label.new()
	prac_lbl.text = "PRACTICE"
	prac_lbl.add_theme_font_override("font", FONT_BOLD)
	prac_lbl.add_theme_font_size_override("font_size", 15)
	prac_lbl.add_theme_color_override("font_color", ACCENT_BLUE)
	gc.practice_btn.add_child(prac_lbl)
	bottom.add_child(gc.practice_btn)

	gc.status_badge = Label.new()
	gc.status_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	gc.status_badge.add_theme_font_override("font", FONT_BOLD)
	gc.status_badge.add_theme_font_size_override("font_size", 17)
	bottom.add_child(gc.status_badge)

	return gc


func _build_action_bar() -> Control:
	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)

	var actions: Array[Dictionary] = [
		{"id": "act_join", "title": "Join / Edit Players", "sub": "Late joins, colors & hats"},
		{"id": "act_scoreboard", "title": "Scoreboard", "sub": "View party standings"},
		{"id": "act_settings", "title": "Settings", "sub": "Audio, scale & resets"},
		{"id": "act_split_test", "title": "Split-Screen Test", "sub": "G6 layouts & 4K bench"},
		{"id": "act_tester", "title": "Button Tester", "sub": "Check hardware pods"},
	]

	for act: Dictionary in actions:
		var aid: String = String(act["id"])
		var st: StyleBoxFlat = _make_box(CARD_BG, BORDER_SUBTLE, 2, 14, 18, 12)
		var panel: PanelContainer = PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", st)
		h.add_child(panel)

		var pv: VBoxContainer = VBoxContainer.new()
		pv.alignment = BoxContainer.ALIGNMENT_CENTER
		pv.add_theme_constant_override("separation", 2)
		panel.add_child(pv)

		var t: Label = Label.new()
		t.text = String(act["title"])
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		t.add_theme_font_override("font", FONT_BOLD)
		t.add_theme_font_size_override("font_size", 22)
		t.add_theme_color_override("font_color", INK_DARK)
		pv.add_child(t)

		var s: Label = Label.new()
		s.text = String(act["sub"])
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		s.add_theme_font_size_override("font_size", 15)
		s.add_theme_color_override("font_color", INK_MUTED)
		pv.add_child(s)

		_action_panels[aid] = {"panel": panel, "style": st}

	return h


func _build_modals() -> void:
	_modal_layer = Control.new()
	_modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.visible = false
	_modal_layer.z_index = 60
	add_child(_modal_layer)

	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.10, 0.11, 0.15, 0.65)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.add_child(center)

	# --- Settings modal ---
	_settings_card = PanelContainer.new()
	_settings_card.custom_minimum_size = Vector2(680, 0)
	_settings_card.visible = false
	_settings_card.add_theme_stylebox_override("panel", _make_box(CARD_BG, INK_DARK, 3, 20, 30, 26))
	center.add_child(_settings_card)

	var sv: VBoxContainer = VBoxContainer.new()
	sv.add_theme_constant_override("separation", 14)
	_settings_card.add_child(sv)

	var stitle: Label = Label.new()
	stitle.text = "PARTY SETTINGS"
	stitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stitle.add_theme_font_override("font", FONT_BOLD)
	stitle.add_theme_font_size_override("font_size", 36)
	stitle.add_theme_color_override("font_color", INK_DARK)
	sv.add_child(stitle)

	_settings_mode_val = _add_modal_row(sv, _settings_panels, "set_note_mode", "Note Mode", "PER_PLAYER")
	_settings_scale_val = _add_modal_row(sv, _settings_panels, "set_scale", "Party Scale", "C Major")
	_settings_gamepad_val = _add_modal_row(sv, _settings_panels, "set_gamepad_layout", "Controller A/B Layout", "Auto")
	_add_modal_row(sv, _settings_panels, "set_reset_scores", "Reset Scoreboard", "Keep players, clear scores")
	_add_modal_row(sv, _settings_panels, "set_new_party", "Start New Party", "Clear players, scores & save")
	_add_modal_row(sv, _settings_panels, "set_close", "Back to Menu", "Backspace / B")

	# --- Confirmation modal ---
	_confirm_card = PanelContainer.new()
	_confirm_card.custom_minimum_size = Vector2(580, 0)
	_confirm_card.visible = false
	_confirm_card.add_theme_stylebox_override("panel", _make_box(CARD_BG, ACCENT_CORAL, 3, 20, 30, 26))
	center.add_child(_confirm_card)

	var cv: VBoxContainer = VBoxContainer.new()
	cv.add_theme_constant_override("separation", 16)
	_confirm_card.add_child(cv)

	_confirm_title = Label.new()
	_confirm_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_title.add_theme_font_override("font", FONT_BOLD)
	_confirm_title.add_theme_font_size_override("font_size", 32)
	_confirm_title.add_theme_color_override("font_color", ACCENT_CORAL)
	cv.add_child(_confirm_title)

	_confirm_body = Label.new()
	_confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_confirm_body.add_theme_font_size_override("font_size", 20)
	_confirm_body.add_theme_color_override("font_color", INK_DARK)
	cv.add_child(_confirm_body)

	var ch: HBoxContainer = HBoxContainer.new()
	ch.add_theme_constant_override("separation", 16)
	cv.add_child(ch)

	_add_confirm_btn(ch, "confirm_cancel", "Cancel", BORDER_SUBTLE)
	_add_confirm_btn(ch, "confirm_yes", "Yes, Reset", ACCENT_CORAL)


func _add_modal_row(parent: VBoxContainer, map: Dictionary, id: String, title_txt: String, val_txt: String) -> Label:
	var st: StyleBoxFlat = _make_box(BTN_BG, BORDER_SUBTLE, 2, 12, 18, 12)
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", st)
	parent.add_child(panel)

	var h: HBoxContainer = HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	panel.add_child(h)

	var lbl: Label = Label.new()
	lbl.text = title_txt
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_override("font", FONT_BOLD)
	lbl.add_theme_font_size_override("font_size", 22)
	lbl.add_theme_color_override("font_color", INK_DARK)
	h.add_child(lbl)

	var val: Label = Label.new()
	val.text = val_txt
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.add_theme_font_size_override("font_size", 19)
	val.add_theme_color_override("font_color", ACCENT_BLUE)
	h.add_child(val)

	map[id] = {"panel": panel, "style": st}
	return val


func _add_confirm_btn(parent: HBoxContainer, id: String, label_txt: String, border_col: Color) -> void:
	var st: StyleBoxFlat = _make_box(BTN_BG, border_col, 3, 12, 18, 14)
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", st)
	parent.add_child(panel)

	var lbl: Label = Label.new()
	lbl.text = label_txt
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", FONT_BOLD)
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.add_theme_color_override("font_color", INK_DARK)
	panel.add_child(lbl)

	_confirm_panels[id] = {"panel": panel, "style": st}


# ---------------------------------------------------------------------------
# Refresh & State
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	var joined: int = Players.get_joined_count()
	var full_pods: int = Players.get_full_pods().size()
	var mode_str: String = "PER_POD" if GameManager.global_note_mode == MusicScale.NoteMode.PER_POD else "PER_PLAYER"
	var round_str: String = "%d round%s played" % [Scoreboard.rounds_played, "" if Scoreboard.rounds_played == 1 else "s"]
	_summary_label.text = "%d player%s  ·  %d full pod%s  ·  %s  ·  %s (%s)" % [
		joined,
		"" if joined == 1 else "s",
		full_pods,
		"" if full_pods == 1 else "s",
		round_str,
		Sfx.current_scale.display_name(),
		mode_str,
	]

	for gc: GameCardWidget in _game_cards:
		var elig: Dictionary = MinigameRegistry.check_eligibility(gc.info)
		gc.eligible = bool(elig["eligible"])
		gc.reason = String(elig["reason"])
		var pods_badge: String = String(elig["pods_badge"])

		if gc.eligible:
			gc.panel.modulate = Color.WHITE
			if gc.practice_btn != null:
				gc.practice_btn.visible = true
			if pods_badge != "":
				gc.status_badge.text = "%s · READY ▶" % pods_badge
			else:
				gc.status_badge.text = "PLAY ▶"
			gc.status_badge.add_theme_color_override("font_color", ACCENT_GREEN)
		else:
			gc.panel.modulate = Color(0.76, 0.76, 0.76, 0.80)
			if gc.practice_btn != null:
				gc.practice_btn.visible = false
				gc.practice_hovered = false
			gc.status_badge.text = gc.reason
			gc.status_badge.add_theme_color_override("font_color", ACCENT_CORAL)

	if _settings_mode_val != null:
		_settings_mode_val.text = "PER_POD (shared pod note)" if GameManager.global_note_mode == MusicScale.NoteMode.PER_POD else "PER_PLAYER (unique per player)"
	if _settings_scale_val != null:
		_settings_scale_val.text = Sfx.current_scale.display_name()
	if _settings_gamepad_val != null:
		_settings_gamepad_val.text = ButtonHub.get_gamepad_layout_label()

	_refresh_focus_styles()


func _register_targets() -> void:
	var targets: Array[HostCursor.Target] = []
	if _modal_mode == "settings":
		for id: String in ["set_note_mode", "set_scale", "set_gamepad_layout", "set_reset_scores", "set_new_party", "set_close"]:
			var d: Dictionary = _settings_panels[id] as Dictionary
			targets.append(HostCursor.Target.new(id, "settings", d["panel"] as Control, true, {}))
		_cursor.set_targets(targets, "set_note_mode")
		return

	if _modal_mode == "confirm":
		for id: String in ["confirm_cancel", "confirm_yes"]:
			var d: Dictionary = _confirm_panels[id] as Dictionary
			targets.append(HostCursor.Target.new(id, "confirm", d["panel"] as Control, true, {}))
		_cursor.set_targets(targets, "confirm_cancel")
		return

	if _total_pages > 1:
		for pid: String in ["page_prev", "page_next"]:
			var pd: Dictionary = _page_panels.get(pid, {}) as Dictionary
			if not pd.is_empty():
				targets.append(HostCursor.Target.new(pid, "page", pd["panel"] as Control, true, {}))

	for gc: GameCardWidget in _game_cards:
		targets.append(HostCursor.Target.new(
			"game_%s" % gc.info.id,
			"minigame",
			gc.panel,
			true,
			{"info": gc.info, "card": gc, "practice_control": gc.practice_btn},
		))

	for aid: String in ["act_join", "act_scoreboard", "act_settings", "act_split_test", "act_tester"]:
		var d: Dictionary = _action_panels[aid] as Dictionary
		targets.append(HostCursor.Target.new(aid, "action", d["panel"] as Control, true, {}))

	_cursor.set_targets(targets, "act_join")


func _refresh_focus_styles() -> void:
	var fid: String = _cursor.get_current_id() if _cursor != null else ""

	for gc: GameCardWidget in _game_cards:
		var cid: String = "game_%s" % gc.info.id
		if not gc.eligible:
			gc.style.bg_color = CARD_DISABLED_BG
			gc.style.border_color = BORDER_SUBTLE
		elif cid == fid and _modal_mode == "none":
			gc.style.bg_color = CARD_HOVER_BG
			gc.style.border_color = ACCENT_BLUE
		else:
			gc.style.bg_color = CARD_BG
			gc.style.border_color = BORDER_SUBTLE
		if gc.practice_style != null:
			gc.practice_style.bg_color = Color(0.30, 0.45, 0.60, 0.30) if gc.practice_hovered else Color(0.30, 0.45, 0.60, 0.14)

	for pid_var: Variant in _page_panels.keys():
		var pid_key: String = String(pid_var)
		var st: StyleBoxFlat = (_page_panels[pid_key] as Dictionary)["style"] as StyleBoxFlat
		st.bg_color = CARD_HOVER_BG if (pid_key == fid and _modal_mode == "none") else CARD_BG

	for aid_var: Variant in _action_panels.keys():
		var aid: String = String(aid_var)
		var st: StyleBoxFlat = (_action_panels[aid] as Dictionary)["style"] as StyleBoxFlat
		st.bg_color = CARD_HOVER_BG if (aid == fid and _modal_mode == "none") else CARD_BG

	for sid_var: Variant in _settings_panels.keys():
		var sid: String = String(sid_var)
		var st: StyleBoxFlat = (_settings_panels[sid] as Dictionary)["style"] as StyleBoxFlat
		st.bg_color = CARD_HOVER_BG if (sid == fid and _modal_mode == "settings") else BTN_BG

	for cid_var: Variant in _confirm_panels.keys():
		var cid: String = String(cid_var)
		var st: StyleBoxFlat = (_confirm_panels[cid] as Dictionary)["style"] as StyleBoxFlat
		st.bg_color = CARD_HOVER_BG if (cid == fid and _modal_mode == "confirm") else BTN_BG


# ---------------------------------------------------------------------------
# Cursor Handlers & Modals
# ---------------------------------------------------------------------------

func _on_cursor_focus_changed(target: HostCursor.Target) -> void:
	_refresh_focus_styles()
	if target == null or _modal_mode != "none":
		return
	if target.kind == "page":
		_status_label.text = "Page %d of %d — Click / Enter / A to flip pages (or Mouse Wheel / PgUp / PgDn)" % [_current_page + 1, _total_pages]
		return
	if target.kind == "minigame":
		var gc: GameCardWidget = target.meta.get("card", null) as GameCardWidget
		if gc != null:
			if gc.eligible:
				_status_label.text = "%s — Click / Enter / A: Play (Scored)  ·  Practice / X / P: Practice (30s, No Points)" % gc.info.title
			else:
				_status_label.text = "%s is unavailable: %s (use Join / Edit Players to add players)" % [gc.info.title, gc.reason]


func _on_cursor_confirm_pressed(target: HostCursor.Target) -> void:
	if target == null:
		return

	if _modal_mode == "settings":
		_handle_settings_action(target.id)
		return
	if _modal_mode == "confirm":
		_handle_confirm_action(target.id)
		return

	match target.kind:
		"page":
			var delta_p: int = -1 if target.id == "page_prev" else 1
			_change_page(delta_p, target.id)
		"minigame":
			var gc: GameCardWidget = target.meta.get("card", null) as GameCardWidget
			if gc == null:
				return
			if not gc.eligible:
				_cursor.play_bump()
				Sfx.play_degree(0, 3, 0.06)
				_status_label.text = "Cannot start %s: %s" % [gc.info.title, gc.reason]
				return
			Sfx.play_degree(4, 5, 0.08)
			GameManager.start_free_play(gc.info)
		"action":
			Sfx.play_degree(2, 5, 0.05)
			match target.id:
				"act_join":
					GameManager.go_to_join()
				"act_scoreboard":
					GameManager.go_to_scoreboard()
				"act_settings":
					_open_settings_modal()
				"act_split_test":
					GameManager.go_to_split_test()
				"act_tester":
					GameManager.go_to_tester()


func _on_cursor_back_pressed(_target: HostCursor.Target) -> void:
	if _modal_mode == "confirm":
		Sfx.play_degree(0, 4, 0.04)
		_open_settings_modal()
	elif _modal_mode == "settings":
		Sfx.play_degree(0, 4, 0.04)
		_close_modals()


func _on_cursor_outside_clicked(_global_pos: Vector2) -> void:
	if _modal_mode == "confirm" and _confirm_card != null:
		if not Rect2(Vector2.ZERO, _confirm_card.size).has_point(_confirm_card.get_local_mouse_position()):
			Sfx.play_degree(0, 4, 0.04)
			_open_settings_modal()
	elif _modal_mode == "settings" and _settings_card != null:
		if not Rect2(Vector2.ZERO, _settings_card.size).has_point(_settings_card.get_local_mouse_position()):
			Sfx.play_degree(0, 4, 0.04)
			_close_modals()


func _on_cursor_practice_pressed(target: HostCursor.Target) -> void:
	if target == null or _modal_mode != "none":
		return
	if target.kind != "minigame":
		return
	var gc: GameCardWidget = target.meta.get("card", null) as GameCardWidget
	if gc == null:
		return
	if not gc.eligible:
		_cursor.play_bump()
		Sfx.play_degree(0, 3, 0.06)
		_status_label.text = "Cannot practice %s: %s" % [gc.info.title, gc.reason]
		return
	Sfx.play_degree(2, 5, 0.07)
	GameManager.start_practice(gc.info)


func _open_settings_modal() -> void:
	_modal_mode = "settings"
	_modal_layer.visible = true
	_settings_card.visible = true
	_confirm_card.visible = false
	_refresh_all()
	_register_targets()
	_cursor.focus_target.call_deferred("set_note_mode", true)


func _open_confirm_modal(action_id: String, title_txt: String, body_txt: String) -> void:
	_pending_confirm_action = action_id
	_modal_mode = "confirm"
	_modal_layer.visible = true
	_settings_card.visible = false
	_confirm_card.visible = true
	_confirm_title.text = title_txt
	_confirm_body.text = body_txt
	_register_targets()
	_cursor.focus_target.call_deferred("confirm_cancel", true)


func _close_modals() -> void:
	_modal_mode = "none"
	_pending_confirm_action = ""
	_modal_layer.visible = false
	_settings_card.visible = false
	_confirm_card.visible = false
	_register_targets()
	_cursor.focus_target.call_deferred("act_settings", true)
	_refresh_focus_styles()


func _handle_settings_action(id: String) -> void:
	match id:
		"set_note_mode":
			var next_mode: MusicScale.NoteMode = (
				MusicScale.NoteMode.PER_POD
				if GameManager.global_note_mode == MusicScale.NoteMode.PER_PLAYER
				else MusicScale.NoteMode.PER_PLAYER
			)
			GameManager.set_global_note_mode(next_mode)
			Sfx.play_degree(0, 4, 0.05)
			Sfx.play_degree(2, 4, 0.05, 0.06)
			_refresh_all()
		"set_scale":
			var cur_idx: int = 0
			for i: int in range(SCALE_CHOICES.size()):
				var c: Dictionary = SCALE_CHOICES[i]
				if String(c["preset"]) == GameManager.party_scale_preset and int(c["root"]) == GameManager.party_scale_root:
					cur_idx = i
					break
			var nxt: Dictionary = SCALE_CHOICES[(cur_idx + 1) % SCALE_CHOICES.size()]
			GameManager.set_party_scale(String(nxt["preset"]), int(nxt["root"]))
			Sfx.play_winner_jingle()
			_refresh_all()
		"set_gamepad_layout":
			var order: Array[String] = ["auto", "nintendo", "standard"]
			var cur_i: int = order.find(ButtonHub.gamepad_layout_mode)
			var next_layout: String = order[(cur_i + 1) % order.size()]
			ButtonHub.set_gamepad_layout_mode(next_layout)
			Sfx.play_degree(2, 5, 0.05)
			_refresh_all()
		"set_reset_scores":
			Sfx.play_degree(0, 4, 0.05)
			_open_confirm_modal(
				"reset_scores",
				"RESET SCOREBOARD?",
				"All player totals will be reset to 0. Joined players, colors, and pod hats will stay intact.",
			)
		"set_new_party":
			Sfx.play_degree(0, 4, 0.05)
			_open_confirm_modal(
				"new_party",
				"START NEW PARTY?",
				"This clears all joined players, hats, colors, scores, and the saved party file, then returns to the Join Screen.",
			)
		"set_close":
			Sfx.play_degree(0, 4, 0.04)
			_close_modals()


func _handle_confirm_action(id: String) -> void:
	if id == "confirm_cancel":
		Sfx.play_degree(0, 4, 0.04)
		_open_settings_modal()
		return

	if id == "confirm_yes":
		Sfx.play_degree(4, 4, 0.08)
		var act: String = _pending_confirm_action
		_close_modals()
		if act == "reset_scores":
			GameManager.reset_scoreboard_only()
			_refresh_all()
			_status_label.text = "Scoreboard reset to 0!"
		elif act == "new_party":
			GameManager.start_new_party(true)


func _on_gamepad_disconnected(device_name: String) -> void:
	if not is_inside_tree():
		return
	if is_instance_valid(_gamepad_banner):
		_gamepad_banner.text = "Host controller disconnected (%s) — keyboard arrows / Enter / Backspace remain active." % device_name
		_gamepad_banner.visible = true


func _on_gamepad_changed(connected: bool, _device_name: String) -> void:
	if not is_inside_tree():
		return
	if connected and is_instance_valid(_gamepad_banner):
		_gamepad_banner.visible = false


func _on_roster_changed(_count: int) -> void:
	_refresh_all()


func _on_audio_changed(_mode: int) -> void:
	_refresh_all()


func _on_scale_changed(_scale: MusicScale) -> void:
	_refresh_all()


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
