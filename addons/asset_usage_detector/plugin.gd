@tool
extends EditorPlugin
## This is the plugin executed by godot when activated in project (see plugin.cfg). [br]
## Adds the References bottom panel, and the "Find References" items in the right click menus of Scene and FileSystem docks


## Bottom panel scene
const FINDER_PANEL_SCENE: PackedScene = preload("res://addons/asset_usage_detector/finder_panel.tscn")
## Frames to wait for a scene to be opened, before selecting one of its nodes
const MAX_FOCUS_ATTEMPTS: int = 8


## Bottom panel that shows the results
var _panel: ReferencesFinderPanel
## Right click menu items added in Scene dock and FileSystem dock
var _scene_context_menu: EditorContextMenuPlugin
var _filesystem_context_menu: EditorContextMenuPlugin


#region right click menus


## Adds "Find References in Current Scene" items to the right click menu of Scene dock
class SceneContextMenu:
	extends EditorContextMenuPlugin

	## Called when an item is pressed, with the selected nodes and "include children"
	var _on_find: Callable

	func _init(on_find: Callable) -> void:
		_on_find = on_find

	func _popup_menu(paths: PackedStringArray) -> void:
		if paths.is_empty():
			return

		add_context_menu_item("Find References in Current Scene", _on_find.bind(false))
		add_context_menu_item("Find References in Current Scene (Include Children)", _on_find.bind(true))


## Adds "Find References in Project" item to the right click menu of FileSystem dock
class FilesystemContextMenu:
	extends EditorContextMenuPlugin

	## Called when the item is pressed, with the selected file paths
	var _on_find: Callable

	func _init(on_find: Callable) -> void:
		_on_find = on_find

	func _popup_menu(paths: PackedStringArray) -> void:
		if paths.is_empty():
			return

		add_context_menu_item("Find References in Project", _on_find)


#endregion


func _enter_tree() -> void:
	# create the bottom panel
	_panel = FINDER_PANEL_SCENE.instantiate()
	_panel.setup(self)
	add_control_to_bottom_panel(_panel, "References")

	# add items to right click menus
	_scene_context_menu = SceneContextMenu.new(_on_scene_context_find)
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_SCENE_TREE, _scene_context_menu)

	_filesystem_context_menu = FilesystemContextMenu.new(_on_filesystem_context_find)
	add_context_menu_plugin(EditorContextMenuPlugin.CONTEXT_SLOT_FILESYSTEM, _filesystem_context_menu)


func _exit_tree() -> void:
	# remove items from right click menus
	if _scene_context_menu != null:
		remove_context_menu_plugin(_scene_context_menu)
		_scene_context_menu = null

	if _filesystem_context_menu != null:
		remove_context_menu_plugin(_filesystem_context_menu)
		_filesystem_context_menu = null

	# remove and free the bottom panel
	if _panel != null:
		remove_control_from_bottom_panel(_panel)
		_panel.queue_free()
		_panel = null


#region events


## Pressed "Find References in Current Scene" in Scene dock
func _on_scene_context_find(selected_nodes: Array, include_children: bool) -> void:
	if _panel == null:
		return

	_panel.start_scene_search(selected_nodes, include_children)
	make_bottom_panel_item_visible(_panel)


## Pressed "Find References in Project" in FileSystem dock
func _on_filesystem_context_find(paths: PackedStringArray) -> void:
	if _panel == null:
		return

	_panel.start_project_search(paths)
	make_bottom_panel_item_visible(_panel)


#endregion


#region open in editor (called by the panel on double click)


## Select a node of the scene open in editor
func focus_current_scene_node(node_path: String) -> void:
	var scene_root: Node = EditorInterface.get_edited_scene_root()
	if scene_root == null:
		return

	var node: Node = SceneReferencesFinder.get_node_from_path(scene_root, node_path)
	if node != null:
		_select_node(node)


## Open a scene, then select one of its nodes
func focus_scene_node(scene_path: String, node_path: String) -> void:
	# no scene path = node of the scene already open in editor
	if scene_path.is_empty():
		focus_current_scene_node(node_path)
		return

	# the scene is opened in the next frames, so select the node later
	EditorInterface.open_scene_from_path(scene_path)
	_focus_scene_node_deferred.call_deferred(scene_path, node_path, 0)


## Select a scene file in FileSystem dock
func focus_scene_file(scene_path: String) -> void:
	if scene_path.is_empty():
		return

	EditorInterface.select_file(scene_path)


## Select a file in FileSystem dock, and open it (e.g. a script in Script editor, a resource in Inspector)
func focus_file(path: String) -> void:
	if path.is_empty():
		return

	EditorInterface.select_file(path)

	var resource: Resource = ResourceLoader.load(path)
	if resource != null:
		EditorInterface.edit_resource(resource)


## Wait until the scene is open, then select the node. [br]
## If the node isn't found (or the scene isn't open after [constant MAX_FOCUS_ATTEMPTS] frames), select the scene file instead
func _focus_scene_node_deferred(scene_path: String, node_path: String, attempt: int) -> void:
	for root: Node in EditorInterface.get_open_scene_roots():
		if root != null and root.scene_file_path == scene_path:
			var node: Node = SceneReferencesFinder.get_node_from_path(root, node_path)
			if node != null:
				_select_node(node)
			else:
				EditorInterface.select_file(scene_path)
			return

	# scene not open yet: try again next frame
	if attempt < MAX_FOCUS_ATTEMPTS:
		_focus_scene_node_deferred.call_deferred(scene_path, node_path, attempt + 1)
	else:
		EditorInterface.select_file(scene_path)


## Select the node in Scene dock and show it in Inspector
func _select_node(node: Node) -> void:
	var selection := EditorInterface.get_selection()
	selection.clear()
	selection.add_node(node)
	EditorInterface.edit_node(node)


#endregion
