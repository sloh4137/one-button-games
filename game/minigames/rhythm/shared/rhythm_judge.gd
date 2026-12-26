class_name RhythmJudge
extends RefCounted
## Timing-window grading and scoring shared across rhythm mini-games (G8).
##
## Hit windows are measured in SECONDS (milliseconds), NOT beats, so human
## timing feel stays consistent regardless of whether a track is 90 or 150 BPM.

enum Grade {
	NONE,
	PERFECT,
	GOOD,
	BAD,
	MISS,
	BOMB_HIT,
	BOMB_SAFE,
}

## Hit windows (absolute offset in seconds from exact note hit time).
const PERFECT_WINDOW_SEC: float = 0.065
const GOOD_WINDOW_SEC: float = 0.130
const BAD_WINDOW_SEC: float = 0.200
const BOMB_HIT_WINDOW_SEC: float = 0.145

## Score deltas per judgment (game-plan Section 6b: bomb deducts 1 point).
const POINTS_PERFECT: int = 3
const POINTS_GOOD: int = 2
const POINTS_BAD: int = 1
const POINTS_MISS: int = 0
const POINTS_BOMB_HIT: int = -1

const COLOR_PERFECT: Color = Color("#f2c94c")
const COLOR_GOOD: Color = Color("#4c9f50")
const COLOR_BAD: Color = Color("#e69a45")
const COLOR_MISS: Color = Color("#8f95a3")
const COLOR_BOMB_HIT: Color = Color("#e04538")


static func grade_log_offset(offset_sec: float) -> Grade:
	var a: float = absf(offset_sec)
	if a <= PERFECT_WINDOW_SEC:
		return Grade.PERFECT
	if a <= GOOD_WINDOW_SEC:
		return Grade.GOOD
	if a <= BAD_WINDOW_SEC:
		return Grade.BAD
	return Grade.NONE


static func is_within_bomb_window(offset_sec: float) -> bool:
	return absf(offset_sec) <= BOMB_HIT_WINDOW_SEC


static func points_for_grade(grade: Grade) -> int:
	match grade:
		Grade.PERFECT:
			return POINTS_PERFECT
		Grade.GOOD:
			return POINTS_GOOD
		Grade.BAD:
			return POINTS_BAD
		Grade.BOMB_HIT:
			return POINTS_BOMB_HIT
		_:
			return POINTS_MISS


static func label_for_grade(grade: Grade) -> String:
	match grade:
		Grade.PERFECT:
			return "PERFECT"
		Grade.GOOD:
			return "GOOD"
		Grade.BAD:
			return "BAD"
		Grade.MISS:
			return "MISS"
		Grade.BOMB_HIT:
			return "BOOM -1!"
		_:
			return ""


static func color_for_grade(grade: Grade) -> Color:
	match grade:
		Grade.PERFECT:
			return COLOR_PERFECT
		Grade.GOOD:
			return COLOR_GOOD
		Grade.BAD:
			return COLOR_BAD
		Grade.BOMB_HIT:
			return COLOR_BOMB_HIT
		_:
			return COLOR_MISS


## Evaluates a player press at `current_sec` against unresolved notes in their lane.
## `resolved_map` maps note.id -> true for notes already judged for this player.
## Returns { "matched": bool, "note": RhythmChart.Note, "grade": Grade, "points": int, "offset_sec": float }.
static func evaluate_lane_press(
	lane_notes: Array,
	resolved_map: Dictionary,
	current_sec: float,
	track: RhythmTrack,
) -> Dictionary:
	var best_note: Variant = null
	var best_abs: float = INF
	var best_offset: float = 0.0

	for n_var: Variant in lane_notes:
		var note: RhythmChart.Note = n_var as RhythmChart.Note
		if note == null or resolved_map.has(note.id):
			continue
		var note_sec: float = track.beat_to_sec(note.hit_beat)
		var offset_sec: float = current_sec - note_sec
		var abs_off: float = absf(offset_sec)
		var max_win: float = BOMB_HIT_WINDOW_SEC if note.kind == RhythmChart.NoteKind.BOMB else BAD_WINDOW_SEC
		if abs_off <= max_win and abs_off < best_abs:
			best_abs = abs_off
			best_offset = offset_sec
			best_note = note

	if best_note == null:
		return {
			"matched": false,
			"note": null,
			"grade": Grade.NONE,
			"points": 0,
			"offset_sec": 0.0,
		}

	var matched_note: RhythmChart.Note = best_note as RhythmChart.Note
	var grade: Grade = (
		Grade.BOMB_HIT
		if matched_note.kind == RhythmChart.NoteKind.BOMB
		else grade_log_offset(best_offset)
	)
	return {
		"matched": true,
		"note": matched_note,
		"grade": grade,
		"points": points_for_grade(grade),
		"offset_sec": best_offset,
	}
