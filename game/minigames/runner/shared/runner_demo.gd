class_name RunnerDemo
extends Control
## Live looping Runner demo widget for the MinigameShell Title / How-to-Play screen.
##
## Runs a PartyCharacter along the scrolling track using the real RunnerBody physics,
## demonstrating both quick-tap LOW jumps and held HIGH jumps over actual low & high
## placeholder obstacles.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const TEX_BG: Texture2D = preload("res://art/background/runner_row_bg.png")
const TEX_GROUND: Texture2D = preload("res://art/background/runner_ground.png")
const TEX_OBS_LOW: Texture2D = preload("res://art/objects/runner_obstacle_low.png")
const TEX_OBS_HIGH: Texture2D = preload("res://art/objects/runner_obstacle_high.png")

const INK_COLOR: Color = Color(0.14, 0.14, 0.18, 1.0)
const COLOR_TAP: Color = Color("#d47a22")
const COLOR_HOLD: Color = Color("#ca3c25")
const COLOR_IDLE: Color = Color(0.24, 0.25, 0.30, 1.0)

const DEMO_SPEED: float = 330.0
const LOOP_LENGTH: float = 2240.0
const WORLD_LANE_H: float = 250.0
const BASE_CHAR_SCALE: float = 0.40


class DemoObstacle extends RefCounted:
	var id: int = 0
	var is_high: bool = false
	var count: int = 1
	var x: float = 0.0
	var unit_w: float = 48.0
	var width: float = 48.0
	var height: float = 44.0
	var hold_sec: float = 0.03
	var lead_sec: float = 0.14
	var label: String = "TAP! (Low Jump)"


class DemoPuff extends RefCounted:
	var track_x: float = 0.0
	var y_off: float = 0.0
	var vel: Vector2 = Vector2.ZERO
	var radius: float = 5.0
	var age: float = 0.0
	var lifetime: float = 0.28
	var color: Color = Color.WHITE


signal prompt_changed(text: String, color: Color)

var body: RunnerBody = RunnerBody.new()

var _character: PartyCharacter = null
var _obstacles: Array[DemoObstacle] = []
var _puffs: Array[DemoPuff] = []
var _bg_tint: Color = Color.WHITE

var _track_x: float = 0.0
var _hold_rem: float = 0.0
var _last_triggered_id: int = -1
var _last_prompt_text: String = ""
var _squash_timer: float = 0.0
var _squash_kind: int = 0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_demo_course()
	_ensure_character()
	_emit_prompt("Tap = Low  ·  Hold = High", COLOR_IDLE)


func setup_player(sample_player: Player) -> void:
	_ensure_character()
	if sample_player != null:
		_bg_tint = Color.WHITE.lerp(sample_player.color, 0.08)
		sample_player.apply_to_character(
			_character,
			Players.get_hat_texture(sample_player.hat_id) if Players != null else null,
		)
	else:
		_bg_tint = Color.WHITE
		_character.player_color = Color("#ca3c25")
		_character.set_hat_by_name("party")
	_character.player_number = 0
	_character.play_anim(&"run")


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_track_x = fposmod(_track_x + DEMO_SPEED * dt, LOOP_LENGTH)
	_update_puffs(dt)

	# Drive the demo runner with the real RunnerBody jump physics.
	var want_held: bool = false
	if _hold_rem > 0.0:
		_hold_rem -= dt
		if _hold_rem > 0.0:
			want_held = true
		else:
			body.notify_release()
	else:
		var next_obs: DemoObstacle = _find_next_obstacle()
		if next_obs != null:
			var dist_to_front: float = _loop_forward_dist(_track_x, next_obs.x - next_obs.width * 0.5)
			if dist_to_front <= DEMO_SPEED * next_obs.lead_sec and dist_to_front >= 0.0 and next_obs.id != _last_triggered_id and body.on_ground:
				_last_triggered_id = next_obs.id
				body.notify_press()
				_hold_rem = next_obs.hold_sec
				want_held = true
				_emit_prompt(next_obs.label, COLOR_HOLD if (next_obs.is_high or next_obs.count > 1) else COLOR_TAP)

	body.step(dt, want_held)

	var sc: float = _world_scale()
	if body.just_jumped:
		_squash_kind = 1
		_squash_timer = 0.12
	elif body.just_landed:
		_squash_kind = 2
		_squash_timer = 0.10
		_spawn_puffs(_track_x, 4)
		_emit_prompt("Tap = Low  ·  Hold = High", COLOR_IDLE)

	_sync_character(dt, sc)
	queue_redraw()


func _draw() -> void:
	var w: float = maxf(size.x, 120.0)
	var h: float = maxf(size.y, 120.0)
	var sc: float = _world_scale()
	var ground_y: float = _ground_screen_y()
	var char_x: float = _char_screen_x()

	# 1. Parallax placeholder background
	if TEX_BG != null:
		var bg_h: float = maxf(80.0, ground_y)
		var bg_w: float = bg_h * (float(TEX_BG.get_width()) / maxf(1.0, float(TEX_BG.get_height())))
		var bg_off: float = fposmod(_track_x * 0.35 * sc, bg_w)
		var xb: float = -bg_off
		while xb < w + bg_w:
			draw_texture_rect(TEX_BG, Rect2(xb, 0.0, bg_w, bg_h), false, _bg_tint)
			xb += bg_w
	else:
		draw_rect(Rect2(0.0, 0.0, w, ground_y), _bg_tint, true)

	# 2. Scrolling placeholder ground strip
	var ground_h: float = maxf(24.0, h - ground_y)
	if TEX_GROUND != null:
		var gw: float = ground_h * (float(TEX_GROUND.get_width()) / maxf(1.0, float(TEX_GROUND.get_height())))
		var g_off: float = fposmod(_track_x * sc, gw)
		var xg: float = -g_off
		while xg < w + gw:
			draw_texture_rect(TEX_GROUND, Rect2(xg, ground_y, gw, ground_h), false, Color.WHITE)
			xg += gw
	else:
		draw_rect(Rect2(0.0, ground_y, w, ground_h), Color(0.86, 0.83, 0.77, 1.0), true)
		draw_line(Vector2(0.0, ground_y), Vector2(w, ground_y), INK_COLOR, 3.0, true)

	# 3. Ground shadow under the character
	var h_ratio: float = clampf(1.0 + body.y / 190.0, 0.35, 1.0)
	draw_set_transform(Vector2(char_x, ground_y + 3.0 * sc), 0.0, Vector2(22.0 * sc * h_ratio, 5.0 * sc * h_ratio))
	draw_circle(Vector2.ZERO, 1.0, Color(0.14, 0.14, 0.18, 0.24 * h_ratio))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 4. Repeating LOW & HIGH obstacles
	for obs: DemoObstacle in _obstacles:
		var rel_world_x: float = _loop_signed_dist(_track_x, obs.x)
		var screen_cx: float = char_x + rel_world_x * sc
		var total_px_w: float = obs.width * sc
		if screen_cx + total_px_w * 0.5 < -20.0 or screen_cx - total_px_w * 0.5 > w + 20.0:
			continue
		var tex: Texture2D = TEX_OBS_HIGH if obs.is_high else TEX_OBS_LOW
		var unit_px_w: float = obs.unit_w * sc
		var px_h: float = obs.height * sc
		var left_px: float = screen_cx - total_px_w * 0.5
		for idx: int in range(obs.count):
			var r: Rect2 = Rect2(left_px + float(idx) * unit_px_w, ground_y - px_h, unit_px_w, px_h)
			if tex != null:
				draw_texture_rect(tex, r, false, Color.WHITE)
			else:
				draw_rect(r, COLOR_HOLD if obs.is_high else COLOR_TAP, true)

	# 5. Dust puffs anchored on the ground where the character landed
	for p: DemoPuff in _puffs:
		var a: float = clampf(1.0 - (p.age / maxf(0.01, p.lifetime)), 0.0, 1.0)
		var sx: float = char_x + _loop_signed_dist(_track_x, p.track_x) * sc
		var sy: float = ground_y + p.y_off * sc
		draw_circle(Vector2(sx, sy), p.radius * sc * (0.6 + 0.5 * a), Color(p.color.r, p.color.g, p.color.b, p.color.a * a))

	# Clean sketchy border around the demo viewport
	draw_rect(Rect2(1.5, 1.5, w - 3.0, h - 3.0), INK_COLOR, false, 3.0)


func _build_demo_course() -> void:
	_obstacles.clear()
	var specs: Array[Dictionary] = [
		{"x": 420.0,  "high": false, "count": 1, "hold": 0.03, "lead": 0.14, "label": "TAP! (Low Jump)"},
		{"x": 960.0,  "high": true,  "count": 1, "hold": 0.29, "lead": 0.22, "label": "HOLD! (High Jump)"},
		{"x": 1520.0, "high": false, "count": 1, "hold": 0.03, "lead": 0.14, "label": "TAP! (Low Jump)"},
		{"x": 2000.0, "high": false, "count": 2, "hold": 0.20, "lead": 0.15, "label": "HOLD! (Clear 2 Boxes)"},
	]
	for i: int in range(specs.size()):
		var s: Dictionary = specs[i]
		var obs: DemoObstacle = DemoObstacle.new()
		obs.id = i
		obs.is_high = bool(s["high"])
		obs.count = int(s["count"])
		obs.unit_w = RunnerCourse.HIGH_WIDTH if obs.is_high else RunnerCourse.LOW_WIDTH
		obs.width = obs.unit_w * float(obs.count)
		obs.height = RunnerCourse.HIGH_HEIGHT if obs.is_high else RunnerCourse.LOW_HEIGHT
		obs.x = float(s["x"])
		obs.hold_sec = float(s["hold"])
		obs.lead_sec = float(s["lead"])
		obs.label = String(s["label"])
		_obstacles.append(obs)


func _find_next_obstacle() -> DemoObstacle:
	var best: DemoObstacle = null
	var best_dist: float = INF
	for obs: DemoObstacle in _obstacles:
		var d: float = _loop_forward_dist(_track_x, obs.x - obs.width * 0.5)
		if d < best_dist:
			best_dist = d
			best = obs
	return best


func _loop_forward_dist(from_x: float, to_x: float) -> float:
	return fposmod(to_x - from_x, LOOP_LENGTH)


func _loop_signed_dist(from_x: float, to_x: float) -> float:
	var d: float = fposmod(to_x - from_x + LOOP_LENGTH * 0.5, LOOP_LENGTH) - LOOP_LENGTH * 0.5
	return d


func _world_scale() -> float:
	return clampf(maxf(size.y, 160.0) / WORLD_LANE_H, 0.65, 1.35)


func _ground_screen_y() -> float:
	return maxf(size.y, 160.0) * 0.80


func _char_screen_x() -> float:
	return maxf(size.x, 240.0) * 0.22


func _char_screen_pos() -> Vector2:
	return Vector2(_char_screen_x(), _ground_screen_y() + body.y * _world_scale())


func _sync_character(delta: float, sc: float) -> void:
	if _character == null:
		return
	var anim: StringName = body.get_anim_name()
	if _character.body_sprite != null and _character.body_sprite.animation != anim:
		_character.play_anim(anim)
	if _character.body_sprite != null:
		_character.body_sprite.speed_scale = 1.15 if anim == &"run" else 1.0

	var base_s: float = BASE_CHAR_SCALE * sc
	var sx: float = base_s
	var sy: float = base_s
	if _squash_timer > 0.0:
		_squash_timer = maxf(0.0, _squash_timer - delta)
		var t: float = _squash_timer / 0.12
		if _squash_kind == 1:
			sx = base_s * (1.0 - 0.14 * t)
			sy = base_s * (1.0 + 0.18 * t)
		elif _squash_kind == 2:
			sx = base_s * (1.0 + 0.18 * t)
			sy = base_s * (1.0 - 0.15 * t)
	_character.scale = Vector2(sx, sy)
	_character.position = _char_screen_pos()


func _spawn_puffs(origin_track_x: float, count: int) -> void:
	for i: int in range(count):
		var p: DemoPuff = DemoPuff.new()
		var spread: float = (float(i) / maxf(1.0, float(count - 1)) - 0.5) * 2.0
		p.track_x = fposmod(origin_track_x + spread * 10.0, LOOP_LENGTH)
		p.y_off = -3.0 - float(i % 2) * 3.0
		p.vel = Vector2(spread * 34.0, -20.0 - float(i % 3) * 12.0)
		p.radius = 4.5 + float(i % 3) * 1.6
		p.lifetime = 0.26 + float(i % 2) * 0.08
		p.color = Color(0.86, 0.82, 0.75, 0.85)
		_puffs.append(p)


func _update_puffs(delta: float) -> void:
	for i: int in range(_puffs.size() - 1, -1, -1):
		var p: DemoPuff = _puffs[i]
		p.age += delta
		if p.age >= p.lifetime:
			_puffs.remove_at(i)
		else:
			p.track_x = fposmod(p.track_x + p.vel.x * delta, LOOP_LENGTH)
			p.y_off += p.vel.y * delta
			p.vel *= maxf(0.0, 1.0 - 5.0 * delta)


func _emit_prompt(text: String, col: Color) -> void:
	if text == _last_prompt_text:
		return
	_last_prompt_text = text
	prompt_changed.emit(text, col)


func _ensure_character() -> void:
	if _character == null:
		_character = CHARACTER_SCENE.instantiate() as PartyCharacter
		_character.name = "DemoRunnerChar"
		_character.player_number = 0
		_character.z_index = 4
		add_child(_character)
