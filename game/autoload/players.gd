extends Node
## Manages joined players, slot-to-player identity (color, pod hat, number,
## scale note), full-pod tracking, and bot simulation.
## Full implementation lands in G3.

@warning_ignore("unused_signal")
signal player_joined(pid: int)
@warning_ignore("unused_signal")
signal player_pressed(pid: int)
@warning_ignore("unused_signal")
signal player_released(pid: int)


func is_held(_pid: int) -> bool:
	return false


func held_time(_pid: int) -> float:
	return 0.0
