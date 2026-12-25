class_name RhythmClock
extends Node
## Beat-accurate rhythm clock shared by all rhythm mini-games (G8).
##
## Two sync modes, completely transparent to gameplay code:
##   1. Music mode (track.stream != null): plays the AudioStream and derives
##      song time from `AudioStreamPlayer.get_playback_position() +
##      AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()`,
##      clamped monotonic so audio buffer jitter never pulls notes backward.
##   2. Synth dev mode (track.stream == null): advances a clean monotonic clock
##      at `track.bpm` and plays subtle, in-key beat ticks via `Sfx`.

signal beat_tick(beat_index: int, beat_in_bar: int)
signal half_beat_tick(eighth_index: int)
signal track_finished()

## Optional calibration offset in seconds for TV/HDMI/Bluetooth speaker latency.
## Positive values shift judged song time slightly earlier to compensate for
## delayed speakers.
@export var audio_latency_offset_sec: float = 0.0

## Plays an in-key synthesized beat pulse when no music AudioStream is attached.
@export var play_dev_metronome: bool = true

var track: RhythmTrack = null
var is_playing: bool = false
var is_finished: bool = false

var current_sec: float = 0.0
var current_beat: float = 0.0
var total_beats: float = 96.0
var end_sec: float = 60.0

var _audio_player: AudioStreamPlayer = null
var _using_audio_stream: bool = false
var _last_emitted_beat: int = -1
var _last_emitted_eighth: int = -1
var _audio_start_delay: float = 0.0


func start_clock(p_track: RhythmTrack, round_seconds: float = 60.0) -> void:
	stop_clock()
	track = p_track if p_track != null else RhythmTrack.create_default()
	total_beats = track.compute_total_beats(round_seconds)
	end_sec = maxf(track.beat_to_sec(total_beats + 2.0), minf(round_seconds, track.beat_to_sec(total_beats + 2.5)))

	current_sec = 0.0
	current_beat = track.sec_to_beat(0.0)
	_last_emitted_beat = -1
	_last_emitted_eighth = -1
	_audio_start_delay = 0.0
	is_finished = false
	is_playing = true

	_using_audio_stream = (
		track.stream != null
		and AudioServer.get_driver_name() != "Dummy"
	)

	if _using_audio_stream:
		_ensure_audio_player()
		_audio_player.stream = track.stream
		_audio_player.play(0.0)

	_check_ticks()


func stop_clock() -> void:
	is_playing = false
	if _audio_player != null and is_instance_valid(_audio_player):
		_audio_player.stop()


func get_beat_phase() -> float:
	return fposmod(current_beat, 1.0)


func get_beats_per_bar() -> int:
	return track.beats_per_bar if track != null else 4


func get_bpm() -> float:
	return track.bpm_at_beat(current_beat) if track != null else 112.0


## Advances the clock by `delta`. Call from `_physics_process` or `_process`
## (or pass deterministic deltas in headless unit tests).
func step(delta: float) -> void:
	if not is_playing or is_finished or track == null:
		return

	if _using_audio_stream and _audio_player != null and _audio_player.playing:
		var raw_pos: float = _audio_player.get_playback_position()
		var mix_lag: float = AudioServer.get_time_since_last_mix()
		var out_lat: float = AudioServer.get_output_latency()
		var synced_sec: float = raw_pos + mix_lag - out_lat - audio_latency_offset_sec
		# Keep clock strictly non-decreasing to prevent micro-jitter backwards.
		current_sec = maxf(current_sec, synced_sec)
	else:
		current_sec += maxf(0.0, delta)

	current_beat = track.sec_to_beat(current_sec)
	_check_ticks()

	if current_sec >= end_sec:
		is_finished = true
		is_playing = false
		if _audio_player != null and _audio_player.playing:
			_audio_player.stop()
		track_finished.emit()


func _check_ticks() -> void:
	var whole_beat: int = int(floor(current_beat))
	var bpb: int = get_beats_per_bar()
	while _last_emitted_beat < whole_beat:
		_last_emitted_beat += 1
		if _last_emitted_beat >= 0:
			var beat_in_bar: int = posmod(_last_emitted_beat, bpb)
			if play_dev_metronome and not _using_audio_stream:
				_play_dev_beat_pulse(beat_in_bar)
			beat_tick.emit(_last_emitted_beat, beat_in_bar)

	var whole_eighth: int = int(floor(current_beat * 2.0))
	while _last_emitted_eighth < whole_eighth:
		_last_emitted_eighth += 1
		if _last_emitted_eighth >= 0:
			half_beat_tick.emit(_last_emitted_eighth)


func _play_dev_beat_pulse(beat_in_bar: int) -> void:
	if Sfx == null:
		return
	# Classic 4/4 metronome: Beat 1 = high pitch (octave 4), Beats 2, 3, 4 = uniform lower pitch (octave 3).
	if beat_in_bar == 0:
		Sfx.play_degree(0, 4, 0.040)
	else:
		Sfx.play_degree(0, 3, 0.025)


func _ensure_audio_player() -> void:
	if _audio_player == null:
		_audio_player = AudioStreamPlayer.new()
		_audio_player.name = "RhythmMusicPlayer"
		add_child(_audio_player)
