extends Node
## Manages joined players, slot-to-player identity (random color + pod hat +
## number + scale note position), full-pod tracking, and bot simulation.
##
## Identity rules (game-plan Section 3e):
##   - Join-on-press only: slots that never press are never added.
##   - Within a pod, no two joined players share a color.
##   - Across pods, no two pods share a hat.
##   - Every pod-mate shares their pod's hat.

const MAX_SLOTS: int = 32
const MAX_PODS: int = 8
const SLOTS_PER_POD: int = 4
const HOST_SLOT: int = 32

## 12 strong, TV-readable colors (synced with art/palette.html).
const COLOR_PALETTE: Array[Dictionary] = [
	{"id": "burnt_tangerine", "name": "Burnt Tangerine", "hex": "#ca3c25"},
	{"id": "apricot_orange", "name": "Apricot Orange", "hex": "#ec8b3a"},
	{"id": "buttercup_gold", "name": "Buttercup Gold", "hex": "#f2d044"},
	{"id": "sage_green", "name": "Sage Green", "hex": "#7fb069"},
	{"id": "hunter_green", "name": "Hunter Green", "hex": "#2e6b3a"},
	{"id": "deep_teal", "name": "Deep Teal", "hex": "#259696"},
	{"id": "rich_cerulean", "name": "Rich Cerulean", "hex": "#4d7298"},
	{"id": "royal_violet", "name": "Royal Violet", "hex": "#7a4c9e"},
	{"id": "soft_lilac", "name": "Soft Lilac", "hex": "#c28ee0"},
	{"id": "berry_pink", "name": "Berry Pink", "hex": "#e0628d"},
	{"id": "saddle_brown", "name": "Saddle Brown", "hex": "#8b4f23"},
	{"id": "pale_slate", "name": "Pale Slate", "hex": "#a4a5ae"},
]

## 10 hats (8 pods + 2 spares so the host always has choices).
const HAT_CATALOG: Array[Dictionary] = [
	{"id": "party", "name": "Party Hat"},
	{"id": "grapes", "name": "Grapes"},
	{"id": "tophat", "name": "Top Hat"},
	{"id": "crown", "name": "Crown"},
	{"id": "cap", "name": "Cap"},
	{"id": "beanie", "name": "Beanie"},
	{"id": "cowboy", "name": "Cowboy"},
	{"id": "chef", "name": "Chef"},
	{"id": "wizard", "name": "Wizard"},
	{"id": "bow", "name": "Bow"},
]

const BOT_COUNT_CYCLE: Array[int] = [0, 4, 8, 16, 32]

signal player_joined(pid: int)
signal player_left(pid: int)
signal player_pressed(pid: int)
signal player_released(pid: int)
signal player_identity_changed(pid: int)
signal pod_hat_changed(pod_id: int, hat_id: String)
signal full_pod_changed(pod_id: int, is_full: bool)
signal bots_changed(bot_count: int)
signal party_reset()

## When true, pressing an unjoined slot automatically joins that player.
var allow_join: bool = true

## Optional active minigame bot callback: func(pid: int, delta: float) -> void
var bot_think_callback: Callable = Callable()

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

## pid (0..31, or HOST_SLOT) -> Player
var _players: Dictionary = {}

## pod_id (1..8) -> hat_id (String)
var _pod_hats: Dictionary = {}

## pod_id (1..8) -> pod_join_order (int, 0-based)
var _pod_join_orders: Dictionary = {}

## pod_id (1..8) -> bool (cached full-pod state for change signals)
var _pod_full_state: Dictionary = {}

var _next_join_order: int = 0
var _next_pod_join_order: int = 0

## Bot simulation state: slot -> Dictionary { "timer": float, "held": bool }
var _bot_slots: Dictionary = {}
var _bot_cycle_idx: int = 0

## Host virtual slot hold tracking
var _host_held: bool = false
var _host_press_start_sec: float = 0.0

## Cached hat textures: hat_id -> Texture2D (or null)
var _hat_texture_cache: Dictionary = {}

## Cached cropped hat icon AtlasTextures: source texture instance_id -> Texture2D
static var _cropped_hat_cache: Dictionary = {}


func _ready() -> void:
	_rng.randomize()
	if not ButtonHub.slot_pressed.is_connected(_on_slot_pressed):
		ButtonHub.slot_pressed.connect(_on_slot_pressed)
	if not ButtonHub.slot_released.is_connected(_on_slot_released):
		ButtonHub.slot_released.connect(_on_slot_released)


func _process(delta: float) -> void:
	_update_bots(delta)
	_update_host_player()


## Reseeds the internal RNG (useful for deterministic automated tests).
func set_rng_seed(seed_value: int) -> void:
	_rng.seed = seed_value


# ---------------------------------------------------------------------------
# Joining & Resetting
# ---------------------------------------------------------------------------

## Joins a slot if not already joined. Returns the Player (existing or newly created).
@warning_ignore("integer_division")
func join_slot(slot: int, is_bot: bool = false) -> Player:
	if slot < 0 or slot >= MAX_SLOTS:
		return null
	if _players.has(slot):
		return _players[slot] as Player

	var pod_id: int = (slot / SLOTS_PER_POD) + 1
	var btn_idx: int = posmod(slot, SLOTS_PER_POD)

	# Assign pod hat & pod join order the first time this pod appears.
	if not _pod_hats.has(pod_id):
		_pod_hats[pod_id] = _pick_unused_hat()
		_pod_join_orders[pod_id] = _next_pod_join_order
		_next_pod_join_order += 1
		pod_hat_changed.emit(pod_id, String(_pod_hats[pod_id]))

	var color_entry: Dictionary = _pick_unused_color_for_pod(pod_id)

	var p: Player = Player.new()
	p.pid = slot
	p.slot = slot
	p.pod_id = pod_id
	p.button_index = btn_idx
	p.number = slot + 1
	p.color_id = String(color_entry["id"])
	p.color = Color(String(color_entry["hex"]))
	p.hat_id = String(_pod_hats[pod_id])
	p.join_order = _next_join_order
	p.pod_join_order = int(_pod_join_orders[pod_id])
	p.is_bot = is_bot
	p.is_host = false

	_next_join_order += 1
	_players[slot] = p
	player_joined.emit(slot)
	_refresh_pod_full_state(pod_id)
	return p


func leave_slot(slot: int) -> void:
	if not _players.has(slot):
		return
	var p: Player = _players[slot] as Player
	var pod_id: int = p.pod_id
	_players.erase(slot)
	if _bot_slots.has(slot):
		_bot_slots.erase(slot)
		ButtonHub.set_bot_held(slot, false)
	player_left.emit(slot)
	if pod_id >= 1:
		_refresh_pod_full_state(pod_id)
		_prune_empty_pods()


func reset_party() -> void:
	disable_bots(false)
	_players.clear()
	_pod_hats.clear()
	_pod_join_orders.clear()
	_pod_full_state.clear()
	_next_join_order = 0
	_next_pod_join_order = 0
	_host_held = false
	party_reset.emit()


# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

func has_player(pid: int) -> bool:
	return _players.has(pid)


func get_player(pid: int) -> Player:
	return _players.get(pid, null) as Player


func get_joined_count() -> int:
	return _players.size()


func get_joined_players() -> Array[Player]:
	var out: Array[Player] = []
	var pids: Array = _players.keys()
	pids.sort()
	for pid_var: Variant in pids:
		out.append(_players[int(pid_var)] as Player)
	return out


func get_joined_pids() -> Array[int]:
	var out: Array[int] = []
	var pids: Array = _players.keys()
	pids.sort()
	for pid_var: Variant in pids:
		out.append(int(pid_var))
	return out


func get_pod_hat(pod_id: int) -> String:
	return String(_pod_hats.get(pod_id, ""))


func get_pod_players(pod_id: int) -> Array[Player]:
	var out: Array[Player] = []
	if pod_id < 1 or pod_id > MAX_PODS:
		return out
	var base_slot: int = (pod_id - 1) * SLOTS_PER_POD
	for bit: int in range(SLOTS_PER_POD):
		var slot: int = base_slot + bit
		if _players.has(slot):
			out.append(_players[slot] as Player)
	return out


func get_pod_joined_count(pod_id: int) -> int:
	return get_pod_players(pod_id).size()


func is_pod_full(pod_id: int) -> bool:
	return get_pod_joined_count(pod_id) == SLOTS_PER_POD


func get_active_pods() -> Array[int]:
	var out: Array[int] = []
	for pod_id: int in range(1, MAX_PODS + 1):
		if get_pod_joined_count(pod_id) > 0:
			out.append(pod_id)
	return out


func get_full_pods() -> Array[int]:
	var out: Array[int] = []
	for pod_id: int in range(1, MAX_PODS + 1):
		if is_pod_full(pod_id):
			out.append(pod_id)
	return out


func get_full_pod_players() -> Array[Player]:
	var out: Array[Player] = []
	for pod_id: int in get_full_pods():
		for p: Player in get_pod_players(pod_id):
			out.append(p)
	return out


# ---------------------------------------------------------------------------
# Input State (used by mini-games)
# ---------------------------------------------------------------------------

func is_held(pid: int) -> bool:
	if pid == HOST_SLOT:
		return _host_held
	if not _players.has(pid):
		return false
	return ButtonHub.is_held(pid)


func held_time(pid: int) -> float:
	if pid == HOST_SLOT:
		if not _host_held:
			return 0.0
		return maxf(0.0, _now_sec() - _host_press_start_sec)
	if not _players.has(pid):
		return 0.0
	return ButtonHub.held_time(pid)


# ---------------------------------------------------------------------------
# Identity Editing & Swaps (keeps 3e invariants intact for G4 Join Screen)
# ---------------------------------------------------------------------------

## Sets a player's color; if a pod-mate already has color_id, swaps their colors.
## Returns the swapped pod-mate's pid, or -1 if no swap occurred.
func set_player_color(pid: int, color_id: String) -> int:
	if not _players.has(pid):
		return -1
	var entry: Dictionary = get_color_entry(color_id)
	if entry.is_empty():
		return -1

	var target: Player = _players[pid] as Player
	if target.color_id == color_id:
		return -1

	var old_color_id: String = target.color_id
	var old_color: Color = target.color
	var swapped_pid: int = -1

	for mate: Player in get_pod_players(target.pod_id):
		if mate.pid != pid and mate.color_id == color_id:
			mate.color_id = old_color_id
			mate.color = old_color
			swapped_pid = mate.pid
			break

	target.color_id = String(entry["id"])
	target.color = Color(String(entry["hex"]))
	player_identity_changed.emit(pid)
	if swapped_pid >= 0:
		player_identity_changed.emit(swapped_pid)
	return swapped_pid


## Sets a pod's hat (updating all joined players in that pod). If another pod
## already wears hat_id, swaps the two pods' hats. Returns the swapped pod_id or -1.
func set_pod_hat(pod_id: int, hat_id: String) -> int:
	if pod_id < 1 or pod_id > MAX_PODS:
		return -1
	if get_hat_entry(hat_id).is_empty():
		return -1

	var old_hat_id: String = String(_pod_hats.get(pod_id, ""))
	if old_hat_id == hat_id:
		return -1

	var swapped_pod: int = -1
	for other_pod_var: Variant in _pod_hats.keys():
		var other_pod: int = int(other_pod_var)
		if other_pod != pod_id and String(_pod_hats[other_pod]) == hat_id:
			swapped_pod = other_pod
			break

	_pod_hats[pod_id] = hat_id
	for p: Player in get_pod_players(pod_id):
		p.hat_id = hat_id
		player_identity_changed.emit(p.pid)
	pod_hat_changed.emit(pod_id, hat_id)

	if swapped_pod >= 1:
		var replacement_hat: String = old_hat_id if old_hat_id != "" else _pick_unused_hat()
		_pod_hats[swapped_pod] = replacement_hat
		for p: Player in get_pod_players(swapped_pod):
			p.hat_id = replacement_hat
			player_identity_changed.emit(p.pid)
		pod_hat_changed.emit(swapped_pod, replacement_hat)

	return swapped_pod


## Re-rolls colors for all joined players while keeping pod-mates distinct.
func shuffle_all_colors() -> void:
	for pod_id: int in get_active_pods():
		var mates: Array[Player] = get_pod_players(pod_id)
		var pool: Array[Dictionary] = COLOR_PALETTE.duplicate()
		_shuffle_array(pool)
		for i: int in range(mates.size()):
			var entry: Dictionary = pool[i % pool.size()]
			mates[i].color_id = String(entry["id"])
			mates[i].color = Color(String(entry["hex"]))
			player_identity_changed.emit(mates[i].pid)


## Re-rolls hats for all active pods while keeping every pod unique.
func shuffle_all_hats() -> void:
	var active_pods: Array[int] = get_active_pods()
	var pool: Array[Dictionary] = HAT_CATALOG.duplicate()
	_shuffle_array(pool)
	for i: int in range(active_pods.size()):
		var pod_id: int = active_pods[i]
		var hat_id: String = String(pool[i % pool.size()]["id"])
		_pod_hats[pod_id] = hat_id
		for p: Player in get_pod_players(pod_id):
			p.hat_id = hat_id
			player_identity_changed.emit(p.pid)
		pod_hat_changed.emit(pod_id, hat_id)


## Verifies 3e invariants across all currently joined players & pods.
## Returns an empty Array if valid, or an Array of error strings if violated.
func validate_identity_invariants() -> Array[String]:
	var errors: Array[String] = []
	var seen_hats: Dictionary = {}

	for pod_id: int in get_active_pods():
		var hat_id: String = get_pod_hat(pod_id)
		if hat_id == "":
			errors.append("Pod %d has no hat assigned" % pod_id)
		elif seen_hats.has(hat_id):
			errors.append("Pods %d and %d share hat '%s'" % [int(seen_hats[hat_id]), pod_id, hat_id])
		else:
			seen_hats[hat_id] = pod_id

		var seen_colors: Dictionary = {}
		for p: Player in get_pod_players(pod_id):
			if p.hat_id != hat_id:
				errors.append("Player %d hat '%s' != pod %d hat '%s'" % [p.pid, p.hat_id, pod_id, hat_id])
			if p.color_id == "":
				errors.append("Player %d has no color assigned" % p.pid)
			elif seen_colors.has(p.color_id):
				errors.append("Pod %d players %d and %d share color '%s'" % [pod_id, int(seen_colors[p.color_id]), p.pid, p.color_id])
			else:
				seen_colors[p.color_id] = p.pid

	return errors


# ---------------------------------------------------------------------------
# Musical Note Positions (PER_PLAYER and PER_POD)
# ---------------------------------------------------------------------------

## Returns Vector2i(degree, octave) for a player in the given scale & note_mode.
@warning_ignore("integer_division")
func get_note_position(pid: int, scale: MusicScale = null, mode: int = -1) -> Vector2i:
	var active_scale: MusicScale = scale if scale != null else Sfx.current_scale
	var active_mode: MusicScale.NoteMode = MusicScale.NoteMode.PER_PLAYER
	if mode == int(MusicScale.NoteMode.PER_PLAYER):
		active_mode = MusicScale.NoteMode.PER_PLAYER
	elif mode == int(MusicScale.NoteMode.PER_POD):
		active_mode = MusicScale.NoteMode.PER_POD
	elif Sfx != null:
		active_mode = Sfx.note_mode
	if pid == HOST_SLOT:
		return Vector2i(0, 6)
	if not _players.has(pid):
		return active_scale.position_for_slot(pid, active_mode)

	var p: Player = _players[pid] as Player
	var length: int = maxi(1, active_scale.steps.size())
	if active_mode == MusicScale.NoteMode.PER_POD:
		var degree: int = posmod(p.pod_join_order, length)
		var octave: int = MusicScale.OCTAVE_ORDER[posmod(p.button_index, MusicScale.OCTAVE_ORDER.size())]
		return Vector2i(degree, octave)

	var degree_pp: int = posmod(p.join_order, length)
	var oct_idx: int = posmod(p.join_order / length, MusicScale.OCTAVE_ORDER.size())
	return Vector2i(degree_pp, MusicScale.OCTAVE_ORDER[oct_idx])


func get_player_midi(pid: int, scale: MusicScale = null, mode: int = -1) -> int:
	var active_scale: MusicScale = scale if scale != null else Sfx.current_scale
	var pos: Vector2i = get_note_position(pid, active_scale, mode)
	return active_scale.degree_to_midi(pos.x, pos.y)


func get_player_note_name(pid: int, scale: MusicScale = null, mode: int = -1) -> String:
	return MusicScale.midi_to_note_name(get_player_midi(pid, scale, mode))


# ---------------------------------------------------------------------------
# Palette & Hat Catalog Helpers
# ---------------------------------------------------------------------------

static func get_color_entry(color_id: String) -> Dictionary:
	for entry: Dictionary in COLOR_PALETTE:
		if String(entry["id"]) == color_id:
			return entry
	return {}


static func get_hat_entry(hat_id: String) -> Dictionary:
	for entry: Dictionary in HAT_CATALOG:
		if String(entry["id"]) == hat_id:
			return entry
	return {}


static func get_hat_display_name(hat_id: String) -> String:
	var entry: Dictionary = get_hat_entry(hat_id)
	if entry.is_empty():
		return hat_id
	return String(entry["name"])


func get_hat_texture(hat_id: String) -> Texture2D:
	if hat_id == "":
		return null
	if _hat_texture_cache.has(hat_id):
		return _hat_texture_cache[hat_id] as Texture2D
	for ext: String in ["svg", "png"]:
		var path: String = "res://art/hats/hat_%s.%s" % [hat_id, ext]
		if ResourceLoader.exists(path):
			var tex: Texture2D = load(path) as Texture2D
			_hat_texture_cache[hat_id] = tex
			return tex
	_hat_texture_cache[hat_id] = null
	return null


## Returns a margin-cropped AtlasTexture for a hat so UI icons and HUD badges
## stay large and centered for both 256x256 and 512x512 character-template hats.
func get_hat_icon_texture(hat_id: String) -> Texture2D:
	return crop_hat_texture(get_hat_texture(hat_id))


## Crops transparent margins from any hat texture into a cached AtlasTexture.
static func crop_hat_texture(tex: Texture2D, margin: int = 4) -> Texture2D:
	if tex == null:
		return null
	var key: int = tex.get_instance_id()
	if _cropped_hat_cache.has(key):
		return _cropped_hat_cache[key] as Texture2D
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return tex
	var used: Rect2i = img.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return tex
	var x0: int = maxi(0, used.position.x - margin)
	var y0: int = maxi(0, used.position.y - margin)
	var x1: int = mini(img.get_width(), used.end.x + margin)
	var y1: int = mini(img.get_height(), used.end.y + margin)
	var atlas: AtlasTexture = AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = Rect2(float(x0), float(y0), float(x1 - x0), float(y1 - y0))
	_cropped_hat_cache[key] = atlas
	return atlas


## Returns the head anchor in texture pixels:
##   - 256x256 legacy hat canvas: (128, 192)
##   - 512x512 character-template hat canvas: (256, 144)
static func get_hat_head_anchor(tex: Texture2D) -> Vector2:
	if tex == null:
		return Vector2(128.0, 192.0)
	var sz: Vector2 = tex.get_size()
	if sz.y >= 384.0:
		return Vector2(sz.x * 0.5, sz.y * (144.0 / 512.0))
	return Vector2(sz.x * 0.5, sz.y * (192.0 / 256.0))


## Computes a draw_texture_rect Rect2 for wearing a hat on a head (e.g. Lion head),
## scaling 256x256 and 512x512 hats identically so wide/low hats keep exact proportions.
static func get_hat_head_draw_rect(tex: Texture2D, base_256_size: float, anchor_pos: Vector2 = Vector2.ZERO) -> Rect2:
	if tex == null:
		return Rect2(anchor_pos.x - base_256_size * 0.5, anchor_pos.y - base_256_size * 0.75, base_256_size, base_256_size)
	var sz: Vector2 = tex.get_size()
	var s: float = base_256_size / 256.0
	var anchor: Vector2 = get_hat_head_anchor(tex)
	return Rect2(anchor_pos - anchor * s, sz * s)


## Fits `tex` inside `bounds` while preserving aspect ratio (centered).
## Prevents cropped non-square hats (e.g. wide bamboo hats) from stretching in badges.
static func fit_texture_rect(tex: Texture2D, bounds: Rect2) -> Rect2:
	if tex == null:
		return bounds
	var sz: Vector2 = tex.get_size()
	if sz.x <= 0.0 or sz.y <= 0.0 or bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return bounds
	var s: float = minf(bounds.size.x / sz.x, bounds.size.y / sz.y)
	var draw_sz: Vector2 = sz * s
	var pos: Vector2 = bounds.position + (bounds.size - draw_sz) * 0.5
	return Rect2(pos, draw_sz)


# ---------------------------------------------------------------------------
# Bot Mode
# ---------------------------------------------------------------------------

## Enables `count` bots (0..32) by simulating presses on unjoined slots via ButtonHub.
## Slots not assigned a bot and never pressed stay unjoined.
func enable_bots(count: int, clear_existing_bots: bool = true) -> void:
	var clamped: int = clampi(count, 0, MAX_SLOTS)
	if clear_existing_bots:
		disable_bots(true)

	var added: int = 0
	for slot: int in range(MAX_SLOTS):
		if added >= clamped:
			break
		if _players.has(slot):
			continue
		_bot_slots[slot] = {
			"timer": _rng.randf_range(0.15, 0.9),
			"held": false,
		}
		# Trigger a real press -> release through ButtonHub so bots join strictly on press!
		ButtonHub.set_bot_held(slot, true)
		ButtonHub.set_bot_held(slot, false)
		added += 1

	bots_changed.emit(_bot_slots.size())


## Stops all bots. If remove_bot_players is true, removes bot-only players from the roster.
func disable_bots(remove_bot_players: bool = true) -> void:
	var bot_keys: Array = _bot_slots.keys()
	for slot_var: Variant in bot_keys:
		var slot: int = int(slot_var)
		ButtonHub.set_bot_held(slot, false)
		if remove_bot_players and _players.has(slot):
			var p: Player = _players[slot] as Player
			if p.is_bot:
				var pod_id: int = p.pod_id
				_players.erase(slot)
				player_left.emit(slot)
				if pod_id >= 1:
					_refresh_pod_full_state(pod_id)
	_bot_slots.clear()
	_prune_empty_pods()
	bots_changed.emit(0)


func get_bot_count() -> int:
	return _bot_slots.size()


func is_bot(pid: int) -> bool:
	return _bot_slots.has(pid) or (_players.has(pid) and (_players[pid] as Player).is_bot)


## Cycles through 0 -> 4 -> 8 -> 16 -> 32 -> 0 bots (bound to F4 in dev builds).
func cycle_bot_count() -> int:
	_bot_cycle_idx = (_bot_cycle_idx + 1) % BOT_COUNT_CYCLE.size()
	var target: int = BOT_COUNT_CYCLE[_bot_cycle_idx]
	if target == 0:
		disable_bots(true)
	else:
		enable_bots(target, true)
	return get_bot_count()


## Helper for minigames overriding bot_think(pid, delta) to drive a bot's button.
func set_bot_input(pid: int, pressed: bool) -> void:
	if not _bot_slots.has(pid):
		return
	var st: Dictionary = _bot_slots[pid] as Dictionary
	st["held"] = pressed
	ButtonHub.set_bot_held(pid, pressed)


# ---------------------------------------------------------------------------
# Serialization (for G5 crash-safe save/continue)
# ---------------------------------------------------------------------------

func to_save_dict() -> Dictionary:
	var players_arr: Array[Dictionary] = []
	for p: Player in get_joined_players():
		players_arr.append(p.to_dict())
	var pod_hats_str: Dictionary = {}
	for pod_var: Variant in _pod_hats.keys():
		pod_hats_str[str(int(pod_var))] = String(_pod_hats[pod_var])
	var pod_orders_str: Dictionary = {}
	for pod_var: Variant in _pod_join_orders.keys():
		pod_orders_str[str(int(pod_var))] = int(_pod_join_orders[pod_var])
	return {
		"players": players_arr,
		"pod_hats": pod_hats_str,
		"pod_join_orders": pod_orders_str,
		"next_join_order": _next_join_order,
		"next_pod_join_order": _next_pod_join_order,
	}


func from_save_dict(data: Dictionary) -> void:
	reset_party()
	var pod_hats_var: Variant = data.get("pod_hats", {})
	if pod_hats_var is Dictionary:
		for k: Variant in (pod_hats_var as Dictionary).keys():
			_pod_hats[int(String(k))] = String((pod_hats_var as Dictionary)[k])
	var pod_orders_var: Variant = data.get("pod_join_orders", {})
	if pod_orders_var is Dictionary:
		for k: Variant in (pod_orders_var as Dictionary).keys():
			_pod_join_orders[int(String(k))] = int((pod_orders_var as Dictionary)[k])
	_next_join_order = int(data.get("next_join_order", 0))
	_next_pod_join_order = int(data.get("next_pod_join_order", 0))

	var players_var: Variant = data.get("players", [])
	if players_var is Array:
		for item: Variant in (players_var as Array):
			if item is Dictionary:
				var p: Player = Player.from_dict(item as Dictionary)
				if p.pid >= 0 and p.pid < MAX_SLOTS:
					_players[p.pid] = p
					if p.is_bot:
						_bot_slots[p.pid] = {"timer": _rng.randf_range(0.2, 1.0), "held": false}
	for pod_id: int in range(1, MAX_PODS + 1):
		_refresh_pod_full_state(pod_id)


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _on_slot_pressed(slot: int) -> void:
	if not _players.has(slot):
		if not allow_join:
			return
		join_slot(slot, _bot_slots.has(slot))
	player_pressed.emit(slot)


func _on_slot_released(slot: int) -> void:
	if not _players.has(slot):
		return
	player_released.emit(slot)


func _update_bots(delta: float) -> void:
	if _bot_slots.is_empty():
		return
	var has_custom_think: bool = bot_think_callback.is_valid()
	for slot_var: Variant in _bot_slots.keys():
		var slot: int = int(slot_var)
		if has_custom_think:
			bot_think_callback.call(slot, delta)
			continue
		var st: Dictionary = _bot_slots[slot] as Dictionary
		var timer: float = float(st["timer"]) - delta
		if timer <= 0.0:
			var next_held: bool = not bool(st["held"])
			st["held"] = next_held
			st["timer"] = _rng.randf_range(0.10, 0.45) if next_held else _rng.randf_range(0.45, 2.2)
			ButtonHub.set_bot_held(slot, next_held)
		else:
			st["timer"] = timer


func _update_host_player() -> void:
	if not _players.has(HOST_SLOT):
		_host_held = false
		return
	var pressed: bool = Input.is_action_pressed(&"host_confirm")
	if pressed == _host_held:
		return
	_host_held = pressed
	if pressed:
		_host_press_start_sec = _now_sec()
		player_pressed.emit(HOST_SLOT)
	else:
		player_released.emit(HOST_SLOT)


func _pick_unused_color_for_pod(pod_id: int) -> Dictionary:
	var used: Dictionary = {}
	for mate: Player in get_pod_players(pod_id):
		used[mate.color_id] = true
	var available: Array[Dictionary] = []
	for entry: Dictionary in COLOR_PALETTE:
		if not used.has(String(entry["id"])):
			available.append(entry)
	if available.is_empty():
		return COLOR_PALETTE[_rng.randi_range(0, COLOR_PALETTE.size() - 1)]
	return available[_rng.randi_range(0, available.size() - 1)]


func _pick_unused_hat() -> String:
	var used: Dictionary = {}
	for pod_var: Variant in _pod_hats.keys():
		used[String(_pod_hats[pod_var])] = true
	var available: Array[String] = []
	for entry: Dictionary in HAT_CATALOG:
		var hid: String = String(entry["id"])
		if not used.has(hid):
			available.append(hid)
	if available.is_empty():
		return String(HAT_CATALOG[_rng.randi_range(0, HAT_CATALOG.size() - 1)]["id"])
	return available[_rng.randi_range(0, available.size() - 1)]


func _refresh_pod_full_state(pod_id: int) -> void:
	var now_full: bool = is_pod_full(pod_id)
	var was_full: bool = bool(_pod_full_state.get(pod_id, false))
	_pod_full_state[pod_id] = now_full
	if now_full != was_full:
		full_pod_changed.emit(pod_id, now_full)


func _prune_empty_pods() -> void:
	var to_remove: Array[int] = []
	for pod_var: Variant in _pod_hats.keys():
		var pod_id: int = int(pod_var)
		if get_pod_joined_count(pod_id) == 0:
			to_remove.append(pod_id)
	for pod_id: int in to_remove:
		_pod_hats.erase(pod_id)
		_pod_join_orders.erase(pod_id)
		_pod_full_state.erase(pod_id)


func _shuffle_array(arr: Array) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _now_sec() -> float:
	return float(Time.get_ticks_usec()) / 1_000_000.0
