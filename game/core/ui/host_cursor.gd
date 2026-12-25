class_name HostCursor
extends Control
## Reusable host-controller cursor for menus and the Join Screen.
##
## Drives spatial navigation from the locked-down host_* actions (keyboard arrows,
## Enter, Backspace, or Bluetooth gamepad D-pad / left stick / A / B) as well as
## mouse hover, click, drag-and-drop, and right-click back.
## Supports both:
##   1. Tap Confirm (or Click) to pick up -> move -> Tap Confirm (or Click) to drop (or Back / Right-Click to cancel)
##   2. Hold Confirm (or Left-Mouse) to pick up -> move while holding -> Release to drop

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")

const COLOR_HOVER: Color = Color("#4d7298")       # Rich Cerulean
const COLOR_CARRYING: Color = Color("#ca3c25")    # Burnt Tangerine
const COLOR_VALID_DROP: Color = Color("#4c9f50")  # Bright Green
const COLOR_BADGE_BG: Color = Color(0.992, 0.988, 0.976, 0.98)
const COLOR_INK: Color = Color(0.12, 0.12, 0.16, 1.0)

const REPEAT_INITIAL_DELAY: float = 0.30
const REPEAT_INTERVAL: float = 0.11
const LERP_SPEED: float = 24.0
const CARRY_CHAR_SCALE: float = 0.56
const CARRY_CHAR_GRAB_Y: float = 160.0


class Target extends RefCounted:
	var id: String = ""
	var kind: String = ""
	var control: Control = null
	var focusable: bool = true
	var meta: Dictionary = {}

	func _init(
		p_id: String = "",
		p_kind: String = "",
		p_control: Control = null,
		p_focusable: bool = true,
		p_meta: Dictionary = {},
	) -> void:
		id = p_id
		kind = p_kind
		control = p_control
		focusable = p_focusable
		meta = p_meta


signal focus_changed(target: Target)
signal confirm_pressed(target: Target)
signal confirm_released(target: Target, moved_while_held: bool)
signal back_pressed(target: Target)
signal practice_pressed(target: Target)
signal outside_clicked(global_pos: Vector2)

var active: bool = true:
	set(value):
		active = value
		if not active:
			_confirm_held = false
			_moved_while_confirm_held = false
			_set_hand_cursor(false)

var mouse_enabled: bool = true

var _targets: Array[Target] = []
var _target_by_id: Dictionary = {}
var _current_id: String = ""

## Smoothly interpolated screen-space rect of the cursor highlight.
var _display_rect: Rect2 = Rect2()
var _has_display_rect: bool = false
var _pulse_time: float = 0.0

## Carrying visual state (set by the owning screen).
var _is_carrying: bool = false
var _is_carrying_character: bool = false
var _is_over_valid_drop: bool = false
var _carry_panel: PanelContainer = null
var _carry_swatch: Panel = null
var _carry_swatch_style: StyleBoxFlat = null
var _carry_icon: TextureRect = null
var _carry_label: Label = null
var _carry_char_pivot: Node2D = null
var _carry_character: PartyCharacter = null
var _carry_char_tween: Tween = null
var _carry_num_pill: PanelContainer = null
var _carry_num_label: Label = null
var _has_prev_pivot_x: bool = false
var _prev_pivot_x: float = 0.0
var _swing_angle: float = 0.0
var _swing_vel: float = 0.0

## Directional repeat state (unified for keyboard arrows, D-pad, and left stick).
var _held_dir: Vector2i = Vector2i.ZERO
var _repeat_timer: float = 0.0

## Drag detection: tracks whether the host moved cursor while holding host_confirm.
var _confirm_held: bool = false
var _moved_while_confirm_held: bool = false
var _cursor_is_hand: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 60
	_build_carry_preview()


func _exit_tree() -> void:
	_set_hand_cursor(false)


func _process(delta: float) -> void:
	_pulse_time += delta
	if active:
		_poll_direction_input(delta)
	_update_display_rect(delta)
	queue_redraw()


func _input(event: InputEvent) -> void:
	if not active or not is_visible_in_tree():
		return

	if event.is_action_pressed(&"host_confirm", false):
		_confirm_held = true
		_moved_while_confirm_held = false
		get_viewport().set_input_as_handled()
		confirm_pressed.emit(get_current_target())
		return

	if event.is_action_released(&"host_confirm"):
		if _confirm_held:
			var moved: bool = _moved_while_confirm_held
			_confirm_held = false
			_moved_while_confirm_held = false
			get_viewport().set_input_as_handled()
			confirm_released.emit(get_current_target(), moved)
		return

	if event.is_action_pressed(&"host_back", false):
		_confirm_held = false
		_moved_while_confirm_held = false
		get_viewport().set_input_as_handled()
		back_pressed.emit(get_current_target())
		return

	if event.is_action_pressed(&"host_practice", false):
		_confirm_held = false
		_moved_while_confirm_held = false
		get_viewport().set_input_as_handled()
		practice_pressed.emit(get_current_target())
		return

	if not mouse_enabled:
		return

	if event is InputEventMouseMotion:
		var hit: Target = _find_target_under_mouse()
		_set_hand_cursor(hit != null)
		if hit != null:
			focus_target(hit.id)
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var hit: Target = _find_target_under_mouse()
				if hit != null:
					focus_target(hit.id)
					var practice_ctrl: Control = hit.meta.get("practice_control", null) as Control
					if practice_ctrl != null and _is_mouse_over_control(practice_ctrl):
						_confirm_held = false
						_moved_while_confirm_held = false
						get_viewport().set_input_as_handled()
						practice_pressed.emit(hit)
						return
					_confirm_held = true
					_moved_while_confirm_held = false
					get_viewport().set_input_as_handled()
					confirm_pressed.emit(hit)
					return
				outside_clicked.emit(get_global_mouse_position())
			elif _confirm_held:
				var release_hit: Target = _find_target_under_mouse()
				if release_hit != null:
					focus_target(release_hit.id)
				var moved: bool = _moved_while_confirm_held
				_confirm_held = false
				_moved_while_confirm_held = false
				get_viewport().set_input_as_handled()
				confirm_released.emit(get_current_target(), moved)
			return

		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			_confirm_held = false
			_moved_while_confirm_held = false
			get_viewport().set_input_as_handled()
			back_pressed.emit(get_current_target())
			return


## Replaces the registered target list while preserving current focus if still valid.
func set_targets(targets: Array[Target], fallback_id: String = "") -> void:
	_confirm_held = false
	_moved_while_confirm_held = false
	_targets = targets
	_target_by_id.clear()
	for t: Target in _targets:
		_target_by_id[t.id] = t

	var current: Target = get_target(_current_id)
	if current != null and _is_target_usable(current):
		return

	if fallback_id != "":
		var fb: Target = get_target(fallback_id)
		if fb != null and _is_target_usable(fb):
			focus_target(fb.id, false)
			return

	for t: Target in _targets:
		if _is_target_usable(t):
			focus_target(t.id, false)
			return

	_current_id = ""
	_has_display_rect = false


func get_target(target_id: String) -> Target:
	return _target_by_id.get(target_id, null) as Target


func get_current_target() -> Target:
	return get_target(_current_id)


func get_current_id() -> String:
	return _current_id


func focus_target(target_id: String, snap: bool = false) -> bool:
	var target: Target = get_target(target_id)
	if target == null or not _is_target_usable(target):
		return false
	var changed: bool = (_current_id != target.id)
	_current_id = target.id
	if snap and target.control != null:
		_display_rect = _target_local_rect(target)
		_has_display_rect = true
	if changed:
		if _confirm_held:
			_moved_while_confirm_held = true
		focus_changed.emit(target)
	return true


func move(dir: Vector2i) -> bool:
	if dir == Vector2i.ZERO:
		return false
	var current: Target = get_current_target()
	if current == null or not _is_target_usable(current):
		for t: Target in _targets:
			if _is_target_usable(t):
				return focus_target(t.id)
		return false

	var next_t: Target = find_next_target(current, dir, _targets)
	if next_t == null:
		return false
	return focus_target(next_t.id)


## Pure spatial navigation selector: finds the best usable target in direction `dir`.
static func find_next_target(current: Target, dir: Vector2i, candidates: Array[Target]) -> Target:
	if current == null or current.control == null or dir == Vector2i.ZERO:
		return null

	var r0: Rect2 = current.control.get_global_rect()
	var c0: Vector2 = r0.get_center()
	var dir_vec: Vector2 = Vector2(dir).normalized()

	var best: Target = null
	var best_score: float = INF

	for cand: Target in candidates:
		if cand == null or cand == current or not cand.focusable:
			continue
		if cand.control == null or not cand.control.is_visible_in_tree():
			continue
		var r1: Rect2 = cand.control.get_global_rect()
		if r1.size.x <= 0.0 or r1.size.y <= 0.0:
			continue

		var c1: Vector2 = r1.get_center()
		var delta: Vector2 = c1 - c0
		var along: float = delta.dot(dir_vec)
		if along <= 6.0:
			continue

		var perp: float = absf(delta.x) if dir.y != 0 else absf(delta.y)
		var overlaps_cross: bool = false
		if dir.y != 0:
			overlaps_cross = (r1.position.x < r0.end.x - 4.0) and (r1.end.x > r0.position.x + 4.0)
		else:
			overlaps_cross = (r1.position.y < r0.end.y - 4.0) and (r1.end.y > r0.position.y + 4.0)

		var score: float = 0.0
		if overlaps_cross:
			score = along + perp * 1.4 - 30.0
		elif perp <= along * 1.65 + 48.0:
			score = along + perp * 2.4
		else:
			score = along + perp * 4.8 + 1200.0

		if score < best_score:
			best_score = score
			best = cand

	return best


## Pure point hit-tester: returns the topmost usable target whose global rect contains `point`.
static func find_target_at_point(point: Vector2, candidates: Array[Target]) -> Target:
	for i: int in range(candidates.size() - 1, -1, -1):
		var cand: Target = candidates[i]
		if cand == null or not cand.focusable:
			continue
		if cand.control == null or not cand.control.is_visible_in_tree():
			continue
		var r: Rect2 = cand.control.get_global_rect()
		if r.size.x > 0.0 and r.size.y > 0.0 and r.has_point(point):
			return cand
	return null


func _is_mouse_over_control(ctrl: Control) -> bool:
	if ctrl == null or not ctrl.is_visible_in_tree():
		return false
	if ctrl.size.x <= 0.0 or ctrl.size.y <= 0.0:
		return false
	return Rect2(Vector2.ZERO, ctrl.size).has_point(ctrl.get_local_mouse_position())


func _find_target_under_mouse() -> Target:
	for i: int in range(_targets.size() - 1, -1, -1):
		var cand: Target = _targets[i]
		if cand == null or not cand.focusable or cand.control == null:
			continue
		if _is_mouse_over_control(cand.control):
			return cand
	return null


func _set_hand_cursor(is_hand: bool) -> void:
	if _cursor_is_hand == is_hand:
		return
	_cursor_is_hand = is_hand
	Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if is_hand else Input.CURSOR_ARROW)


## Shows a floating preview badge attached to the cursor while carrying an item.
func set_carry_visual(
	carrying: bool,
	label_text: String = "",
	swatch_color: Color = Color.TRANSPARENT,
	icon_tex: Texture2D = null,
) -> void:
	_is_carrying = carrying
	_is_carrying_character = false
	_hide_carry_character()
	if _carry_panel == null:
		return
	_carry_panel.visible = carrying
	if not carrying:
		_is_over_valid_drop = false
		return
	_carry_label.text = label_text
	_carry_swatch.visible = swatch_color.a > 0.01
	if _carry_swatch.visible:
		_carry_swatch_style.bg_color = swatch_color
	_carry_icon.visible = icon_tex != null
	_carry_icon.texture = icon_tex


## Picks up a live PartyCharacter dangling from the cursor tip playing the flail animation.
func set_carry_character(player_color: Color, hat_tex: Texture2D, player_number: int) -> void:
	_is_carrying = true
	_is_carrying_character = true
	if _carry_panel != null:
		_carry_panel.visible = false
	if _carry_char_pivot == null or _carry_character == null:
		return

	_carry_character.player_color = player_color
	_carry_character.hat_texture = hat_tex
	_carry_character.player_number = 0
	_carry_character.play_anim(&"flail")

	_carry_char_pivot.visible = true
	_carry_char_pivot.rotation = 0.0
	_swing_angle = 0.0
	_swing_vel = 0.0
	_has_prev_pivot_x = false

	if _carry_num_pill != null and _carry_num_label != null:
		_carry_num_label.text = "#%d" % player_number
		_carry_num_pill.visible = player_number > 0

	if _has_display_rect:
		_carry_char_pivot.position = _desired_char_pivot_pos()
		_prev_pivot_x = _carry_char_pivot.position.x
		_has_prev_pivot_x = true

	if _carry_char_tween != null and _carry_char_tween.is_valid():
		_carry_char_tween.kill()
	_carry_char_pivot.scale = Vector2(CARRY_CHAR_SCALE * 0.65, CARRY_CHAR_SCALE * 0.65)
	_carry_char_tween = create_tween()
	_carry_char_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_carry_char_tween.tween_property(
		_carry_char_pivot,
		"scale",
		Vector2(CARRY_CHAR_SCALE, CARRY_CHAR_SCALE),
		0.20,
	)


func _hide_carry_character() -> void:
	if _carry_char_tween != null and _carry_char_tween.is_valid():
		_carry_char_tween.kill()
	if _carry_char_pivot != null:
		_carry_char_pivot.visible = false
		_carry_char_pivot.rotation = 0.0
	if _carry_character != null:
		_carry_character.play_anim(&"idle")
	if _carry_num_pill != null:
		_carry_num_pill.visible = false
	_has_prev_pivot_x = false
	_swing_angle = 0.0
	_swing_vel = 0.0


func _canvas_bounds() -> Vector2:
	if size.x > 1.0 and size.y > 1.0:
		return size
	return get_viewport_rect().size


func _desired_char_pivot_pos() -> Vector2:
	var bounds: Vector2 = _canvas_bounds()
	var bob: float = sin(_pulse_time * 8.0) * 3.0
	var max_x: float = maxf(86.0, bounds.x - 86.0)
	var max_y: float = maxf(68.0, bounds.y - 108.0)
	var px: float = clampf(_display_rect.get_center().x, 86.0, max_x)
	var py: float = clampf(_display_rect.position.y - 22.0 + bob, 68.0, max_y)
	return Vector2(px, py)


func set_over_valid_drop(valid: bool) -> void:
	_is_over_valid_drop = valid


## Triggers a brief visual bump when an action is invalid or disabled.
func play_bump() -> void:
	var tw: Tween = create_tween()
	tw.tween_property(self, "position:x", 7.0, 0.04)
	tw.tween_property(self, "position:x", -6.0, 0.05)
	tw.tween_property(self, "position:x", 0.0, 0.05)


func _is_target_usable(t: Target) -> bool:
	return t != null and t.focusable and t.control != null and t.control.is_visible_in_tree()


func _poll_direction_input(delta: float) -> void:
	var dir: Vector2i = _read_cardinal_direction()
	if dir == Vector2i.ZERO:
		_held_dir = Vector2i.ZERO
		_repeat_timer = 0.0
		return

	if dir != _held_dir:
		_held_dir = dir
		_repeat_timer = REPEAT_INITIAL_DELAY
		move(dir)
	else:
		_repeat_timer -= delta
		if _repeat_timer <= 0.0:
			_repeat_timer = REPEAT_INTERVAL
			move(dir)


func _read_cardinal_direction() -> Vector2i:
	var right_s: float = Input.get_action_strength(&"host_right")
	var left_s: float = Input.get_action_strength(&"host_left")
	var down_s: float = Input.get_action_strength(&"host_down")
	var up_s: float = Input.get_action_strength(&"host_up")

	var x: float = right_s - left_s
	var y: float = down_s - up_s
	var ax: float = absf(x)
	var ay: float = absf(y)

	if ax < 0.05 and ay < 0.05:
		return Vector2i.ZERO
	if ax >= ay:
		return Vector2i(1 if x > 0.0 else -1, 0)
	return Vector2i(0, 1 if y > 0.0 else -1)


func _target_local_rect(target: Target) -> Rect2:
	var g_rect: Rect2 = target.control.get_global_rect()
	var origin: Vector2 = global_position
	return Rect2(g_rect.position - origin, g_rect.size)


func _update_display_rect(delta: float) -> void:
	var current: Target = get_current_target()
	if current == null or not _is_target_usable(current):
		_has_display_rect = false
		if _carry_panel != null:
			_carry_panel.visible = false
		if _carry_char_pivot != null:
			_carry_char_pivot.visible = false
		if _carry_num_pill != null:
			_carry_num_pill.visible = false
		return

	var goal: Rect2 = _target_local_rect(current)
	if not _has_display_rect:
		_display_rect = goal
		_has_display_rect = true
	else:
		var t: float = clampf(delta * LERP_SPEED, 0.0, 1.0)
		_display_rect.position = _display_rect.position.lerp(goal.position, t)
		_display_rect.size = _display_rect.size.lerp(goal.size, t)

	if _is_carrying and _is_carrying_character and _carry_char_pivot != null:
		_carry_char_pivot.visible = true
		var pivot_pos: Vector2 = _desired_char_pivot_pos()
		_carry_char_pivot.position = pivot_pos

		# Springy pendulum swing when the host zips the cursor left/right
		if _has_prev_pivot_x:
			var dx: float = pivot_pos.x - _prev_pivot_x
			_swing_vel += clampf(-dx * 0.16, -20.0, 20.0)
		_prev_pivot_x = pivot_pos.x
		_has_prev_pivot_x = true

		var spring_k: float = 42.0
		var damping: float = 7.5
		_swing_vel += (-spring_k * _swing_angle - damping * _swing_vel) * delta
		_swing_angle = clampf(_swing_angle + _swing_vel * delta, -0.45, 0.45)
		var flail_wiggle: float = sin(_pulse_time * 16.0) * 0.05
		_carry_char_pivot.rotation = _swing_angle + flail_wiggle

		if _carry_num_pill != null:
			_carry_num_pill.visible = true
			var bounds: Vector2 = _canvas_bounds()
			var pill_sz: Vector2 = _carry_num_pill.size
			_carry_num_pill.position = Vector2(
				clampf(pivot_pos.x + 26.0, 10.0, maxf(10.0, bounds.x - pill_sz.x - 10.0)),
				clampf(pivot_pos.y - pill_sz.y * 0.5 - 6.0, 10.0, maxf(10.0, bounds.y - pill_sz.y - 10.0)),
			)
	elif _carry_panel != null and _is_carrying:
		_carry_panel.visible = true
		var bounds: Vector2 = _canvas_bounds()
		var bob: float = sin(_pulse_time * 7.0) * 3.0
		var badge_size: Vector2 = _carry_panel.size
		var px: float = clampf(_display_rect.end.x - badge_size.x * 0.35, 12.0, maxf(12.0, bounds.x - badge_size.x - 12.0))
		var py: float = clampf(_display_rect.position.y - badge_size.y - 10.0 + bob, 12.0, maxf(12.0, bounds.y - badge_size.y - 12.0))
		_carry_panel.position = Vector2(px, py)


func _draw() -> void:
	if not _has_display_rect or not active:
		return

	var pulse: float = 2.0 + sin(_pulse_time * 6.0) * 2.0
	var pad: float = 4.0 + pulse * 0.5
	var r: Rect2 = _display_rect.grow(pad)

	var frame_color: Color = COLOR_HOVER
	if _is_carrying:
		frame_color = COLOR_VALID_DROP if _is_over_valid_drop else COLOR_CARRYING

	# Subtle outer glow + bold sketchy double border
	draw_rect(r.grow(3.0), Color(frame_color.r, frame_color.g, frame_color.b, 0.22), false, 6.0)
	draw_rect(r, frame_color, false, 4.5)
	draw_rect(r.grow(-2.5), Color(1.0, 1.0, 1.0, 0.75), false, 1.5)

	# Pointer triangle on the top-left corner of the focused target
	var tip: Vector2 = Vector2(r.position.x + 8.0, r.position.y + 8.0)
	var tri: PackedVector2Array = PackedVector2Array([
		tip,
		tip + Vector2(-18.0, -10.0),
		tip + Vector2(-8.0, -20.0),
	])
	draw_colored_polygon(tri, frame_color)
	draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), COLOR_INK, 2.0, true)

	# Pinch/grab indicator right above the dangling character's head
	if _is_carrying and _is_carrying_character and _carry_char_pivot != null and _carry_char_pivot.visible:
		var grab: Vector2 = _carry_char_pivot.position
		var pinch: PackedVector2Array = PackedVector2Array([
			grab + Vector2(0.0, 2.0),
			grab + Vector2(-12.0, -14.0),
			grab + Vector2(12.0, -14.0),
		])
		draw_colored_polygon(pinch, frame_color)
		draw_polyline(PackedVector2Array([pinch[0], pinch[1], pinch[2], pinch[0]]), COLOR_INK, 2.0, true)


func _build_carry_preview() -> void:
	_carry_panel = PanelContainer.new()
	_carry_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_carry_panel.visible = false

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = COLOR_BADGE_BG
	style.border_color = COLOR_CARRYING
	style.set_border_width_all(3)
	style.set_corner_radius_all(12)
	style.content_margin_left = 10
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.22)
	style.shadow_size = 6
	style.shadow_offset = Vector2(0, 3)
	_carry_panel.add_theme_stylebox_override("panel", style)
	add_child(_carry_panel)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 8)
	_carry_panel.add_child(hbox)

	_carry_swatch = Panel.new()
	_carry_swatch.custom_minimum_size = Vector2(26, 26)
	_carry_swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_carry_swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_carry_swatch_style = StyleBoxFlat.new()
	_carry_swatch_style.bg_color = Color.WHITE
	_carry_swatch_style.border_color = COLOR_INK
	_carry_swatch_style.set_border_width_all(2)
	_carry_swatch_style.set_corner_radius_all(13)
	_carry_swatch.add_theme_stylebox_override("panel", _carry_swatch_style)
	hbox.add_child(_carry_swatch)

	_carry_icon = TextureRect.new()
	_carry_icon.custom_minimum_size = Vector2(34, 34)
	_carry_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_carry_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_carry_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_carry_icon)

	_carry_label = Label.new()
	_carry_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_carry_label.add_theme_font_size_override("font_size", 18)
	_carry_label.add_theme_color_override("font_color", COLOR_INK)
	hbox.add_child(_carry_label)

	# Live dangling character preview (used when host picks up a joined player)
	_carry_char_pivot = Node2D.new()
	_carry_char_pivot.name = "CarryCharacterPivot"
	_carry_char_pivot.visible = false
	_carry_char_pivot.scale = Vector2(CARRY_CHAR_SCALE, CARRY_CHAR_SCALE)
	add_child(_carry_char_pivot)

	_carry_character = CHARACTER_SCENE.instantiate() as PartyCharacter
	_carry_character.player_number = 0
	_carry_character.initial_animation = &"flail"
	# Offset feet down by CARRY_CHAR_GRAB_Y so (0, 0) of pivot sits on top of head (256, 144).
	_carry_character.position = Vector2(0.0, CARRY_CHAR_GRAB_Y)
	_carry_char_pivot.add_child(_carry_character)

	_carry_num_pill = PanelContainer.new()
	_carry_num_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_carry_num_pill.visible = false
	var pill_style: StyleBoxFlat = StyleBoxFlat.new()
	pill_style.bg_color = COLOR_BADGE_BG
	pill_style.border_color = COLOR_CARRYING
	pill_style.set_border_width_all(2)
	pill_style.set_corner_radius_all(9)
	pill_style.content_margin_left = 7
	pill_style.content_margin_right = 7
	pill_style.content_margin_top = 2
	pill_style.content_margin_bottom = 2
	_carry_num_pill.add_theme_stylebox_override("panel", pill_style)
	add_child(_carry_num_pill)

	_carry_num_label = Label.new()
	_carry_num_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_carry_num_label.add_theme_font_size_override("font_size", 16)
	_carry_num_label.add_theme_color_override("font_color", COLOR_INK)
	_carry_num_pill.add_child(_carry_num_label)
