extends Control
## G2 Button Tester & M7/M10 hardware verification screen.
##
## Shows 32 player button tiles grouped into 8 pods (with live UDP status dots,
## source badges, and musical note labels) alongside a completely separate
## Host Controller panel (arrows, Enter, Backspace, and Bluetooth gamepad).

const PAPER_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const CARD_BG: Color = Color(0.992, 0.988, 0.976, 1.0)
const TILE_IDLE_BG: Color = Color(0.965, 0.957, 0.937, 1.0)
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const INK_MUTED: Color = Color(0.42, 0.43, 0.47, 1.0)
const BORDER_SUBTLE: Color = Color(0.78, 0.76, 0.72, 1.0)

const DOT_ONLINE: Color = Color("#4c9f50")
const DOT_OFFLINE: Color = Color("#ca3c25")
const DOT_IDLE: Color = Color("#a4a5ae")

const HOST_ACTIVE_COLOR: Color = Color("#4d7298")
const HOST_WARN_COLOR: Color = Color("#ca3c25")

## Accent color per pod (drawn from game/art/palette.html).
const POD_COLORS: Array[Color] = [
	Color("#ca3c25"),  # Pod 1: Burnt Tangerine
	Color("#e6aa68"),  # Pod 2: Light Caramel
	Color("#7fb069"),  # Pod 3: Sage Green
	Color("#4d7298"),  # Pod 4: Rich Cerulean
	Color("#442b48"),  # Pod 5: Rich Grape
	Color("#2a5831"),  # Pod 6: Hunter Green
	Color("#7d451b"),  # Pod 7: Saddle Brown
	Color("#5e0b15"),  # Pod 8: Night Bordeaux
]

const HOST_ACTION_DEFS: Array[Dictionary] = [
	{"action": &"host_up", "label": "UP", "hint": "Up / D-Up / L-Stick"},
	{"action": &"host_left", "label": "LEFT", "hint": "Left / D-Left"},
	{"action": &"host_down", "label": "DOWN", "hint": "Down / D-Down"},
	{"action": &"host_right", "label": "RIGHT", "hint": "Right / D-Right"},
	{"action": &"host_confirm", "label": "CONFIRM", "hint": "Enter / A"},
	{"action": &"host_back", "label": "BACK", "hint": "Backspace / B"},
	{"action": &"host_practice", "label": "PRACTICE", "hint": "P / X"},
]

const SCALE_CYCLE: Array[Dictionary] = [
	{"id": "major", "root": 0},             # C Major
	{"id": "natural_minor", "root": 0},     # C Natural Minor
	{"id": "major_pentatonic", "root": 0},  # C Major Pentatonic
	{"id": "minor_pentatonic", "root": 2},  # D Minor Pentatonic
	{"id": "blues", "root": 0},             # C Blues
	{"id": "mixolydian", "root": 7},        # G Mixolydian
	{"id": "whole_tone", "root": 0},        # C Whole Tone
]

class TileWidgets extends RefCounted:
	var panel: PanelContainer
	var style_idle: StyleBoxFlat
	var style_active: StyleBoxFlat
	var num_label: Label
	var key_label: Label
	var note_label: Label
	var source_label: Label
	var active_text_color: Color

class PodWidgets extends RefCounted:
	var dot_style: StyleBoxFlat
	var telemetry_label: Label

class HostButtonWidgets extends RefCounted:
	var panel: PanelContainer
	var style_idle: StyleBoxFlat
	var style_active: StyleBoxFlat
	var title_label: Label
	var hint_label: Label

var _tiles: Array[TileWidgets] = []
var _pods: Array[PodWidgets] = []
var _host_buttons: Dictionary = {}  # StringName action -> HostButtonWidgets

var _udp_status_label: Label = null
var _scale_status_label: Label = null
var _mode_status_label: Label = null
var _voices_label: Label = null

var _gamepad_dot_style: StyleBoxFlat = null
var _gamepad_status_label: Label = null
var _gamepad_warn_label: Label = null
var _host_log_label: Label = null

var _scale_cycle_idx: int = 0
var _status_refresh_accum: float = 0.0


func _ready() -> void:
	_build_ui()
	_connect_signals()
	_refresh_all_tiles()
	_refresh_pod_statuses()
	_refresh_header_status()
	_refresh_gamepad_panel()


func _exit_tree() -> void:
	_disconnect_signals()
	for slot: int in range(ButtonHub.MAX_SLOTS):
		Sfx.note_off(slot)


func _process(delta: float) -> void:
	_refresh_host_indicators()
	_update_held_timers()

	_status_refresh_accum += delta
	if _status_refresh_accum >= 0.1:
		_status_refresh_accum = 0.0
		_refresh_pod_statuses()
		_refresh_header_status()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if not key_event.pressed or key_event.is_echo():
			return
		match key_event.physical_keycode:
			KEY_F6:
				_scale_cycle_idx = (_scale_cycle_idx + 1) % SCALE_CYCLE.size()
				var entry: Dictionary = SCALE_CYCLE[_scale_cycle_idx]
				Sfx.set_scale_preset(String(entry["id"]), int(entry["root"]))
			KEY_F7:
				Sfx.play_winner_jingle()
			KEY_F2:
				get_viewport().set_input_as_handled()
				get_tree().change_scene_to_file("res://scenes/art_test/art_test.tscn")
			KEY_SPACE:
				_set_host_log("Space ignored (locked out of ui_accept / host)")
			KEY_ESCAPE:
				_set_host_log("Escape ignored (locked out of ui_cancel / host)")

	if event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event as InputEventJoypadButton
		if jb.pressed:
			var jname: String = Input.get_joy_name(jb.device)
			_set_host_log("Joy %d (%s): raw btn %d" % [jb.device, jname, int(jb.button_index)])

	for def: Dictionary in HOST_ACTION_DEFS:
		var action: StringName = def["action"] as StringName
		if event.is_action_pressed(action, false):
			_set_host_log("Host action: %s (%s)" % [String(action), String(def["hint"])])


func _connect_signals() -> void:
	ButtonHub.slot_pressed.connect(_on_slot_pressed)
	ButtonHub.slot_released.connect(_on_slot_released)
	ButtonHub.pod_status_updated.connect(_refresh_pod_statuses)
	ButtonHub.host_gamepad_changed.connect(_on_host_gamepad_changed)
	ButtonHub.host_gamepad_disconnected.connect(_on_host_gamepad_disconnected)
	Sfx.note_mode_changed.connect(_on_audio_settings_changed)
	Sfx.scale_changed.connect(_on_scale_changed)
	Players.player_joined.connect(_on_roster_changed)
	Players.player_left.connect(_on_roster_changed)
	Players.party_reset.connect(_refresh_all_tile_notes)


func _disconnect_signals() -> void:
	if ButtonHub != null:
		if ButtonHub.slot_pressed.is_connected(_on_slot_pressed):
			ButtonHub.slot_pressed.disconnect(_on_slot_pressed)
		if ButtonHub.slot_released.is_connected(_on_slot_released):
			ButtonHub.slot_released.disconnect(_on_slot_released)
		if ButtonHub.pod_status_updated.is_connected(_refresh_pod_statuses):
			ButtonHub.pod_status_updated.disconnect(_refresh_pod_statuses)
		if ButtonHub.host_gamepad_changed.is_connected(_on_host_gamepad_changed):
			ButtonHub.host_gamepad_changed.disconnect(_on_host_gamepad_changed)
		if ButtonHub.host_gamepad_disconnected.is_connected(_on_host_gamepad_disconnected):
			ButtonHub.host_gamepad_disconnected.disconnect(_on_host_gamepad_disconnected)
	if Sfx != null:
		if Sfx.note_mode_changed.is_connected(_on_audio_settings_changed):
			Sfx.note_mode_changed.disconnect(_on_audio_settings_changed)
		if Sfx.scale_changed.is_connected(_on_scale_changed):
			Sfx.scale_changed.disconnect(_on_scale_changed)
	if Players != null:
		if Players.player_joined.is_connected(_on_roster_changed):
			Players.player_joined.disconnect(_on_roster_changed)
		if Players.player_left.is_connected(_on_roster_changed):
			Players.player_left.disconnect(_on_roster_changed)
		if Players.party_reset.is_connected(_refresh_all_tile_notes):
			Players.party_reset.disconnect(_refresh_all_tile_notes)


func _on_audio_settings_changed(_mode: int) -> void:
	_refresh_all_tile_notes()
	_refresh_header_status()


func _on_scale_changed(_scale: MusicScale) -> void:
	_refresh_all_tile_notes()
	_refresh_header_status()


func _on_roster_changed(_pid: int) -> void:
	_refresh_all_tile_notes()


func _on_slot_pressed(slot: int) -> void:
	Sfx.note_on(slot)
	_refresh_tile(slot)


func _on_slot_released(slot: int) -> void:
	Sfx.note_off(slot)
	_refresh_tile(slot)


func _on_host_gamepad_changed(connected: bool, device_name: String) -> void:
	if not is_inside_tree():
		return
	_refresh_gamepad_panel()
	if connected:
		if is_instance_valid(_gamepad_warn_label):
			_gamepad_warn_label.visible = false
		_set_host_log("Gamepad connected: %s" % device_name)


func _on_host_gamepad_disconnected(device_name: String) -> void:
	if not is_inside_tree():
		return
	_refresh_gamepad_panel()
	if is_instance_valid(_gamepad_warn_label):
		_gamepad_warn_label.text = "Host controller disconnected (%s) — keyboard host still active." % device_name
		_gamepad_warn_label.visible = true
	_set_host_log("Gamepad disconnected: %s" % device_name)


func _build_ui() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.color = PAPER_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 26)
	add_child(margin)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 18)
	margin.add_child(root_vbox)

	root_vbox.add_child(_build_header())

	var body_hbox: HBoxContainer = HBoxContainer.new()
	body_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_hbox.add_theme_constant_override("separation", 24)
	root_vbox.add_child(body_hbox)

	body_hbox.add_child(_build_pods_grid())
	body_hbox.add_child(_build_host_panel())


func _build_header() -> Control:
	var bar: PanelContainer = PanelContainer.new()
	bar.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 12, 18, 12))

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 20)
	bar.add_child(hbox)

	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vbox.add_theme_constant_override("separation", 4)
	hbox.add_child(left_vbox)

	var title: Label = Label.new()
	title.text = "G2 Button Tester — 32 Player Slots + Host Controller"
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", INK_DARK)
	left_vbox.add_child(title)

	_udp_status_label = Label.new()
	_udp_status_label.add_theme_font_size_override("font_size", 18)
	_udp_status_label.add_theme_color_override("font_color", INK_MUTED)
	left_vbox.add_child(_udp_status_label)

	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	right_vbox.add_theme_constant_override("separation", 4)
	hbox.add_child(right_vbox)

	var pills_hbox: HBoxContainer = HBoxContainer.new()
	pills_hbox.alignment = BoxContainer.ALIGNMENT_END
	pills_hbox.add_theme_constant_override("separation", 16)
	right_vbox.add_child(pills_hbox)

	_scale_status_label = Label.new()
	_scale_status_label.add_theme_font_size_override("font_size", 20)
	_scale_status_label.add_theme_color_override("font_color", INK_DARK)
	pills_hbox.add_child(_scale_status_label)

	_mode_status_label = Label.new()
	_mode_status_label.add_theme_font_size_override("font_size", 20)
	_mode_status_label.add_theme_color_override("font_color", HOST_ACTIVE_COLOR)
	pills_hbox.add_child(_mode_status_label)

	_voices_label = Label.new()
	_voices_label.add_theme_font_size_override("font_size", 18)
	_voices_label.add_theme_color_override("font_color", INK_MUTED)
	pills_hbox.add_child(_voices_label)

	var shortcuts: Label = Label.new()
	shortcuts.text = "F1: Join Screen  |  F2: Art Test  |  F3: Debug  |  F4: Bots  |  F5: Note Mode  |  F6: Scale  |  F7: Jingle  |  F11: Fullscreen"
	shortcuts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	shortcuts.add_theme_font_size_override("font_size", 16)
	shortcuts.add_theme_color_override("font_color", INK_MUTED)
	right_vbox.add_child(shortcuts)

	return bar


func _build_pods_grid() -> Control:
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.size_flags_stretch_ratio = 2.65
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 16)

	_tiles.resize(ButtonHub.MAX_SLOTS)
	_pods.resize(ButtonHub.MAX_PODS)

	# Order pods as two columns: Left = Pods 1-4, Right = Pods 5-8 (matches Join Screen 3f).
	var visual_order: Array[int] = [0, 4, 1, 5, 2, 6, 3, 7]
	for pod_idx: int in visual_order:
		grid.add_child(_build_pod_card(pod_idx))

	return grid


func _build_pod_card(pod_idx: int) -> Control:
	var pod_id: int = pod_idx + 1
	var accent: Color = POD_COLORS[pod_idx % POD_COLORS.size()]
	var base_slot: int = pod_idx * ButtonHub.SLOTS_PER_POD

	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 12, 14, 12))

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	card.add_child(vbox)

	# Pod header row with status dot + name + telemetry
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	vbox.add_child(header)

	var dot_panel: Panel = Panel.new()
	dot_panel.custom_minimum_size = Vector2(16, 16)
	dot_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dot_style: StyleBoxFlat = _make_box(DOT_IDLE, INK_DARK, 1, 8, 0, 0)
	dot_panel.add_theme_stylebox_override("panel", dot_style)
	header.add_child(dot_panel)

	var pod_title: Label = Label.new()
	pod_title.text = "Pod %d" % pod_id
	pod_title.add_theme_font_size_override("font_size", 22)
	pod_title.add_theme_color_override("font_color", accent)
	header.add_child(pod_title)

	var slot_range: Label = Label.new()
	slot_range.text = "(Slots %d–%d)" % [base_slot, base_slot + 3]
	slot_range.add_theme_font_size_override("font_size", 16)
	slot_range.add_theme_color_override("font_color", INK_MUTED)
	slot_range.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(slot_range)

	var telemetry: Label = Label.new()
	telemetry.text = "No UDP"
	telemetry.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	telemetry.add_theme_font_size_override("font_size", 15)
	telemetry.add_theme_color_override("font_color", INK_MUTED)
	header.add_child(telemetry)

	var pod_widgets: PodWidgets = PodWidgets.new()
	pod_widgets.dot_style = dot_style
	pod_widgets.telemetry_label = telemetry
	_pods[pod_idx] = pod_widgets

	# 4 button tiles for this pod
	var tiles_hbox: HBoxContainer = HBoxContainer.new()
	tiles_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tiles_hbox.add_theme_constant_override("separation", 10)
	vbox.add_child(tiles_hbox)

	var text_on_accent: Color = Color.WHITE if accent.get_luminance() < 0.52 else INK_DARK

	for bit: int in range(ButtonHub.SLOTS_PER_POD):
		var slot: int = base_slot + bit
		var tile: TileWidgets = _build_slot_tile(slot, accent, text_on_accent)
		_tiles[slot] = tile
		tiles_hbox.add_child(tile.panel)

	return card


func _build_slot_tile(slot: int, accent: Color, active_text_color: Color) -> TileWidgets:
	var tw: TileWidgets = TileWidgets.new()
	tw.active_text_color = active_text_color
	tw.style_idle = _make_box(TILE_IDLE_BG, BORDER_SUBTLE, 2, 10, 8, 8)
	tw.style_active = _make_box(accent, INK_DARK, 3, 10, 8, 8)

	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", tw.style_idle)
	tw.panel = panel

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	var top_row: HBoxContainer = HBoxContainer.new()
	vbox.add_child(top_row)

	var num_lbl: Label = Label.new()
	num_lbl.text = "#%d" % (slot + 1)
	num_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	num_lbl.add_theme_font_size_override("font_size", 22)
	num_lbl.add_theme_color_override("font_color", INK_DARK)
	top_row.add_child(num_lbl)
	tw.num_label = num_lbl

	var key_lbl: Label = Label.new()
	key_lbl.text = "[%s]" % ButtonHub.get_key_label(slot)
	key_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	key_lbl.add_theme_font_size_override("font_size", 18)
	key_lbl.add_theme_color_override("font_color", INK_MUTED)
	top_row.add_child(key_lbl)
	tw.key_label = key_lbl

	var note_lbl: Label = Label.new()
	note_lbl.text = Sfx.get_slot_note_name(slot)
	note_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note_lbl.add_theme_font_size_override("font_size", 26)
	note_lbl.add_theme_color_override("font_color", INK_DARK)
	vbox.add_child(note_lbl)
	tw.note_label = note_lbl

	var src_lbl: Label = Label.new()
	src_lbl.text = " "
	src_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	src_lbl.add_theme_font_size_override("font_size", 14)
	src_lbl.add_theme_color_override("font_color", INK_MUTED)
	vbox.add_child(src_lbl)
	tw.source_label = src_lbl

	return tw


func _build_host_panel() -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.size_flags_stretch_ratio = 1.0
	card.add_theme_stylebox_override("panel", _make_box(CARD_BG, HOST_ACTIVE_COLOR, 3, 14, 20, 18))

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	card.add_child(vbox)

	var title: Label = Label.new()
	title.text = "HOST CONTROLLER"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", HOST_ACTIVE_COLOR)
	vbox.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "Arrows / Enter / Backspace or any Bluetooth gamepad.\nNever mixes with the 32 player slots."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", INK_MUTED)
	vbox.add_child(subtitle)

	# Gamepad status box
	var gp_box: PanelContainer = PanelContainer.new()
	gp_box.add_theme_stylebox_override("panel", _make_box(TILE_IDLE_BG, BORDER_SUBTLE, 2, 10, 12, 10))
	vbox.add_child(gp_box)

	var gp_vbox: VBoxContainer = VBoxContainer.new()
	gp_vbox.add_theme_constant_override("separation", 6)
	gp_box.add_child(gp_vbox)

	var gp_row: HBoxContainer = HBoxContainer.new()
	gp_row.add_theme_constant_override("separation", 10)
	gp_vbox.add_child(gp_row)

	var gp_dot: Panel = Panel.new()
	gp_dot.custom_minimum_size = Vector2(14, 14)
	gp_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_gamepad_dot_style = _make_box(DOT_IDLE, INK_DARK, 1, 7, 0, 0)
	gp_dot.add_theme_stylebox_override("panel", _gamepad_dot_style)
	gp_row.add_child(gp_dot)

	_gamepad_status_label = Label.new()
	_gamepad_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gamepad_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gamepad_status_label.add_theme_font_size_override("font_size", 16)
	_gamepad_status_label.add_theme_color_override("font_color", INK_DARK)
	gp_row.add_child(_gamepad_status_label)

	_gamepad_warn_label = Label.new()
	_gamepad_warn_label.visible = false
	_gamepad_warn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gamepad_warn_label.add_theme_font_size_override("font_size", 14)
	_gamepad_warn_label.add_theme_color_override("font_color", HOST_WARN_COLOR)
	gp_vbox.add_child(_gamepad_warn_label)

	# D-Pad / Arrows cross layout (3x2 grid)
	var dpad_grid: GridContainer = GridContainer.new()
	dpad_grid.columns = 3
	dpad_grid.add_theme_constant_override("h_separation", 10)
	dpad_grid.add_theme_constant_override("v_separation", 10)
	vbox.add_child(dpad_grid)

	dpad_grid.add_child(Control.new())
	dpad_grid.add_child(_build_host_button(&"host_up", "▲ UP", "Arrow / D-Pad"))
	dpad_grid.add_child(Control.new())
	dpad_grid.add_child(_build_host_button(&"host_left", "◀ LEFT", "Arrow / D-Pad"))
	dpad_grid.add_child(_build_host_button(&"host_down", "▼ DOWN", "Arrow / D-Pad"))
	dpad_grid.add_child(_build_host_button(&"host_right", "▶ RIGHT", "Arrow / D-Pad"))

	# Confirm & Back action pills
	var actions_vbox: VBoxContainer = VBoxContainer.new()
	actions_vbox.add_theme_constant_override("separation", 12)
	vbox.add_child(actions_vbox)

	actions_vbox.add_child(_build_host_button(&"host_confirm", "CONFIRM", "Enter / Keypad Enter / Gamepad A"))
	actions_vbox.add_child(_build_host_button(&"host_back", "BACK / PAUSE", "Backspace / Gamepad B"))
	actions_vbox.add_child(_build_host_button(&"host_practice", "PRACTICE (30s)", "P / Gamepad X"))

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)

	# Guard check / Last host event readout
	var log_box: PanelContainer = PanelContainer.new()
	log_box.add_theme_stylebox_override("panel", _make_box(TILE_IDLE_BG, BORDER_SUBTLE, 2, 10, 12, 10))
	vbox.add_child(log_box)

	var log_vbox: VBoxContainer = VBoxContainer.new()
	log_vbox.add_theme_constant_override("separation", 4)
	log_box.add_child(log_vbox)

	var guard_lbl: Label = Label.new()
	guard_lbl.text = "ui_* locked to host only (Space & Escape blocked)"
	guard_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guard_lbl.add_theme_font_size_override("font_size", 14)
	guard_lbl.add_theme_color_override("font_color", INK_MUTED)
	log_vbox.add_child(guard_lbl)

	_host_log_label = Label.new()
	_host_log_label.text = "Waiting for host input..."
	_host_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_host_log_label.add_theme_font_size_override("font_size", 16)
	_host_log_label.add_theme_color_override("font_color", INK_DARK)
	log_vbox.add_child(_host_log_label)

	return card


func _build_host_button(action: StringName, title_text: String, hint_text: String) -> Control:
	var hb: HostButtonWidgets = HostButtonWidgets.new()
	hb.style_idle = _make_box(TILE_IDLE_BG, BORDER_SUBTLE, 2, 10, 10, 14)
	hb.style_active = _make_box(HOST_ACTIVE_COLOR, INK_DARK, 3, 10, 10, 14)

	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(0, 76)
	panel.add_theme_stylebox_override("panel", hb.style_idle)
	hb.panel = panel

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	var title_lbl: Label = Label.new()
	title_lbl.text = title_text
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", INK_DARK)
	vbox.add_child(title_lbl)
	hb.title_label = title_lbl

	var hint_lbl: Label = Label.new()
	hint_lbl.text = hint_text
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.add_theme_font_size_override("font_size", 13)
	hint_lbl.add_theme_color_override("font_color", INK_MUTED)
	vbox.add_child(hint_lbl)
	hb.hint_label = hint_lbl

	_host_buttons[action] = hb
	return panel


func _refresh_all_tiles() -> void:
	for slot: int in range(ButtonHub.MAX_SLOTS):
		_refresh_tile(slot)


func _refresh_all_tile_notes() -> void:
	for slot: int in range(ButtonHub.MAX_SLOTS):
		var tw: TileWidgets = _tiles[slot]
		if tw != null:
			tw.note_label.text = Sfx.get_slot_note_name(slot)


func _refresh_tile(slot: int) -> void:
	var tw: TileWidgets = _tiles[slot]
	if tw == null:
		return
	var held: bool = ButtonHub.is_held(slot)
	if held:
		tw.panel.add_theme_stylebox_override("panel", tw.style_active)
		tw.num_label.add_theme_color_override("font_color", tw.active_text_color)
		tw.key_label.add_theme_color_override("font_color", tw.active_text_color)
		tw.note_label.add_theme_color_override("font_color", tw.active_text_color)
		tw.source_label.add_theme_color_override("font_color", tw.active_text_color)
		tw.source_label.text = _format_sources(slot)
	else:
		tw.panel.add_theme_stylebox_override("panel", tw.style_idle)
		tw.num_label.add_theme_color_override("font_color", INK_DARK)
		tw.key_label.add_theme_color_override("font_color", INK_MUTED)
		tw.note_label.add_theme_color_override("font_color", INK_DARK)
		tw.source_label.add_theme_color_override("font_color", INK_MUTED)
		tw.source_label.text = " "


func _update_held_timers() -> void:
	for slot: int in range(ButtonHub.MAX_SLOTS):
		if ButtonHub.is_held(slot):
			var tw: TileWidgets = _tiles[slot]
			if tw != null:
				tw.source_label.text = _format_sources(slot)


func _format_sources(slot: int) -> String:
	var sources: Array[StringName] = ButtonHub.active_sources(slot)
	var tags: PackedStringArray = PackedStringArray()
	for src: StringName in sources:
		if src == ButtonHub.SOURCE_UDP:
			tags.append("UDP")
		elif src == ButtonHub.SOURCE_KEYBOARD:
			tags.append("KEY")
		elif src == ButtonHub.SOURCE_BOT:
			tags.append("BOT")
	var held_s: float = ButtonHub.held_time(slot)
	return "%s  %.2fs" % ["+".join(tags), held_s]


func _refresh_pod_statuses() -> void:
	for pod_idx: int in range(ButtonHub.MAX_PODS):
		var pw: PodWidgets = _pods[pod_idx]
		if pw == null:
			continue
		var info: Dictionary = ButtonHub.get_pod_info(pod_idx + 1)
		var seen: bool = bool(info["seen"])
		var online: bool = bool(info["online"])
		var age_ms: int = int(info["age_ms"])
		var loss: float = float(info["loss"])

		if not seen:
			pw.dot_style.bg_color = DOT_IDLE
			pw.telemetry_label.text = "No UDP"
			pw.telemetry_label.add_theme_color_override("font_color", INK_MUTED)
		elif online:
			pw.dot_style.bg_color = DOT_ONLINE
			pw.telemetry_label.text = "%d ms · %.1f%% loss" % [maxi(0, age_ms), loss * 100.0]
			pw.telemetry_label.add_theme_color_override("font_color", DOT_ONLINE)
		else:
			pw.dot_style.bg_color = DOT_OFFLINE
			pw.telemetry_label.text = "SILENT (%d ms)" % maxi(0, age_ms)
			pw.telemetry_label.add_theme_color_override("font_color", DOT_OFFLINE)


func _refresh_header_status() -> void:
	if _udp_status_label == null:
		return
	var udp_text: String = (
		"UDP %s:%d listening" % [ButtonHub.UDP_HOST, ButtonHub.UDP_PORT]
		if ButtonHub.udp_bound
		else "UDP bind failed (err %d)" % ButtonHub.udp_bind_error
	)
	var bridge_text: String = "Bridge: active" if ButtonHub.is_bridge_active() else "Bridge: waiting (run bridge.py --fake 8)"
	var rx_text: String = "Receiver: OK" if ButtonHub.is_receiver_ok() else "Receiver: —"
	_udp_status_label.text = "%s   ·   %s   ·   %s" % [udp_text, bridge_text, rx_text]

	_scale_status_label.text = "Scale: %s" % Sfx.current_scale.display_name()
	var mode_str: String = "PER_PLAYER" if Sfx.note_mode == MusicScale.NoteMode.PER_PLAYER else "PER_POD"
	_mode_status_label.text = "Mode: %s" % mode_str
	_voices_label.text = "Voices: %d/%d" % [Sfx.active_voice_count(), Sfx.MAX_VOICES]


func _refresh_gamepad_panel() -> void:
	if not is_instance_valid(_gamepad_status_label):
		return
	var pads: Array[Dictionary] = ButtonHub.get_host_gamepads()
	if pads.is_empty():
		_gamepad_dot_style.bg_color = DOT_IDLE
		_gamepad_status_label.text = "No gamepad connected\n(Keyboard arrows / Enter / Backspace active)"
	else:
		_gamepad_dot_style.bg_color = DOT_ONLINE
		var names: PackedStringArray = PackedStringArray()
		for p: Dictionary in pads:
			names.append("%s [%s]" % [String(p["name"]), String(p.get("layout", "auto"))])
		_gamepad_status_label.text = "Gamepad (%s):\n%s" % [ButtonHub.get_gamepad_layout_label(), ", ".join(names)]


func _refresh_host_indicators() -> void:
	for action_var: Variant in _host_buttons.keys():
		var action: StringName = action_var as StringName
		var hb: HostButtonWidgets = _host_buttons[action] as HostButtonWidgets
		var pressed: bool = Input.is_action_pressed(action)
		if pressed:
			hb.panel.add_theme_stylebox_override("panel", hb.style_active)
			hb.title_label.add_theme_color_override("font_color", Color.WHITE)
			hb.hint_label.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0, 1.0))
		else:
			hb.panel.add_theme_stylebox_override("panel", hb.style_idle)
			hb.title_label.add_theme_color_override("font_color", INK_DARK)
			hb.hint_label.add_theme_color_override("font_color", INK_MUTED)


func _set_host_log(text: String) -> void:
	if _host_log_label != null:
		_host_log_label.text = text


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
