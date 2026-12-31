class_name BasketballCourt
extends Node2D
## One 1920x1080 flat basketball court hosting a single 1v1 or 2v2 pod match.
##
## Features:
##   - Solid pod-to-pod collision physics (PodPlatformerRules.resolve_pod_collisions):
##     pods cannot walk past each other and must jump over opponents!
##   - Live parabolic trajectory arc preview while holding Shoot (auto-oriented
##     toward the team's target hoop) + real rim/backboard/floor ball physics.
##   - Auto-pickup loose ball, defending Shoot-button steal swipe, and mid-air
##     jump-blocking of rival shots.
##   - 60-second match clock with automatic sudden-death overtime on ties!

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_COURT_BG: Texture2D = preload("res://art/background/bball_court_bg.png")
const TEX_BALL: Texture2D = preload("res://art/objects/bball_ball.png")
const TEX_HOOP_LEFT: Texture2D = preload("res://art/objects/bball_hoop_left.png")
const TEX_HOOP_RIGHT: Texture2D = preload("res://art/objects/bball_hoop_right.png")

const INK_DARK: Color = Color(0.11, 0.12, 0.16, 1.0)
const GOLD_GLOW: Color = Color(1.0, 0.88, 0.34, 1.0)
const ORANGE_BALL: Color = Color(0.92, 0.45, 0.15, 1.0)
const HUD_BG: Color = Color(0.10, 0.11, 0.16, 0.88)


class FloatingCallout extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var text: String = ""
	var color: Color = Color.WHITE
	var age: float = 0.0
	var max_age: float = 1.15
	var font_size: int = 34


class ForegroundCanvas extends Node2D:
	var court: BasketballCourt = null

	func _draw() -> void:
		if court != null:
			court._draw_foreground(self)


## Match identity & teams
var match_label: String = "MATCH"
var left_team_id: int = 0
var right_team_id: int = 1
var left_team_name: String = "Team A"
var right_team_name: String = "Team B"
var left_team_hats: Array[String] = []
var right_team_hats: Array[String] = []

## Active pods on this court (2 pods in 1v1, up to 4 pods in 2v2)
var pods: Array[PodRig] = []
var pid_to_pod: Dictionary = {}   # pid -> PodRig
var pod_by_id: Dictionary = {}    # pod_id -> PodRig

## Score & clock state
var match_duration_sec: float = BasketballRules.DEFAULT_MATCH_SECONDS
var time_remaining: float = BasketballRules.DEFAULT_MATCH_SECONDS
var left_score: int = 0
var right_score: int = 0
var is_overtime: bool = false
var is_finished: bool = false
var winner_team_id: int = -1
var winner_side: int = 0          # -1 left, +1 right

## Live basketball state
var ball_pos: Vector2 = BasketballRules.TIPOFF_DROP_POS
var ball_vel: Vector2 = Vector2.ZERO
var ball_spin: float = 0.0
var ball_holder: PodRig = null
var last_shooter: PodRig = null
var last_shooter_team: int = 0
var last_shot_in_hot_zone: bool = false
var ball_flight_time: float = 0.0
var ball_trail: Array[Vector2] = []

## Point-to-point 2D Hot Zone & Pump Fake tracking
var hot_zone_index: int = 0
var last_pump_fake_pod: PodRig = null
var last_pump_fake_age: float = 99.0

var _score_freeze_timer: float = 0.0
var _left_net_swish: float = 0.0
var _right_net_swish: float = 0.0
var _elapsed: float = 0.0
var _ready_practice: bool = false
var _callouts: Array[FloatingCallout] = []
var _pending_events: Dictionary = {}

var _pods_root: Node2D = null
var _fg_canvas: ForegroundCanvas = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func setup_match(
	p_match_label: String,
	p_left_team: Dictionary,
	p_right_team: Dictionary,
	pod_players_map: Dictionary,
	p_match_seconds: float = BasketballRules.DEFAULT_MATCH_SECONDS,
	p_seed: int = 0,
) -> void:
	match_label = p_match_label
	left_team_id = int(p_left_team["team_id"])
	right_team_id = int(p_right_team["team_id"])
	left_team_name = String(p_left_team["name"])
	right_team_name = String(p_right_team["name"])
	left_team_hats.clear()
	for h: Variant in (p_left_team.get("hats", []) as Array):
		left_team_hats.append(String(h))
	right_team_hats.clear()
	for h: Variant in (p_right_team.get("hats", []) as Array):
		right_team_hats.append(String(h))

	match_duration_sec = maxf(5.0, p_match_seconds)
	time_remaining = match_duration_sec
	left_score = 0
	right_score = 0
	is_overtime = false
	is_finished = false
	winner_team_id = -1
	winner_side = 0
	_score_freeze_timer = 0.0
	_left_net_swish = 0.0
	_right_net_swish = 0.0
	_elapsed = 0.0
	_callouts.clear()
	ball_trail.clear()

	if p_seed != 0:
		_rng.seed = p_seed
	else:
		_rng.randomize()
	hot_zone_index = BasketballRules.pick_hot_zone_index(_rng, -1)
	last_pump_fake_pod = null
	last_pump_fake_age = 99.0

	for child: Node in get_children():
		child.queue_free()
	pods.clear()
	pid_to_pod.clear()
	pod_by_id.clear()

	_pods_root = Node2D.new()
	_pods_root.name = "Pods"
	add_child(_pods_root)

	var left_pods: Array = p_left_team["pod_ids"] as Array
	var right_pods: Array = p_right_team["pod_ids"] as Array
	var spawns: Dictionary = BasketballRules.get_court_spawn_positions(left_pods.size(), right_pods.size())
	var left_spawns: Array = spawns["left"] as Array
	var right_spawns: Array = spawns["right"] as Array

	for i: int in range(left_pods.size()):
		var pid_id: int = int(left_pods[i])
		var sp: Vector2 = left_spawns[mini(i, left_spawns.size() - 1)] as Vector2
		_spawn_court_pod(pid_id, pod_players_map.get(pid_id, []) as Array, sp, -1, BasketballRules.TEAM_COLOR_LEFT)

	for i: int in range(right_pods.size()):
		var pid_id: int = int(right_pods[i])
		var sp: Vector2 = right_spawns[mini(i, right_spawns.size() - 1)] as Vector2
		_spawn_court_pod(pid_id, pod_players_map.get(pid_id, []) as Array, sp, 1, BasketballRules.TEAM_COLOR_RIGHT)

	_fg_canvas = ForegroundCanvas.new()
	_fg_canvas.name = "CourtForeground"
	_fg_canvas.court = self
	add_child(_fg_canvas)

	_reset_for_tipoff(false)
	queue_redraw()
	_fg_canvas.queue_redraw()


func _spawn_court_pod(
	p_pod_id: int,
	raw_players: Array,
	spawn_pos: Vector2,
	p_team_side: int,
	p_team_color: Color,
) -> void:
	var members: Array[Player] = []
	for p_var: Variant in raw_players:
		if p_var is Player:
			members.append(p_var as Player)
	var rig: PodRig = PodRig.new()
	rig.name = "Pod_%d" % p_pod_id
	_pods_root.add_child(rig)
	rig.setup_pod(p_pod_id, members, spawn_pos, 1 if p_team_side < 0 else -1)
	rig.set_basketball_mode(p_team_side, p_team_color)
	rig.basketball_shot.connect(_on_pod_shot)
	rig.pump_faked.connect(_on_pod_pump_faked)
	rig.steal_swiped.connect(_on_pod_steal_swiped)
	pods.append(rig)
	pod_by_id[p_pod_id] = rig
	for p: Player in members:
		pid_to_pod[p.pid] = rig


func set_ready_practice(enabled: bool) -> void:
	_ready_practice = enabled
	if enabled:
		_reset_for_tipoff(false)


func start_match() -> void:
	_ready_practice = false
	time_remaining = match_duration_sec
	left_score = 0
	right_score = 0
	is_overtime = false
	is_finished = false
	winner_team_id = -1
	winner_side = 0
	_callouts.clear()
	_reset_for_tipoff(true)
	_spawn_callout(Vector2(BasketballRules.CENTER_X, 390.0), "TIP-OFF!", GOLD_GLOW, 44)


func get_pod_for_pid(pid: int) -> PodRig:
	return pid_to_pod.get(pid, null) as PodRig


## Returns the Ready Check anchor in 1920x1080 court-local coordinates.
func get_player_ready_anchor_local(pid: int) -> Dictionary:
	var rig: PodRig = get_pod_for_pid(pid)
	if rig == null:
		return {}
	for i: int in range(rig.seat_players.size()):
		var p: Player = rig.seat_players[i]
		if p != null and p.pid == pid:
			return rig.get_seat_ready_anchor(i)
	return {}


## Steps movement, jumping, and solid pod collisions during Ready Check so players
## can test bumping and jumping over each other before tip-off!
func step_ready_practice(delta: float, held_map: Dictionary) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	for rig: PodRig in pods:
		var target_rim: Vector2 = BasketballRules.target_rim_for_team(rig.team_side)
		rig.step_basketball_pod(dt, held_map, target_rim, ball_pos, false)
	_resolve_all_pod_collisions()
	queue_redraw()
	if _fg_canvas != null:
		_fg_canvas.queue_redraw()


## Steps one live match tick. Returns event dictionary for parent audio & bracket sync.
func step_live(delta: float, held_map: Dictionary) -> Dictionary:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	_pending_events = {
		"scored_points": 0,
		"is_three": false,
		"stolen": false,
		"blocked": false,
		"shot": false,
		"bounced_rim": false,
		"overtime_started": false,
		"just_finished": false,
		"finished": is_finished,
		"winner_team_id": winner_team_id,
	}

	_left_net_swish = maxf(0.0, _left_net_swish - dt * 1.9)
	_right_net_swish = maxf(0.0, _right_net_swish - dt * 1.9)
	last_pump_fake_age += dt
	_tick_callouts(dt)

	if is_finished:
		queue_redraw()
		if _fg_canvas != null:
			_fg_canvas.queue_redraw()
		return _pending_events

	# Post-basket celebration freeze before resetting for next tip-off
	if _score_freeze_timer > 0.0:
		_score_freeze_timer -= dt
		# Let the basketball drop gracefully through the net during the celebration
		var drop_res: Dictionary = BasketballRules.step_ball_physics(ball_pos, ball_vel, dt)
		ball_pos = drop_res["pos"] as Vector2
		ball_vel = drop_res["vel"] as Vector2
		ball_spin += ball_vel.x * dt * 0.015
		if _score_freeze_timer <= 0.0:
			if is_overtime and left_score != right_score:
				_conclude_match()
			else:
				hot_zone_index = BasketballRules.pick_hot_zone_index(_rng, hot_zone_index)
				_reset_for_tipoff(true)
		queue_redraw()
		if _fg_canvas != null:
			_fg_canvas.queue_redraw()
		return _pending_events

	# 1. Tick match clock (pauses in sudden-death overtime)
	if not is_overtime:
		time_remaining = maxf(0.0, time_remaining - dt)
		if time_remaining <= 0.0:
			if left_score != right_score:
				_conclude_match()
				queue_redraw()
				if _fg_canvas != null:
					_fg_canvas.queue_redraw()
				return _pending_events
			else:
				is_overtime = true
				_pending_events["overtime_started"] = true
				_spawn_callout(Vector2(BasketballRules.CENTER_X, 340.0), "OVERTIME! NEXT BASKET WINS!", GOLD_GLOW, 44)

	# 2. Step all pods (movement, jump, auto-face, power charge, pump fake, steal lunge)
	var ball_ref_pos: Vector2 = ball_holder.get_ball_hold_world_pos() if ball_holder != null else ball_pos
	var was_swinging: Dictionary = {}
	for rig: PodRig in pods:
		was_swinging[rig] = rig.steal_swing_timer > 0.0
		var target_rim: Vector2 = BasketballRules.target_rim_for_team(rig.team_side)
		rig.step_basketball_pod(dt, held_map, target_rim, ball_ref_pos, true)

	# 3. Solid pod-to-pod collision physics (pods cannot walk past each other; must jump!)
	_resolve_all_pod_collisions()

	# Refresh short launch arrow angle after collision position adjustments
	for rig: PodRig in pods:
		if rig.has_ball:
			rig.refresh_basketball_preview(BasketballRules.target_rim_for_team(rig.team_side))

	# 3b. Active steal lunge / in-air swipe hit checks & end-of-swing whiff penalty
	for rig: PodRig in pods:
		if rig.steal_swing_timer > 0.0 and not rig.steal_swing_hit:
			_try_steal_lunge_hit(rig)
		elif bool(was_swinging.get(rig, false)) and rig.steal_swing_timer <= 0.0 and not rig.steal_swing_hit:
			rig.apply_steal_whiff_recovery()
			_spawn_callout(rig.position + Vector2(0.0, -124.0), "WHIFF!", Color(1.0, 0.56, 0.38, 1.0), 24)

	# 4. Step basketball (either held by a pod or flying/bouncing freely)
	if ball_holder != null:
		ball_pos = ball_holder.get_ball_hold_world_pos()
		ball_vel = ball_holder.velocity
		ball_flight_time = 0.0
		ball_trail.clear()
	else:
		ball_flight_time += dt
		var b_res: Dictionary = BasketballRules.step_ball_physics(ball_pos, ball_vel, dt)
		ball_pos = b_res["pos"] as Vector2
		ball_vel = b_res["vel"] as Vector2
		ball_spin += ball_vel.x * dt * 0.018
		if bool(b_res["bounced_rim"]):
			_pending_events["bounced_rim"] = true
		# Preserve `last_shot_in_hot_zone` across rim, backboard, and floor rebounds!
		# It only resets when a pod grabs, blocks, or steals the ball (or a new shot is fired).

		# Maintain crisp flight trail while airborne
		if ball_vel.length() > 380.0 and ball_pos.y < BasketballRules.GROUND_Y - 45.0:
			ball_trail.append(ball_pos)
			if ball_trail.size() > 14:
				ball_trail.remove_at(0)
		elif not ball_trail.is_empty():
			ball_trail.remove_at(0)

		var scored_hoop: int = int(b_res["scored_hoop"])
		if scored_hoop != 0:
			_handle_basket_scored(scored_hoop)
		else:
			_check_midair_blocks_and_pickups()

	queue_redraw()
	if _fg_canvas != null:
		_fg_canvas.queue_redraw()
	return _pending_events


func _resolve_all_pod_collisions() -> void:
	if pods.size() < 2:
		return
	var states: Array[Dictionary] = []
	for rig: PodRig in pods:
		states.append({
			"pos": rig.position,
			"prev_pos": rig.prev_position,
			"vel": rig.velocity,
			"on_ground": rig.on_ground,
		})

	var min_x: float = BasketballRules.COURT_LEFT_X + PodPlatformerRules.POD_HALF_W
	var max_x: float = BasketballRules.COURT_RIGHT_X - PodPlatformerRules.POD_HALF_W
	var top_y: float = BasketballRules.COURT_TOP_Y + PodPlatformerRules.POD_HEIGHT
	var resolved: Array[Dictionary] = PodPlatformerRules.resolve_pod_collisions(states, min_x, max_x, top_y)

	for i: int in range(pods.size()):
		var rig: PodRig = pods[i]
		var st: Dictionary = resolved[i]
		rig.position = st["pos"] as Vector2
		rig.velocity = st["vel"] as Vector2
		rig.on_ground = bool(st["on_ground"])


func _on_pod_shot(pod: PodRig, origin_pos: Vector2, launch_vel: Vector2, _shooter_pid: int) -> void:
	if is_finished or _score_freeze_timer > 0.0:
		return
	ball_holder = null
	ball_pos = origin_pos
	ball_vel = launch_vel
	ball_flight_time = 0.0
	ball_trail.clear()
	last_shooter = pod
	last_shooter_team = pod.team_side
	# 2D Hot Zone counts when >= 60% of the pod's body area (horizontal + vertical) is inside!
	last_shot_in_hot_zone = BasketballRules.is_body_in_hot_zone(pod.get_hitbox_rect(), hot_zone_index)
	_pending_events["shot"] = true


func _on_pod_pump_faked(pod: PodRig, fake_pos: Vector2, _faker_pid: int) -> void:
	if is_finished or _score_freeze_timer > 0.0:
		return
	last_pump_fake_pod = pod
	last_pump_fake_age = 0.0
	_spawn_callout(fake_pos + Vector2(0.0, -42.0), "FAKE!", Color("#ffe875"), 28)


func _on_pod_steal_swiped(swiper: PodRig, _swipe_origin: Vector2, _swipe_facing: int, _swiper_pid: int) -> void:
	if is_finished or _score_freeze_timer > 0.0:
		return
	_try_steal_lunge_hit(swiper)


func _try_steal_lunge_hit(swiper: PodRig) -> bool:
	if ball_holder == null or ball_holder.team_side == swiper.team_side or ball_holder.steal_immunity_timer > 0.0:
		return false
	var victim: PodRig = ball_holder
	# Strictly disallow stealing from behind — must be in front of the carrier or on top of them!
	if not BasketballRules.can_steal_from_carrier(swiper.position, victim.position, victim.facing_dir):
		return false

	var swipe_origin: Vector2 = swiper.get_head_world_pos()
	var v_center: Vector2 = victim.position + Vector2(0.0, -54.0)
	var dx: float = (v_center.x - swipe_origin.x) * float(swiper.facing_dir)
	var dy: float = absf(v_center.y - swipe_origin.y)
	if not (dx >= -46.0 and dx <= BasketballRules.STEAL_REACH_X and dy <= BasketballRules.STEAL_REACH_Y):
		return false

	# Clean steal! Pop the ball loose upward (no whiff penalty!)
	var hold_pos: Vector2 = victim.get_ball_hold_world_pos()
	swiper.steal_swing_hit = true
	swiper.steal_swing_timer = 0.0
	victim.clear_ball(BasketballRules.PICKUP_LOCKOUT_SEC)
	ball_holder = null
	ball_pos = hold_pos
	ball_vel = Vector2(float(swiper.facing_dir) * 240.0, -520.0)
	ball_flight_time = 0.0
	last_shooter = null
	last_shooter_team = 0
	last_shot_in_hot_zone = false
	_pending_events["stolen"] = true
	_spawn_callout(hold_pos + Vector2(0.0, -34.0), "STEAL!", Color("#56e0f5"), 34)
	return true


func _check_midair_blocks_and_pickups() -> void:
	var ball_r: float = BasketballRules.BALL_RADIUS
	# 1. Body-blocking: defenders jump into an airborne shot to block it with their body!
	if last_shooter != null and ball_flight_time >= BasketballRules.BLOCK_ARM_DELAY_SEC and ball_vel.length() > 360.0 and ball_pos.y < BasketballRules.GROUND_Y - 82.0:
		for rig: PodRig in pods:
			if rig.team_side == last_shooter_team:
				continue
			var hb: Rect2 = rig.get_hitbox_rect().grow(ball_r * 0.72)
			if hb.has_point(ball_pos):
				var deflect_dir: float = -signf(ball_vel.x) if absf(ball_vel.x) > 40.0 else float(rig.facing_dir)
				ball_vel = Vector2(deflect_dir * maxf(320.0, absf(ball_vel.x) * 0.55) + rig.velocity.x * 0.35, -420.0)
				last_shooter = null
				last_shooter_team = 0
				last_shot_in_hot_zone = false
				ball_flight_time = 0.0
				_pending_events["blocked"] = true
				_spawn_callout(ball_pos + Vector2(0.0, -36.0), "BLOCKED!", Color("#ff7659"), 36)
				return

	# 2. Check loose-ball auto-pickup (ignore pods with active pickup lockout or teammates under a rising shot)
	var best_picker: PodRig = null
	var best_d2: float = INF
	for rig: PodRig in pods:
		if rig.pickup_lockout_timer > 0.0 or rig.whiff_recovery_timer > 0.0:
			continue
		if last_shooter != null and rig.team_side == last_shooter_team and ball_flight_time < 0.45 and ball_vel.y < 80.0:
			continue
		var grab_rect: Rect2 = rig.get_hitbox_rect().grow(ball_r * 0.85)
		if grab_rect.has_point(ball_pos):
			var d2: float = rig.get_head_world_pos().distance_squared_to(ball_pos)
			if d2 < best_d2:
				best_d2 = d2
				best_picker = rig

	if best_picker != null:
		ball_holder = best_picker
		best_picker.give_ball(true)
		last_shooter = null
		last_shooter_team = 0
		last_shot_in_hot_zone = false
		ball_trail.clear()


func _handle_basket_scored(scored_hoop: int) -> void:
	# scored_hoop == +1 (Right hoop) -> Left team scores!
	# scored_hoop == -1 (Left hoop)  -> Right team scores!
	var scoring_side: int = -1 if scored_hoop > 0 else 1
	var is_hot: bool = last_shot_in_hot_zone and last_shooter_team == scoring_side
	var pts: int = 3 if is_hot else 2
	if scoring_side < 0:
		left_score += pts
		_right_net_swish = 1.0
	else:
		right_score += pts
		_left_net_swish = 1.0

	var rim_pos: Vector2 = BasketballRules.RIGHT_RIM_CENTER if scored_hoop > 0 else BasketballRules.LEFT_RIM_CENTER
	var msg: String = "HOT ZONE! +3" if is_hot else "SWISH! +2"
	var col: Color = GOLD_GLOW if is_hot else (BasketballRules.TEAM_COLOR_LEFT if scoring_side < 0 else BasketballRules.TEAM_COLOR_RIGHT)
	_spawn_callout(rim_pos + Vector2(0.0, -76.0), msg, col, 44 if is_hot else 36)

	_pending_events["scored_points"] = pts
	_pending_events["is_three"] = is_hot
	_score_freeze_timer = BasketballRules.SCORE_FREEZE_SEC
	ball_vel.x *= 0.25
	ball_vel.y = maxf(ball_vel.y * 0.45, 160.0)
	last_shooter = null
	last_shooter_team = 0
	last_shot_in_hot_zone = false

	# Freeze pod inputs cleanly during score celebration
	for rig: PodRig in pods:
		rig.clear_ball(0.0)


func _conclude_match() -> void:
	if is_finished:
		return
	is_finished = true
	_pending_events["just_finished"] = true
	_pending_events["finished"] = true
	if left_score >= right_score:
		winner_side = -1
		winner_team_id = left_team_id
	else:
		winner_side = 1
		winner_team_id = right_team_id
	_pending_events["winner_team_id"] = winner_team_id
	for rig: PodRig in pods:
		rig.clear_ball(0.0)


func _reset_for_tipoff(add_horizontal_nudge: bool) -> void:
	var left_rigs: Array[PodRig] = []
	var right_rigs: Array[PodRig] = []
	for rig: PodRig in pods:
		if rig.team_side < 0:
			left_rigs.append(rig)
		else:
			right_rigs.append(rig)

	var spawns: Dictionary = BasketballRules.get_court_spawn_positions(left_rigs.size(), right_rigs.size())
	var left_sp: Array = spawns["left"] as Array
	var right_sp: Array = spawns["right"] as Array

	for i: int in range(left_rigs.size()):
		left_rigs[i].reset_state(left_sp[mini(i, left_sp.size() - 1)] as Vector2, 1)
	for i: int in range(right_rigs.size()):
		right_rigs[i].reset_state(right_sp[mini(i, right_sp.size() - 1)] as Vector2, -1)

	ball_holder = null
	last_shooter = null
	last_shooter_team = 0
	last_shot_in_hot_zone = false
	ball_flight_time = 0.0
	ball_trail.clear()
	var toss: Dictionary = BasketballRules.compute_tipoff_toss(_rng, add_horizontal_nudge)
	ball_pos = toss["pos"] as Vector2
	ball_vel = toss["vel"] as Vector2


func _spawn_callout(pos: Vector2, text: String, col: Color, font_size: int = 34) -> void:
	var c: FloatingCallout = FloatingCallout.new()
	c.pos = pos
	c.text = text
	c.color = col
	c.font_size = font_size
	_callouts.append(c)


func _tick_callouts(dt: float) -> void:
	for i: int in range(_callouts.size() - 1, -1, -1):
		var c: FloatingCallout = _callouts[i]
		c.age += dt
		c.pos.y -= 52.0 * dt
		if c.age >= c.max_age:
			_callouts.remove_at(i)


# ---------------------------------------------------------------------------
# Court Background, Hoops, Basketball, Scorebug & Overlays Drawing
# ---------------------------------------------------------------------------

func _draw() -> void:
	# 1. Court backdrop
	if TEX_COURT_BG != null:
		draw_texture_rect(TEX_COURT_BG, Rect2(Vector2.ZERO, BasketballRules.COURT_SIZE), false, Color.WHITE)
	else:
		draw_rect(Rect2(Vector2.ZERO, BasketballRules.COURT_SIZE), Color(0.93, 0.89, 0.82, 1.0), true)

	# 2. Point-to-point grounded 2D 3PT Hot Zone (fixed during each point; relocates after every basket!)
	var hz: Rect2 = BasketballRules.get_hot_zone_rect(hot_zone_index)
	var pulse: float = 0.72 + 0.28 * sin(_elapsed * 5.0)
	draw_rect(hz, Color(GOLD_GLOW.r, GOLD_GLOW.g, GOLD_GLOW.b, 0.13 * pulse), true)
	draw_rect(hz, Color(GOLD_GLOW.r, GOLD_GLOW.g, GOLD_GLOW.b, 0.80), false, 4.5)
	draw_rect(Rect2(hz.position.x, BasketballRules.GROUND_Y, hz.size.x, 100.0), Color(GOLD_GLOW.r, GOLD_GLOW.g, GOLD_GLOW.b, 0.36 * pulse), true)
	draw_line(Vector2(hz.position.x, BasketballRules.GROUND_Y), Vector2(hz.position.x, 1080.0), GOLD_GLOW, 5.0)
	draw_line(Vector2(hz.end.x, BasketballRules.GROUND_Y), Vector2(hz.end.x, 1080.0), GOLD_GLOW, 5.0)
	draw_line(Vector2(hz.position.x, BasketballRules.GROUND_Y + 3.0), Vector2(hz.end.x, BasketballRules.GROUND_Y + 3.0), GOLD_GLOW, 6.0)
	draw_string_outline(FONT_BOLD, Vector2(hz.position.x, 1054.0), "3PT HOT ZONE", HORIZONTAL_ALIGNMENT_CENTER, hz.size.x, 24, 5, INK_DARK)
	draw_string(FONT_BOLD, Vector2(hz.position.x, 1054.0), "3PT HOT ZONE", HORIZONTAL_ALIGNMENT_CENTER, hz.size.x, 24, GOLD_GLOW)

	# 3. Left & Right Hoops (with backboard + stanchion behind pods)
	_draw_hoop(true, _left_net_swish)
	_draw_hoop(false, _right_net_swish)


func _draw_hoop(is_left: bool, swish_amt: float) -> void:
	var rim: Vector2 = BasketballRules.LEFT_RIM_CENTER if is_left else BasketballRules.RIGHT_RIM_CENTER
	var tex: Texture2D = TEX_HOOP_LEFT if is_left else TEX_HOOP_RIGHT
	# Align texture rim (y=177 in 256x384, x=147 left / x=109 right) to exact physics rim center
	var rect: Rect2
	if is_left:
		rect = Rect2(rim.x - 147.0, rim.y - 177.0, 256.0, 384.0)
	else:
		rect = Rect2(rim.x - 109.0, rim.y - 177.0, 256.0, 384.0)
	if tex != null:
		draw_texture_rect(tex, rect, false, Color.WHITE)

	# Animated golden glow & net swish ripple on score
	if swish_amt > 0.01:
		var pulse_r: float = BasketballRules.RIM_HALF_WIDTH + (1.0 - swish_amt) * 44.0
		draw_arc(rim, pulse_r, 0.0, TAU, 28, Color(GOLD_GLOW.r, GOLD_GLOW.g, GOLD_GLOW.b, swish_amt * 0.9), 6.0, true)

	# Crisp physics rim lip indicator so the exact target opening is unmistakable
	var rim_l: Vector2 = Vector2(rim.x - BasketballRules.RIM_HALF_WIDTH, rim.y)
	var rim_r: Vector2 = Vector2(rim.x + BasketballRules.RIM_HALF_WIDTH, rim.y)
	draw_line(rim_l, rim_r, ORANGE_BALL, 8.0, true)
	draw_circle(rim_l, 7.0, INK_DARK)
	draw_circle(rim_r, 7.0, INK_DARK)


func _draw_foreground(canvas: Node2D) -> void:
	# 1. Free-flying basketball (when not held by a pod)
	if ball_holder == null:
		# Floor shadow directly below ball
		var h_above: float = maxf(0.0, BasketballRules.GROUND_Y - ball_pos.y)
		var sh_scale: float = clampf(1.0 - h_above / 750.0, 0.30, 1.0)
		var sh_w: float = 52.0 * sh_scale
		canvas.draw_rect(Rect2(ball_pos.x - sh_w * 0.5, BasketballRules.GROUND_Y - 4.0, sh_w, 8.0), Color(0.08, 0.09, 0.12, 0.28 * sh_scale), true)

		# Flight trail (fiery gold on Hot Zone 3pt attempts)
		for i: int in range(ball_trail.size()):
			var frac: float = float(i + 1) / float(ball_trail.size() + 1)
			var t_col: Color = Color(1.0, 0.84, 0.26, frac * 0.55) if last_shot_in_hot_zone else Color(1.0, 0.62, 0.24, frac * 0.38)
			canvas.draw_circle(ball_trail[i], BasketballRules.BALL_RADIUS * frac * 0.78, t_col)

		var b_sz: float = BasketballRules.BALL_RADIUS * 2.0
		canvas.draw_set_transform(ball_pos, ball_spin, Vector2.ONE)
		if TEX_BALL != null:
			canvas.draw_texture_rect(TEX_BALL, Rect2(-b_sz * 0.5, -b_sz * 0.5, b_sz, b_sz), false, Color.WHITE)
		else:
			canvas.draw_circle(Vector2.ZERO, BasketballRules.BALL_RADIUS, ORANGE_BALL)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 2. Floating callouts ("SWISH! +2", "3 POINTER! +3", "STEAL!", "BLOCKED!")
	for c: FloatingCallout in _callouts:
		var alpha: float = clampf(1.0 - (c.age / c.max_age) * 0.85, 0.0, 1.0)
		var col_a: Color = Color(c.color.r, c.color.g, c.color.b, alpha)
		var ink_a: Color = Color(INK_DARK.r, INK_DARK.g, INK_DARK.b, alpha)
		canvas.draw_string_outline(FONT_BOLD, Vector2(c.pos.x - 360.0, c.pos.y), c.text, HORIZONTAL_ALIGNMENT_CENTER, 720.0, c.font_size, 8, ink_a)
		canvas.draw_string(FONT_BOLD, Vector2(c.pos.x - 360.0, c.pos.y), c.text, HORIZONTAL_ALIGNMENT_CENTER, 720.0, c.font_size, col_a)

	# 3. Top court scorebug HUD
	_draw_scorebug(canvas)

	# 3b. Ready-check side & target-hoop indicators so players immediately spot their side
	if _ready_practice:
		var l_hint: Rect2 = Rect2(260.0, 740.0, 440.0, 48.0)
		canvas.draw_rect(l_hint, Color(BasketballRules.TEAM_COLOR_LEFT.r, BasketballRules.TEAM_COLOR_LEFT.g, BasketballRules.TEAM_COLOR_LEFT.b, 0.88), true)
		canvas.draw_rect(l_hint, Color.WHITE, false, 2.5)
		canvas.draw_string(FONT_BOLD, Vector2(260.0, 774.0), "%s  ·  SHOOT RIGHT ▶" % left_team_name, HORIZONTAL_ALIGNMENT_CENTER, 440.0, 24, Color.WHITE)

		var r_hint: Rect2 = Rect2(1220.0, 740.0, 440.0, 48.0)
		canvas.draw_rect(r_hint, Color(BasketballRules.TEAM_COLOR_RIGHT.r, BasketballRules.TEAM_COLOR_RIGHT.g, BasketballRules.TEAM_COLOR_RIGHT.b, 0.88), true)
		canvas.draw_rect(r_hint, Color.WHITE, false, 2.5)
		canvas.draw_string(FONT_BOLD, Vector2(1220.0, 774.0), "◀ SHOOT LEFT  ·  %s" % right_team_name, HORIZONTAL_ALIGNMENT_CENTER, 440.0, 24, Color.WHITE)

	# 4. Finished court overlay (while waiting on an overtime sibling court)
	if is_finished:
		canvas.draw_rect(Rect2(0.0, 118.0, 1920.0, 962.0), Color(0.08, 0.09, 0.14, 0.42), true)
		var win_name: String = left_team_name if winner_side < 0 else right_team_name
		var win_col: Color = BasketballRules.TEAM_COLOR_LEFT if winner_side < 0 else BasketballRules.TEAM_COLOR_RIGHT
		var box: Rect2 = Rect2(480.0, 420.0, 960.0, 210.0)
		canvas.draw_rect(box, Color(0.10, 0.11, 0.16, 0.94), true)
		canvas.draw_rect(box, win_col, false, 6.0)
		canvas.draw_string(FONT_BOLD, Vector2(480.0, 492.0), "FINAL  ·  %d - %d" % [left_score, right_score], HORIZONTAL_ALIGNMENT_CENTER, 960.0, 42, GOLD_GLOW)
		canvas.draw_string(FONT_BOLD, Vector2(480.0, 566.0), "%s WINS!" % win_name.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, 960.0, 54, Color.WHITE)


func _draw_scorebug(canvas: Node2D) -> void:
	# Compact high-contrast court scoreboard strip across the top bar (0..112)
	var bar: Rect2 = Rect2(190.0, 14.0, 1540.0, 88.0)
	canvas.draw_rect(bar, HUD_BG, true)
	canvas.draw_rect(bar, GOLD_GLOW if is_overtime else Color(0.45, 0.48, 0.56, 0.90), false, 3.5)

	# Left team block (Crimson)
	var l_pill: Rect2 = Rect2(204.0, 24.0, 540.0, 68.0)
	canvas.draw_rect(l_pill, Color(BasketballRules.TEAM_COLOR_LEFT.r, BasketballRules.TEAM_COLOR_LEFT.g, BasketballRules.TEAM_COLOR_LEFT.b, 0.92), true)
	canvas.draw_rect(l_pill, Color.WHITE, false, 2.5)
	_draw_team_hats(canvas, left_team_hats, Vector2(222.0, 32.0), 1.0)
	var l_text_x: float = 228.0 + float(left_team_hats.size()) * 52.0
	canvas.draw_string(FONT_BOLD, Vector2(l_text_x, 70.0), left_team_name, HORIZONTAL_ALIGNMENT_LEFT, 310.0, 30, Color.WHITE)
	canvas.draw_string(FONT_BOLD, Vector2(616.0, 76.0), "%d" % left_score, HORIZONTAL_ALIGNMENT_RIGHT, 112.0, 50, GOLD_GLOW)

	# Right team block (Cobalt)
	var r_pill: Rect2 = Rect2(1176.0, 24.0, 540.0, 68.0)
	canvas.draw_rect(r_pill, Color(BasketballRules.TEAM_COLOR_RIGHT.r, BasketballRules.TEAM_COLOR_RIGHT.g, BasketballRules.TEAM_COLOR_RIGHT.b, 0.92), true)
	canvas.draw_rect(r_pill, Color.WHITE, false, 2.5)
	canvas.draw_string(FONT_BOLD, Vector2(1192.0, 76.0), "%d" % right_score, HORIZONTAL_ALIGNMENT_LEFT, 112.0, 50, GOLD_GLOW)
	var r_hats_w: float = float(right_team_hats.size()) * 52.0
	canvas.draw_string(FONT_BOLD, Vector2(1290.0, 70.0), right_team_name, HORIZONTAL_ALIGNMENT_RIGHT, 394.0 - r_hats_w, 30, Color.WHITE)
	_draw_team_hats(canvas, right_team_hats, Vector2(1700.0 - r_hats_w, 32.0), 1.0)

	# Center clock & match stage label
	var clock_str: String
	var clock_col: Color = Color.WHITE
	if is_finished:
		clock_str = "FINAL"
		clock_col = GOLD_GLOW
	elif is_overtime:
		clock_str = "OT · NEXT PT!"
		clock_col = GOLD_GLOW
	else:
		var secs: int = ceili(time_remaining)
		@warning_ignore("integer_division")
		var mins: int = secs / 60
		var rem: int = secs % 60
		clock_str = "%d:%02d" % [mins, rem]
		if time_remaining <= 10.0:
			clock_col = Color("#ff7659")

	canvas.draw_string(FONT_BOLD, Vector2(756.0, 44.0), match_label, HORIZONTAL_ALIGNMENT_CENTER, 408.0, 20, Color(0.78, 0.82, 0.90, 0.95))
	canvas.draw_string(FONT_BOLD, Vector2(756.0, 88.0), clock_str, HORIZONTAL_ALIGNMENT_CENTER, 408.0, 40, clock_col)


func _draw_team_hats(canvas: Node2D, hats: Array[String], start_pos: Vector2, _dir: float) -> void:
	if Players == null:
		return
	for i: int in range(hats.size()):
		var hid: String = hats[i]
		if hid == "":
			continue
		var tex: Texture2D = Players.get_hat_icon_texture(hid)
		if tex != null:
			var r: Rect2 = Rect2(start_pos.x + float(i) * 50.0, start_pos.y, 46.0, 46.0)
			canvas.draw_texture_rect(tex, Players.fit_texture_rect(tex, r), false, Color.WHITE)
