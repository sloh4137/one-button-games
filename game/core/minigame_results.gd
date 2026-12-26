class_name MinigameResults
extends RefCounted
## Holds placements (ties allowed), spectators (sit-outs), and optional
## display details emitted by a Minigame when a round completes.
## Delegates point computation to Scoreboard so the formula lives in one place.

## pid (int) -> raw placement (int, 1 = best; equal values indicate a tie).
var placements: Dictionary = {}

## Players who sat this round out (e.g. partial pod in a needs_full_pods game).
## They receive 0 points and are excluded from N in the points formula.
var spectator_pids: Array[int] = []

## True for team games (a team counts as a tie across all its members' places).
var is_team_game: bool = false

## Optional per-player detail text (e.g. "0.42s", "Pod 1", "DNF").
var detail_text: Dictionary = {}

## Optional round headline shown on the Results screen.
var summary: String = ""

## True when at least one player met the stage's clear condition (used by Story Mode
## gating such as Stage 5 Flappy Sword Flying; defaults to true for standard games).
var stage_cleared: bool = true

## Optional count of players who reached the finish/clear goal.
var finisher_count: int = 0


func set_placement(pid: int, rank: int, detail: String = "") -> void:
	placements[pid] = maxi(1, rank)
	if detail != "":
		detail_text[pid] = detail


func add_spectator(pid: int) -> void:
	if not spectator_pids.has(pid) and not placements.has(pid):
		spectator_pids.append(pid)


func get_normalized_placements() -> Dictionary:
	var sb_script: Variant = load("res://autoload/scoreboard.gd")
	if sb_script != null:
		return sb_script.normalize_placements(placements)
	return placements.duplicate()


func compute_points() -> Dictionary:
	var sb_script: Variant = load("res://autoload/scoreboard.gd")
	if sb_script != null:
		return sb_script.calculate_round_points(placements, spectator_pids)
	return {}


static func from_finish_order(ordered_pids: Array[int], spectators: Array[int] = []) -> MinigameResults:
	var res: MinigameResults = MinigameResults.new()
	for i: int in range(ordered_pids.size()):
		res.placements[ordered_pids[i]] = i + 1
	for sp: int in spectators:
		res.add_spectator(sp)
	return res


## Builds results from ordered teams: each item in `ranked_team_groups` is an
## Array of pids (or a Dictionary {"rank": int, "pids": Array}) so team ties work too.
static func from_team_groups(ranked_team_groups: Array, spectators: Array[int] = []) -> MinigameResults:
	var res: MinigameResults = MinigameResults.new()
	res.is_team_game = true
	for i: int in range(ranked_team_groups.size()):
		var entry: Variant = ranked_team_groups[i]
		var rank_val: int = i + 1
		var pids: Array = []
		if entry is Dictionary:
			var d: Dictionary = entry as Dictionary
			rank_val = int(d.get("rank", i + 1))
			var p_var: Variant = d.get("pids", [])
			if p_var is Array:
				pids = p_var as Array
		elif entry is Array:
			pids = entry as Array
		for pid_var: Variant in pids:
			res.placements[int(pid_var)] = rank_val
	for sp: int in spectators:
		res.add_spectator(sp)
	return res
