class_name CultivatingQiDemo
extends Control
## Live looping Cultivating Qi demo widget for the MinigameShell Title / How-to-Play screen.
##
## Shows a sitting PartyCharacter on a meditation mat with converging circles breathing
## smoothly inward toward their small dantian ring, plus an animated button indicator
## that visibly presses right on the downbeat (triggering Qi swirls and "PERFECT").

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_BG: Texture2D = preload("res://art/background/cultivating_qi_bg.png")
const TEX_MAT: Texture2D = preload("res://art/objects/cultivating_qi_mat.png")
const TEX_RING: Texture2D = preload("res://art/objects/cultivating_qi_ring.png")
const TEX_SWIRL: Texture2D = preload("res://art/objects/cultivating_qi_swirl.png")

const INK_COLOR: Color = Color(0.14, 0.14, 0.18, 1.0)
const COLOR_IDLE: Color = Color(0.24, 0.25, 0.30, 1.0)
const QI_GOLD: Color = Color("#e2b629")
const QI_JADE: Color = Color("#4c9f50")

## Calm 100 BPM -> 4 beats per downbeat cycle = 2.4 seconds per breath.
const CYCLE_SEC: float = 2.40
const DANTIAN_CHAR_LOCAL_Y: float = CultivatingQiStage.DANTIAN_CHAR_LOCAL_Y

signal prompt_changed(text: String, color: Color)

var _character: PartyCharacter = null
var _fx_overlay: Node2D = null
var _popup_label: Label = null
var _player_color: Color = Color("#4d7298")

var _cycle_t: float = 0.0
var _qi_timer: float = 0.0
var _press_flash_timer: float = 0.0
var _pulse_timer: float = 0.0
var _hop_timer: float = 0.0
var _popup_age: float = 99.0
var _last_prompt_text: String = ""


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_emit_prompt("Breathe in... wait for the ring", COLOR_IDLE)


func setup_player(sample_player: Player) -> void:
	_ensure_nodes()
	if sample_player != null:
		_player_color = sample_player.color
		sample_player.apply_to_character(
			_character,
			Players.get_hat_texture(sample_player.hat_id) if Players != null else null,
		)
	else:
		_player_color = Color("#4d7298")
		_character.player_color = _player_color
		_character.set_hat_by_name("party")
	_character.player_number = 0
	_sync_character()


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	var prev_t: float = _cycle_t
	_cycle_t += dt

	# Trigger a crisp PERFECT button press right as the converging circle reaches the dantian.
	if _cycle_t >= CYCLE_SEC:
		_cycle_t = fmod(_cycle_t, CYCLE_SEC)
		_trigger_demo_press()
	elif prev_t < CYCLE_SEC * 0.38 and _cycle_t >= CYCLE_SEC * 0.38:
		_emit_prompt("Breathe in... wait for the ring", COLOR_IDLE)

	if _qi_timer > 0.0:
		_qi_timer = maxf(0.0, _qi_timer - dt)
	if _press_flash_timer > 0.0:
		_press_flash_timer = maxf(0.0, _press_flash_timer - dt)
	if _pulse_timer > 0.0:
		_pulse_timer = maxf(0.0, _pulse_timer - dt)
	if _hop_timer > 0.0:
		_hop_timer = maxf(0.0, _hop_timer - dt)

	if _popup_label != null and _popup_label.visible:
		_popup_age += dt
		if _popup_age >= 0.75:
			_popup_label.visible = false
		else:
			var pt: float = _popup_age / 0.75
			var base_pos: Vector2 = _seat_center() + Vector2(-75.0, -_mat_height() * 1.15)
			_popup_label.position = base_pos + Vector2(0.0, -24.0 * pt)
			_popup_label.modulate.a = clampf(1.0 - pt * pt, 0.0, 1.0)

	_sync_character()
	queue_redraw()
	if _fx_overlay != null:
		_fx_overlay.queue_redraw()


func _trigger_demo_press() -> void:
	_qi_timer = 0.85
	_press_flash_timer = 0.32
	_pulse_timer = 0.34
	_hop_timer = 0.24
	_popup_age = 0.0
	if _popup_label != null:
		_popup_label.text = "PERFECT"
		_popup_label.modulate.a = 1.0
		_popup_label.visible = true
	_emit_prompt("TAP!  (On the Downbeat)", QI_GOLD)


func _draw() -> void:
	var w: float = maxf(size.x, 140.0)
	var h: float = maxf(size.y, 140.0)
	var center: Vector2 = _seat_center()
	var mat_w: float = _mat_width()
	var mat_h: float = _mat_height()

	# 1. Dojo courtyard background
	if TEX_BG != null:
		draw_texture_rect(TEX_BG, Rect2(0.0, 0.0, w, h), false, Color.WHITE)
	else:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.95, 0.93, 0.89, 1.0), true)

	# 2. Meditation mat beneath the sitting player
	var mat_rect: Rect2 = Rect2(
		center.x - mat_w * 0.5,
		center.y - mat_h * 0.16,
		mat_w,
		mat_h * 0.72,
	)
	if TEX_MAT != null:
		draw_texture_rect(TEX_MAT, mat_rect, false, Color.WHITE)
	else:
		draw_rect(mat_rect, Color(0.91, 0.84, 0.69, 1.0), true)
	draw_rect(mat_rect, _player_color, false, 3.0)

	# 3. Animated arcade button indicator in the bottom-right showing exact press timing
	_draw_button_indicator(w, h)

	# 4. Crisp sketchy border around the demo viewport
	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _draw_foreground_fx() -> void:
	if _fx_overlay == null:
		return
	var dp: Vector2 = _dantian_pos()
	var target_r: float = _target_radius()
	var outer_r: float = _outer_radius()
	var u: float = clampf(_cycle_t / CYCLE_SEC, 0.0, 1.0)
	var beat_phase: float = fposmod(u * 4.0, 1.0)
	var beat_pulse: float = pow(maxf(0.0, 1.0 - beat_phase * 2.8), 2.0)

	# Expanding golden hit ripple right on the downbeat tap
	if _pulse_timer > 0.0:
		var pt: float = 1.0 - clampf(_pulse_timer / 0.34, 0.0, 1.0)
		var rip_r: float = lerpf(target_r, target_r * 3.0, pt)
		_fx_overlay.draw_arc(dp, rip_r, 0.0, TAU, 20, Color(QI_GOLD.r, QI_GOLD.g, QI_GOLD.b, (1.0 - pt) * 0.90), 3.5, false)

	# Small stationary dantian target circle + glowing core dot
	var tr: float = target_r * (1.0 + 0.08 * beat_pulse)
	_fx_overlay.draw_circle(dp, tr * 0.36, Color(QI_GOLD.r, QI_GOLD.g, QI_GOLD.b, 0.58 + 0.30 * beat_pulse))
	if TEX_RING != null:
		var t_rect: Rect2 = Rect2(dp - Vector2(tr, tr), Vector2(tr * 2.0, tr * 2.0))
		_fx_overlay.draw_texture_rect(TEX_RING, t_rect, false, Color(_player_color.r, _player_color.g, _player_color.b, 0.92))

	# Converging circle breathing smoothly inward from outer_r -> target_r
	if TEX_RING != null:
		var rad: float = CultivatingQiStage.evaluate_ring_radius(outer_r, target_r, u)
		var alpha: float = clampf(u * 3.0, 0.22, 1.0)
		var sweet: float = clampf(1.0 - absf(u - 1.0) * 10.0, 0.0, 1.0)
		var ring_col: Color = _player_color.lerp(QI_GOLD, 0.40 + 0.55 * sweet)
		ring_col.a = alpha * 0.94
		var c_rect: Rect2 = Rect2(dp - Vector2(rad, rad), Vector2(rad * 2.0, rad * 2.0))
		_fx_overlay.draw_texture_rect(TEX_RING, c_rect, false, ring_col)

	# Orbiting Qi swirls on press
	if TEX_SWIRL != null and _qi_timer > 0.0:
		var prog: float = 1.0 - clampf(_qi_timer / 0.85, 0.0, 1.0)
		var alpha: float = sin(prog * PI)
		var orbit_r: float = _mat_width() * lerpf(0.24, 0.44, prog)
		var sw_sz: float = clampf(_mat_width() * 0.16, 20.0, 34.0) * (0.7 + 0.4 * alpha)
		for k: int in range(4):
			var ang: float = float(k) * (TAU * 0.25) + prog * 4.4
			var pos: Vector2 = dp + Vector2(cos(ang) * orbit_r, sin(ang) * orbit_r * 0.62 - prog * 22.0)
			var sw_rect: Rect2 = Rect2(pos - Vector2(sw_sz * 0.5, sw_sz * 0.5), Vector2(sw_sz, sw_sz))
			_fx_overlay.draw_texture_rect(TEX_SWIRL, sw_rect, false, Color(1.0, 1.0, 1.0, alpha * 0.95))


func _draw_button_indicator(w: float, h: float) -> void:
	var pressed: bool = _press_flash_timer > 0.0
	var btn_r: float = clampf(minf(w, h) * 0.095, 22.0, 32.0)
	var btn_center: Vector2 = Vector2(w - btn_r - 22.0, h - btn_r - 18.0)

	# Expanding click ring when the button is pressed
	if pressed:
		var pt: float = 1.0 - clampf(_press_flash_timer / 0.32, 0.0, 1.0)
		draw_arc(btn_center, btn_r * (1.1 + 0.85 * pt), 0.0, TAU, 20, Color(QI_GOLD.r, QI_GOLD.g, QI_GOLD.b, (1.0 - pt) * 0.90), 3.5, false)

	# Button housing / shadow base
	draw_circle(btn_center + Vector2(0.0, 5.0), btn_r + 3.0, INK_COLOR)
	var cap_y: float = 4.0 if pressed else 0.0
	var cap_col: Color = QI_GOLD if pressed else _player_color
	draw_circle(btn_center + Vector2(0.0, cap_y), btn_r, cap_col)
	draw_arc(btn_center + Vector2(0.0, cap_y), btn_r, 0.0, TAU, 20, INK_COLOR, 3.0, false)

	var txt: String = "TAP!" if pressed else "BTN"
	var txt_col: Color = INK_COLOR if pressed else Color.WHITE
	draw_string(FONT_BOLD, btn_center + Vector2(-btn_r, cap_y + 6.0), txt, HORIZONTAL_ALIGNMENT_CENTER, btn_r * 2.0, 15, txt_col)


func _seat_center() -> Vector2:
	return Vector2(maxf(size.x, 220.0) * 0.48, maxf(size.y, 180.0) * 0.62)


func _mat_width() -> float:
	return clampf(minf(maxf(size.x, 220.0), maxf(size.y, 180.0)) * 0.62, 130.0, 210.0)


func _mat_height() -> float:
	return _mat_width() * 0.56


func _target_radius() -> float:
	return clampf(_mat_width() * 0.095, 13.0, 19.0)


func _outer_radius() -> float:
	return clampf(minf(maxf(size.x, 220.0), maxf(size.y, 180.0)) * 0.43, 74.0, 132.0)


func _dantian_pos() -> Vector2:
	if _character == null:
		return _seat_center()
	return Vector2(_character.position.x, _character.position.y + DANTIAN_CHAR_LOCAL_Y * _character.scale.y)


func _sync_character() -> void:
	if _character == null:
		return
	var base_sc: float = clampf(_mat_width() / 360.0, 0.36, 0.56)
	var has_sit: bool = (
		_character.body_sprite != null
		and _character.body_sprite.sprite_frames != null
		and _character.body_sprite.sprite_frames.has_animation(&"sit")
	)
	var sx: float = base_sc if has_sit else (base_sc * 1.04)
	var sy: float = base_sc if has_sit else (base_sc * 0.90)
	var y_off: float = 0.0
	if _hop_timer > 0.0:
		var ht: float = clampf(_hop_timer / 0.24, 0.0, 1.0)
		y_off = -12.0 * sin(ht * PI)
		sx *= (1.0 - 0.06 * sin(ht * PI))
		sy *= (1.0 + 0.10 * sin(ht * PI))

	var rest_anim: StringName = &"sit" if has_sit else &"idle"
	if _character.body_sprite != null and _character.body_sprite.animation != rest_anim:
		_character.play_anim(rest_anim)

	var center: Vector2 = _seat_center()
	_character.position = Vector2(center.x, center.y + _mat_height() * 0.34 + y_off)
	_character.scale = Vector2(sx, sy)


func _emit_prompt(text: String, col: Color) -> void:
	if text == _last_prompt_text:
		return
	_last_prompt_text = text
	prompt_changed.emit(text, col)


func _ensure_nodes() -> void:
	if _character == null:
		_character = CHARACTER_SCENE.instantiate() as PartyCharacter
		_character.name = "DemoQiChar"
		_character.player_number = 0
		_character.z_index = 4
		add_child(_character)

	if _fx_overlay == null:
		_fx_overlay = Node2D.new()
		_fx_overlay.name = "DemoQiFxOverlay"
		_fx_overlay.z_index = 7
		_fx_overlay.draw.connect(_draw_foreground_fx)
		add_child(_fx_overlay)

	if _popup_label == null:
		_popup_label = Label.new()
		_popup_label.name = "DemoQiPopup"
		_popup_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_popup_label.size = Vector2(150.0, 30.0)
		_popup_label.z_index = 9
		_popup_label.visible = false
		_popup_label.add_theme_font_override("font", FONT_BOLD)
		_popup_label.add_theme_font_size_override("font_size", 22)
		_popup_label.add_theme_color_override("font_color", QI_GOLD)
		_popup_label.add_theme_color_override("font_shadow_color", Color(0.08, 0.08, 0.12, 0.92))
		_popup_label.add_theme_constant_override("shadow_offset_x", 2)
		_popup_label.add_theme_constant_override("shadow_offset_y", 2)
		add_child(_popup_label)
