extends Control
## Entry scene: checks for a saved party in user://party_save.json.
##   - If no saved party exists, transitions directly to the Join Screen.
##   - If a saved party exists (e.g. after a crash or force-quit), shows a
##     host-controlled "Continue Party / Start New Party" prompt.

const INITIAL_SCENE: String = "res://scenes/join/join_screen.tscn"
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const PAPER_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const CARD_BG: Color = Color(0.992, 0.988, 0.976, 1.0)
const BTN_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const BTN_HOVER_BG: Color = Color(0.90, 0.96, 1.0, 1.0)
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const INK_MUTED: Color = Color(0.42, 0.43, 0.47, 1.0)
const BORDER_SUBTLE: Color = Color(0.76, 0.74, 0.70, 1.0)
const ACCENT_GREEN: Color = Color("#4c9f50")
const ACCENT_CORAL: Color = Color("#ca3c25")

var _cursor: HostCursor = null
var _btn_map: Dictionary = {}


func _ready() -> void:
	if GameManager != null and GameManager.has_saved_party():
		_build_continue_prompt(GameManager.peek_saved_party())
	else:
		get_tree().change_scene_to_file.call_deferred(INITIAL_SCENE)


func _build_continue_prompt(summary: Dictionary) -> void:
	var bg: ColorRect = ColorRect.new()
	bg.color = PAPER_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(760, 0)
	card.add_theme_stylebox_override("panel", _make_box(CARD_BG, INK_DARK, 3, 22, 38, 32))
	center.add_child(card)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 18)
	card.add_child(vbox)

	var title: Label = Label.new()
	title.text = "SAVED PARTY FOUND!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", FONT_BOLD)
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", INK_DARK)
	vbox.add_child(title)

	var p_cnt: int = int(summary.get("player_count", 0))
	var f_cnt: int = int(summary.get("full_pod_count", 0))
	var r_cnt: int = int(summary.get("rounds_played", 0))
	var top_sc: int = int(summary.get("top_score", 0))

	var info_lbl: Label = Label.new()
	info_lbl.text = "%d player%s  ·  %d full pod%s  ·  %d round%s played  ·  Leader: %d pts" % [
		p_cnt,
		"" if p_cnt == 1 else "s",
		f_cnt,
		"" if f_cnt == 1 else "s",
		r_cnt,
		"" if r_cnt == 1 else "s",
		top_sc,
	]
	info_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_lbl.add_theme_font_size_override("font_size", 22)
	info_lbl.add_theme_color_override("font_color", INK_MUTED)
	vbox.add_child(info_lbl)

	_add_choice(vbox, "continue", "Continue Party ▶", "Restore all players, colors, hats, and scores", ACCENT_GREEN)
	_add_choice(vbox, "new_party", "Start New Party", "Clear saved party and open the Join Screen", ACCENT_CORAL)

	var hint: Label = Label.new()
	hint.text = "HOST: Mouse / Arrows / D-pad + Click / Enter / A"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 17)
	hint.add_theme_color_override("font_color", INK_MUTED)
	vbox.add_child(hint)

	_cursor = HostCursor.new()
	_cursor.name = "BootHostCursor"
	add_child(_cursor)
	_cursor.focus_changed.connect(_on_focus_changed)
	_cursor.confirm_pressed.connect(_on_confirm_pressed)

	_setup_cursor.call_deferred()


func _add_choice(parent: VBoxContainer, id: String, title_txt: String, sub_txt: String, border_col: Color) -> void:
	var st: StyleBoxFlat = _make_box(BTN_BG, border_col, 3, 16, 24, 16)
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", st)
	parent.add_child(panel)

	var pv: VBoxContainer = VBoxContainer.new()
	pv.add_theme_constant_override("separation", 4)
	panel.add_child(pv)

	var t: Label = Label.new()
	t.text = title_txt
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_override("font", FONT_BOLD)
	t.add_theme_font_size_override("font_size", 30)
	t.add_theme_color_override("font_color", INK_DARK)
	pv.add_child(t)

	var s: Label = Label.new()
	s.text = sub_txt
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.add_theme_font_size_override("font_size", 17)
	s.add_theme_color_override("font_color", INK_MUTED)
	pv.add_child(s)

	_btn_map[id] = {"panel": panel, "style": st}


func _setup_cursor() -> void:
	var targets: Array[HostCursor.Target] = [
		HostCursor.Target.new("continue", "boot_choice", (_btn_map["continue"] as Dictionary)["panel"] as Control, true, {}),
		HostCursor.Target.new("new_party", "boot_choice", (_btn_map["new_party"] as Dictionary)["panel"] as Control, true, {}),
	]
	_cursor.set_targets(targets, "continue")
	_cursor.focus_target("continue", true)
	_on_focus_changed(_cursor.get_current_target())


func _on_focus_changed(target: HostCursor.Target) -> void:
	var fid: String = target.id if target != null else ""
	for id_var: Variant in _btn_map.keys():
		var id: String = String(id_var)
		var st: StyleBoxFlat = (_btn_map[id] as Dictionary)["style"] as StyleBoxFlat
		st.bg_color = BTN_HOVER_BG if id == fid else BTN_BG


func _on_confirm_pressed(target: HostCursor.Target) -> void:
	if target == null:
		return
	if _cursor != null:
		_cursor.active = false
	if target.id == "continue":
		Sfx.play_winner_jingle()
		if not GameManager.continue_saved_party():
			var tree: SceneTree = get_tree()
			if tree != null:
				tree.change_scene_to_file(INITIAL_SCENE)
	elif target.id == "new_party":
		Sfx.play_degree(0, 4, 0.05)
		GameManager.start_new_party(true)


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
