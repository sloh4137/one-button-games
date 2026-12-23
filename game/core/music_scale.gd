@tool
class_name MusicScale
extends Resource
## Musical scale definition and pitch math for player notes and game audio.
##
## Players keep their (degree, octave) position in the scale across games;
## switching scales changes everyone's pitches while preserving chord shapes.

enum NoteMode {
	PER_PLAYER,
	PER_POD,
}

const HOST_SLOT: int = 32
const SLOTS_PER_POD: int = 4

## Middle octave first, then up, down, up (keeps notes between ~130 Hz and ~2 kHz).
const OCTAVE_ORDER: Array[int] = [4, 5, 3, 6]

const NOTE_NAMES: Array[String] = [
	"C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B",
]

const PRESET_ORDER: Array[String] = [
	"major",
	"natural_minor",
	"major_pentatonic",
	"minor_pentatonic",
	"blues",
	"mixolydian",
	"whole_tone",
]

const PRESETS: Dictionary = {
	"major": [0, 2, 4, 5, 7, 9, 11],
	"natural_minor": [0, 2, 3, 5, 7, 8, 10],
	"major_pentatonic": [0, 2, 4, 7, 9],
	"minor_pentatonic": [0, 3, 5, 7, 10],
	"blues": [0, 3, 5, 6, 7, 10],
	"mixolydian": [0, 2, 4, 5, 7, 9, 10],
	"whole_tone": [0, 2, 4, 6, 8, 10],
}

const PRESET_LABELS: Dictionary = {
	"major": "Major",
	"natural_minor": "Natural Minor",
	"major_pentatonic": "Major Pentatonic",
	"minor_pentatonic": "Minor Pentatonic",
	"blues": "Blues",
	"mixolydian": "Mixolydian",
	"whole_tone": "Whole Tone",
}

@export var scale_name: String = "Major"
@export_range(0, 11) var root: int = 0
@export var steps: PackedInt32Array = PackedInt32Array([0, 2, 4, 5, 7, 9, 11])


static func preset(preset_id: String, root_note: int = 0) -> MusicScale:
	var scale: MusicScale = MusicScale.new()
	var key: String = preset_id if PRESETS.has(preset_id) else "major"
	scale.scale_name = String(PRESET_LABELS.get(key, "Major"))
	scale.root = posmod(root_note, 12)
	scale.steps = PackedInt32Array(PRESETS[key] as Array)
	return scale


static func preset_ids() -> Array[String]:
	return PRESET_ORDER.duplicate()


static func midi_to_hz(midi: int) -> float:
	return 440.0 * pow(2.0, float(midi - 69) / 12.0)


static func midi_to_note_name(midi: int) -> String:
	var note_idx: int = posmod(midi, 12)
	var oct: int = floori(float(midi) / 12.0) - 1
	return "%s%d" % [NOTE_NAMES[note_idx], oct]


func degree_to_midi(degree: int, octave: int = 4) -> int:
	var length: int = steps.size()
	if length <= 0:
		return 12 * (octave + 1) + posmod(root, 12)
	var oct_shift: int = floori(float(degree) / float(length))
	var idx: int = posmod(degree, length)
	return 12 * (octave + 1 + oct_shift) + posmod(root, 12) + steps[idx]


func degree_to_hz(degree: int, octave: int = 4) -> float:
	return midi_to_hz(degree_to_midi(degree, octave))


func degree_to_note_name(degree: int, octave: int = 4) -> String:
	return midi_to_note_name(degree_to_midi(degree, octave))


## Returns the scale degree closest to a perfect 5th (7 semitones above root).
func fifth_degree() -> int:
	if steps.is_empty():
		return 0
	var best_idx: int = 0
	var best_dist: int = 999
	for i: int in range(steps.size()):
		var dist: int = absi(steps[i] - 7)
		if dist < best_dist:
			best_dist = dist
			best_idx = i
	return best_idx


## Maps a slot index (0-31, or HOST_SLOT = 32) to Vector2i(degree, octave).
@warning_ignore("integer_division")
func position_for_slot(slot: int, mode: NoteMode = NoteMode.PER_PLAYER) -> Vector2i:
	if slot == HOST_SLOT:
		return Vector2i(0, 6)
	var length: int = maxi(1, steps.size())
	var clamped_slot: int = maxi(0, slot)
	if mode == NoteMode.PER_POD:
		var pod_idx: int = clamped_slot / SLOTS_PER_POD
		var btn_idx: int = posmod(clamped_slot, SLOTS_PER_POD)
		return Vector2i(posmod(pod_idx, length), OCTAVE_ORDER[btn_idx])
	var degree: int = posmod(clamped_slot, length)
	var oct_idx: int = posmod(clamped_slot / length, OCTAVE_ORDER.size())
	return Vector2i(degree, OCTAVE_ORDER[oct_idx])


func slot_to_midi(slot: int, mode: NoteMode = NoteMode.PER_PLAYER) -> int:
	var pos: Vector2i = position_for_slot(slot, mode)
	return degree_to_midi(pos.x, pos.y)


func slot_to_hz(slot: int, mode: NoteMode = NoteMode.PER_PLAYER) -> float:
	return midi_to_hz(slot_to_midi(slot, mode))


func slot_to_note_name(slot: int, mode: NoteMode = NoteMode.PER_PLAYER) -> String:
	return midi_to_note_name(slot_to_midi(slot, mode))


func display_name() -> String:
	return "%s %s" % [NOTE_NAMES[posmod(root, 12)], scale_name]
