class_name ArenaBossStage
extends Node2D
## Fixed 1920x1080 3x3 platform arena for Stage 8 — Giant Monster Boss Fight (G12b).
##
## Mechanics:
##   - 3x3 grid of rows and columns inside ornate dragon pillars [240..1680] x [506..1016].
##   - 3 boss attacks escalating across 3 phases:
##       1. Telegraphed Row Qi wave (1.5s highlight -> Qi flood)
##       2. Telegraphed Column Qi wave (1.5s highlight -> Qi flood)
##       3. Homing minions (# pods / 2, same count every phase; touch -> deal 1 heart & die)
##     Phase 1: Single Row/Col + Minions; Phase 2: adds Cross (Row+Col); Phase 3: Double Row/Col + Cross.
##   - Escalating Moving Qi Nodes:
##       Phase 1: 1-HP drifting Qi nodes
##       Phase 2: 2-HP armored drifting Qi nodes
##       Phase 3: 2-HP healing armored drifting Qi nodes (cracked nodes heal back after 5s)
##   - Pod Health & Musical Ghosts:
##       Each pod has 3 hearts; at 0 hearts -> translucent grounded lion + hovering ghost characters
##       who emit their musical note + a music-note-only dialogue box on button press.
##       All pods dead -> Defeat & restart required.
##   - Rare Golden Revival Lotus (Phases 2 & 3):
##       Spawns every 30s (when a ghost exists), stays onscreen 5s; shooting it revives 1 ghost pod.
##   - Purifying Pill Clash (Rule of Three):
##       Breaking all Qi nodes triggers a mash clash where living players shoot music notes into
##       the Purifying Pill: Attempt 1 caps at 80% -> roar; Attempt 2 caps at 95% -> roar;
##       Attempt 3 hits 100% -> monster fizzles out into a peaceful giant player character!

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const TEX_ARENA_BG: Texture2D = preload("res://art/background/boss_arena_bg.png")
const TEX_GROUND: Texture2D = preload("res://art/objects/pod_ground.png")
const TEX_PLATFORM: Texture2D = preload("res://art/objects/pod_platform.png")
const TEX_SWORD_SHOOT_01: Texture2D = preload("res://art/objects/pod_sword_shoot_01.png")
const TEX_SWORD_SHOOT_02: Texture2D = preload("res://art/objects/pod_sword_shoot_02.png")

const TEX_BOSS_IDLE: Texture2D = preload("res://art/objects/boss_monster_idle.png")
const TEX_BOSS_ATTACK: Texture2D = preload("res://art/objects/boss_monster_attack.png")
const TEX_BOSS_ROAR: Texture2D = preload("res://art/objects/boss_monster_roar.png")
const TEX_BOSS_STUNNED: Texture2D = preload("res://art/objects/boss_monster_stunned.png")
const TEX_BOSS_PEACEFUL: Texture2D = preload("res://art/objects/boss_monster_peaceful.png")

const TEX_QI_NODE: Texture2D = preload("res://art/objects/boss_qi_node.png")
const TEX_QI_NODE_ARMORED: Texture2D = preload("res://art/objects/boss_qi_node_armored.png")
const TEX_QI_NODE_CRACKED: Texture2D = preload("res://art/objects/boss_qi_node_cracked.png")
const TEX_QI_NODE_BREAK: Texture2D = preload("res://art/objects/boss_qi_node_break.png")

const TEX_QI_WAVE_H: Texture2D = preload("res://art/objects/boss_qi_wave_h.png")
const TEX_QI_WAVE_V: Texture2D = preload("res://art/objects/boss_qi_wave_v.png")

const TEX_PORTAL_01: Texture2D = preload("res://art/objects/waves_portal_01.png")
const TEX_PORTAL_02: Texture2D = preload("res://art/objects/waves_portal_02.png")
const TEX_PORTAL_03: Texture2D = preload("res://art/objects/waves_portal_03.png")
const TEX_MINION_01: Texture2D = preload("res://art/objects/boss_minion_01.png")
const TEX_MINION_02: Texture2D = preload("res://art/objects/boss_minion_02.png")
const TEX_ENEMY_DEFEAT: Texture2D = preload("res://art/objects/waves_enemy_defeat.png")

const TEX_GOLDEN_LOTUS: Texture2D = preload("res://art/objects/boss_golden_lotus.png")
const TEX_PURIFYING_PILL: Texture2D = preload("res://art/objects/boss_purifying_pill.png")
const TEX_HEART_FULL: Texture2D = preload("res://art/objects/waves_heart_full.png")

const INK_DARK: Color = Color(0.11, 0.12, 0.16, 1.0)
const GOLD: Color = Color("#f2c94c")
const JADE: Color = Color("#4fd1a5")
const CORAL: Color = Color("#e0533c")
const PURPLE_GLOW: Color = Color("#d291ff")
const QI_CYAN: Color = Color("#6ce0f2")
const NOTE_SYMBOLS: Array[String] = ["♪", "♫", "♬"]

enum StageMode {
	COMBAT,
	PILL_CLASH,
	PILL_REJECT_ROAR,
	VICTORY_TRANSFORM,
	DEFEAT,
}


class QiNodeState extends RefCounted:
	var id: int = 0
	var spec: Dictionary = {}
	var pos: Vector2 = Vector2.ZERO
	var hp: int = 1
	var max_hp: int = 1
	var can_heal: bool = false
	var heal_timer: float = 0.0
	var hit_flash: float = 0.0
	var age: float = 0.0


class GridHazard extends RefCounted:
	var is_row: bool = true
	var index: int = 0
	var age: float = 0.0
	var telegraph_sec: float = ArenaBossRules.TELEGRAPH_SEC
	var hitbox_sec: float = ArenaBossRules.WAVE_HITBOX_SEC
	var active_sec: float = ArenaBossRules.WAVE_ACTIVE_SEC

	func is_active() -> bool:
		return age >= telegraph_sec and age < (telegraph_sec + active_sec)

	func is_lethal() -> bool:
		return age >= telegraph_sec and age < (telegraph_sec + hitbox_sec)

	func is_finished() -> bool:
		return age >= (telegraph_sec + active_sec)


class MinionPortal extends RefCounted:
	var id: int = 0
	var pos: Vector2 = Vector2.ZERO
	var age: float = 0.0


class MinionState extends RefCounted:
	var id: int = 0
	var pos: Vector2 = Vector2.ZERO
	var age: float = 0.0
	var radius: float = ArenaBossRules.MINION_RADIUS


class LotusState extends RefCounted:
	var id: int = 0
	var pos: Vector2 = Vector2.ZERO
	var age: float = 0.0
	var lifetime: float = ArenaBossRules.LOTUS_LIFETIME_SEC


class SwordProjectile extends RefCounted:
	var owner_pod_id: int = -1
	var shooter_pid: int = -1
	var pos: Vector2 = Vector2.ZERO
	var prev_pos: Vector2 = Vector2.ZERO
	var dir: Vector2 = Vector2.RIGHT
	var age: float = 0.0
	var color: Color = Color("#f2c94c")
	var trail: Array[Vector2] = []


class NoteProjectile extends RefCounted:
	var start_pos: Vector2 = Vector2.ZERO
	var end_pos: Vector2 = Vector2.ZERO
	var ctrl_pos: Vector2 = Vector2.ZERO
	var symbol: String = "♪"
	var color: Color = Color("#f2c94c")
	var age: float = 0.0
	var duration: float = 0.34


class BurstFx extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var tex: Texture2D = null
	var size: float = 96.0
	var age: float = 0.0
	var lifetime: float = 0.36


class SparkParticle extends RefCounted:
	var pos: Vector2 = Vector2.ZERO
	var vel: Vector2 = Vector2.ZERO
	var color: Color = Color.WHITE
	var size: float = 6.0
	var age: float = 0.0
	var lifetime: float = 0.45


class LayerCanvas extends Node2D:
	var draw_cb: Callable = Callable()

	func _draw() -> void:
		if draw_cb.is_valid():
			draw_cb.call(self)


var platforms: Array[Rect2] = []
var pods: Array[PodRig] = []
var pods_by_id: Dictionary = {}
var pods_by_pid: Dictionary = {}
var pod_pids: Dictionary = {}
var pod_hats: Dictionary = {}
## pod_id -> { "node_hits": int, "minion_kills": int, "revives": int }
var pod_stats: Dictionary = {}
## Queue of ghost pod_ids ordered oldest-ghost first so Golden Lotus revives fairly
var ghost_order: Array[int] = []

var mode: StageMode = StageMode.COMBAT
var current_phase: int = 1
var phase_attacks_triggered: int = 0
var phase_nodes_spawned: bool = false
var is_running: bool = false
var is_ready_practice: bool = false

var qi_nodes: Array[QiNodeState] = []
var hazards: Array[GridHazard] = []
var minion_portals: Array[MinionPortal] = []
var minions: Array[MinionState] = []
var active_lotus: LotusState = null
var projectiles: Array[SwordProjectile] = []

## Pill Clash & transition timers
var pill_progress: float = 0.0
var pill_cap: float = ArenaBossRules.PILL_CAP_PHASE_1
var pill_clash_age: float = 0.0
var pill_at_cap_age: float = 0.0
var mode_age: float = 0.0
var lotus_cooldown_timer: float = 0.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _next_entity_id: int = 1
var _spawn_positions: Array[Vector2] = []
var _attack_timer: float = 2.0
var _last_attack_kind: int = -1
var _boss_attack_pose_timer: float = 0.0
var _boss_hit_flash: float = 0.0
var _shake_timer: float = 0.0
var _elapsed: float = 0.0
var _pill_prev_held: Dictionary = {}
var _pending_ghost_notes: Array[int] = []

var _note_projs: Array[NoteProjectile] = []
var _bursts: Array[BurstFx] = []
var _sparks: Array[SparkParticle] = []

var _bg_canvas: LayerCanvas = null
var _pods_root: Node2D = null
var _fx_canvas: LayerCanvas = null


func setup_stage(active_players: Array[Player], rng_seed: int = 0) -> void:
	platforms = ArenaBossRules.get_platforms()
	mode = StageMode.COMBAT
	current_phase = 1
	phase_attacks_triggered = 0
	phase_nodes_spawned = false
	is_running = false
	is_ready_practice = false
	_elapsed = 0.0
	_next_entity_id = 1
	_attack_timer = 2.0
	_last_attack_kind = -1
	_boss_attack_pose_timer = 0.0
	_boss_hit_flash = 0.0
	_shake_timer = 0.0
	pill_progress = 0.0
	pill_cap = ArenaBossRules.PILL_CAP_PHASE_1
	pill_clash_age = 0.0
	pill_at_cap_age = 0.0
	mode_age = 0.0
	lotus_cooldown_timer = 0.0
	_pill_prev_held.clear()
	_pending_ghost_notes.clear()

	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()

	pods.clear()
	pods_by_id.clear()
	pods_by_pid.clear()
	pod_pids.clear()
	pod_hats.clear()
	pod_stats.clear()
	ghost_order.clear()
	qi_nodes.clear()
	hazards.clear()
	minion_portals.clear()
	minions.clear()
	active_lotus = null
	projectiles.clear()
	_note_projs.clear()
	_bursts.clear()
	_sparks.clear()

	# Group active players into full 4-player pods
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

	_spawn_positions = ArenaBossRules.get_pod_spawn_positions(maxi(1, pod_ids.size()))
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
		var init_face: int = 1 if spawn_pos.x <= ArenaBossRules.BOSS_POS.x else -1

		var rig: PodRig = PodRig.new()
		rig.name = "Pod_%d" % pod_id
		_pods_root.add_child(rig)
		rig.play_bounds_x = Vector2(ArenaBossRules.GRID_LEFT_X, ArenaBossRules.GRID_RIGHT_X)
		rig.setup_pod(pod_id, group_arr, spawn_pos, init_face)
		rig.configure_hearts(ArenaBossRules.POD_MAX_HEARTS)
		rig.sword_fired.connect(_on_pod_sword_fired)
		rig.pod_jumped.connect(_on_pod_jumped)
		rig.empty_shoot_clicked.connect(_on_empty_shoot_clicked)
		rig.ghost_note_pressed.connect(_on_ghost_note_pressed)

		pods.append(rig)
		pods_by_id[pod_id] = rig
		pod_pids[pod_id] = pids_for_pod
		pod_hats[pod_id] = hat_for_pod
		pod_stats[pod_id] = {"node_hits": 0, "minion_kills": 0, "revives": 0}
		for pl: Player in group_arr:
			pods_by_pid[pl.pid] = rig

	_redraw_all()


func set_ready_practice(enabled: bool) -> void:
	is_ready_practice = enabled
	mode = StageMode.COMBAT
	current_phase = 1
	hazards.clear()
	minion_portals.clear()
	minions.clear()
	active_lotus = null
	projectiles.clear()
	_note_projs.clear()
	_bursts.clear()
	_sparks.clear()
	qi_nodes.clear()
	if enabled:
		_spawn_phase_qi_nodes(1)
	else:
		_reset_pods_to_start()
	_redraw_all()


func start_round() -> void:
	is_ready_practice = false
	is_running = true
	mode = StageMode.COMBAT
	current_phase = 1
	phase_attacks_triggered = 0
	phase_nodes_spawned = false
	_attack_timer = 1.65
	_last_attack_kind = -1
	_boss_attack_pose_timer = 0.0
	_boss_hit_flash = 0.0
	_shake_timer = 0.0
	pill_progress = 0.0
	pill_cap = ArenaBossRules.PILL_CAP_PHASE_1
	pill_clash_age = 0.0
	pill_at_cap_age = 0.0
	mode_age = 0.0
	lotus_cooldown_timer = 0.0
	ghost_order.clear()
	hazards.clear()
	minion_portals.clear()
	minions.clear()
	active_lotus = null
	projectiles.clear()
	_note_projs.clear()
	_bursts.clear()
	_sparks.clear()
	_pill_prev_held.clear()
	_pending_ghost_notes.clear()
	for pod_var: Variant in pod_stats.keys():
		pod_stats[int(pod_var)] = {"node_hits": 0, "minion_kills": 0, "revives": 0}
	qi_nodes.clear()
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


func count_living_pods() -> int:
	var alive: int = 0
	for rig: PodRig in pods:
		if not rig.is_ghost:
			alive += 1
	return alive


func get_bot_targets_snapshot() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if active_lotus != null and ghost_order.size() > 0:
		out.append({"id": active_lotus.id, "pos": active_lotus.pos, "is_active": true, "priority": 3})
	for m: MinionState in minions:
		out.append({"id": m.id, "pos": m.pos, "is_active": true, "priority": 2})
	for q: QiNodeState in qi_nodes:
		out.append({"id": q.id, "pos": q.pos, "is_active": true, "priority": 1})
	return out


func step_ready_practice(delta: float, held_map: Dictionary) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	var aim_pts: Array[Vector2] = _get_aimable_positions()
	for rig: PodRig in pods:
		rig.step_pod(dt, held_map, platforms, aim_pts, true)
	_step_qi_nodes(dt)
	_step_projectiles(dt, false)
	if qi_nodes.is_empty():
		_spawn_phase_qi_nodes(1)
	_step_fx(dt)
	_redraw_all()


## Steps live boss gameplay and returns an event summary Dictionary for audio/banners/completion.
func step_live(delta: float, held_map: Dictionary) -> Dictionary:
	var dt: float = clampf(delta, 0.0, 0.05)
	_elapsed += dt
	_boss_attack_pose_timer = maxf(0.0, _boss_attack_pose_timer - dt)
	_boss_hit_flash = maxf(0.0, _boss_hit_flash - dt)
	_shake_timer = maxf(0.0, _shake_timer - dt)

	var ev: Dictionary = {
		"ghost_notes": [],
		"pill_notes": [],
		"node_hit": false,
		"node_broken": false,
		"minion_killed": false,
		"pod_damaged": false,
		"pod_became_ghost": false,
		"lotus_spawned": false,
		"pod_revived": false,
		"nodes_spawned": false,
		"pill_clash_started": 0,
		"pill_rejected_phase": 0,
		"phase_started": 0,
		"victory_started": false,
		"victory_done": false,
		"defeat_started": false,
		"defeat_done": false,
		"wave_fired": false,
	}

	match mode:
		StageMode.COMBAT:
			_step_combat(dt, held_map, ev)
		StageMode.PILL_CLASH:
			_step_pill_clash(dt, held_map, ev)
		StageMode.PILL_REJECT_ROAR:
			_step_pill_reject_roar(dt, held_map, ev)
		StageMode.VICTORY_TRANSFORM:
			_step_victory_transform(dt, held_map, ev)
		StageMode.DEFEAT:
			_step_defeat(dt, held_map, ev)

	if not _pending_ghost_notes.is_empty():
		ev["ghost_notes"] = _pending_ghost_notes.duplicate()
		_pending_ghost_notes.clear()

	_step_fx(dt)
	_redraw_all()
	return ev


func build_results() -> MinigameResults:
	if mode == StageMode.DEFEAT or count_living_pods() == 0:
		return ArenaBossRules.build_defeat_results(pod_pids, pod_stats)
	var pod_hearts: Dictionary = {}
	for rig: PodRig in pods:
		pod_hearts[rig.pod_id] = 0 if rig.is_ghost else rig.hearts
	return ArenaBossRules.build_results(pod_pids, pod_stats, pod_hearts, pod_hats)


# ---------------------------------------------------------------------------
# Phase State Machine Steps
# ---------------------------------------------------------------------------

func _step_combat(dt: float, held_map: Dictionary, ev: Dictionary) -> void:
	# 1. Step all pods (living pods move/jump/shoot; ghost pods rest & play notes)
	var aim_pts: Array[Vector2] = _get_aimable_positions()
	for rig: PodRig in pods:
		rig.step_pod(dt, held_map, platforms, aim_pts, true)

	# 2. Step drifting Qi Nodes (with Phase 3 armor regeneration!)
	_step_qi_nodes(dt)

	# 3. Step 3x3 Grid Hazards (2.0s telegraph -> 0.65s Qi wave)
	for i: int in range(hazards.size() - 1, -1, -1):
		var hz: GridHazard = hazards[i]
		var was_active: bool = hz.is_active()
		hz.age += dt
		var now_active: bool = hz.is_active()
		if now_active and not was_active:
			ev["wave_fired"] = true
			_shake_timer = maxf(_shake_timer, 0.22)
		if hz.is_lethal():
			for rig: PodRig in pods:
				if rig.is_ghost or rig.invuln_timer > 0.0:
					continue
				var hit: bool = ArenaBossRules.is_pod_in_row(rig.position, hz.index) if hz.is_row else ArenaBossRules.is_pod_in_col(rig.position, hz.index)
				if hit:
					_damage_pod(rig, ev)
		if hz.is_finished():
			hazards.remove_at(i)

	# 4. Step Minion Portals -> Homing Minions
	for i: int in range(minion_portals.size() - 1, -1, -1):
		var mp: MinionPortal = minion_portals[i]
		mp.age += dt
		if mp.age >= ArenaBossRules.MINION_PORTAL_SEC:
			var m: MinionState = MinionState.new()
			m.id = _next_entity_id
			_next_entity_id += 1
			m.pos = mp.pos
			minions.append(m)
			_spawn_sparks(mp.pos, PURPLE_GLOW, 8)
			minion_portals.remove_at(i)

	# 4b. Spawn the phase's moving Qi Nodes once the boss's first 3 attacks have resolved!
	if not phase_nodes_spawned and phase_attacks_triggered >= ArenaBossRules.ATTACKS_BEFORE_QI_NODES:
		if (hazards.is_empty() and minion_portals.is_empty()) or phase_attacks_triggered > ArenaBossRules.ATTACKS_BEFORE_QI_NODES:
			_spawn_phase_qi_nodes(current_phase)
			phase_nodes_spawned = true
			for q: QiNodeState in qi_nodes:
				_spawn_sparks(q.pos, GOLD, 10)
			ev["nodes_spawned"] = true

	# 5. Boss attack cadence (Row Wave, Column Wave, Cross/Double Row, Homing Minions)
	_attack_timer -= dt
	if _attack_timer <= 0.0:
		_trigger_next_boss_attack()
		_attack_timer = ArenaBossRules.get_attack_interval(current_phase)

	for i: int in range(minions.size() - 1, -1, -1):
		var m: MinionState = minions[i]
		m.age += dt
		var target_pod: PodRig = _find_closest_living_pod(m.pos)
		if target_pod != null:
			var target_center: Vector2 = target_pod.position + Vector2(0.0, -48.0)
			var to_pod: Vector2 = target_center - m.pos
			if to_pod.length() > 1.0:
				m.pos += to_pod.normalized() * ArenaBossRules.MINION_SPEED * dt
			var hit_rect: Rect2 = target_pod.get_hitbox_rect().grow(m.radius * 0.65)
			if hit_rect.has_point(m.pos):
				_damage_pod(target_pod, ev)
				_spawn_burst(m.pos, TEX_ENEMY_DEFEAT, 88.0)
				_spawn_sparks(m.pos, CORAL, 12)
				minions.remove_at(i)
				continue

	# 6. Rare Golden Revival Lotus (Phases 2 & 3: every 30s, stays onscreen 5s)
	if ArenaBossRules.can_lotus_spawn_in_phase(current_phase):
		if active_lotus != null:
			active_lotus.age += dt
			if active_lotus.age >= active_lotus.lifetime:
				_spawn_sparks(active_lotus.pos, GOLD, 10)
				active_lotus = null
				lotus_cooldown_timer = 0.0
		else:
			lotus_cooldown_timer += dt
			if lotus_cooldown_timer >= ArenaBossRules.LOTUS_COOLDOWN_SEC and not ghost_order.is_empty():
				_spawn_golden_lotus()
				lotus_cooldown_timer = 0.0
				ev["lotus_spawned"] = true

	# 7. Step sword projectiles (hit Qi Nodes, Minions, Golden Revival Lotus)
	_step_projectiles(dt, true, ev)

	# 8. Check Wipe (All pods are ghosts -> Defeat & Restart!)
	if count_living_pods() == 0 and not pods.is_empty():
		mode = StageMode.DEFEAT
		mode_age = 0.0
		is_running = false
		hazards.clear()
		minion_portals.clear()
		minions.clear()
		active_lotus = null
		projectiles.clear()
		_shake_timer = 0.65
		ev["defeat_started"] = true
		return

	# 9. Check Phase Clear (All Qi Nodes shattered after spawning -> Start Purifying Pill Clash!)
	if phase_nodes_spawned and qi_nodes.is_empty():
		_begin_pill_clash()
		ev["pill_clash_started"] = current_phase


func _begin_pill_clash() -> void:
	mode = StageMode.PILL_CLASH
	mode_age = 0.0
	pill_progress = 0.08
	pill_cap = ArenaBossRules.pill_clash_cap_for_attempt(current_phase)
	pill_clash_age = 0.0
	pill_at_cap_age = 0.0
	hazards.clear()
	minion_portals.clear()
	minions.clear()
	active_lotus = null
	projectiles.clear()
	_pill_prev_held.clear()
	for rig: PodRig in pods:
		rig.is_aiming = false
		rig.highlighted_slot_idx = -1
		if not rig.is_ghost:
			for p: Player in rig.seat_players:
				if p != null:
					_pill_prev_held[p.pid] = true


func _step_pill_clash(dt: float, held_map: Dictionary, ev: Dictionary) -> void:
	mode_age += dt
	pill_clash_age += dt

	# Gentle boss pushback first so button presses that hit 100% can never be dragged below 1.0 before the win check
	var pushback: float = ArenaBossRules.pill_pushback_rate(current_phase)
	pill_progress = maxf(0.04, pill_progress - pushback * dt)

	# Freeze pod movement; living players shoot music notes into the Purifying Pill!
	var living_pods: int = maxi(1, count_living_pods())
	var push_step: float = ArenaBossRules.pill_push_per_note(living_pods)
	var pill_pos: Vector2 = _get_current_pill_pos()
	var pill_notes: Array[int] = []

	for rig: PodRig in pods:
		rig.step_frozen(dt, held_map)
		if rig.is_ghost:
			continue
		for seat_i: int in range(rig.seat_players.size()):
			var p: Player = rig.seat_players[seat_i]
			if p == null:
				continue
			var held: bool = bool(held_map.get(p.pid, false))
			var prev: bool = bool(_pill_prev_held.get(p.pid, false))
			_pill_prev_held[p.pid] = held
			if held and not prev:
				pill_progress = minf(pill_cap, pill_progress + push_step)
				pill_notes.append(p.pid)
				var seat_world: Vector2 = rig.position + Vector2(PodPlatformerRules.SEAT_X_OFFSETS[seat_i], -58.0)
				_spawn_music_note_projectile(seat_world, pill_pos, p.color)

	if not pill_notes.is_empty():
		ev["pill_notes"] = pill_notes

	if current_phase < ArenaBossRules.MAX_PHASES:
		# Attempt 1 caps at 80%; Attempt 2 caps at 95% -> Monster rejects & roars!
		if pill_progress >= pill_cap - 0.015:
			pill_at_cap_age += dt
		if pill_at_cap_age >= ArenaBossRules.PILL_CLASH_FAIL_HOLD_SEC or pill_clash_age >= ArenaBossRules.PILL_CLASH_MAX_FAIL_SEC:
			pill_progress = pill_cap
			mode = StageMode.PILL_REJECT_ROAR
			mode_age = 0.0
			_shake_timer = 0.72
			_spawn_sparks(pill_pos, CORAL, 20)
			ev["pill_rejected_phase"] = current_phase
	else:
		# Attempt 3: Push to 100% -> Monster swallows the pill & transforms!
		if pill_progress >= ArenaBossRules.PILL_CAP_PHASE_3 - 0.005:
			pill_progress = 1.0
			mode = StageMode.VICTORY_TRANSFORM
			mode_age = 0.0
			is_running = false
			_shake_timer = 0.55
			_spawn_sparks(ArenaBossRules.BOSS_MOUTH_POS, GOLD, 28)
			_spawn_sparks(ArenaBossRules.BOSS_POS, JADE, 22)
			ev["victory_started"] = true


func _step_pill_reject_roar(dt: float, held_map: Dictionary, ev: Dictionary) -> void:
	mode_age += dt
	for rig: PodRig in pods:
		rig.step_frozen(dt, held_map)
	if mode_age >= ArenaBossRules.PILL_ROAR_REJECT_SEC:
		current_phase = mini(ArenaBossRules.MAX_PHASES, current_phase + 1)
		mode = StageMode.COMBAT
		mode_age = 0.0
		phase_attacks_triggered = 0
		phase_nodes_spawned = false
		qi_nodes.clear()
		_attack_timer = 1.65
		ev["phase_started"] = current_phase


func _step_victory_transform(dt: float, held_map: Dictionary, ev: Dictionary) -> void:
	mode_age += dt
	for rig: PodRig in pods:
		rig.step_frozen(dt, held_map)
	if mode_age < 1.6 and _rng.randf() < 0.45:
		var jitter: Vector2 = Vector2(_rng.randf_range(-160.0, 160.0), _rng.randf_range(-110.0, 110.0))
		_spawn_sparks(ArenaBossRules.BOSS_POS + jitter, GOLD if _rng.randf() < 0.5 else JADE, 4)
	if mode_age >= ArenaBossRules.VICTORY_TRANSFORM_SEC:
		ev["victory_done"] = true


func _step_defeat(dt: float, held_map: Dictionary, ev: Dictionary) -> void:
	mode_age += dt
	for rig: PodRig in pods:
		rig.step_frozen(dt, held_map)
	if mode_age >= ArenaBossRules.DEFEAT_ANIM_SEC:
		ev["defeat_done"] = true


# ---------------------------------------------------------------------------
# Combat Helpers
# ---------------------------------------------------------------------------

func _spawn_phase_qi_nodes(phase: int) -> void:
	qi_nodes.clear()
	var specs: Array[Dictionary] = ArenaBossRules.build_phase_qi_nodes(maxi(1, pods.size()), phase, _rng)
	for spec: Dictionary in specs:
		var node: QiNodeState = QiNodeState.new()
		node.id = _next_entity_id
		_next_entity_id += 1
		node.spec = spec
		node.max_hp = int(spec["max_hp"])
		node.hp = node.max_hp
		node.can_heal = bool(spec["can_heal"])
		node.pos = ArenaBossRules.evaluate_qi_node_pos(spec, _elapsed)
		qi_nodes.append(node)


func _step_qi_nodes(dt: float) -> void:
	for q: QiNodeState in qi_nodes:
		q.age += dt
		q.hit_flash = maxf(0.0, q.hit_flash - dt)
		q.pos = ArenaBossRules.evaluate_qi_node_pos(q.spec, _elapsed)
		if q.can_heal and q.hp < q.max_hp:
			q.heal_timer += dt
			if q.heal_timer >= ArenaBossRules.QI_NODE_HEAL_SEC:
				q.hp = q.max_hp
				q.heal_timer = 0.0
				_spawn_sparks(q.pos, QI_CYAN, 10)
		else:
			q.heal_timer = 0.0


func _trigger_next_boss_attack() -> void:
	phase_attacks_triggered += 1
	var atk: Dictionary = ArenaBossRules.pick_boss_attack(current_phase, maxi(1, pods.size()), _last_attack_kind, _rng)
	_last_attack_kind = int(atk["kind"])
	_boss_attack_pose_timer = 1.05

	var rows: Array = atk["rows"] as Array
	var cols: Array = atk["cols"] as Array
	var m_count: int = int(atk["minion_count"])

	for r_var: Variant in rows:
		var hz: GridHazard = GridHazard.new()
		hz.is_row = true
		hz.index = int(r_var)
		hazards.append(hz)

	for c_var: Variant in cols:
		var hz: GridHazard = GridHazard.new()
		hz.is_row = false
		hz.index = int(c_var)
		hazards.append(hz)

	if m_count > 0:
		var anchors: Array[Vector2] = ArenaBossRules.get_minion_spawn_anchors()
		var used: Array[int] = []
		for _i: int in range(m_count):
			var idx: int = _rng.randi_range(0, anchors.size() - 1)
			var tries: int = 0
			while used.has(idx) and tries < 10:
				idx = _rng.randi_range(0, anchors.size() - 1)
				tries += 1
			used.append(idx)
			var mp: MinionPortal = MinionPortal.new()
			mp.id = _next_entity_id
			_next_entity_id += 1
			mp.pos = anchors[idx]
			minion_portals.append(mp)


func _spawn_golden_lotus() -> void:
	var anchors: Array[Vector2] = ArenaBossRules.get_lotus_spawn_anchors()
	var chosen: Vector2 = anchors[_rng.randi_range(0, anchors.size() - 1)]
	var lot: LotusState = LotusState.new()
	lot.id = _next_entity_id
	_next_entity_id += 1
	lot.pos = chosen
	lot.age = 0.0
	lot.lifetime = ArenaBossRules.LOTUS_LIFETIME_SEC
	active_lotus = lot
	_spawn_sparks(chosen, GOLD, 16)


func _damage_pod(rig: PodRig, ev: Dictionary) -> void:
	var res: Dictionary = rig.take_damage(1, ArenaBossRules.POD_INVULN_SEC)
	if not bool(res["damaged"]):
		return
	ev["pod_damaged"] = true
	_shake_timer = maxf(_shake_timer, 0.25)
	_spawn_sparks(rig.position + Vector2(0.0, -52.0), CORAL, 14)
	if bool(res["became_ghost"]):
		ev["pod_became_ghost"] = true
		if not ghost_order.has(rig.pod_id):
			ghost_order.append(rig.pod_id)
		_spawn_sparks(rig.position + Vector2(0.0, -64.0), QI_CYAN, 18)


func _revive_oldest_ghost_pod(rescuer_pod_id: int, ev: Dictionary) -> void:
	while not ghost_order.is_empty():
		var target_id: int = int(ghost_order.pop_front())
		var rig: PodRig = pods_by_id.get(target_id, null) as PodRig
		if rig != null and rig.is_ghost:
			rig.revive_from_ghost(1, ArenaBossRules.POD_REVIVE_INVULN_SEC)
			_spawn_sparks(rig.position + Vector2(0.0, -60.0), GOLD, 22)
			if pod_stats.has(rescuer_pod_id):
				var st: Dictionary = pod_stats[rescuer_pod_id] as Dictionary
				st["revives"] = int(st.get("revives", 0)) + 1
			ev["pod_revived"] = true
			return


func _find_closest_living_pod(from_pos: Vector2) -> PodRig:
	var best: PodRig = null
	var best_d2: float = INF
	for rig: PodRig in pods:
		if rig.is_ghost:
			continue
		var d2: float = from_pos.distance_squared_to(rig.position + Vector2(0.0, -48.0))
		if d2 < best_d2:
			best_d2 = d2
			best = rig
	return best


func _step_projectiles(dt: float, record_stats: bool, ev: Dictionary = {}) -> void:
	for i: int in range(projectiles.size() - 1, -1, -1):
		var proj: SwordProjectile = projectiles[i]
		proj.prev_pos = proj.pos
		proj.pos += proj.dir * PodPlatformerRules.SWORD_SPEED * dt
		proj.age += dt
		proj.trail.append(proj.pos)
		if proj.trail.size() > 7:
			proj.trail.pop_front()

		var consumed: bool = false

		# Platform collision (matching Stage 6 & 7)
		for plat: Rect2 in platforms:
			if PodPlatformerRules.segment_intersects_rect(proj.prev_pos, proj.pos, plat, PodPlatformerRules.SWORD_PLATFORM_HIT_RADIUS):
				_spawn_sparks(proj.pos, proj.color, 6)
				consumed = true
				break

		# 1. Golden Revival Lotus hit (Phase 2 & 3)
		if not consumed and active_lotus != null:
			if PodPlatformerRules.segment_intersects_circle(proj.prev_pos, proj.pos, active_lotus.pos, ArenaBossRules.LOTUS_RADIUS + PodPlatformerRules.SWORD_HIT_RADIUS):
				_spawn_sparks(active_lotus.pos, GOLD, 22)
				active_lotus = null
				lotus_cooldown_timer = 0.0
				if record_stats:
					_revive_oldest_ghost_pod(proj.owner_pod_id, ev)
				consumed = true

		# 2. Moving Qi Nodes hit (1-hit -> 2-hit armored -> healing 2-hit armored)
		if not consumed:
			for qi_idx: int in range(qi_nodes.size() - 1, -1, -1):
				var q: QiNodeState = qi_nodes[qi_idx]
				if PodPlatformerRules.segment_intersects_circle(proj.prev_pos, proj.pos, q.pos, ArenaBossRules.QI_NODE_RADIUS + PodPlatformerRules.SWORD_HIT_RADIUS):
					q.hp -= 1
					q.hit_flash = 0.22
					q.heal_timer = 0.0
					if record_stats and pod_stats.has(proj.owner_pod_id):
						var st: Dictionary = pod_stats[proj.owner_pod_id] as Dictionary
						st["node_hits"] = int(st.get("node_hits", 0)) + 1
					ev["node_hit"] = true
					if q.hp <= 0:
						_spawn_burst(q.pos, TEX_QI_NODE_BREAK, 108.0)
						_spawn_sparks(q.pos, GOLD, 16)
						_boss_hit_flash = 0.28
						qi_nodes.remove_at(qi_idx)
						ev["node_broken"] = true
					else:
						_spawn_sparks(q.pos, QI_CYAN, 10)
					consumed = true
					break

		# 3. Homing Minion hit (friendly pass-through on pods, no bonus boss damage)
		if not consumed:
			for m_idx: int in range(minions.size() - 1, -1, -1):
				var m: MinionState = minions[m_idx]
				if PodPlatformerRules.segment_intersects_circle(proj.prev_pos, proj.pos, m.pos, m.radius + PodPlatformerRules.SWORD_HIT_RADIUS):
					_spawn_burst(m.pos, TEX_ENEMY_DEFEAT, 88.0)
					_spawn_sparks(m.pos, PURPLE_GLOW, 12)
					if record_stats and pod_stats.has(proj.owner_pod_id):
						var st: Dictionary = pod_stats[proj.owner_pod_id] as Dictionary
						st["minion_kills"] = int(st.get("minion_kills", 0)) + 1
					ev["minion_killed"] = true
					minions.remove_at(m_idx)
					consumed = true
					break

		# Out-of-bounds / lifetime expiry
		if not consumed:
			if (
				proj.age >= PodPlatformerRules.SWORD_MAX_LIFETIME
				or proj.pos.x < ArenaBossRules.GRID_LEFT_X - 40.0
				or proj.pos.x > ArenaBossRules.GRID_RIGHT_X + 40.0
				or proj.pos.y < PodPlatformerRules.HUD_TOP_HEIGHT - 40.0
				or proj.pos.y > PodPlatformerRules.GROUND_Y + 20.0
			):
				consumed = true

		if consumed:
			projectiles.remove_at(i)


func _get_aimable_positions() -> Array[Vector2]:
	var pts: Array[Vector2] = []
	if active_lotus != null:
		pts.append(active_lotus.pos)
	for q: QiNodeState in qi_nodes:
		pts.append(q.pos)
	for m: MinionState in minions:
		pts.append(m.pos)
	return pts


func _get_current_pill_pos() -> Vector2:
	if mode == StageMode.PILL_REJECT_ROAR:
		var u: float = clampf(mode_age / 0.85, 0.0, 1.0)
		var base: Vector2 = ArenaBossRules.PILL_START_POS.lerp(ArenaBossRules.BOSS_MOUTH_POS, pill_cap)
		return base + Vector2(sin(u * PI) * 260.0, u * 340.0)
	return ArenaBossRules.PILL_START_POS.lerp(ArenaBossRules.BOSS_MOUTH_POS, clampf(pill_progress, 0.0, 1.0))


func _reset_pods_to_start() -> void:
	for i: int in range(pods.size()):
		var rig: PodRig = pods[i]
		var sp: Vector2 = _spawn_positions[i % _spawn_positions.size()]
		var face: int = 1 if sp.x <= ArenaBossRules.BOSS_POS.x else -1
		rig.configure_hearts(ArenaBossRules.POD_MAX_HEARTS)
		rig.reset_state(sp, face)


func _on_pod_sword_fired(pod: PodRig, origin_pos: Vector2, direction: Vector2, shooter_pid: int) -> void:
	if mode != StageMode.COMBAT:
		return
	var proj: SwordProjectile = SwordProjectile.new()
	proj.owner_pod_id = pod.pod_id
	proj.shooter_pid = shooter_pid
	proj.pos = origin_pos
	proj.prev_pos = origin_pos
	proj.dir = direction.normalized()
	proj.color = pod.pod_accent
	proj.trail.append(origin_pos)
	projectiles.append(proj)
	if shooter_pid >= 0:
		Sfx.play_note(shooter_pid)


func _on_pod_jumped(_pod: PodRig, jumper_pid: int) -> void:
	if jumper_pid >= 0:
		Sfx.play_degree(2, 4, 0.04)


func _on_empty_shoot_clicked(_pod: PodRig, _shooter_pid: int) -> void:
	Sfx.play_degree(0, 3, 0.04)


func _on_ghost_note_pressed(_pod: PodRig, _seat_idx: int, pid: int) -> void:
	if pid >= 0:
		_pending_ghost_notes.append(pid)


func _spawn_music_note_projectile(from_pos: Vector2, to_pos: Vector2, color: Color) -> void:
	var np: NoteProjectile = NoteProjectile.new()
	np.start_pos = from_pos
	np.end_pos = to_pos
	var mid: Vector2 = (from_pos + to_pos) * 0.5
	np.ctrl_pos = mid + Vector2(_rng.randf_range(-90.0, 90.0), _rng.randf_range(-110.0, -40.0))
	np.symbol = NOTE_SYMBOLS[_rng.randi_range(0, NOTE_SYMBOLS.size() - 1)]
	np.color = color
	_note_projs.append(np)


func _spawn_burst(pos: Vector2, tex: Texture2D, sz: float) -> void:
	var b: BurstFx = BurstFx.new()
	b.pos = pos
	b.tex = tex
	b.size = sz
	_bursts.append(b)


func _spawn_sparks(pos: Vector2, color: Color, count: int) -> void:
	for _i: int in range(count):
		var sp: SparkParticle = SparkParticle.new()
		sp.pos = pos
		var ang: float = _rng.randf_range(0.0, TAU)
		var spd: float = _rng.randf_range(90.0, 320.0)
		sp.vel = Vector2(cos(ang), sin(ang)) * spd
		sp.color = color
		sp.size = _rng.randf_range(4.0, 9.0)
		sp.lifetime = _rng.randf_range(0.28, 0.52)
		_sparks.append(sp)


func _step_fx(dt: float) -> void:
	for i: int in range(_note_projs.size() - 1, -1, -1):
		var np: NoteProjectile = _note_projs[i]
		np.age += dt
		if np.age >= np.duration:
			_spawn_sparks(np.end_pos, np.color, 3)
			_note_projs.remove_at(i)

	for i: int in range(_bursts.size() - 1, -1, -1):
		_bursts[i].age += dt
		if _bursts[i].age >= _bursts[i].lifetime:
			_bursts.remove_at(i)

	for i: int in range(_sparks.size() - 1, -1, -1):
		var sp: SparkParticle = _sparks[i]
		sp.age += dt
		sp.pos += sp.vel * dt
		sp.vel *= pow(0.18, dt)
		if sp.age >= sp.lifetime:
			_sparks.remove_at(i)


# ---------------------------------------------------------------------------
# Rendering
# ---------------------------------------------------------------------------

func _build_layers() -> void:
	for child: Node in get_children():
		child.queue_free()

	_bg_canvas = LayerCanvas.new()
	_bg_canvas.name = "BossBgLayer"
	_bg_canvas.draw_cb = _draw_background
	add_child(_bg_canvas)

	_pods_root = Node2D.new()
	_pods_root.name = "PodsRoot"
	add_child(_pods_root)

	_fx_canvas = LayerCanvas.new()
	_fx_canvas.name = "BossFxLayer"
	_fx_canvas.draw_cb = _draw_foreground
	add_child(_fx_canvas)


func _redraw_all() -> void:
	var shake_off: Vector2 = Vector2.ZERO
	if _shake_timer > 0.0:
		var amp: float = 10.0 * clampf(_shake_timer / 0.5, 0.2, 1.0)
		shake_off = Vector2(sin(_elapsed * 64.0) * amp, cos(_elapsed * 52.0) * amp * 0.7)
	position = shake_off
	if _bg_canvas != null:
		_bg_canvas.queue_redraw()
	if _fx_canvas != null:
		_fx_canvas.queue_redraw()


func _draw_background(canvas: Node2D) -> void:
	var w: float = PodPlatformerRules.ARENA_SIZE.x
	var h: float = PodPlatformerRules.ARENA_SIZE.y
	if TEX_ARENA_BG != null:
		canvas.draw_texture_rect(TEX_ARENA_BG, Rect2(0.0, 0.0, w, h), false, Color.WHITE)

	# 1. Giant Boss (or Peaceful Giant Player Character during Victory!)
	_draw_boss_body(canvas)

	# 2. 3x3 Grid Telegraph highlights (under platforms & pods so footing stays crystal clear)
	for hz: GridHazard in hazards:
		if not hz.is_active():
			_draw_hazard_telegraph(canvas, hz)

	# 3. Ground floor inside [GRID_LEFT_X..GRID_RIGHT_X] & the 6 elevated 3x3 grid platforms
	if TEX_GROUND != null:
		canvas.draw_texture_rect(
			TEX_GROUND,
			Rect2(ArenaBossRules.GRID_LEFT_X, ArenaBossRules.GRID_BOTTOM_Y, ArenaBossRules.GRID_RIGHT_X - ArenaBossRules.GRID_LEFT_X, h - ArenaBossRules.GRID_BOTTOM_Y),
			false,
			Color.WHITE,
		)
	if TEX_PLATFORM != null:
		for plat: Rect2 in platforms:
			canvas.draw_texture_rect(TEX_PLATFORM, plat, false, Color.WHITE)


func _draw_boss_body(canvas: Node2D) -> void:
	var bob: float = sin(_elapsed * 2.4) * 10.0
	var bpos: Vector2 = ArenaBossRules.BOSS_POS + Vector2(0.0, bob)

	if mode == StageMode.VICTORY_TRANSFORM:
		var u: float = clampf(mode_age / 1.45, 0.0, 1.0)
		if u < 1.0:
			# Monster glowing golden and fizzling out
			var fade: float = 1.0 - u
			var shrink: float = lerpf(1.0, 0.65, u)
			var bw: float = 540.0 * shrink
			var bh: float = 354.0 * shrink
			var mod: Color = Color(1.0 + u * 0.8, 0.95 + u * 0.6, 0.70 + u * 0.8, fade)
			if TEX_BOSS_STUNNED != null:
				canvas.draw_texture_rect(TEX_BOSS_STUNNED, Rect2(bpos.x - bw * 0.5, bpos.y - bh * 0.5, bw, bh), false, mod)
			canvas.draw_circle(bpos, 180.0 * sin(u * PI), Color(1.0, 0.95, 0.68, 0.55 * sin(u * PI)))
		if u > 0.45:
			# Peaceful giant player character emerging & happily dancing!
			var pu: float = clampf((u - 0.45) / 0.55, 0.0, 1.0)
			var dance_bob: float = absf(sin(_elapsed * 5.2)) * 18.0
			var psz: float = 360.0 * (0.55 + 0.45 * pu)
			var ppos: Vector2 = ArenaBossRules.BOSS_POS + Vector2(0.0, -dance_bob)
			if TEX_BOSS_PEACEFUL != null:
				canvas.draw_texture_rect(TEX_BOSS_PEACEFUL, Rect2(ppos.x - psz * 0.5, ppos.y - psz * 0.5, psz, psz), false, Color(1.0, 1.0, 1.0, pu))
		return

	var btex: Texture2D = TEX_BOSS_IDLE
	if mode == StageMode.PILL_CLASH:
		btex = TEX_BOSS_STUNNED
	elif mode == StageMode.PILL_REJECT_ROAR or mode == StageMode.DEFEAT:
		btex = TEX_BOSS_ROAR
	elif _boss_attack_pose_timer > 0.0:
		btex = TEX_BOSS_ATTACK

	var bw: float = 500.0
	var bh: float = 328.0
	var bmod: Color = Color(1.35, 1.15, 1.35, 1.0) if _boss_hit_flash > 0.0 else Color.WHITE
	if btex != null:
		canvas.draw_texture_rect(btex, Rect2(bpos.x - bw * 0.5, bpos.y - bh * 0.5, bw, bh), false, bmod)


func _draw_hazard_telegraph(canvas: Node2D, hz: GridHazard) -> void:
	var rect: Rect2 = ArenaBossRules.get_row_rect(hz.index) if hz.is_row else ArenaBossRules.get_col_rect(hz.index)
	var frac: float = clampf(hz.age / maxf(0.1, hz.telegraph_sec), 0.0, 1.0)
	var pulse: float = 0.55 + 0.45 * sin(_elapsed * (12.0 + frac * 18.0))

	# Pulsing danger highlight fill
	canvas.draw_rect(rect, Color(0.88, 0.20, 0.44, 0.16 + 0.20 * frac * pulse), true)
	# Crisp border
	canvas.draw_rect(rect, Color(1.0, 0.42, 0.56, 0.72 + 0.28 * pulse), false, 4.0)

	# Countdown sweep fill growing toward 1.5s detonation
	if hz.is_row:
		var fill_h: float = rect.size.y * frac
		canvas.draw_rect(
			Rect2(rect.position.x, rect.position.y + (rect.size.y - fill_h) * 0.5, rect.size.x, fill_h),
			Color(0.82, 0.34, 0.96, 0.14 + 0.16 * frac),
			true,
		)
		var label_y: float = rect.position.y + rect.size.y * 0.5 + 12.0
		canvas.draw_string(FONT_BOLD, Vector2(rect.position.x + 18.0, label_y), ">>> QI WAVE >>>", HORIZONTAL_ALIGNMENT_LEFT, 260.0, 22, Color(1.0, 0.86, 0.92, 0.92))
		canvas.draw_string(FONT_BOLD, Vector2(rect.end.x - 278.0, label_y), "<<< QI WAVE <<<", HORIZONTAL_ALIGNMENT_RIGHT, 260.0, 22, Color(1.0, 0.86, 0.92, 0.92))
	else:
		var fill_w: float = rect.size.x * frac
		canvas.draw_rect(
			Rect2(rect.position.x + (rect.size.x - fill_w) * 0.5, rect.position.y, fill_w, rect.size.y),
			Color(0.82, 0.34, 0.96, 0.14 + 0.16 * frac),
			true,
		)
		canvas.draw_string(FONT_BOLD, Vector2(rect.position.x, rect.position.y + 34.0), "▼ QI WAVE ▼", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 22, Color(1.0, 0.86, 0.92, 0.92))


func _draw_foreground(canvas: Node2D) -> void:
	# 1. Active surging Row / Column Qi Waves
	for hz: GridHazard in hazards:
		if hz.is_active():
			_draw_hazard_wave(canvas, hz)

	# 2. Moving Qi Nodes
	for q: QiNodeState in qi_nodes:
		_draw_qi_node(canvas, q)

	# 3. Rare Golden Revival Lotus (with 5-second countdown ring!)
	if active_lotus != null:
		_draw_golden_lotus(canvas, active_lotus)

	# 4. Minion Spawn Portals & Homing Minions
	for mp: MinionPortal in minion_portals:
		var u: float = clampf(mp.age / ArenaBossRules.MINION_PORTAL_SEC, 0.0, 1.0)
		var ptex: Texture2D = TEX_PORTAL_01 if u < 0.35 else (TEX_PORTAL_02 if u < 0.72 else TEX_PORTAL_03)
		var psz: float = lerpf(48.0, 96.0, u)
		if ptex != null:
			canvas.draw_texture_rect(ptex, Rect2(mp.pos.x - psz * 0.5, mp.pos.y - psz * 0.5, psz, psz), false, Color.WHITE)

	for m: MinionState in minions:
		var mtex: Texture2D = TEX_MINION_01 if int(floor(m.age * 7.0)) % 2 == 0 else TEX_MINION_02
		var msz: float = 72.0
		if mtex != null:
			canvas.draw_texture_rect(mtex, Rect2(m.pos.x - msz * 0.5, m.pos.y - msz * 0.5, msz, msz), false, Color.WHITE)

	# 5. Sword Projectiles
	for proj: SwordProjectile in projectiles:
		for ti: int in range(1, proj.trail.size()):
			var a: float = float(ti) / float(proj.trail.size())
			canvas.draw_line(proj.trail[ti - 1], proj.trail[ti], Color(proj.color.r, proj.color.g, proj.color.b, a * 0.60), 7.0 * a, true)
		var stex: Texture2D = TEX_SWORD_SHOOT_01 if proj.age < 0.08 else TEX_SWORD_SHOOT_02
		var sw_w: float = 76.0
		var sw_h: float = sw_w * (96.0 / 256.0)
		var flip_y: float = -1.0 if proj.dir.x < 0.0 else 1.0
		canvas.draw_set_transform(proj.pos, proj.dir.angle(), Vector2(1.0, flip_y))
		if stex != null:
			canvas.draw_texture_rect(stex, Rect2(-sw_w * 0.5, -sw_h * 0.5, sw_w, sw_h), false, Color.WHITE)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 6. Purifying Pill Clash UI + Flying Music Note Projectiles!
	if mode == StageMode.PILL_CLASH or mode == StageMode.PILL_REJECT_ROAR:
		_draw_pill_clash_overlay(canvas)

	# 7. Bursts & Sparks
	for b: BurstFx in _bursts:
		var u: float = clampf(b.age / b.lifetime, 0.0, 1.0)
		var sc: float = 0.75 + 0.55 * u
		var sz: float = b.size * sc
		if b.tex != null:
			canvas.draw_texture_rect(b.tex, Rect2(b.pos.x - sz * 0.5, b.pos.y - sz * 0.5, sz, sz), false, Color(1.0, 1.0, 1.0, 1.0 - u))

	for sp: SparkParticle in _sparks:
		var alpha: float = clampf(1.0 - sp.age / sp.lifetime, 0.0, 1.0)
		canvas.draw_circle(sp.pos, sp.size * (0.4 + 0.6 * alpha), Color(sp.color.r, sp.color.g, sp.color.b, alpha))

	# 8. Top HUD Bar
	if not is_ready_practice:
		_draw_top_hud(canvas)


func _draw_hazard_wave(canvas: Node2D, hz: GridHazard) -> void:
	var rect: Rect2 = ArenaBossRules.get_row_rect(hz.index) if hz.is_row else ArenaBossRules.get_col_rect(hz.index)
	var active_elapsed: float = maxf(0.0, hz.age - hz.telegraph_sec)
	var alpha: float
	if active_elapsed <= hz.hitbox_sec:
		# Bright lethal impact flash right when the Qi wave hits
		alpha = 1.0
	else:
		# Clearly dissipating safe fade-out after the brief lethal burst
		var fade_u: float = clampf((active_elapsed - hz.hitbox_sec) / maxf(0.05, hz.active_sec - hz.hitbox_sec), 0.0, 1.0)
		alpha = lerpf(0.75, 0.0, fade_u * fade_u)
	var mod: Color = Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0))
	if hz.is_row and TEX_QI_WAVE_H != null:
		canvas.draw_texture_rect(TEX_QI_WAVE_H, rect, false, mod)
	elif (not hz.is_row) and TEX_QI_WAVE_V != null:
		canvas.draw_texture_rect(TEX_QI_WAVE_V, rect, false, mod)


func _draw_qi_node(canvas: Node2D, q: QiNodeState) -> void:
	var ntex: Texture2D = TEX_QI_NODE
	if q.max_hp >= 2:
		ntex = TEX_QI_NODE_ARMORED if q.hp >= 2 else TEX_QI_NODE_CRACKED
	var sz: float = 84.0 * (1.12 if q.hit_flash > 0.0 else 1.0)
	var mod: Color = Color(1.4, 1.35, 1.15, 1.0) if q.hit_flash > 0.0 else Color.WHITE
	if ntex != null:
		canvas.draw_texture_rect(ntex, Rect2(q.pos.x - sz * 0.5, q.pos.y - sz * 0.5, sz, sz), false, mod)

	# 2-HP armor pips for Phases 2 & 3
	if q.max_hp >= 2:
		for pi: int in range(q.max_hp):
			var px: float = q.pos.x + (float(pi) - 0.5) * 18.0
			var py: float = q.pos.y + 46.0
			var filled: bool = pi < q.hp
			canvas.draw_circle(Vector2(px, py), 6.5, QI_CYAN if filled else Color(0.18, 0.20, 0.26, 0.85))
			canvas.draw_arc(Vector2(px, py), 6.5, 0.0, TAU, 14, INK_DARK, 2.0, true)

	# Phase 3 healing progress arc when cracked (1 HP)
	if q.can_heal and q.hp < q.max_hp:
		var heal_frac: float = clampf(q.heal_timer / ArenaBossRules.QI_NODE_HEAL_SEC, 0.0, 1.0)
		canvas.draw_arc(q.pos, 48.0, -PI * 0.5, -PI * 0.5 + TAU * heal_frac, 28, JADE, 4.5, true)


func _draw_golden_lotus(canvas: Node2D, lot: LotusState) -> void:
	var rem_frac: float = clampf(1.0 - lot.age / lot.lifetime, 0.0, 1.0)
	var blink: float = 0.55 + 0.45 * sin(_elapsed * 18.0) if rem_frac < 0.30 else 1.0
	var pulse: float = 1.0 + 0.07 * sin(_elapsed * 6.5)
	var sz: float = 88.0 * pulse
	canvas.draw_circle(lot.pos, 52.0, Color(GOLD.r, GOLD.g, GOLD.b, 0.24 * blink))
	if TEX_GOLDEN_LOTUS != null:
		canvas.draw_texture_rect(TEX_GOLDEN_LOTUS, Rect2(lot.pos.x - sz * 0.5, lot.pos.y - sz * 0.5, sz, sz), false, Color(1.0, 1.0, 1.0, blink))
	# Crisp 5-second countdown ring
	canvas.draw_arc(lot.pos, 50.0, 0.0, TAU, 28, Color(0.10, 0.12, 0.16, 0.55), 4.0, true)
	canvas.draw_arc(lot.pos, 50.0, -PI * 0.5, -PI * 0.5 + TAU * rem_frac, 28, GOLD, 4.5, true)


func _draw_pill_clash_overlay(canvas: Node2D) -> void:
	var pill_pos: Vector2 = _get_current_pill_pos()
	var psz: float = 112.0 + sin(_elapsed * 14.0) * 6.0

	# Glowing Qi tether between pill and monster mouth
	if mode == StageMode.PILL_CLASH:
		canvas.draw_line(pill_pos, ArenaBossRules.BOSS_MOUTH_POS, Color(GOLD.r, GOLD.g, GOLD.b, 0.42), 14.0, true)

	# Flying player music notes pushing the pill!
	for np: NoteProjectile in _note_projs:
		var u: float = clampf(np.age / np.duration, 0.0, 1.0)
		var q0: Vector2 = np.start_pos.lerp(np.ctrl_pos, u)
		var q1: Vector2 = np.ctrl_pos.lerp(np.end_pos, u)
		var p: Vector2 = q0.lerp(q1, u)
		canvas.draw_circle(p, 16.0, Color(np.color.r, np.color.g, np.color.b, 0.35))
		canvas.draw_string(FONT_BOLD, p + Vector2(-14.0, 10.0), np.symbol, HORIZONTAL_ALIGNMENT_CENTER, 28.0, 30, np.color)

	# Giant Purifying Pill
	if TEX_PURIFYING_PILL != null:
		canvas.draw_texture_rect(TEX_PURIFYING_PILL, Rect2(pill_pos.x - psz * 0.5, pill_pos.y - psz * 0.5, psz, psz), false, Color.WHITE)

	# Crisp progress gauge + mash prompt right beside the pill
	if mode == StageMode.PILL_CLASH:
		var bar_w: float = 440.0
		var bar_h: float = 28.0
		var bx: float = 960.0 - bar_w * 0.5
		var by: float = 414.0
		var bar_rect: Rect2 = Rect2(bx, by, bar_w, bar_h)
		canvas.draw_rect(bar_rect, Color(0.10, 0.10, 0.16, 0.88), true)
		var fill_w: float = (bar_w - 6.0) * clampf(pill_progress, 0.0, 1.0)
		canvas.draw_rect(Rect2(bx + 3.0, by + 3.0, fill_w, bar_h - 6.0), GOLD, true)
		canvas.draw_rect(bar_rect, Color.WHITE, false, 3.0)
		var pct_str: String = "%d%%" % roundi(clampf(pill_progress, 0.0, 1.0) * 100.0)
		canvas.draw_string(FONT_BOLD, Vector2(bx, by + 22.0), "MASH TO FEED PILL!  %s" % pct_str, HORIZONTAL_ALIGNMENT_CENTER, bar_w, 20, INK_DARK if pill_progress > 0.45 else Color.WHITE)


func _draw_top_hud(canvas: Node2D) -> void:
	var w: float = PodPlatformerRules.ARENA_SIZE.x
	var h: float = PodPlatformerRules.HUD_TOP_HEIGHT
	canvas.draw_rect(Rect2(0.0, 0.0, w, h), Color(0.09, 0.08, 0.14, 0.92), true)
	canvas.draw_line(Vector2(0.0, h), Vector2(w, h), GOLD, 3.0)

	# Left: Phase & Qi Node mechanic tag
	var phase_sub: String = "DRIFTING QI" if current_phase == 1 else ("2-HIT ARMORED QI" if current_phase == 2 else "HEALING ARMORED QI")
	canvas.draw_string(FONT_BOLD, Vector2(28.0, 34.0), "PHASE %d / %d" % [current_phase, ArenaBossRules.MAX_PHASES], HORIZONTAL_ALIGNMENT_LEFT, 240.0, 26, GOLD)
	canvas.draw_string(FONT_BOLD, Vector2(28.0, 60.0), phase_sub, HORIZONTAL_ALIGNMENT_LEFT, 320.0, 18, QI_CYAN)

	# Center: Remaining Qi Nodes (or opening attack survival counter) + 3 Purifying Pill attempt pips
	var nodes_txt: String
	if mode == StageMode.PILL_CLASH:
		nodes_txt = "PILL CLASH!"
	elif mode == StageMode.VICTORY_TRANSFORM:
		nodes_txt = "PURIFIED!"
	elif not phase_nodes_spawned:
		var shown_atk: int = mini(phase_attacks_triggered, ArenaBossRules.ATTACKS_BEFORE_QI_NODES)
		nodes_txt = "SURVIVE ATTACKS: %d / %d" % [shown_atk, ArenaBossRules.ATTACKS_BEFORE_QI_NODES]
	else:
		nodes_txt = "QI NODES LEFT: %d" % qi_nodes.size()
	canvas.draw_string(FONT_BOLD, Vector2(660.0, 36.0), nodes_txt, HORIZONTAL_ALIGNMENT_CENTER, 600.0, 28, GOLD if mode == StageMode.PILL_CLASH else Color.WHITE)
	for pi: int in range(ArenaBossRules.MAX_PHASES):
		var px: float = 960.0 + (float(pi) - 1.0) * 64.0
		var py: float = 55.0
		var p_num: int = pi + 1
		var col: Color = Color(0.32, 0.30, 0.40, 0.9)
		if p_num < current_phase:
			col = CORAL
		elif p_num == current_phase and mode == StageMode.VICTORY_TRANSFORM:
			col = JADE
		elif p_num == current_phase:
			col = GOLD
		canvas.draw_circle(Vector2(px, py), 10.0, col)
		canvas.draw_arc(Vector2(px, py), 10.0, 0.0, TAU, 16, Color.WHITE, 2.0, true)

	# Right: Living pods count + Golden Lotus indicator in Phases 2 & 3
	var alive_n: int = count_living_pods()
	var total_n: int = pods.size()
	var alive_col: Color = JADE if alive_n > 1 else CORAL
	canvas.draw_string(FONT_BOLD, Vector2(w - 420.0, 34.0), "PODS ALIVE: %d / %d" % [alive_n, total_n], HORIZONTAL_ALIGNMENT_RIGHT, 392.0, 26, alive_col)
	if active_lotus != null:
		canvas.draw_string(FONT_BOLD, Vector2(w - 420.0, 60.0), "GOLDEN LOTUS ACTIVE!", HORIZONTAL_ALIGNMENT_RIGHT, 392.0, 18, GOLD)
	elif ArenaBossRules.can_lotus_spawn_in_phase(current_phase) and not ghost_order.is_empty():
		var rem_cd: int = ceili(maxf(0.0, ArenaBossRules.LOTUS_COOLDOWN_SEC - lotus_cooldown_timer))
		canvas.draw_string(FONT_BOLD, Vector2(w - 420.0, 60.0), "REVIVE LOTUS IN %ds" % rem_cd, HORIZONTAL_ALIGNMENT_RIGHT, 392.0, 18, Color(0.95, 0.88, 0.65, 0.90))
