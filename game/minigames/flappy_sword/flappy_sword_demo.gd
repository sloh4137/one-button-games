class_name FlappySwordDemo
extends Control
## Live looping Flappy Sword Flying demo widget for the MinigameShell Title / How-to-Play screen.
##
## Keeps Act 2 / monster / vehicle cache as surprises:
##   - Shows only normal training sky, top mountain scenery (no monster!), normal walls,
##     and a clean golden finish line ("reach the end").
##   - Uses deliberate, steady ~1.4s HOLD and RELEASE phases (never spamming) so the
##     arcade button indicator and instruction text stay calm and readable.
##   - Plays the character's `sword_flying` animation continuously (falling back to `idle`
##     until the `sword_flying` frames are added).

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_SKY_BG: Texture2D = preload("res://art/background/flappy_sword_sky_bg.png")
const TEX_TOP_SCENERY: Texture2D = preload("res://art/background/flappy_sword_top_scenery.png")
const TEX_SWORD: Texture2D = preload("res://art/objects/flappy_sword_sword.png")
const TEX_WALL_NORMAL: Texture2D = preload("res://art/objects/flappy_sword_wall_normal.png")

const INK_COLOR: Color = Color(0.14, 0.14, 0.18, 1.0)
const COLOR_IDLE: Color = Color(0.24, 0.25, 0.30, 1.0)
const COLOR_GOLD: Color = Color("#e2b629")
const COLOR_GREEN: Color = Color("#45b854")

const LOOP_DURATION_SEC: float = 5.60
## Gentle demo-only acceleration so ~1.35s steady holds and releases trace clean arcs.
const DEMO_GRAVITY: float = 1.05
const DEMO_THRUST: float = 2.10
const DEMO_MAX_SPEED: float = 0.56


signal prompt_changed(text: String, color: Color)

var _character: PartyCharacter = null
var _player_color: Color = Color("#ca3c25")

var _t: float = 0.0
var _y_norm: float = 0.72
var _vy_norm: float = 0.0
var _is_held: bool = true
var _last_prompt_text: String = ""


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ensure_nodes()
	_emit_prompt("HOLD button to rise ↑", COLOR_GREEN)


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
	_play_flight_anim()
	_sync_character()


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_t += dt
	if _t >= LOOP_DURATION_SEC:
		_t = 0.0
		_y_norm = 0.72
		_vy_norm = 0.0

	# Clean, steady hold/release rhythm (~1.4s per phase — zero flickering!):
	#   0.00..1.35s: steady HOLD    -> rises smoothly through Wall 1 upper gap
	#   1.35..2.75s: steady RELEASE -> descends smoothly through Wall 2 lower gap
	#   2.75..4.15s: steady HOLD    -> climbs smoothly through Wall 3 mid-upper gap
	#   4.15..5.60s: steady RELEASE -> glides across the finish banner to reach the end
	if _t < 1.35:
		_is_held = true
		_emit_prompt("HOLD button to rise ↑", COLOR_GREEN)
	elif _t < 2.75:
		_is_held = false
		_emit_prompt("RELEASE to descend ↓", COLOR_IDLE)
	elif _t < 4.15:
		_is_held = true
		_emit_prompt("HOLD button to rise ↑", COLOR_GREEN)
	else:
		_is_held = false
		_emit_prompt("Weave through walls to reach the end!", COLOR_GOLD)

	var accel: float = DEMO_GRAVITY - (DEMO_THRUST if _is_held else 0.0)
	_vy_norm = clampf(_vy_norm + accel * dt, -DEMO_MAX_SPEED, DEMO_MAX_SPEED)
	_y_norm = clampf(_y_norm + _vy_norm * dt, 0.14, 0.84)
	if _y_norm <= 0.14 and _vy_norm < 0.0:
		_vy_norm = 0.0
	elif _y_norm >= 0.84 and _vy_norm > 0.0:
		_vy_norm = 0.0

	_play_flight_anim()
	_sync_character()
	queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 220.0)
	var h: float = maxf(size.y, 180.0)
	var top_h: float = h * 0.20
	var tier_rect: Rect2 = Rect2(6.0, top_h + 4.0, w - 12.0, h - top_h - 10.0)

	# 1. Top scenery strip (calm sky & mountains only — monster stays a surprise!)
	if TEX_TOP_SCENERY != null:
		draw_texture_rect(TEX_TOP_SCENERY, Rect2(0.0, 0.0, w, top_h), false, Color.WHITE)
	else:
		draw_rect(Rect2(0.0, 0.0, w, top_h), Color(0.78, 0.86, 0.94, 1.0), true)

	# 2. Bordered flight sky
	if TEX_SKY_BG != null:
		draw_texture_rect(TEX_SKY_BG, tier_rect, false, Color.WHITE)
	else:
		draw_rect(tier_rect, Color(0.88, 0.93, 0.97, 1.0), true)

	# 3. Normal training walls scrolling steadily from right to left + golden finish line
	var px_char: float = tier_rect.position.x + tier_rect.size.x * 0.28
	var speed: float = tier_rect.size.x * 0.44
	_draw_demo_wall(tier_rect, px_char + (1.05 - _t) * speed, 0.34, 0.46)
	_draw_demo_wall(tier_rect, px_char + (2.85 - _t) * speed, 0.68, 0.44)
	_draw_demo_wall(tier_rect, px_char + (4.10 - _t) * speed, 0.36, 0.42)

	var fin_x: float = px_char + (5.10 - _t) * speed
	if fin_x > tier_rect.position.x - 16.0 and fin_x < tier_rect.end.x + 16.0:
		draw_rect(Rect2(fin_x - 6.0, tier_rect.position.y, 12.0, tier_rect.size.y), Color(COLOR_GOLD.r, COLOR_GOLD.g, COLOR_GOLD.b, 0.45), true)
		draw_line(Vector2(fin_x, tier_rect.position.y), Vector2(fin_x, tier_rect.end.y), COLOR_GOLD, 4.0, false)

	# 4. Flying sword + thrust flame under demo character
	var char_pos: Vector2 = _char_pos(tier_rect)
	var sw_w: float = clampf(tier_rect.size.y * 0.32, 48.0, 74.0)
	var sw_h: float = sw_w * (96.0 / 256.0)
	if _is_held:
		var hilt: Vector2 = char_pos + Vector2(-sw_w * 0.40, 4.0)
		draw_line(hilt, hilt + Vector2(-24.0, 7.0), _player_color, 7.0, false)
		draw_line(hilt, hilt + Vector2(-15.0, 4.0), Color(1.0, 0.96, 0.78, 1.0), 3.5, false)
	if TEX_SWORD != null:
		draw_set_transform(char_pos + Vector2(2.0, 5.0), clampf(_vy_norm * 0.42, -0.32, 0.28), Vector2.ONE)
		draw_texture_rect(TEX_SWORD, Rect2(-sw_w * 0.5, -sw_h * 0.5, sw_w, sw_h), false, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 5. Tier border
	draw_rect(tier_rect, INK_COLOR, false, 4.0)
	draw_rect(Rect2(tier_rect.position + Vector2(2.0, 2.0), tier_rect.size - Vector2(4.0, 4.0)), COLOR_GOLD, false, 2.0)

	# 6. Animated arcade button indicator in bottom-right
	_draw_button_indicator(w, h)

	# 7. Crisp outer frame
	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _draw_demo_wall(tier_rect: Rect2, wx: float, gap_c: float, gap_h: float) -> void:
	var ww: float = 28.0
	if wx + ww * 0.5 < tier_rect.position.x or wx - ww * 0.5 > tier_rect.end.x:
		return
	var top_y: float = tier_rect.position.y + (gap_c - gap_h * 0.5) * tier_rect.size.y
	var bot_y: float = tier_rect.position.y + (gap_c + gap_h * 0.5) * tier_rect.size.y
	var x0: float = wx - ww * 0.5
	if TEX_WALL_NORMAL != null:
		if top_y > tier_rect.position.y + 2.0:
			draw_texture_rect(TEX_WALL_NORMAL, Rect2(x0, tier_rect.position.y, ww, top_y - tier_rect.position.y), false, Color.WHITE)
		if bot_y < tier_rect.end.y - 2.0:
			draw_texture_rect(TEX_WALL_NORMAL, Rect2(x0, bot_y, ww, tier_rect.end.y - bot_y), false, Color.WHITE)


func _draw_button_indicator(w: float, h: float) -> void:
	var btn_r: float = clampf(minf(w, h) * 0.105, 22.0, 29.0)
	var btn_center: Vector2 = Vector2(w - btn_r - 16.0, h - btn_r - 14.0)

	if _is_held:
		var pulse: float = 0.5 + 0.5 * sin(_t * 10.0)
		draw_arc(btn_center, btn_r * (1.16 + 0.14 * pulse), 0.0, TAU, 20, Color(COLOR_GREEN.r, COLOR_GREEN.g, COLOR_GREEN.b, 0.82), 3.0, false)

	draw_circle(btn_center + Vector2(0.0, 4.0), btn_r + 2.5, INK_COLOR)
	var cap_y: float = 4.0 if _is_held else 0.0
	var cap_col: Color = COLOR_GREEN if _is_held else Color(0.45, 0.46, 0.50, 1.0)
	draw_circle(btn_center + Vector2(0.0, cap_y), btn_r, cap_col)
	draw_arc(btn_center + Vector2(0.0, cap_y), btn_r, 0.0, TAU, 20, INK_COLOR, 2.8, false)

	var txt: String = "HOLD" if _is_held else "DROP"
	draw_string(FONT_BOLD, btn_center + Vector2(-btn_r, cap_y + 5.0), txt, HORIZONTAL_ALIGNMENT_CENTER, btn_r * 2.0, 13, Color.WHITE)


func _char_pos(tier_rect: Rect2) -> Vector2:
	return Vector2(tier_rect.position.x + tier_rect.size.x * 0.28, tier_rect.position.y + _y_norm * tier_rect.size.y)


func _sync_character() -> void:
	if _character == null:
		return
	var w: float = maxf(size.x, 220.0)
	var h: float = maxf(size.y, 180.0)
	var top_h: float = h * 0.20
	var tier_rect: Rect2 = Rect2(6.0, top_h + 4.0, w - 12.0, h - top_h - 10.0)
	var base_sc: float = clampf(tier_rect.size.y / 620.0, 0.22, 0.34)
	_character.position = _char_pos(tier_rect) + Vector2(0.0, 2.0)
	_character.scale = Vector2(base_sc, base_sc)
	_character.rotation = clampf(_vy_norm * 0.26, -0.22, 0.20)


func _play_flight_anim() -> void:
	if _character == null:
		return
	var target_anim: StringName = &"idle"
	if _character.body_sprite != null and _character.body_sprite.sprite_frames != null and _character.body_sprite.sprite_frames.has_animation(&"sword_flying"):
		target_anim = &"sword_flying"
	if _character.body_sprite != null and _character.body_sprite.animation == target_anim and _character.body_sprite.is_playing():
		return
	_character.play_anim(target_anim)


func _emit_prompt(text: String, col: Color) -> void:
	if text == _last_prompt_text:
		return
	_last_prompt_text = text
	prompt_changed.emit(text, col)


func _ensure_nodes() -> void:
	if _character == null:
		_character = CHARACTER_SCENE.instantiate() as PartyCharacter
		_character.name = "DemoFlappyChar"
		_character.player_number = 0
		add_child(_character)
