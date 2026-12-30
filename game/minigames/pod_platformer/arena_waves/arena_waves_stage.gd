class_name ArenaWavesStage
extends Node2D
## Fixed 1920x1080 wuxia pill-refining defense stage for Stage 7 (Arena Waves).
##
## Features:
##   - Instructor & bronze alchemy cauldron in the middle of the arena on the Center Dais.
##   - 12 spirit herbs surrounding the instructor that fly one-by-one into the pot
##     as the visual 60-second refining countdown.
##   - 12 side spawn points with pre-set waypoint paths: portals appear for 1.0s,
##     then either a slow jumping ground monster or a rarer fast flying monster winks in.
##   - After 60 seconds, enemies stop appearing; when the last monster is killed,
##     everyone freezes and the Purifying Pill Success animation plays!

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_ARENA_BG: Texture2D = preload("res://art/background/waves_arena_bg.png")
const TEX_GROUND: Texture2D = preload("res://art/objects/pod_ground.png")
const TEX_PLATFORM: Texture2D = preload("res://art/objects/pod_platform.png")
const TEX_SWORD_SHOOT_01: Texture2D = preload("res://art/objects/pod_sword_shoot_01.png")
const TEX_SWORD_SHOOT_02: Texture2D = preload("res://art/objects/pod_sword_shoot_02.png")

const TEX_INSTRUCTOR: Texture2D = preload("res://art/objects/waves_instructor_refine.png")
const TEX_CAULDRON: Texture2D = preload("res://art/objects/waves_cauldron.png")
const TEX_HERBS: Array[Texture2D] = [
	preload("res://art/objects/waves_herb_01.png"),
	preload("res://art/objects/waves_herb_02.png"),
	preload("res://art/objects/waves_herb_03.png"),
	preload("res://art/objects/waves_herb_04.png"),
]
const TEX_PORTAL_01: Texture2D = preload("res://art/objects/waves_portal_01.png")
const TEX_PORTAL_02: Texture2D = preload("res://art/objects/waves_portal_02.png")
const TEX_PORTAL_03: Texture2D = preload("res://art/objects/waves_portal_03.png")
const TEX_GROUND_01: Texture2D = preload("res://art/objects/waves_enemy_ground_01.png")
const TEX_GROUND_02: Texture2D = preload("res://art/objects/waves_enemy_ground_02.png")
const TEX_FLYING_01: Texture2D = preload("res://art/objects/waves_enemy_flying_01.png")
const TEX_FLYING_02: Texture2D = preload("res://art/objects/waves_enemy_flying_02.png")
const TEX_ENEMY_DEFEAT: Texture2D = preload("res://art/objects/waves_enemy_defeat.png")
const TEX_PILL_01: Texture2D = preload("res://art/objects/waves_pill_success_01.png")
const TEX_PILL_02: Texture2D = preload("res://art/objects/waves_pill_success_02.png")
const TEX_PILL_03: Texture2D = preload("res://art/objects/waves_pill_success_03.png")
const TEX_HEART_FULL: Texture2D = preload("res://art/objects/waves_heart_full.png")
const TEX_HEART_EMPTY: Texture2D = preload("res://art/objects/waves_heart_empty.png")

const INK_DARK: Color = Color(0.11, 0.12, 0.16, 1.0)
const GOLD: Color = Color("#f2c94c")
const JADE: Color = Color("#4fd1a5")
const CORAL: Color = Color("#e0533c")
const PURPLE_GLOW: Color = Color("#d291ff")
const QI_CYAN: Color = Color("#6ce0f2")

enum HerbPhase {
	WAITING,
	FLYING,
	ABSORBED,
}


class HerbState extends RefCounted:
	var index: int = 0
	var variant: int = 0
	var rest_pos: Vector2 = Vector2.ZERO
	var pos: Vector2 = Vector2.ZERO
	var launch_time: float = 0.0
	var flight_age: float = 0.0
	var phase: HerbPhase = HerbPhase.WAITING


class PortalState extends RefCounted:
	var id: int = 0
	var spawn_index: int = 0
	var kind: ArenaWavesRules.EnemyKind = ArenaWavesRules.EnemyKind.GROUND
	var pos: Vector2 = Vector2.ZERO
	var age: float = 0.0


class MonsterState extends RefCounted:
	var id: int = 0
	var spawn_index: int = 0
	var side: int = -1
	var kind: ArenaWavesRules.EnemyKind = ArenaWavesRules.EnemyKind.GROUND
	var waypoints: Array[Dictionary] = []
	var seg_index: int = 0
	var seg_t: float = 0.0
	var pos: Vector2 = Vector2.ZERO
	var wink_age: float = 0.0
	var alive_age: float = 0.0
	var is_airborne_hop: bool = false


class DefeatBurst extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var age: float = 0.0
	var lifetime: float = 0.34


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
	var lifetime: float = 0.45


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
var spawn_points: Array[ArenaWavesRules.SpawnPointSpec] = []
var wave_schedule: Array[ArenaWavesRules.WaveSpawnEvent] = []
var pods: Array[PodRig] = []
var pods_by_id: Dictionary = {}
var pods_by_pid: Dictionary = {}
var pod_kills: Dictionary = {}
var pod_pids: Dictionary = {}
var pod_hats: Dictionary = {}

var herbs: Array[HerbState] = []
var portals: Array[PortalState] = []
var monsters: Array[MonsterState] = []
var projectiles: Array[SwordProjectile] = []

var spawn_duration: float = ArenaWavesRules.DEFAULT_SPAWN_DURATION_SEC
var round_elapsed: float = 0.0
var time_remaining: float = ArenaWavesRules.DEFAULT_SPAWN_DURATION_SEC
var current_wave_number: int = 0
var instructor_hearts: int = ArenaWavesRules.INSTRUCTOR_MAX_HEARTS
var spawning_finished: bool = false
var pill_success_active: bool = false
var pill_success_age: float = 0.0
var defeat_active: bool = false
var defeat_age: float = 0.0
var is_running: bool = false
var is_ready_practice: bool = false

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _schedule_cursor: int = 0
var _next_entity_id: int = 1
var _spawn_positions: Array[Vector2] = []
var _defeats: Array[DefeatBurst] = []
var _sparks: Array[SparkParticle] = []
var _floats: Array[FloatingText] = []
var _elapsed: float = 0.0
var _cauldron_pulse: float = 0.0
var _barrier_flash: float = 0.0
var _practice_respawn_timer: float = 0.0

var _bg_canvas: LayerCanvas = null
var _pods_root: Node2D = null
var _fx_canvas: LayerCanvas = null


func setup_stage(
	active_players: Array[Player],
	p_spawn_duration: float = ArenaWavesRules.DEFAULT_SPAWN_DURATION_SEC,
	rng_seed: int = 0,
) -> void:
	platforms = ArenaWavesRules.get_platforms()
	spawn_points = ArenaWavesRules.get_spawn_points()
	spawn_duration = maxf(10.0, p_spawn_duration)
	time_remaining = spawn_duration
	round_elapsed = 0.0
	current_wave_number = 0
	instructor_hearts = ArenaWavesRules.INSTRUCTOR_MAX_HEARTS
	spawning_finished = false
	pill_success_active = false
	pill_success_age = 0.0
	defeat_active = false
	defeat_age = 0.0
	is_running = false
	is_ready_practice = false
	_elapsed = 0.0
	_schedule_cursor = 0
	_next_entity_id = 1
	_cauldron_pulse = 0.0
	_barrier_flash = 0.0

	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()

	pods.clear()
	pods_by_id.clear()
	pods_by_pid.clear()
	pod_kills.clear()
	pod_pids.clear()
	pod_hats.clear()
	portals.clear()
	monsters.clear()
	projectiles.clear()
	_defeats.clear()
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
		var grp: Array = grouped[pod_var] as Array
		if grp.size() == 4:
			pod_ids.append(int(pod_var))
	pod_ids.sort()

	_spawn_positions = ArenaWavesRules.get_pod_spawn_positions(maxi(1, pod_ids.size()))
	wave_schedule = ArenaWavesRules.generate_wave_schedule(maxi(1, pod_ids.size()), spawn_duration, rng_seed)
	_init_herbs()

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
		var init_face: int = -1 if spawn_pos.x < ArenaWavesRules.INSTRUCTOR_POS.x else 1

		var rig: PodRig = PodRig.new()
		rig.name = "Pod_%d" % pod_id
		_pods_root.add_child(rig)
		rig.setup_pod(pod_id, group_arr, spawn_pos, init_face)
		rig.sword_fired.connect(_on_pod_sword_fired)
		rig.pod_jumped.connect(_on_pod_jumped)
		rig.empty_shoot_clicked.connect(_on_empty_shoot_clicked)

		pods.append(rig)
		pods_by_id[pod_id] = rig
		pod_kills[pod_id] = 0
		pod_pids[pod_id] = pids_for_pod
		pod_hats[pod_id] = hat_for_pod
		for pl: Player in group_arr:
			pods_by_pid[pl.pid] = rig

	_redraw_all()


func set_ready_practice(enabled: bool) -> void:
	is_ready_practice = enabled
	instructor_hearts = ArenaWavesRules.INSTRUCTOR_MAX_HEARTS
	defeat_active = false
	defeat_age = 0.0
	portals.clear()
	monsters.clear()
	projectiles.clear()
	_defeats.clear()
	_sparks.clear()
	_floats.clear()
	_init_herbs()
	_practice_respawn_timer = 0.0
	if enabled:
		# Spawn two harmless practice monsters on left/right so players can test aiming & shooting
		_spawn_monster_now(2)
		_spawn_monster_now(3)
	else:
		_reset_pods_to_start()
		for pod_var: Variant in pod_kills.keys():
			pod_kills[int(pod_var)] = 0
		time_remaining = spawn_duration
	_redraw_all()


func start_round() -> void:
	is_ready_practice = false
	is_running = true
	round_elapsed = 0.0
	time_remaining = spawn_duration
	current_wave_number = 0
	instructor_hearts = ArenaWavesRules.INSTRUCTOR_MAX_HEARTS
	spawning_finished = false
	pill_success_active = false
	pill_success_age = 0.0
	defeat_active = false
	defeat_age = 0.0
	_schedule_cursor = 0
	portals.clear()
	monsters.clear()
	projectiles.clear()
	_defeats.clear()
	_sparks.clear()
	_floats.clear()
	_init_herbs()
	for pod_var: Variant in pod_kills.keys():
		pod_kills[int(pod_var)] = 0
	_reset_pods_to_start()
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


func get_enemy_snapshot_for_bots() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m: MonsterState in monsters:
		out.append({
			"id": m.id,
			"pos": _monster_center(m),
			"is_active": true,
		})
	for pt: PortalState in portals:
		out.append({
			"id": pt.id,
			"pos": pt.pos,
			"is_active": false,
		})
	return out


func count_remaining_threats() -> int:
	return monsters.size() + portals.size()


func step_ready_practice(delta: float, held_map: Dictionary) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	var aim_pts: Array[Vector2] = _get_aimable_enemy_positions()
	for rig: PodRig in pods:
		rig.step_pod(dt, held_map, platforms, aim_pts, true)
	_step_monsters(dt, false)
	_step_projectiles(dt, false)
	_step_fx(dt)
	if monsters.size() < 2:
		_practice_respawn_timer += dt
		if _practice_respawn_timer >= 0.8:
			_practice_respawn_timer = 0.0
			_spawn_monster_now(2 if _rng.randf() < 0.5 else 3)
	_redraw_all()


## Steps live gameplay and returns event summary Dictionary:
##   { "wave_started": int, "herb_dropped": bool, "kills": Array, "spawning_just_stopped": bool, "all_cleared": bool }
func step_live(delta: float, held_map: Dictionary) -> Dictionary:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	round_elapsed += dt
	time_remaining = maxf(0.0, spawn_duration - round_elapsed)

	var wave_started: int = 0
	var spawning_just_stopped: bool = false

	# 1. Trigger scheduled wave portals during the 60-second refining window
	if not spawning_finished:
		while _schedule_cursor < wave_schedule.size():
			var ev: ArenaWavesRules.WaveSpawnEvent = wave_schedule[_schedule_cursor]
			if ev.trigger_time > round_elapsed:
				break
			_schedule_cursor += 1
			if ev.wave_index > current_wave_number:
				current_wave_number = ev.wave_index
				wave_started = ev.wave_index
			_open_portal(ev.spawn_index, ev.kind)

		if round_elapsed >= spawn_duration:
			spawning_finished = true
			spawning_just_stopped = true

	# 2. Step countdown herbs flying one-by-one into the pot
	var herb_dropped: bool = _step_herbs(dt)

	# 3. Step pods (auto-face active monsters or opening portals)
	var aim_pts: Array[Vector2] = _get_aimable_enemy_positions()
	for rig: PodRig in pods:
		rig.step_pod(dt, held_map, platforms, aim_pts, true)

	# 4. Step 1-second portals -> wink monsters into existence -> move monsters along pre-set paths
	_step_portals(dt)
	var hearts_lost: int = _step_monsters(dt, true)

	# 5. Step sword projectiles (platforms block swords; swords kill monsters & pass through ally pods)
	var kills: Array[Dictionary] = _step_projectiles(dt, true)
	_step_fx(dt)
	_redraw_all()

	var instructor_defeated: bool = instructor_hearts <= 0
	var all_cleared: bool = (not instructor_defeated) and spawning_finished and portals.is_empty() and monsters.is_empty()
	return {
		"wave_started": wave_started,
		"herb_dropped": herb_dropped,
		"kills": kills,
		"hearts_lost": hearts_lost,
		"instructor_hearts": instructor_hearts,
		"instructor_defeated": instructor_defeated,
		"spawning_just_stopped": spawning_just_stopped,
		"all_cleared": all_cleared,
	}


## Freezes all pod movement & plays the Purifying Pill completion celebration animation!
func start_pill_success_animation() -> void:
	is_running = false
	pill_success_active = true
	pill_success_age = 0.0
	projectiles.clear()
	portals.clear()
	monsters.clear()
	_cauldron_pulse = 1.0
	for h: HerbState in herbs:
		h.phase = HerbPhase.ABSORBED
	for rig: PodRig in pods:
		rig.velocity = Vector2.ZERO
		rig.is_aiming = false
		rig.highlighted_slot_idx = -1
		rig.facing_dir = 1 if rig.position.x <= ArenaWavesRules.INSTRUCTOR_POS.x else -1
		for ch: PartyCharacter in rig.seat_characters:
			if ch != null:
				ch.set_facing(rig.facing_dir < 0)
				ch.play_anim(&"dance")
		rig._queue_overlay_redraw()
	_spawn_sparks(ArenaWavesRules.CAULDRON_MOUTH_POS, GOLD, 24)
	_spawn_sparks(ArenaWavesRules.CAULDRON_MOUTH_POS, JADE, 18)
	_redraw_all()


## Steps the pill completion animation; returns true when finished.
func step_pill_success(delta: float) -> bool:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	pill_success_age += dt
	if _rng.randf() < 0.35:
		var pill_y: float = lerpf(ArenaWavesRules.CAULDRON_MOUTH_POS.y, ArenaWavesRules.CAULDRON_MOUTH_POS.y - 165.0, clampf(pill_success_age / 1.4, 0.0, 1.0))
		_spawn_sparks(Vector2(ArenaWavesRules.CAULDRON_POS.x + _rng.randf_range(-42.0, 42.0), pill_y), GOLD if _rng.randf() < 0.5 else JADE, 2)
	_step_fx(dt)
	_redraw_all()
	return pill_success_age >= ArenaWavesRules.PILL_SUCCESS_ANIM_SEC


## Freezes all pod movement & plays the Defeat reaction when all 3 hearts are lost.
func start_defeat_animation() -> void:
	is_running = false
	defeat_active = true
	defeat_age = 0.0
	projectiles.clear()
	portals.clear()
	_barrier_flash = 1.0
	for rig: PodRig in pods:
		rig.velocity = Vector2.ZERO
		rig.is_aiming = false
		rig.highlighted_slot_idx = -1
		for ch: PartyCharacter in rig.seat_characters:
			if ch != null:
				ch.play_anim(&"flail")
		rig._queue_overlay_redraw()
	_spawn_sparks(ArenaWavesRules.CAULDRON_MOUTH_POS, CORAL, 26)
	_spawn_sparks(ArenaWavesRules.INSTRUCTOR_POS + Vector2(0.0, -70.0), PURPLE_GLOW, 18)
	_redraw_all()


func step_defeat(delta: float) -> bool:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	defeat_age += dt
	_step_fx(dt)
	_redraw_all()
	return defeat_age >= ArenaWavesRules.DEFEAT_ANIM_SEC


func build_results() -> MinigameResults:
	if instructor_hearts <= 0:
		return ArenaWavesRules.build_defeat_results(pod_pids, pod_kills)
	return ArenaWavesRules.build_results(pod_pids, pod_kills, pod_hats)


# ---------------------------------------------------------------------------
# Internal Simulation
# ---------------------------------------------------------------------------

func _reset_pods_to_start() -> void:
	for i: int in range(pods.size()):
		var spawn_pos: Vector2 = _spawn_positions[i % _spawn_positions.size()]
		var init_face: int = -1 if spawn_pos.x < ArenaWavesRules.INSTRUCTOR_POS.x else 1
		pods[i].reset_state(spawn_pos, init_face)


func _init_herbs() -> void:
	herbs.clear()
	var rest_pts: Array[Vector2] = ArenaWavesRules.get_herb_rest_positions()
	for i: int in range(rest_pts.size()):
		var h: HerbState = HerbState.new()
		h.index = i
		h.variant = i % TEX_HERBS.size()
		h.rest_pos = rest_pts[i]
		h.pos = rest_pts[i]
		h.launch_time = ArenaWavesRules.get_herb_launch_time(i, spawn_duration)
		h.flight_age = 0.0
		h.phase = HerbPhase.WAITING
		herbs.append(h)


func _step_herbs(dt: float) -> bool:
	var any_landed: bool = false
	for h: HerbState in herbs:
		if h.phase == HerbPhase.WAITING:
			h.pos = h.rest_pos + Vector2(0.0, sin(_elapsed * 2.6 + float(h.index) * 0.7) * 5.0)
			if round_elapsed >= h.launch_time:
				h.phase = HerbPhase.FLYING
				h.flight_age = 0.0
		elif h.phase == HerbPhase.FLYING:
			h.flight_age += dt
			var u: float = clampf(h.flight_age / ArenaWavesRules.HERB_FLIGHT_SEC, 0.0, 1.0)
			var mid: Vector2 = h.rest_pos.lerp(ArenaWavesRules.CAULDRON_MOUTH_POS, 0.5) + Vector2(0.0, -76.0)
			var p0: Vector2 = h.rest_pos.lerp(mid, u)
			var p1: Vector2 = mid.lerp(ArenaWavesRules.CAULDRON_MOUTH_POS, u)
			h.pos = p0.lerp(p1, u)
			if u >= 1.0:
				h.phase = HerbPhase.ABSORBED
				_cauldron_pulse = 1.0
				_spawn_sparks(ArenaWavesRules.CAULDRON_MOUTH_POS, JADE if h.variant % 2 == 0 else GOLD, 10)
				any_landed = true
	return any_landed


func _open_portal(spawn_index: int, kind: ArenaWavesRules.EnemyKind) -> void:
	if spawn_index < 0 or spawn_index >= spawn_points.size():
		return
	var spec: ArenaWavesRules.SpawnPointSpec = spawn_points[spawn_index]
	var pt: PortalState = PortalState.new()
	pt.id = _next_entity_id
	_next_entity_id += 1
	pt.spawn_index = spawn_index
	pt.kind = kind
	pt.pos = spec.portal_pos
	pt.age = 0.0
	portals.append(pt)


func _step_portals(dt: float) -> void:
	for i: int in range(portals.size() - 1, -1, -1):
		var pt: PortalState = portals[i]
		pt.age += dt
		if pt.age >= ArenaWavesRules.PORTAL_TELEGRAPH_SEC:
			_spawn_monster_now(pt.spawn_index)
			_spawn_sparks(pt.pos, PURPLE_GLOW, 9)
			portals.remove_at(i)


func _spawn_monster_now(spawn_index: int) -> void:
	if spawn_index < 0 or spawn_index >= spawn_points.size():
		return
	var spec: ArenaWavesRules.SpawnPointSpec = spawn_points[spawn_index]
	var m: MonsterState = MonsterState.new()
	m.id = _next_entity_id
	_next_entity_id += 1
	m.spawn_index = spawn_index
	m.side = spec.side
	m.kind = spec.kind
	m.waypoints = spec.waypoints
	m.seg_index = 0
	m.seg_t = 0.0
	m.pos = spec.waypoints[0]["pos"] as Vector2
	m.wink_age = 0.0
	m.alive_age = 0.0
	monsters.append(m)


func _step_monsters(dt: float, allow_damage: bool) -> int:
	var hearts_lost: int = 0
	for i: int in range(monsters.size() - 1, -1, -1):
		var m: MonsterState = monsters[i]
		m.wink_age += dt
		m.alive_age += dt
		if m.waypoints.size() < 2:
			continue

		var speed: float = ArenaWavesRules.FLYING_ENEMY_SPEED if m.kind == ArenaWavesRules.EnemyKind.FLYING else ArenaWavesRules.GROUND_ENEMY_SPEED
		var a: Vector2 = m.waypoints[m.seg_index]["pos"] as Vector2
		var b: Vector2 = m.waypoints[m.seg_index + 1]["pos"] as Vector2
		var seg_len: float = maxf(1.0, a.distance_to(b))
		m.seg_t += (speed * dt) / seg_len

		var touched_instructor: bool = false
		while m.seg_t >= 1.0 and m.seg_index < m.waypoints.size() - 1:
			m.seg_t -= 1.0
			m.seg_index += 1
			if m.seg_index >= m.waypoints.size() - 1:
				touched_instructor = true
				break

		if touched_instructor:
			if allow_damage:
				if instructor_hearts > 0:
					instructor_hearts -= 1
					hearts_lost += 1
				_barrier_flash = 0.85
				var impact_pos: Vector2 = _monster_center(m)
				_spawn_sparks(impact_pos, CORAL, 14)
				_spawn_sparks(ArenaWavesRules.INSTRUCTOR_POS + Vector2(0.0, -145.0), CORAL, 10)
				_spawn_floating_text(ArenaWavesRules.INSTRUCTOR_POS + Vector2(0.0, -182.0), "-1 ♥", CORAL)
				var burst: DefeatBurst = DefeatBurst.new()
				burst.pos = impact_pos
				_defeats.append(burst)
				monsters.remove_at(i)
				continue
			else:
				# Ready Check practice: bounce back harmlessly without losing hearts
				_barrier_flash = 0.45
				m.seg_index = maxi(0, m.waypoints.size() - 2)
				m.seg_t = 0.0

		m.pos = ArenaWavesRules.evaluate_path_position(m.waypoints, m.seg_index, m.seg_t, m.kind, m.alive_age)
		if m.kind == ArenaWavesRules.EnemyKind.GROUND:
			var base_y: float = lerpf(
				(m.waypoints[m.seg_index]["pos"] as Vector2).y,
				(m.waypoints[mini(m.seg_index + 1, m.waypoints.size() - 1)]["pos"] as Vector2).y,
				clampf(m.seg_t, 0.0, 1.0),
			)
			m.is_airborne_hop = (base_y - m.pos.y) > 10.0

	return hearts_lost


func _step_projectiles(dt: float, allow_scoring: bool) -> Array[Dictionary]:
	var kills: Array[Dictionary] = []

	for i: int in range(projectiles.size() - 1, -1, -1):
		var proj: SwordProjectile = projectiles[i]
		proj.age += dt
		proj.prev_pos = proj.pos
		proj.pos += proj.dir * PodPlatformerRules.SWORD_SPEED * dt
		proj.trail.append(proj.pos)
		if proj.trail.size() > 7:
			proj.trail.pop_front()

		# Resolve earliest hit along segment: platforms block swords; active monsters take kills!
		var best_kind: String = ""
		var best_t: float = 2.0
		var hit_monster_idx: int = -1
		var hit_pos: Vector2 = proj.pos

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
				hit_monster_idx = -1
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
			hit_monster_idx = -1
			hit_pos = proj.prev_pos.lerp(proj.pos, gt)

		for m_idx: int in range(monsters.size()):
			var m: MonsterState = monsters[m_idx]
			var r: float = (
				ArenaWavesRules.FLYING_ENEMY_RADIUS
				if m.kind == ArenaWavesRules.EnemyKind.FLYING
				else ArenaWavesRules.GROUND_ENEMY_RADIUS
			) + PodPlatformerRules.SWORD_HIT_RADIUS
			var mc: Vector2 = _monster_center(m)
			var mt: float = PodPlatformerRules.segment_circle_hit_t(proj.prev_pos, proj.pos, mc, r)
			if mt >= 0.0 and mt < best_t:
				best_t = mt
				best_kind = "monster"
				hit_monster_idx = m_idx
				hit_pos = mc

		if best_kind == "platform":
			_spawn_sparks(hit_pos, Color(0.86, 0.72, 0.52, 1.0), 7)
			projectiles.remove_at(i)
			continue

		if best_kind == "monster" and hit_monster_idx >= 0 and hit_monster_idx < monsters.size():
			var dead_m: MonsterState = monsters[hit_monster_idx]
			var burst: DefeatBurst = DefeatBurst.new()
			burst.pos = hit_pos
			_defeats.append(burst)
			_spawn_sparks(hit_pos, proj.color, 13)
			if allow_scoring and pod_kills.has(proj.owner_pod_id):
				pod_kills[proj.owner_pod_id] = int(pod_kills[proj.owner_pod_id]) + 1
				_spawn_floating_text(hit_pos + Vector2(0.0, -26.0), "+1 P%d!" % proj.owner_pod_id, proj.color)
			else:
				_spawn_floating_text(hit_pos + Vector2(0.0, -26.0), "NICE!", GOLD)
			kills.append({
				"pod_id": proj.owner_pod_id,
				"shooter_pid": proj.shooter_pid,
				"kind": dead_m.kind,
			})
			monsters.remove_at(hit_monster_idx)
			projectiles.remove_at(i)
			continue

		var out_of_bounds: bool = (
			proj.pos.x < -80.0
			or proj.pos.x > PodPlatformerRules.ARENA_SIZE.x + 80.0
			or proj.pos.y < -80.0
			or proj.pos.y > PodPlatformerRules.ARENA_SIZE.y + 80.0
		)
		if out_of_bounds or proj.age >= PodPlatformerRules.SWORD_MAX_LIFETIME:
			projectiles.remove_at(i)

	return kills


func _monster_center(m: MonsterState) -> Vector2:
	if m.kind == ArenaWavesRules.EnemyKind.GROUND:
		return m.pos + Vector2(0.0, -34.0)
	return m.pos


func _get_aimable_enemy_positions() -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for m: MonsterState in monsters:
		pts.append(_monster_center(m))
	if pts.is_empty():
		for pt: PortalState in portals:
			pts.append(pt.pos)
	return pts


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


func _spawn_sparks(origin: Vector2, color: Color, count: int) -> void:
	for _i: int in range(count):
		var sp: SparkParticle = SparkParticle.new()
		sp.pos = origin
		var ang: float = _rng.randf_range(0.0, TAU)
		var spd: float = _rng.randf_range(110.0, 340.0)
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
	if _cauldron_pulse > 0.0:
		_cauldron_pulse = maxf(0.0, _cauldron_pulse - dt * 2.2)
	if _barrier_flash > 0.0:
		_barrier_flash = maxf(0.0, _barrier_flash - dt * 2.4)

	for i: int in range(_defeats.size() - 1, -1, -1):
		var d: DefeatBurst = _defeats[i]
		d.age += dt
		if d.age >= d.lifetime:
			_defeats.remove_at(i)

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
	_bg_canvas.name = "ArenaBackgroundAndCenterpiece"
	_bg_canvas.draw_cb = Callable(self, &"_draw_background_layer")
	add_child(_bg_canvas)

	_pods_root = Node2D.new()
	_pods_root.name = "PodsRoot"
	add_child(_pods_root)

	_fx_canvas = LayerCanvas.new()
	_fx_canvas.name = "EnemiesProjectilesAndHUD"
	_fx_canvas.draw_cb = Callable(self, &"_draw_foreground_layer")
	add_child(_fx_canvas)


func _redraw_all() -> void:
	if _bg_canvas != null:
		_bg_canvas.queue_redraw()
	if _fx_canvas != null:
		_fx_canvas.queue_redraw()


func _draw_background_layer(canvas: Node2D) -> void:
	# 1. Alchemy sanctuary backdrop
	if TEX_ARENA_BG != null:
		canvas.draw_texture_rect(TEX_ARENA_BG, Rect2(Vector2.ZERO, PodPlatformerRules.ARENA_SIZE), false, Color.WHITE)
	else:
		canvas.draw_rect(Rect2(Vector2.ZERO, PodPlatformerRules.ARENA_SIZE), Color(0.89, 0.92, 0.91, 1.0), true)

	# 2. Ground floor strip
	var ground_rect: Rect2 = Rect2(0.0, PodPlatformerRules.GROUND_Y, PodPlatformerRules.ARENA_SIZE.x, PodPlatformerRules.ARENA_SIZE.y - PodPlatformerRules.GROUND_Y)
	if TEX_GROUND != null:
		canvas.draw_texture_rect(TEX_GROUND, ground_rect, false, Color.WHITE)

	# 3. 14 Stepped one-way platforms (highlight the Center Alchemy Dais rim in gold)
	for plat: Rect2 in platforms:
		if TEX_PLATFORM != null:
			canvas.draw_texture_rect(TEX_PLATFORM, plat, false, Color.WHITE)
		if is_equal_approx(plat.position.y, ArenaWavesRules.CENTER_DAIS_Y):
			canvas.draw_rect(plat, GOLD, false, 3.0)

	# 4. Crisp side walls
	canvas.draw_rect(Rect2(0.0, PodPlatformerRules.HUD_TOP_HEIGHT, PodPlatformerRules.ARENA_LEFT_X, PodPlatformerRules.GROUND_Y - PodPlatformerRules.HUD_TOP_HEIGHT), Color(0.20, 0.24, 0.24, 0.35), true)
	canvas.draw_rect(Rect2(PodPlatformerRules.ARENA_RIGHT_X, PodPlatformerRules.HUD_TOP_HEIGHT, PodPlatformerRules.ARENA_SIZE.x - PodPlatformerRules.ARENA_RIGHT_X, PodPlatformerRules.GROUND_Y - PodPlatformerRules.HUD_TOP_HEIGHT), Color(0.20, 0.24, 0.24, 0.35), true)
	canvas.draw_line(Vector2(PodPlatformerRules.ARENA_LEFT_X, PodPlatformerRules.HUD_TOP_HEIGHT), Vector2(PodPlatformerRules.ARENA_LEFT_X, PodPlatformerRules.GROUND_Y), INK_DARK, 4.0)
	canvas.draw_line(Vector2(PodPlatformerRules.ARENA_RIGHT_X, PodPlatformerRules.HUD_TOP_HEIGHT), Vector2(PodPlatformerRules.ARENA_RIGHT_X, PodPlatformerRules.GROUND_Y), INK_DARK, 4.0)

	# 5. Central Instructor + Cauldron + Protective Qi Barrier + Surrounding Herbs
	_draw_center_refining_station(canvas)


func _draw_center_refining_station(canvas: Node2D) -> void:
	var c_pos: Vector2 = ArenaWavesRules.CAULDRON_POS
	var pulse: float = 0.72 + 0.28 * sin(_elapsed * 4.2) + _cauldron_pulse * 0.45

	# Soft refining aura & protective Qi dome (flashes coral when Instructor is hit)
	var dome_base: Color = CORAL if _barrier_flash > 0.05 else GOLD
	var barrier_col: Color = Color(dome_base.r, dome_base.g, dome_base.b, 0.14 + _cauldron_pulse * 0.18 + _barrier_flash * 0.34)
	canvas.draw_circle(c_pos + Vector2(0.0, -24.0), ArenaWavesRules.BARRIER_RADIUS * (1.0 + _cauldron_pulse * 0.08), barrier_col)
	canvas.draw_arc(
		c_pos + Vector2(0.0, -24.0),
		ArenaWavesRules.BARRIER_RADIUS,
		0.0,
		TAU,
		36,
		Color(dome_base.r, dome_base.g, dome_base.b, 0.48 + _barrier_flash * 0.50),
		4.5 if _barrier_flash > 0.05 else 2.5,
		true,
	)

	# Instructor channeling behind the cauldron
	if TEX_INSTRUCTOR != null:
		var inst_sz: float = 132.0
		var inst_bob: float = sin(_elapsed * 2.8) * 3.0
		var shake_x: float = sin(_elapsed * 48.0) * 6.0 * _barrier_flash if _barrier_flash > 0.05 else 0.0
		var inst_mod: Color = Color(1.0, 0.62, 0.62, 1.0) if _barrier_flash > 0.15 else Color.WHITE
		canvas.draw_texture_rect(
			TEX_INSTRUCTOR,
			Rect2(ArenaWavesRules.INSTRUCTOR_POS.x - inst_sz * 0.5 + shake_x, ArenaWavesRules.INSTRUCTOR_POS.y - inst_sz + 2.0 + inst_bob, inst_sz, inst_sz),
			false,
			inst_mod,
		)

	# 3 Hearts directly above the Instructor's head
	var hearts_y: float = ArenaWavesRules.INSTRUCTOR_POS.y - 156.0
	var heart_sz: float = 38.0
	var heart_pitch: float = 44.0
	var pill_w: float = heart_pitch * float(ArenaWavesRules.INSTRUCTOR_MAX_HEARTS) + 14.0
	var hearts_pill: Rect2 = Rect2(ArenaWavesRules.INSTRUCTOR_POS.x - pill_w * 0.5, hearts_y - heart_sz * 0.5 - 5.0, pill_w, heart_sz + 10.0)
	canvas.draw_rect(hearts_pill, Color(0.10, 0.11, 0.15, 0.78), true)
	canvas.draw_rect(hearts_pill, CORAL if instructor_hearts <= 1 else GOLD, false, 2.2)
	for h_idx: int in range(ArenaWavesRules.INSTRUCTOR_MAX_HEARTS):
		var hx: float = ArenaWavesRules.INSTRUCTOR_POS.x + (float(h_idx) - 1.0) * heart_pitch
		var h_tex: Texture2D = TEX_HEART_FULL if h_idx < instructor_hearts else TEX_HEART_EMPTY
		if h_tex != null:
			canvas.draw_texture_rect(h_tex, Rect2(hx - heart_sz * 0.5, hearts_y - heart_sz * 0.5, heart_sz, heart_sz), false, Color.WHITE)

	# Boiling alchemy cauldron in front of the instructor
	if TEX_CAULDRON != null:
		var pot_sc: float = 1.0 + _cauldron_pulse * 0.14
		var pot_sz: float = 96.0 * pot_sc
		canvas.draw_texture_rect(
			TEX_CAULDRON,
			Rect2(c_pos.x - pot_sz * 0.5, ArenaWavesRules.CENTER_DAIS_Y - pot_sz + 8.0, pot_sz, pot_sz),
			false,
			Color.WHITE,
		)

	# Cauldron mouth glow
	canvas.draw_circle(ArenaWavesRules.CAULDRON_MOUTH_POS, 20.0 * pulse, Color(JADE.r, JADE.g, JADE.b, 0.34))

	# Surrounding countdown herbs (waiting in halo or arcing into the pot!)
	for h: HerbState in herbs:
		if h.phase == HerbPhase.ABSORBED:
			continue
		var tex: Texture2D = TEX_HERBS[h.variant % TEX_HERBS.size()]
		var h_sz: float = 42.0 if h.phase == HerbPhase.WAITING else lerpf(48.0, 22.0, clampf(h.flight_age / ArenaWavesRules.HERB_FLIGHT_SEC, 0.0, 1.0))
		if h.phase == HerbPhase.FLYING:
			canvas.draw_circle(h.pos, h_sz * 0.58, Color(GOLD.r, GOLD.g, GOLD.b, 0.38))
		if tex != null:
			canvas.draw_texture_rect(tex, Rect2(h.pos - Vector2(h_sz, h_sz) * 0.5, Vector2(h_sz, h_sz)), false, Color.WHITE)


func _draw_foreground_layer(canvas: Node2D) -> void:
	# 1. Opening 1-second teleport portals
	for pt: PortalState in portals:
		var prog: float = clampf(pt.age / ArenaWavesRules.PORTAL_TELEGRAPH_SEC, 0.0, 1.0)
		var tex: Texture2D = TEX_PORTAL_01 if prog < 0.35 else (TEX_PORTAL_02 if prog < 0.80 else TEX_PORTAL_03)
		var sz: float = lerpf(42.0, 108.0, prog)
		var spin: float = pt.age * 4.5
		canvas.draw_set_transform(pt.pos, spin, Vector2.ONE)
		if tex != null:
			canvas.draw_texture_rect(tex, Rect2(-sz * 0.5, -sz * 0.5, sz, sz), false, Color.WHITE)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# Outer telegraph countdown ring
		canvas.draw_arc(pt.pos, sz * 0.54, -PI * 0.5, -PI * 0.5 + TAU * prog, 24, PURPLE_GLOW if pt.kind == ArenaWavesRules.EnemyKind.GROUND else CORAL, 3.5, true)

	# 2. Active monsters on pre-set paths
	for m: MonsterState in monsters:
		_draw_monster(canvas, m)

	# 3. Monster defeat bursts
	for d: DefeatBurst in _defeats:
		var u: float = clampf(d.age / d.lifetime, 0.0, 1.0)
		var sz: float = lerpf(74.0, 118.0, u)
		if TEX_ENEMY_DEFEAT != null:
			canvas.draw_texture_rect(TEX_ENEMY_DEFEAT, Rect2(d.pos - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false, Color(1.0, 1.0, 1.0, 1.0 - u))

	# 4. Fired sword projectiles
	for proj: SwordProjectile in projectiles:
		_draw_projectile(canvas, proj)

	# 5. Sparks & floating callouts
	for sp: SparkParticle in _sparks:
		var alpha: float = clampf(1.0 - (sp.age / sp.lifetime), 0.0, 1.0)
		canvas.draw_circle(sp.pos, sp.size * alpha, Color(sp.color.r, sp.color.g, sp.color.b, alpha))

	for ft: FloatingText in _floats:
		var alpha: float = clampf(1.0 - (ft.age / ft.lifetime), 0.0, 1.0)
		canvas.draw_string(FONT_BOLD, ft.pos + Vector2(-90.0, 2.0), ft.text, HORIZONTAL_ALIGNMENT_CENTER, 180.0, 24, Color(INK_DARK.r, INK_DARK.g, INK_DARK.b, alpha))
		canvas.draw_string(FONT_BOLD, ft.pos + Vector2(-90.0, 0.0), ft.text, HORIZONTAL_ALIGNMENT_CENTER, 180.0, 24, Color(ft.color.r, ft.color.g, ft.color.b, alpha))

	# 6. Purifying Pill Success animation right over the cauldron!
	if pill_success_active:
		_draw_pill_success_animation(canvas)

	# 7. Top HUD strip (hidden during Ready Check)
	if not is_ready_practice:
		_draw_top_hud(canvas)


func _draw_monster(canvas: Node2D, m: MonsterState) -> void:
	var wink_sc: float = clampf(m.wink_age / ArenaWavesRules.MONSTER_WINK_IN_SEC, 0.20, 1.0)
	var face_x: float = 1.0 if m.side < 0 else -1.0
	if m.seg_index + 1 < m.waypoints.size():
		var seg_dx: float = (m.waypoints[m.seg_index + 1]["pos"] as Vector2).x - (m.waypoints[m.seg_index]["pos"] as Vector2).x
		if absf(seg_dx) > 4.0:
			face_x = 1.0 if seg_dx > 0.0 else -1.0

	if m.kind == ArenaWavesRules.EnemyKind.GROUND:
		var tex: Texture2D = TEX_GROUND_02 if m.is_airborne_hop else TEX_GROUND_01
		var sz: float = 82.0 * wink_sc
		var draw_c: Vector2 = m.pos + Vector2(0.0, -sz * 0.48)
		canvas.draw_set_transform(draw_c, 0.0, Vector2(face_x, 1.0))
		if tex != null:
			canvas.draw_texture_rect(tex, Rect2(-sz * 0.5, -sz * 0.5, sz, sz), false, Color.WHITE)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		var flap_frame: int = int(floor(m.alive_age * 10.0)) % 2
		var tex: Texture2D = TEX_FLYING_01 if flap_frame == 0 else TEX_FLYING_02
		var sz: float = 78.0 * wink_sc
		canvas.draw_set_transform(m.pos, sin(m.alive_age * 9.0) * 0.12, Vector2(face_x, 1.0))
		if tex != null:
			canvas.draw_texture_rect(tex, Rect2(-sz * 0.5, -sz * 0.5, sz, sz), false, Color.WHITE)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_projectile(canvas: Node2D, proj: SwordProjectile) -> void:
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
	var tex: Texture2D = TEX_SWORD_SHOOT_01 if proj.age < 0.09 else TEX_SWORD_SHOOT_02
	var sw_w: float = 90.0
	var sw_h: float = sw_w * (96.0 / 256.0)
	var flip_y: float = -1.0 if proj.dir.x < 0.0 else 1.0
	canvas.draw_set_transform(proj.pos, proj.dir.angle(), Vector2(1.0, flip_y))
	if tex != null:
		canvas.draw_texture_rect(tex, Rect2(-sw_w * 0.5, -sw_h * 0.5, sw_w, sw_h), false, Color.WHITE)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_pill_success_animation(canvas: Node2D) -> void:
	var prog: float = clampf(pill_success_age / ArenaWavesRules.PILL_SUCCESS_ANIM_SEC, 0.0, 1.0)
	var rise_u: float = clampf(prog * 1.45, 0.0, 1.0)
	var pill_pos: Vector2 = ArenaWavesRules.CAULDRON_MOUTH_POS.lerp(ArenaWavesRules.CAULDRON_MOUTH_POS + Vector2(0.0, -175.0), 1.0 - pow(1.0 - rise_u, 2.0))

	# Golden sky flash & radiant ring
	var glow_r: float = lerpf(40.0, 260.0, prog)
	canvas.draw_circle(pill_pos, glow_r, Color(GOLD.r, GOLD.g, GOLD.b, (1.0 - prog * 0.55) * 0.28))

	var tex: Texture2D = TEX_PILL_01 if prog < 0.30 else (TEX_PILL_02 if prog < 0.65 else TEX_PILL_03)
	var sz: float = lerpf(110.0, 270.0, clampf(prog * 1.35, 0.0, 1.0))
	if tex != null:
		canvas.draw_texture_rect(tex, Rect2(pill_pos - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false, Color.WHITE)


func _draw_top_hud(canvas: Node2D) -> void:
	var hud_rect: Rect2 = Rect2(0.0, 0.0, PodPlatformerRules.ARENA_SIZE.x, PodPlatformerRules.HUD_TOP_HEIGHT)
	canvas.draw_rect(hud_rect, Color(0.10, 0.12, 0.14, 0.90), true)
	canvas.draw_line(Vector2(0.0, PodPlatformerRules.HUD_TOP_HEIGHT), Vector2(PodPlatformerRules.ARENA_SIZE.x, PodPlatformerRules.HUD_TOP_HEIGHT), JADE, 3.0)

	# Left: Refining countdown OR Final Cleanup counter
	var timer_rect: Rect2 = Rect2(20.0, 11.0, 232.0, 52.0)
	canvas.draw_rect(timer_rect, Color(0.16, 0.19, 0.22, 0.95), true)
	var timer_text: String
	var timer_col: Color
	if defeat_active:
		timer_text = "DEFEATED!"
		timer_col = CORAL
	elif pill_success_active:
		timer_text = "PILL READY!"
		timer_col = GOLD
	elif spawning_finished:
		var left: int = count_remaining_threats()
		timer_text = "CLEAR: %d LEFT" % left
		timer_col = CORAL
	else:
		var total_secs: int = ceili(time_remaining)
		@warning_ignore("integer_division")
		var mins: int = total_secs / 60
		var secs: int = total_secs % 60
		timer_text = "REFINE %d:%02d" % [mins, secs]
		timer_col = CORAL if time_remaining <= 10.0 else GOLD
	canvas.draw_rect(timer_rect, timer_col, false, 3.0)
	canvas.draw_string(FONT_BOLD, Vector2(timer_rect.position.x, timer_rect.position.y + 36.0), timer_text, HORIZONTAL_ALIGNMENT_CENTER, timer_rect.size.x, 26, timer_col)

	# Right: Pod monster-kill scoreboard pills
	var leader_kills: int = 0
	for kc_var: Variant in pod_kills.values():
		leader_kills = maxi(leader_kills, int(kc_var))

	var count: int = maxi(1, pods.size())
	var area_x: float = 272.0
	var area_w: float = PodPlatformerRules.ARENA_SIZE.x - area_x - 20.0
	var gap: float = 12.0
	var pill_w: float = minf(205.0, (area_w - gap * float(count - 1)) / float(count))

	for i: int in range(pods.size()):
		var rig: PodRig = pods[i]
		var kc: int = int(pod_kills.get(rig.pod_id, 0))
		var is_lead: bool = leader_kills > 0 and kc == leader_kills
		var px: float = area_x + float(i) * (pill_w + gap)
		var pill: Rect2 = Rect2(px, 11.0, pill_w, 52.0)
		var bg_col: Color = Color(0.24, 0.22, 0.14, 0.95) if is_lead else Color(0.16, 0.18, 0.22, 0.92)
		canvas.draw_rect(pill, bg_col, true)
		canvas.draw_rect(pill, GOLD if is_lead else Color(0.44, 0.48, 0.56, 0.9), false, 3.0 if is_lead else 2.0)

		var hat_tex: Texture2D = Players.get_hat_icon_texture(rig.hat_id) if (rig.hat_id != "" and Players != null) else null
		if hat_tex != null:
			var hat_rect: Rect2 = Players.fit_texture_rect(hat_tex, Rect2(px + 8.0, 17.0, 38.0, 38.0))
			canvas.draw_texture_rect(hat_tex, hat_rect, false, Color.WHITE)

		canvas.draw_string(FONT_BOLD, Vector2(px + 50.0, 44.0), "P%d" % rig.pod_id, HORIZONTAL_ALIGNMENT_LEFT, 56.0, 22, Color.WHITE)
		canvas.draw_string(FONT_BOLD, Vector2(px + pill_w - 64.0, 46.0), str(kc), HORIZONTAL_ALIGNMENT_RIGHT, 52.0, 28, GOLD if is_lead else JADE)
