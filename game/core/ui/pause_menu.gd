class_name PauseMenu
extends CanvasLayer
## Host-only pause overlay (game-plan Section 3b).
## Opened on `host_back` during a mini-game or automatically when the host
## Bluetooth gamepad disconnects. Runs with PROCESS_MODE_ALWAYS so HostCursor
## stays responsive while the gameplay scene tree is paused.

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const BACKDROP_COLOR: Color = Color(0.10, 0.11, 0.15, 0.72)
const CARD_BG: Color = Color(0.992, 0.988, 0.976, 1.0)
const BTN_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const BTN_HOVER_BG: Color = Color(0.90, 0.95, 1.0, 1.0)
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const INK_MUTED: Color = Color(0.42, 0.43, 0.47, 1.0)
const BORDER_SUBTLE: Color = Color(0.76, 0.74, 0.70, 1.0)
const WARN_BG: Color = Color(0.99, 0.90, 0.88, 1.0)
const WARN_COLOR: Color = Color("#ca3c25")
const OK_BG: Color = Color(0.89, 0.97, 0.90, 1.0)
const OK_COLOR: Color = Color("#4c9f50")

signal resumed()
signal restart_requested()
signal skip_requested()
signal quit_to_menu_requested()

var is_open: bool = false

var _cursor: HostCursor = null
var _card: PanelContainer = null
var _notice_panel: PanelContainer = null
var _notice_style: StyleBoxFlat = null
var _notice_label: Label = null
var _btn_panels: Dictionary = {}   # action_id -> { "panel": PanelContainer, "style": StyleBoxFlat }


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build_ui()


func open(notice_text: String = "", is_warning: bool = false) -> void:
	if not is_inside_tree():
		return
	if is_open:
		if notice_text != "":
			set_notice(notice_text, is_warning)
		return
	is_open = true
	visible = true
	get_tree().paused = true
	set_notice(notice_text, is_warning)
	if is_instance_valid(_cursor):
		_cursor.active = true
		_register_targets()
		_cursor.focus_target.call_deferred("resume", true)
	Sfx.play_degree(0, 4, 0.05)


func close(emit_resume: bool = true) -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	if _cursor != null:
		_cursor.active = false
	get_tree().paused = false
	if emit_resume:
		resumed.emit()


func set_notice(text: String, is_warning: bool = false) -> void:
	if not is_instance_valid(_notice_panel) or not is_instance_valid(_notice_label) or _notice_style == null:
		return
	if text == "":
		_notice_panel.visible = false
		return
	_notice_panel.visible = true
	_notice_label.text = text
	if is_warning:
		_notice_style.bg_color = WARN_BG
		_notice_style.border_color = WARN_COLOR
		_notice_label.add_theme_color_override("font_color", WARN_COLOR)
	else:
		_notice_style.bg_color = OK_BG
		_notice_style.border_color = OK_COLOR
		_notice_label.add_theme_color_override("font_color", OK_COLOR)


func _build_ui() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = BACKDROP_COLOR
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(560, 0)
	_card.add_theme_stylebox_override("panel", _make_box(CARD_BG, INK_DARK, 3, 20, 32, 28))
	center.add_child(_card)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	_card.add_child(vbox)

	var title: Label = Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", FONT_BOLD)
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", INK_DARK)
	vbox.add_child(title)

	var sub: Label = Label.new()
	sub.text = "Host Only  ·  Mouse / Arrows / D-pad + Click / Enter / A"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", INK_MUTED)
	vbox.add_child(sub)

	_notice_panel = PanelContainer.new()
	_notice_panel.visible = false
	_notice_style = _make_box(WARN_BG, WARN_COLOR, 2, 12, 14, 10)
	_notice_panel.add_theme_stylebox_override("panel", _notice_style)
	vbox.add_child(_notice_panel)

	_notice_label = Label.new()
	_notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice_label.add_theme_font_size_override("font_size", 17)
	_notice_label.add_theme_color_override("font_color", WARN_COLOR)
	_notice_panel.add_child(_notice_label)

	var options: Array[Dictionary] = [
		{"id": "resume", "label": "Resume", "hint": "Back to the game"},
		{"id": "restart", "label": "Restart Mini-Game", "hint": "Start this round over"},
		{"id": "skip", "label": "Skip Mini-Game", "hint": "Skip with no points awarded"},
		{"id": "quit", "label": "Quit to Menu", "hint": "Return to the main menu"},
	]

	for opt: Dictionary in options:
		var action_id: String = String(opt["id"])
		var style: StyleBoxFlat = _make_box(BTN_BG, BORDER_SUBTLE, 2, 14, 20, 14)
		var panel: PanelContainer = PanelContainer.new()
		panel.add_theme_stylebox_override("panel", style)
		vbox.add_child(panel)

		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		panel.add_child(row)

		var lbl: Label = Label.new()
		lbl.text = String(opt["label"])
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_override("font", FONT_BOLD)
		lbl.add_theme_font_size_override("font_size", 24)
		lbl.add_theme_color_override("font_color", INK_DARK)
		row.add_child(lbl)

		var hint: Label = Label.new()
		hint.text = String(opt["hint"])
		hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hint.add_theme_font_size_override("font_size", 15)
		hint.add_theme_color_override("font_color", INK_MUTED)
		row.add_child(hint)

		_btn_panels[action_id] = {"panel": panel, "style": style}

	_cursor = HostCursor.new()
	_cursor.name = "PauseHostCursor"
	_cursor.active = false
	root.add_child(_cursor)

	_cursor.focus_changed.connect(_on_cursor_focus_changed)
	_cursor.confirm_pressed.connect(_on_cursor_confirm_pressed)
	_cursor.back_pressed.connect(_on_cursor_back_pressed)
	_cursor.outside_clicked.connect(_on_cursor_outside_clicked)


func _register_targets() -> void:
	var targets: Array[HostCursor.Target] = []
	for action_id: String in ["resume", "restart", "skip", "quit"]:
		var entry: Dictionary = _btn_panels[action_id] as Dictionary
		targets.append(HostCursor.Target.new(
			action_id,
			"pause_action",
			entry["panel"] as Control,
			true,
			{"action": action_id},
		))
	_cursor.set_targets(targets, "resume")


func _on_cursor_focus_changed(target: HostCursor.Target) -> void:
	var focused_id: String = target.id if target != null else ""
	for action_id_var: Variant in _btn_panels.keys():
		var action_id: String = String(action_id_var)
		var entry: Dictionary = _btn_panels[action_id] as Dictionary
		var st: StyleBoxFlat = entry["style"] as StyleBoxFlat
		st.bg_color = BTN_HOVER_BG if action_id == focused_id else BTN_BG


func _on_cursor_confirm_pressed(target: HostCursor.Target) -> void:
	if target == null:
		return
	Sfx.play_degree(2, 5, 0.05)
	match target.id:
		"resume":
			close(true)
		"restart":
			close(false)
			restart_requested.emit()
		"skip":
			close(false)
			skip_requested.emit()
		"quit":
			close(false)
			quit_to_menu_requested.emit()


func _on_cursor_back_pressed(_target: HostCursor.Target) -> void:
	Sfx.play_degree(0, 4, 0.04)
	close(true)


func _on_cursor_outside_clicked(_global_pos: Vector2) -> void:
	if _card != null and not Rect2(Vector2.ZERO, _card.size).has_point(_card.get_local_mouse_position()):
		Sfx.play_degree(0, 4, 0.04)
		close(true)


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
