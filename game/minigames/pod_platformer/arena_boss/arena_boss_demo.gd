class_name ArenaBossDemo
extends Control
## Live looping Stage 8 Boss Fight demo widget for MinigameShell's How-to-Play screen.
##
## Shows:
##   - Giant monster looming above the 3x3 platform grid.
##   - 1.5s telegraphed Row Qi wave -> pod jumps safely onto a mid platform as purple Qi floods below!
##   - Pod aims & shoots a moving Qi Node -> shatters it!
##   - Purifying Pill Clash -> all 4 players mash buttons shooting music notes into the pill!

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_ARENA_BG: Texture2D = preload("res://art/background/boss_arena_bg.png")
const TEX_GROUND: Texture2D = preload("res://art/objects/pod_ground.png")
const TEX_PLATFORM: Texture2D = preload("res://art/objects/pod_platform.png")
const TEX_LION_VEHICLE: Texture2D = preload("res://art/objects/pod_lion_vehicle.png")
const TEX_SWORD_IDLE: Texture2D = preload("res://art/objects/pod_sword_idle.png")
const TEX_SWORD_SHOOT_02: Texture2D = preload("res://art/objects/pod_sword_shoot_02.png")
const TEX_BOSS_IDLE: Texture2D = preload("res://art/objects/boss_monster_idle.png")
const TEX_BOSS_ATTACK: Texture2D = preload("res://art/objects/boss_monster_attack.png")
const TEX_BOSS_STUNNED: Texture2D = preload("res://art/objects/boss_monster_stunned.png")
const TEX_QI_NODE: Texture2D = preload("res://art/objects/boss_qi_node.png")
const TEX_QI_NODE_BREAK: Texture2D = preload("res://art/objects/boss_qi_node_break.png")
const TEX_QI_WAVE_H: Texture2D = preload("res://art/objects/boss_qi_wave_h.png")
const TEX_PURIFYING_PILL: Texture2D = preload("res://art/objects/boss_purifying_pill.png")
const TEX_HEART_FULL: Texture2D = preload("res://art/objects/waves_heart_full.png")

const INK_COLOR: Color = Color(0.12, 0.13, 0.18, 1.0)
const COLOR_GOLD: Color = Color("#e2b629")
const COLOR_JADE: Color = Color("#45b884")
const COLOR_PURPLE: Color = Color("#b86bff")
const COLOR_CORAL: Color = Color("#e0533c")
const DEMO_COLORS: Array[Color] = [
	Color("#ca3c25"),
	Color("#4d7298"),
	Color("#7fb069"),
	Color("#e2b629"),
]
const NOTE_SYMBOLS: Array[String] = ["♪", "♫", "♬", "♪"]

const LOOP_DURATION_SEC: float = 6.80

signal prompt_changed(text: String, color: Color)


class DemoForeground extends Control:
	var demo: ArenaBossDemo = null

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
var _pod_y: float = 0.86
var _held_roles: Array[bool] = [false, false, false, false]
var _is_aiming: bool = false
var _aim_elev_deg: float = 24.0

var _row_telegraph: float = -1.0
var _row_wave: bool = false
var _node_alive: bool = true
var _node_pos_norm: Vector2 = Vector2(0.74, 0.56)
var _node_break_u: float = -1.0
var _proj_active: bool = false
var _proj_pos_norm: Vector2 = Vector2.ZERO
var _proj_dir: Vector2 = Vector2.RIGHT
var _pill_clash_u: float = -1.0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_emit_prompt("Dodge 3x3 Qi waves · Shatter Qi Nodes!", COLOR_GOLD)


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
	_row_telegraph = -1.0
	_row_wave = false
	_node_alive = false
	_node_break_u = -1.0
	_proj_active = false
	_pill_clash_u = -1.0
	_node_pos_norm = Vector2(0.72 + sin(_t * 1.9) * 0.07, 0.55 + cos(_t * 2.3) * 0.05)

	# Timeline:
	#   0.00..1.40s: Bottom row telegraphs red/purple -> pod jumps up onto middle platform!
	#   1.40..2.15s: Purple Qi wave floods bottom row while pod is safe above!
	#   2.15..3.50s: P4 holds SHOOT -> aims at moving Qi Node -> releases sword!
	#   3.50..4.05s: Sword shatters Qi Node!
	#   4.05..6.80s: Purifying Pill Clash -> all 4 players mash music notes into the pill!
	if _t < 1.40:
		_node_alive = true
		_row_telegraph = _t / 1.40
		if _t < 0.75:
			_pod_x = 0.28
			_pod_y = 0.86
		else:
			var ju: float = clampf((_t - 0.75) / 0.55, 0.0, 1.0)
			_held_roles[2] = ju < 0.65
			_pod_x = 0.28
			_pod_y = lerpf(0.86, 0.68, ju) - sin(ju * PI) * 0.09
		_emit_prompt("2s Row/Col Telegraph — JUMP to safety!", COLOR_CORAL)
	elif _t < 2.15:
		_node_alive = true
		_row_wave = true
		_pod_x = 0.28
		_pod_y = 0.68
		_emit_prompt("Purple Qi floods the highlighted row!", COLOR_PURPLE)
	elif _t < 3.45:
		var u: float = (_t - 2.15) / 1.30
		_node_alive = true
		_pod_x = 0.28
		_pod_y = 0.68
		_held_roles[3] = true
		_is_aiming = true
		_aim_elev_deg = lerpf(-4.0, 22.0, u)
		_emit_prompt("P4 ⚔ Shoot all moving Qi Nodes!", COLOR_GOLD)
	elif _t < 4.05:
		var u: float = (_t - 3.45) / 0.60
		_pod_x = 0.28
		_pod_y = 0.68
		if u < 0.52:
			_node_alive = true
			_proj_active = true
			var sp: Vector2 = Vector2(0.36, 0.58)
			_proj_pos_norm = sp.lerp(_node_pos_norm, u / 0.52)
			_proj_dir = (_node_pos_norm - sp).normalized()
		else:
			_node_break_u = (u - 0.52) / 0.48
		_emit_prompt("Qi Node shattered — Boss is open!", COLOR_GOLD)
	else:
		var u: float = clampf((_t - 4.05) / 2.75, 0.0, 1.0)
		_pod_x = 0.28
		_pod_y = 0.68
		_pill_clash_u = u
		var pulse_i: int = int(floor(_t * 10.0)) % 4
		_held_roles[pulse_i] = true
		_emit_prompt("ALL PLAYERS MASH ♪ to feed the Purifying Pill!", COLOR_JADE)

	if not _is_aiming:
		_orbit_phase = fmod(_orbit_phase + 2.2 * dt, TAU)

	_sync_characters()
	queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var ground_y: float = h * 0.86

	if TEX_ARENA_BG != null:
		draw_texture_rect(TEX_ARENA_BG, Rect2(0.0, 0.0, w, h), false, Color.WHITE)

	# Boss looming above
	var btex: Texture2D = TEX_BOSS_STUNNED if _pill_clash_u >= 0.0 else (TEX_BOSS_ATTACK if (_row_telegraph >= 0.0 or _row_wave) else TEX_BOSS_IDLE)
	if btex != null:
		var bw: float = w * 0.42
		var bh: float = bw * (420.0 / 640.0)
		draw_texture_rect(btex, Rect2(w * 0.5 - bw * 0.5, h * 0.03, bw, bh), false, Color.WHITE)

	# Bottom row telegraph
	if _row_telegraph >= 0.0:
		var r_rect: Rect2 = Rect2(w * 0.04, h * 0.72, w * 0.92, h * 0.14)
		draw_rect(r_rect, Color(0.90, 0.22, 0.44, 0.22 + 0.22 * _row_telegraph), true)
		draw_rect(r_rect, Color(1.0, 0.45, 0.58, 0.92), false, 2.5)

	# Full-width ground & staggered 3 bottom + 2 top platforms
	if TEX_GROUND != null:
		draw_texture_rect(TEX_GROUND, Rect2(w * 0.04, ground_y, w * 0.92, h - ground_y), false, Color.WHITE)
	if TEX_PLATFORM != null:
		# Bottom tier: 3 platforms
		for px: float in [0.10, 0.41, 0.72]:
			draw_texture_rect(TEX_PLATFORM, Rect2(w * px, h * 0.70, w * 0.18, 10.0), false, Color.WHITE)
		# Top tier: 2 platforms in between
		for px2: float in [0.255, 0.565]:
			draw_texture_rect(TEX_PLATFORM, Rect2(w * px2, h * 0.54, w * 0.18, 10.0), false, Color.WHITE)

	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _draw_foreground_overlay(canvas: Control) -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var pod_pos: Vector2 = Vector2(_pod_x * w, _pod_y * h)
	var lion_w: float = clampf(w * 0.26, 84.0, 118.0)
	var lion_h: float = lion_w * (288.0 / 512.0)

	# Active row Qi wave flooding bottom row
	if _row_wave and TEX_QI_WAVE_H != null:
		canvas.draw_texture_rect(TEX_QI_WAVE_H, Rect2(w * 0.04, h * 0.72, w * 0.92, h * 0.14), false, Color.WHITE)

	# Lion costume + pod hat + 3 hearts
	if TEX_LION_VEHICLE != null:
		canvas.draw_texture_rect(TEX_LION_VEHICLE, Rect2(pod_pos.x - lion_w * 0.5, pod_pos.y - lion_h + 4.0, lion_w, lion_h), false, Color.WHITE)
	if _hat_tex != null:
		var hat_sz: float = lion_w * 0.36
		var hat_pos: Vector2 = pod_pos + Vector2(lion_w * 0.31, -lion_h * 0.85 + 4.0)
		var hat_rect: Rect2 = Players.get_hat_head_draw_rect(_hat_tex, hat_sz, hat_pos + Vector2(0.0, -hat_sz * 0.03))
		canvas.draw_texture_rect(_hat_tex, hat_rect, false, Color.WHITE)
	if TEX_HEART_FULL != null:
		for hi: int in range(3):
			var hx: float = pod_pos.x + (float(hi) - 1.0) * 14.0
			canvas.draw_texture_rect(TEX_HEART_FULL, Rect2(hx - 6.0, pod_pos.y - lion_h - 14.0, 12.0, 12.0), false, Color.WHITE)

	# Aiming ray + circling sword
	var head: Vector2 = pod_pos + Vector2(lion_w * 0.34, -lion_h * 0.55)
	var aim_dir: Vector2 = PodPlatformerRules.aim_direction_vector(1, _aim_elev_deg)
	if _is_aiming:
		var ray_len: float = w * 0.44
		canvas.draw_line(head, head + aim_dir * ray_len, Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.32), 6.0, true)
		canvas.draw_line(head, head + aim_dir * ray_len, Color(1.0, 0.96, 0.65, 0.94), 2.5, true)
	if TEX_SWORD_IDLE != null and _pill_clash_u < 0.0:
		for s_idx: int in range(3):
			var ang: float = _orbit_phase + (TAU / 3.0) * float(s_idx)
			var sp: Vector2 = head + Vector2(cos(ang) * 20.0, sin(ang) * 13.0)
			canvas.draw_set_transform(sp, aim_dir.angle() if _is_aiming else 0.0, Vector2.ONE)
			canvas.draw_texture_rect(TEX_SWORD_IDLE, Rect2(-15.0, -6.0, 30.0, 12.0), false, Color.WHITE)
			canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Moving Qi Node & shatter burst
	var npos: Vector2 = Vector2(_node_pos_norm.x * w, _node_pos_norm.y * h)
	if _node_alive and TEX_QI_NODE != null:
		canvas.draw_texture_rect(TEX_QI_NODE, Rect2(npos - Vector2(20.0, 20.0), Vector2(40.0, 40.0)), false, Color.WHITE)
	if _node_break_u >= 0.0 and TEX_QI_NODE_BREAK != null:
		var bsz: float = 48.0 * (0.8 + 0.5 * _node_break_u)
		canvas.draw_texture_rect(TEX_QI_NODE_BREAK, Rect2(npos - Vector2(bsz * 0.5, bsz * 0.5), Vector2(bsz, bsz)), false, Color(1.0, 1.0, 1.0, 1.0 - _node_break_u))

	# Flying sword projectile
	if _proj_active and TEX_SWORD_SHOOT_02 != null:
		var pp: Vector2 = Vector2(_proj_pos_norm.x * w, _proj_pos_norm.y * h)
		canvas.draw_set_transform(pp, _proj_dir.angle(), Vector2.ONE)
		canvas.draw_texture_rect(TEX_SWORD_SHOOT_02, Rect2(-18.0, -7.0, 36.0, 14.0), false, Color.WHITE)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# Purifying Pill Clash + flying music notes!
	if _pill_clash_u >= 0.0 and TEX_PURIFYING_PILL != null:
		var pill_start: Vector2 = Vector2(w * 0.50, h * 0.62)
		var pill_end: Vector2 = Vector2(w * 0.50, h * 0.30)
		var ppos: Vector2 = pill_start.lerp(pill_end, clampf(_pill_clash_u * 0.85, 0.0, 0.85))
		canvas.draw_texture_rect(TEX_PURIFYING_PILL, Rect2(ppos - Vector2(26.0, 26.0), Vector2(52.0, 52.0)), false, Color.WHITE)
		for ni: int in range(4):
			var nu: float = fmod(_pill_clash_u * 3.0 + float(ni) * 0.25, 1.0)
			var start_n: Vector2 = pod_pos + Vector2((float(ni) - 1.5) * 18.0, -lion_h * 0.6)
			var np: Vector2 = start_n.lerp(ppos, nu) - Vector2(0.0, sin(nu * PI) * 24.0)
			canvas.draw_string(FONT_BOLD, np + Vector2(-8.0, 6.0), NOTE_SYMBOLS[ni], HORIZONTAL_ALIGNMENT_CENTER, 16.0, 18, DEMO_COLORS[ni])

	# Compact 4-role press indicators along bottom edge
	var btn_w: float = 34.0
	var gap: float = 8.0
	var start_x: float = w * 0.5 - (btn_w * 4.0 + gap * 3.0) * 0.5
	var by: float = h - 26.0
	for i: int in range(4):
		var bx: float = start_x + float(i) * (btn_w + gap)
		var held: bool = _held_roles[i]
		var col: Color = DEMO_COLORS[i] if held else Color(0.22, 0.24, 0.30, 0.85)
		var rect: Rect2 = Rect2(bx, by, btn_w, 20.0)
		canvas.draw_rect(rect, col, true)
		canvas.draw_rect(rect, INK_COLOR, false, 2.0)
		canvas.draw_string(FONT_BOLD, Vector2(bx, by + 15.0), PodPlatformerRules.ROLE_LABELS[i], HORIZONTAL_ALIGNMENT_CENTER, btn_w, 13, Color.WHITE)


func _ensure_nodes() -> void:
	if _fg != null and is_instance_valid(_fg):
		return
	for i: int in range(4):
		var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
		ch.name = "DemoSeat_%d" % i
		ch.player_color = DEMO_COLORS[i % DEMO_COLORS.size()]
		ch.set_hat_by_name("party")
		ch.player_number = 0
		ch.scale = Vector2(0.18, 0.18)
		ch.play_anim(&"idle")
		add_child(ch)
		_chars.append(ch)
	_fg = DemoForeground.new()
	_fg.name = "DemoForeground"
	_fg.demo = self
	_fg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fg)


func _sync_characters() -> void:
	var w: float = maxf(size.x, 240.0)
	var h: float = maxf(size.y, 180.0)
	var pod_pos: Vector2 = Vector2(_pod_x * w, _pod_y * h)
	var lion_w: float = clampf(w * 0.26, 84.0, 118.0)
	var seat_span: float = lion_w * 0.60
	var anim: StringName = &"jump" if _pod_y < 0.67 else &"idle"
	for i: int in range(_chars.size()):
		var ch: PartyCharacter = _chars[i]
		if ch == null:
			continue
		var sx: float = ((float(i) - 1.5) / 1.5) * (seat_span * 0.5)
		ch.position = pod_pos + Vector2(sx, 0.0)
		ch.set_facing(false)
		if ch.body_sprite != null and ch.body_sprite.animation != anim:
			ch.play_anim(anim)
	if _fg != null:
		_fg.queue_redraw()


func _emit_prompt(text: String, color: Color) -> void:
	if _last_prompt == text:
		return
	_last_prompt = text
	prompt_changed.emit(text, color)
