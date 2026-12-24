@tool
extends EditorScript
## G2 automated self-check for MusicScale pitch math, scale presets, and slot mapping.
##
## Usage in Godot:
##   Open this script in the Godot Script Editor and press Ctrl+Shift+X (Cmd+Shift+X on macOS).

var _failures: int = 0


func _run() -> void:
	_failures = 0
	_test_reference_pitches()
	_test_all_presets()
	_test_transposed_roots()
	_test_slot_mapping()
	_test_host_slot()

	if _failures == 0:
		print("test_music_scale: ALL CHECKS PASSED")
	else:
		push_error("test_music_scale: %d CHECK(S) FAILED" % _failures)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("FAIL: %s" % msg)


func _expect_approx(actual: float, expected: float, tol: float, label: String) -> void:
	_expect(absf(actual - expected) <= tol, "%s: expected %.4f +- %.4f, got %.4f" % [label, expected, tol, actual])


func _test_reference_pitches() -> void:
	var c_major: MusicScale = MusicScale.preset("major", 0)
	_expect(c_major.degree_to_midi(0, 4) == 60, "C4 should be MIDI 60")
	_expect(c_major.degree_to_midi(5, 4) == 69, "A4 should be MIDI 69")
	_expect_approx(MusicScale.midi_to_hz(69), 440.0, 0.0001, "A4 Hz")
	_expect_approx(c_major.degree_to_hz(5, 4), 440.0, 0.0001, "C major degree 5 oct 4 (A4)")
	_expect_approx(c_major.degree_to_hz(0, 4), 261.6256, 0.01, "C4 Hz")
	_expect_approx(c_major.degree_to_hz(0, 5), 523.2511, 0.01, "C5 Hz")
	_expect_approx(c_major.degree_to_hz(0, 3), 130.8128, 0.01, "C3 Hz")
	_expect(MusicScale.midi_to_note_name(60) == "C4", "MIDI 60 -> C4")
	_expect(MusicScale.midi_to_note_name(69) == "A4", "MIDI 69 -> A4")


func _test_all_presets() -> void:
	var expected_notes: Dictionary = {
		"major": ["C4", "D4", "E4", "F4", "G4", "A4", "B4"],
		"natural_minor": ["C4", "D4", "D#4", "F4", "G4", "G#4", "A#4"],
		"major_pentatonic": ["C4", "D4", "E4", "G4", "A4"],
		"minor_pentatonic": ["C4", "D#4", "F4", "G4", "A#4"],
		"blues": ["C4", "D#4", "F4", "F#4", "G4", "A#4"],
		"mixolydian": ["C4", "D4", "E4", "F4", "G4", "A4", "A#4"],
		"whole_tone": ["C4", "D4", "E4", "F#4", "G#4", "A#4"],
	}
	for preset_id: String in expected_notes.keys():
		var scale: MusicScale = MusicScale.preset(preset_id, 0)
		var want: Array = expected_notes[preset_id] as Array
		_expect(scale.steps.size() == want.size(), "%s length mismatch" % preset_id)
		for i: int in range(want.size()):
			var got_name: String = scale.degree_to_note_name(i, 4)
			_expect(got_name == String(want[i]), "%s[%d]: expected %s, got %s" % [preset_id, i, want[i], got_name])


func _test_transposed_roots() -> void:
	# D minor pentatonic: D4 F4 G4 A4 C5
	var d_min_pent: MusicScale = MusicScale.preset("minor_pentatonic", 2)
	var want_d: Array[String] = ["D4", "F4", "G4", "A4", "C5"]
	for i: int in range(want_d.size()):
		var got: String = d_min_pent.degree_to_note_name(i, 4)
		_expect(got == want_d[i], "D minor pentatonic[%d]: expected %s, got %s" % [i, want_d[i], got])
	_expect_approx(d_min_pent.degree_to_hz(3, 4), 440.0, 0.0001, "D minor pentatonic degree 3 = A4 (440 Hz)")

	# G mixolydian: G4 A4 B4 C5 D5 E5 F5
	var g_mix: MusicScale = MusicScale.preset("mixolydian", 7)
	var want_g: Array[String] = ["G4", "A4", "B4", "C5", "D5", "E5", "F5"]
	for i: int in range(want_g.size()):
		var got: String = g_mix.degree_to_note_name(i, 4)
		_expect(got == want_g[i], "G mixolydian[%d]: expected %s, got %s" % [i, want_g[i], got])


func _test_slot_mapping() -> void:
	var c_major: MusicScale = MusicScale.preset("major", 0)
	# PER_PLAYER: slots 0-6 = C4..B4, slots 7-13 = C5..B5, slot 14 = C3, slot 21 = C6
	_expect(c_major.slot_to_note_name(0, MusicScale.NoteMode.PER_PLAYER) == "C4", "PER_PLAYER slot 0 = C4")
	_expect(c_major.slot_to_note_name(5, MusicScale.NoteMode.PER_PLAYER) == "A4", "PER_PLAYER slot 5 = A4")
	_expect(c_major.slot_to_note_name(7, MusicScale.NoteMode.PER_PLAYER) == "C5", "PER_PLAYER slot 7 = C5")
	_expect(c_major.slot_to_note_name(14, MusicScale.NoteMode.PER_PLAYER) == "C3", "PER_PLAYER slot 14 = C3")
	_expect(c_major.slot_to_note_name(21, MusicScale.NoteMode.PER_PLAYER) == "C6", "PER_PLAYER slot 21 = C6")

	# PER_POD: Pod 1 (0-3) = C4, C5, C3, C6; Pod 2 (4-7) = D4, D5, D3, D6; Pod 8 (28-31) wraps to C
	var want_pod1: Array[String] = ["C4", "C5", "C3", "C6"]
	var want_pod2: Array[String] = ["D4", "D5", "D3", "D6"]
	for b: int in range(4):
		_expect(c_major.slot_to_note_name(b, MusicScale.NoteMode.PER_POD) == want_pod1[b], "PER_POD pod 1 btn %d" % b)
		_expect(c_major.slot_to_note_name(4 + b, MusicScale.NoteMode.PER_POD) == want_pod2[b], "PER_POD pod 2 btn %d" % b)
		_expect(c_major.slot_to_note_name(28 + b, MusicScale.NoteMode.PER_POD) == want_pod1[b], "PER_POD pod 8 wrap btn %d" % b)


func _test_host_slot() -> void:
	var c_major: MusicScale = MusicScale.preset("major", 0)
	_expect(c_major.slot_to_note_name(MusicScale.HOST_SLOT, MusicScale.NoteMode.PER_PLAYER) == "C6", "Host slot = C6")
	_expect(c_major.slot_to_note_name(MusicScale.HOST_SLOT, MusicScale.NoteMode.PER_POD) == "C6", "Host slot PER_POD = C6")
