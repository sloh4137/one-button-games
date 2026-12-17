@tool
extends EditorScript
## Rebuilds SpriteFrames (.tres) for every character folder under res://art/characters/.
##
## Usage in Godot:
##   1. Drop exported PNGs into res://art/characters/<name>/ following:
##        <name>_<anim>_<frame>.png          (e.g. blob_idle_01.png, blob_run_02.png)
##        <name>_<anim>_<frame>_face.png     (optional untinted face per frame)
##        <name>_<anim>_face.png             (optional static face per animation)
##        <name>_face.png                    (optional static face for all animations)
##   2. Open this script in the Godot Script Editor and run:
##        File -> Run  (Ctrl+Shift+X on Windows/Linux, Cmd+Shift+X on macOS)
##
## Outputs:
##   res://art/characters/<name>/<name>_body.tres
##   res://art/characters/<name>/<name>_face.tres  (if any face PNGs exist)

const CHARACTERS_ROOT: String = "res://art/characters"
const DEFAULT_FPS: float = 8.0
const ANIM_FPS: Dictionary = {
	"idle": 6.0,
	"run": 10.0,
	"jump": 8.0,
	"fall": 8.0,
	"win": 8.0,
	"lose": 8.0,
}
const NON_LOOPING_ANIMS: Array[String] = ["jump", "fall", "lose"]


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
	body_re.compile("^%s_([a-z0-9]+)_(\\d+)\\.png$" % escaped_name)
	var face_frame_re: RegEx = RegEx.new()
	face_frame_re.compile("^%s_([a-z0-9]+)_(\\d+)_face\\.png$" % escaped_name)
	var face_anim_re: RegEx = RegEx.new()
	face_anim_re.compile("^%s_([a-z0-9]+)_face\\.png$" % escaped_name)
	var shared_face_file: String = "%s_face.png" % char_name

	# anim_name -> Dictionary[int frame_number -> String file_path]
	var body_by_anim: Dictionary = {}
	var face_by_anim: Dictionary = {}
	var static_face_by_anim: Dictionary = {}
	var shared_face_path: String = ""

	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".png") and not file_name.begins_with("."):
			var full_path: String = "%s/%s" % [folder_path, file_name]
			if file_name == shared_face_file:
				shared_face_path = full_path
			else:
				var m: RegExMatch = face_frame_re.search(file_name)
				if m != null:
					var anim: String = m.get_string(1)
					var frame_num: int = int(m.get_string(2))
					if not face_by_anim.has(anim):
						face_by_anim[anim] = {}
					face_by_anim[anim][frame_num] = full_path
				else:
					m = face_anim_re.search(file_name)
					if m != null:
						static_face_by_anim[m.get_string(1)] = full_path
					else:
						m = body_re.search(file_name)
						if m != null:
							var anim: String = m.get_string(1)
							var frame_num: int = int(m.get_string(2))
							if not body_by_anim.has(anim):
								body_by_anim[anim] = {}
							body_by_anim[anim][frame_num] = full_path
		file_name = dir.get_next()
	dir.list_dir_end()

	if body_by_anim.is_empty():
		push_warning("build_animations: No matching '<char>_<anim>_<frame>.png' files in %s" % folder_path)
		return false

	var anim_names: Array[String] = []
	for key: Variant in body_by_anim.keys():
		anim_names.append(String(key))
	anim_names.sort()

	var body_frames: SpriteFrames = SpriteFrames.new()
	if body_frames.has_animation(&"default"):
		body_frames.remove_animation(&"default")

	var face_frames: SpriteFrames = SpriteFrames.new()
	if face_frames.has_animation(&"default"):
		face_frames.remove_animation(&"default")
	var has_any_face: bool = false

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

		var face_map: Dictionary = face_by_anim.get(anim_name, {})
		var anim_face_fallback: String = String(static_face_by_anim.get(anim_name, shared_face_path))
		var anim_has_face: bool = (not face_map.is_empty()) or (anim_face_fallback != "")
		var last_face_tex: Texture2D = null

		if anim_has_face:
			has_any_face = true
			face_frames.add_animation(anim_sn)
			face_frames.set_animation_speed(anim_sn, fps)
			face_frames.set_animation_loop(anim_sn, should_loop)

		for frame_num: int in frame_nums:
			var body_path: String = String(frame_map[frame_num])
			var body_tex: Texture2D = load(body_path) as Texture2D
			if body_tex == null:
				push_warning("build_animations: Could not load %s" % body_path)
				continue
			body_frames.add_frame(anim_sn, body_tex)

			if anim_has_face:
				var face_path: String = String(face_map.get(frame_num, anim_face_fallback))
				var face_tex: Texture2D = null
				if face_path != "":
					face_tex = load(face_path) as Texture2D
					if face_tex != null:
						last_face_tex = face_tex
				elif last_face_tex != null:
					face_tex = last_face_tex
				face_frames.add_frame(anim_sn, face_tex)

		summary_parts.append("%s (%d)" % [anim_name, frame_nums.size()])

	var body_out: String = "%s/%s_body.tres" % [folder_path, char_name]
	var err: Error = ResourceSaver.save(body_frames, body_out)
	if err != OK:
		push_error("build_animations: Failed to save %s (error %d)" % [body_out, err])
		return false

	if has_any_face:
		var face_out: String = "%s/%s_face.tres" % [folder_path, char_name]
		var face_err: Error = ResourceSaver.save(face_frames, face_out)
		if face_err != OK:
			push_error("build_animations: Failed to save %s (error %d)" % [face_out, face_err])
			return false
		print("build_animations: Saved %s + face -> [%s]" % [body_out, ", ".join(summary_parts)])
	else:
		print("build_animations: Saved %s (no face layer) -> [%s]" % [body_out, ", ".join(summary_parts)])

	return true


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
