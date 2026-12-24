@tool
class_name MinigameInfo
extends Resource
## Metadata and configuration for a single mini-game (game-plan Section 4a).
## One .tres resource per mini-game, registered explicitly in MinigameRegistry.

enum LayoutType {
	SHARED,
	SPLIT,
	TEAMS,
}

enum NoteModeOverride {
	USE_GLOBAL = -1,
	PER_PLAYER = 0,
	PER_POD = 1,
}

@export var id: String = ""
@export var title: String = ""
@export var tagline: String = ""
@export_multiline var how_to_play: String = ""
@export var icon: Texture2D = null
@export var title_card: Texture2D = null
@export var scene: PackedScene = null
@export_range(1, 32) var min_players: int = 1
@export_range(1, 32) var max_players: int = 32
@export var layout: LayoutType = LayoutType.SHARED
@export_range(1, 16) var team_size: int = 4
@export var needs_full_pods: bool = false
@export_range(1, 8) var min_pods: int = 2
@export var allows_host_player: bool = true
@export var scale: MusicScale = null
@export var note_mode: NoteModeOverride = NoteModeOverride.USE_GLOBAL
@export_range(0.0, 600.0, 1.0) var round_seconds: float = 60.0
@export var default_options: Dictionary = {}


func layout_label() -> String:
	match layout:
		LayoutType.SPLIT:
			return "Split Screen"
		LayoutType.TEAMS:
			return "Teams (%dv%d)" % [team_size, team_size]
		_:
			return "Shared Screen"


## Evaluates whether the current party roster can launch this mini-game.
## Returns { "eligible": bool, "reason": String, "pods_badge": String }.
func check_eligibility(joined_count: int, full_pod_count: int) -> Dictionary:
	return evaluate_eligibility(
		joined_count,
		full_pod_count,
		min_players,
		max_players,
		needs_full_pods,
		min_pods,
	)


static func evaluate_eligibility(
	joined_count: int,
	full_pod_count: int,
	p_min_players: int,
	p_max_players: int,
	p_needs_full_pods: bool,
	p_min_pods: int,
) -> Dictionary:
	var pods_badge: String = ""
	if p_needs_full_pods:
		var plural: String = "pod" if full_pod_count == 1 else "pods"
		pods_badge = "%d full %s (need %d+)" % [full_pod_count, plural, p_min_pods]
		if full_pod_count < p_min_pods:
			return {
				"eligible": false,
				"reason": "Needs at least %d full pods (%d joined)" % [p_min_pods, full_pod_count],
				"pods_badge": pods_badge,
			}
		var active_count: int = full_pod_count * 4
		if active_count < p_min_players:
			return {
				"eligible": false,
				"reason": "Needs at least %d full-pod players (%d ready)" % [p_min_players, active_count],
				"pods_badge": pods_badge,
			}
		if active_count > p_max_players:
			return {
				"eligible": false,
				"reason": "Supports at most %d players (%d in full pods)" % [p_max_players, active_count],
				"pods_badge": pods_badge,
			}
		return {
			"eligible": true,
			"reason": "",
			"pods_badge": "%d full %s" % [full_pod_count, plural],
		}

	if joined_count < p_min_players:
		return {
			"eligible": false,
			"reason": "Needs at least %d player%s (%d joined)" % [p_min_players, "" if p_min_players == 1 else "s", joined_count],
			"pods_badge": pods_badge,
		}
	if joined_count > p_max_players:
		return {
			"eligible": false,
			"reason": "Supports at most %d players (%d joined)" % [p_max_players, joined_count],
			"pods_badge": pods_badge,
		}
	return {
		"eligible": true,
		"reason": "",
		"pods_badge": pods_badge,
	}


## Splits joined players into active participants and spectators.
## For needs_full_pods games, only members of full pods (4/4) participate;
## everyone else sits out as a spectator (0 points that round).
func split_participants(all_players: Array[Player], full_pods: Array[int]) -> Dictionary:
	var active: Array[Player] = []
	var spectators: Array[Player] = []
	if not needs_full_pods:
		for p: Player in all_players:
			active.append(p)
		return {"active": active, "spectators": spectators}

	var full_set: Dictionary = {}
	for pod_id: int in full_pods:
		full_set[pod_id] = true

	for p: Player in all_players:
		if full_set.has(p.pod_id):
			active.append(p)
		else:
			spectators.append(p)

	return {"active": active, "spectators": spectators}
