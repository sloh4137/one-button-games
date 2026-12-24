@tool
extends EditorScript
## Rebuilds SpriteFrames (.tres) for every character folder under res://art/characters/.
##
## Usage in Godot:
##   1. Drop exported SVG or PNG frames into res://art/characters/<name>/<anim>_animation/ following:
##        <name>_<anim>_<frame>.svg  (or .png)
##        e.g. idle_animation/blob_idle_01.svg, run_animation/blob_run_02.svg
##      Optional untinted face overlays (white eyes, expressions) are also picked up:
##        <name>_<anim>_<frame>_face.svg/.png   (per-frame face)
##        <name>_<anim>_face.svg/.png           (single shared face for the whole anim)
##   2. Open this script in the Godot Script Editor and run:
##        File -> Run  (Ctrl+Shift+X on Windows/Linux, Cmd+Shift+X on macOS)
##
## Outputs:
##   res://art/characters/<name>/<name>_body.tres
##   res://art/characters/<name>/<name>_face.tres  (when any face files exist)

const CHARACTERS_ROOT: String = "res://art/characters"
const DEFAULT_FPS: float = 8.0
const ANIM_FPS: Dictionary = {
	"idle": 6.0,
	"run": 10.0,
	"dance": 10.0,
	"flail": 12.0,
	"jump": 12.0,
	"peak": 12.0,
	"fall": 12.0,
	"land": 12.0,
	"win": 8.0,
	"lose": 8.0,
}
const NON_LOOPING_ANIMS: Array[String] = ["peak", "land", "lose"]

## Optional custom playback frame sequences (referencing 1-based source frame numbers
## without duplicating SVG/PNG files on disk).
## flail: Left 1-3 twice -> Smear (04) -> Right 1-3 (05-07) twice -> Smear (04)
const ANIM_FRAME_SEQUENCES: Dictionary = {
	"flail": [1, 2, 3, 1, 2, 3, 4, 5, 6, 7, 5, 6, 7, 4],
}

## Optional per-source-frame duration multipliers (default 1.0).
## Shorter Smear (04) gives a snappy whip between left and right flails.
const ANIM_FRAME_DURATIONS: Dictionary = {
	"flail": {4: 0.55},
}


func _run() -> void:
	var root_dir: DirAccess = DirAccess.open(CHARACTERS_ROOT)
	if root_dir == null:
		push_error("build_animations: Could not open %s" % CHARACTERS_ROOT)
		return

	var char_names: Array[String] = []
	root_dir.list_dir_begin()
	var entry: String = root_dir.get_next()
	while entry != "":
		if root_dir.current_is_dir() and not entry.begins_with("."):
			char_names.append(entry)
		entry = root_dir.get_next()
	root_dir.list_dir_end()
	char_names.sort()

	if char_names.is_empty():
		print("build_animations: No character folders found in %s" % CHARACTERS_ROOT)
		return

	var built_count: int = 0
	for char_name: String in char_names:
		if _build_character(char_name):
			built_count += 1

	EditorInterface.get_resource_filesystem().scan()
	print("build_animations: Done (%d character(s) rebuilt)." % built_count)


func _build_character(char_name: String) -> bool:
	var folder_path: String = "%s/%s" % [CHARACTERS_ROOT, char_name]
	var dir: DirAccess = DirAccess.open(folder_path)
	if dir == null:
		push_error("build_animations: Could not open %s" % folder_path)
		return false

	var escaped_name: String = _regex_escape(char_name)
	var body_re: RegEx = RegEx.new()
	body_re.compile("^%s_([a-z0-9]+)_(\\d+)\\.(svg|png)$" % escaped_name)
	var face_frame_re: RegEx = RegEx.new()
	face_frame_re.compile("^%s_([a-z0-9]+)_(\\d+)_face\\.(svg|png)$" % escaped_name)
	var face_shared_re: RegEx = RegEx.new()
	face_shared_re.compile("^%s_([a-z0-9]+)_face\\.(svg|png)$" % escaped_name)

	# anim_name -> Dictionary[int frame_number -> String file_path]
	var body_by_anim: Dictionary = {}
	var face_by_anim: Dictionary = {}
	# anim_name -> String file_path (single static face overlay for an animation)
	var face_shared_by_anim: Dictionary = {}

	# Primary convention: res://art/characters/<name>/<anim>_animation/<name>_<anim>_<frame>.svg/.png
	var anim_dirs: Array[String] = []
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if dir.current_is_dir() and not entry.begins_with(".") and entry.ends_with("_animation"):
			anim_dirs.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	anim_dirs.sort()

	for anim_dir: String in anim_dirs:
		var anim_folder_path: String = "%s/%s" % [folder_path, anim_dir]
		_scan_frames_in_dir(anim_folder_path, body_re, face_frame_re, face_shared_re, body_by_anim, face_by_anim, face_shared_by_anim)

	# Fallback: also pick up any loose frames directly inside <name>/ if not already found.
	_scan_frames_in_dir(folder_path, body_re, face_frame_re, face_shared_re, body_by_anim, face_by_anim, face_shared_by_anim, true)

	if body_by_anim.is_empty():
		push_warning("build_animations: No matching '<anim>_animation/<char>_<anim>_<frame>.svg/.png' files in %s" % folder_path)
		return false

	var anim_names: Array[String] = []
	for key: Variant in body_by_anim.keys():
		anim_names.append(String(key))
	anim_names.sort()

	var body_frames: SpriteFrames = SpriteFrames.new()
	if body_frames.has_animation(&"default"):
		body_frames.remove_animation(&"default")

	var summary_parts: Array[String] = []

	for anim_name: String in anim_names:
		var frame_map: Dictionary = body_by_anim[anim_name]
		var frame_nums: Array[int] = []
		for k: Variant in frame_map.keys():
			frame_nums.append(int(k))
		frame_nums.sort()

		var anim_sn: StringName = StringName(anim_name)
		var fps: float = float(ANIM_FPS.get(anim_name, DEFAULT_FPS))
		var should_loop: bool = not (anim_name in NON_LOOPING_ANIMS)

		body_frames.add_animation(anim_sn)
		body_frames.set_animation_speed(anim_sn, fps)
		body_frames.set_animation_loop(anim_sn, should_loop)

		var playback_nums: Array[int] = frame_nums
		if ANIM_FRAME_SEQUENCES.has(anim_name):
			var custom_seq: Array[int] = []
			var all_present: bool = true
			for raw_num: Variant in (ANIM_FRAME_SEQUENCES[anim_name] as Array):
				var n: int = int(raw_num)
				if not frame_map.has(n):
					all_present = false
					break
				custom_seq.append(n)
			if all_present and not custom_seq.is_empty():
				playback_nums = custom_seq

		var dur_map: Dictionary = ANIM_FRAME_DURATIONS.get(anim_name, {}) as Dictionary
		for frame_num: int in playback_nums:
			var body_path: String = String(frame_map[frame_num])
			var body_tex: Texture2D = load(body_path) as Texture2D
			if body_tex == null:
				push_warning("build_animations: Could not load %s" % body_path)
				continue
			var dur: float = float(dur_map.get(frame_num, 1.0))
			body_frames.add_frame(anim_sn, body_tex, dur)

		summary_parts.append("%s (%d)" % [anim_name, playback_nums.size()])

	var body_out: String = "%s/%s_body.tres" % [folder_path, char_name]
	var err: Error = ResourceSaver.save(body_frames, body_out)
	if err != OK:
		push_error("build_animations: Failed to save %s (error %d)" % [body_out, err])
		return false

	print("build_animations: Saved %s -> [%s]" % [body_out, ", ".join(summary_parts)])

	# Optional untinted face SpriteFrames (<name>_face.tres)
	if not face_by_anim.is_empty() or not face_shared_by_anim.is_empty():
		var face_frames: SpriteFrames = SpriteFrames.new()
		if face_frames.has_animation(&"default"):
			face_frames.remove_animation(&"default")
		var face_summary: Array[String] = []
		for anim_name: String in anim_names:
			var has_per_frame: bool = face_by_anim.has(anim_name)
			var has_shared: bool = face_shared_by_anim.has(anim_name)
			if not has_per_frame and not has_shared:
				continue
			var anim_sn: StringName = StringName(anim_name)
			var fps: float = float(ANIM_FPS.get(anim_name, DEFAULT_FPS))
			var should_loop: bool = not (anim_name in NON_LOOPING_ANIMS)
			face_frames.add_animation(anim_sn)
			face_frames.set_animation_speed(anim_sn, fps)
			face_frames.set_animation_loop(anim_sn, should_loop)

			if has_per_frame:
				var fmap: Dictionary = face_by_anim[anim_name]
				var fnums: Array[int] = []
				for k: Variant in fmap.keys():
					fnums.append(int(k))
				fnums.sort()
				var playback: Array[int] = fnums
				if ANIM_FRAME_SEQUENCES.has(anim_name):
					var custom_seq: Array[int] = []
					var ok: bool = true
					for raw_num: Variant in (ANIM_FRAME_SEQUENCES[anim_name] as Array):
						var n: int = int(raw_num)
						if not fmap.has(n):
							ok = false
							break
						custom_seq.append(n)
					if ok and not custom_seq.is_empty():
						playback = custom_seq
				var dur_map: Dictionary = ANIM_FRAME_DURATIONS.get(anim_name, {}) as Dictionary
				for fn: int in playback:
					var ftex: Texture2D = load(String(fmap[fn])) as Texture2D
					if ftex != null:
						face_frames.add_frame(anim_sn, ftex, float(dur_map.get(fn, 1.0)))
				face_summary.append("%s (%d)" % [anim_name, playback.size()])
			else:
				var ftex_shared: Texture2D = load(String(face_shared_by_anim[anim_name])) as Texture2D
				if ftex_shared != null:
					face_frames.add_frame(anim_sn, ftex_shared, 1.0)
				face_summary.append("%s (1)" % anim_name)

		var face_out: String = "%s/%s_face.tres" % [folder_path, char_name]
		var ferr: Error = ResourceSaver.save(face_frames, face_out)
		if ferr != OK:
			push_error("build_animations: Failed to save %s (error %d)" % [face_out, ferr])
			return false
		print("build_animations: Saved %s -> [%s]" % [face_out, ", ".join(face_summary)])

	return true


func _scan_frames_in_dir(
	dir_path: String,
	body_re: RegEx,
	face_frame_re: RegEx,
	face_shared_re: RegEx,
	body_by_anim: Dictionary,
	face_by_anim: Dictionary,
	face_shared_by_anim: Dictionary,
	only_if_missing: bool = false,
) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		var is_image: bool = file_name.ends_with(".svg") or file_name.ends_with(".png")
		if not dir.current_is_dir() and is_image and not file_name.begins_with("."):
			var full_path: String = "%s/%s" % [dir_path, file_name]
			var mf: RegExMatch = face_frame_re.search(file_name)
			if mf != null:
				var anim_f: String = mf.get_string(1)
				var fnum: int = int(mf.get_string(2))
				var ext_f: String = mf.get_string(3)
				if not face_by_anim.has(anim_f):
					face_by_anim[anim_f] = {}
				var ex_f: String = String(face_by_anim[anim_f].get(fnum, ""))
				if ex_f == "" or (not only_if_missing and ext_f == "svg"):
					face_by_anim[anim_f][fnum] = full_path
			else:
				var ms: RegExMatch = face_shared_re.search(file_name)
				if ms != null:
					var anim_s: String = ms.get_string(1)
					var ext_s: String = ms.get_string(2)
					var ex_s: String = String(face_shared_by_anim.get(anim_s, ""))
					if ex_s == "" or (not only_if_missing and ext_s == "svg"):
						face_shared_by_anim[anim_s] = full_path
				else:
					var m: RegExMatch = body_re.search(file_name)
					if m != null:
						var anim: String = m.get_string(1)
						var frame_num: int = int(m.get_string(2))
						var ext: String = m.get_string(3)
						if not body_by_anim.has(anim):
							body_by_anim[anim] = {}
						var existing: String = String(body_by_anim[anim].get(frame_num, ""))
						if existing == "" or (not only_if_missing and ext == "svg"):
							body_by_anim[anim][frame_num] = full_path
		file_name = dir.get_next()
	dir.list_dir_end()


func _regex_escape(text: String) -> String:
	var special: String = "\\.^$|?*+()[]{}"
	var out: String = ""
	for i: int in range(text.length()):
		var ch: String = text.substr(i, 1)
		if special.contains(ch):
			out += "\\" + ch
		else:
			out += ch
	return out
