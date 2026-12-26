class_name BlockingArrowsDemo
extends Control
## Live looping Blocking Arrows demo widget for the MinigameShell Title / How-to-Play screen.
##
## Demonstrates the real gameplay loop:
##   - Wooden wall on the left, player standing in front, archery instructor on the right.
##   - Cycle 1 (HIT): Idle -> Draw bow -> "GO!" -> animated button taps quickly ->
##     sword slash cuts arrow into two tumbling halves + "Hit! 210 ms".
##   - Cycle 2 (MISS): Idle -> Draw bow -> "GO!" -> button taps too late ->
##     arrow embeds in the wall behind the player + "Miss · 620 ms".

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_BG: Texture2D = preload("res://art/background/blocking_arrows_bg.png")
const TEX_WALL: Texture2D = preload("res://art/objects/blocking_arrows_wall.png")
const TEX_INSTRUCTOR_IDLE: Texture2D = preload("res://art/objects/blocking_arrows_instructor_idle.png")
const TEX_INSTRUCTOR_DRAW: Texture2D = preload("res://art/objects/blocking_arrows_instructor_draw.png")
const TEX_INSTRUCTOR_FIRE: Texture2D = preload("res://art/objects/blocking_arrows_instructor_fire.png")
const TEX_ARROW: Texture2D = preload("res://art/objects/blocking_arrows_arrow.png")
const TEX_ARROW_FRONT: Texture2D = preload("res://art/objects/blocking_arrows_arrow_half_front.png")
const TEX_ARROW_BACK: Texture2D = preload("res://art/objects/blocking_arrows_arrow_half_back.png")
const TEX_SLASH: Texture2D = preload("res://art/objects/blocking_arrows_slash.png")

const INK_COLOR: Color = Color(0.14, 0.14, 0.18, 1.0)
const COLOR_IDLE: Color = Color(0.24, 0.25, 0.30, 1.0)
const COLOR_GOLD: Color = Color("#e2b629")
const COLOR_GREEN: Color = Color("#45b854")
const COLOR_MISS: Color = Color("#d9483b")

const IDLE_SEC: float = 0.60
const DRAW_SEC: float = 1.25
const CYCLE_TOTAL_SEC: float = 3.55


class DemoArrowHalf extends RefCounted:
	var is_front: bool = true
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var rot: float = 0.0
	var ang_vel: float = 0.0
	var age: float = 0.0
	var lifetime: float = 0.72


signal prompt_changed(text: String, color: Color)

var _character: PartyCharacter = null
var _fx_overlay: Node2D = null
var _go_label: Label = null
var _popup_label: Label = null
var _player_color: Color = Color("#ca3c25")

## 0 = Hit demo cycle, 1 = Late-miss wall-embed demo cycle
var _demo_round: int = 0
var _t: float = 0.0
var _go_triggered: bool = false
var _result_triggered: bool = false
var _miss_wall_triggered: bool = false
var _show_embedded_arrow: bool = false
var _wall_wobble: float = 0.0

var _slash_timer: float = 0.0
var _slash_whiff: bool = false
var _lunge_timer: float = 0.0
var _press_flash_timer: float = 0.0
var _go_timer: float = 0.0
var _halves: Array[DemoArrowHalf] = []
var _last_prompt_text: String = ""


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_emit_prompt("Wait for bow draw...", COLOR_IDLE)


func setup_player(sample_player: Player) -> void:
	_ensure_nodes()
	if sample_player != null:
		_player_color = sample_player.color
		sample_player.apply_to_character(
			_character,
			Players.get_hat_texture(sample_player.hat_id) if Players != null else null,
		)
	else:
		_player_color = Color("#ca3c25")
		_character.player_color = _player_color
		_character.set_hat_by_name("party")
	_character.player_number = 0
	_character.set_facing(false)
	_sync_character()


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_t += dt

	var go_start: float = IDLE_SEC + DRAW_SEC
	var is_hit_demo: bool = (_demo_round == 0)

	if _t < IDLE_SEC:
		_emit_prompt("Wait for the archer to draw...", COLOR_IDLE)
	elif _t < go_start:
		_emit_prompt("Bow drawn — HOLD STEADY!", COLOR_GOLD)
	elif not _go_triggered:
		_go_triggered = true
		_go_timer = 0.50
		if _go_label != null:
			_go_label.visible = true
			_go_label.modulate.a = 1.0
		_emit_prompt("GO! Tap fast!", COLOR_GOLD)

	if _go_triggered:
		var post_go: float = _t - go_start
		if is_hit_demo:
			if not _result_triggered and post_go >= 0.21:
				_result_triggered = true
				_slash_timer = 0.22
				_slash_whiff = false
				_lunge_timer = 0.18
				_press_flash_timer = 0.32
				_spawn_cut_halves()
				_show_popup("Hit! 210 ms", COLOR_GREEN)
				_emit_prompt("Cut in half! Hit! 210 ms", COLOR_GREEN)
				if _character != null:
					_character.play_anim(&"jump")
		else:
			if not _miss_wall_triggered and post_go >= 0.45:
				_miss_wall_triggered = true
				_show_embedded_arrow = true
				_wall_wobble = 0.28
			if not _result_triggered and post_go >= 0.62:
				_result_triggered = true
				_slash_timer = 0.16
				_slash_whiff = true
				_lunge_timer = 0.12
				_press_flash_timer = 0.28
				_show_popup("Miss · 620 ms", COLOR_MISS)
				_emit_prompt("Too slow! Arrow sticks in wall", COLOR_MISS)

	if _t >= CYCLE_TOTAL_SEC:
		_t = 0.0
		_demo_round = (_demo_round + 1) % 2
		_go_triggered = false
		_result_triggered = false
		_miss_wall_triggered = false
		if _demo_round == 0:
			_show_embedded_arrow = false
		if _popup_label != null:
			_popup_label.visible = false
		if _go_label != null:
			_go_label.visible = false
		if _character != null:
			_character.play_anim(&"idle")

	if _slash_timer > 0.0:
		_slash_timer = maxf(0.0, _slash_timer - dt)
	if _lunge_timer > 0.0:
		_lunge_timer = maxf(0.0, _lunge_timer - dt)
		if _lunge_timer <= 0.0 and _character != null:
			_character.play_anim(&"idle")
	if _press_flash_timer > 0.0:
		_press_flash_timer = maxf(0.0, _press_flash_timer - dt)
	if _wall_wobble > 0.0:
		_wall_wobble = maxf(0.0, _wall_wobble - dt)
	if _go_timer > 0.0:
		_go_timer = maxf(0.0, _go_timer - dt)
		if _go_label != null:
			_go_label.modulate.a = clampf(_go_timer / 0.25, 0.0, 1.0)
			if _go_timer <= 0.0:
				_go_label.visible = false

	for i: int in range(_halves.size() - 1, -1, -1):
		var h: DemoArrowHalf = _halves[i]
		h.age += dt
		if h.age >= h.lifetime:
			_halves.remove_at(i)
		else:
			h.vel.y += 620.0 * dt
			h.pos += h.vel * dt
			h.rot += h.ang_vel * dt

	_sync_character()
	_position_labels()
	queue_redraw()
	if _fx_overlay != null:
		_fx_overlay.queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 200.0)
	var h: float = maxf(size.y, 160.0)
	var ground_y: float = _ground_y()

	# 1. Background
	if TEX_BG != null:
		draw_texture_rect(TEX_BG, Rect2(0.0, 0.0, w, h), false, Color.WHITE.lerp(_player_color, 0.07))
	else:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.95, 0.93, 0.89, 1.0), true)

	draw_line(Vector2(0.0, ground_y), Vector2(w, ground_y), INK_COLOR, 3.0, true)

	# 2. Wooden target wall on the left
	var wall_w: float = clampf(w * 0.11, 28.0, 44.0)
	var wall_h: float = clampf(h * 0.64, 96.0, 148.0)
	var wall_x: float = 10.0
	if TEX_WALL != null:
		draw_texture_rect(TEX_WALL, Rect2(wall_x, ground_y - wall_h, wall_w, wall_h), false, Color.WHITE)

	# 3. Embedded arrow in the wall (from miss demo)
	if _show_embedded_arrow and TEX_ARROW != null:
		var wob: float = 0.0
		if _wall_wobble > 0.0:
			var wt: float = 1.0 - (_wall_wobble / 0.28)
			wob = sin(wt * TAU * 3.5) * (1.0 - wt) * 0.16
		var pivot: Vector2 = Vector2(wall_x + wall_w - 6.0, ground_y - wall_h * 0.48)
		draw_set_transform(pivot, -0.05 + wob, Vector2.ONE)
		draw_texture_rect(TEX_ARROW, Rect2(-4.0, -9.0, 48.0, 18.0), false, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 4. Instructor on the right
	var go_start: float = IDLE_SEC + DRAW_SEC
	var inst_tex: Texture2D = TEX_INSTRUCTOR_IDLE
	var jitter: Vector2 = Vector2.ZERO
	if _t >= go_start:
		inst_tex = TEX_INSTRUCTOR_FIRE
	elif _t >= IDLE_SEC:
		inst_tex = TEX_INSTRUCTOR_DRAW
		jitter = Vector2(sin(_t * 42.0) * 1.4, cos(_t * 36.0) * 0.8)

	var inst_w: float = clampf(w * 0.20, 56.0, 84.0)
	var inst_h: float = inst_w * 1.48
	var inst_cx: float = w * 0.83
	if inst_tex != null:
		draw_texture_rect(
			inst_tex,
			Rect2(inst_cx - inst_w * 0.5 + jitter.x, ground_y - inst_h + jitter.y, inst_w, inst_h),
			false,
			Color.WHITE,
		)

	# 5. Animated arcade button indicator in bottom-right
	_draw_button_indicator(w, h)

	# 6. Crisp border
	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _draw_foreground_fx() -> void:
	if _fx_overlay == null:
		return
	var cut_pos: Vector2 = Vector2(_char_x() + 34.0, _ground_y() - 38.0)

	if _slash_timer > 0.0 and TEX_SLASH != null:
		var a: float = clampf(_slash_timer / 0.22, 0.0, 1.0)
		var col: Color = Color(0.75, 0.77, 0.82, 0.55 * a) if _slash_whiff else Color(1.0, 0.96, 0.70, 0.95 * a)
		var sz: float = 78.0 * (1.12 - 0.12 * a)
		_fx_overlay.draw_texture_rect(TEX_SLASH, Rect2(cut_pos - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), false, col)

	for h: DemoArrowHalf in _halves:
		var a: float = clampf(1.0 - (h.age / maxf(0.01, h.lifetime)) * 0.75, 0.0, 1.0)
		var tex: Texture2D = TEX_ARROW_FRONT if h.is_front else TEX_ARROW_BACK
		_fx_overlay.draw_set_transform(h.pos, h.rot, Vector2.ONE)
		if tex != null:
			_fx_overlay.draw_texture_rect(tex, Rect2(-18.0, -11.0, 36.0, 22.0), false, Color(1.0, 1.0, 1.0, a))
	_fx_overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_button_indicator(w: float, h: float) -> void:
	var pressed: bool = _press_flash_timer > 0.0
	var btn_r: float = clampf(minf(w, h) * 0.095, 22.0, 28.0)
	var btn_center: Vector2 = Vector2(w - btn_r - 16.0, h - btn_r - 12.0)

	if pressed:
		var pt: float = 1.0 - clampf(_press_flash_timer / 0.32, 0.0, 1.0)
		var ring_col: Color = COLOR_GREEN if _demo_round == 0 else COLOR_MISS
		draw_arc(btn_center, btn_r * (1.1 + 0.80 * pt), 0.0, TAU, 20, Color(ring_col.r, ring_col.g, ring_col.b, (1.0 - pt) * 0.90), 3.2, false)

	draw_circle(btn_center + Vector2(0.0, 4.0), btn_r + 2.5, INK_COLOR)
	var cap_y: float = 4.0 if pressed else 0.0
	var cap_col: Color = (COLOR_GOLD if _demo_round == 0 else COLOR_MISS) if pressed else Color(0.45, 0.46, 0.50, 1.0)
	draw_circle(btn_center + Vector2(0.0, cap_y), btn_r, cap_col)
	draw_arc(btn_center + Vector2(0.0, cap_y), btn_r, 0.0, TAU, 20, INK_COLOR, 2.8, false)

	var txt: String = ("TAP!" if _demo_round == 0 else "LATE") if pressed else "WAIT"
	var txt_col: Color = INK_COLOR if (pressed and _demo_round == 0) else Color.WHITE
	draw_string(FONT_BOLD, btn_center + Vector2(-btn_r, cap_y + 5.0), txt, HORIZONTAL_ALIGNMENT_CENTER, btn_r * 2.0, 13, txt_col)


func _ground_y() -> float:
	return maxf(size.y, 160.0) * 0.78


func _char_x() -> float:
	return maxf(size.x, 220.0) * 0.33


func _sync_character() -> void:
	if _character == null:
		return
	var base_sc: float = clampf(maxf(size.y, 160.0) / 600.0, 0.28, 0.40)
	var lunge_x: float = 12.0 * sin((_lunge_timer / 0.18) * PI) if _lunge_timer > 0.0 else 0.0
	_character.set_facing(false)
	_character.position = Vector2(_char_x() + lunge_x, _ground_y())
	_character.scale = Vector2(base_sc, base_sc)


func _spawn_cut_halves() -> void:
	var origin: Vector2 = Vector2(_char_x() + 34.0, _ground_y() - 38.0)
	var f: DemoArrowHalf = DemoArrowHalf.new()
	f.is_front = true
	f.pos = origin + Vector2(-10.0, -3.0)
	f.vel = Vector2(-88.0, -145.0)
	f.ang_vel = -6.5
	_halves.append(f)

	var b: DemoArrowHalf = DemoArrowHalf.new()
	b.is_front = false
	b.pos = origin + Vector2(12.0, 2.0)
	b.vel = Vector2(96.0, -125.0)
	b.ang_vel = 7.2
	_halves.append(b)


func _show_popup(text: String, col: Color) -> void:
	if _popup_label == null:
		return
	_popup_label.text = text
	_popup_label.add_theme_color_override("font_color", col)
	_popup_label.visible = true
	_position_labels()


func _position_labels() -> void:
	var w: float = maxf(size.x, 200.0)
	var h: float = maxf(size.y, 160.0)
	if _go_label != null:
		_go_label.size = Vector2(160.0, 68.0)
		_go_label.position = Vector2(w * 0.5 - 80.0, h * 0.14)
	if _popup_label != null:
		_popup_label.size = Vector2(220.0, 40.0)
		_popup_label.position = Vector2(w * 0.48 - 110.0, h * 0.24)


func _emit_prompt(text: String, col: Color) -> void:
	if text == _last_prompt_text:
		return
	_last_prompt_text = text
	prompt_changed.emit(text, col)


func _ensure_nodes() -> void:
	if _character == null:
		_character = CHARACTER_SCENE.instantiate() as PartyCharacter
		_character.name = "DemoArrowChar"
		_character.player_number = 0
		_character.z_index = 4
		add_child(_character)

	if _fx_overlay == null:
		_fx_overlay = Node2D.new()
		_fx_overlay.name = "DemoArrowFX"
		_fx_overlay.z_index = 8
		_fx_overlay.draw.connect(_draw_foreground_fx)
		add_child(_fx_overlay)

	if _go_label == null:
		_go_label = Label.new()
		_go_label.text = "GO"
		_go_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_go_label.z_index = 12
		_go_label.visible = false
		_go_label.add_theme_font_override("font", FONT_BOLD)
		_go_label.add_theme_font_size_override("font_size", 54)
		_go_label.add_theme_color_override("font_color", COLOR_GOLD)
		_go_label.add_theme_color_override("font_outline_color", INK_COLOR)
		_go_label.add_theme_constant_override("outline_size", 8)
		add_child(_go_label)

	if _popup_label == null:
		_popup_label = Label.new()
		_popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_popup_label.z_index = 14
		_popup_label.visible = false
		_popup_label.add_theme_font_override("font", FONT_BOLD)
		_popup_label.add_theme_font_size_override("font_size", 26)
		_popup_label.add_theme_color_override("font_color", COLOR_GREEN)
		_popup_label.add_theme_color_override("font_outline_color", INK_COLOR)
		_popup_label.add_theme_constant_override("outline_size", 5)
		add_child(_popup_label)
