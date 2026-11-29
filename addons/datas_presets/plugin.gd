@tool
extends EditorPlugin
## This is the plugin executed by godot when activated in project (see plugin.cfg)


var custom_inspectors: Array[EditorInspectorPlugin]


func _enter_tree() -> void:
	# add custom inspectors: every class in the project that extends BaseDataCustomInspector
	for path: String in _get_custom_inspector_paths():
		_add_custom_inspector(path)

	# add autoload (runtime)
	if not ProjectSettings.has_setting("autoload/%s" % DataPresetsConstants.AUTOLOAD_NAME):
		add_autoload_singleton(
			DataPresetsConstants.AUTOLOAD_NAME,
			DataPresetsConstants.AUTOLOAD_PATH
		)


func _exit_tree() -> void:
	# remove custom inspectors
	for custom_insp in custom_inspectors:
		if custom_insp != null:
			remove_inspector_plugin(custom_insp)
	custom_inspectors.clear()

	# remove autoload (runtime)
	if ProjectSettings.has_setting("autoload/%s" % DataPresetsConstants.AUTOLOAD_NAME):
		remove_autoload_singleton(DataPresetsConstants.AUTOLOAD_NAME)


## Returns the script path of every non abstract class that extends BaseDataCustomInspector
func _get_custom_inspector_paths() -> Array[String]:
	# every class_name in the project
	var class_list: Array[Dictionary] = ProjectSettings.get_global_class_list()

	# save the parent of each one (key: class name, value: parent class name)
	# e.g. key: Collision3DCustomInspector, value: BaseDataCustomInspector
	var parents: Dictionary[StringName, StringName] = {}
	for class_info: Dictionary in class_list:
		parents[class_info.class] = class_info.base

	var paths: Array[String] = []
	for class_info: Dictionary in class_list:
		# go up through parents, until BaseDataCustomInspector or a class without class_name (e.g. godot classes)
		var parent: StringName = class_info.base
		while parent != &"BaseDataCustomInspector" and parents.has(parent):
			parent = parents[parent]
		
		# if this script inherit from BaseDataCustomInspector
		if parent == &"BaseDataCustomInspector":
			# skip abstract classes, because they can't be instantiated
			var script: Script = load(class_info.path)
			if script != null and not script.is_abstract():
				# add to paths
				paths.append(class_info.path)

	return paths


func _add_custom_inspector(custom_inspector_path: String):
	var custom_insp = load(custom_inspector_path).new()
	add_inspector_plugin(custom_insp)
	custom_inspectors.append(custom_insp)