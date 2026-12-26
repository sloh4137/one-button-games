class_name CuttingLogsDemo
extends Control
## Live looping Cutting Logs demo widget for the MinigameShell Title / How-to-Play screen.
##
## Matches real Cutting Logs gameplay:
##   - Player stands on the left of their neutral horizontal lane beside their chopping block.
##   - NPC thrower on the right tosses player-colored logs AND an occasional bomb along a
##     curved trajectory arc toward the chopping block.
##   - An animated arcade button in the bottom-right visibly presses "TAP!" right as each
##     log arrives (slicing it into two tumbling halves with "PERFECT +3"), and visibly
##     holds off ("WAIT!") when a bomb arcs in so it safely passes.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_BG: Texture2D = preload("res://art/background/cutting_logs_bg.png")
const TEX_LANE: Texture2D = preload("res://art/objects/cutting_logs_lane.png")
const TEX_BLOCK: Texture2D = preload("res://art/objects/cutting_logs_block.png")
const TEX_HIT_ZONE: Texture2D = preload("res://art/objects/cutting_logs_hit_zone.png")
const TEX_LOG: Texture2D = preload("res://art/objects/cutting_logs_log.png")
const TEX_LOG_HALF: Texture2D = preload("res://art/objects/cutting_logs_log_half.png")
const TEX_BOMB: Texture2D = preload("res://art/objects/cutting_logs_bomb.png")
const TEX_SLASH: Texture2D = preload("res://art/objects/cutting_logs_slash.png")
const TEX_NPC_IDLE: Texture2D = preload("res://art/objects/cutting_logs_npc_idle.png")
const TEX_NPC_THROW: Texture2D = preload("res://art/objects/cutting_logs_npc_throw.png")

const INK_COLOR: Color = Color(0.14, 0.14, 0.18, 1.0)
const LANE_BORDER: Color = Color(0.56, 0.54, 0.50, 0.90)
const COLOR_IDLE: Color = Color(0.24, 0.25, 0.30, 1.0)
const COLOR_GOLD: Color = Color("#e2b629")
const COLOR_GREEN: Color = Color("#4c9f50")
const BOMB_RED: Color = Color("#e04538")
const BOMB_GOLD: Color = Color("#f6ba3e")

## 3-throw looping demo: LOG -> LOG -> BOMB (each throw takes 1.85s end-to-end).
const THROW_CYCLE_SEC: float = 1.85
const FLIGHT_SEC: float = 1.25
const DEMO_SEQUENCE: Array[bool] = [false, false, true]  # false = LOG, true = BOMB


class DemoHalf extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var rot: float = 0.0
	var ang_vel: float = 0.0
	var size: float = 28.0
	var age: float = 0.0
	var lifetime: float = 0.52


signal prompt_changed(text: String, color: Color)

var _character: PartyCharacter = null
var _fx_overlay: Node2D = null
var _popup_label: Label = null
var _player_color: Color = Color("#ca3c25")

var _seq_index: int = 0
var _throw_t: float = 0.0
var _resolved_this_throw: bool = false
var _npc_throw_timer: float = 0.24
var _slash_timer: float = 0.0
var _lunge_timer: float = 0.0
var _press_flash_timer: float = 0.0
var _popup_age: float = 99.0
var _popup_base_pos: Vector2 = Vector2.ZERO
var _halves: Array[DemoHalf] = []
var _last_prompt_text: String = ""


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_emit_prompt("Tap on the beat to slice logs!", COLOR_IDLE)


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
	_throw_t += dt

	var is_bomb: bool = DEMO_SEQUENCE[_seq_index]

	# Mid-flight prompt cue so players clearly read LOG vs BOMB before arrival
	if _throw_t < 0.15 and not _resolved_this_throw:
		if is_bomb:
			_emit_prompt("BOMB incoming — DON'T tap!", BOMB_RED)
		else:
			_emit_prompt("Watch your arc — get ready to tap!", COLOR_IDLE)

	# Trigger resolution right when projectile reaches the chopping block (u == 1.0)
	if not _resolved_this_throw and _throw_t >= FLIGHT_SEC:
		_resolved_this_throw = true
		var hit_pos: Vector2 = _hit_zone_pos()
		if is_bomb:
			_show_popup("SAFE!", hit_pos + Vector2(0.0, -34.0), COLOR_GREEN)
			_emit_prompt("Dodged the bomb! (-1 pt avoided)", COLOR_GREEN)
		else:
			_slash_timer = 0.18
			_lunge_timer = 0.16
			_press_flash_timer = 0.30
			_spawn_sliced_halves(hit_pos)
			_show_popup("PERFECT +3", hit_pos + Vector2(0.0, -34.0), COLOR_GOLD)
			_emit_prompt("TAP!  (Slice on the beat)", COLOR_GOLD)
			if _character != null:
				_character.play_anim(&"jump")

	# Advance to next throw in the sequence
	if _throw_t >= THROW_CYCLE_SEC:
		_throw_t -= THROW_CYCLE_SEC
		_seq_index = (_seq_index + 1) % DEMO_SEQUENCE.size()
		_resolved_this_throw = false
		_npc_throw_timer = 0.24

	if _npc_throw_timer > 0.0:
		_npc_throw_timer = maxf(0.0, _npc_throw_timer - dt)
	if _slash_timer > 0.0:
		_slash_timer = maxf(0.0, _slash_timer - dt)
	if _lunge_timer > 0.0:
		_lunge_timer = maxf(0.0, _lunge_timer - dt)
	if _press_flash_timer > 0.0:
		_press_flash_timer = maxf(0.0, _press_flash_timer - dt)

	# Step sliced halves
	for i: int in range(_halves.size() - 1, -1, -1):
		var h: DemoHalf = _halves[i]
		h.age += dt
		if h.age >= h.lifetime:
			_halves.remove_at(i)
		else:
			h.vel.y += 680.0 * dt
			h.pos += h.vel * dt
			h.rot += h.ang_vel * dt

	# Step floating judgment label
	if _popup_label != null and _popup_label.visible:
		_popup_age += dt
		if _popup_age >= 0.72:
			_popup_label.visible = false
		else:
			var pt: float = _popup_age / 0.72
			_popup_label.position = _popup_base_pos + Vector2(0.0, -24.0 * pt)
			_popup_label.modulate.a = clampf(1.0 - pt * pt, 0.0, 1.0)

	_sync_character()
	queue_redraw()
	if _fx_overlay != null:
		_fx_overlay.queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 180.0)
	var h: float = maxf(size.y, 160.0)
	var lane_y: float = _lane_center_y()
	var lane_h: float = _lane_height()
	var hit_pos: Vector2 = _hit_zone_pos()
	var npc_pos: Vector2 = _npc_pos()
	var beat_phase: float = fposmod((_throw_t / FLIGHT_SEC) * 4.0, 1.0)
	var beat_pulse: float = pow(maxf(0.0, 1.0 - beat_phase * 2.8), 2.0)

	# 1. Dojo background
	if TEX_BG != null:
		draw_texture_rect(TEX_BG, Rect2(0.0, 0.0, w, h), false, Color.WHITE)
	else:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.95, 0.93, 0.89, 1.0), true)

	# 2. Neutral horizontal player lane strip
	var strip_rect: Rect2 = Rect2(12.0, lane_y - lane_h * 0.5, maxf(100.0, npc_pos.x - 54.0), lane_h)
	if TEX_LANE != null:
		draw_texture_rect(TEX_LANE, strip_rect, false, Color.WHITE)
	else:
		draw_rect(strip_rect, Color(0.97, 0.96, 0.94, 1.0), true)
	draw_rect(strip_rect, LANE_BORDER, false, 2.0)

	# 3. Chopping block + pulsing hit-zone
	var block_sz: float = clampf(lane_h * 0.50, 36.0, 56.0)
	var block_rect: Rect2 = Rect2(hit_pos.x - block_sz * 0.5, lane_y + lane_h * 0.36 - block_sz * 0.78, block_sz, block_sz * 0.85)
	if TEX_BLOCK != null:
		draw_texture_rect(TEX_BLOCK, block_rect, false, Color.WHITE)

	var zone_sz: float = clampf(lane_h * 0.56, 40.0, 62.0) * (1.0 + 0.09 * beat_pulse)
	if TEX_HIT_ZONE != null:
		draw_texture_rect(TEX_HIT_ZONE, Rect2(hit_pos - Vector2(zone_sz * 0.5, zone_sz * 0.5), Vector2(zone_sz, zone_sz)), false, _player_color.lightened(0.10))
	draw_arc(hit_pos, zone_sz * 0.42, 0.0, TAU, 18, Color(_player_color.r, _player_color.g, _player_color.b, 0.75), 2.5, false)

	# 4. NPC Thrower on the right
	var throwing: bool = _npc_throw_timer > 0.0
	var npc_tex: Texture2D = TEX_NPC_THROW if throwing else TEX_NPC_IDLE
	var npc_w: float = clampf(w * 0.16, 52.0, 82.0)
	var npc_h: float = npc_w * 1.48
	var draw_npc_pos: Vector2 = npc_pos + Vector2(-6.0 if throwing else 0.0, -4.0 * beat_pulse)
	if npc_tex != null:
		draw_texture_rect(npc_tex, Rect2(draw_npc_pos.x - npc_w * 0.5, draw_npc_pos.y - npc_h * 0.5, npc_w, npc_h), false, Color.WHITE)

	# 5. Animated button indicator in bottom-right showing TAP vs WAIT (for bombs)
	_draw_button_indicator(w, h)

	# 6. Crisp sketchy border
	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _draw_foreground_fx() -> void:
	if _fx_overlay == null:
		return
	var is_bomb: bool = DEMO_SEQUENCE[_seq_index]
	var u: float = _throw_t / FLIGHT_SEC
	var start_pos: Vector2 = _npc_hand_pos()
	var target_pos: Vector2 = _hit_zone_pos()
	var arc_h: float = clampf(maxf(size.y, 160.0) * 0.28, 42.0, 78.0)

	# Draw dashed parabolic arc & projectile while in flight (or slightly past for dodged bomb)
	var show_proj: bool = (u <= 1.0) or (is_bomb and u <= 1.28)
	if show_proj:
		var fade_out: float = 1.0 if u <= 1.0 else clampf(1.0 - (u - 1.0) / 0.28, 0.0, 1.0)
		const STEPS: int = 12
		for s: int in range(0, STEPS, 2):
			var u0: float = float(s) / float(STEPS)
			var u1: float = float(s + 1) / float(STEPS)
			var p0: Vector2 = CuttingLogsPod.evaluate_throw_arc(start_pos, target_pos, u0, arc_h)
			var p1: Vector2 = CuttingLogsPod.evaluate_throw_arc(start_pos, target_pos, u1, arc_h)
			var ahead: bool = u0 >= maxf(0.0, u - 0.06)
			var base_c: Color = BOMB_RED if (is_bomb and ((s >> 1) % 2) == 0) else _player_color
			var alpha: float = (0.88 if ahead else 0.28) * fade_out
			_fx_overlay.draw_line(p0, p1, Color(base_c.r, base_c.g, base_c.b, alpha), 3.8 if ahead else 2.2, false)

		if u >= 0.0 and u <= 1.06:
			var ring_r: float = lerpf(16.0, 44.0, clampf(1.0 - u, 0.0, 1.0))
			var ring_col: Color = BOMB_RED if is_bomb else _player_color
			_fx_overlay.draw_arc(target_pos, ring_r, 0.0, TAU, 16, Color(ring_col.r, ring_col.g, ring_col.b, 0.88 * fade_out), 3.0, false)

		var pos: Vector2 = CuttingLogsPod.evaluate_throw_arc(start_pos, target_pos, u, arc_h)
		if is_bomb:
			var b_sz: float = clampf(_lane_height() * 0.54, 36.0, 54.0)
			var pulse_r: float = b_sz * (0.58 + 0.08 * sin(_throw_t * 22.0))
			_fx_overlay.draw_circle(pos, pulse_r, Color(BOMB_RED.r, BOMB_RED.g, BOMB_RED.b, 0.24 * fade_out))
			_fx_overlay.draw_arc(pos, pulse_r, 0.0, TAU, 16, Color(BOMB_GOLD.r, BOMB_GOLD.g, BOMB_GOLD.b, 0.85 * fade_out), 2.5, false)
			_fx_overlay.draw_set_transform(pos, -u * TAU * 0.75, Vector2.ONE)
			if TEX_BOMB != null:
				_fx_overlay.draw_texture_rect(TEX_BOMB, Rect2(-b_sz * 0.5, -b_sz * 0.5, b_sz, b_sz), false, Color(1.0, 1.0, 1.0, fade_out))
			_fx_overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			var log_w: float = clampf(_lane_height() * 0.66, 44.0, 64.0)
			var log_h: float = log_w * 0.64
			_fx_overlay.draw_set_transform(pos, -u * TAU * 1.1, Vector2.ONE)
			if TEX_LOG != null:
				_fx_overlay.draw_texture_rect(TEX_LOG, Rect2(-log_w * 0.5, -log_h * 0.5, log_w, log_h), false, Color(_player_color.r, _player_color.g, _player_color.b, fade_out))
			_fx_overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Sword slash flash on log slice
	if _slash_timer > 0.0 and TEX_SLASH != null:
		var t_sl: float = clampf(_slash_timer / 0.18, 0.0, 1.0)
		var sl_sz: float = clampf(_lane_height() * 0.84, 54.0, 92.0) * (1.14 - 0.14 * t_sl)
		var sl_col: Color = _player_color.lightened(0.28)
		sl_col.a = t_sl
		_fx_overlay.draw_texture_rect(TEX_SLASH, Rect2(target_pos - Vector2(sl_sz * 0.5, sl_sz * 0.5), Vector2(sl_sz, sl_sz)), false, sl_col)

	# Tumbling sliced log halves matching player color
	if not _halves.is_empty():
		for h: DemoHalf in _halves:
			var alpha: float = clampf(1.0 - (h.age / maxf(0.01, h.lifetime)), 0.0, 1.0)
			_fx_overlay.draw_set_transform(h.pos, h.rot, Vector2.ONE)
			var r: Rect2 = Rect2(-h.size * 0.5, -h.size * 0.5, h.size, h.size)
			if TEX_LOG_HALF != null:
				_fx_overlay.draw_texture_rect(TEX_LOG_HALF, r, false, Color(_player_color.r, _player_color.g, _player_color.b, alpha))
		_fx_overlay.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_button_indicator(w: float, h: float) -> void:
	var is_bomb: bool = DEMO_SEQUENCE[_seq_index]
	var pressed: bool = _press_flash_timer > 0.0
	var btn_r: float = clampf(minf(w, h) * 0.095, 22.0, 30.0)
	var btn_center: Vector2 = Vector2(w - btn_r - 20.0, h - btn_r - 16.0)

	if pressed:
		var pt: float = 1.0 - clampf(_press_flash_timer / 0.30, 0.0, 1.0)
		draw_arc(btn_center, btn_r * (1.1 + 0.85 * pt), 0.0, TAU, 20, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, (1.0 - pt) * 0.90), 3.5, false)

	draw_circle(btn_center + Vector2(0.0, 5.0), btn_r + 3.0, INK_COLOR)
	var cap_y: float = 4.0 if pressed else 0.0
	var cap_col: Color = COLOR_GOLD if pressed else (Color(0.45, 0.46, 0.50, 1.0) if is_bomb else _player_color)
	draw_circle(btn_center + Vector2(0.0, cap_y), btn_r, cap_col)
	draw_arc(btn_center + Vector2(0.0, cap_y), btn_r, 0.0, TAU, 20, INK_COLOR, 3.0, false)

	var txt: String = "TAP!" if pressed else ("WAIT" if is_bomb else "BTN")
	var txt_col: Color = INK_COLOR if pressed else Color.WHITE
	draw_string(FONT_BOLD, btn_center + Vector2(-btn_r, cap_y + 6.0), txt, HORIZONTAL_ALIGNMENT_CENTER, btn_r * 2.0, 14, txt_col)


func _lane_center_y() -> float:
	return maxf(size.y, 160.0) * 0.64


func _lane_height() -> float:
	return clampf(maxf(size.y, 160.0) * 0.42, 74.0, 114.0)


func _char_x() -> float:
	return maxf(size.x, 220.0) * 0.16


func _hit_zone_pos() -> Vector2:
	return Vector2(maxf(size.x, 220.0) * 0.34, _lane_center_y() + _lane_height() * 0.04)


func _npc_pos() -> Vector2:
	return Vector2(maxf(size.x, 220.0) * 0.85, _lane_center_y() - _lane_height() * 0.14)


func _npc_hand_pos() -> Vector2:
	return _npc_pos() + Vector2(-28.0, -18.0)


func _sync_character() -> void:
	if _character == null:
		return
	var base_sc: float = clampf(_lane_height() / 245.0, 0.30, 0.46)
	var feet_y: float = _lane_center_y() + _lane_height() * 0.40
	var x_off: float = 0.0
	var y_off: float = 0.0
	var sx: float = base_sc
	var sy: float = base_sc

	if _lunge_timer > 0.0:
		var lt: float = _lunge_timer / 0.16
		x_off = 14.0 * sin(lt * PI)
		y_off = -6.0 * sin(lt * PI)
		sx = base_sc * (1.0 + 0.12 * lt)
		sy = base_sc * (1.0 - 0.08 * lt)
	else:
		if _character.body_sprite != null and _character.body_sprite.animation != &"idle":
			_character.play_anim(&"idle")

	_character.set_facing(false)
	_character.position = Vector2(_char_x() + x_off, feet_y + y_off)
	_character.scale = Vector2(sx, sy)


func _spawn_sliced_halves(origin: Vector2) -> void:
	for dir: int in [-1, 1]:
		var h: DemoHalf = DemoHalf.new()
		h.pos = origin + Vector2(float(dir) * 6.0, -4.0)
		h.vel = Vector2(float(dir) * 76.0 - 18.0, -175.0 - (22.0 if dir < 0 else 0.0))
		h.rot = 0.0
		h.ang_vel = float(dir) * 9.5
		h.size = 26.0
		h.lifetime = 0.52
		_halves.append(h)


func _show_popup(text: String, pos: Vector2, col: Color) -> void:
	if _popup_label == null:
		return
	_popup_label.text = text
	_popup_label.add_theme_color_override("font_color", col)
	_popup_base_pos = pos - Vector2(75.0, 14.0)
	_popup_label.position = _popup_base_pos
	_popup_label.modulate.a = 1.0
	_popup_label.visible = true
	_popup_age = 0.0


func _emit_prompt(text: String, col: Color) -> void:
	if text == _last_prompt_text:
		return
	_last_prompt_text = text
	prompt_changed.emit(text, col)


func _ensure_nodes() -> void:
	if _character == null:
		_character = CHARACTER_SCENE.instantiate() as PartyCharacter
		_character.name = "DemoLogChar"
		_character.player_number = 0
		_character.z_index = 4
		add_child(_character)

	if _fx_overlay == null:
		_fx_overlay = Node2D.new()
		_fx_overlay.name = "DemoLogFxOverlay"
		_fx_overlay.z_index = 7
		_fx_overlay.draw.connect(_draw_foreground_fx)
		add_child(_fx_overlay)

	if _popup_label == null:
		_popup_label = Label.new()
		_popup_label.name = "DemoLogPopup"
		_popup_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_popup_label.size = Vector2(150.0, 30.0)
		_popup_label.z_index = 9
		_popup_label.visible = false
		_popup_label.add_theme_font_override("font", FONT_BOLD)
		_popup_label.add_theme_font_size_override("font_size", 20)
		_popup_label.add_theme_color_override("font_color", COLOR_GOLD)
		_popup_label.add_theme_color_override("font_shadow_color", Color(0.08, 0.08, 0.12, 0.92))
		_popup_label.add_theme_constant_override("shadow_offset_x", 2)
		_popup_label.add_theme_constant_override("shadow_offset_y", 2)
		add_child(_popup_label)
