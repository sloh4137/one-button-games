class_name FlappyBot
extends RefCounted
## Jetpack flying-sword AI bot for Flappy Sword Flying (G10).
##
## Gives each bot a distinct skill profile so a 32-bot test naturally spreads
## eliminations across Act 1 and Act 2 while allowing skilled bots to reach the
## Chinese Lion Dance Vehicle Cache at the finish line.

var pid: int = -1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Skill tier in [0.0, 1.0]: higher = tighter gap centering and fewer mistakes.
var _skill: float = 0.65
var _lookahead_sec: float = 0.22
var _deadband: float = 0.028
var _target_bias: float = 0.0
var _retarget_timer: float = 0.0
var _mistake_timer: float = 0.0
var _mistake_hold: bool = false
var _last_held: bool = false


func _init(p_pid: int, bot_seed: int = 0) -> void:
	pid = p_pid
	if bot_seed != 0:
		_rng.seed = bot_seed
	else:
		_rng.randomize()

	# Spread skills across party bots: roughly ~35% strong finishers, ~40% mid, ~25% chaotic
	_skill = clampf(_rng.randf_range(0.18, 0.98), 0.15, 0.99)
	_lookahead_sec = lerpf(0.14, 0.27, _skill)
	_deadband = lerpf(0.050, 0.018, _skill)
	_target_bias = _rng.randf_range(-0.08, 0.08) * (1.15 - _skill)


func decide_held(
	player_x: float,
	y_norm: float,
	vy_norm: float,
	world_scroll_x: float,
	walls: Array[FlappyRules.WallSpec],
	delta: float,
) -> bool:
	_retarget_timer -= delta
	if _retarget_timer <= 0.0:
		_retarget_timer = _rng.randf_range(0.45, 1.05)
		_target_bias = _rng.randf_range(-0.11, 0.11) * (1.12 - _skill)

	# Occasional human-like momentary over/under-hold (rarer for high-skill bots)
	if _mistake_timer > 0.0:
		_mistake_timer -= delta
		_last_held = _mistake_hold
		return _last_held

	var mistake_rate: float = lerpf(0.36, 0.025, _skill)
	if _rng.randf() < mistake_rate * delta:
		_mistake_timer = _rng.randf_range(0.14, 0.34) * (1.15 - _skill * 0.65)
		_mistake_hold = not _last_held
		_last_held = _mistake_hold
		return _last_held

	# Pick the nearest wall whose back edge hasn't cleared the player yet.
	var target_y: float = 0.50
	for w: FlappyRules.WallSpec in walls:
		var wall_screen_x: float = w.world_x - world_scroll_x
		if wall_screen_x + w.width * 0.55 >= player_x - FlappyRules.PLAYER_HIT_HALF_W:
			target_y = w.gap_center_norm + _target_bias
			break

	target_y = clampf(target_y, 0.14, 0.86)
	var predicted_y: float = y_norm + vy_norm * _lookahead_sec
	var err: float = predicted_y - target_y

	# Remember: smaller y_norm = higher on screen, so err > 0 means we're too low -> hold to rise!
	if err > _deadband:
		_last_held = true
	elif err < -_deadband:
		_last_held = false
	return _last_held
