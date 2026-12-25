@tool
class_name Playlist
extends Resource
## Ordered list of mini-games run by GameManager (game-plan Section 4d).
##
## Free play creates a 1-entry playlist and returns to the menu afterward.
## Story mode (later) creates a multi-entry playlist with optional
## `before_scene` / `after_scene` cutscene paths per entry.

@export var playlist_id: String = "free_play"
@export var title: String = "Free Play"
@export var is_story: bool = false

## Each entry is a Dictionary:
##   {
##     "minigame_id": String,
##     "options": Dictionary,
##     "before_scene": String,
##     "after_scene": String,
##   }
@export var entries: Array[Dictionary] = []


static func create_single(
	minigame_id: String,
	p_options: Dictionary = {},
	before_scene: String = "",
	after_scene: String = "",
) -> Playlist:
	var pl: Playlist = Playlist.new()
	pl.playlist_id = "free_play_%s" % minigame_id
	pl.title = "Free Play"
	pl.is_story = false
	pl.entries = [{
		"minigame_id": minigame_id,
		"options": p_options.duplicate(true),
		"before_scene": before_scene,
		"after_scene": after_scene,
	}]
	return pl


func size() -> int:
	return entries.size()


func is_empty() -> bool:
	return entries.is_empty()


func get_entry(index: int) -> Dictionary:
	if index < 0 or index >= entries.size():
		return {}
	return entries[index]


func to_save_dict() -> Dictionary:
	var saved_entries: Array[Dictionary] = []
	for e: Dictionary in entries:
		saved_entries.append({
			"minigame_id": String(e.get("minigame_id", "")),
			"options": (e.get("options", {}) as Dictionary).duplicate(true) if e.get("options", null) is Dictionary else {},
			"before_scene": String(e.get("before_scene", "")),
			"after_scene": String(e.get("after_scene", "")),
		})
	return {
		"playlist_id": playlist_id,
		"title": title,
		"is_story": is_story,
		"entries": saved_entries,
	}


static func from_save_dict(d: Dictionary) -> Playlist:
	var pl: Playlist = Playlist.new()
	pl.playlist_id = String(d.get("playlist_id", "free_play"))
	pl.title = String(d.get("title", "Free Play"))
	pl.is_story = bool(d.get("is_story", false))
	pl.entries = []
	var entries_var: Variant = d.get("entries", [])
	if entries_var is Array:
		for item: Variant in (entries_var as Array):
			if item is Dictionary:
				var e: Dictionary = item as Dictionary
				pl.entries.append({
					"minigame_id": String(e.get("minigame_id", "")),
					"options": (e.get("options", {}) as Dictionary).duplicate(true) if e.get("options", null) is Dictionary else {},
					"before_scene": String(e.get("before_scene", "")),
					"after_scene": String(e.get("after_scene", "")),
				})
	return pl
