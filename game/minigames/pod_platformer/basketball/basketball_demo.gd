class_name BasketballDemo
extends Control
## Live looping Post-Celebration Basketball demo widget for MinigameShell's Title screen.
##
## Demonstrates the upgraded G13 gameplay loop:
##   1. Quick-tap Pump Fake (P4) baits a defending Steal Lunge into a WHIFF!
##   2. Attacker jumps (P3 ▲) cleanly over the recovering rival into the +1 HOT ZONE!
##   3. Holding P4 charges the Power Meter + short launch arrow (no full arc!) with slow feet.
##   4. Releasing sinks a +3 HOT ZONE swish, followed by a jump body-block demo!

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_COURT_BG: Texture2D = preload("res://art/background/bball_court_bg.png")
const TEX_LION_VEHICLE: Texture2D = preload("res://art/objects/pod_lion_vehicle.png")
const TEX_BALL: Texture2D = preload("res://art/objects/bball_ball.png")
const TEX_HOOP_RIGHT: Texture2D = preload("res://art/objects/bball_hoop_right.png")
const TEX_SWIPE_FX: Texture2D = preload("res://art/objects/bball_swipe_fx.png")

const INK_COLOR: Color = Color(0.12, 0.13, 0.18, 1.0)
const COLOR_GOLD: Color = Color("#e2b629")
const COLOR_GREEN: Color = Color("#45b854")
const COLOR_CORAL: Color = Color("#ca3c25")
const COLOR_BLUE: Color = Color("#4d7298")
const COLOR_CYAN: Color = Color("#56e0f5")

const LOOP_DURATION_SEC: float = 7.40
const DEMO_COLORS: Array[Color] = [
	Color("#ca3c25"),
	Color("#4d7298"),
	Color("#7fb069"),
	Color("#e2b629"),
]

signal prompt_changed(text: String, color: Color)


class DemoForeground extends Control:
	var demo: BasketballDemo = null

	func _draw() -> void:
		if demo != null:
			demo._draw_foreground_overlay(self)


var _chars: Array[PartyCharacter] = []
var _fg: DemoForeground = null
var _hat_tex: Texture2D = null
var _t: float = 0.0
var _last_prompt: String = ""

var _atk_x: float = 0.22
var _atk_y: float = 0.80
var _def_x: float = 0.44
var _def_y: float = 0.80
var _held_roles: Array[bool] = [false, false, false, false]
var _has_ball: bool = true
var _is_charging: bool = false
var _power_val: float = 0.0
var _ball_flying: bool = false
var _ball_norm: Vector2 = Vector2(0.24, 0.72)
var _show_fake: bool = false
var _show_whiff: bool = false
var _show_swish: bool = false
var _show_block: bool = false


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_emit_prompt("Quick-tap P4 to PUMP FAKE & bait steals!", COLOR_GOLD)


func setup_player(sample_player: Player) -> void:
	_ensure_nodes()
	var hat_id: String = sample_player.hat_id if (sample_player != null and sample_player.hat_id != "") else "party"
	_hat_tex = Players.get_hat_texture(hat_id) if Players != null else null
	for i: int in range(_chars.size()):
		var ch: PartyCharacter = _chars[i]
		ch.player_color = DEMO_COLORS[i % DEMO_COLORS.size()]
		if _hat_tex != null:
			ch.hat_texture = _hat_tex
		else:
			ch.set_hat_by_name("party")
		ch.player_number = 0
		ch.play_anim(&"idle")
	_sync_characters()


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_t += dt
	if _t >= LOOP_DURATION_SEC:
		_t = 0.0

	_held_roles.fill(false)
	_has_ball = true
	_is_charging = false
	_power_val = 0.0
	_ball_flying = false
	_show_fake = false
	_show_whiff = false
	_show_swish = false
	_show_block = false
	_def_x = 0.44
	_def_y = 0.80

	if _t < 1.25:
		# Quick-tap Pump Fake baits the rival into a whiffed steal lunge!
		var u: float = _t / 1.25
		_atk_x = 0.24
		_atk_y = 0.80
		_held_roles[3] = u < 0.22
		_show_fake = u >= 0.15 and u < 0.65
		_def_x = lerpf(0.48, 0.36, minf(1.0, maxf(0.0, (u - 0.32) * 2.4)))
		_show_whiff = u >= 0.50
		_emit_prompt("Tap P4 = PUMP FAKE! Bait steal lunges!", COLOR_GOLD)
	elif _t < 2.35:
		# Jump cleanly over the whiffed rival into the glowing +1 HOT ZONE!
		var u: float = (_t - 1.25) / 1.10
		_atk_x = lerpf(0.24, 0.60, u)
		_atk_y = 0.80 - sin(u * PI) * 0.29
		_def_x = 0.36
		_show_whiff = u < 0.35
		_held_roles[1] = true
		_held_roles[2] = u < 0.72
		_emit_prompt("P3 ▲ JUMP over rivals into the 3PT HOT ZONE!", COLOR_GREEN)
	elif _t < 3.90:
		# Hold P4 to charge Power Meter + short launch arrow (slow feet, no full arc!)
		var u: float = (_t - 2.35) / 1.55
		_atk_x = 0.60
		_atk_y = 0.80
		_def_x = lerpf(0.36, 0.46, u)
		_held_roles[3] = true
		_is_charging = true
		_power_val = lerpf(0.05, 0.48, u)
		_emit_prompt("HOLD P4 to charge Power Meter + launch arrow!", COLOR_CORAL)
	elif _t < 4.95:
		# Release -> basketball arcs into the hoop!
		var u: float = (_t - 3.90) / 1.05
		_atk_x = 0.60
		_atk_y = 0.80
		_def_x = 0.46
		_has_ball = false
		_ball_flying = true
		var p0: Vector2 = Vector2(0.67, 0.68)
		var rim: Vector2 = Vector2(0.86, 0.48)
		_ball_norm = Vector2(
			lerpf(p0.x, rim.x, u),
			lerpf(p0.y, rim.y, u) - sin(u * PI) * 0.30,
		)
		_emit_prompt("RELEASE at the right power to score!", COLOR_CORAL)
	elif _t < 5.95:
		var u: float = (_t - 4.95) / 1.00
		_atk_x = 0.60
		_atk_y = 0.80
		_def_x = 0.46
		_has_ball = false
		_ball_flying = true
		_ball_norm = Vector2(0.86, lerpf(0.48, 0.76, u))
		_show_swish = true
		_emit_prompt("HOT ZONE! +3  ·  Normal baskets = +2!", COLOR_GOLD)
	else:
		# Show defending Jump Body-Block!
		var u: float = (_t - 5.95) / 1.45
		_atk_x = 0.24
		_atk_y = 0.80
		_def_x = 0.54
		_def_y = 0.80 - sin(clampf(u * 1.2, 0.0, 1.0) * PI) * 0.26
		_has_ball = false
		_ball_flying = true
		_held_roles[2] = u < 0.65
		_show_block = u >= 0.40 and u < 0.85
		if u < 0.42:
			_ball_norm = Vector2(lerpf(0.32, 0.52, u / 0.42), lerpf(0.66, 0.48, u / 0.42))
		else:
			var bu: float = (u - 0.42) / 0.58
			_ball_norm = Vector2(lerpf(0.52, 0.34, bu), lerpf(0.48, 0.66, bu) - sin(bu * PI) * 0.10)
		_emit_prompt("Defending? Jump (▲) to BODY-BLOCK shots!", COLOR_CORAL)

	_sync_characters()
	queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)

	if TEX_COURT_BG != null:
		draw_texture_rect(TEX_COURT_BG, Rect2(0.0, 0.0, w, h), false, Color.WHITE)
	else:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.93, 0.89, 0.82, 1.0), true)

	# Stationary 2D 3PT Hot Zone box (with vertical bounds!)
	var hz_x: float = w * 0.52
	var hz_w: float = w * 0.18
	var hz_y: float = h * 0.80
	var hz_box: Rect2 = Rect2(hz_x, hz_y - h * 0.30, hz_w, h * 0.30)
	draw_rect(hz_box, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.16), true)
	draw_rect(hz_box, COLOR_GOLD, false, 2.5)
	draw_rect(Rect2(hz_x, hz_y, hz_w, h - hz_y), Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.34), true)
	draw_string(FONT_BOLD, Vector2(hz_x, hz_y + 15.0), "3PT HOT", HORIZONTAL_ALIGNMENT_CENTER, hz_w, 11, COLOR_GOLD)

	# Right hoop
	var rim_pos: Vector2 = Vector2(w * 0.86, h * 0.48)
	var hoop_w: float = clampf(w * 0.18, 60.0, 88.0)
	var hoop_h: float = hoop_w * 1.5
	if TEX_HOOP_RIGHT != null:
		draw_texture_rect(TEX_HOOP_RIGHT, Rect2(rim_pos.x - hoop_w * 0.42, rim_pos.y - hoop_h * 0.46, hoop_w, hoop_h), false, Color.WHITE)

	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _draw_foreground_overlay(canvas: Control) -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var atk_pos: Vector2 = Vector2(_atk_x * w, _atk_y * h)
	var def_pos: Vector2 = Vector2(_def_x * w, _def_y * h)
	var lion_w: float = clampf(w * 0.23, 76.0, 108.0)
	var lion_h: float = lion_w * (288.0 / 512.0)

	# Defender pod (Cobalt rival facing left)
	if TEX_LION_VEHICLE != null:
		canvas.draw_set_transform(Vector2(def_pos.x, def_pos.y - lion_h * 0.5 + 3.0), 0.0, Vector2(-1.0, 1.0))
		canvas.draw_texture_rect(TEX_LION_VEHICLE, Rect2(-lion_w * 0.5, -lion_h * 0.5, lion_w, lion_h), false, Color(0.76, 0.86, 1.0, 1.0))
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	canvas.draw_rect(Rect2(def_pos.x - 28.0, def_pos.y - lion_h - 14.0, 56.0, 18.0), BasketballRules.TEAM_COLOR_RIGHT, true)
	canvas.draw_string(FONT_BOLD, Vector2(def_pos.x - 28.0, def_pos.y - lion_h - 1.0), "RIVAL", HORIZONTAL_ALIGNMENT_CENTER, 56.0, 11, Color.WHITE)

	if _show_whiff:
		canvas.draw_string_outline(FONT_BOLD, Vector2(def_pos.x - 42.0, def_pos.y - lion_h - 22.0), "WHIFF!", HORIZONTAL_ALIGNMENT_CENTER, 84.0, 14, 4, INK_COLOR)
		canvas.draw_string(FONT_BOLD, Vector2(def_pos.x - 42.0, def_pos.y - lion_h - 22.0), "WHIFF!", HORIZONTAL_ALIGNMENT_CENTER, 84.0, 14, Color(1.0, 0.56, 0.38, 1.0))

	# Attacker lion overlay
	if TEX_LION_VEHICLE != null:
		canvas.draw_texture_rect(TEX_LION_VEHICLE, Rect2(atk_pos.x - lion_w * 0.5, atk_pos.y - lion_h + 3.0, lion_w, lion_h), false, Color.WHITE)
	if _hat_tex != null:
		var hat_sz: float = lion_w * 0.36
		var hat_pos: Vector2 = atk_pos + Vector2(lion_w * 0.316, -lion_h * 0.85 + 3.0)
		var hat_rect: Rect2 = Players.get_hat_head_draw_rect(_hat_tex, hat_sz, hat_pos + Vector2(0.0, -hat_sz * 0.03))
		canvas.draw_texture_rect(_hat_tex, hat_rect, false, Color.WHITE)

	var ball_hold: Vector2 = atk_pos + Vector2(lion_w * 0.46, -lion_h * 0.52 - (16.0 if _show_fake else 0.0))

	# Pump Fake callout & ring
	if _show_fake:
		canvas.draw_arc(ball_hold, 18.0, 0.0, TAU, 18, COLOR_GOLD, 2.5, true)
		canvas.draw_string_outline(FONT_BOLD, Vector2(ball_hold.x - 40.0, ball_hold.y - 22.0), "FAKE!", HORIZONTAL_ALIGNMENT_CENTER, 80.0, 14, 4, INK_COLOR)
		canvas.draw_string(FONT_BOLD, Vector2(ball_hold.x - 40.0, ball_hold.y - 22.0), "FAKE!", HORIZONTAL_ALIGNMENT_CENTER, 80.0, 14, COLOR_GOLD)

	# Short launch arrow + Power Meter while charging (NO full dotted parabola!)
	if _is_charging:
		var dir: Vector2 = Vector2(cos(deg_to_rad(65.0)), -sin(deg_to_rad(65.0)))
		var arrow_len: float = lerpf(28.0, 62.0, _power_val)
		var tip: Vector2 = ball_hold + dir * arrow_len
		var perp: Vector2 = Vector2(-dir.y, dir.x)
		var col: Color = COLOR_GOLD.lerp(Color(1.0, 0.35, 0.16, 1.0), _power_val)
		canvas.draw_line(ball_hold, tip, INK_COLOR, 7.0, true)
		canvas.draw_line(ball_hold, tip, col, 4.0, true)
		canvas.draw_colored_polygon(PackedVector2Array([tip + dir * 2.0, tip - dir * 10.0 + perp * 7.0, tip - dir * 10.0 - perp * 7.0]), col)

		# Compact Power Meter above lion
		var bw: float = 64.0
		var bh: float = 10.0
		var br: Rect2 = Rect2(atk_pos.x - bw * 0.5, atk_pos.y - lion_h - 24.0, bw, bh)
		canvas.draw_rect(br, INK_COLOR, true)
		canvas.draw_rect(Rect2(br.position + Vector2(1.5, 1.5), Vector2((bw - 3.0) * _power_val, bh - 3.0)), col, true)
		canvas.draw_rect(br, Color.WHITE, false, 1.5)

	# Held or flying basketball
	var b_pos: Vector2 = ball_hold if _has_ball else Vector2(_ball_norm.x * w, _ball_norm.y * h)
	if _has_ball or _ball_flying:
		var b_sz: float = clampf(minf(w, h) * 0.095, 18.0, 26.0)
		if TEX_BALL != null:
			canvas.draw_texture_rect(TEX_BALL, Rect2(b_pos - Vector2(b_sz, b_sz) * 0.5, Vector2(b_sz, b_sz)), false, Color.WHITE)

	# Hot Zone Swish callout
	var rim_pos: Vector2 = Vector2(w * 0.86, h * 0.48)
	if _show_swish:
		canvas.draw_arc(rim_pos, 24.0, 0.0, TAU, 18, COLOR_GOLD, 3.0, true)
		canvas.draw_string_outline(FONT_BOLD, Vector2(rim_pos.x - 80.0, rim_pos.y - 26.0), "HOT ZONE! +3", HORIZONTAL_ALIGNMENT_CENTER, 160.0, 17, 4, INK_COLOR)
		canvas.draw_string(FONT_BOLD, Vector2(rim_pos.x - 80.0, rim_pos.y - 26.0), "HOT ZONE! +3", HORIZONTAL_ALIGNMENT_CENTER, 160.0, 17, COLOR_GOLD)

	# Jump Body-Block callout
	if _show_block:
		var blk_p: Vector2 = def_pos + Vector2(-lion_w * 0.20, -lion_h * 0.80)
		canvas.draw_circle(blk_p, 16.0, Color(1.0, 0.55, 0.35, 0.45))
		canvas.draw_string_outline(FONT_BOLD, Vector2(blk_p.x - 55.0, blk_p.y - 22.0), "BLOCKED!", HORIZONTAL_ALIGNMENT_CENTER, 110.0, 16, 4, INK_COLOR)
		canvas.draw_string(FONT_BOLD, Vector2(blk_p.x - 55.0, blk_p.y - 22.0), "BLOCKED!", HORIZONTAL_ALIGNMENT_CENTER, 110.0, 16, COLOR_CORAL)

	# 4 mini arcade role buttons along bottom edge
	var btn_r: float = clampf(minf(w, h) * 0.068, 14.0, 20.0)
	var spacing: float = btn_r * 2.65
	var start_x: float = w * 0.5 - spacing * 1.5
	var by: float = h - btn_r - 7.0
	var labels: Array[String] = ["◀", "▶", "▲", "O"]
	for i: int in range(4):
		var c: Vector2 = Vector2(start_x + float(i) * spacing, by)
		var held: bool = _held_roles[i]
		canvas.draw_circle(c + Vector2(0.0, 3.0), btn_r + 2.0, INK_COLOR)
		var cap_y: float = 3.0 if held else 0.0
		var col: Color = DEMO_COLORS[i] if held else Color(0.42, 0.43, 0.48, 1.0)
		canvas.draw_circle(c + Vector2(0.0, cap_y), btn_r, col)
		canvas.draw_arc(c + Vector2(0.0, cap_y), btn_r, 0.0, TAU, 18, INK_COLOR, 2.2, false)
		canvas.draw_string(FONT_BOLD, c + Vector2(-btn_r, cap_y + 5.0), labels[i], HORIZONTAL_ALIGNMENT_CENTER, btn_r * 2.0, 12, Color.WHITE)


func _sync_characters() -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var atk_pos: Vector2 = Vector2(_atk_x * w, _atk_y * h)
	var lion_w: float = clampf(w * 0.23, 76.0, 108.0)
	var sc: float = clampf(lion_w / 560.0, 0.14, 0.22)
	var anim: StringName = &"idle"
	if _atk_y < 0.78:
		anim = &"jump"
	elif _held_roles[1]:
		anim = &"run"

	for i: int in range(_chars.size()):
		var ch: PartyCharacter = _chars[i]
		var frac_x: float = (float(i) - 1.5) * 0.205
		ch.position = atk_pos + Vector2(frac_x * lion_w, 0.0)
		ch.scale = Vector2(sc, sc)
		ch.set_facing(false)
		if ch.body_sprite != null and ch.body_sprite.animation != anim:
			ch.play_anim(anim)
	if _fg != null:
		_fg.queue_redraw()


func _emit_prompt(text: String, col: Color) -> void:
	if text == _last_prompt:
		return
	_last_prompt = text
	prompt_changed.emit(text, col)


func _ensure_nodes() -> void:
	if _chars.is_empty():
		for i: int in range(4):
			var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
			ch.name = "DemoSeat_%d" % i
			ch.player_number = 0
			add_child(ch)
			_chars.append(ch)
	if _fg == null:
		_fg = DemoForeground.new()
		_fg.name = "DemoForeground"
		_fg.demo = self
		_fg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_fg)
