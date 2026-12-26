extends Node
## Generates polyphonic musical notes and in-key game sounds using an
## AudioStreamGenerator with soft click-free envelopes and voice limiting.

const MIX_RATE: float = 44100.0
const BUFFER_LENGTH_SEC: float = 0.05
const MAX_VOICES: int = 12
const ATTACK_SEC: float = 0.005
const DEFAULT_RELEASE_SEC: float = 0.15
const SHORT_HOLD_SEC: float = 0.045
const MAX_SUSTAIN_SEC: float = 4.0
const VOICE_GAIN: float = 0.24

signal scale_changed(scale: MusicScale)
signal note_mode_changed(mode: MusicScale.NoteMode)

var current_scale: MusicScale = MusicScale.preset("major", 0)
var note_mode: MusicScale.NoteMode = MusicScale.NoteMode.PER_PLAYER
var muted: bool = false

var _player: AudioStreamPlayer = null
var _playback: AudioStreamGeneratorPlayback = null
var _voices: Array[Voice] = []


class Voice extends RefCounted:
	var owner_id: int = -1
	var midi: int = 60
	var start_freq_hz: float = 261.6256
	var end_freq_hz: float = 261.6256
	var slide_dur_sec: float = 0.0
	var phase: float = 0.0
	var age_sec: float = 0.0
	var delay_sec: float = 0.0
	var auto_release_sec: float = SHORT_HOLD_SEC
	var release_start_sec: float = -1.0
	var release_dur_sec: float = DEFAULT_RELEASE_SEC
	var gain: float = 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_audio_stream()


func _process(_delta: float) -> void:
	_fill_audio_buffer()


func set_scale(scale: MusicScale) -> void:
	if scale == null:
		current_scale = MusicScale.preset("major", 0)
	else:
		current_scale = scale
	scale_changed.emit(current_scale)


func set_scale_preset(preset_id: String, root_note: int = 0) -> void:
	set_scale(MusicScale.preset(preset_id, root_note))


func set_note_mode(mode: MusicScale.NoteMode) -> void:
	if note_mode == mode:
		return
	note_mode = mode
	note_mode_changed.emit(note_mode)


func toggle_note_mode() -> MusicScale.NoteMode:
	var next_mode: MusicScale.NoteMode = (
		MusicScale.NoteMode.PER_POD
		if note_mode == MusicScale.NoteMode.PER_PLAYER
		else MusicScale.NoteMode.PER_PLAYER
	)
	set_note_mode(next_mode)
	return note_mode


func get_slot_midi(slot: int) -> int:
	if Players != null and Players.has_player(slot):
		return Players.get_player_midi(slot, current_scale, int(note_mode))
	return current_scale.slot_to_midi(slot, note_mode)


func get_slot_hz(slot: int) -> float:
	return MusicScale.midi_to_hz(get_slot_midi(slot))


func get_slot_note_name(slot: int) -> String:
	return MusicScale.midi_to_note_name(get_slot_midi(slot))


## Plays a short percussive note for a player/slot.
func play_note(pid: int) -> void:
	var midi: int = get_slot_midi(pid)
	_trigger_voice(pid, midi, SHORT_HOLD_SEC, DEFAULT_RELEASE_SEC, 1.0)


## Starts a sustained note for a player/slot (call note_off(pid) on release).
func note_on(pid: int) -> void:
	var midi: int = get_slot_midi(pid)
	_trigger_voice(pid, midi, MAX_SUSTAIN_SEC, DEFAULT_RELEASE_SEC, 1.0)


## Releases a sustained note started with note_on(pid).
func note_off(pid: int) -> void:
	for v: Voice in _voices:
		if v.owner_id == pid and v.release_start_sec < 0.0:
			v.release_start_sec = maxf(v.age_sec, SHORT_HOLD_SEC)


## Plays an arbitrary scale degree + octave for game UI / events.
func play_degree(degree: int, octave: int = 4, hold_sec: float = SHORT_HOLD_SEC, delay_sec: float = 0.0) -> void:
	var midi: int = current_scale.degree_to_midi(degree, octave)
	_trigger_voice(-1, midi, hold_sec, DEFAULT_RELEASE_SEC, 1.0, delay_sec)


## Countdown beep: root (3-2-1), then 5th an octave up for GO.
func play_countdown_tick(is_go: bool = false) -> void:
	if is_go:
		play_degree(current_scale.fifth_degree(), 5, 0.14)
	else:
		play_degree(0, 4, 0.07)


## Low root with a downward pitch slide (for hits or stumbles).
func play_hit() -> void:
	var start_midi: int = current_scale.degree_to_midi(0, 3)
	var end_midi: int = start_midi - 7
	var v: Voice = _trigger_voice(-1, start_midi, 0.08, 0.18, 1.0)
	v.end_freq_hz = MusicScale.midi_to_hz(end_midi)
	v.slide_dur_sec = 0.22


## Deep resonant bass roar with downward pitch slides (used for giant monster reveals).
func play_monster_roar() -> void:
	var root_low: int = current_scale.degree_to_midi(0, 2)
	var v1: Voice = _trigger_voice(-1, root_low + 7, 0.42, 0.55, 1.15, 0.0)
	v1.end_freq_hz = MusicScale.midi_to_hz(root_low - 5)
	v1.slide_dur_sec = 0.85
	var v2: Voice = _trigger_voice(-1, root_low + 1, 0.48, 0.62, 1.10, 0.04)
	v2.end_freq_hz = MusicScale.midi_to_hz(root_low - 9)
	v2.slide_dur_sec = 0.92
	var v3: Voice = _trigger_voice(-1, root_low + 12, 0.28, 0.42, 0.85, 0.08)
	v3.end_freq_hz = MusicScale.midi_to_hz(root_low)
	v3.slide_dur_sec = 0.65


## Quick arpeggiated run up the active scale.
func play_winner_jingle() -> void:
	var count: int = mini(current_scale.steps.size(), 5)
	for i: int in range(count):
		play_degree(i, 4, 0.06, float(i) * 0.075)
	play_degree(0, 5, 0.22, float(count) * 0.075)


func active_voice_count() -> int:
	return _voices.size()


func _setup_audio_stream() -> void:
	if AudioServer.get_driver_name() == "Dummy":
		return
	_player = AudioStreamPlayer.new()
	_player.name = "SynthPlayer"
	var generator: AudioStreamGenerator = AudioStreamGenerator.new()
	generator.mix_rate = MIX_RATE
	generator.buffer_length = BUFFER_LENGTH_SEC
	_player.stream = generator
	add_child(_player)
	_player.play()
	_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback


func _trigger_voice(
	owner_id: int,
	midi: int,
	auto_release_sec: float,
	release_dur_sec: float,
	gain: float,
	delay_sec: float = 0.0,
) -> Voice:
	# If this exact note (or same sustained owner) is already active without a delay,
	# restart it instead of stacking duplicate voices.
	if delay_sec <= 0.0:
		for i: int in range(_voices.size() - 1, -1, -1):
			var existing: Voice = _voices[i]
			if existing.delay_sec > 0.0:
				continue
			var same_owner: bool = owner_id >= 0 and existing.owner_id == owner_id
			var same_midi: bool = existing.midi == midi
			if same_owner or same_midi:
				_voices.remove_at(i)

	while _voices.size() >= MAX_VOICES:
		_voices.pop_front()

	var v: Voice = Voice.new()
	v.owner_id = owner_id
	v.midi = midi
	v.start_freq_hz = MusicScale.midi_to_hz(midi)
	v.end_freq_hz = v.start_freq_hz
	v.delay_sec = delay_sec
	v.auto_release_sec = auto_release_sec
	v.release_dur_sec = maxf(0.01, release_dur_sec)
	v.gain = gain
	_voices.append(v)
	return v


func _fill_audio_buffer() -> void:
	if _playback == null:
		return
	var frames_available: int = _playback.get_frames_available()
	if frames_available <= 0:
		return

	if muted or _voices.is_empty():
		for _i: int in range(frames_available):
			_playback.push_frame(Vector2.ZERO)
		return

	var dt: float = 1.0 / MIX_RATE
	var any_finished: bool = false

	for _i: int in range(frames_available):
		var mix: float = 0.0
		for v: Voice in _voices:
			if v.delay_sec > 0.0:
				v.delay_sec -= dt
				continue

			v.age_sec += dt
			if v.release_start_sec < 0.0 and v.age_sec >= v.auto_release_sec:
				v.release_start_sec = v.age_sec

			var env: float = 1.0
			if v.age_sec < ATTACK_SEC:
				env = v.age_sec / ATTACK_SEC
			if v.release_start_sec >= 0.0 and v.age_sec >= v.release_start_sec:
				var rel_elapsed: float = v.age_sec - v.release_start_sec
				if rel_elapsed >= v.release_dur_sec:
					any_finished = true
					continue
				var rel_t: float = 1.0 - (rel_elapsed / v.release_dur_sec)
				env *= rel_t * rel_t

			var freq: float = v.start_freq_hz
			if v.slide_dur_sec > 0.0:
				var slide_t: float = clampf(v.age_sec / v.slide_dur_sec, 0.0, 1.0)
				freq = lerpf(v.start_freq_hz, v.end_freq_hz, slide_t)

			v.phase = fmod(v.phase + freq * dt, 1.0)
			# Warm triangle wave with a touch of soft square harmonic so notes cut through TV speakers.
			var tri: float = 1.0 - 4.0 * absf(v.phase - 0.5)
			var sq: float = 1.0 if v.phase < 0.5 else -1.0
			var sample: float = (tri * 0.85 + sq * 0.15) * env * v.gain * VOICE_GAIN
			mix += sample

		var out: float = tanh(mix)
		_playback.push_frame(Vector2(out, out))

	if any_finished:
		for idx: int in range(_voices.size() - 1, -1, -1):
			var v: Voice = _voices[idx]
			if v.release_start_sec >= 0.0 and (v.age_sec - v.release_start_sec) >= v.release_dur_sec:
				_voices.remove_at(idx)
