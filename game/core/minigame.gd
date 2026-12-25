class_name Minigame
extends Node
## Base class every mini-game extends (game-plan Section 4b).
##
## Lifecycle driven by MinigameShell:
##   1. setup(players, options)  — called before countdown; build visuals / state.
##   2. start()                  — called right on "GO!"; begin accepting input.
##   3. bot_think(pid, delta)    — optional smarter bot logic during active play.
##   4. finish_round(results)    — emits `finished(results)` once to end the game.

signal finished(results: MinigameResults)

var active_players: Array[Player] = []
var spectator_players: Array[Player] = []
var minigame_info: MinigameInfo = null
var options: Dictionary = {}
var is_running: bool = false

var _has_finished: bool = false


## Called by MinigameShell before the countdown starts.
func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	active_players = players.duplicate()
	options = p_options.duplicate(true)
	is_running = false
	_has_finished = false


## Called by MinigameShell when the 3-2-1-GO countdown finishes.
func start() -> void:
	is_running = true


## Optional override for game-specific bot behavior (called via Players.bot_think_callback).
func bot_think(_pid: int, _delta: float) -> void:
	pass


## Converts placements in `results` to Mario Kart-style points via Scoreboard.
func calculate_points(results: MinigameResults) -> Dictionary:
	if results == null:
		return {}
	return results.compute_points()


## Finalizes the round cleanly and emits `finished` exactly once.
func finish_round(results: MinigameResults) -> void:
	if _has_finished:
		return
	_has_finished = true
	is_running = false
	var final_results: MinigameResults = results if results != null else MinigameResults.new()
	for sp: Player in spectator_players:
		final_results.add_spectator(sp.pid)
	finished.emit(final_results)
