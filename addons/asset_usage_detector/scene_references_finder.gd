@tool
class_name SceneReferencesFinder
extends RefCounted
## Find references to nodes of the scene open in editor: in node properties, in signal connections and in signal binds. [br]
## Use the static functions (e.g. [method find_references]). An instance is created internally for every search,
## to keep the search data (scene, searched nodes, results) without passing them to every function


## Max depth when looking inside resources, arrays and dictionaries (avoid infinite loops and huge scans)
const MAX_DEPTH: int = 16


## Root of the searched scene
var _scene_root: Node
## Paths of the searched nodes, relative to scene root (key: node path, value: true)
var _target_paths: Dictionary = {}
## References found until now
var _results: Array[ReferenceResult] = []
## Resources already checked (key: instance id), so the same resource isn't checked twice. Reset for every property
var _visited: Dictionary = {}


#region public


## Returns every reference to [param target_nodes] inside [param scene_root]. [br]
## If [param include_children], look also for references to every child of target nodes
static func find_references(scene_root: Node, target_nodes: Array[Node], include_children: bool) -> Array[ReferenceResult]:
	var search := SceneReferencesFinder.new()
	search._scene_root = scene_root
	search._target_paths = _get_target_path_set(scene_root, target_nodes, include_children)
	search._search_in_scene()
	return search._results


## Returns the paths (relative to scene root) of the searched nodes.
## Used to search them again later (e.g. Rescan button), also if the node objects changed
static func get_target_paths(scene_root: Node, target_nodes: Array[Node], include_children: bool) -> PackedStringArray:
	var paths := PackedStringArray()
	for node_path in _get_target_path_set(scene_root, target_nodes, include_children).keys():
		paths.append(String(node_path))
	return paths


## Returns the node at [param node_path] (relative to scene root), or null if it doesn't exist
static func get_node_from_path(scene_root: Node, node_path: String) -> Node:
	if scene_root == null:
		return null
	if node_path.is_empty() or node_path == ".":
		return scene_root
	return scene_root.get_node_or_null(NodePath(node_path))


## Returns the node path as text. The scene root is "." (godot gives an empty path for it)
static func node_path_to_string(path_value: Variant) -> String:
	var text := String(path_value)
	if text.is_empty():
		return "."
	return text


#endregion


#region search


func _search_in_scene() -> void:
	# pack the scene, to read the saved values of every node and every signal connection
	var packed := PackedScene.new()
	var pack_error := packed.pack(_scene_root)
	if pack_error != OK:
		push_error("Asset Usage Detector: failed to pack the open scene. Error code: %d" % pack_error)
		return

	var state := packed.get_state()
	if state == null:
		return

	_search_in_properties(state)
	_search_in_signals(state)


## Look for references in the saved properties of every node
func _search_in_properties(state: SceneState) -> void:
	for node_idx in range(state.get_node_count()):
		var node_path := node_path_to_string(state.get_node_path(node_idx))
		var node := get_node_from_path(_scene_root, node_path)

		for prop_idx in range(state.get_node_property_count(node_idx)):
			var property_name := String(state.get_node_property_name(node_idx, prop_idx))
			var property_value: Variant = state.get_node_property_value(node_idx, prop_idx)

			# every property is a new search inside its resources
			_visited = {}
			_search_in_value(node, property_value, node_path, "Property", property_name, 0)


## Look for signals connected to the searched nodes, and for searched nodes passed as signal binds
func _search_in_signals(state: SceneState) -> void:
	for connection_idx in range(state.get_connection_count()):
		var source_path := node_path_to_string(state.get_connection_source(connection_idx))
		var target_path := node_path_to_string(state.get_connection_target(connection_idx))

		# signal connected to a searched node (e.g. "pressed -> _on_button_pressed()")
		if _target_paths.has(target_path):
			var details := "%s -> %s()" % [
				String(state.get_connection_signal(connection_idx)),
				String(state.get_connection_method(connection_idx)),
			]
			ReferenceResult.add_unique(_results, _new_result(source_path, "Signal", details, target_path))

		# searched node passed as extra argument of the signal (e.g. "bind[0]")
		var source_node := get_node_from_path(_scene_root, source_path)
		var bind_values: Array = state.get_connection_binds(connection_idx)
		for bind_idx in range(bind_values.size()):
			_visited = {}
			_search_in_value(source_node, bind_values[bind_idx], source_path, "Signal Bind", "bind[%d]" % bind_idx, 0)


## Look for searched nodes inside [param value], and inside every resource, array and dictionary it contains. [br]
## [param owner_node]: node that has this value, used to resolve relative NodePaths. [br]
## [param source_node_path], [param kind], [param detail_path]: location, kind and details of the result if found
func _search_in_value(owner_node: Node, value: Variant, source_node_path: String, kind: String, detail_path: String, depth: int) -> void:
	if depth > MAX_DEPTH:
		return

	# reference to a node
	if value is Node:
		var node := value as Node
		if node != null:
			_add_if_searched(_scene_root.get_path_to(node), source_node_path, kind, detail_path)
		return

	# NodePath, relative to the node that has it (or to scene root)
	if value is NodePath:
		var node := _resolve_node_path(owner_node, value)
		if node != null:
			_add_if_searched(_scene_root.get_path_to(node), source_node_path, kind, detail_path)
		return

	# resource: look inside its saved properties (only once for every resource)
	if value is Resource:
		var resource := value as Resource
		if resource == null:
			return

		var object_id := resource.get_instance_id()
		if _visited.has(object_id):
			return
		_visited[object_id] = true

		_search_in_object_properties(owner_node, resource, source_node_path, kind, detail_path, depth + 1)
		return

	match typeof(value):
		TYPE_ARRAY:
			# e.g. "targets[2]"
			for index in range(value.size()):
				_search_in_value(owner_node, value[index], source_node_path, kind, "%s[%d]" % [detail_path, index], depth + 1)
		TYPE_DICTIONARY:
			# e.g. "targets[enemy]"
			for key in value.keys():
				_search_in_value(owner_node, value[key], source_node_path, kind, "%s[%s]" % [detail_path, String(key)], depth + 1)
		_:
			pass


## Look for searched nodes inside every saved property of [param object] (e.g. a resource)
func _search_in_object_properties(owner_node: Node, object: Object, source_node_path: String, kind: String, base_detail_path: String, depth: int) -> void:
	for property_info in object.get_property_list():
		# only saved properties
		var usage := int(property_info.get("usage", 0))
		if (usage & PROPERTY_USAGE_STORAGE) == 0:
			continue

		var property_name := String(property_info.get("name", ""))
		if property_name.is_empty():
			continue

		# e.g. "resource.target_node"
		var property_value: Variant = object.get(property_name)
		_search_in_value(owner_node, property_value, source_node_path, kind, "%s.%s" % [base_detail_path, property_name], depth + 1)


## Add a result if [param node_path] is one of the searched nodes
func _add_if_searched(node_path: NodePath, source_node_path: String, kind: String, detail_path: String) -> void:
	var target_path := node_path_to_string(node_path)
	if _target_paths.has(target_path):
		ReferenceResult.add_unique(_results, _new_result(source_node_path, kind, detail_path, target_path))


## Returns the node referenced by a NodePath. Try first relative to the node that has it, then relative to scene root
func _resolve_node_path(owner_node: Node, node_path: NodePath) -> Node:
	# many exported NodePaths are relative to their node
	if owner_node != null:
		var node := owner_node.get_node_or_null(node_path)
		if node != null:
			return node

	if _scene_root != null:
		return _scene_root.get_node_or_null(node_path)

	return null


#endregion


#region utils


## Result in the scene open in editor: on double click select the node with the reference, or the referenced node (Target column)
static func _new_result(source_node_path: String, kind: String, details: String, target_node_path: String) -> ReferenceResult:
	return ReferenceResult.new(source_node_path, kind, details, target_node_path) \
		.set_location_open(ReferenceResult.EOpenAction.CURRENT_SCENE_NODE, "", source_node_path) \
		.set_target_open(ReferenceResult.EOpenAction.CURRENT_SCENE_NODE, "", target_node_path)


## Returns the paths of the searched nodes, relative to scene root (key: node path, value: true). [br]
## Nodes outside the scene are ignored
static func _get_target_path_set(scene_root: Node, target_nodes: Array[Node], include_children: bool) -> Dictionary:
	var target_path_set: Dictionary = {}

	for node: Node in target_nodes:
		if node == null:
			continue
		if not scene_root.is_ancestor_of(node) and node != scene_root:
			continue

		target_path_set[node_path_to_string(scene_root.get_path_to(node))] = true

		# also every child, child of child, and so on
		if include_children:
			for descendant: Node in _get_descendants(node):
				target_path_set[node_path_to_string(scene_root.get_path_to(descendant))] = true

	return target_path_set


## Returns every child of [param root], and every child of them (recursively)
static func _get_descendants(root: Node) -> Array[Node]:
	var descendants: Array[Node] = []
	for child: Node in root.get_children():
		descendants.append(child)
		descendants.append_array(_get_descendants(child))
	return descendants


#endregion
