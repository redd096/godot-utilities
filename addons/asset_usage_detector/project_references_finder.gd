@tool
class_name ProjectReferencesFinder
extends RefCounted
## Find references to a file (scene, script, resource, image...) in every file of the project. [br]
## Look for: scenes that inherit or instance it, properties and signal binds that use it, its path or uid in text files,
## and its class_name in gdscript files. [br]
## Use the static function [method find_references]. An instance is created internally for every search,
## to keep the search data (searched file, results...) without passing them to every function


## Ignore files inside folders with .gdignore (godot ignores them too, they are not part of the project)
const IGNORE_FOLDERS_WITH_GDIGNORE: bool = true
## Max depth when looking inside resources, arrays and dictionaries (avoid infinite loops and huge scans)
const MAX_DEPTH: int = 20
## Text files bigger than this (in bytes) are not read, to not freeze the editor
const MAX_TEXT_FILE_SIZE: int = 2 * 1024 * 1024


#region file types


## Scenes: loaded to check inherited scenes, instanced scenes, node properties, scripts and signal binds
const SCENE_EXTENSIONS := {
	"tscn": true,
	"scn": true,
}
## Resources: loaded to check their properties
const RESOURCE_EXTENSIONS := {
	"tres": true,
	"res": true,
	"material": true,
	"theme": true,
}
## Scenes and resources saved as text: read before loading them, to skip the ones that don't reference the target
const TEXT_RESOURCE_EXTENSIONS := {
	"tscn": true,
	"tres": true,
}
## Scenes and resources: if loading them doesn't find anything, look also for the target path in their text
const SAVED_RESOURCE_EXTENSIONS := {
	"tscn": true,
	"scn": true,
	"tres": true,
	"res": true,
	"material": true,
	"theme": true,
}
## Other text files: look for the target path or uid in their text
const TEXT_EXTENSIONS := {
	"gd": true,
	"cs": true,
	"shader": true,
	"gdshader": true,
	"gdshaderinc": true,
	"cfg": true,
	"json": true,
	"txt": true,
}


#endregion


## Searched file (e.g. "res://player/player.gd")
var _target_path: String
## Finds the uid of the searched file (null if it has no uid)
var _uid_regex: RegEx
## class_name of the searched file (empty if it isn't a script with class_name)
var _target_class_name: String
## Finds the class_name as whole word (null if there is no class_name)
var _class_name_regex: RegEx
## References found until now
var _results: Array[ReferenceResult] = []
## File currently checked
var _current_file_path: String
## Resources already checked (key: instance id), so the same resource isn't checked twice. Reset for every property
var _visited: Dictionary = {}


#region public


## Returns every reference to [param target_path] in the project files
static func find_references(target_path: String) -> Array[ReferenceResult]:
	var search := ProjectReferencesFinder.new()
	search._target_path = target_path
	search._prepare_regexes()

	for file_path: String in _get_project_files("res://"):
		# the searched file doesn't reference itself
		if file_path != target_path:
			search._search_in_file(file_path)

	return search._results


#endregion


#region search


func _prepare_regexes() -> void:
	# scripts with a class_name are usually used by name (extends X, X.new(), as X...), not by path.
	# \b = whole word, so e.g. "Player" is not found inside "PlayerController"
	_target_class_name = _get_global_class_name(_target_path)
	if not _target_class_name.is_empty():
		_class_name_regex = RegEx.create_from_string("\\b%s\\b" % _target_class_name)

	# files can be referenced also by uid (e.g. preload("uid://...")), and scenes/resources save it too.
	# (?![a-z0-9]) = no other letter or digit after it, because uids don't have a fixed length
	# (so "uid://abc" is not found inside "uid://abcd")
	var target_uid := ResourceLoader.get_resource_uid(_target_path)
	if target_uid != ResourceUID.INVALID_ID:
		_uid_regex = RegEx.create_from_string("%s(?![a-z0-9])" % ResourceUID.id_to_text(target_uid))


## Look for references inside a file, in the way of its file type
func _search_in_file(file_path: String) -> void:
	_current_file_path = file_path
	var extension := file_path.get_extension().to_lower()

	# text scenes and resources: read the text first, and load them only if they contain the target path or uid.
	# Loading every file is slow and runs @tool scripts, and a text file references another file
	# only through its path or uid (in [ext_resource] lines).
	# Binary files (.scn, .res...) can't be read as text, so they are always loaded
	if TEXT_RESOURCE_EXTENSIONS.has(extension):
		var text := _read_small_text_file(file_path)
		# empty text = file too big or unreadable: don't skip it, and load it
		if not text.is_empty() and _find_reference_line(text) == -1:
			return

	# load scenes and resources
	if SCENE_EXTENSIONS.has(extension):
		_search_in_scene_file(file_path)
	elif RESOURCE_EXTENSIONS.has(extension):
		_search_in_resource_file(file_path)

	# read text
	if SAVED_RESOURCE_EXTENSIONS.has(extension):
		_search_in_saved_resource_text(file_path)
	elif TEXT_EXTENSIONS.has(extension):
		_search_in_text_file(file_path)

	# class_name is used only inside gdscript files
	if _class_name_regex != null and extension == "gd":
		_search_class_name_in_script(file_path)


#endregion


#region load scenes and resources


func _search_in_scene_file(scene_path: String) -> void:
	var scene := ResourceLoader.load(scene_path)
	if scene == null or not (scene is PackedScene):
		return

	var state := (scene as PackedScene).get_state()
	if state == null:
		return

	# scene that inherits the searched scene
	var base_state := state.get_base_scene_state()
	if base_state != null and base_state.get_path() == _target_path:
		ReferenceResult.add_unique(_results, ReferenceResult.new(scene_path, "Inherited Scene", "Base scene reference", _target_path) \
			.set_location_open(ReferenceResult.EOpenAction.SCENE_FILE, scene_path) \
			.set_target_open(ReferenceResult.EOpenAction.FILE, _target_path))

	for node_idx in range(state.get_node_count()):
		var node_path := SceneReferencesFinder.node_path_to_string(state.get_node_path(node_idx))

		# node that is an instance of the searched scene
		var instance_scene := state.get_node_instance(node_idx)
		if instance_scene != null and instance_scene.resource_path == _target_path:
			ReferenceResult.add_unique(_results, _new_scene_node_result(scene_path, node_path, "Instanced Scene", "Node instance source scene", _target_path))

		# node properties (script is checked below)
		for prop_idx in range(state.get_node_property_count(node_idx)):
			var property_name := String(state.get_node_property_name(node_idx, prop_idx))
			if property_name == "script":
				continue

			var property_value: Variant = state.get_node_property_value(node_idx, prop_idx)
			var template := _new_scene_node_result(scene_path, node_path, "Property", "", _target_path)
			_visited = {}
			_search_in_value(property_value, template, property_name, 0)

		# node with the searched script
		var script_path := _get_node_script_path(state, node_idx)
		if not script_path.is_empty() and script_path == _target_path:
			ReferenceResult.add_unique(_results, _new_scene_node_result(scene_path, node_path, "Script", "Attached script", _target_path))

	# searched file passed as extra argument of a signal (e.g. "bind[0]")
	for connection_idx in range(state.get_connection_count()):
		var bind_values: Array = state.get_connection_binds(connection_idx)
		var source_path := SceneReferencesFinder.node_path_to_string(state.get_connection_source(connection_idx))
		for bind_idx in range(bind_values.size()):
			var template := _new_scene_node_result(scene_path, source_path, "Signal Bind", "", _target_path)
			_visited = {}
			_search_in_value(bind_values[bind_idx], template, "bind[%d]" % bind_idx, 0)


func _search_in_resource_file(resource_path: String) -> void:
	var resource := ResourceLoader.load(resource_path)
	if resource == null:
		return

	var template := _new_file_result(resource_path, "Resource", "", _target_path)
	_visited = {}
	_search_in_value(resource, template, "root", 0)


## Look for the searched file inside [param value], and inside every resource, array and dictionary it contains. [br]
## [param template]: result with location, kind and double click actions already set. Every found reference is a copy of it,
## with [param detail_path] as details (e.g. "material.next_pass")
func _search_in_value(value: Variant, template: ReferenceResult, detail_path: String, depth: int) -> void:
	if depth > MAX_DEPTH:
		return

	if value is Resource:
		var resource := value as Resource
		if resource == null:
			return

		# this is the searched file
		if resource.resource_path == _target_path:
			var result := template.copy()
			result.details = detail_path
			ReferenceResult.add_unique(_results, result)

		# mesh surface materials are not always reached through generic property traversal
		if resource is Mesh:
			_search_in_mesh_materials(resource as Mesh, template, detail_path)

		# resources saved in other files are checked only as direct references (above), to avoid huge scans
		if _is_other_file(resource):
			return

		# look inside its saved properties (only once for every resource)
		var object_id := resource.get_instance_id()
		if _visited.has(object_id):
			return
		_visited[object_id] = true

		for property_info in resource.get_property_list():
			var usage := int(property_info.get("usage", 0))
			if (usage & PROPERTY_USAGE_STORAGE) == 0:
				continue

			var property_name := String(property_info.get("name", ""))
			if property_name.is_empty():
				continue

			# e.g. "material.next_pass"
			_search_in_value(resource.get(property_name), template, "%s.%s" % [detail_path, property_name], depth + 1)
		return

	match typeof(value):
		TYPE_ARRAY:
			# e.g. "materials[2]"
			for index in range(value.size()):
				_search_in_value(value[index], template, "%s[%d]" % [detail_path, index], depth + 1)
		TYPE_DICTIONARY:
			# e.g. "sounds[jump]"
			for key in value.keys():
				_search_in_value(value[key], template, "%s[%s]" % [detail_path, String(key)], depth + 1)
		_:
			pass


func _search_in_mesh_materials(mesh: Mesh, template: ReferenceResult, detail_path: String) -> void:
	for surface_index in range(mesh.get_surface_count()):
		var material := mesh.surface_get_material(surface_index)
		if material == null or material.resource_path != _target_path:
			continue

		# e.g. "mesh.surface_material[0]"
		var result := template.copy()
		result.details = "%s.surface_material[%d]" % [detail_path, surface_index]
		ReferenceResult.add_unique(_results, result)


## True if the resource is saved in its own file, different from the file currently checked
func _is_other_file(resource: Resource) -> bool:
	# empty path = resource saved inside the checked file
	return not resource.resource_path.is_empty() and resource.resource_path != _current_file_path


#endregion


#region read text


## Look for the searched path or uid in the text of a scene or resource.
## Only if loading it didn't find anything more specific
func _search_in_saved_resource_text(file_path: String) -> void:
	if _file_already_has_result(file_path):
		return

	var text := _read_small_text_file(file_path)
	if text.is_empty():
		return

	var line_number := _find_reference_line(text)
	if line_number == -1:
		return

	var details := "Direct resource reference at line %d" % line_number
	if text.find("[ext_resource") != -1:
		details = "External resource reference at line %d" % line_number
	# found only by uid (e.g. the saved path is old, because the file was moved outside godot)
	if text.find(_target_path) == -1:
		details += " (by UID)"

	ReferenceResult.add_unique(_results, _new_file_result(file_path, "Resource Reference", details, _target_path))


## Look for the searched path or uid in a text file (e.g. a script)
func _search_in_text_file(file_path: String) -> void:
	var text := _read_small_text_file(file_path)
	if text.is_empty():
		return

	var line_number := _find_reference_line(text)
	if line_number == -1:
		return

	var literal_kind := "Path" if text.find(_target_path) != -1 else "UID"
	var details := "%s literal at line %d" % [literal_kind, line_number]
	ReferenceResult.add_unique(_results, _new_file_result(file_path, "Text Match", details, _target_path))


## Look for the class_name of the searched script in a gdscript file
func _search_class_name_in_script(file_path: String) -> void:
	var text := _read_small_text_file(file_path)
	if text.is_empty():
		return

	var regex_match := _class_name_regex.search(text)
	if regex_match == null:
		return

	var line_number := _get_line_number(text, regex_match.get_start())
	var details := "'%s' used at line %d" % [_target_class_name, line_number]
	ReferenceResult.add_unique(_results, _new_file_result(file_path, "Class Name", details, _target_path))


## Returns the line of the first reference to the searched path in text, or to its uid if the path is not found.
## Returns -1 if there are no references
func _find_reference_line(text: String) -> int:
	if text.find(_target_path) != -1:
		return _find_first_line_number(text, _target_path)

	if _uid_regex != null:
		var uid_match := _uid_regex.search(text)
		if uid_match != null:
			return _get_line_number(text, uid_match.get_start())

	return -1


## True if a result was already found inside this file (or inside one of its nodes, "file :: node")
func _file_already_has_result(file_path: String) -> bool:
	for result: ReferenceResult in _results:
		if result.target != _target_path:
			continue

		if result.location == file_path or result.location.begins_with("%s :: " % file_path):
			return true

	return false


#endregion


#region utils


## Result found in a file, that opens that file on double click (and the referenced file from Target column)
static func _new_file_result(file_path: String, kind: String, details: String, target_path: String) -> ReferenceResult:
	return ReferenceResult.new(file_path, kind, details, target_path) \
		.set_location_open(ReferenceResult.EOpenAction.FILE, file_path) \
		.set_target_open(ReferenceResult.EOpenAction.FILE, target_path)


## Result found in a node of a saved scene (location "scene :: node"), that opens the scene and selects the node on double click
static func _new_scene_node_result(scene_path: String, node_path: String, kind: String, details: String, target_path: String) -> ReferenceResult:
	var location := "%s :: %s" % [scene_path, node_path]
	return ReferenceResult.new(location, kind, details, target_path) \
		.set_location_open(ReferenceResult.EOpenAction.SCENE_NODE, scene_path, node_path) \
		.set_target_open(ReferenceResult.EOpenAction.FILE, target_path)


## Returns every file in [param directory_path] and in its sub folders (except .godot, hidden folders and folders with .gdignore)
static func _get_project_files(directory_path: String) -> PackedStringArray:
	var files := PackedStringArray()
	var dir := DirAccess.open(directory_path)
	if dir == null:
		return files

	dir.list_dir_begin()
	while true:
		var name := dir.get_next()
		if name.is_empty():
			break
		# hidden files and folders (e.g. .godot, .git)
		if name.begins_with("."):
			continue

		var full_path := directory_path.path_join(name)
		if dir.current_is_dir():
			if IGNORE_FOLDERS_WITH_GDIGNORE and FileAccess.file_exists(full_path.path_join(".gdignore")):
				continue
			files.append_array(_get_project_files(full_path))
		else:
			files.append(full_path)

	dir.list_dir_end()
	return files


## Returns the text of a file, or empty if it can't be read or it's bigger than [constant MAX_TEXT_FILE_SIZE]
static func _read_small_text_file(file_path: String) -> String:
	if not FileAccess.file_exists(file_path):
		return ""

	var file := FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return ""

	# avoid reading very large files in the editor thread
	if file.get_length() > MAX_TEXT_FILE_SIZE:
		file.close()
		return ""

	var bytes := file.get_buffer(file.get_length())
	file.close()
	return bytes.get_string_from_utf8()


## Returns the class_name of a script, or empty if the file isn't a script with class_name.
## Read from the project class list, so the script doesn't need to be loaded
static func _get_global_class_name(script_path: String) -> String:
	for class_info: Dictionary in ProjectSettings.get_global_class_list():
		if class_info.path == script_path:
			return String(class_info.class)
	return ""


## Returns the path of the script attached to a node of the scene, or empty if it has no script
static func _get_node_script_path(state: SceneState, node_idx: int) -> String:
	for prop_idx in range(state.get_node_property_count(node_idx)):
		if String(state.get_node_property_name(node_idx, prop_idx)) != "script":
			continue

		var property_value: Variant = state.get_node_property_value(node_idx, prop_idx)
		if property_value is Resource:
			return (property_value as Resource).resource_path

	return ""


## Returns the line number of a character index (count of new lines before it)
static func _get_line_number(text: String, index: int) -> int:
	return text.substr(0, index).count("\n") + 1


## Returns the line number of the first line that contains [param needle] (1 if not found)
static func _find_first_line_number(text: String, needle: String) -> int:
	var lines := text.split("\n")
	for index in range(lines.size()):
		if lines[index].find(needle) != -1:
			return index + 1
	return 1


#endregion
