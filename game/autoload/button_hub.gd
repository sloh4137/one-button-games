extends Node
## Aggregates all player button input sources (UDP pods, dev keyboard, and bots)
## into slots 0-31 with per-source held tracking, enforces host/UI action
## separation, and tracks host gamepad connectivity.

const MAX_SLOTS: int = 32
const MAX_PODS: int = 8
const SLOTS_PER_POD: int = 4
const HOST_SLOT: int = 32

const UDP_HOST: String = "127.0.0.1"
const UDP_PORT: int = 4242
const POD_TIMEOUT_S: float = 0.25
const BRIDGE_TIMEOUT_S: float = 1.5
const JOY_HOTPLUG_SETTLE_S: float = 0.05

const SOURCE_KEYBOARD: StringName = &"keyboard"
const SOURCE_UDP: StringName = &"udp"
const SOURCE_BOT: StringName = &"bot"

## 4 rows x 8 keys, grouped 4 per pod (pods 1-8 -> slots 0-31).
## Physical keycodes are used so keyboard layouts never scramble pods.
const SLOT_KEYCODES: Array[Key] = [
	# Pod 1 (slots 0-3)
	KEY_1, KEY_2, KEY_3, KEY_4,
	# Pod 2 (slots 4-7)
	KEY_5, KEY_6, KEY_7, KEY_8,
	# Pod 3 (slots 8-11)
	KEY_Q, KEY_W, KEY_E, KEY_R,
	# Pod 4 (slots 12-15)
	KEY_T, KEY_Y, KEY_U, KEY_I,
	# Pod 5 (slots 16-19)
	KEY_A, KEY_S, KEY_D, KEY_F,
	# Pod 6 (slots 20-23)
	KEY_G, KEY_H, KEY_J, KEY_K,
	# Pod 7 (slots 24-27)
	KEY_Z, KEY_X, KEY_C, KEY_V,
	# Pod 8 (slots 28-31)
	KEY_B, KEY_N, KEY_M, KEY_COMMA,
]

const SLOT_KEY_LABELS: Array[String] = [
	"1", "2", "3", "4",
	"5", "6", "7", "8",
	"Q", "W", "E", "R",
	"T", "Y", "U", "I",
	"A", "S", "D", "F",
	"G", "H", "J", "K",
	"Z", "X", "C", "V",
	"B", "N", "M", ",",
]

signal slot_pressed(slot: int)
signal slot_released(slot: int)
signal pod_status_updated()
signal host_gamepad_changed(connected: bool, device_name: String)
signal host_gamepad_disconnected(device_name: String)

var udp_bound: bool = false
var udp_bind_error: Error = OK
var udp_packets_received: int = 0

var _udp: PacketPeerUDP = PacketPeerUDP.new()
var _keycode_to_slot: Dictionary = {}

var _key_held: Array[bool] = []
var _udp_held: Array[bool] = []
var _bot_held: Array[bool] = []
var _combined_held: Array[bool] = []
var _press_start_sec: Array[float] = []

## Per-pod UDP runtime tracking (pod_id 1..8 -> value)
var _pod_last_seen: Dictionary = {}
var _pod_last_seq: Dictionary = {}
var _pod_timed_out: Dictionary = {}
var _bridge_pod_status: Dictionary = {}

var _last_udp_msg_sec: float = -1.0
var _last_status_sec: float = -1.0
var _receiver_ok: bool = false

## Face-button layout mode for host gamepads:
##   "auto"     — auto-detects controller via USB/BT Vendor ID (GUID/joy_info) & name;
##                defaults to Nintendo (A=Right, B=Bottom) for unknown controllers
##   "nintendo" — Nintendo face labels (A=Right, B=Bottom, X=Top)
##   "standard" — Xbox / Steam Deck / PlayStation (A=Bottom, B=Right, X=Left)
const DEFAULT_GAMEPAD_LAYOUT: String = "nintendo"
var gamepad_layout_mode: String = "auto"

## Connected gamepad device_id -> { "name": String, "guid": String, "layout": String }
var _connected_gamepads: Dictionary = {}

## Pending joypad hot-plug events coalesced by device_id -> { "connected": bool, "ready_sec": float }.
## Processed on the main thread in _process() after a brief settle window so OS/SDL
## hot-plug state has finished initializing and never runs re-entrantly inside Input.
var _pending_joy_events: Dictionary = {}
var _host_actions_initialized: bool = false
var _applied_nintendo_layout: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_slot_tables()
	_init_gamepads()
	_ensure_host_actions()
	_bind_udp()


func _exit_tree() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)
	_pending_joy_events.clear()
	if udp_bound:
		_udp.close()
		udp_bound = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		release_all_keyboard()


func _process(_delta: float) -> void:
	var now_sec: float = _now_sec()
	_process_pending_joy_events(now_sec)
	_poll_udp(now_sec)
	_check_pod_timeouts(now_sec)


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event as InputEventKey
		if key_event.is_echo():
			return
		# Ignore OS/editor shortcut chords (Ctrl+C, Cmd+Q, Alt+F4, etc.) on press.
		if key_event.pressed and (key_event.ctrl_pressed or key_event.alt_pressed or key_event.meta_pressed):
			return
		var phys: Key = key_event.physical_keycode
		if _keycode_to_slot.has(phys):
			var slot: int = int(_keycode_to_slot[phys])
			_set_source_held(slot, SOURCE_KEYBOARD, key_event.pressed, _now_sec())


func is_held(slot: int) -> bool:
	if slot < 0 or slot >= MAX_SLOTS:
		return false
	return _combined_held[slot]


func held_time(slot: int) -> float:
	if not is_held(slot):
		return 0.0
	return maxf(0.0, _now_sec() - _press_start_sec[slot])


func is_held_by(slot: int, source: StringName) -> bool:
	if slot < 0 or slot >= MAX_SLOTS:
		return false
	if source == SOURCE_KEYBOARD:
		return _key_held[slot]
	if source == SOURCE_UDP:
		return _udp_held[slot]
	if source == SOURCE_BOT:
		return _bot_held[slot]
	return false


func active_sources(slot: int) -> Array[StringName]:
	var sources: Array[StringName] = []
	if slot < 0 or slot >= MAX_SLOTS:
		return sources
	if _udp_held[slot]:
		sources.append(SOURCE_UDP)
	if _key_held[slot]:
		sources.append(SOURCE_KEYBOARD)
	if _bot_held[slot]:
		sources.append(SOURCE_BOT)
	return sources


func set_bot_held(slot: int, pressed: bool) -> void:
	if slot < 0 or slot >= MAX_SLOTS:
		return
	_set_source_held(slot, SOURCE_BOT, pressed, _now_sec())


func release_all_keyboard() -> void:
	var now_sec: float = _now_sec()
	for slot: int in range(MAX_SLOTS):
		if _key_held[slot]:
			_set_source_held(slot, SOURCE_KEYBOARD, false, now_sec)


func get_key_label(slot: int) -> String:
	if slot < 0 or slot >= SLOT_KEY_LABELS.size():
		return ""
	return SLOT_KEY_LABELS[slot]


func is_bridge_active() -> bool:
	if _last_udp_msg_sec < 0.0:
		return false
	return (_now_sec() - _last_udp_msg_sec) <= BRIDGE_TIMEOUT_S


func is_receiver_ok() -> bool:
	if _last_status_sec < 0.0:
		return false
	if (_now_sec() - _last_status_sec) > BRIDGE_TIMEOUT_S:
		return false
	return _receiver_ok


## Returns status dictionary for pod_id (1..8):
## { "seen": bool, "online": bool, "age_ms": int, "loss": float }
func get_pod_info(pod_id: int) -> Dictionary:
	var now_sec: float = _now_sec()
	var seen_udp: bool = _pod_last_seen.has(pod_id)
	var has_bridge_stat: bool = _bridge_pod_status.has(pod_id) and is_bridge_active()

	if not seen_udp and not has_bridge_stat:
		return {
			"seen": false,
			"online": false,
			"age_ms": -1,
			"loss": 0.0,
		}

	var age_ms: int = -1
	var online: bool = false
	var loss: float = 0.0

	if seen_udp:
		var local_age_s: float = now_sec - float(_pod_last_seen[pod_id])
		age_ms = roundi(local_age_s * 1000.0)
		online = (not bool(_pod_timed_out.get(pod_id, false))) and local_age_s < POD_TIMEOUT_S

	if has_bridge_stat:
		var stat: Dictionary = _bridge_pod_status[pod_id] as Dictionary
		loss = float(stat.get("loss", 0.0))
		if age_ms < 0:
			age_ms = int(stat.get("age_ms", -1))
			online = age_ms >= 0 and float(age_ms) < (POD_TIMEOUT_S * 1000.0)

	return {
		"seen": true,
		"online": online,
		"age_ms": age_ms,
		"loss": loss,
	}


func has_host_gamepad() -> bool:
	return not _connected_gamepads.is_empty()


func get_host_gamepads() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids: Array = _connected_gamepads.keys()
	ids.sort()
	for id_var: Variant in ids:
		var device_id: int = int(id_var)
		var entry: Dictionary = _connected_gamepads[device_id] as Dictionary
		out.append({
			"id": device_id,
			"name": String(entry.get("name", "")),
			"guid": String(entry.get("guid", "")),
			"layout": String(entry.get("layout", "unknown")),
		})
	return out


## Extracts lowercase 4-hex-char USB/Bluetooth Vendor ID (e.g. "057e" for Nintendo,
## "045e" for Microsoft/Xbox, "054c" for Sony, "28de" for Valve) from joy_info or SDL GUID.
static func extract_vendor_id_hex(joy_guid: String, joy_info: Dictionary = {}) -> String:
	var vid_var: Variant = joy_info.get("vendor_id", null)
	if vid_var is int and int(vid_var) > 0:
		return "%04x" % int(vid_var)
	if vid_var is String:
		var cleaned: String = String(vid_var).strip_edges().to_lower().trim_prefix("0x")
		if cleaned.length() == 4:
			return cleaned
	# SDL2 GUID layout (32 hex chars): bytes 4..5 are little-endian 16-bit Vendor ID.
	var g: String = joy_guid.strip_edges().to_lower()
	if g.length() >= 12:
		var lo: String = g.substr(8, 2)
		var hi: String = g.substr(10, 2)
		var vid_hex: String = hi + lo
		if vid_hex != "0000":
			return vid_hex
	return ""


## Classifies a connected controller as "nintendo", "standard" (Xbox/PS/Steam Deck),
## or "unknown" using USB/Bluetooth Vendor ID (GUID / joy_info) and device name.
static func detect_gamepad_layout(joy_name: String, joy_guid: String = "", joy_info: Dictionary = {}) -> String:
	var vid: String = extract_vendor_id_hex(joy_guid, joy_info)
	if vid in ["057e", "2dc8", "0f0d", "20d6"]:
		return "nintendo"
	if vid in ["045e", "054c", "28de"]:
		return "standard"

	var low: String = joy_name.to_lower()
	for kw: String in ["nintendo", "switch", "joy-con", "joycon", "pro controller", "8bitdo", "gamecube", "snes", "wii"]:
		if low.contains(kw):
			return "nintendo"
	for kw: String in ["xbox", "x-box", "xinput", "microsoft", "playstation", "dualshock", "dualsense", "ps4", "ps5", "ps3", "sony", "steam deck", "steam virtual", "valve"]:
		if low.contains(kw):
			return "standard"
	return "unknown"


## Returns true when a gamepad device name/GUID indicates a Nintendo face-button layout.
static func is_nintendo_gamepad_name(joy_name: String, joy_guid: String = "", joy_info: Dictionary = {}) -> bool:
	return detect_gamepad_layout(joy_name, joy_guid, joy_info) == "nintendo"


func uses_nintendo_face_layout() -> bool:
	if gamepad_layout_mode == "nintendo":
		return true
	if gamepad_layout_mode == "standard":
		return false

	# "auto": inspect connected controllers; prefer explicit hardware detection,
	# falling back to DEFAULT_GAMEPAD_LAYOUT ("nintendo") when unknown or none connected.
	var saw_standard: bool = false
	for entry_var: Variant in _connected_gamepads.values():
		var entry: Dictionary = entry_var as Dictionary
		var detected: String = String(entry.get("layout", "unknown"))
		if detected == "nintendo":
			return true
		if detected == "standard":
			saw_standard = true
	if saw_standard:
		return false
	return DEFAULT_GAMEPAD_LAYOUT == "nintendo"


func set_gamepad_layout_mode(mode: String) -> void:
	if mode != "auto" and mode != "nintendo" and mode != "standard":
		mode = "auto"
	gamepad_layout_mode = mode
	_sync_host_face_actions()


func get_gamepad_layout_label() -> String:
	var active: String = "Nintendo (A=Right)" if uses_nintendo_face_layout() else "Standard (A=Bottom)"
	match gamepad_layout_mode:
		"nintendo":
			return "Nintendo (A=Right, X=Top)"
		"standard":
			return "Standard (A=Bottom, X=Left)"
		_:
			return "Auto → %s" % active


## Parses a decoded bridge JSON message ("pod" or "status").
## Exposed cleanly so automated tests can feed packets without a live socket.
func process_udp_message(msg: Dictionary, now_sec: float) -> void:
	var kind: String = String(msg.get("t", ""))
	if kind == "pod":
		var pod_id: int = int(msg.get("pod", 0))
		var seq: int = int(msg.get("seq", -1))
		var buttons: int = int(msg.get("buttons", -1))
		if pod_id < 1 or pod_id > MAX_PODS or buttons < 0 or buttons > 0xF:
			return
		var was_seen: bool = _pod_last_seen.has(pod_id)
		var was_timed_out: bool = bool(_pod_timed_out.get(pod_id, false))
		_pod_last_seen[pod_id] = now_sec
		_pod_last_seq[pod_id] = seq
		_pod_timed_out[pod_id] = false
		_last_udp_msg_sec = now_sec
		udp_packets_received += 1

		var base_slot: int = (pod_id - 1) * SLOTS_PER_POD
		for bit: int in range(SLOTS_PER_POD):
			var pressed: bool = (buttons & (1 << bit)) != 0
			_set_source_held(base_slot + bit, SOURCE_UDP, pressed, now_sec)

		if not was_seen or was_timed_out:
			pod_status_updated.emit()
	elif kind == "status":
		_last_udp_msg_sec = now_sec
		_last_status_sec = now_sec
		_receiver_ok = bool(msg.get("receiver_ok", false))
		var pods_var: Variant = msg.get("pods", null)
		if pods_var is Dictionary:
			var pods_dict: Dictionary = pods_var as Dictionary
			for key_var: Variant in pods_dict.keys():
				var pod_id: int = int(String(key_var))
				if pod_id < 1 or pod_id > MAX_PODS:
					continue
				var entry_var: Variant = pods_dict[key_var]
				if entry_var is Dictionary:
					var entry: Dictionary = entry_var as Dictionary
					_bridge_pod_status[pod_id] = {
						"age_ms": int(entry.get("age_ms", 0)),
						"loss": float(entry.get("loss", 0.0)),
					}
		pod_status_updated.emit()


## Releases UDP slots for any pod silent for >= POD_TIMEOUT_S.
func check_pod_timeouts(now_sec: float) -> void:
	_check_pod_timeouts(now_sec)


func _init_slot_tables() -> void:
	_key_held.resize(MAX_SLOTS)
	_udp_held.resize(MAX_SLOTS)
	_bot_held.resize(MAX_SLOTS)
	_combined_held.resize(MAX_SLOTS)
	_press_start_sec.resize(MAX_SLOTS)
	for i: int in range(MAX_SLOTS):
		_key_held[i] = false
		_udp_held[i] = false
		_bot_held[i] = false
		_combined_held[i] = false
		_press_start_sec[i] = 0.0

	_keycode_to_slot.clear()
	for slot: int in range(SLOT_KEYCODES.size()):
		_keycode_to_slot[SLOT_KEYCODES[slot]] = slot


func _bind_udp() -> void:
	udp_bind_error = _udp.bind(UDP_PORT, UDP_HOST)
	udp_bound = (udp_bind_error == OK)
	if not udp_bound:
		push_warning("ButtonHub: Failed to bind UDP %s:%d (error %d)" % [UDP_HOST, UDP_PORT, udp_bind_error])


func _poll_udp(now_sec: float) -> void:
	if not udp_bound:
		return
	while _udp.get_available_packet_count() > 0:
		var packet: PackedByteArray = _udp.get_packet()
		if _udp.get_packet_error() != OK or packet.is_empty():
			continue
		var text: String = packet.get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			process_udp_message(parsed as Dictionary, now_sec)


func _check_pod_timeouts(now_sec: float) -> void:
	var any_timed_out: bool = false
	for pod_var: Variant in _pod_last_seen.keys():
		var pod_id: int = int(pod_var)
		if bool(_pod_timed_out.get(pod_id, false)):
			continue
		if (now_sec - float(_pod_last_seen[pod_id])) >= POD_TIMEOUT_S:
			_pod_timed_out[pod_id] = true
			var base_slot: int = (pod_id - 1) * SLOTS_PER_POD
			for bit: int in range(SLOTS_PER_POD):
				_set_source_held(base_slot + bit, SOURCE_UDP, false, now_sec)
			any_timed_out = true
	if any_timed_out:
		pod_status_updated.emit()


func _set_source_held(slot: int, source: StringName, pressed: bool, now_sec: float) -> void:
	if source == SOURCE_KEYBOARD:
		if _key_held[slot] == pressed:
			return
		_key_held[slot] = pressed
	elif source == SOURCE_UDP:
		if _udp_held[slot] == pressed:
			return
		_udp_held[slot] = pressed
	elif source == SOURCE_BOT:
		if _bot_held[slot] == pressed:
			return
		_bot_held[slot] = pressed
	else:
		return

	var was_held: bool = _combined_held[slot]
	var now_held: bool = _key_held[slot] or _udp_held[slot] or _bot_held[slot]
	if now_held == was_held:
		return
	_combined_held[slot] = now_held
	if now_held:
		_press_start_sec[slot] = now_sec
		slot_pressed.emit(slot)
	else:
		slot_released.emit(slot)


func _init_gamepads() -> void:
	_connected_gamepads.clear()
	_pending_joy_events.clear()
	for device_id: int in Input.get_connected_joypads():
		_register_gamepad(device_id)
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed, CONNECT_DEFERRED)


func _register_gamepad(device_id: int) -> Dictionary:
	var joy_name: String = String(Input.get_joy_name(device_id))
	if joy_name.strip_edges().is_empty():
		joy_name = "Gamepad %d" % device_id
	var joy_guid: String = String(Input.get_joy_guid(device_id))
	var joy_info_var: Variant = Input.get_joy_info(device_id)
	var joy_info: Dictionary = joy_info_var as Dictionary if joy_info_var is Dictionary else {}
	var detected: String = detect_gamepad_layout(joy_name, joy_guid, joy_info)
	var entry: Dictionary = {
		"name": joy_name,
		"guid": joy_guid,
		"layout": detected,
	}
	_connected_gamepads[device_id] = entry
	return entry


func _on_joy_connection_changed(device_id: int, connected: bool) -> void:
	if not is_inside_tree():
		return
	# Defer and coalesce hot-plug events onto the main loop so we never query
	# Input.get_joy_*, mutate InputMap, or emit UI signals inside the raw
	# OS/SDL joypad hot-plug callback.
	_pending_joy_events[device_id] = {
		"connected": connected,
		"ready_sec": _now_sec() + JOY_HOTPLUG_SETTLE_S,
	}


func _process_pending_joy_events(now_sec: float) -> void:
	if _pending_joy_events.is_empty() or not is_inside_tree():
		return
	var ready_ids: Array[int] = []
	for id_var: Variant in _pending_joy_events.keys():
		var device_id: int = int(id_var)
		var ev: Dictionary = _pending_joy_events[device_id] as Dictionary
		if now_sec >= float(ev.get("ready_sec", 0.0)):
			ready_ids.append(device_id)
	if ready_ids.is_empty():
		return
	ready_ids.sort()
	var connected_now: Array[int] = Input.get_connected_joypads()
	for device_id: int in ready_ids:
		var ev: Dictionary = _pending_joy_events[device_id] as Dictionary
		_pending_joy_events.erase(device_id)
		var connected: bool = bool(ev.get("connected", false))
		if connected:
			if not connected_now.has(device_id):
				continue
			var entry: Dictionary = _register_gamepad(device_id)
			_sync_host_face_actions()
			host_gamepad_changed.emit(true, String(entry["name"]))
		else:
			if not _connected_gamepads.has(device_id):
				continue
			var old_entry: Variant = _connected_gamepads.get(device_id, null)
			var joy_name: String = String((old_entry as Dictionary).get("name", "Gamepad %d" % device_id)) if old_entry is Dictionary else ("Gamepad %d" % device_id)
			_connected_gamepads.erase(device_id)
			_sync_host_face_actions()
			host_gamepad_changed.emit(false, joy_name)
			host_gamepad_disconnected.emit(joy_name)


## Ensures host_* and locked-down ui_* actions contain ONLY host inputs
## (arrows, Enter, Backspace, P, D-pad, left stick, A/B/X/Y) — never Space or Escape.
## Automatically adapts face buttons when a Nintendo Switch controller is connected.
func _ensure_host_actions() -> void:
	var nintendo: bool = uses_nintendo_face_layout()
	var confirm_joy: JoyButton = JOY_BUTTON_B if nintendo else JOY_BUTTON_A
	var back_joy: JoyButton = JOY_BUTTON_A if nintendo else JOY_BUTTON_B

	_set_action_events(&"host_up", 0.5, [
		_make_key_event(KEY_UP),
		_make_joy_button_event(JOY_BUTTON_DPAD_UP),
		_make_joy_axis_event(JOY_AXIS_LEFT_Y, -1.0),
	])
	_set_action_events(&"host_down", 0.5, [
		_make_key_event(KEY_DOWN),
		_make_joy_button_event(JOY_BUTTON_DPAD_DOWN),
		_make_joy_axis_event(JOY_AXIS_LEFT_Y, 1.0),
	])
	_set_action_events(&"host_left", 0.5, [
		_make_key_event(KEY_LEFT),
		_make_joy_button_event(JOY_BUTTON_DPAD_LEFT),
		_make_joy_axis_event(JOY_AXIS_LEFT_X, -1.0),
	])
	_set_action_events(&"host_right", 0.5, [
		_make_key_event(KEY_RIGHT),
		_make_joy_button_event(JOY_BUTTON_DPAD_RIGHT),
		_make_joy_axis_event(JOY_AXIS_LEFT_X, 1.0),
	])
	_set_action_events(&"host_confirm", 0.2, [
		_make_key_event(KEY_ENTER),
		_make_key_event(KEY_KP_ENTER),
		_make_joy_button_event(confirm_joy),
	])
	_set_action_events(&"host_back", 0.2, [
		_make_key_event(KEY_BACKSPACE),
		_make_joy_button_event(back_joy),
	])
	# Bind BOTH JOY_BUTTON_X (left) and JOY_BUTTON_Y (top) for Practice so X works
	# seamlessly on Xbox/Steam Deck (X=left) AND Nintendo Switch (X=top), plus KEY_P
	# on keyboard (never used by any of the 32 player keys).
	_set_action_events(&"host_practice", 0.2, [
		_make_key_event(KEY_P),
		_make_joy_button_event(JOY_BUTTON_X),
		_make_joy_button_event(JOY_BUTTON_Y),
	])

	# Lock down Godot built-in UI actions to the exact same host-only inputs.
	_copy_action_events(&"host_up", &"ui_up", 0.5)
	_copy_action_events(&"host_down", &"ui_down", 0.5)
	_copy_action_events(&"host_left", &"ui_left", 0.5)
	_copy_action_events(&"host_right", &"ui_right", 0.5)
	_copy_action_events(&"host_confirm", &"ui_accept", 0.2)
	_copy_action_events(&"host_back", &"ui_cancel", 0.2)
	if InputMap.has_action(&"ui_select"):
		InputMap.action_erase_events(&"ui_select")

	_host_actions_initialized = true
	_applied_nintendo_layout = nintendo


## Updates only the face-button confirm/back bindings when the active layout
## actually changes, avoiding mid-game InputMap erasure of directional actions.
func _sync_host_face_actions() -> void:
	if not _host_actions_initialized:
		_ensure_host_actions()
		return
	var nintendo: bool = uses_nintendo_face_layout()
	if nintendo == _applied_nintendo_layout:
		return
	_applied_nintendo_layout = nintendo
	var confirm_joy: JoyButton = JOY_BUTTON_B if nintendo else JOY_BUTTON_A
	var back_joy: JoyButton = JOY_BUTTON_A if nintendo else JOY_BUTTON_B
	_set_action_events(&"host_confirm", 0.2, [
		_make_key_event(KEY_ENTER),
		_make_key_event(KEY_KP_ENTER),
		_make_joy_button_event(confirm_joy),
	])
	_set_action_events(&"host_back", 0.2, [
		_make_key_event(KEY_BACKSPACE),
		_make_joy_button_event(back_joy),
	])
	_copy_action_events(&"host_confirm", &"ui_accept", 0.2)
	_copy_action_events(&"host_back", &"ui_cancel", 0.2)


func _set_action_events(action_name: StringName, deadzone: float, events: Array[InputEvent]) -> void:
	if not InputMap.has_action(action_name):
		InputMap.add_action(action_name, deadzone)
	else:
		InputMap.action_set_deadzone(action_name, deadzone)
		InputMap.action_erase_events(action_name)
	for ev: InputEvent in events:
		InputMap.action_add_event(action_name, ev)


func _copy_action_events(src: StringName, dst: StringName, deadzone: float) -> void:
	var events: Array[InputEvent] = []
	for ev: InputEvent in InputMap.action_get_events(src):
		events.append(ev.duplicate() as InputEvent)
	_set_action_events(dst, deadzone, events)


func _make_key_event(phys_key: Key) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.device = -1
	ev.physical_keycode = phys_key
	return ev


func _make_joy_button_event(btn: JoyButton) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.device = -1
	ev.button_index = btn
	return ev


func _make_joy_axis_event(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	ev.device = -1
	ev.axis = axis
	ev.axis_value = value
	return ev


func _now_sec() -> float:
	return float(Time.get_ticks_usec()) / 1_000_000.0
