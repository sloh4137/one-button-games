class_name Player
extends RefCounted
## Identity and metadata for one joined player (persists across a whole party).

var pid: int = -1
var slot: int = -1
var pod_id: int = 0          # 1..8 for real slots, 0 for host virtual slot
var button_index: int = 0    # 0..3 within the pod
var number: int = 0          # 1..32 display number (0 for host)

var color_id: String = ""
var color: Color = Color.WHITE
var hat_id: String = ""

## Join-order indices determine scale note positions (preserved across scale changes).
var join_order: int = 0
var pod_join_order: int = 0

var is_bot: bool = false
var is_host: bool = false


func apply_to_character(character: PartyCharacter, hat_tex: Texture2D = null) -> void:
	if character == null:
		return
	character.player_color = color
	character.player_number = number
	if hat_tex != null:
		character.hat_texture = hat_tex
	elif hat_id != "":
		character.set_hat_by_name(hat_id)
	else:
		character.hat_texture = null


func to_dict() -> Dictionary:
	return {
		"pid": pid,
		"slot": slot,
		"pod_id": pod_id,
		"button_index": button_index,
		"number": number,
		"color_id": color_id,
		"color": color.to_html(false),
		"hat_id": hat_id,
		"join_order": join_order,
		"pod_join_order": pod_join_order,
		"is_bot": is_bot,
		"is_host": is_host,
	}


static func from_dict(d: Dictionary) -> Player:
	var p: Player = Player.new()
	p.pid = int(d.get("pid", -1))
	p.slot = int(d.get("slot", p.pid))
	p.pod_id = int(d.get("pod_id", 0))
	p.button_index = int(d.get("button_index", 0))
	p.number = int(d.get("number", p.slot + 1))
	p.color_id = String(d.get("color_id", ""))
	p.color = Color.html(String(d.get("color", "ffffff")))
	p.hat_id = String(d.get("hat_id", ""))
	p.join_order = int(d.get("join_order", 0))
	p.pod_join_order = int(d.get("pod_join_order", 0))
	p.is_bot = bool(d.get("is_bot", false))
	p.is_host = bool(d.get("is_host", false))
	return p
