class_name PodTargetArenaDemo
extends Control
## Live looping Lion Target Arena demo widget for MinigameShell's How-to-Play screen.
##
## Demonstrates the full 4-player cooperative pod loop:
##   1. P2 (▶) moves right & P3 (▲) jumps onto a platform while 3 swords circle the lion's head.
##   2. P4 (⚔) holds to sweep the aiming ray — circling stops, swords tilt along the ray,
##      and the next sword to fire highlights in gold.
##   3. P4 releases — the sword shoots forward, breaks the target, and enters its Qi-forming
##      recharge animation while a new target forms across the arena!

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_ARENA_BG: Texture2D = preload("res://art/background/pod_arena_bg.png")
const TEX_GROUND: Texture2D = preload("res://art/objects/pod_ground.png")
const TEX_PLATFORM: Texture2D = preload("res://art/objects/pod_platform.png")
const TEX_LION_VEHICLE: Texture2D = preload("res://art/objects/pod_lion_vehicle.png")
const TEX_SWORD_IDLE: Texture2D = preload("res://art/objects/pod_sword_idle.png")
const TEX_SWORD_SHOOT_01: Texture2D = preload("res://art/objects/pod_sword_shoot_01.png")
const TEX_SWORD_SHOOT_02: Texture2D = preload("res://art/objects/pod_sword_shoot_02.png")
const TEX_QI_01: Texture2D = preload("res://art/objects/pod_sword_qi_01.png")
const TEX_QI_02: Texture2D = preload("res://art/objects/pod_sword_qi_02.png")
const TEX_QI_03: Texture2D = preload("res://art/objects/pod_sword_qi_03.png")
const TEX_TARGET_FORM_01: Texture2D = preload("res://art/objects/pod_target_form_01.png")
const TEX_TARGET_FORM_02: Texture2D = preload("res://art/objects/pod_target_form_02.png")
const TEX_TARGET_FORM_03: Texture2D = preload("res://art/objects/pod_target_form_03.png")
const TEX_TARGET_IDLE: Texture2D = preload("res://art/objects/pod_target_idle.png")
const TEX_TARGET_BREAK_01: Texture2D = preload("res://art/objects/pod_target_break_01.png")
const TEX_TARGET_BREAK_02: Texture2D = preload("res://art/objects/pod_target_break_02.png")
const TEX_TARGET_BREAK_03: Texture2D = preload("res://art/objects/pod_target_break_03.png")

const INK_COLOR: Color = Color(0.12, 0.13, 0.18, 1.0)
const COLOR_GOLD: Color = Color("#e2b629")
const COLOR_GREEN: Color = Color("#45b854")
const COLOR_CORAL: Color = Color("#ca3c25")
const COLOR_BLUE: Color = Color("#4d7298")
const COLOR_QI: Color = Color("#6ce0f2")

const LOOP_DURATION_SEC: float = 6.20
const DEMO_COLORS: Array[Color] = [
	Color("#ca3c25"),
	Color("#4d7298"),
	Color("#7fb069"),
	Color("#e2b629"),
]

signal prompt_changed(text: String, color: Color)


class DemoForeground extends Control:
	var demo: PodTargetArenaDemo = null

	func _draw() -> void:
		if demo != null:
			demo._draw_foreground_overlay(self)


var _chars: Array[PartyCharacter] = []
var _fg: DemoForeground = null
var _hat_tex: Texture2D = null
var _t: float = 0.0
var _orbit_phase: float = 0.0
var _last_prompt: String = ""

# Scripted pod state in normalized [0..1] demo canvas coordinates
var _pod_x: float = 0.24
var _pod_y: float = 0.78
var _facing: int = 1
var _held_roles: Array[bool] = [false, false, false, false]
var _is_aiming: bool = false
var _aim_elev_deg: float = 16.0
var _sword_fired_active: bool = false
var _sword_recharging: bool = false
var _recharge_prog: float = 0.0
var _proj_pos: Vector2 = Vector2.ZERO
var _proj_dir: Vector2 = Vector2.RIGHT
var _proj_age: float = 0.0
var _target_phase: int = 1  # 0=FORMING, 1=ACTIVE, 2=BREAKING
var _target_prog: float = 0.0
var _target_pos_norm: Vector2 = Vector2(0.78, 0.34)


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_emit_prompt("1:◀  2:▶  3:▲  Move & jump together!", COLOR_BLUE)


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
	_is_aiming = false
	_sword_fired_active = false
	_sword_recharging = false
	_recharge_prog = 0.0
	_facing = 1

	# Phase timeline across 6.2s:
	#   0.00..1.15s: P2 holds RIGHT -> lion walks right, 3 swords circling
	#   1.15..1.85s: P3 holds JUMP  -> lion hops up onto left platform
	#   1.85..3.20s: P4 holds SHOOT -> circling stops, aiming ray sweeps up to target, highlighted sword tilts
	#   3.20..3.65s: P4 RELEASES    -> sword shoots forward along ray toward target
	#   3.65..4.15s: Target BREAKS  -> target break anim plays, fired sword slot shows Qi forming
	#   4.15..5.25s: New target FORMS across arena -> P1 holds LEFT to reposition while Qi charges
	#   5.25..6.20s: Qi finishes -> ready for next loop!
	if _t < 1.15:
		var u: float = _t / 1.15
		_pod_x = lerpf(0.22, 0.34, u)
		_pod_y = 0.78
		_held_roles[1] = true
		_target_pos_norm = Vector2(0.78, 0.30)
		_target_phase = 1
		_emit_prompt("P1 ◀ / P2 ▶ move · P3 ▲ jumps!", COLOR_BLUE)
	elif _t < 1.85:
		var u: float = (_t - 1.15) / 0.70
		_pod_x = lerpf(0.34, 0.36, u)
		# Smooth parabolic jump arc landing on platform at y = 0.62
		var base_y: float = lerpf(0.78, 0.62, u)
		_pod_y = base_y - sin(u * PI) * 0.16
		_held_roles[2] = u < 0.65
		_target_pos_norm = Vector2(0.78, 0.30)
		_target_phase = 1
		_emit_prompt("P3 ▲ jumps onto platforms (or blocks!)", COLOR_GREEN)
	elif _t < 3.20:
		var u: float = (_t - 1.85) / 1.35
		_pod_x = 0.36
		_pod_y = 0.62
		_held_roles[3] = true
		_is_aiming = true
		_aim_elev_deg = lerpf(6.0, 38.0, u)
		_target_pos_norm = Vector2(0.78, 0.30)
		_target_phase = 1
		_emit_prompt("P4 ⚔ HOLD to sweep aiming ray!", COLOR_GOLD)
	elif _t < 3.65:
		var u: float = (_t - 3.20) / 0.45
		_pod_x = 0.36
		_pod_y = 0.62
		_aim_elev_deg = 38.0
		_sword_fired_active = true
		_sword_recharging = true
		_recharge_prog = (_t - 3.20) / 2.80
		_proj_age = _t - 3.20
		var start_p: Vector2 = Vector2(0.46, 0.51)
		var end_p: Vector2 = Vector2(0.78, 0.30)
		_proj_pos = start_p.lerp(end_p, u)
		_proj_dir = (end_p - start_p).normalized()
		_target_pos_norm = end_p
		_target_phase = 1
		_emit_prompt("RELEASE to shoot the highlighted sword!", COLOR_CORAL)
	elif _t < 4.15:
		var u: float = (_t - 3.65) / 0.50
		_pod_x = 0.36
		_pod_y = 0.62
		_sword_recharging = true
		_recharge_prog = (_t - 3.20) / 2.80
		_target_pos_norm = Vector2(0.78, 0.30)
		_target_phase = 2
		_target_prog = u
		_emit_prompt("Target breaks · Sword recharges Qi (5s)!", COLOR_CORAL)
	elif _t < 5.30:
		var u: float = (_t - 4.15) / 1.15
		_pod_x = lerpf(0.36, 0.22, u)
		_pod_y = lerpf(0.62, 0.78, clampf(u * 1.4, 0.0, 1.0))
		_held_roles[0] = u < 0.75
		_sword_recharging = true
		_recharge_prog = (_t - 3.20) / 2.80
		_target_pos_norm = Vector2(0.76, 0.34)
		_target_phase = 0
		_target_prog = clampf(u * 1.35, 0.0, 1.0)
		_emit_prompt("New target forms across the arena!", COLOR_BLUE)
	else:
		_pod_x = 0.22
		_pod_y = 0.78
		_sword_recharging = (_t < 5.95)
		_recharge_prog = clampf((_t - 3.20) / 2.80, 0.0, 1.0)
		_target_pos_norm = Vector2(0.76, 0.34)
		_target_phase = 1
		_emit_prompt("Break the most targets to win!", COLOR_GOLD)

	if not _is_aiming:
		_orbit_phase = fmod(_orbit_phase + 2.2 * dt, TAU)

	_sync_characters()
	queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var ground_y: float = h * 0.78

	# 1. Courtyard backdrop + ground + platform
	if TEX_ARENA_BG != null:
		draw_texture_rect(TEX_ARENA_BG, Rect2(0.0, 0.0, w, h), false, Color.WHITE)
	else:
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.93, 0.91, 0.85, 1.0), true)

	if TEX_GROUND != null:
		draw_texture_rect(TEX_GROUND, Rect2(0.0, ground_y, w, h - ground_y), false, Color.WHITE)

	var plat_rect: Rect2 = Rect2(w * 0.20, h * 0.62, w * 0.34, 14.0)
	if TEX_PLATFORM != null:
		draw_texture_rect(TEX_PLATFORM, plat_rect, false, Color.WHITE)

	# 2. Target (forming / active / break animation)
	var t_pos: Vector2 = Vector2(_target_pos_norm.x * w, _target_pos_norm.y * h)
	var t_sz: float = clampf(minf(w, h) * 0.20, 38.0, 56.0)
	if _target_phase == 0:
		var tex_f: Texture2D = TEX_TARGET_FORM_01 if _target_prog < 0.33 else (TEX_TARGET_FORM_02 if _target_prog < 0.66 else TEX_TARGET_FORM_03)
		var sc: float = lerpf(0.55, 1.05, _target_prog)
		draw_arc(t_pos, t_sz * lerpf(0.95, 0.52, _target_prog), 0.0, TAU, 22, COLOR_GOLD, 3.0, true)
		if tex_f != null:
			draw_texture_rect(tex_f, Rect2(t_pos - Vector2(t_sz * sc, t_sz * sc) * 0.5, Vector2(t_sz * sc, t_sz * sc)), false, Color.WHITE)
	elif _target_phase == 1:
		draw_circle(t_pos, t_sz * 0.58, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.24))
		if TEX_TARGET_IDLE != null:
			draw_texture_rect(TEX_TARGET_IDLE, Rect2(t_pos - Vector2(t_sz, t_sz) * 0.5, Vector2(t_sz, t_sz)), false, Color.WHITE)
	else:
		var tex_b: Texture2D = TEX_TARGET_BREAK_01 if _target_prog < 0.33 else (TEX_TARGET_BREAK_02 if _target_prog < 0.66 else TEX_TARGET_BREAK_03)
		var sc_b: float = lerpf(1.05, 1.35, _target_prog)
		if tex_b != null:
			draw_texture_rect(tex_b, Rect2(t_pos - Vector2(t_sz * sc_b, t_sz * sc_b) * 0.5, Vector2(t_sz * sc_b, t_sz * sc_b)), false, Color(1.0, 1.0, 1.0, 1.0 - _target_prog * 0.6))

	# 3. Translucent Chinese lion dance overlay + aiming ray + 3 floating swords (drawn over characters via child canvas or direct)
	# Note: PartyCharacters are children drawn AFTER this Control's _draw, so we draw
	# the translucent costume & swords inside a foreground overlay node? Even cleaner:
	# we mount a lightweight ForegroundDraw child above the characters in _ensure_nodes()!

	# 4. Crisp outer frame
	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _draw_foreground_overlay(canvas: Control) -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var pod_pos: Vector2 = Vector2(_pod_x * w, _pod_y * h)
	var lion_w: float = clampf(w * 0.29, 96.0, 134.0)
	var lion_h: float = lion_w * (288.0 / 512.0)

	# Translucent lion costume over the 4 characters + pod hat on the lion's head
	if TEX_LION_VEHICLE != null:
		canvas.draw_texture_rect(
			TEX_LION_VEHICLE,
			Rect2(pod_pos.x - lion_w * 0.5, pod_pos.y - lion_h + 4.0, lion_w, lion_h),
			false,
			Color.WHITE,
		)
	if _hat_tex != null:
		var hat_sz: float = lion_w * 0.38
		var hat_pos: Vector2 = pod_pos + Vector2(lion_w * 0.316, -lion_h * 0.85 + 4.0)
		var hat_rect: Rect2 = Players.get_hat_head_draw_rect(_hat_tex, hat_sz, hat_pos + Vector2(0.0, -hat_sz * 0.03))
		canvas.draw_texture_rect(_hat_tex, hat_rect, false, Color.WHITE)

	# Lion head anchor & aiming ray
	var head: Vector2 = pod_pos + Vector2(lion_w * 0.34, -lion_h * 0.56)
	var aim_dir: Vector2 = PodPlatformerRules.aim_direction_vector(_facing, _aim_elev_deg)
	if _is_aiming:
		var ray_len: float = w * 0.44
		canvas.draw_line(head, head + aim_dir * ray_len, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.30), 8.0, true)
		var d: float = 0.0
		while d < ray_len:
			canvas.draw_line(head + aim_dir * d, head + aim_dir * minf(d + 14.0, ray_len), Color(1.0, 0.96, 0.62, 0.95), 3.0, true)
			d += 24.0

	# 3 circling swords (slot 0 = fired/recharging after release)
	for i: int in range(3):
		var ang: float = _orbit_phase + (TAU / 3.0) * float(i)
		var sp: Vector2 = head + Vector2(cos(ang) * 28.0, sin(ang) * 19.0)
		var is_recharging_slot: bool = (i == 0 and _sword_recharging)
		if is_recharging_slot:
			var qi_tex: Texture2D = TEX_QI_01 if _recharge_prog < 0.33 else (TEX_QI_02 if _recharge_prog < 0.66 else TEX_QI_03)
			var q_sz: float = lerpf(16.0, 28.0, _recharge_prog)
			if qi_tex != null:
				canvas.draw_texture_rect(qi_tex, Rect2(sp - Vector2(q_sz, q_sz) * 0.5, Vector2(q_sz, q_sz)), false, Color.WHITE)
			canvas.draw_arc(sp, 11.0, -PI * 0.5, -PI * 0.5 + TAU * _recharge_prog, 16, COLOR_QI, 2.2, true)
		else:
			var is_hl: bool = _is_aiming and (i == 0)
			var draw_p: Vector2 = sp + (aim_dir * 5.0 if is_hl else Vector2.ZERO)
			var sw_w: float = (42.0 if is_hl else 34.0)
			var sw_h: float = sw_w * (96.0 / 256.0)
			if is_hl:
				canvas.draw_circle(draw_p, 15.0, Color(1.0, 0.90, 0.35, 0.40))
			var rot: float = aim_dir.angle() if _is_aiming else sin(_t * 3.0 + float(i) * 2.0) * 0.10
			canvas.draw_set_transform(draw_p, rot, Vector2.ONE)
			if TEX_SWORD_IDLE != null:
				canvas.draw_texture_rect(TEX_SWORD_IDLE, Rect2(-sw_w * 0.5, -sw_h * 0.5, sw_w, sw_h), false, Color(1.2, 1.15, 0.95, 1.0) if is_hl else Color.WHITE)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Fired sword shooting forward animation
	if _sword_fired_active:
		var p_world: Vector2 = Vector2(_proj_pos.x * w, _proj_pos.y * h)
		var s_tex: Texture2D = TEX_SWORD_SHOOT_01 if _proj_age < 0.12 else TEX_SWORD_SHOOT_02
		canvas.draw_set_transform(p_world, _proj_dir.angle(), Vector2.ONE)
		if s_tex != null:
			canvas.draw_texture_rect(s_tex, Rect2(-28.0, -10.5, 56.0, 21.0), false, Color.WHITE)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 4 mini arcade role buttons along bottom edge
	var btn_r: float = clampf(minf(w, h) * 0.072, 15.0, 21.0)
	var spacing: float = btn_r * 2.65
	var start_x: float = w * 0.5 - spacing * 1.5
	var by: float = h - btn_r - 8.0
	for i: int in range(4):
		var c: Vector2 = Vector2(start_x + float(i) * spacing, by)
		var held: bool = _held_roles[i]
		canvas.draw_circle(c + Vector2(0.0, 3.0), btn_r + 2.0, INK_COLOR)
		var cap_y: float = 3.0 if held else 0.0
		var col: Color = DEMO_COLORS[i] if held else Color(0.42, 0.43, 0.48, 1.0)
		canvas.draw_circle(c + Vector2(0.0, cap_y), btn_r, col)
		canvas.draw_arc(c + Vector2(0.0, cap_y), btn_r, 0.0, TAU, 18, INK_COLOR, 2.2, false)
		canvas.draw_string(FONT_BOLD, c + Vector2(-btn_r, cap_y + 5.0), PodPlatformerRules.ROLE_LABELS[i], HORIZONTAL_ALIGNMENT_CENTER, btn_r * 2.0, 12, Color.WHITE)


func _sync_characters() -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var pod_pos: Vector2 = Vector2(_pod_x * w, _pod_y * h)
	var lion_w: float = clampf(w * 0.29, 96.0, 134.0)
	var sc: float = clampf(lion_w / 560.0, 0.16, 0.24)
	var anim: StringName = &"idle"
	if _held_roles[2]:
		anim = &"jump"
	elif _held_roles[0] or _held_roles[1]:
		anim = &"run"

	for i: int in range(_chars.size()):
		var ch: PartyCharacter = _chars[i]
		var frac_x: float = (float(i) - 1.5) * 0.205
		ch.position = pod_pos + Vector2(frac_x * lion_w, 0.0)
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
