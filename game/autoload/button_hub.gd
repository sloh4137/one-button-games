extends Node
## Aggregates all player button input sources (UDP pods and dev keyboard)
## into slots 0-31, and tracks host controller connectivity.
## Full implementation lands in G2.

const MAX_SLOTS: int = 32
const HOST_SLOT: int = 32

@warning_ignore("unused_signal")
signal slot_pressed(slot: int)
@warning_ignore("unused_signal")
signal slot_released(slot: int)


func is_held(_slot: int) -> bool:
	return false


func held_time(_slot: int) -> float:
	return 0.0
