extends Node
## Tracks running party scores across mini-games using the Mario Kart-style
## points formula (game-plan Section 4e), with serialization for crash-safe
## save/continue in user://.
##
## Points formula (single source of truth):
##   With N active players, place r (1..N) earns:
##       (N - r + 1) + bonus(r)
##   where bonus(1) = +3, bonus(2) = +1, bonus(r >= 3) = 0.
##   Ties (and teams) cover their contiguous places, averaged and rounded up.
##   Spectators / sit-outs earn 0 points and are excluded from N.

signal scores_updated(round_summary: Dictionary)
signal scores_reset()

## pid (int) -> total party points (int)
var totals: Dictionary = {}

## Number of scored rounds completed in this party.
var rounds_played: int = 0

## Ordered list of scored round summaries.
var history: Array[Dictionary] = []

## Most recent round transition snapshot (used by ScoreboardScreen animations).
var last_round: Dictionary = {}


# ---------------------------------------------------------------------------
# Pure Points Formula (Section 4e)
# ---------------------------------------------------------------------------

## Points awarded for a single untied placement `place` (1-indexed) out of `player_count`.
static func points_for_place(player_count: int, place: int) -> int:
	if player_count <= 0 or place < 1 or place > player_count:
		return 0
	var base: int = player_count - place + 1
	var bonus: int = 0
	if place == 1:
		bonus = 3
	elif place == 2:
		bonus = 1
	return base + bonus


## Normalizes raw placements (pid -> rank_number, lower is better, equal = tie)
## into standard competition rankings (1, 1, 3, 4...).
static func normalize_placements(raw_placements: Dictionary) -> Dictionary:
	var groups: Array[Array] = _group_sorted_placements(raw_placements)
	var normalized: Dictionary = {}
	var next_place: int = 1
	for group: Array in groups:
		for pid_var: Variant in group:
			normalized[int(pid_var)] = next_place
		next_place += group.size()
	return normalized


## Calculates points earned for one round given `raw_placements` (pid -> rank)
## and optional `spectator_pids` (sit-outs who get 0 points and are excluded from N).
## Handles individual placements, ties, and teams (team = tie across all members).
static func calculate_round_points(
	raw_placements: Dictionary,
	spectator_pids: Array[int] = [],
) -> Dictionary:
	var points: Dictionary = {}
	var groups: Array[Array] = _group_sorted_placements(raw_placements)
	var active_count: int = 0
	for group: Array in groups:
		active_count += group.size()

	var start_place: int = 1
	for group: Array in groups:
		var k: int = group.size()
		if k <= 0:
			continue
		var sum_pts: int = 0
		for offset: int in range(k):
			sum_pts += points_for_place(active_count, start_place + offset)
		# Average across covered places and round up (exact integer ceiling division).
		@warning_ignore("integer_division")
		var each_pts: int = (sum_pts + k - 1) / k
		for pid_var: Variant in group:
			points[int(pid_var)] = each_pts
		start_place += k

	for sp: int in spectator_pids:
		if not points.has(sp):
			points[sp] = 0

	return points


## Computes standard competition ranks (1 = highest score, ties share rank)
## for a pid -> score Dictionary.
static func compute_ranks_from_scores(score_map: Dictionary) -> Dictionary:
	var pids: Array[int] = []
	for pid_var: Variant in score_map.keys():
		pids.append(int(pid_var))
	pids.sort_custom(func(a: int, b: int) -> bool:
		var sa: int = int(score_map.get(a, 0))
		var sb: int = int(score_map.get(b, 0))
		if sa != sb:
			return sa > sb
		return a < b
	)

	var ranks: Dictionary = {}
	var prev_score: int = -1
	var current_rank: int = 0
	for i: int in range(pids.size()):
		var pid: int = pids[i]
		var sc: int = int(score_map.get(pid, 0))
		if i == 0 or sc != prev_score:
			current_rank = i + 1
			prev_score = sc
		ranks[pid] = current_rank
	return ranks


# ---------------------------------------------------------------------------
# Running Party Scoreboard State
# ---------------------------------------------------------------------------

## Applies one completed mini-game round to the running totals and records
## previous/new ranks and the biggest climber for the ScoreboardScreen animation.
func apply_round_results(
	minigame_id: String,
	title: String,
	results: MinigameResults,
	all_party_pids: Array[int] = [],
) -> Dictionary:
	var participant_pids: Dictionary = {}
	for pid_var: Variant in totals.keys():
		participant_pids[int(pid_var)] = true
	for pid: int in all_party_pids:
		participant_pids[pid] = true
	if results != null:
		for pid_var: Variant in results.placements.keys():
			participant_pids[int(pid_var)] = true
		for sp: int in results.spectator_pids:
			participant_pids[sp] = true

	var prev_totals: Dictionary = {}
	for pid_var: Variant in participant_pids.keys():
		var pid: int = int(pid_var)
		prev_totals[pid] = int(totals.get(pid, 0))
	var prev_ranks: Dictionary = compute_ranks_from_scores(prev_totals)

	var raw_placements: Dictionary = results.placements if results != null else {}
	var spectators: Array[int] = results.spectator_pids.duplicate() if results != null else []
	var norm_placements: Dictionary = normalize_placements(raw_placements)
	var deltas: Dictionary = results.compute_points() if results != null else calculate_round_points(raw_placements, spectators)

	var new_totals: Dictionary = {}
	for pid_var: Variant in participant_pids.keys():
		var pid: int = int(pid_var)
		var earned: int = int(deltas.get(pid, 0))
		var updated: int = int(prev_totals.get(pid, 0)) + earned
		totals[pid] = updated
		new_totals[pid] = updated
		if not deltas.has(pid):
			deltas[pid] = 0

	var new_ranks: Dictionary = compute_ranks_from_scores(new_totals)

	var biggest_climb: int = 0
	var biggest_climber_pids: Array[int] = []
	var climbs: Dictionary = {}
	for pid_var: Variant in participant_pids.keys():
		var pid: int = int(pid_var)
		var climb: int = int(prev_ranks.get(pid, 1)) - int(new_ranks.get(pid, 1))
		climbs[pid] = climb
		if rounds_played > 0 and climb > 0:
			if climb > biggest_climb:
				biggest_climb = climb
				biggest_climber_pids = [pid]
			elif climb == biggest_climb:
				biggest_climber_pids.append(pid)
	biggest_climber_pids.sort()

	rounds_played += 1

	var summary: Dictionary = {
		"round_number": rounds_played,
		"minigame_id": minigame_id,
		"title": title,
		"is_team_game": results.is_team_game if results != null else false,
		"placements": norm_placements,
		"spectators": spectators,
		"deltas": deltas,
		"prev_totals": prev_totals,
		"new_totals": new_totals,
		"prev_ranks": prev_ranks,
		"new_ranks": new_ranks,
		"climbs": climbs,
		"biggest_climb": biggest_climb,
		"biggest_climber_pids": biggest_climber_pids,
	}

	last_round = summary
	history.append({
		"round_number": rounds_played,
		"minigame_id": minigame_id,
		"title": title,
		"placements": _int_dict_to_str(norm_placements),
		"deltas": _int_dict_to_str(deltas),
		"spectators": spectators.duplicate(),
	})

	scores_updated.emit(summary)
	return summary


func get_score(pid: int) -> int:
	return int(totals.get(pid, 0))


func ensure_players_tracked(players: Array[Player]) -> void:
	for p: Player in players:
		if not totals.has(p.pid):
			totals[p.pid] = 0


## Returns pids sorted by descending total score (tie-break by ascending pid).
func get_ranked_pids(candidate_pids: Array[int] = []) -> Array[int]:
	var pid_set: Dictionary = {}
	if candidate_pids.is_empty():
		for pid_var: Variant in totals.keys():
			pid_set[int(pid_var)] = true
		if Players != null:
			for pid: int in Players.get_joined_pids():
				pid_set[pid] = true
	else:
		for pid: int in candidate_pids:
			pid_set[pid] = true

	var out: Array[int] = []
	for pid_var: Variant in pid_set.keys():
		out.append(int(pid_var))

	out.sort_custom(func(a: int, b: int) -> bool:
		var sa: int = get_score(a)
		var sb: int = get_score(b)
		if sa != sb:
			return sa > sb
		return a < b
	)
	return out


## Returns pod totals sorted descending by total points for team rivalry display.
## Each entry: { "pod_id": int, "hat_id": String, "total": int, "player_count": int }
func get_pod_totals(players: Array[Player] = []) -> Array[Dictionary]:
	var list: Array[Player] = players
	if list.is_empty() and Players != null:
		list = Players.get_joined_players()

	var by_pod: Dictionary = {}
	for p: Player in list:
		if p.pod_id < 1:
			continue
		if not by_pod.has(p.pod_id):
			by_pod[p.pod_id] = {
				"pod_id": p.pod_id,
				"hat_id": p.hat_id,
				"total": 0,
				"player_count": 0,
			}
		var entry: Dictionary = by_pod[p.pod_id] as Dictionary
		entry["total"] = int(entry["total"]) + get_score(p.pid)
		entry["player_count"] = int(entry["player_count"]) + 1
		if String(entry["hat_id"]) == "" and p.hat_id != "":
			entry["hat_id"] = p.hat_id

	var out: Array[Dictionary] = []
	for entry_var: Variant in by_pod.values():
		out.append(entry_var as Dictionary)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta: int = int(a["total"])
		var tb: int = int(b["total"])
		if ta != tb:
			return ta > tb
		return int(a["pod_id"]) < int(b["pod_id"])
	)
	return out


func reset() -> void:
	totals.clear()
	rounds_played = 0
	history.clear()
	last_round.clear()
	scores_reset.emit()


# ---------------------------------------------------------------------------
# Serialization (for user:// crash-safe save/continue)
# ---------------------------------------------------------------------------

func to_save_dict() -> Dictionary:
	return {
		"totals": _int_dict_to_str(totals),
		"rounds_played": rounds_played,
		"history": history.duplicate(true),
	}


func from_save_dict(data: Dictionary) -> void:
	reset()
	rounds_played = int(data.get("rounds_played", 0))
	var totals_var: Variant = data.get("totals", {})
	if totals_var is Dictionary:
		totals = _str_dict_to_int(totals_var as Dictionary)
	var hist_var: Variant = data.get("history", [])
	if hist_var is Array:
		for item: Variant in (hist_var as Array):
			if item is Dictionary:
				history.append((item as Dictionary).duplicate(true))


# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------

static func _group_sorted_placements(raw_placements: Dictionary) -> Array[Array]:
	var buckets: Dictionary = {}
	for pid_var: Variant in raw_placements.keys():
		var pid: int = int(pid_var)
		var rank_val: int = int(raw_placements[pid_var])
		if not buckets.has(rank_val):
			buckets[rank_val] = []
		(buckets[rank_val] as Array).append(pid)

	var sorted_ranks: Array = buckets.keys()
	sorted_ranks.sort()

	var groups: Array[Array] = []
	for rank_var: Variant in sorted_ranks:
		var grp: Array = (buckets[rank_var] as Array).duplicate()
		grp.sort()
		groups.append(grp)
	return groups


static func _int_dict_to_str(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in d.keys():
		out[str(int(k))] = int(d[k])
	return out


static func _str_dict_to_int(d: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in d.keys():
		out[int(String(k))] = int(d[k])
	return out
