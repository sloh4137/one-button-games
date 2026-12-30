class_name JoinScreen
extends Control
## G4 Join Screen ("character select", game-plan Section 3f).
##
## Players press their buttons to join (pop-in + musical note; repeat press jumps
## and beeps). Pods with 4/4 joined light up with a FULL POD check mark; empty
## pods stay faded. Layout follows hardware (bridge-reported pods + keyboard/bot
## activity, or all 8 pods when testing without the bridge).
##
## The host drives HostCursor with keyboard arrows/Enter/Backspace or a Bluetooth
## gamepad (D-pad/stick + A/B) to recolor players, change pod hats, swap colors
## or hats (in all four pick-up-and-drop directions, via tap-tap or hold-drag),
## shuffle, and Start Party once at least one player has joined.

const CHARACTER_SCENE: PackedScene = preload("res://core/character.tscn")
const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")
const MAX_PODS: int = 8
const DANCE_HOLD_SEC: float = 1.0

const PAPER_BG: Color = Color(0.957, 0.945, 0.918, 1.0)
const CARD_BG: Color = Color(0.992, 0.988, 0.976, 1.0)
const SLOT_EMPTY_BG: Color = Color(0.945, 0.935, 0.910, 1.0)
const SLOT_JOINED_BG: Color = Color(1.0, 0.997, 0.988, 1.0)
const TRAY_BG: Color = Color(0.982, 0.976, 0.960, 1.0)

const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const INK_MUTED: Color = Color(0.42, 0.43, 0.47, 1.0)
const BORDER_SUBTLE: Color = Color(0.76, 0.74, 0.70, 1.0)
const BORDER_ACTIVE: Color = Color(0.28, 0.30, 0.36, 1.0)

const FULL_POD_COLOR: Color = Color("#4c9f50")
const PARTIAL_POD_BG: Color = Color("#e6aa68")
const HOST_ACCENT: Color = Color("#4d7298")
const START_ENABLED_BG: Color = Color("#4c9f50")
const START_DISABLED_BG: Color = Color("#b8b6b0")
const VALID_DROP_BORDER: Color = Color("#4c9f50")
const VALID_DROP_TINT: Color = Color(0.88, 0.97, 0.89, 1.0)
const CARRIED_SOURCE_BORDER: Color = Color("#ca3c25")
const WARN_COLOR: Color = Color("#ca3c25")

const DOT_ONLINE: Color = Color("#4c9f50")
const DOT_OFFLINE: Color = Color("#ca3c25")
const DOT_IDLE: Color = Color("#a4a5ae")

signal party_started()


class SlotWidgets extends RefCounted:
	var slot: int = -1
	var pod_id: int = 0
	var panel: PanelContainer = null
	var style: StyleBoxFlat = null
	var empty_box: VBoxContainer = null
	var joined_root: Control = null
	var char_mount: Control = null
	var char_anchor: Node2D = null
	var character: PartyCharacter = null
	var num_badge: Label = null
	var note_label: Label = null
	var jump_tween: Tween = null
	var is_dancing: bool = false


class PodCardWidgets extends RefCounted:
	var pod_id: int = 0
	var card: PanelContainer = null
	var card_style: StyleBoxFlat = null
	var dot_style: StyleBoxFlat = null
	var title_label: Label = null
	var udp_label: Label = null
	var full_badge: PanelContainer = null
	var full_badge_style: StyleBoxFlat = null
	var full_label: Label = null
	var hat_panel: PanelContainer = null
	var hat_style: StyleBoxFlat = null
	var hat_icon: TextureRect = null
	var hat_name_label: Label = null


class SwatchWidgets extends RefCounted:
	var color_id: String = ""
	var color_name: String = ""
	var color: Color = Color.WHITE
	var panel: PanelContainer = null
	var style: StyleBoxFlat = null


class HatTileWidgets extends RefCounted:
	var hat_id: String = ""
	var hat_name: String = ""
	var panel: PanelContainer = null
	var style: StyleBoxFlat = null
	var icon: TextureRect = null
	var owner_label: Label = null
	var name_label: Label = null


var _cursor: HostCursor = null
var _fx_layer: Control = null

var _summary_label: Label = null
var _status_label: Label = null
var _gamepad_warn_label: Label = null

var _pods_grid: GridContainer = null
var _pod_cards: Dictionary = {}      # pod_id (1..8) -> PodCardWidgets
var _slot_widgets: Array[SlotWidgets] = []
var _swatch_widgets: Array[SwatchWidgets] = []
var _hat_tile_widgets: Array[HatTileWidgets] = []

var _shuffle_colors_panel: PanelContainer = null
var _shuffle_colors_style: StyleBoxFlat = null
var _shuffle_colors_label: Label = null

var _shuffle_hats_panel: PanelContainer = null
var _shuffle_hats_style: StyleBoxFlat = null
var _shuffle_hats_label: Label = null

var _start_panel: PanelContainer = null
var _start_style: StyleBoxFlat = null
var _start_title_label: Label = null
var _start_sub_label: Label = null

var _party_overlay: ColorRect = null
var _party_overlay_body: VBoxContainer = null

## Currently visible pod IDs (1..8), driven by hardware + active players.
var _visible_pods: Array[int] = []

## Currently carried item descriptor (empty Dictionary when idle).
## Keys: "kind" ("player"|"color"|"hat"|"pod_hat"), plus "pid"/"pod_id"/"color_id"/"hat_id"/"target_id".
var _carrying: Dictionary = {}

## Tracks brand-new joins so _on_player_pressed plays pop-in instead of double-jumping.
var _just_joined_pids: Dictionary = {}

var _status_refresh_accum: float = 0.0


func _ready() -> void:
	Players.allow_join = true
	_build_ui()
	_connect_signals()
	_rebuild_visible_pods(true)
	_refresh_all()
	# Snap cursor after layout settles on the first frame.
	_snap_initial_cursor.call_deferred()


func _exit_tree() -> void:
	_disconnect_signals()
	for slot: int in range(ButtonHub.MAX_SLOTS):
		Sfx.note_off(slot)
	for pw_var: Variant in _pod_cards.values():
		var pw: PodCardWidgets = pw_var as PodCardWidgets
		if pw != null and pw.card != null and is_instance_valid(pw.card) and pw.card.get_parent() == null:
			pw.card.queue_free()


func _process(delta: float) -> void:
	_update_dance_holds()
	_status_refresh_accum += delta
	if _status_refresh_accum >= 0.15:
		_status_refresh_accum = 0.0
		_refresh_pod_hardware_status()
		_rebuild_visible_pods(false)


func _input(event: InputEvent) -> void:
	if _party_overlay != null and _party_overlay.visible:
		if event.is_action_pressed(&"host_confirm", false) or event.is_action_pressed(&"host_back", false):
			_close_party_started_overlay()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Pure Testable Logic Helpers (hardware pods + all 4 pick-up/drop directions)
# ---------------------------------------------------------------------------

## Computes which pod IDs (1..8) should be shown on the Join Screen.
## When the bridge is active and reports pods (e.g. 5 pods = 20 spots), shows
## those pods plus any pod with joined players (keyboard/bot activity).
## Without an active bridge (keyboard/gamepad testing), shows all 8 pods.
static func compute_visible_pods(
	bridge_active: bool,
	seen_udp_pods: Array[int],
	active_player_pods: Array[int],
) -> Array[int]:
	if bridge_active and not seen_udp_pods.is_empty():
		var set_dict: Dictionary = {}
		for pod_id: int in seen_udp_pods:
			if pod_id >= 1 and pod_id <= MAX_PODS:
				set_dict[pod_id] = true
		for pod_id: int in active_player_pods:
			if pod_id >= 1 and pod_id <= MAX_PODS:
				set_dict[pod_id] = true
		var out: Array[int] = []
		for pod_id: int in range(1, MAX_PODS + 1):
			if set_dict.has(pod_id):
				out.append(pod_id)
		return out

	var all_pods: Array[int] = []
	for pod_id: int in range(1, MAX_PODS + 1):
		all_pods.append(pod_id)
	return all_pods


## Resolves dropping `carried` onto `target` in all 4 directions (Section 3f)
## plus intuitive pod-hat and pod-mate swaps.
##
## `carried` / `target` dictionaries use:
##   { "kind": "player",  "pid": int, "pod_id": int }
##   { "kind": "color",   "color_id": String }
##   { "kind": "hat",     "hat_id": String }
##   { "kind": "pod_hat", "pod_id": int, "hat_id": String }
static func resolve_drop_action(carried: Dictionary, target: Dictionary) -> Dictionary:
	if carried.is_empty() or target.is_empty():
		return {"action": "none"}

	var ck: String = String(carried.get("kind", ""))
	var tk: String = String(target.get("kind", ""))

	match ck:
		"player":
			var pid: int = int(carried.get("pid", -1))
			var pod_id: int = int(carried.get("pod_id", 0))
			if tk == "color":
				return {"action": "set_color", "pid": pid, "color_id": String(target.get("color_id", ""))}
			if tk == "hat":
				return {"action": "set_pod_hat", "pod_id": pod_id, "hat_id": String(target.get("hat_id", ""))}
			if tk == "player":
				var other_pid: int = int(target.get("pid", -1))
				var other_pod: int = int(target.get("pod_id", 0))
				if other_pid == pid:
					return {"action": "cancel"}
				if other_pod == pod_id and other_pid >= 0:
					return {"action": "swap_player_colors", "pid_a": pid, "pid_b": other_pid}
				return {"action": "none"}
			if tk == "pod_hat":
				var other_pod: int = int(target.get("pod_id", 0))
				if other_pod == pod_id:
					return {"action": "cancel"}
				if other_pod >= 1:
					return {"action": "swap_pod_hats", "pod_a": pod_id, "pod_b": other_pod}
				return {"action": "none"}

		"color":
			var color_id: String = String(carried.get("color_id", ""))
			if tk == "color" and String(target.get("color_id", "")) == color_id:
				return {"action": "cancel"}
			if tk == "player":
				return {"action": "set_color", "pid": int(target.get("pid", -1)), "color_id": color_id}

		"hat":
			var hat_id: String = String(carried.get("hat_id", ""))
			if tk == "hat" and String(target.get("hat_id", "")) == hat_id:
				return {"action": "cancel"}
			if tk == "player":
				return {"action": "set_pod_hat", "pod_id": int(target.get("pod_id", 0)), "hat_id": hat_id}
			if tk == "pod_hat":
				return {"action": "set_pod_hat", "pod_id": int(target.get("pod_id", 0)), "hat_id": hat_id}

		"pod_hat":
			var pod_a: int = int(carried.get("pod_id", 0))
			if tk == "pod_hat":
				var pod_b: int = int(target.get("pod_id", 0))
				if pod_b == pod_a:
					return {"action": "cancel"}
				if pod_b >= 1:
					return {"action": "swap_pod_hats", "pod_a": pod_a, "pod_b": pod_b}
			if tk == "hat":
				return {"action": "set_pod_hat", "pod_id": pod_a, "hat_id": String(target.get("hat_id", ""))}
			if tk == "player":
				var pod_b: int = int(target.get("pod_id", 0))
				if pod_b == pod_a:
					return {"action": "cancel"}
				if pod_b >= 1:
					return {"action": "swap_pod_hats", "pod_a": pod_a, "pod_b": pod_b}

	return {"action": "none"}


static func is_valid_drop_target(carried: Dictionary, target: Dictionary) -> bool:
	var res: Dictionary = resolve_drop_action(carried, target)
	var act: String = String(res.get("action", "none"))
	return act != "none" and act != "cancel"


# ---------------------------------------------------------------------------
# Signals & Lifecycle
# ---------------------------------------------------------------------------

func _connect_signals() -> void:
	Players.player_joined.connect(_on_player_joined)
	Players.player_left.connect(_on_player_left)
	Players.player_pressed.connect(_on_player_pressed)
	Players.player_released.connect(_on_player_released)
	Players.player_identity_changed.connect(_on_player_identity_changed)
	Players.pod_hat_changed.connect(_on_pod_hat_changed)
	Players.full_pod_changed.connect(_on_full_pod_changed)
	Players.party_reset.connect(_on_party_reset)

	ButtonHub.pod_status_updated.connect(_on_pod_status_updated)
	ButtonHub.host_gamepad_changed.connect(_on_host_gamepad_changed)
	ButtonHub.host_gamepad_disconnected.connect(_on_host_gamepad_disconnected)

	Sfx.scale_changed.connect(_on_audio_changed)
	Sfx.note_mode_changed.connect(_on_note_mode_changed)

	_cursor.focus_changed.connect(_on_cursor_focus_changed)
	_cursor.confirm_pressed.connect(_on_cursor_confirm_pressed)
	_cursor.confirm_released.connect(_on_cursor_confirm_released)
	_cursor.back_pressed.connect(_on_cursor_back_pressed)


func _disconnect_signals() -> void:
	if Players != null:
		if Players.player_joined.is_connected(_on_player_joined):
			Players.player_joined.disconnect(_on_player_joined)
		if Players.player_left.is_connected(_on_player_left):
			Players.player_left.disconnect(_on_player_left)
		if Players.player_pressed.is_connected(_on_player_pressed):
			Players.player_pressed.disconnect(_on_player_pressed)
		if Players.player_released.is_connected(_on_player_released):
			Players.player_released.disconnect(_on_player_released)
		if Players.player_identity_changed.is_connected(_on_player_identity_changed):
			Players.player_identity_changed.disconnect(_on_player_identity_changed)
		if Players.pod_hat_changed.is_connected(_on_pod_hat_changed):
			Players.pod_hat_changed.disconnect(_on_pod_hat_changed)
		if Players.full_pod_changed.is_connected(_on_full_pod_changed):
			Players.full_pod_changed.disconnect(_on_full_pod_changed)
		if Players.party_reset.is_connected(_on_party_reset):
			Players.party_reset.disconnect(_on_party_reset)
	if ButtonHub != null:
		if ButtonHub.pod_status_updated.is_connected(_on_pod_status_updated):
			ButtonHub.pod_status_updated.disconnect(_on_pod_status_updated)
		if ButtonHub.host_gamepad_changed.is_connected(_on_host_gamepad_changed):
			ButtonHub.host_gamepad_changed.disconnect(_on_host_gamepad_changed)
		if ButtonHub.host_gamepad_disconnected.is_connected(_on_host_gamepad_disconnected):
			ButtonHub.host_gamepad_disconnected.disconnect(_on_host_gamepad_disconnected)
	if Sfx != null:
		if Sfx.scale_changed.is_connected(_on_audio_changed):
			Sfx.scale_changed.disconnect(_on_audio_changed)
		if Sfx.note_mode_changed.is_connected(_on_note_mode_changed):
			Sfx.note_mode_changed.disconnect(_on_note_mode_changed)


func _snap_initial_cursor() -> void:
	_register_cursor_targets()
	var preferred: String = "swatch_%s" % String(Players.COLOR_PALETTE[0]["id"])
	var joined: Array[Player] = Players.get_joined_players()
	if not joined.is_empty():
		preferred = "slot_%d" % joined[0].slot
	_cursor.focus_target(preferred, true)
	_refresh_hover_feedback()


func _on_player_joined(pid: int) -> void:
	if pid < 0 or pid >= ButtonHub.MAX_SLOTS:
		return
	_just_joined_pids[pid] = true
	_rebuild_visible_pods(false)
	_refresh_slot(pid)
	var p: Player = Players.get_player(pid)
	if p != null:
		_refresh_pod_card(p.pod_id)
	_refresh_hat_tray()
	_refresh_action_buttons()
	_refresh_header()
	_register_cursor_targets()
	_animate_slot_pop_in(pid)


func _on_player_left(pid: int) -> void:
	if not _carrying.is_empty() and String(_carrying.get("kind", "")) == "player" and int(_carrying.get("pid", -1)) == pid:
		_cancel_carry()
	_rebuild_visible_pods(false)
	_refresh_all()


func _on_player_pressed(pid: int) -> void:
	if pid < 0 or pid >= ButtonHub.MAX_SLOTS:
		return
	Sfx.note_on(pid)
	_refresh_slot_border(pid)
	if _just_joined_pids.has(pid):
		_just_joined_pids.erase(pid)
	else:
		_animate_slot_jump(pid)


func _on_player_released(pid: int) -> void:
	if pid < 0 or pid >= ButtonHub.MAX_SLOTS:
		return
	Sfx.note_off(pid)
	_set_slot_dancing(pid, false)
	_refresh_slot_border(pid)


func _on_player_identity_changed(pid: int) -> void:
	_refresh_slot(pid)
	var p: Player = Players.get_player(pid)
	if p != null:
		_refresh_pod_card(p.pod_id)
	_refresh_hat_tray()


func _on_pod_hat_changed(pod_id: int, _hat_id: String) -> void:
	_refresh_pod_card(pod_id)
	_refresh_hat_tray()


func _on_full_pod_changed(pod_id: int, is_full: bool) -> void:
	_refresh_pod_card(pod_id)
	_refresh_header()
	if is_full:
		_animate_full_pod_celebration(pod_id)


func _on_party_reset() -> void:
	_cancel_carry()
	_just_joined_pids.clear()
	_rebuild_visible_pods(false)
	_refresh_all()
	_set_status("Party reset — press any button to join!")


func _on_pod_status_updated() -> void:
	_rebuild_visible_pods(false)
	_refresh_pod_hardware_status()


func _on_host_gamepad_changed(connected: bool, device_name: String) -> void:
	if not is_inside_tree():
		return
	if connected and is_instance_valid(_gamepad_warn_label):
		_gamepad_warn_label.visible = false
		_set_status("Host gamepad connected: %s" % device_name)


func _on_host_gamepad_disconnected(device_name: String) -> void:
	if not is_inside_tree():
		return
	if is_instance_valid(_gamepad_warn_label):
		_gamepad_warn_label.text = "Host controller disconnected (%s) — keyboard arrows / Enter / Backspace still active." % device_name
		_gamepad_warn_label.visible = true


func _on_audio_changed(_scale: MusicScale) -> void:
	_refresh_all_notes()
	_refresh_header()


func _on_note_mode_changed(_mode: int) -> void:
	_refresh_all_notes()
	_refresh_header()


# ---------------------------------------------------------------------------
# Host Cursor & Pick-Up / Drop State Machine
# ---------------------------------------------------------------------------

func _on_cursor_focus_changed(_target: HostCursor.Target) -> void:
	_refresh_hover_feedback()


func _on_cursor_confirm_pressed(target: HostCursor.Target) -> void:
	if target == null:
		return

	# If already carrying an item (tap-to-pick mode), pressing Confirm attempts drop.
	if not _carrying.is_empty():
		_attempt_drop(target, false)
		return

	# Otherwise, handle action buttons or pick up a pickable item.
	var kind: String = target.kind
	match kind:
		"start_party":
			_trigger_start_party()
		"shuffle_colors":
			_trigger_shuffle_colors()
		"shuffle_hats":
			_trigger_shuffle_hats()
		"player":
			var pid: int = int(target.meta.get("pid", -1))
			var p: Player = Players.get_player(pid)
			if p != null:
				_begin_carry({
					"kind": "player",
					"pid": p.pid,
					"pod_id": p.pod_id,
					"target_id": target.id,
				})
		"color":
			var color_id: String = String(target.meta.get("color_id", ""))
			if color_id != "":
				_begin_carry({
					"kind": "color",
					"color_id": color_id,
					"target_id": target.id,
				})
		"hat":
			var hat_id: String = String(target.meta.get("hat_id", ""))
			if hat_id != "":
				_begin_carry({
					"kind": "hat",
					"hat_id": hat_id,
					"target_id": target.id,
				})
		"pod_hat":
			var pod_id: int = int(target.meta.get("pod_id", 0))
			var hat_id: String = Players.get_pod_hat(pod_id)
			if pod_id >= 1 and hat_id != "":
				_begin_carry({
					"kind": "pod_hat",
					"pod_id": pod_id,
					"hat_id": hat_id,
					"target_id": target.id,
				})


func _on_cursor_confirm_released(target: HostCursor.Target, moved_while_held: bool) -> void:
	# Hold-and-drag support: if host held Confirm, moved to another target, and released, drop it!
	if _carrying.is_empty() or not moved_while_held:
		return
	_attempt_drop(target, true)


func _on_cursor_back_pressed(_target: HostCursor.Target) -> void:
	if not _carrying.is_empty():
		_cancel_carry(true)
		Sfx.play_degree(0, 3, 0.04)
		_set_status("Cancelled pick-up.")
	elif GameManager.party_active and Players.get_joined_count() > 0:
		Sfx.play_degree(0, 4, 0.04)
		GameManager.start_party()


func _begin_carry(item: Dictionary) -> void:
	_carrying = item
	var kind: String = String(item["kind"])
	match kind:
		"player":
			var pid: int = int(item["pid"])
			var p: Player = Players.get_player(pid)
			if p != null:
				var hat_tex: Texture2D = Players.get_hat_texture(p.hat_id)
				_cursor.set_carry_character(p.color, hat_tex, p.number)
				_set_status("Carrying Player #%d — drop on a Color, a Hat, or a pod-mate (B/Backspace cancels)" % p.number)
		"color":
			var color_id: String = String(item["color_id"])
			var entry: Dictionary = Players.get_color_entry(color_id)
			var cname: String = String(entry.get("name", color_id))
			var col: Color = Color(String(entry.get("hex", "#ffffff")))
			_cursor.set_carry_visual(true, cname, col, null)
			_set_status("Carrying %s — drop on any joined player" % cname)
		"hat":
			var hat_id: String = String(item["hat_id"])
			var hname: String = Players.get_hat_display_name(hat_id)
			_cursor.set_carry_visual(true, hname, Color.TRANSPARENT, Players.get_hat_icon_texture(hat_id))
			_set_status("Carrying %s — drop on any player or pod hat icon" % hname)
		"pod_hat":
			var pod_id: int = int(item["pod_id"])
			var hat_id: String = String(item["hat_id"])
			var hname: String = Players.get_hat_display_name(hat_id)
			_cursor.set_carry_visual(true, "Pod %d (%s)" % [pod_id, hname], Color.TRANSPARENT, Players.get_hat_icon_texture(hat_id))
			_set_status("Carrying Pod %d's %s — drop on a Hat or another Pod to swap" % [pod_id, hname])

	Sfx.play_degree(2, 5, 0.045)
	_refresh_valid_drop_highlights()
	_refresh_hover_feedback()


func _cancel_carry(bounce_returned_player: bool = false) -> void:
	if _carrying.is_empty():
		return
	var returned_pid: int = int(_carrying.get("pid", -1)) if String(_carrying.get("kind", "")) == "player" else -1
	_carrying.clear()
	if _cursor != null:
		_cursor.set_carry_visual(false)
	_refresh_valid_drop_highlights()
	_refresh_hover_feedback()
	if bounce_returned_player and returned_pid >= 0:
		_animate_slot_jump(returned_pid)


func _attempt_drop(target: HostCursor.Target, from_drag_release: bool) -> void:
	if target == null:
		if from_drag_release:
			_cancel_carry()
		return

	var target_desc: Dictionary = _target_to_descriptor(target)
	var decision: Dictionary = resolve_drop_action(_carrying, target_desc)
	var act: String = String(decision.get("action", "none"))

	match act:
		"cancel":
			_cancel_carry(true)
			Sfx.play_degree(0, 4, 0.04)
			_set_status("Put back down.")
		"none":
			_cursor.play_bump()
			Sfx.play_degree(0, 3, 0.05)
			if from_drag_release:
				_cancel_carry(true)
				_set_status("Drop cancelled — move onto a highlighted target to apply.")
			else:
				_set_status("Can't drop here — move to a highlighted green target, or press Backspace / B to cancel.")
		"set_color":
			var pid: int = int(decision["pid"])
			var color_id: String = String(decision["color_id"])
			var src_id: String = String(_carrying.get("target_id", ""))
			_cancel_carry()
			_execute_set_player_color(pid, color_id, src_id)
		"swap_player_colors":
			var pid_a: int = int(decision["pid_a"])
			var pid_b: int = int(decision["pid_b"])
			_cancel_carry()
			var p_b: Player = Players.get_player(pid_b)
			if p_b != null:
				_execute_set_player_color(pid_a, p_b.color_id, "slot_%d" % pid_a)
		"set_pod_hat":
			var pod_id: int = int(decision["pod_id"])
			var hat_id: String = String(decision["hat_id"])
			var src_id: String = String(_carrying.get("target_id", ""))
			_cancel_carry()
			_execute_set_pod_hat(pod_id, hat_id, src_id)
		"swap_pod_hats":
			var pod_a: int = int(decision["pod_a"])
			var pod_b: int = int(decision["pod_b"])
			_cancel_carry()
			var hat_b: String = Players.get_pod_hat(pod_b)
			if hat_b != "":
				_execute_set_pod_hat(pod_a, hat_b, "pod_hat_%d" % pod_a)


func _execute_set_player_color(pid: int, color_id: String, source_target_id: String) -> void:
	var p: Player = Players.get_player(pid)
	if p == null:
		return
	var old_color: Color = p.color
	var entry: Dictionary = Players.get_color_entry(color_id)
	if entry.is_empty():
		return
	var new_color: Color = Color(String(entry["hex"]))
	var color_name: String = String(entry["name"])

	if p.color_id == color_id:
		_animate_slot_jump(pid)
		_set_status("Player #%d is already %s." % [p.number, color_name])
		return

	var swapped_pid: int = Players.set_player_color(pid, color_id)
	if swapped_pid >= 0:
		var mate: Player = Players.get_player(swapped_pid)
		_animate_color_swap(pid, swapped_pid, new_color, old_color)
		Sfx.play_degree(2, 4, 0.05)
		Sfx.play_degree(4, 4, 0.07, 0.065)
		var mate_num: int = mate.number if mate != null else (swapped_pid + 1)
		_set_status("Swapped colors between Player #%d and pod-mate #%d!" % [p.number, mate_num])
	else:
		_animate_color_transfer(source_target_id, pid, new_color)
		Sfx.play_degree(4, 4, 0.06)
		_set_status("Player #%d is now %s!" % [p.number, color_name])


func _execute_set_pod_hat(pod_id: int, hat_id: String, source_target_id: String) -> void:
	if pod_id < 1 or pod_id > Players.MAX_PODS:
		return
	if Players.get_pod_joined_count(pod_id) <= 0:
		_cursor.play_bump()
		_set_status("Pod %d has no joined players yet." % pod_id)
		return

	var old_hat_id: String = Players.get_pod_hat(pod_id)
	var hat_name: String = Players.get_hat_display_name(hat_id)
	if old_hat_id == hat_id:
		_bounce_pod_players(pod_id)
		_set_status("Pod %d is already wearing %s." % [pod_id, hat_name])
		return

	var swapped_pod: int = Players.set_pod_hat(pod_id, hat_id)
	if swapped_pod >= 1:
		_animate_hat_swap(pod_id, swapped_pod, hat_id, old_hat_id)
		Sfx.play_degree(0, 5, 0.05)
		Sfx.play_degree(4, 5, 0.08, 0.07)
		_set_status("Swapped hats between Pod %d and Pod %d!" % [pod_id, swapped_pod])
	else:
		_animate_hat_transfer(source_target_id, pod_id, hat_id)
		Sfx.play_degree(3, 5, 0.07)
		_set_status("Pod %d is now wearing %s!" % [pod_id, hat_name])


func _trigger_shuffle_colors() -> void:
	if Players.get_joined_count() <= 0:
		_cursor.play_bump()
		_set_status("Join at least 1 player before shuffling colors.")
		return
	Players.shuffle_all_colors()
	for p: Player in Players.get_joined_players():
		_animate_slot_jump(p.pid)
	Sfx.play_degree(0, 4, 0.04)
	Sfx.play_degree(2, 4, 0.04, 0.05)
	Sfx.play_degree(4, 4, 0.06, 0.10)
	_set_status("Shuffled all player colors!")


func _trigger_shuffle_hats() -> void:
	if Players.get_joined_count() <= 0:
		_cursor.play_bump()
		_set_status("Join at least 1 player before shuffling hats.")
		return
	Players.shuffle_all_hats()
	for pod_id: int in Players.get_active_pods():
		_bounce_pod_players(pod_id)
	Sfx.play_degree(2, 4, 0.04)
	Sfx.play_degree(4, 4, 0.04, 0.05)
	Sfx.play_degree(0, 5, 0.07, 0.10)
	_set_status("Shuffled all pod hats!")


func _trigger_start_party() -> void:
	if Players.get_joined_count() <= 0:
		_cursor.play_bump()
		Sfx.play_degree(0, 3, 0.06)
		_set_status("At least 1 player must press their button to start the party!")
		return

	Sfx.play_winner_jingle()
	party_started.emit()
	var transitioned: bool = GameManager.start_party()
	if not transitioned:
		_show_party_started_overlay()


func _target_to_descriptor(target: HostCursor.Target) -> Dictionary:
	if target == null:
		return {}
	match target.kind:
		"player":
			var pid: int = int(target.meta.get("pid", -1))
			var p: Player = Players.get_player(pid)
			if p == null:
				return {}
			return {"kind": "player", "pid": p.pid, "pod_id": p.pod_id}
		"color":
			return {"kind": "color", "color_id": String(target.meta.get("color_id", ""))}
		"hat":
			return {"kind": "hat", "hat_id": String(target.meta.get("hat_id", ""))}
		"pod_hat":
			var pod_id: int = int(target.meta.get("pod_id", 0))
			return {"kind": "pod_hat", "pod_id": pod_id, "hat_id": Players.get_pod_hat(pod_id)}
	return {}


# ---------------------------------------------------------------------------
# UI Construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.color = PAPER_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 34)
	margin.add_theme_constant_override("margin_right", 34)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	add_child(margin)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 14)
	margin.add_child(root_vbox)

	root_vbox.add_child(_build_header())

	_pods_grid = GridContainer.new()
	_pods_grid.columns = 2
	_pods_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pods_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pods_grid.add_theme_constant_override("h_separation", 18)
	_pods_grid.add_theme_constant_override("v_separation", 12)
	root_vbox.add_child(_pods_grid)

	_slot_widgets.resize(ButtonHub.MAX_SLOTS)
	for pod_id: int in range(1, Players.MAX_PODS + 1):
		_pod_cards[pod_id] = _build_pod_card(pod_id)

	root_vbox.add_child(_build_bottom_tray())

	# Floating FX layer for swap/transfer animations (below cursor, above cards)
	_fx_layer = Control.new()
	_fx_layer.name = "FxLayer"
	_fx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.z_index = 50
	add_child(_fx_layer)

	# Host cursor overlay
	_cursor = HostCursor.new()
	_cursor.name = "HostCursor"
	add_child(_cursor)

	_build_party_started_overlay()


func _build_header() -> Control:
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", _make_box(CARD_BG, BORDER_SUBTLE, 2, 12, 18, 10))

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 20)
	card.add_child(hbox)

	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vbox.add_theme_constant_override("separation", 2)
	hbox.add_child(left_vbox)

	var title: Label = Label.new()
	title.text = "PRESS YOUR BUTTON TO JOIN!"
	title.add_theme_font_override("font", FONT_BOLD)
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", INK_DARK)
	left_vbox.add_child(title)

	_summary_label = Label.new()
	_summary_label.add_theme_font_size_override("font_size", 17)
	_summary_label.add_theme_color_override("font_color", INK_MUTED)
	left_vbox.add_child(_summary_label)

	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	right_vbox.add_theme_constant_override("separation", 3)
	hbox.add_child(right_vbox)

	_status_label = Label.new()
	_status_label.text = "Use Arrows / D-Pad to move cursor  ·  Enter / A to pick up & drop (or hold & drag)"
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status_label.add_theme_font_size_override("font_size", 18)
	_status_label.add_theme_color_override("font_color", HOST_ACCENT)
	right_vbox.add_child(_status_label)

	var shortcuts: Label = Label.new()
	shortcuts.text = "Backspace / B: Cancel  |  F2: Tester  |  F3: Debug  |  F4: Bots  |  F5: Note Mode"
	shortcuts.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	shortcuts.add_theme_font_size_override("font_size", 14)
	shortcuts.add_theme_color_override("font_color", INK_MUTED)
	right_vbox.add_child(shortcuts)

	_gamepad_warn_label = Label.new()
	_gamepad_warn_label.visible = false
	_gamepad_warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_gamepad_warn_label.add_theme_font_size_override("font_size", 15)
	_gamepad_warn_label.add_theme_color_override("font_color", WARN_COLOR)
	right_vbox.add_child(_gamepad_warn_label)

	return card


func _build_pod_card(pod_id: int) -> PodCardWidgets:
	var pw: PodCardWidgets = PodCardWidgets.new()
	pw.pod_id = pod_id
	pw.card_style = _make_box(CARD_BG, BORDER_SUBTLE, 2, 14, 14, 8)

	var card: PanelContainer = PanelContainer.new()
	card.name = "PodCard_%d" % pod_id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.focus_mode = Control.FOCUS_NONE
	card.add_theme_stylebox_override("panel", pw.card_style)
	pw.card = card

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	card.add_child(vbox)

	# Pod header bar: dot + Pod N + UDP status + Full Pod pill
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	vbox.add_child(top)

	var dot: Panel = Panel.new()
	dot.custom_minimum_size = Vector2(13, 13)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pw.dot_style = _make_box(DOT_IDLE, INK_DARK, 1, 7, 0, 0)
	dot.add_theme_stylebox_override("panel", pw.dot_style)
	top.add_child(dot)

	pw.title_label = Label.new()
	pw.title_label.text = "Pod %d" % pod_id
	pw.title_label.add_theme_font_size_override("font_size", 21)
	pw.title_label.add_theme_color_override("font_color", INK_DARK)
	top.add_child(pw.title_label)

	pw.udp_label = Label.new()
	pw.udp_label.text = ""
	pw.udp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pw.udp_label.add_theme_font_size_override("font_size", 14)
	pw.udp_label.add_theme_color_override("font_color", INK_MUTED)
	top.add_child(pw.udp_label)

	pw.full_badge = PanelContainer.new()
	pw.full_badge_style = _make_box(SLOT_EMPTY_BG, BORDER_SUBTLE, 1, 10, 10, 2)
	pw.full_badge.add_theme_stylebox_override("panel", pw.full_badge_style)
	top.add_child(pw.full_badge)

	pw.full_label = Label.new()
	pw.full_label.text = "0/4"
	pw.full_label.add_theme_font_size_override("font_size", 15)
	pw.full_label.add_theme_color_override("font_color", INK_MUTED)
	pw.full_badge.add_child(pw.full_label)

	# Pod content row: [Pod Hat Icon] + 4 Player Spots
	var body: HBoxContainer = HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	vbox.add_child(body)

	# Pod hat icon box
	pw.hat_style = _make_box(SLOT_EMPTY_BG, BORDER_SUBTLE, 2, 10, 6, 4)
	pw.hat_panel = PanelContainer.new()
	pw.hat_panel.name = "PodHat_%d" % pod_id
	pw.hat_panel.custom_minimum_size = Vector2(96, 102)
	pw.hat_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pw.hat_panel.focus_mode = Control.FOCUS_NONE
	pw.hat_panel.add_theme_stylebox_override("panel", pw.hat_style)
	body.add_child(pw.hat_panel)

	var hat_vbox: VBoxContainer = VBoxContainer.new()
	hat_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hat_vbox.add_theme_constant_override("separation", 2)
	pw.hat_panel.add_child(hat_vbox)

	pw.hat_icon = TextureRect.new()
	pw.hat_icon.custom_minimum_size = Vector2(68, 64)
	pw.hat_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pw.hat_icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pw.hat_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pw.hat_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hat_vbox.add_child(pw.hat_icon)

	pw.hat_name_label = Label.new()
	pw.hat_name_label.text = "Hat"
	pw.hat_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pw.hat_name_label.add_theme_font_size_override("font_size", 13)
	pw.hat_name_label.add_theme_color_override("font_color", INK_MUTED)
	hat_vbox.add_child(pw.hat_name_label)

	# 4 player spots for this pod
	var base_slot: int = (pod_id - 1) * Players.SLOTS_PER_POD
	for bit: int in range(Players.SLOTS_PER_POD):
		var slot: int = base_slot + bit
		var sw: SlotWidgets = _build_slot_spot(slot, pod_id)
		_slot_widgets[slot] = sw
		body.add_child(sw.panel)

	return pw


func _build_slot_spot(slot: int, pod_id: int) -> SlotWidgets:
	var sw: SlotWidgets = SlotWidgets.new()
	sw.slot = slot
	sw.pod_id = pod_id
	sw.style = _make_box(SLOT_EMPTY_BG, BORDER_SUBTLE, 2, 12, 6, 4)

	var panel: PanelContainer = PanelContainer.new()
	panel.name = "Slot_%d" % slot
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.focus_mode = Control.FOCUS_NONE
	panel.add_theme_stylebox_override("panel", sw.style)
	sw.panel = panel

	# Empty outline state
	var empty_box: VBoxContainer = VBoxContainer.new()
	empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
	empty_box.add_theme_constant_override("separation", 2)
	panel.add_child(empty_box)
	sw.empty_box = empty_box

	var empty_num: Label = Label.new()
	empty_num.text = "(%d)" % (slot + 1)
	empty_num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_num.add_theme_font_size_override("font_size", 22)
	empty_num.add_theme_color_override("font_color", INK_MUTED)
	empty_box.add_child(empty_num)

	var empty_key: Label = Label.new()
	empty_key.text = "Key [%s]" % ButtonHub.get_key_label(slot)
	empty_key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_key.add_theme_font_size_override("font_size", 13)
	empty_key.add_theme_color_override("font_color", Color(0.55, 0.55, 0.58, 1.0))
	empty_box.add_child(empty_key)

	# Joined character state
	var joined_root: Control = Control.new()
	joined_root.visible = false
	joined_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	joined_root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(joined_root)
	sw.joined_root = joined_root

	var mount: Control = Control.new()
	mount.set_anchors_preset(Control.PRESET_FULL_RECT)
	mount.clip_contents = false
	joined_root.add_child(mount)
	sw.char_mount = mount

	var anchor: Node2D = Node2D.new()
	mount.add_child(anchor)
	sw.char_anchor = anchor

	var ch: PartyCharacter = CHARACTER_SCENE.instantiate() as PartyCharacter
	ch.player_number = 0
	ch.initial_animation = &"idle"
	anchor.add_child(ch)
	sw.character = ch
	mount.resized.connect(_position_character_in_mount.bind(sw))
	panel.resized.connect(_position_character_in_mount.bind(sw))

	var num_badge: Label = Label.new()
	num_badge.text = "#%d" % (slot + 1)
	num_badge.position = Vector2(4.0, 2.0)
	num_badge.add_theme_font_size_override("font_size", 17)
	num_badge.add_theme_color_override("font_color", INK_DARK)
	joined_root.add_child(num_badge)
	sw.num_badge = num_badge

	var note_lbl: Label = Label.new()
	note_lbl.text = ""
	note_lbl.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	note_lbl.offset_left = -56.0
	note_lbl.offset_right = -4.0
	note_lbl.offset_top = 2.0
	note_lbl.offset_bottom = 24.0
	note_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	note_lbl.add_theme_font_size_override("font_size", 14)
	note_lbl.add_theme_color_override("font_color", INK_MUTED)
	joined_root.add_child(note_lbl)
	sw.note_label = note_lbl

	return sw


func _position_character_in_mount(sw: SlotWidgets) -> void:
	if sw == null or sw.char_mount == null or sw.char_anchor == null:
		return
	var sz: Vector2 = sw.char_mount.size
	if (sz.x <= 1.0 or sz.y <= 1.0) and sw.panel != null:
		var pad_x: float = sw.style.content_margin_left + sw.style.content_margin_right
		var pad_y: float = sw.style.content_margin_top + sw.style.content_margin_bottom
		sz = Vector2(maxf(0.0, sw.panel.size.x - pad_x), maxf(0.0, sw.panel.size.y - pad_y))
	if sz.x <= 1.0 or sz.y <= 1.0:
		return
	var avail_h: float = maxf(24.0, sz.y - 14.0)
	var avail_w: float = maxf(24.0, sz.x - 16.0)
	var s: float = minf(avail_h / 245.0, avail_w / 185.0)
	s = clampf(s, 0.28, 0.56)
	sw.char_anchor.scale = Vector2(s, s)
	sw.char_anchor.position = Vector2(sz.x * 0.5, sz.y - 4.0)


func _build_bottom_tray() -> Control:
	var tray: PanelContainer = PanelContainer.new()
	tray.add_theme_stylebox_override("panel", _make_box(TRAY_BG, BORDER_SUBTLE, 2, 14, 18, 12))

	var outer_hbox: HBoxContainer = HBoxContainer.new()
	outer_hbox.add_theme_constant_override("separation", 20)
	tray.add_child(outer_hbox)

	# Left area: Colors row + Hats row
	var rows_vbox: VBoxContainer = VBoxContainer.new()
	rows_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_vbox.add_theme_constant_override("separation", 10)
	outer_hbox.add_child(rows_vbox)

	# Row 1: Colors (12 swatches) + Shuffle Colors
	var colors_row: HBoxContainer = HBoxContainer.new()
	colors_row.add_theme_constant_override("separation", 10)
	rows_vbox.add_child(colors_row)

	var colors_lbl: Label = Label.new()
	colors_lbl.text = "Colors:"
	colors_lbl.custom_minimum_size = Vector2(78, 0)
	colors_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	colors_lbl.add_theme_font_size_override("font_size", 20)
	colors_lbl.add_theme_color_override("font_color", INK_DARK)
	colors_row.add_child(colors_lbl)

	var swatches_hbox: HBoxContainer = HBoxContainer.new()
	swatches_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	swatches_hbox.add_theme_constant_override("separation", 9)
	colors_row.add_child(swatches_hbox)

	_swatch_widgets.clear()
	for entry: Dictionary in Players.COLOR_PALETTE:
		var sw: SwatchWidgets = SwatchWidgets.new()
		sw.color_id = String(entry["id"])
		sw.color_name = String(entry["name"])
		sw.color = Color(String(entry["hex"]))
		sw.style = _make_box(sw.color, INK_DARK, 2, 10, 4, 4)

		var p: PanelContainer = PanelContainer.new()
		p.name = "Swatch_%s" % sw.color_id
		p.custom_minimum_size = Vector2(64, 54)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.focus_mode = Control.FOCUS_NONE
		p.add_theme_stylebox_override("panel", sw.style)
		sw.panel = p

		swatches_hbox.add_child(p)
		_swatch_widgets.append(sw)

	_shuffle_colors_style = _make_box(CARD_BG, BORDER_ACTIVE, 2, 10, 14, 8)
	_shuffle_colors_panel = PanelContainer.new()
	_shuffle_colors_panel.name = "ShuffleColorsBtn"
	_shuffle_colors_panel.custom_minimum_size = Vector2(182, 54)
	_shuffle_colors_panel.focus_mode = Control.FOCUS_NONE
	_shuffle_colors_panel.add_theme_stylebox_override("panel", _shuffle_colors_style)
	colors_row.add_child(_shuffle_colors_panel)

	_shuffle_colors_label = Label.new()
	_shuffle_colors_label.text = "Shuffle Colors"
	_shuffle_colors_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shuffle_colors_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_shuffle_colors_label.add_theme_font_size_override("font_size", 18)
	_shuffle_colors_label.add_theme_color_override("font_color", INK_DARK)
	_shuffle_colors_panel.add_child(_shuffle_colors_label)

	# Row 2: Hats (10 tiles) + Shuffle Hats
	var hats_row: HBoxContainer = HBoxContainer.new()
	hats_row.add_theme_constant_override("separation", 10)
	rows_vbox.add_child(hats_row)

	var hats_lbl: Label = Label.new()
	hats_lbl.text = "Hats:"
	hats_lbl.custom_minimum_size = Vector2(78, 0)
	hats_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hats_lbl.add_theme_font_size_override("font_size", 20)
	hats_lbl.add_theme_color_override("font_color", INK_DARK)
	hats_row.add_child(hats_lbl)

	var hats_hbox: HBoxContainer = HBoxContainer.new()
	hats_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hats_hbox.add_theme_constant_override("separation", 9)
	hats_row.add_child(hats_hbox)

	_hat_tile_widgets.clear()
	for entry: Dictionary in Players.HAT_CATALOG:
		var hw: HatTileWidgets = HatTileWidgets.new()
		hw.hat_id = String(entry["id"])
		hw.hat_name = String(entry["name"])
		hw.style = _make_box(CARD_BG, BORDER_SUBTLE, 2, 10, 4, 4)

		var p: PanelContainer = PanelContainer.new()
		p.name = "HatTile_%s" % hw.hat_id
		p.custom_minimum_size = Vector2(76, 68)
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.focus_mode = Control.FOCUS_NONE
		p.add_theme_stylebox_override("panel", hw.style)
		hw.panel = p

		var root_ctl: Control = Control.new()
		root_ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		root_ctl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		p.add_child(root_ctl)

		var hvbox: VBoxContainer = VBoxContainer.new()
		hvbox.set_anchors_preset(Control.PRESET_FULL_RECT)
		hvbox.alignment = BoxContainer.ALIGNMENT_CENTER
		hvbox.add_theme_constant_override("separation", 0)
		root_ctl.add_child(hvbox)

		hw.icon = TextureRect.new()
		hw.icon.custom_minimum_size = Vector2(48, 42)
		hw.icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		hw.icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		hw.icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		hw.icon.texture = Players.get_hat_icon_texture(hw.hat_id)
		hvbox.add_child(hw.icon)

		hw.name_label = Label.new()
		hw.name_label.text = hw.hat_name
		hw.name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hw.name_label.add_theme_font_size_override("font_size", 11)
		hw.name_label.add_theme_color_override("font_color", INK_MUTED)
		hvbox.add_child(hw.name_label)

		hw.owner_label = Label.new()
		hw.owner_label.text = ""
		hw.owner_label.position = Vector2(3.0, 0.0)
		hw.owner_label.add_theme_font_size_override("font_size", 12)
		hw.owner_label.add_theme_color_override("font_color", HOST_ACCENT)
		root_ctl.add_child(hw.owner_label)

		hats_hbox.add_child(p)
		_hat_tile_widgets.append(hw)

	_shuffle_hats_style = _make_box(CARD_BG, BORDER_ACTIVE, 2, 10, 14, 8)
	_shuffle_hats_panel = PanelContainer.new()
	_shuffle_hats_panel.name = "ShuffleHatsBtn"
	_shuffle_hats_panel.custom_minimum_size = Vector2(182, 68)
	_shuffle_hats_panel.focus_mode = Control.FOCUS_NONE
	_shuffle_hats_panel.add_theme_stylebox_override("panel", _shuffle_hats_style)
	hats_row.add_child(_shuffle_hats_panel)

	_shuffle_hats_label = Label.new()
	_shuffle_hats_label.text = "Shuffle Hats"
	_shuffle_hats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shuffle_hats_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_shuffle_hats_label.add_theme_font_size_override("font_size", 18)
	_shuffle_hats_label.add_theme_color_override("font_color", INK_DARK)
	_shuffle_hats_panel.add_child(_shuffle_hats_label)

	# Right area: Start Party primary button
	_start_style = _make_box(START_DISABLED_BG, INK_DARK, 3, 14, 20, 12)
	_start_panel = PanelContainer.new()
	_start_panel.name = "StartPartyBtn"
	_start_panel.custom_minimum_size = Vector2(280, 132)
	_start_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_start_panel.focus_mode = Control.FOCUS_NONE
	_start_panel.add_theme_stylebox_override("panel", _start_style)
	outer_hbox.add_child(_start_panel)

	var start_vbox: VBoxContainer = VBoxContainer.new()
	start_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	start_vbox.add_theme_constant_override("separation", 4)
	_start_panel.add_child(start_vbox)

	_start_title_label = Label.new()
	_start_title_label.text = "Start Party ▶"
	_start_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_start_title_label.add_theme_font_override("font", FONT_BOLD)
	_start_title_label.add_theme_font_size_override("font_size", 30)
	_start_title_label.add_theme_color_override("font_color", Color.WHITE)
	start_vbox.add_child(_start_title_label)

	_start_sub_label = Label.new()
	_start_sub_label.text = "Waiting for players..."
	_start_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_start_sub_label.add_theme_font_size_override("font_size", 15)
	_start_sub_label.add_theme_color_override("font_color", Color(0.95, 0.96, 0.95, 0.92))
	start_vbox.add_child(_start_sub_label)

	return tray


func _build_party_started_overlay() -> void:
	_party_overlay = ColorRect.new()
	_party_overlay.name = "PartyStartedOverlay"
	_party_overlay.color = Color(0.08, 0.09, 0.12, 0.78)
	_party_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_party_overlay.visible = false
	_party_overlay.z_index = 80
	add_child(_party_overlay)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_party_overlay.add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	modal.custom_minimum_size = Vector2(880, 420)
	modal.add_theme_stylebox_override("panel", _make_box(CARD_BG, FULL_POD_COLOR, 4, 18, 32, 28))
	center.add_child(modal)

	_party_overlay_body = VBoxContainer.new()
	_party_overlay_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_party_overlay_body.add_theme_constant_override("separation", 16)
	modal.add_child(_party_overlay_body)


func _show_party_started_overlay() -> void:
	if _party_overlay == null:
		return
	Players.allow_join = false
	_cursor.active = false

	for child: Node in _party_overlay_body.get_children():
		child.queue_free()

	var heading: Label = Label.new()
	heading.text = "PARTY STARTED!"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_override("font", FONT_BOLD)
	heading.add_theme_font_size_override("font_size", 46)
	heading.add_theme_color_override("font_color", FULL_POD_COLOR)
	_party_overlay_body.add_child(heading)

	var counts: Label = Label.new()
	counts.text = "%d Player(s) Ready  ·  %d Full Pod(s)  ·  %d Active Pod(s)" % [
		Players.get_joined_count(),
		Players.get_full_pods().size(),
		Players.get_active_pods().size(),
	]
	counts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	counts.add_theme_font_size_override("font_size", 24)
	counts.add_theme_color_override("font_color", INK_DARK)
	_party_overlay_body.add_child(counts)

	var pods_list: VBoxContainer = VBoxContainer.new()
	pods_list.add_theme_constant_override("separation", 8)
	_party_overlay_body.add_child(pods_list)

	for pod_id: int in Players.get_active_pods():
		var mates: Array[Player] = Players.get_pod_players(pod_id)
		var hat_name: String = Players.get_hat_display_name(Players.get_pod_hat(pod_id))
		var status_tag: String = "✓ FULL POD" if Players.is_pod_full(pod_id) else "%d/4" % mates.size()
		var nums: PackedStringArray = PackedStringArray()
		for p: Player in mates:
			nums.append("#%d" % p.number)
		var line: Label = Label.new()
		line.text = "Pod %d  [%s]  (%s):  %s" % [pod_id, hat_name, status_tag, ", ".join(nums)]
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_font_size_override("font_size", 20)
		line.add_theme_color_override("font_color", FULL_POD_COLOR if Players.is_pod_full(pod_id) else INK_DARK)
		pods_list.add_child(line)

	var hint: Label = Label.new()
	hint.text = "Main Menu & Mini-games land in G5.\nPress Enter / A or Backspace / B to return to the Join Screen."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 18)
	hint.add_theme_color_override("font_color", INK_MUTED)
	_party_overlay_body.add_child(hint)

	_party_overlay.visible = true


func _close_party_started_overlay() -> void:
	if _party_overlay != null:
		_party_overlay.visible = false
	Players.allow_join = true
	_cursor.active = true
	_set_status("Back on Join Screen — players can join or edit!")


# ---------------------------------------------------------------------------
# Refreshing Layout & State
# ---------------------------------------------------------------------------

func _rebuild_visible_pods(force: bool) -> void:
	var seen_udp: Array[int] = []
	for pod_id: int in range(1, Players.MAX_PODS + 1):
		if bool(ButtonHub.get_pod_info(pod_id)["seen"]):
			seen_udp.append(pod_id)
	var next_pods: Array[int] = compute_visible_pods(
		ButtonHub.is_bridge_active(),
		seen_udp,
		Players.get_active_pods(),
	)

	if not force and next_pods == _visible_pods:
		return
	_visible_pods = next_pods

	# Detach all pod cards without freeing them, then re-add in two-column order
	# (left column = first half, right column = second half, matching 3f diagram).
	for child: Node in _pods_grid.get_children():
		_pods_grid.remove_child(child)

	var count: int = _visible_pods.size()
	var rows: int = ceili(float(count) / 2.0)
	for r: int in range(rows):
		var left_idx: int = r
		if left_idx < count:
			var left_pw: PodCardWidgets = _pod_cards[_visible_pods[left_idx]] as PodCardWidgets
			_pods_grid.add_child(left_pw.card)
		var right_idx: int = r + rows
		if right_idx < count:
			var right_pw: PodCardWidgets = _pod_cards[_visible_pods[right_idx]] as PodCardWidgets
			_pods_grid.add_child(right_pw.card)

	_register_cursor_targets()


func _refresh_all() -> void:
	for slot: int in range(ButtonHub.MAX_SLOTS):
		_refresh_slot(slot)
	for pod_id: int in range(1, Players.MAX_PODS + 1):
		_refresh_pod_card(pod_id)
	_refresh_pod_hardware_status()
	_refresh_hat_tray()
	_refresh_action_buttons()
	_refresh_header()
	_register_cursor_targets()
	_refresh_valid_drop_highlights()
	_refresh_hover_feedback()


func _refresh_all_notes() -> void:
	for slot: int in range(ButtonHub.MAX_SLOTS):
		var sw: SlotWidgets = _slot_widgets[slot]
		if sw != null and Players.has_player(slot):
			sw.note_label.text = Players.get_player_note_name(slot)


func _refresh_header() -> void:
	if _summary_label == null:
		return
	var joined: int = Players.get_joined_count()
	var full_pods: int = Players.get_full_pods().size()
	var visible_spots: int = _visible_pods.size() * Players.SLOTS_PER_POD
	var mode_str: String = "PER_PLAYER" if Sfx.note_mode == MusicScale.NoteMode.PER_PLAYER else "PER_POD"
	_summary_label.text = "Joined: %d/%d   ·   Full Pods: %d/%d   ·   Scale: %s (%s)" % [
		joined,
		visible_spots,
		full_pods,
		_visible_pods.size(),
		Sfx.current_scale.display_name(),
		mode_str,
	]


func _refresh_slot(slot: int) -> void:
	if slot < 0 or slot >= _slot_widgets.size():
		return
	var sw: SlotWidgets = _slot_widgets[slot]
	if sw == null:
		return

	var p: Player = Players.get_player(slot)
	if p == null:
		sw.empty_box.visible = true
		sw.joined_root.visible = false
		_set_slot_dancing(slot, false)
	else:
		sw.empty_box.visible = false
		sw.joined_root.visible = true
		var hat_tex: Texture2D = Players.get_hat_texture(p.hat_id)
		sw.character.player_color = p.color
		sw.character.hat_texture = hat_tex
		sw.num_badge.text = "#%d" % p.number
		sw.note_label.text = Players.get_player_note_name(slot)
		_position_character_in_mount(sw)

	_refresh_slot_border(slot)


func _refresh_slot_border(slot: int) -> void:
	if slot < 0 or slot >= _slot_widgets.size():
		return
	var sw: SlotWidgets = _slot_widgets[slot]
	if sw == null:
		return
	var p: Player = Players.get_player(slot)
	var held: bool = ButtonHub.is_held(slot)

	var target_desc: Dictionary = {} if p == null else {"kind": "player", "pid": p.pid, "pod_id": p.pod_id}
	var is_source: bool = (not _carrying.is_empty()) and String(_carrying.get("target_id", "")) == ("slot_%d" % slot)
	var is_valid_drop: bool = (not _carrying.is_empty()) and is_valid_drop_target(_carrying, target_desc)

	if sw.char_anchor != null:
		sw.char_anchor.visible = not is_source

	if p == null:
		sw.style.bg_color = SLOT_EMPTY_BG
		sw.style.border_color = BORDER_SUBTLE
		sw.style.set_border_width_all(2)
	elif is_source:
		sw.style.bg_color = Color(1.0, 0.96, 0.94, 1.0)
		sw.style.border_color = CARRIED_SOURCE_BORDER
		sw.style.set_border_width_all(3)
	elif is_valid_drop:
		sw.style.bg_color = VALID_DROP_TINT
		sw.style.border_color = VALID_DROP_BORDER
		sw.style.set_border_width_all(3)
	elif held:
		sw.style.bg_color = SLOT_JOINED_BG.lerp(p.color, 0.22)
		sw.style.border_color = p.color
		sw.style.set_border_width_all(4)
	else:
		sw.style.bg_color = SLOT_JOINED_BG
		sw.style.border_color = Color(p.color.r, p.color.g, p.color.b, 0.72)
		sw.style.set_border_width_all(2)


func _refresh_pod_card(pod_id: int) -> void:
	var pw: PodCardWidgets = _pod_cards.get(pod_id, null) as PodCardWidgets
	if pw == null:
		return

	var count: int = Players.get_pod_joined_count(pod_id)
	var is_full: bool = Players.is_pod_full(pod_id)
	var hat_id: String = Players.get_pod_hat(pod_id)

	# Fade empty pods cleanly (Section 3f: "Pods with no joined players stay faded.")
	pw.card.modulate = Color(1.0, 1.0, 1.0, 0.50 if count == 0 else 1.0)

	if is_full:
		pw.card_style.border_color = FULL_POD_COLOR
		pw.card_style.set_border_width_all(3)
		pw.card_style.bg_color = Color(0.955, 0.992, 0.958, 1.0)
		pw.full_badge_style.bg_color = FULL_POD_COLOR
		pw.full_badge_style.border_color = Color("#2a5831")
		pw.full_label.text = "✓ FULL POD"
		pw.full_label.add_theme_color_override("font_color", Color.WHITE)
	elif count > 0:
		pw.card_style.border_color = BORDER_ACTIVE
		pw.card_style.set_border_width_all(2)
		pw.card_style.bg_color = CARD_BG
		pw.full_badge_style.bg_color = Color(PARTIAL_POD_BG.r, PARTIAL_POD_BG.g, PARTIAL_POD_BG.b, 0.35)
		pw.full_badge_style.border_color = PARTIAL_POD_BG
		pw.full_label.text = "%d/4" % count
		pw.full_label.add_theme_color_override("font_color", INK_DARK)
	else:
		pw.card_style.border_color = BORDER_SUBTLE
		pw.card_style.set_border_width_all(2)
		pw.card_style.bg_color = CARD_BG
		pw.full_badge_style.bg_color = SLOT_EMPTY_BG
		pw.full_badge_style.border_color = BORDER_SUBTLE
		pw.full_label.text = "0/4"
		pw.full_label.add_theme_color_override("font_color", INK_MUTED)

	if hat_id != "" and count > 0:
		pw.hat_icon.texture = Players.get_hat_icon_texture(hat_id)
		pw.hat_icon.modulate = Color.WHITE
		pw.hat_name_label.text = Players.get_hat_display_name(hat_id)
		pw.hat_name_label.add_theme_color_override("font_color", INK_DARK)
	else:
		pw.hat_icon.texture = null
		pw.hat_name_label.text = "—"
		pw.hat_name_label.add_theme_color_override("font_color", INK_MUTED)

	_refresh_pod_hat_border(pod_id)


func _refresh_pod_hat_border(pod_id: int) -> void:
	var pw: PodCardWidgets = _pod_cards.get(pod_id, null) as PodCardWidgets
	if pw == null:
		return
	var count: int = Players.get_pod_joined_count(pod_id)
	var hat_id: String = Players.get_pod_hat(pod_id)
	var target_desc: Dictionary = {} if count == 0 else {"kind": "pod_hat", "pod_id": pod_id, "hat_id": hat_id}
	var is_source: bool = (not _carrying.is_empty()) and String(_carrying.get("target_id", "")) == ("pod_hat_%d" % pod_id)
	var is_valid_drop: bool = (not _carrying.is_empty()) and is_valid_drop_target(_carrying, target_desc)

	if is_source:
		pw.hat_style.bg_color = Color(1.0, 0.95, 0.93, 1.0)
		pw.hat_style.border_color = CARRIED_SOURCE_BORDER
		pw.hat_style.set_border_width_all(3)
	elif is_valid_drop:
		pw.hat_style.bg_color = VALID_DROP_TINT
		pw.hat_style.border_color = VALID_DROP_BORDER
		pw.hat_style.set_border_width_all(3)
	elif count > 0:
		pw.hat_style.bg_color = SLOT_JOINED_BG
		pw.hat_style.border_color = BORDER_ACTIVE
		pw.hat_style.set_border_width_all(2)
	else:
		pw.hat_style.bg_color = SLOT_EMPTY_BG
		pw.hat_style.border_color = BORDER_SUBTLE
		pw.hat_style.set_border_width_all(2)


func _refresh_pod_hardware_status() -> void:
	for pod_id: int in range(1, Players.MAX_PODS + 1):
		var pw: PodCardWidgets = _pod_cards.get(pod_id, null) as PodCardWidgets
		if pw == null:
			continue
		var info: Dictionary = ButtonHub.get_pod_info(pod_id)
		var seen: bool = bool(info["seen"])
		var online: bool = bool(info["online"])
		if not seen:
			pw.dot_style.bg_color = DOT_IDLE
			pw.udp_label.text = ""
		elif online:
			pw.dot_style.bg_color = DOT_ONLINE
			pw.udp_label.text = "UDP"
			pw.udp_label.add_theme_color_override("font_color", DOT_ONLINE)
		else:
			pw.dot_style.bg_color = DOT_OFFLINE
			pw.udp_label.text = "SILENT"
			pw.udp_label.add_theme_color_override("font_color", DOT_OFFLINE)


func _refresh_hat_tray() -> void:
	var owner_by_hat: Dictionary = {}
	for pod_id: int in Players.get_active_pods():
		var hid: String = Players.get_pod_hat(pod_id)
		if hid != "":
			owner_by_hat[hid] = pod_id

	for hw: HatTileWidgets in _hat_tile_widgets:
		var owner_pod: int = int(owner_by_hat.get(hw.hat_id, 0))
		hw.owner_label.text = ("P%d" % owner_pod) if owner_pod >= 1 else ""
		var target_desc: Dictionary = {"kind": "hat", "hat_id": hw.hat_id}
		var is_source: bool = (not _carrying.is_empty()) and String(_carrying.get("target_id", "")) == ("hat_%s" % hw.hat_id)
		var is_valid_drop: bool = (not _carrying.is_empty()) and is_valid_drop_target(_carrying, target_desc)

		if is_source:
			hw.style.bg_color = Color(1.0, 0.95, 0.93, 1.0)
			hw.style.border_color = CARRIED_SOURCE_BORDER
			hw.style.set_border_width_all(3)
		elif is_valid_drop:
			hw.style.bg_color = VALID_DROP_TINT
			hw.style.border_color = VALID_DROP_BORDER
			hw.style.set_border_width_all(3)
		elif owner_pod >= 1:
			hw.style.bg_color = Color(0.95, 0.97, 0.99, 1.0)
			hw.style.border_color = HOST_ACCENT
			hw.style.set_border_width_all(2)
		else:
			hw.style.bg_color = CARD_BG
			hw.style.border_color = BORDER_SUBTLE
			hw.style.set_border_width_all(2)


func _refresh_swatch_highlights() -> void:
	for sw: SwatchWidgets in _swatch_widgets:
		var target_desc: Dictionary = {"kind": "color", "color_id": sw.color_id}
		var is_source: bool = (not _carrying.is_empty()) and String(_carrying.get("target_id", "")) == ("swatch_%s" % sw.color_id)
		var is_valid_drop: bool = (not _carrying.is_empty()) and is_valid_drop_target(_carrying, target_desc)

		if is_source:
			sw.style.border_color = CARRIED_SOURCE_BORDER
			sw.style.set_border_width_all(4)
		elif is_valid_drop:
			sw.style.border_color = VALID_DROP_BORDER
			sw.style.set_border_width_all(4)
		else:
			sw.style.border_color = INK_DARK
			sw.style.set_border_width_all(2)


func _refresh_valid_drop_highlights() -> void:
	for slot: int in range(ButtonHub.MAX_SLOTS):
		_refresh_slot_border(slot)
	for pod_id: int in range(1, Players.MAX_PODS + 1):
		_refresh_pod_hat_border(pod_id)
	_refresh_swatch_highlights()
	_refresh_hat_tray()


func _refresh_action_buttons() -> void:
	var joined: int = Players.get_joined_count()
	var can_start: bool = joined >= 1
	if _start_title_label != null:
		_start_title_label.text = "Back to Menu ▶" if GameManager.party_active else "Start Party ▶"

	if can_start:
		_start_style.bg_color = START_ENABLED_BG
		_start_style.border_color = Color("#2a5831")
		_start_title_label.add_theme_color_override("font_color", Color.WHITE)
		_start_sub_label.text = "%d player%s ready" % [joined, "" if joined == 1 else "s"]
		_start_sub_label.add_theme_color_override("font_color", Color(0.95, 0.99, 0.95, 0.96))

		_shuffle_colors_style.bg_color = CARD_BG
		_shuffle_colors_style.border_color = BORDER_ACTIVE
		_shuffle_colors_label.add_theme_color_override("font_color", INK_DARK)

		_shuffle_hats_style.bg_color = CARD_BG
		_shuffle_hats_style.border_color = BORDER_ACTIVE
		_shuffle_hats_label.add_theme_color_override("font_color", INK_DARK)
	else:
		_start_style.bg_color = START_DISABLED_BG
		_start_style.border_color = BORDER_SUBTLE
		_start_title_label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92, 0.88))
		_start_sub_label.text = "Join 1+ player to start"
		_start_sub_label.add_theme_color_override("font_color", Color(0.92, 0.92, 0.92, 0.80))

		_shuffle_colors_style.bg_color = SLOT_EMPTY_BG
		_shuffle_colors_style.border_color = BORDER_SUBTLE
		_shuffle_colors_label.add_theme_color_override("font_color", INK_MUTED)

		_shuffle_hats_style.bg_color = SLOT_EMPTY_BG
		_shuffle_hats_style.border_color = BORDER_SUBTLE
		_shuffle_hats_label.add_theme_color_override("font_color", INK_MUTED)


func _refresh_hover_feedback() -> void:
	if _cursor == null:
		return
	var current: HostCursor.Target = _cursor.get_current_target()
	if not _carrying.is_empty():
		var valid: bool = is_valid_drop_target(_carrying, _target_to_descriptor(current))
		_cursor.set_over_valid_drop(valid)
		return
	_cursor.set_over_valid_drop(false)

	if current == null:
		return
	match current.kind:
		"player":
			var pid: int = int(current.meta.get("pid", -1))
			var p: Player = Players.get_player(pid)
			if p != null:
				var cname: String = String(Players.get_color_entry(p.color_id).get("name", p.color_id))
				var hname: String = Players.get_hat_display_name(p.hat_id)
				_set_status("Player #%d (%s · %s) — Enter / A to pick up" % [p.number, cname, hname])
		"pod_hat":
			var pod_id: int = int(current.meta.get("pod_id", 0))
			var hname: String = Players.get_hat_display_name(Players.get_pod_hat(pod_id))
			_set_status("Pod %d Hat (%s) — Enter / A to pick up or swap" % [pod_id, hname])
		"color":
			var cname: String = String(current.meta.get("color_name", ""))
			_set_status("Color: %s — Enter / A to pick up and drop on a player" % cname)
		"hat":
			var hname: String = String(current.meta.get("hat_name", ""))
			_set_status("Hat: %s — Enter / A to pick up and drop on a pod or player" % hname)
		"shuffle_colors":
			_set_status("Shuffle Colors — randomly re-roll all players' colors")
		"shuffle_hats":
			_set_status("Shuffle Hats — randomly re-roll all pods' hats")
		"start_party":
			if Players.get_joined_count() >= 1:
				_set_status("Start Party ▶ — press Enter / A to begin!")
			else:
				_set_status("Start Party — press any player button first to join!")


func _register_cursor_targets() -> void:
	if _cursor == null:
		return
	var targets: Array[HostCursor.Target] = []

	for pod_id: int in _visible_pods:
		var pw: PodCardWidgets = _pod_cards.get(pod_id, null) as PodCardWidgets
		if pw == null:
			continue
		var pod_has_players: bool = Players.get_pod_joined_count(pod_id) > 0
		targets.append(HostCursor.Target.new(
			"pod_hat_%d" % pod_id,
			"pod_hat",
			pw.hat_panel,
			pod_has_players,
			{"pod_id": pod_id},
		))
		var base_slot: int = (pod_id - 1) * Players.SLOTS_PER_POD
		for bit: int in range(Players.SLOTS_PER_POD):
			var slot: int = base_slot + bit
			var sw: SlotWidgets = _slot_widgets[slot]
			if sw != null:
				targets.append(HostCursor.Target.new(
					"slot_%d" % slot,
					"player",
					sw.panel,
					Players.has_player(slot),
					{"pid": slot, "pod_id": pod_id},
				))

	for sw: SwatchWidgets in _swatch_widgets:
		targets.append(HostCursor.Target.new(
			"swatch_%s" % sw.color_id,
			"color",
			sw.panel,
			true,
			{"color_id": sw.color_id, "color_name": sw.color_name},
		))

	for hw: HatTileWidgets in _hat_tile_widgets:
		targets.append(HostCursor.Target.new(
			"hat_%s" % hw.hat_id,
			"hat",
			hw.panel,
			true,
			{"hat_id": hw.hat_id, "hat_name": hw.hat_name},
		))

	targets.append(HostCursor.Target.new("shuffle_colors", "shuffle_colors", _shuffle_colors_panel, true, {}))
	targets.append(HostCursor.Target.new("shuffle_hats", "shuffle_hats", _shuffle_hats_panel, true, {}))
	targets.append(HostCursor.Target.new("start_party", "start_party", _start_panel, true, {}))

	var fallback: String = "swatch_%s" % String(Players.COLOR_PALETTE[0]["id"])
	_cursor.set_targets(targets, fallback)


# ---------------------------------------------------------------------------
# Animations (pop-in, jump, color swap, hat swap, full pod glow)
# ---------------------------------------------------------------------------

func _update_dance_holds() -> void:
	for slot: int in range(_slot_widgets.size()):
		var sw: SlotWidgets = _slot_widgets[slot]
		if sw == null:
			continue
		var should_dance: bool = Players.has_player(slot) and Players.is_held(slot) and Players.held_time(slot) >= DANCE_HOLD_SEC
		if should_dance != sw.is_dancing:
			_set_slot_dancing(slot, should_dance)


func _set_slot_dancing(slot: int, dancing: bool) -> void:
	if slot < 0 or slot >= _slot_widgets.size():
		return
	var sw: SlotWidgets = _slot_widgets[slot]
	if sw == null or sw.character == null:
		return
	if sw.is_dancing == dancing:
		return
	sw.is_dancing = dancing
	if dancing and sw.jump_tween != null and sw.jump_tween.is_valid():
		sw.jump_tween.kill()
		sw.character.position = Vector2.ZERO
		sw.character.scale = Vector2.ONE
	sw.character.play_anim(&"dance" if dancing else &"idle")


func _animate_slot_pop_in(slot: int) -> void:
	var sw: SlotWidgets = _slot_widgets[slot] if slot >= 0 and slot < _slot_widgets.size() else null
	if sw == null or sw.character == null:
		return
	_position_character_in_mount(sw)
	if sw.jump_tween != null and sw.jump_tween.is_valid():
		sw.jump_tween.kill()
	sw.character.position = Vector2.ZERO
	sw.character.scale = Vector2(0.15, 0.15)
	sw.jump_tween = create_tween()
	sw.jump_tween.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	sw.jump_tween.tween_property(sw.character, "scale", Vector2.ONE, 0.28)


func _animate_slot_jump(slot: int) -> void:
	var sw: SlotWidgets = _slot_widgets[slot] if slot >= 0 and slot < _slot_widgets.size() else null
	if sw == null or sw.character == null or not sw.joined_root.visible:
		return
	_position_character_in_mount(sw)
	if sw.jump_tween != null and sw.jump_tween.is_valid():
		sw.jump_tween.kill()
	sw.character.position = Vector2.ZERO
	sw.character.scale = Vector2.ONE

	# Rise (jump 1-2 cycle) -> apex (peak) -> descend (fall 1-2 cycle) -> touchdown (land 1 frame) -> idle
	var ch: PartyCharacter = sw.character
	ch.play_anim(&"jump")

	var tw: Tween = create_tween()
	sw.jump_tween = tw
	tw.tween_property(ch, "position:y", -46.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		if is_instance_valid(ch):
			ch.play_anim(&"peak")
	)
	tw.tween_interval(0.08)
	tw.tween_callback(func() -> void:
		if is_instance_valid(ch):
			ch.play_anim(&"fall")
	)
	tw.tween_property(ch, "position:y", 0.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if is_instance_valid(ch):
			ch.play_anim(&"land")
	)
	tw.tween_interval(1.0 / 12.0)
	tw.tween_callback(func() -> void:
		if is_instance_valid(ch):
			ch.play_anim(&"dance" if sw.is_dancing else &"idle")
	)


func _bounce_pod_players(pod_id: int) -> void:
	for p: Player in Players.get_pod_players(pod_id):
		_animate_slot_jump(p.pid)


func _animate_full_pod_celebration(pod_id: int) -> void:
	var pw: PodCardWidgets = _pod_cards.get(pod_id, null) as PodCardWidgets
	if pw != null and pw.full_badge != null:
		pw.full_badge.pivot_offset = pw.full_badge.size * 0.5
		var tw: Tween = create_tween()
		tw.tween_property(pw.full_badge, "scale", Vector2(1.22, 1.22), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(pw.full_badge, "scale", Vector2.ONE, 0.18)
	_bounce_pod_players(pod_id)
	Sfx.play_degree(0, 5, 0.05)
	Sfx.play_degree(2, 5, 0.05, 0.06)
	Sfx.play_degree(4, 5, 0.10, 0.12)


func _animate_color_transfer(source_target_id: String, dest_pid: int, color: Color) -> void:
	var dest_center: Vector2 = _get_target_center("slot_%d" % dest_pid)
	var src_center: Vector2 = _get_target_center(source_target_id)
	if src_center != Vector2.ZERO and dest_center != Vector2.ZERO and src_center.distance_to(dest_center) > 8.0:
		_spawn_flying_color_orb(src_center, dest_center, color, -42.0, 0.24)
	_animate_slot_jump(dest_pid)


func _animate_color_swap(pid_a: int, pid_b: int, color_to_a: Color, color_to_b: Color) -> void:
	var pos_a: Vector2 = _get_target_center("slot_%d" % pid_a)
	var pos_b: Vector2 = _get_target_center("slot_%d" % pid_b)
	if pos_a != Vector2.ZERO and pos_b != Vector2.ZERO:
		_spawn_flying_color_orb(pos_b, pos_a, color_to_a, -48.0, 0.30)
		_spawn_flying_color_orb(pos_a, pos_b, color_to_b, 38.0, 0.30)
	_animate_slot_jump(pid_a)
	_animate_slot_jump(pid_b)


func _animate_hat_transfer(source_target_id: String, dest_pod_id: int, hat_id: String) -> void:
	var dest_center: Vector2 = _get_target_center("pod_hat_%d" % dest_pod_id)
	var src_center: Vector2 = _get_target_center(source_target_id)
	var tex: Texture2D = Players.get_hat_icon_texture(hat_id)
	if tex != null and src_center != Vector2.ZERO and dest_center != Vector2.ZERO and src_center.distance_to(dest_center) > 8.0:
		_spawn_flying_hat(src_center, dest_center, tex, -52.0, 0.28)
	_bounce_pod_players(dest_pod_id)


func _animate_hat_swap(pod_a: int, pod_b: int, hat_to_a: String, hat_to_b: String) -> void:
	var pos_a: Vector2 = _get_target_center("pod_hat_%d" % pod_a)
	var pos_b: Vector2 = _get_target_center("pod_hat_%d" % pod_b)
	var tex_a: Texture2D = Players.get_hat_icon_texture(hat_to_a)
	var tex_b: Texture2D = Players.get_hat_icon_texture(hat_to_b)
	if pos_a != Vector2.ZERO and pos_b != Vector2.ZERO:
		if tex_a != null:
			_spawn_flying_hat(pos_b, pos_a, tex_a, -64.0, 0.36)
		if tex_b != null:
			_spawn_flying_hat(pos_a, pos_b, tex_b, 54.0, 0.36)
	_bounce_pod_players(pod_a)
	_bounce_pod_players(pod_b)


func _spawn_flying_color_orb(from_pos: Vector2, to_pos: Vector2, color: Color, arc_y: float, duration: float) -> void:
	if _fx_layer == null:
		return
	var orb: Panel = Panel.new()
	orb.size = Vector2(36, 36)
	orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orb.add_theme_stylebox_override("panel", _make_box(color, INK_DARK, 3, 18, 0, 0))
	_fx_layer.add_child(orb)
	_tween_arc(orb, from_pos - orb.size * 0.5, to_pos - orb.size * 0.5, arc_y, duration)


func _spawn_flying_hat(from_pos: Vector2, to_pos: Vector2, tex: Texture2D, arc_y: float, duration: float) -> void:
	if _fx_layer == null:
		return
	var icon: TextureRect = TextureRect.new()
	icon.texture = tex
	icon.size = Vector2(72, 72)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(icon)
	_tween_arc(icon, from_pos - icon.size * 0.5, to_pos - icon.size * 0.5, arc_y, duration)


func _tween_arc(node: Control, start_pos: Vector2, end_pos: Vector2, arc_y: float, duration: float) -> void:
	node.position = start_pos
	var tw: Tween = create_tween()
	tw.tween_method(
		func(t: float) -> void:
			if not is_instance_valid(node):
				return
			var p: Vector2 = start_pos.lerp(end_pos, t)
			p.y += sin(t * PI) * arc_y
			node.position = p
			var s: float = 1.0 + sin(t * PI) * 0.25
			node.scale = Vector2(s, s),
		0.0,
		1.0,
		duration,
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(node.queue_free)


func _get_target_center(target_id: String) -> Vector2:
	if _cursor == null or target_id == "":
		return Vector2.ZERO
	var t: HostCursor.Target = _cursor.get_target(target_id)
	if t == null or t.control == null:
		return Vector2.ZERO
	var g_rect: Rect2 = t.control.get_global_rect()
	return g_rect.get_center() - global_position


func _set_status(text: String) -> void:
	if _status_label != null:
		_status_label.text = text


func _make_box(
	bg_color: Color,
	border_color: Color,
	border_width: int,
	corner_radius: int,
	pad_h: int,
	pad_v: int,
) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = bg_color
	box.border_color = border_color
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(corner_radius)
	box.content_margin_left = pad_h
	box.content_margin_right = pad_h
	box.content_margin_top = pad_v
	box.content_margin_bottom = pad_v
	return box
