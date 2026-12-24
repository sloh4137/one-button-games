@tool
extends EditorScript
## Rebuilds SpriteFrames (.tres) for every character folder under res://art/characters/.
##
## Usage in Godot:
##   1. Drop exported SVG or PNG frames into res://art/characters/<name>/<anim>_animation/ following:
##        <name>_<anim>_<frame>.svg  (or .png)
##        e.g. idle_animation/blob_idle_01.svg, run_animation/blob_run_02.svg
##   2. Open this script in the Godot Script Editor and run:
##        File -> Run  (Ctrl+Shift+X on Windows/Linux, Cmd+Shift+X on macOS)
##
## Outputs:
##   res://art/characters/<name>/<name>_body.tres

const CHARACTERS_ROOT: String = "res://art/characters"
const DEFAULT_FPS: float = 8.0
const ANIM_FPS: Dictionary = {
	"idle": 6.0,
	"run": 10.0,
	"dance": 8.0,
	"flail": 12.0,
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
	body_re.compile("^%s_([a-z0-9]+)_(\\d+)\\.(svg|png)$" % escaped_name)

	# anim_name -> Dictionary[int frame_number -> String file_path]
	var body_by_anim: Dictionary = {}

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
		_scan_frames_in_dir(anim_folder_path, body_re, body_by_anim)

	# Fallback: also pick up any loose frames directly inside <name>/ if not already found.
	_scan_frames_in_dir(folder_path, body_re, body_by_anim, true)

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

		for frame_num: int in frame_nums:
			var body_path: String = String(frame_map[frame_num])
			var body_tex: Texture2D = load(body_path) as Texture2D
			if body_tex == null:
				push_warning("build_animations: Could not load %s" % body_path)
				continue
			body_frames.add_frame(anim_sn, body_tex)

		summary_parts.append("%s (%d)" % [anim_name, frame_nums.size()])

	var body_out: String = "%s/%s_body.tres" % [folder_path, char_name]
	var err: Error = ResourceSaver.save(body_frames, body_out)
	if err != OK:
		push_error("build_animations: Failed to save %s (error %d)" % [body_out, err])
		return false

	print("build_animations: Saved %s -> [%s]" % [body_out, ", ".join(summary_parts)])
	return true


func _scan_frames_in_dir(dir_path: String, body_re: RegEx, body_by_anim: Dictionary, only_if_missing: bool = false) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		var is_image: bool = file_name.ends_with(".svg") or file_name.ends_with(".png")
		if not dir.current_is_dir() and is_image and not file_name.begins_with("."):
			var m: RegExMatch = body_re.search(file_name)
			if m != null:
				var anim: String = m.get_string(1)
				var frame_num: int = int(m.get_string(2))
				var ext: String = m.get_string(3)
				var full_path: String = "%s/%s" % [dir_path, file_name]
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
