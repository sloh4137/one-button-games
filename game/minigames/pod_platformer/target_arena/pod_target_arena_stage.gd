class_name PodTargetArenaStage
extends Node2D
## Fixed 1920x1080 wuxia training arena stage for G11 (Pod Target Arena).
##
## Features:
##   - Every full pod on the same screen inside its translucent Chinese lion dance rig.
##   - Fixed multi-tier platform layout (jump-through one-way platforms) + courtyard floor.
##   - `n / 2` (min 1) targets on the field at a time with forming, idle, and break animations.
##   - New targets spawn some distance away (>= 520 px) and always high enough above the
##     surface below them to shoot over a grounded stunned pod.
##   - Flying sword projectiles play their shooting-forward animation, hit targets (+1 pt)
##     or hit rival pods (2.0s stun; jumping pods can intercept and block shots!).

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_ARENA_BG: Texture2D = preload("res://art/background/pod_arena_bg.png")
const TEX_GROUND: Texture2D = preload("res://art/objects/pod_ground.png")
const TEX_PLATFORM: Texture2D = preload("res://art/objects/pod_platform.png")
const TEX_SWORD_SHOOT_01: Texture2D = preload("res://art/objects/pod_sword_shoot_01.png")
const TEX_SWORD_SHOOT_02: Texture2D = preload("res://art/objects/pod_sword_shoot_02.png")
const TEX_TARGET_FORM_01: Texture2D = preload("res://art/objects/pod_target_form_01.png")
const TEX_TARGET_FORM_02: Texture2D = preload("res://art/objects/pod_target_form_02.png")
const TEX_TARGET_FORM_03: Texture2D = preload("res://art/objects/pod_target_form_03.png")
const TEX_TARGET_IDLE: Texture2D = preload("res://art/objects/pod_target_idle.png")
const TEX_TARGET_BREAK_01: Texture2D = preload("res://art/objects/pod_target_break_01.png")
const TEX_TARGET_BREAK_02: Texture2D = preload("res://art/objects/pod_target_break_02.png")
const TEX_TARGET_BREAK_03: Texture2D = preload("res://art/objects/pod_target_break_03.png")

const INK_DARK: Color = Color(0.11, 0.12, 0.16, 1.0)
const GOLD: Color = Color("#f2c94c")
const CORAL: Color = Color("#e0533c")
const QI_CYAN: Color = Color("#6ce0f2")
const JADE: Color = Color("#4fd1a5")

enum TargetPhase {
	FORMING,
	ACTIVE,
	BREAKING,
}


class TargetState extends RefCounted:
	var id: int = 0
	var pos: Vector2 = Vector2.ZERO
	var phase: TargetPhase = TargetPhase.FORMING
	var phase_timer: float = 0.0
	var bob_phase: float = 0.0
	var broken_by_color: Color = Color("#f2c94c")


class SwordProjectile extends RefCounted:
	var owner_pod_id: int = -1
	var shooter_pid: int = -1
	var pos: Vector2 = Vector2.ZERO
	var prev_pos: Vector2 = Vector2.ZERO
	var dir: Vector2 = Vector2.RIGHT
	var age: float = 0.0
	var color: Color = Color("#f2c94c")
	var trail: Array[Vector2] = []


class SparkParticle extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var color: Color = Color.WHITE
	var size: float = 6.0
	var age: float = 0.0
	var lifetime: float = 0.42


class FloatingText extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var text: String = ""
	var color: Color = Color.WHITE
	var age: float = 0.0
	var lifetime: float = 0.85


class LayerCanvas extends Node2D:
	var draw_cb: Callable = Callable()

	func _draw() -> void:
		if draw_cb.is_valid():
			draw_cb.call(self)


var platforms: Array[Rect2] = []
var target_anchors: Array[Vector2] = []
var pods: Array[PodRig] = []
## pod_id -> PodRig
var pods_by_id: Dictionary = {}
## pid -> PodRig
var pods_by_pid: Dictionary = {}
## pod_id -> int (targets broken)
var pod_scores: Dictionary = {}
## pod_id -> Array[int]
var pod_pids: Dictionary = {}
## pod_id -> String
var pod_hats: Dictionary = {}

var targets: Array[TargetState] = []
var projectiles: Array[SwordProjectile] = []
var time_remaining: float = PodPlatformerRules.DEFAULT_ROUND_SECONDS
var round_duration: float = PodPlatformerRules.DEFAULT_ROUND_SECONDS
var is_running: bool = false
var is_ready_practice: bool = false

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _next_target_id: int = 1
var _spawn_positions: Array[Vector2] = []
var _sparks: Array[SparkParticle] = []
var _floats: Array[FloatingText] = []
var _elapsed: float = 0.0

var _bg_canvas: LayerCanvas = null
var _pods_root: Node2D = null
var _fx_canvas: LayerCanvas = null


func setup_stage(
	active_players: Array[Player],
	p_round_duration: float = PodPlatformerRules.DEFAULT_ROUND_SECONDS,
	rng_seed: int = 0,
) -> void:
	platforms = PodPlatformerRules.get_default_platforms()
	target_anchors = PodPlatformerRules.get_target_spawn_anchors()
	round_duration = maxf(5.0, p_round_duration)
	time_remaining = round_duration
	is_running = false
	is_ready_practice = false
	_elapsed = 0.0
	_next_target_id = 1

	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()

	pods.clear()
	pods_by_id.clear()
	pods_by_pid.clear()
	pod_scores.clear()
	pod_pids.clear()
	pod_hats.clear()
	targets.clear()
	projectiles.clear()
	_sparks.clear()
	_floats.clear()

	# Group active players by full pod_id
	var grouped: Dictionary = {}
	for p: Player in active_players:
		if not grouped.has(p.pod_id):
			grouped[p.pod_id] = []
		(grouped[p.pod_id] as Array).append(p)

	var pod_ids: Array[int] = []
	for pod_var: Variant in grouped.keys():
		var pid_group: Array = grouped[pod_var] as Array
		if pid_group.size() == 4:
			pod_ids.append(int(pod_var))
	pod_ids.sort()

	_spawn_positions = PodPlatformerRules.get_pod_spawn_positions(maxi(1, pod_ids.size()))

	_build_layers()

	for i: int in range(pod_ids.size()):
		var pod_id: int = pod_ids[i]
		var group_arr: Array[Player] = []
		var raw_group: Array = grouped[pod_id] as Array
		var pids_for_pod: Array[int] = []
		var hat_for_pod: String = ""
		for p_var: Variant in raw_group:
			var pl: Player = p_var as Player
			group_arr.append(pl)
			pids_for_pod.append(pl.pid)
			if hat_for_pod == "" and pl.hat_id != "":
				hat_for_pod = pl.hat_id
		pids_for_pod.sort()

		var spawn_pos: Vector2 = _spawn_positions[i % _spawn_positions.size()]
		var init_face: int = 1 if spawn_pos.x <= PodPlatformerRules.ARENA_SIZE.x * 0.5 else -1

		var rig: PodRig = PodRig.new()
		rig.name = "Pod_%d" % pod_id
		_pods_root.add_child(rig)
		rig.setup_pod(pod_id, group_arr, spawn_pos, init_face)
		rig.sword_fired.connect(_on_pod_sword_fired)
		rig.pod_jumped.connect(_on_pod_jumped)
		rig.empty_shoot_clicked.connect(_on_empty_shoot_clicked)

		pods.append(rig)
		pods_by_id[pod_id] = rig
		pod_scores[pod_id] = 0
		pod_pids[pod_id] = pids_for_pod
		pod_hats[pod_id] = hat_for_pod
		for pl: Player in group_arr:
			pods_by_pid[pl.pid] = rig

	_redraw_all()


func set_ready_practice(enabled: bool) -> void:
	is_ready_practice = enabled
	projectiles.clear()
	_sparks.clear()
	_floats.clear()
	targets.clear()
	if enabled:
		# Spawn n/2 harmless practice targets so shooters can test aiming & breaking during Ready Check
		_spawn_initial_targets(false)
	else:
		# Reset pods cleanly back to their starting spots with 3 full swords for Countdown
		for i: int in range(pods.size()):
			var spawn_pos: Vector2 = _spawn_positions[i % _spawn_positions.size()]
			var init_face: int = 1 if spawn_pos.x <= PodPlatformerRules.ARENA_SIZE.x * 0.5 else -1
			pods[i].reset_state(spawn_pos, init_face)
		for pod_var: Variant in pod_scores.keys():
			pod_scores[int(pod_var)] = 0
		time_remaining = round_duration
	_redraw_all()


func start_round() -> void:
	is_ready_practice = false
	is_running = true
	time_remaining = round_duration
	projectiles.clear()
	_sparks.clear()
	_floats.clear()
	targets.clear()
	for pod_var: Variant in pod_scores.keys():
		pod_scores[int(pod_var)] = 0
	for i: int in range(pods.size()):
		var spawn_pos: Vector2 = _spawn_positions[i % _spawn_positions.size()]
		var init_face: int = 1 if spawn_pos.x <= PodPlatformerRules.ARENA_SIZE.x * 0.5 else -1
		pods[i].reset_state(spawn_pos, init_face)
	_spawn_initial_targets(true)
	_redraw_all()


func get_player_ready_anchor(pid: int) -> Dictionary:
	var rig: PodRig = pods_by_pid.get(pid, null) as PodRig
	if rig == null:
		return {}
	for i: int in range(rig.seat_players.size()):
		var p: Player = rig.seat_players[i]
		if p != null and p.pid == pid:
			return rig.get_seat_ready_anchor(i)
	return {}


func get_pod_for_pid(pid: int) -> PodRig:
	return pods_by_pid.get(pid, null) as PodRig


func get_target_snapshot_for_bots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: TargetState in targets:
		if t.phase == TargetPhase.BREAKING:
			continue
		out.append({
			"id": t.id,
			"pos": t.pos,
			"is_active": t.phase == TargetPhase.ACTIVE,
		})
	return out


func step_ready_practice(delta: float, held_map: Dictionary) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	var target_pts: Array[Vector2] = _get_aimable_target_positions()
	for rig: PodRig in pods:
		rig.step_pod(dt, held_map, platforms, target_pts, true)
	_step_targets(dt)
	_step_projectiles(dt, false)
	_step_fx(dt)
	_redraw_all()


## Steps live gameplay and returns event summary Dictionary:
##   { "targets_broken": Array[Dictionary], "pods_stunned": Array[Dictionary], "time_up": bool }
func step_live(delta: float, held_map: Dictionary) -> Dictionary:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	time_remaining = maxf(0.0, time_remaining - dt)

	var target_pts: Array[Vector2] = _get_aimable_target_positions()
	for rig: PodRig in pods:
		rig.step_pod(dt, held_map, platforms, target_pts, true)

	_step_targets(dt)
	var hit_events: Dictionary = _step_projectiles(dt, true)
	_step_fx(dt)
	_redraw_all()

	return {
		"targets_broken": hit_events["targets_broken"],
		"pods_stunned": hit_events["pods_stunned"],
		"time_up": time_remaining <= 0.0,
	}


func step_post_finish(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	_step_targets(dt)
	_step_fx(dt)
	for rig: PodRig in pods:
		for ch: PartyCharacter in rig.seat_characters:
			if ch != null and ch.body_sprite != null and ch.body_sprite.animation != &"dance":
				ch.play_anim(&"dance")
	_redraw_all()


func build_results() -> MinigameResults:
	return PodPlatformerRules.build_results(pod_pids, pod_scores, pod_hats)


# ---------------------------------------------------------------------------
# Targets & Projectiles
# ---------------------------------------------------------------------------

func _spawn_initial_targets(start_forming: bool) -> void:
	targets.clear()
	var desired_count: int = PodPlatformerRules.active_target_count_for_pods(pods.size())
	var occupied: Array[Vector2] = []
	for _i: int in range(desired_count):
		var pt: Vector2 = PodPlatformerRules.pick_next_target_anchor(
			target_anchors,
			occupied,
			Vector2.ZERO,
			false,
			_rng,
		)
		occupied.append(pt)
		var t: TargetState = TargetState.new()
		t.id = _next_target_id
		_next_target_id += 1
		t.pos = pt
		t.phase = TargetPhase.FORMING if start_forming else TargetPhase.ACTIVE
		t.phase_timer = 0.0
		t.bob_phase = _rng.randf_range(0.0, TAU)
		targets.append(t)


func _step_targets(dt: float) -> void:
	for i: int in range(targets.size()):
		var t: TargetState = targets[i]
		t.bob_phase += dt * 3.1
		t.phase_timer += dt
		if t.phase == TargetPhase.FORMING:
			if t.phase_timer >= PodPlatformerRules.TARGET_FORM_SEC:
				t.phase = TargetPhase.ACTIVE
				t.phase_timer = 0.0
		elif t.phase == TargetPhase.BREAKING:
			if t.phase_timer >= PodPlatformerRules.TARGET_BREAK_SEC:
				# Break animation finished -> spawn replacement target some distance away in FORMING state!
				var old_pos: Vector2 = t.pos
				var occupied: Array[Vector2] = []
				for other: TargetState in targets:
					if other != t:
						occupied.append(other.pos)
				var next_pos: Vector2 = PodPlatformerRules.pick_next_target_anchor(
					target_anchors,
					occupied,
					old_pos,
					true,
					_rng,
				)
				t.id = _next_target_id
				_next_target_id += 1
				t.pos = next_pos
				t.phase = TargetPhase.FORMING
				t.phase_timer = 0.0
				t.bob_phase = _rng.randf_range(0.0, TAU)


func _step_projectiles(dt: float, allow_scoring_and_stun: bool) -> Dictionary:
	var targets_broken: Array[Dictionary] = []
	var pods_stunned: Array[Dictionary] = []

	for i: int in range(projectiles.size() - 1, -1, -1):
		var proj: SwordProjectile = projectiles[i]
		proj.age += dt
		proj.prev_pos = proj.pos
		proj.pos += proj.dir * PodPlatformerRules.SWORD_SPEED * dt
		proj.trail.append(proj.pos)
		if proj.trail.size() > 7:
			proj.trail.pop_front()

		# Resolve earliest hit along segment [prev_pos -> pos] so platforms block swords
		# and jumping pods in front of a target truly intercept shots before the target!
		var best_kind: String = ""
		var best_t: float = 2.0
		var hit_target: TargetState = null
		var hit_pod: PodRig = null
		var hit_pos: Vector2 = proj.pos

		# 1. Check elevated platforms & ground floor (swords cannot pass through platforms!)
		for plat: Rect2 in platforms:
			var pt_t: float = PodPlatformerRules.segment_rect_hit_t(
				proj.prev_pos,
				proj.pos,
				plat,
				PodPlatformerRules.SWORD_PLATFORM_HIT_RADIUS,
			)
			if pt_t >= 0.0 and pt_t < best_t:
				best_t = pt_t
				best_kind = "platform"
				hit_target = null
				hit_pod = null
				hit_pos = proj.prev_pos.lerp(proj.pos, pt_t)

		var ground_rect: Rect2 = Rect2(0.0, PodPlatformerRules.GROUND_Y, PodPlatformerRules.ARENA_SIZE.x, 140.0)
		var gt: float = PodPlatformerRules.segment_rect_hit_t(
			proj.prev_pos,
			proj.pos,
			ground_rect,
			PodPlatformerRules.SWORD_PLATFORM_HIT_RADIUS,
		)
		if gt >= 0.0 and gt < best_t:
			best_t = gt
			best_kind = "platform"
			hit_target = null
			hit_pod = null
			hit_pos = proj.prev_pos.lerp(proj.pos, gt)

		# 2. Check ACTIVE targets
		var hit_r: float = PodPlatformerRules.TARGET_RADIUS + PodPlatformerRules.SWORD_HIT_RADIUS
		for t: TargetState in targets:
			if t.phase != TargetPhase.ACTIVE:
				continue
			var tt: float = PodPlatformerRules.segment_circle_hit_t(proj.prev_pos, proj.pos, t.pos, hit_r)
			if tt >= 0.0 and tt < best_t:
				best_t = tt
				best_kind = "target"
				hit_target = t
				hit_pod = null
				hit_pos = proj.prev_pos.lerp(proj.pos, tt)

		# 3. Check rival pods (only during live match so Ready Check stays friendly)
		if allow_scoring_and_stun:
			for rig: PodRig in pods:
				if rig.pod_id == proj.owner_pod_id:
					continue
				var pod_rect: Rect2 = rig.get_hitbox_rect()
				var rt: float = PodPlatformerRules.segment_rect_hit_t(
					proj.prev_pos,
					proj.pos,
					pod_rect,
					PodPlatformerRules.SWORD_HIT_RADIUS * 0.7,
				)
				if rt >= 0.0 and rt < best_t:
					best_t = rt
					best_kind = "pod"
					hit_pod = rig
					hit_target = null
					hit_pos = proj.prev_pos.lerp(proj.pos, rt)

		if best_kind == "platform":
			_spawn_sparks(hit_pos, Color(0.86, 0.72, 0.52, 1.0), 8)
			projectiles.remove_at(i)
			continue

		if best_kind == "target" and hit_target != null:
			hit_target.phase = TargetPhase.BREAKING
			hit_target.phase_timer = 0.0
			hit_target.broken_by_color = proj.color
			if allow_scoring_and_stun and pod_scores.has(proj.owner_pod_id):
				pod_scores[proj.owner_pod_id] = int(pod_scores[proj.owner_pod_id]) + 1
				_spawn_floating_text(hit_target.pos + Vector2(0.0, -28.0), "+1 P%d!" % proj.owner_pod_id, proj.color)
			else:
				_spawn_floating_text(hit_target.pos + Vector2(0.0, -28.0), "NICE!", GOLD)
			_spawn_sparks(hit_target.pos, proj.color, 14)
			targets_broken.append({
				"pod_id": proj.owner_pod_id,
				"shooter_pid": proj.shooter_pid,
				"pos": hit_target.pos,
			})
			projectiles.remove_at(i)
			continue

		if best_kind == "pod" and hit_pod != null:
			var was_airborne: bool = not hit_pod.on_ground
			var newly_stunned: bool = hit_pod.apply_stun(PodPlatformerRules.STUN_DURATION_SEC)
			_spawn_sparks(hit_pos, GOLD, 10)
			if newly_stunned:
				var label: String = "BLOCKED! 2s" if was_airborne else "STUNNED! 2s"
				_spawn_floating_text(hit_pod.position + Vector2(0.0, -108.0), label, CORAL)
				pods_stunned.append({
					"attacker_pod_id": proj.owner_pod_id,
					"victim_pod_id": hit_pod.pod_id,
					"was_airborne": was_airborne,
				})
			projectiles.remove_at(i)
			continue

		# 3. Remove projectile if out of bounds or expired
		var out_of_bounds: bool = (
			proj.pos.x < -80.0
			or proj.pos.x > PodPlatformerRules.ARENA_SIZE.x + 80.0
			or proj.pos.y < -80.0
			or proj.pos.y > PodPlatformerRules.ARENA_SIZE.y + 80.0
		)
		if out_of_bounds or proj.age >= PodPlatformerRules.SWORD_MAX_LIFETIME:
			projectiles.remove_at(i)

	return {
		"targets_broken": targets_broken,
		"pods_stunned": pods_stunned,
	}


func _on_pod_sword_fired(pod: PodRig, origin_pos: Vector2, direction: Vector2, shooter_pid: int) -> void:
	var proj: SwordProjectile = SwordProjectile.new()
	proj.owner_pod_id = pod.pod_id
	proj.shooter_pid = shooter_pid
	proj.pos = origin_pos
	proj.prev_pos = origin_pos
	proj.dir = direction.normalized()
	proj.color = pod.pod_accent
	proj.trail.append(origin_pos)
	projectiles.append(proj)
	_spawn_sparks(origin_pos, QI_CYAN, 7)
	if shooter_pid >= 0 and (is_running or is_ready_practice):
		Sfx.play_note(shooter_pid)


func _on_pod_jumped(pod: PodRig, jumper_pid: int) -> void:
	_spawn_sparks(pod.position + Vector2(0.0, -4.0), Color(0.95, 0.92, 0.84, 1.0), 6)
	if jumper_pid >= 0 and (is_running or is_ready_practice):
		Sfx.play_note(jumper_pid)


func _on_empty_shoot_clicked(_pod: PodRig, _shooter_pid: int) -> void:
	if is_running or is_ready_practice:
		Sfx.play_degree(0, 3, 0.03)


func _get_aimable_target_positions() -> Array[Vector2]:
	var active_pts: Array[Vector2] = []
	var forming_pts: Array[Vector2] = []
	for t: TargetState in targets:
		if t.phase == TargetPhase.ACTIVE:
			active_pts.append(t.pos)
		elif t.phase == TargetPhase.FORMING:
			forming_pts.append(t.pos)
	return active_pts if not active_pts.is_empty() else forming_pts


func _spawn_sparks(origin: Vector2, color: Color, count: int) -> void:
	for _i: int in range(count):
		var sp: SparkParticle = SparkParticle.new()
		sp.pos = origin
		var ang: float = _rng.randf_range(0.0, TAU)
		var spd: float = _rng.randf_range(120.0, 360.0)
		sp.vel = Vector2(cos(ang), sin(ang)) * spd
		sp.color = color
		sp.size = _rng.randf_range(4.0, 9.0)
		sp.lifetime = _rng.randf_range(0.24, 0.48)
		_sparks.append(sp)


func _spawn_floating_text(origin: Vector2, txt: String, color: Color) -> void:
	var ft: FloatingText = FloatingText.new()
	ft.pos = origin
	ft.text = txt
	ft.color = color
	_floats.append(ft)


func _step_fx(dt: float) -> void:
	for i: int in range(_sparks.size() - 1, -1, -1):
		var sp: SparkParticle = _sparks[i]
		sp.age += dt
		sp.pos += sp.vel * dt
		sp.vel *= 0.92
		if sp.age >= sp.lifetime:
			_sparks.remove_at(i)

	for i: int in range(_floats.size() - 1, -1, -1):
		var ft: FloatingText = _floats[i]
		ft.age += dt
		ft.pos.y -= 52.0 * dt
		if ft.age >= ft.lifetime:
			_floats.remove_at(i)


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

func _build_layers() -> void:
	for child: Node in get_children():
		child.queue_free()

	_bg_canvas = LayerCanvas.new()
	_bg_canvas.name = "ArenaBackgroundAndPlatforms"
	_bg_canvas.draw_cb = Callable(self, &"_draw_background_layer")
	add_child(_bg_canvas)

	_pods_root = Node2D.new()
	_pods_root.name = "PodsRoot"
	add_child(_pods_root)

	_fx_canvas = LayerCanvas.new()
	_fx_canvas.name = "TargetsProjectilesAndHUD"
	_fx_canvas.draw_cb = Callable(self, &"_draw_foreground_layer")
	add_child(_fx_canvas)


func _redraw_all() -> void:
	if _bg_canvas != null:
		_bg_canvas.queue_redraw()
	if _fx_canvas != null:
		_fx_canvas.queue_redraw()


func _draw_background_layer(canvas: Node2D) -> void:
	# 1. Fixed wuxia training courtyard background
	if TEX_ARENA_BG != null:
		canvas.draw_texture_rect(TEX_ARENA_BG, Rect2(Vector2.ZERO, PodPlatformerRules.ARENA_SIZE), false, Color.WHITE)
	else:
		canvas.draw_rect(Rect2(Vector2.ZERO, PodPlatformerRules.ARENA_SIZE), Color(0.93, 0.91, 0.85, 1.0), true)

	# 2. Ground floor strip
	var ground_rect: Rect2 = Rect2(0.0, PodPlatformerRules.GROUND_Y, PodPlatformerRules.ARENA_SIZE.x, PodPlatformerRules.ARENA_SIZE.y - PodPlatformerRules.GROUND_Y)
	if TEX_GROUND != null:
		canvas.draw_texture_rect(TEX_GROUND, ground_rect, false, Color.WHITE)
	else:
		canvas.draw_rect(ground_rect, Color(0.58, 0.56, 0.53, 1.0), true)

	# 3. Elevated one-way platforms
	for plat: Rect2 in platforms:
		if TEX_PLATFORM != null:
			canvas.draw_texture_rect(TEX_PLATFORM, plat, false, Color.WHITE)
		else:
			canvas.draw_rect(plat, Color(0.68, 0.50, 0.32, 1.0), true)
			canvas.draw_rect(plat, INK_DARK, false, 3.0)

	# 4. Crisp left & right courtyard arena walls
	canvas.draw_rect(Rect2(0.0, PodPlatformerRules.HUD_TOP_HEIGHT, PodPlatformerRules.ARENA_LEFT_X, PodPlatformerRules.GROUND_Y - PodPlatformerRules.HUD_TOP_HEIGHT), Color(0.24, 0.22, 0.20, 0.38), true)
	canvas.draw_rect(Rect2(PodPlatformerRules.ARENA_RIGHT_X, PodPlatformerRules.HUD_TOP_HEIGHT, PodPlatformerRules.ARENA_SIZE.x - PodPlatformerRules.ARENA_RIGHT_X, PodPlatformerRules.GROUND_Y - PodPlatformerRules.HUD_TOP_HEIGHT), Color(0.24, 0.22, 0.20, 0.38), true)
	canvas.draw_line(Vector2(PodPlatformerRules.ARENA_LEFT_X, PodPlatformerRules.HUD_TOP_HEIGHT), Vector2(PodPlatformerRules.ARENA_LEFT_X, PodPlatformerRules.GROUND_Y), INK_DARK, 4.0)
	canvas.draw_line(Vector2(PodPlatformerRules.ARENA_RIGHT_X, PodPlatformerRules.HUD_TOP_HEIGHT), Vector2(PodPlatformerRules.ARENA_RIGHT_X, PodPlatformerRules.GROUND_Y), INK_DARK, 4.0)


func _draw_foreground_layer(canvas: Node2D) -> void:
	# 1. Targets (forming, idle, break animations)
	for t: TargetState in targets:
		_draw_target(canvas, t)

	# 2. Flying sword projectiles (sword shooting forward animation + Qi streak)
	for proj: SwordProjectile in projectiles:
		_draw_projectile(canvas, proj)

	# 3. Burst sparks
	for sp: SparkParticle in _sparks:
		var alpha: float = clampf(1.0 - (sp.age / sp.lifetime), 0.0, 1.0)
		canvas.draw_circle(sp.pos, sp.size * alpha, Color(sp.color.r, sp.color.g, sp.color.b, alpha))

	# 4. Floating score/stun callouts
	for ft: FloatingText in _floats:
		var alpha: float = clampf(1.0 - (ft.age / ft.lifetime), 0.0, 1.0)
		canvas.draw_string(
			FONT_BOLD,
			ft.pos + Vector2(-90.0, 2.0),
			ft.text,
			HORIZONTAL_ALIGNMENT_CENTER,
			180.0,
			24,
			Color(INK_DARK.r, INK_DARK.g, INK_DARK.b, alpha),
		)
		canvas.draw_string(
			FONT_BOLD,
			ft.pos + Vector2(-90.0, 0.0),
			ft.text,
			HORIZONTAL_ALIGNMENT_CENTER,
			180.0,
			24,
			Color(ft.color.r, ft.color.g, ft.color.b, alpha),
		)

	# 5. Top HUD scoreboard & timer bar (hidden during Ready Check so Shell's top Ready bar has clean space)
	if not is_ready_practice:
		_draw_top_hud(canvas)


func _draw_target(canvas: Node2D, t: TargetState) -> void:
	var bob: float = sin(t.bob_phase) * 5.0 if t.phase == TargetPhase.ACTIVE else 0.0
	var center: Vector2 = t.pos + Vector2(0.0, bob)
	var base_size: float = PodPlatformerRules.TARGET_RADIUS * 2.25

	if t.phase == TargetPhase.FORMING:
		var prog: float = clampf(t.phase_timer / PodPlatformerRules.TARGET_FORM_SEC, 0.0, 1.0)
		var tex: Texture2D = TEX_TARGET_FORM_01
		if prog >= 0.66:
			tex = TEX_TARGET_FORM_03
		elif prog >= 0.33:
			tex = TEX_TARGET_FORM_02
		var sc: float = lerpf(0.55, 1.08, prog)
		var sz: float = base_size * sc
		# Converging forming ring
		var ring_r: float = lerpf(PodPlatformerRules.TARGET_RADIUS * 1.9, PodPlatformerRules.TARGET_RADIUS * 0.95, prog)
		canvas.draw_arc(center, ring_r, 0.0, TAU, 28, Color(GOLD.r, GOLD.g, GOLD.b, 0.85), 4.0, true)
		if tex != null:
			canvas.draw_texture_rect(tex, Rect2(center - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false, Color(1.0, 1.0, 1.0, lerpf(0.65, 1.0, prog)))
	elif t.phase == TargetPhase.ACTIVE:
		# Soft pulsing halo behind active target for instant readability from across the TV
		var pulse: float = 0.75 + 0.25 * sin(t.bob_phase * 1.8)
		canvas.draw_circle(center, PodPlatformerRules.TARGET_RADIUS * 1.18, Color(GOLD.r, GOLD.g, GOLD.b, 0.20 * pulse))
		if TEX_TARGET_IDLE != null:
			canvas.draw_texture_rect(TEX_TARGET_IDLE, Rect2(center - Vector2(base_size, base_size) * 0.5, Vector2(base_size, base_size)), false, Color.WHITE)
	else:
		var prog: float = clampf(t.phase_timer / PodPlatformerRules.TARGET_BREAK_SEC, 0.0, 1.0)
		var tex: Texture2D = TEX_TARGET_BREAK_01
		if prog >= 0.66:
			tex = TEX_TARGET_BREAK_03
		elif prog >= 0.33:
			tex = TEX_TARGET_BREAK_02
		var sz: float = base_size * lerpf(1.05, 1.38, prog)
		var alpha: float = clampf(1.0 - prog * 0.65, 0.25, 1.0)
		if tex != null:
			canvas.draw_texture_rect(tex, Rect2(center - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false, Color(1.0, 1.0, 1.0, alpha))


func _draw_projectile(canvas: Node2D, proj: SwordProjectile) -> void:
	# Glowing Qi speed trail behind the shooting sword
	if proj.trail.size() >= 2:
		for j: int in range(1, proj.trail.size()):
			var frac: float = float(j) / float(proj.trail.size())
			canvas.draw_line(
				proj.trail[j - 1],
				proj.trail[j],
				Color(proj.color.r, proj.color.g, proj.color.b, frac * 0.65),
				10.0 * frac,
				true,
			)

	# Sword shooting forward animation (frame 1 launch burst -> frame 2 mid-flight streak)
	var tex: Texture2D = TEX_SWORD_SHOOT_01 if proj.age < 0.11 else TEX_SWORD_SHOOT_02
	var sw_w: float = 90.0
	var sw_h: float = sw_w * (96.0 / 256.0)
	var flip_y: float = -1.0 if proj.dir.x < 0.0 else 1.0
	canvas.draw_set_transform(proj.pos, proj.dir.angle(), Vector2(1.0, flip_y))
	if tex != null:
		canvas.draw_texture_rect(tex, Rect2(-sw_w * 0.5, -sw_h * 0.5, sw_w, sw_h), false, Color.WHITE)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_top_hud(canvas: Node2D) -> void:
	var hud_rect: Rect2 = Rect2(0.0, 0.0, PodPlatformerRules.ARENA_SIZE.x, PodPlatformerRules.HUD_TOP_HEIGHT)
	canvas.draw_rect(hud_rect, Color(0.10, 0.11, 0.15, 0.90), true)
	canvas.draw_line(Vector2(0.0, PodPlatformerRules.HUD_TOP_HEIGHT), Vector2(PodPlatformerRules.ARENA_SIZE.x, PodPlatformerRules.HUD_TOP_HEIGHT), GOLD, 3.0)

	# Left: Timer pill
	var urgent: bool = time_remaining <= 10.0 and is_running
	var timer_col: Color = CORAL if urgent else GOLD
	var timer_rect: Rect2 = Rect2(20.0, 11.0, 176.0, 52.0)
	canvas.draw_rect(timer_rect, Color(0.18, 0.19, 0.25, 0.95), true)
	canvas.draw_rect(timer_rect, timer_col, false, 3.0)
	var secs: int = ceili(time_remaining)
	canvas.draw_string(
		FONT_BOLD,
		Vector2(timer_rect.position.x, timer_rect.position.y + 37.0),
		"%ds" % secs,
		HORIZONTAL_ALIGNMENT_CENTER,
		timer_rect.size.x,
		32,
		timer_col,
	)

	# Right: Pod score pills (ordered by pod_id, leader highlighted in gold)
	var leader_score: int = 0
	for sc_var: Variant in pod_scores.values():
		leader_score = maxi(leader_score, int(sc_var))

	var count: int = maxi(1, pods.size())
	var area_x: float = 216.0
	var area_w: float = PodPlatformerRules.ARENA_SIZE.x - area_x - 20.0
	var gap: float = 12.0
	var pill_w: float = minf(210.0, (area_w - gap * float(count - 1)) / float(count))

	for i: int in range(pods.size()):
		var rig: PodRig = pods[i]
		var sc: int = int(pod_scores.get(rig.pod_id, 0))
		var is_lead: bool = leader_score > 0 and sc == leader_score
		var px: float = area_x + float(i) * (pill_w + gap)
		var pill: Rect2 = Rect2(px, 11.0, pill_w, 52.0)
		var bg_col: Color = Color(0.24, 0.22, 0.14, 0.95) if is_lead else Color(0.16, 0.17, 0.22, 0.92)
		canvas.draw_rect(pill, bg_col, true)
		canvas.draw_rect(pill, GOLD if is_lead else Color(0.45, 0.48, 0.58, 0.9), false, 3.0 if is_lead else 2.0)

		var hat_tex: Texture2D = Players.get_hat_icon_texture(rig.hat_id) if (rig.hat_id != "" and Players != null) else null
		if hat_tex != null:
			var hat_rect: Rect2 = Players.fit_texture_rect(hat_tex, Rect2(px + 8.0, 17.0, 38.0, 38.0))
			canvas.draw_texture_rect(hat_tex, hat_rect, false, Color.WHITE)

		canvas.draw_string(
			FONT_BOLD,
			Vector2(px + 50.0, 44.0),
			"P%d" % rig.pod_id,
			HORIZONTAL_ALIGNMENT_LEFT,
			56.0,
			22,
			Color.WHITE,
		)
		canvas.draw_string(
			FONT_BOLD,
			Vector2(px + pill_w - 64.0, 46.0),
			str(sc),
			HORIZONTAL_ALIGNMENT_RIGHT,
			52.0,
			28,
			GOLD if is_lead else JADE,
		)
