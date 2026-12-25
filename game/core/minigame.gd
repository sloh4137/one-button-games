class_name Minigame
extends Node
## Base class every mini-game extends (game-plan Section 4b).
##
## Lifecycle driven by MinigameShell:
##   1. setup(players, options)  — called before Ready Check; build visuals / state.
##   2. enter_ready_mode()       — called during Ready Check; players can preview their
##                                 in-game action in place while standing idle.
##   3. exit_ready_mode()        — called when Ready Check transitions to Countdown.
##   4. start()                  — called right on "GO!"; begin live round.
##   5. bot_think(pid, delta)    — optional smarter bot logic during active play.
##   6. finish_round(results)    — emits `finished(results)` once to end the game.

signal finished(results: MinigameResults)

var active_players: Array[Player] = []
var spectator_players: Array[Player] = []
var minigame_info: MinigameInfo = null
var options: Dictionary = {}
var is_running: bool = false
var is_in_ready_mode: bool = false

var _has_finished: bool = false


## Called by MinigameShell before the Ready Check / Countdown starts.
func setup(players: Array[Player], p_options: Dictionary = {}) -> void:
	active_players = players.duplicate()
	options = p_options.duplicate(true)
	is_running = false
	is_in_ready_mode = false
	_has_finished = false


## Called by MinigameShell when the overlaid Ready Check begins.
## Override to let players practice their in-game action in place (starting idle).
func enter_ready_mode() -> void:
	is_in_ready_mode = true


## Called by MinigameShell when leaving Ready Check to begin the 3-2-1 countdown.
func exit_ready_mode() -> void:
	is_in_ready_mode = false


## Returns true if this mini-game already plays its own musical feedback for player
## actions during Ready Check (so MinigameShell does not double-trigger audio).
func handles_ready_audio() -> bool:
	return false


## Returns where player `pid`'s starting character sits on screen (1920x1080 layout
## coordinates) so MinigameShell can center the translucent Ready square over them:
##   { "center": Vector2, "size": float, "bounds": Rect2 }
## Return an empty Dictionary to fall back to a centered screen grid.
func get_player_ready_anchor(_pid: int) -> Dictionary:
	return {}


## Called by MinigameShell when the 3-2-1-GO countdown finishes.
func start() -> void:
	is_in_ready_mode = false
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
