@tool
class_name RhythmTrack
extends Resource
## Music/tempo metadata for a rhythm mini-game (game-plan Section 6b & G8).
##
## Every rhythm chart, throw arc, and pattern is authored in BEATS (not seconds).
## Dropping any music track into `stream` and setting its `bpm` (plus optional
## `first_beat_offset_sec` and `tempo_changes`) automatically adapts the entire
## rhythm engine to that song. When `stream == null`, RhythmClock runs on an
## in-key synthesized pulse at `bpm` so gameplay feels snappy during development.

@export var track_id: String = "training_beat"
@export var title: String = "Training Beat"
@export var stream: AudioStream = null
@export_range(40.0, 300.0, 0.5) var bpm: float = 180.0
## Seconds into `stream` where Beat 0 lands (skips leading silence/intro).
@export var first_beat_offset_sec: float = 0.0
@export_range(2, 12) var beats_per_bar: int = 4
## Number of intro beats to wait before the first log is thrown (2 full 4/4 measures).
@export_range(0.0, 32.0, 1.0) var count_in_beats: float = 8.0
## Explicit length in beats; 0.0 computes length from round_seconds (or stream length).
@export_range(0.0, 1024.0, 1.0) var total_beats: float = 0.0
## Optional mid-song tempo shifts: Array of { "beat": float, "bpm": float },
## sorted by beat ascending. Leave empty for constant-BPM tracks.
@export var tempo_changes: Array[Dictionary] = []


static func create_default(p_bpm: float = 180.0, p_beats_per_bar: int = 4, p_count_in_beats: float = 8.0) -> RhythmTrack:
	var t: RhythmTrack = RhythmTrack.new()
	t.bpm = clampf(p_bpm, 40.0, 300.0)
	t.beats_per_bar = maxi(2, p_beats_per_bar)
	t.count_in_beats = maxf(0.0, p_count_in_beats)
	return t


func _sorted_segments() -> Array[Dictionary]:
	var segs: Array[Dictionary] = [{ "beat": 0.0, "bpm": maxf(40.0, bpm) }]
	if tempo_changes.is_empty():
		return segs
	var extras: Array[Dictionary] = []
	for item: Dictionary in tempo_changes:
		var b: float = float(item.get("beat", 0.0))
		var seg_bpm: float = maxf(40.0, float(item.get("bpm", bpm)))
		if b > 0.0:
			extras.append({ "beat": b, "bpm": seg_bpm })
	extras.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["beat"]) < float(b["beat"])
	)
	for ex: Dictionary in extras:
		segs.append(ex)
	return segs


func bpm_at_beat(beat: float) -> float:
	var segs: Array[Dictionary] = _sorted_segments()
	var active_bpm: float = float(segs[0]["bpm"])
	for seg: Dictionary in segs:
		if beat >= float(seg["beat"]):
			active_bpm = float(seg["bpm"])
		else:
			break
	return active_bpm


func sec_per_beat_at(beat: float) -> float:
	return 60.0 / maxf(40.0, bpm_at_beat(beat))


## Converts a beat position to song time in seconds (including `first_beat_offset_sec`).
func beat_to_sec(beat: float) -> float:
	var segs: Array[Dictionary] = _sorted_segments()
	if beat <= 0.0:
		return first_beat_offset_sec + beat * (60.0 / float(segs[0]["bpm"]))

	var sec: float = first_beat_offset_sec
	for i: int in range(segs.size()):
		var cur_beat: float = float(segs[i]["beat"])
		var cur_bpm: float = float(segs[i]["bpm"])
		var next_beat: float = float(segs[i + 1]["beat"]) if (i + 1 < segs.size()) else INF
		if beat <= next_beat:
			sec += (beat - cur_beat) * (60.0 / cur_bpm)
			return sec
		sec += (next_beat - cur_beat) * (60.0 / cur_bpm)
	return sec


## Converts a song timestamp in seconds back into exact floating-point beats.
func sec_to_beat(sec: float) -> float:
	var segs: Array[Dictionary] = _sorted_segments()
	var rel_sec: float = sec - first_beat_offset_sec
	if rel_sec <= 0.0:
		return rel_sec * (float(segs[0]["bpm"]) / 60.0)

	var acc_sec: float = 0.0
	for i: int in range(segs.size()):
		var cur_beat: float = float(segs[i]["beat"])
		var cur_bpm: float = float(segs[i]["bpm"])
		var spb: float = 60.0 / cur_bpm
		if i + 1 < segs.size():
			var next_beat: float = float(segs[i + 1]["beat"])
			var seg_dur: float = (next_beat - cur_beat) * spb
			if rel_sec <= acc_sec + seg_dur:
				return cur_beat + (rel_sec - acc_sec) / spb
			acc_sec += seg_dur
		else:
			return cur_beat + (rel_sec - acc_sec) / spb
	return 0.0


## Computes total playable beats for a round, respecting explicit `total_beats`,
## `fallback_seconds` (e.g. 60s or 30s practice; <= 0 uses full stream length),
## and attached `stream` length.
func compute_total_beats(fallback_seconds: float = 60.0) -> float:
	var target_sec: float = fallback_seconds
	if stream != null:
		var stream_len: float = stream.get_length()
		if stream_len > 1.0:
			target_sec = stream_len if target_sec <= 0.0 else minf(target_sec, stream_len)
	if target_sec <= 0.0:
		target_sec = 60.0
	target_sec = maxf(8.0, target_sec)
	if total_beats > 0.0:
		var cap_beats: float = sec_to_beat(target_sec)
		return minf(total_beats, cap_beats)
	return maxf(count_in_beats + 8.0, floorf(sec_to_beat(target_sec)))
