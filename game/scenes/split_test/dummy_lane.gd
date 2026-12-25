class_name DummyBounceLane
extends Node2D
## G6 dummy split-screen lane: a bouncing PartyCharacter on a scrolling sketchy
## track, authored at a fixed vertical height so SplitScreen's Camera2D zoom
## handles every player count (1-32) and resolution (1080p / 4K) automatically.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")

const PAPER_SKY: Color = Color(0.965, 0.955, 0.930, 1.0)
const GROUND_FILL: Color = Color(0.895, 0.875, 0.830, 1.0)
const INK_COLOR: Color = Color(0.16, 0.16, 0.20, 1.0)
const TICK_COLOR: Color = Color(0.55, 0.53, 0.49, 0.75)

const SCROLL_SPEED: float = 160.0
const GRAVITY: float = 1650.0
const AUTO_BOUNCE_VEL: float = -410.0
const BOOST_JUMP_VEL: float = -620.0
const TICK_SPACING: float = 140.0

var player: Player = null
var lane_height: float = 270.0
var visible_width: float = 960.0

var _camera: Camera2D = null
var _character: PartyCharacter = null
var _ground_y: float = 92.0
var _char_x: float = -180.0
var _char_y: float = 0.0
var _vel_y: float = 0.0
var _scroll_x: float = 0.0
var _phase_offset: float = 0.0
var _sky_color: Color = PAPER_SKY
var _accent_color: Color = Color("#4d7298")
var _squash_timer: float = 0.0


func _ready() -> void:
	_ensure_nodes()


func _exit_tree() -> void:
	if ButtonHub != null and ButtonHub.slot_pressed.is_connected(_on_slot_pressed):
		ButtonHub.slot_pressed.disconnect(_on_slot_pressed)


func setup_lane(p_player: Player, p_lane_height: float, p_visible_width: float) -> void:
	player = p_player
	lane_height = maxf(120.0, p_lane_height)
	visible_width = maxf(240.0, p_visible_width)
	_ensure_nodes()

	_ground_y = lane_height * 0.34
	_update_char_anchor()

	if player != null:
		_accent_color = player.color
		_sky_color = PAPER_SKY.lerp(player.color, 0.07)
		player.apply_to_character(_character, Players.get_hat_texture(player.hat_id) if Players != null else null)
		_character.player_number = 0
		# Stagger bounce phase slightly per player so 32 lanes ripple playfully.
		_phase_offset = float(player.pid % 8) * 0.14
		_vel_y = AUTO_BOUNCE_VEL * (0.65 + 0.35 * sin(_phase_offset * 4.0))

	var char_scale: float = clampf(lane_height / 370.0, 0.55, 0.95)
	_character.scale = Vector2(char_scale, char_scale)
	_character.position = Vector2(_char_x, _ground_y)
	_character.play_anim(&"jump")

	if ButtonHub != null and not ButtonHub.slot_pressed.is_connected(_on_slot_pressed):
		ButtonHub.slot_pressed.connect(_on_slot_pressed)

	queue_redraw()


func on_lane_viewport_resized(vis_w: float, vis_h: float) -> void:
	visible_width = maxf(240.0, vis_w)
	lane_height = maxf(120.0, vis_h)
	_ground_y = lane_height * 0.34
	_update_char_anchor()
	queue_redraw()


func get_lane_camera() -> Camera2D:
	_ensure_nodes()
	return _camera


func trigger_big_bounce() -> void:
	_vel_y = BOOST_JUMP_VEL
	_squash_timer = 0.0
	if _character != null:
		_character.play_anim(&"jump")


func _process(delta: float) -> void:
	_scroll_x = fmod(_scroll_x + SCROLL_SPEED * delta, TICK_SPACING)

	_vel_y += GRAVITY * delta
	_char_y += _vel_y * delta

	if _char_y >= 0.0:
		_char_y = 0.0
		_vel_y = AUTO_BOUNCE_VEL
		_squash_timer = 0.11
		if _character != null:
			_character.play_anim(&"jump")
	elif _character != null:
		if absf(_vel_y) < 95.0:
			if _character.body_sprite.animation != &"peak":
				_character.play_anim(&"peak")
		elif _vel_y > 95.0:
			if _character.body_sprite.animation != &"fall":
				_character.play_anim(&"fall")

	if _character != null:
		var base_s: float = clampf(lane_height / 370.0, 0.55, 0.95)
		var sx: float = base_s
		var sy: float = base_s
		if _squash_timer > 0.0:
			_squash_timer = maxf(0.0, _squash_timer - delta)
			var t: float = _squash_timer / 0.11
			sx = base_s * (1.0 + 0.16 * t)
			sy = base_s * (1.0 - 0.14 * t)
		elif _vel_y < -220.0:
			sx = base_s * 0.93
			sy = base_s * 1.08
		_character.scale = Vector2(sx, sy)
		_character.position = Vector2(_char_x, _ground_y + _char_y)

	queue_redraw()


func _draw() -> void:
	var half_w: float = maxf(visible_width * 0.5 + 80.0, 640.0)
	var half_h: float = maxf(lane_height * 0.5 + 40.0, 200.0)

	# Sky backdrop
	draw_rect(Rect2(-half_w, -half_h, half_w * 2.0, half_h * 2.0), _sky_color, true)

	# Soft background hills / parallax stripes (shows 4K anti-aliasing cleanly)
	var stripe_step: float = TICK_SPACING * 2.0
	var stripe_offset: float = fmod(_scroll_x * 0.5, stripe_step)
	var x_bg: float = -half_w - stripe_offset
	while x_bg < half_w + stripe_step:
		draw_circle(Vector2(x_bg, _ground_y + 18.0), 68.0, Color(_accent_color.r, _accent_color.g, _accent_color.b, 0.08))
		x_bg += stripe_step

	# Ground fill & thick sketchy ink ground line
	draw_rect(Rect2(-half_w, _ground_y, half_w * 2.0, half_h - _ground_y + 40.0), GROUND_FILL, true)
	draw_line(Vector2(-half_w, _ground_y), Vector2(half_w, _ground_y), INK_COLOR, 4.0, true)

	# Scrolling track ticks so lane width & speed are immediately visible
	var x_tick: float = -half_w - _scroll_x
	while x_tick < half_w + TICK_SPACING:
		draw_line(Vector2(x_tick, _ground_y + 4.0), Vector2(x_tick - 14.0, _ground_y + 22.0), TICK_COLOR, 2.5, true)
		x_tick += TICK_SPACING

	# Ground shadow directly beneath the bouncing character
	var height_ratio: float = clampf(1.0 + _char_y / 180.0, 0.35, 1.0)
	var shadow_rx: float = 34.0 * height_ratio
	var shadow_col: Color = Color(0.14, 0.14, 0.18, 0.22 * height_ratio)
	draw_set_transform(Vector2(_char_x, _ground_y + 6.0), 0.0, Vector2(shadow_rx, 8.0 * height_ratio))
	draw_circle(Vector2.ZERO, 1.0, shadow_col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _on_slot_pressed(slot: int) -> void:
	if player == null or slot != player.slot:
		return
	trigger_big_bounce()
	if Sfx != null:
		Sfx.play_note(player.pid)


func _update_char_anchor() -> void:
	var aspect: float = visible_width / maxf(1.0, lane_height)
	# Wide ROWS show track ahead; near-16:9 GRID centers the character slightly left.
	if aspect >= 2.6:
		_char_x = -visible_width * 0.28
	else:
		_char_x = -visible_width * 0.12


func _ensure_nodes() -> void:
	if _camera == null:
		_camera = Camera2D.new()
		_camera.name = "LaneCamera"
		_camera.position = Vector2.ZERO
		add_child(_camera)
		_camera.make_current()

	if _character == null:
		_character = CHARACTER_SCENE.instantiate() as PartyCharacter
		_character.name = "Bouncer"
		_character.player_number = 0
		add_child(_character)
