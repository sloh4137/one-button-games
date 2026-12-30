class_name ArenaWavesDemo
extends Control
## Live looping Pill-Refining Defense demo widget for MinigameShell's How-to-Play screen.
##
## Shows:
##   - Instructor & boiling cauldron in the center with surrounding herbs arcing into the pot.
##   - A side portal opening for 1s, then a jumping ground monster winking into existence.
##   - A 4-player lion pod sweeping its aiming ray & firing a sword to defeat the monster!

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_ARENA_BG: Texture2D = preload("res://art/background/waves_arena_bg.png")
const TEX_GROUND: Texture2D = preload("res://art/objects/pod_ground.png")
const TEX_PLATFORM: Texture2D = preload("res://art/objects/pod_platform.png")
const TEX_LION_VEHICLE: Texture2D = preload("res://art/objects/pod_lion_vehicle.png")
const TEX_SWORD_IDLE: Texture2D = preload("res://art/objects/pod_sword_idle.png")
const TEX_SWORD_SHOOT_01: Texture2D = preload("res://art/objects/pod_sword_shoot_01.png")
const TEX_SWORD_SHOOT_02: Texture2D = preload("res://art/objects/pod_sword_shoot_02.png")
const TEX_INSTRUCTOR: Texture2D = preload("res://art/objects/waves_instructor_refine.png")
const TEX_CAULDRON: Texture2D = preload("res://art/objects/waves_cauldron.png")
const TEX_HEART_FULL: Texture2D = preload("res://art/objects/waves_heart_full.png")
const TEX_HERB_01: Texture2D = preload("res://art/objects/waves_herb_01.png")
const TEX_HERB_02: Texture2D = preload("res://art/objects/waves_herb_02.png")
const TEX_PORTAL_01: Texture2D = preload("res://art/objects/waves_portal_01.png")
const TEX_PORTAL_02: Texture2D = preload("res://art/objects/waves_portal_02.png")
const TEX_PORTAL_03: Texture2D = preload("res://art/objects/waves_portal_03.png")
const TEX_GROUND_01: Texture2D = preload("res://art/objects/waves_enemy_ground_01.png")
const TEX_GROUND_02: Texture2D = preload("res://art/objects/waves_enemy_ground_02.png")
const TEX_ENEMY_DEFEAT: Texture2D = preload("res://art/objects/waves_enemy_defeat.png")

const INK_COLOR: Color = Color(0.12, 0.13, 0.18, 1.0)
const COLOR_GOLD: Color = Color("#e2b629")
const COLOR_JADE: Color = Color("#45b884")
const COLOR_PURPLE: Color = Color("#a855f7")
const COLOR_CORAL: Color = Color("#ca3c25")
const DEMO_COLORS: Array[Color] = [
	Color("#ca3c25"),
	Color("#4d7298"),
	Color("#7fb069"),
	Color("#e2b629"),
]

const LOOP_DURATION_SEC: float = 5.60

signal prompt_changed(text: String, color: Color)


class DemoForeground extends Control:
	var demo: ArenaWavesDemo = null

	func _draw() -> void:
		if demo != null:
			demo._draw_foreground_overlay(self)


var _chars: Array[PartyCharacter] = []
var _fg: DemoForeground = null
var _hat_tex: Texture2D = null
var _t: float = 0.0
var _orbit_phase: float = 0.0
var _last_prompt: String = ""

var _pod_x: float = 0.30
var _pod_y: float = 0.78
var _held_roles: Array[bool] = [false, false, false, false]
var _is_aiming: bool = false
var _aim_elev_deg: float = 20.0
var _portal_active: bool = false
var _portal_prog: float = 0.0
var _monster_alive: bool = false
var _monster_pos_norm: Vector2 = Vector2(0.84, 0.54)
var _monster_hop: bool = false
var _defeat_active: bool = false
var _defeat_prog: float = 0.0
var _proj_active: bool = false
var _proj_pos_norm: Vector2 = Vector2.ZERO
var _proj_dir: Vector2 = Vector2.RIGHT
var _herb_u: float = 0.0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_emit_prompt("Watch the portals — defend the instructor!", COLOR_JADE)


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
	_portal_active = false
	_monster_alive = false
	_defeat_active = false
	_proj_active = false
	_monster_hop = false

	# Herb continuously arcs into cauldron during 1.0..4.5s
	_herb_u = clampf((_t - 0.8) / 3.4, 0.0, 1.0)

	# Timeline:
	#   0.00..1.05s: Purple portal opens on right platform (1s telegraph)
	#   1.05..2.35s: Monster winks in and hops toward center; pod moves closer
	#   2.35..3.55s: P4 holds SHOOT -> aiming ray sweeps up onto monster
	#   3.55..3.95s: P4 releases -> sword shoots forward into monster
	#   3.95..5.60s: Monster banished! Herbs keep brewing -> loop resets
	if _t < 1.05:
		_portal_active = true
		_portal_prog = _t / 1.05
		_pod_x = 0.24
		_pod_y = 0.78
		_emit_prompt("Portals open on the sides for 1s...", COLOR_PURPLE)
	elif _t < 2.35:
		var u: float = (_t - 1.05) / 1.30
		_monster_alive = true
		var mx: float = lerpf(0.84, 0.72, u)
		_monster_hop = false
		_monster_pos_norm = Vector2(mx, 0.56)
		_pod_x = lerpf(0.24, 0.34, u)
		_pod_y = 0.78
		_held_roles[1] = true
		_emit_prompt("Monsters march & jump between platforms!", COLOR_CORAL)
	elif _t < 3.55:
		var u: float = (_t - 2.35) / 1.20
		_monster_alive = true
		var mx: float = lerpf(0.72, 0.66, u)
		var jump_arc: float = 4.0 * u * (1.0 - u) * 0.08
		_monster_hop = jump_arc > 0.02
		_monster_pos_norm = Vector2(mx, 0.56 - jump_arc)
		_pod_x = 0.34
		_pod_y = 0.78
		_held_roles[3] = true
		_is_aiming = true
		_aim_elev_deg = lerpf(4.0, 32.0, u)
		_emit_prompt("P4 ⚔ HOLD to aim, RELEASE to slay!", COLOR_GOLD)
	elif _t < 3.95:
		var u: float = (_t - 3.55) / 0.40
		_monster_alive = true
		_monster_pos_norm = Vector2(0.66, 0.52)
		_pod_x = 0.34
		_pod_y = 0.78
		_proj_active = true
		var start_p: Vector2 = Vector2(0.42, 0.66)
		var end_p: Vector2 = _monster_pos_norm
		_proj_pos_norm = start_p.lerp(end_p, u)
		_proj_dir = (end_p - start_p).normalized()
		_emit_prompt("Swords strike down incoming waves!", COLOR_GOLD)
	else:
		var u: float = clampf((_t - 3.95) / 0.55, 0.0, 1.0)
		_defeat_active = u < 1.0
		_defeat_prog = u
		_pod_x = lerpf(0.34, 0.24, clampf((_t - 4.4) / 1.1, 0.0, 1.0))
		_pod_y = 0.78
		_held_roles[0] = _t >= 4.4
		_emit_prompt("Most kills wins · Clear the final wave!", COLOR_JADE)

	if not _is_aiming:
		_orbit_phase = fmod(_orbit_phase + 2.2 * dt, TAU)

	_sync_characters()
	queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var ground_y: float = h * 0.78

	if TEX_ARENA_BG != null:
		draw_texture_rect(TEX_ARENA_BG, Rect2(0.0, 0.0, w, h), false, Color.WHITE)
	if TEX_GROUND != null:
		draw_texture_rect(TEX_GROUND, Rect2(0.0, ground_y, w, h - ground_y), false, Color.WHITE)

	# Central alchemy dais & right monster platform
	var dais: Rect2 = Rect2(w * 0.38, h * 0.54, w * 0.24, 12.0)
	var r_plat: Rect2 = Rect2(w * 0.68, h * 0.56, w * 0.26, 12.0)
	if TEX_PLATFORM != null:
		draw_texture_rect(TEX_PLATFORM, dais, false, Color.WHITE)
		draw_texture_rect(TEX_PLATFORM, r_plat, false, Color.WHITE)

	# Center Instructor + Cauldron + 3 hearts + arcing countdown herb
	var inst_pos: Vector2 = Vector2(w * 0.50, h * 0.54)
	if TEX_INSTRUCTOR != null:
		draw_texture_rect(TEX_INSTRUCTOR, Rect2(inst_pos.x - 24.0, inst_pos.y - 48.0, 48.0, 48.0), false, Color.WHITE)
	if TEX_HEART_FULL != null:
		for hi: int in range(3):
			var hx: float = inst_pos.x + (float(hi) - 1.0) * 16.0
			draw_texture_rect(TEX_HEART_FULL, Rect2(hx - 7.0, inst_pos.y - 64.0, 14.0, 14.0), false, Color.WHITE)
	if TEX_CAULDRON != null:
		draw_texture_rect(TEX_CAULDRON, Rect2(inst_pos.x - 19.0, inst_pos.y - 34.0, 38.0, 38.0), false, Color.WHITE)

	# Two resting herbs + one arcing into pot
	if TEX_HERB_01 != null:
		draw_texture_rect(TEX_HERB_01, Rect2(inst_pos.x - 54.0, inst_pos.y - 54.0, 18.0, 18.0), false, Color.WHITE)
	if TEX_HERB_02 != null:
		var h_start: Vector2 = Vector2(inst_pos.x + 48.0, inst_pos.y - 50.0)
		var h_end: Vector2 = inst_pos + Vector2(0.0, -24.0)
		var hp: Vector2 = h_start.lerp(h_end, _herb_u) - Vector2(0.0, sin(_herb_u * PI) * 24.0)
		if _herb_u < 0.96:
			draw_texture_rect(TEX_HERB_02, Rect2(hp - Vector2(9.0, 9.0), Vector2(18.0, 18.0)), false, Color.WHITE)

	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _draw_foreground_overlay(canvas: Control) -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var pod_pos: Vector2 = Vector2(_pod_x * w, _pod_y * h)
	var lion_w: float = clampf(w * 0.28, 92.0, 128.0)
	var lion_h: float = lion_w * (288.0 / 512.0)

	# Lion costume + pod hat on lion's head
	if TEX_LION_VEHICLE != null:
		canvas.draw_texture_rect(TEX_LION_VEHICLE, Rect2(pod_pos.x - lion_w * 0.5, pod_pos.y - lion_h + 4.0, lion_w, lion_h), false, Color.WHITE)
	if _hat_tex != null:
		var hat_sz: float = lion_w * 0.38
		var hat_pos: Vector2 = pod_pos + Vector2(lion_w * 0.316, -lion_h * 0.85 + 4.0)
		var hat_rect: Rect2 = Players.get_hat_head_draw_rect(_hat_tex, hat_sz, hat_pos + Vector2(0.0, -hat_sz * 0.03))
		canvas.draw_texture_rect(_hat_tex, hat_rect, false, Color.WHITE)

	# Aiming ray + circling swords
	var head: Vector2 = pod_pos + Vector2(lion_w * 0.34, -lion_h * 0.56)
	var aim_dir: Vector2 = PodPlatformerRules.aim_direction_vector(1, _aim_elev_deg)
	if _is_aiming:
		var ray_len: float = w * 0.42
		canvas.draw_line(head, head + aim_dir * ray_len, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.30), 7.0, true)
		var d: float = 0.0
		while d < ray_len:
			canvas.draw_line(head + aim_dir * d, head + aim_dir * minf(d + 13.0, ray_len), Color(1.0, 0.96, 0.62, 0.95), 3.0, true)
			d += 22.0

	for i: int in range(3):
		var ang: float = _orbit_phase + (TAU / 3.0) * float(i)
		var sp: Vector2 = head + Vector2(cos(ang) * 26.0, sin(ang) * 18.0)
		var is_hl: bool = _is_aiming and i == 0
		var sw_w: float = 38.0 if is_hl else 31.0
		var sw_h: float = sw_w * (96.0 / 256.0)
		var rot: float = aim_dir.angle() if _is_aiming else sin(_t * 3.0 + float(i) * 2.0) * 0.10
		canvas.draw_set_transform(sp, rot, Vector2.ONE)
		if TEX_SWORD_IDLE != null:
			canvas.draw_texture_rect(TEX_SWORD_IDLE, Rect2(-sw_w * 0.5, -sw_h * 0.5, sw_w, sw_h), false, Color.WHITE)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Opening 1s portal
	if _portal_active:
		var p_pos: Vector2 = Vector2(w * 0.84, h * 0.49)
		var p_tex: Texture2D = TEX_PORTAL_01 if _portal_prog < 0.35 else (TEX_PORTAL_02 if _portal_prog < 0.8 else TEX_PORTAL_03)
		var p_sz: float = lerpf(24.0, 52.0, _portal_prog)
		if p_tex != null:
			canvas.draw_texture_rect(p_tex, Rect2(p_pos - Vector2(p_sz, p_sz) * 0.5, Vector2(p_sz, p_sz)), false, Color.WHITE)

	# Monster / defeat burst
	if _monster_alive:
		var mp: Vector2 = Vector2(_monster_pos_norm.x * w, _monster_pos_norm.y * h)
		var m_tex: Texture2D = TEX_GROUND_02 if _monster_hop else TEX_GROUND_01
		if m_tex != null:
			canvas.draw_texture_rect(m_tex, Rect2(mp.x - 21.0, mp.y - 40.0, 42.0, 42.0), false, Color.WHITE)
	elif _defeat_active and TEX_ENEMY_DEFEAT != null:
		var dp: Vector2 = Vector2(0.66 * w, 0.48 * h)
		var dsz: float = lerpf(36.0, 58.0, _defeat_prog)
		canvas.draw_texture_rect(TEX_ENEMY_DEFEAT, Rect2(dp - Vector2(dsz, dsz) * 0.5, Vector2(dsz, dsz)), false, Color(1.0, 1.0, 1.0, 1.0 - _defeat_prog))

	# Fired sword
	if _proj_active:
		var pp: Vector2 = Vector2(_proj_pos_norm.x * w, _proj_pos_norm.y * h)
		canvas.draw_set_transform(pp, _proj_dir.angle(), Vector2.ONE)
		if TEX_SWORD_SHOOT_02 != null:
			canvas.draw_texture_rect(TEX_SWORD_SHOOT_02, Rect2(-26.0, -10.0, 52.0, 20.0), false, Color.WHITE)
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
	var lion_w: float = clampf(w * 0.28, 92.0, 128.0)
	var sc: float = clampf(lion_w / 560.0, 0.16, 0.23)
	var anim: StringName = &"run" if (_held_roles[0] or _held_roles[1]) else &"idle"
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
			ch.name = "DemoWavesSeat_%d" % i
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
