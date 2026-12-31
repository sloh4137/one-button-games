extends Node
## Explicit registry of all available MinigameInfo resources (game-plan Section 4a).
## Scanning directories at runtime is fragile in exported builds, so mini-games
## are listed here explicitly in display order.

const MINIGAME_PATHS: Array[String] = [
	"res://minigames/runner/runner_rows/info.tres",
	"res://minigames/rhythm/cutting_logs/info.tres",
	"res://minigames/reaction/blocking_arrows/info.tres",
	"res://minigames/rhythm/cultivating_qi/info.tres",
	"res://minigames/flappy_sword/info.tres",
	"res://minigames/pod_platformer/target_arena/info.tres",
	"res://minigames/pod_platformer/arena_waves/info.tres",
	"res://minigames/pod_platformer/arena_boss/info.tres",
	"res://minigames/pod_platformer/basketball/info_1v1.tres",
	"res://minigames/pod_platformer/basketball/info_2v2.tres",
	"res://minigames/press_to_win/info.tres",
	"res://minigames/press_to_win/info_team.tres",
]

var _loaded: bool = false
var _entries: Array[MinigameInfo] = []
var _by_id: Dictionary = {}


func _ready() -> void:
	_ensure_loaded()


func reload() -> void:
	_loaded = false
	_entries.clear()
	_by_id.clear()
	_ensure_loaded()


func get_all() -> Array[MinigameInfo]:
	_ensure_loaded()
	return _entries.duplicate()


func get_by_id(minigame_id: String) -> MinigameInfo:
	_ensure_loaded()
	return _by_id.get(minigame_id, null) as MinigameInfo


func has_id(minigame_id: String) -> bool:
	_ensure_loaded()
	return _by_id.has(minigame_id)


func check_eligibility(info: MinigameInfo) -> Dictionary:
	if info == null:
		return {"eligible": false, "reason": "Missing mini-game info", "pods_badge": ""}
	var joined_count: int = Players.get_joined_count() if Players != null else 0
	var full_pod_count: int = Players.get_full_pods().size() if Players != null else 0
	return info.check_eligibility(joined_count, full_pod_count)


func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_entries.clear()
	_by_id.clear()
	for path: String in MINIGAME_PATHS:
		if not ResourceLoader.exists(path):
			push_warning("MinigameRegistry: Missing resource at '%s'" % path)
			continue
		var res: Resource = load(path)
		if res is MinigameInfo:
			var info: MinigameInfo = res as MinigameInfo
			if info.id == "":
				push_warning("MinigameRegistry: Resource at '%s' has empty id" % path)
				continue
			_entries.append(info)
			_by_id[info.id] = info
		else:
			push_warning("MinigameRegistry: '%s' is not a MinigameInfo resource" % path)
