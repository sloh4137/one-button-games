class_name DebugOverlay
extends CanvasLayer
## F3 Dev Debug Overlay (game-plan Section 3d / G3).
##
## Shows all 32 slots grouped into 8 pods:
##   - Pod UDP status dot (green = online, red = silent, grey = no UDP)
##   - Assigned pod hat and full-pod indicator (4/4 FULL vs N/4)
##   - Per-slot joined state, player color swatch, current scale note name
##     (updates live on F5 PER_PLAYER <-> PER_POD), bot marker, and active
##     input source(s) (KEY / UDP / BOT)
##   - Live identity-invariant verification status

const OVERLAY_BG: Color = Color(0.08, 0.09, 0.12, 0.90)
const CARD_BG: Color = Color(0.13, 0.15, 0.19, 0.95)
const SLOT_JOINED_BG: Color = Color(0.17, 0.19, 0.25, 0.98)
const SLOT_EMPTY_BG: Color = Color(0.10, 0.11, 0.14, 0.85)
const SLOT_PRESSED_BG: Color = Color(0.27, 0.36, 0.48, 1.0)
const BORDER_COLOR: Color = Color(0.32, 0.36, 0.44, 0.9)
const BORDER_FULL: Color = Color(0.35, 0.75, 0.42, 1.0)

const TEXT_BRIGHT: Color = Color(0.95, 0.96, 0.98, 1.0)
const TEXT_MUTED: Color = Color(0.62, 0.66, 0.74, 1.0)
const TEXT_DIM: Color = Color(0.40, 0.43, 0.50, 1.0)
const TEXT_ACCENT: Color = Color(0.55, 0.82, 1.0, 1.0)
const TEXT_OK: Color = Color(0.45, 0.86, 0.52, 1.0)
const TEXT_WARN: Color = Color(0.96, 0.42, 0.36, 1.0)

const DOT_ONLINE: Color = Color("#4c9f50")
const DOT_OFFLINE: Color = Color("#ca3c25")
const DOT_IDLE: Color = Color("#737882")


class SlotCell extends RefCounted:
	var panel: PanelContainer
	var style_empty: StyleBoxFlat
	var style_joined: StyleBoxFlat
	var style_pressed: StyleBoxFlat
	var swatch_style: StyleBoxFlat
	var swatch: Panel
	var header_label: Label
	var note_label: Label
	var source_label: Label


class PodRow extends RefCounted:
	var card_style: StyleBoxFlat
	var dot_style: StyleBoxFlat
	var hat_label: Label
	var full_label: Label


var _summary_label: Label = null
var _mode_label: Label = null
var _invariant_label: Label = null
var _slots: Array[SlotCell] = []
var _pods: Array[PodRow] = []
var _refresh_accum: float = 0.0


func _ready() -> void:
	layer = 100
	visible = false
	_build_ui()
	_connect_signals()
	refresh()


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_accum += delta
	if _refresh_accum >= 0.08:
		_refresh_accum = 0.0
		refresh()


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


func _connect_signals() -> void:
	ButtonHub.slot_pressed.connect(_on_any_change)
	ButtonHub.slot_released.connect(_on_any_change)
	ButtonHub.pod_status_updated.connect(_on_void_change)
	Players.player_joined.connect(_on_any_change)
	Players.player_left.connect(_on_any_change)
	Players.player_identity_changed.connect(_on_any_change)
	Players.pod_hat_changed.connect(_on_pod_hat_change)
	Players.full_pod_changed.connect(_on_full_pod_change)
	Players.bots_changed.connect(_on_any_change)
	Players.party_reset.connect(_on_void_change)
	Sfx.scale_changed.connect(_on_variant_change)
	Sfx.note_mode_changed.connect(_on_any_change)


func _on_any_change(_arg: int) -> void:
	if visible:
		refresh()


func _on_pod_hat_change(_pod_id: int, _hat_id: String) -> void:
	if visible:
		refresh()


func _on_full_pod_change(_pod_id: int, _is_full: bool) -> void:
	if visible:
		refresh()


func _on_variant_change(_arg: Variant) -> void:
	if visible:
		refresh()


func _on_void_change() -> void:
	if visible:
		refresh()


func _build_ui() -> void:
	var root: MarginContainer = MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_theme_constant_override("margin_left", 44)
	root.add_theme_constant_override("margin_right", 44)
	root.add_theme_constant_override("margin_top", 36)
	root.add_theme_constant_override("margin_bottom", 36)
	add_child(root)

	var frame: PanelContainer = PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override("panel", _make_box(OVERLAY_BG, BORDER_COLOR, 2, 14, 22, 18))
	root.add_child(frame)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 14)
	frame.add_child(vbox)

	# Header bar
	var header: HBoxContainer = HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 16)
	vbox.add_child(header)

	var title: Label = Label.new()
	title.text = "DEBUG OVERLAY [F3]"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", TEXT_ACCENT)
	header.add_child(title)

	_summary_label = Label.new()
	_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_label.add_theme_font_size_override("font_size", 18)
	_summary_label.add_theme_color_override("font_color", TEXT_BRIGHT)
	header.add_child(_summary_label)

	_mode_label = Label.new()
	_mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mode_label.add_theme_font_size_override("font_size", 19)
	_mode_label.add_theme_color_override("font_color", TEXT_ACCENT)
	header.add_child(_mode_label)

	# 8 pods grid (Left column: Pods 1-4, Right column: Pods 5-8)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	vbox.add_child(grid)

	_slots.resize(ButtonHub.MAX_SLOTS)
	_pods.resize(ButtonHub.MAX_PODS)

	var visual_order: Array[int] = [0, 4, 1, 5, 2, 6, 3, 7]
	for pod_idx: int in visual_order:
		grid.add_child(_build_pod_row(pod_idx))

	# Footer bar
	var footer: HBoxContainer = HBoxContainer.new()
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_constant_override("separation", 16)
	vbox.add_child(footer)

	var shortcuts: Label = Label.new()
	shortcuts.text = "F3: Toggle Overlay  |  F4: Cycle Bots (0/4/8/16/32)  |  Shift+F4: Reset Party  |  F5: Toggle Note Mode  |  F6: Cycle Scale"
	shortcuts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shortcuts.add_theme_font_size_override("font_size", 15)
	shortcuts.add_theme_color_override("font_color", TEXT_MUTED)
	footer.add_child(shortcuts)

	_invariant_label = Label.new()
	_invariant_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_invariant_label.add_theme_font_size_override("font_size", 16)
	_invariant_label.add_theme_color_override("font_color", TEXT_OK)
	footer.add_child(_invariant_label)


func _build_pod_row(pod_idx: int) -> Control:
	var pod_id: int = pod_idx + 1
	var base_slot: int = pod_idx * ButtonHub.SLOTS_PER_POD

	var pr: PodRow = PodRow.new()
	pr.card_style = _make_box(CARD_BG, BORDER_COLOR, 2, 10, 12, 10)

	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", pr.card_style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	var top: HBoxContainer = HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 10)
	vbox.add_child(top)

	var dot: Panel = Panel.new()
	dot.custom_minimum_size = Vector2(14, 14)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pr.dot_style = _make_box(DOT_IDLE, Color.BLACK, 1, 7, 0, 0)
	dot.add_theme_stylebox_override("panel", pr.dot_style)
	top.add_child(dot)

	var pod_lbl: Label = Label.new()
	pod_lbl.text = "Pod %d" % pod_id
	pod_lbl.add_theme_font_size_override("font_size", 18)
	pod_lbl.add_theme_color_override("font_color", TEXT_BRIGHT)
	top.add_child(pod_lbl)

	pr.hat_label = Label.new()
	pr.hat_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pr.hat_label.add_theme_font_size_override("font_size", 16)
	pr.hat_label.add_theme_color_override("font_color", TEXT_MUTED)
	top.add_child(pr.hat_label)

	pr.full_label = Label.new()
	pr.full_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pr.full_label.add_theme_font_size_override("font_size", 16)
	pr.full_label.add_theme_color_override("font_color", TEXT_MUTED)
	top.add_child(pr.full_label)

	_pods[pod_idx] = pr

	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	vbox.add_child(row)

	for bit: int in range(ButtonHub.SLOTS_PER_POD):
		var slot: int = base_slot + bit
		var cell: SlotCell = _build_slot_cell(slot)
		_slots[slot] = cell
		row.add_child(cell.panel)

	return card


func _build_slot_cell(slot: int) -> SlotCell:
	var cell: SlotCell = SlotCell.new()
	cell.style_empty = _make_box(SLOT_EMPTY_BG, Color(0.22, 0.25, 0.30, 0.8), 1, 8, 8, 6)
	cell.style_joined = _make_box(SLOT_JOINED_BG, BORDER_COLOR, 1, 8, 8, 6)
	cell.style_pressed = _make_box(SLOT_PRESSED_BG, TEXT_ACCENT, 2, 8, 8, 6)

	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", cell.style_empty)
	cell.panel = panel

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	var top: HBoxContainer = HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 6)
	vbox.add_child(top)

	cell.swatch = Panel.new()
	cell.swatch.custom_minimum_size = Vector2(14, 14)
	cell.swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cell.swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.swatch_style = _make_box(Color.TRANSPARENT, Color(1, 1, 1, 0.35), 1, 4, 0, 0)
	cell.swatch.add_theme_stylebox_override("panel", cell.swatch_style)
	top.add_child(cell.swatch)

	cell.header_label = Label.new()
	cell.header_label.text = "#%d [%s]" % [slot + 1, ButtonHub.get_key_label(slot)]
	cell.header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.header_label.add_theme_font_size_override("font_size", 14)
	cell.header_label.add_theme_color_override("font_color", TEXT_DIM)
	top.add_child(cell.header_label)

	cell.note_label = Label.new()
	cell.note_label.text = "—"
	cell.note_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.note_label.add_theme_font_size_override("font_size", 20)
	cell.note_label.add_theme_color_override("font_color", TEXT_DIM)
	vbox.add_child(cell.note_label)

	cell.source_label = Label.new()
	cell.source_label.text = "empty"
	cell.source_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.source_label.add_theme_font_size_override("font_size", 12)
	cell.source_label.add_theme_color_override("font_color", TEXT_DIM)
	vbox.add_child(cell.source_label)

	return cell


func refresh() -> void:
	if _summary_label == null:
		return

	var joined_count: int = Players.get_joined_count()
	var full_count: int = Players.get_full_pods().size()
	var bot_count: int = Players.get_bot_count()
	var rx_str: String = "Rx: OK" if ButtonHub.is_receiver_ok() else ("Bridge: active" if ButtonHub.is_bridge_active() else "UDP idle")
	_summary_label.text = "Joined: %d/32   ·   Full Pods: %d/8   ·   Bots: %d   ·   %s" % [joined_count, full_count, bot_count, rx_str]

	var mode_str: String = "PER_PLAYER" if Sfx.note_mode == MusicScale.NoteMode.PER_PLAYER else "PER_POD"
	_mode_label.text = "%s  ·  %s" % [mode_str, Sfx.current_scale.display_name()]

	var errors: Array[String] = Players.validate_identity_invariants()
	if errors.is_empty():
		_invariant_label.text = "Identity rules: OK"
		_invariant_label.add_theme_color_override("font_color", TEXT_OK)
	else:
		_invariant_label.text = "RULE ERROR: %s" % errors[0]
		_invariant_label.add_theme_color_override("font_color", TEXT_WARN)

	# Update 8 pod headers
	for pod_idx: int in range(ButtonHub.MAX_PODS):
		var pod_id: int = pod_idx + 1
		var pr: PodRow = _pods[pod_idx]
		var info: Dictionary = ButtonHub.get_pod_info(pod_id)
		if not bool(info["seen"]):
			pr.dot_style.bg_color = DOT_IDLE
		elif bool(info["online"]):
			pr.dot_style.bg_color = DOT_ONLINE
		else:
			pr.dot_style.bg_color = DOT_OFFLINE

		var hat_id: String = Players.get_pod_hat(pod_id)
		pr.hat_label.text = "Hat: %s" % (Players.get_hat_display_name(hat_id) if hat_id != "" else "—")

		var count: int = Players.get_pod_joined_count(pod_id)
		var is_full: bool = Players.is_pod_full(pod_id)
		if is_full:
			pr.full_label.text = "FULL (4/4)"
			pr.full_label.add_theme_color_override("font_color", TEXT_OK)
			pr.card_style.border_color = BORDER_FULL
		elif count > 0:
			pr.full_label.text = "%d/4" % count
			pr.full_label.add_theme_color_override("font_color", TEXT_BRIGHT)
			pr.card_style.border_color = BORDER_COLOR
		else:
			pr.full_label.text = "0/4"
			pr.full_label.add_theme_color_override("font_color", TEXT_DIM)
			pr.card_style.border_color = BORDER_COLOR

	# Update 32 slot cells
	for slot: int in range(ButtonHub.MAX_SLOTS):
		var cell: SlotCell = _slots[slot]
		var p: Player = Players.get_player(slot)
		var held: bool = ButtonHub.is_held(slot)
		var src_str: String = _format_sources(slot)

		if p != null:
			cell.panel.add_theme_stylebox_override("panel", cell.style_pressed if held else cell.style_joined)
			cell.swatch.visible = true
			cell.swatch_style.bg_color = p.color
			var bot_tag: String = " BOT" if p.is_bot else ""
			cell.header_label.text = "#%d%s" % [p.number, bot_tag]
			cell.header_label.add_theme_color_override("font_color", TEXT_BRIGHT)
			cell.note_label.text = Players.get_player_note_name(slot)
			cell.note_label.add_theme_color_override("font_color", TEXT_ACCENT if held else TEXT_BRIGHT)
			cell.source_label.text = src_str if held else p.color_id.replace("_", " ")
			cell.source_label.add_theme_color_override("font_color", TEXT_OK if held else TEXT_MUTED)
		else:
			cell.panel.add_theme_stylebox_override("panel", cell.style_pressed if held else cell.style_empty)
			cell.swatch.visible = false
			cell.header_label.text = "#%d [%s]" % [slot + 1, ButtonHub.get_key_label(slot)]
			cell.header_label.add_theme_color_override("font_color", TEXT_DIM)
			cell.note_label.text = "—"
			cell.note_label.add_theme_color_override("font_color", TEXT_DIM)
			cell.source_label.text = src_str if held else "not joined"
			cell.source_label.add_theme_color_override("font_color", TEXT_OK if held else TEXT_DIM)


func _format_sources(slot: int) -> String:
	var sources: Array[StringName] = ButtonHub.active_sources(slot)
	if sources.is_empty():
		return ""
	var tags: PackedStringArray = PackedStringArray()
	for src: StringName in sources:
		if src == ButtonHub.SOURCE_UDP:
			tags.append("UDP")
		elif src == ButtonHub.SOURCE_KEYBOARD:
			tags.append("KEY")
		elif src == ButtonHub.SOURCE_BOT:
			tags.append("BOT")
	return "+".join(tags)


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
