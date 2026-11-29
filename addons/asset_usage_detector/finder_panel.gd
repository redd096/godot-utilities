@tool
class_name ReferencesFinderPanel
extends VBoxContainer
## Bottom panel of the plugin: shows the references found by a search, and lets the user open or copy them. [br]
## The ui is in finder_panel.tscn, this script fills it with the results


## Type of the last search, to do it again with Rescan button
enum ESearchMode { NONE, SCENE, PROJECT }

## Id of the items in the right click menu of the results list (set in CellPopup items, in finder_panel.tscn)
const POPUP_COPY_CELL: int = 1
const POPUP_COPY_ROW: int = 2
## Index of the Target column. Double click there opens the target, the other columns open the location
const TARGET_COLUMN: int = 3
## Title of the panel when there are no results
const DEFAULT_TITLE: String = "Reference Finder"


@export_group("Nodes")
@export var title_label: Label
@export var status_label: Label
## If pressed, long texts go to a new line and the row becomes taller. If not pressed, long texts are cut
@export var wrap_text_toggle: BaseButton
## If pressed, show only file names instead of full paths (e.g. "player.gd" instead of "res://player/player.gd")
@export var file_names_toggle: BaseButton
@export var rescan_button: Button
@export var copy_summary_button: Button
@export var clear_button: Button
@export var results_tree: Tree
@export var preview_text: TextEdit
@export var cell_popup: PopupMenu

@export_group("Results List")
## Title of every column: Location, Kind, Details, Target
@export var column_titles: Array[String] = ["Location", "Kind", "Details", "Target"]:
	set(new_value):
		column_titles = new_value
		_update_columns()
## Min width (in pixels) of every column
@export var column_min_widths: Array[int] = [220, 220, 220, 220]:
	set(new_value):
		column_min_widths = new_value
		_update_columns()
## How much every column grows compared to the others, when there is more space (e.g. 2 = twice the others)
@export var column_expand_ratios: Array[int] = [1, 1, 1, 1]:
	set(new_value):
		column_expand_ratios = new_value
		_update_columns()


## Plugin, used to open scenes, nodes and files in the editor
var _plugin: EditorPlugin

## Last search (used by Rescan button)
var _last_search_mode: ESearchMode = ESearchMode.NONE
## Last searched files, or last searched node paths (relative to scene root)
var _last_target_paths: PackedStringArray = []
## Last scene search was also for the children of selected nodes
var _last_include_children: bool = false
## Results currently shown
var _last_results: Array[ReferenceResult] = []

## Row and column right clicked, used by the right click menu
var _popup_item: TreeItem = null
var _popup_column: int = -1


func _ready() -> void:
	_update_columns()

	# signals
	wrap_text_toggle.toggled.connect(_on_view_toggled)
	file_names_toggle.toggled.connect(_on_view_toggled)
	rescan_button.pressed.connect(_on_rescan_pressed)
	copy_summary_button.pressed.connect(_on_copy_summary_pressed)
	clear_button.pressed.connect(_on_clear_pressed)
	results_tree.item_selected.connect(_on_results_tree_item_selected)
	results_tree.item_activated.connect(_on_results_tree_item_activated)
	results_tree.gui_input.connect(_on_results_tree_gui_input)
	cell_popup.id_pressed.connect(_on_cell_popup_id_pressed)


## Apply column titles and sizes to the results list (Tree doesn't have them in inspector, so they are exported here)
func _update_columns() -> void:
	# called also by setters, when exported values are loaded before the tree is ready
	if results_tree == null:
		return

	for column in range(results_tree.columns):
		if column < column_titles.size():
			results_tree.set_column_title(column, column_titles[column])
		if column < column_min_widths.size():
			results_tree.set_column_custom_minimum_width(column, column_min_widths[column])
		if column < column_expand_ratios.size():
			results_tree.set_column_expand(column, true)
			results_tree.set_column_expand_ratio(column, column_expand_ratios[column])


## Called by the plugin when the panel is created
func setup(plugin: EditorPlugin) -> void:
	_plugin = plugin


#region search


## Search references to [param selected_nodes] in the scene open in editor (called from Scene dock right click menu)
func start_scene_search(selected_nodes: Array, include_children: bool) -> void:
	if selected_nodes.is_empty():
		_set_status("No node selected.")
		return

	var scene_root: Node = EditorInterface.get_edited_scene_root()
	if scene_root == null:
		_set_status("No scene is currently open.")
		return

	# keep only nodes (the selection can contain other objects)
	var target_nodes: Array[Node] = []
	for value in selected_nodes:
		if value is Node:
			target_nodes.append(value)

	if target_nodes.is_empty():
		_set_status("The current selection does not contain scene nodes.")
		return

	# save the search, to do it again with Rescan button
	_last_search_mode = ESearchMode.SCENE
	_last_target_paths = SceneReferencesFinder.get_target_paths(scene_root, target_nodes, include_children)
	_last_include_children = include_children

	_set_title("Current Scene References — %s" % _get_nodes_label(target_nodes, include_children))
	_set_status("Scanning current scene...")
	_show_results(SceneReferencesFinder.find_references(scene_root, target_nodes, include_children))


## Search references to [param paths] in every file of the project (called from FileSystem dock right click menu)
func start_project_search(paths: PackedStringArray) -> void:
	if paths.is_empty():
		_set_status("No file selected.")
		return

	# save the search, to do it again with Rescan button
	_last_search_mode = ESearchMode.PROJECT
	_last_target_paths = paths

	# show the path if only one file is selected, else how many files
	var files_label := String(paths[0]) if paths.size() == 1 else "%d files" % paths.size()
	_set_title("Project References — %s" % files_label)
	_set_status("Scanning project...")

	# search every selected file, and show all results together (the Target column says which file is referenced)
	var results: Array[ReferenceResult] = []
	for target_path in paths:
		results.append_array(ProjectReferencesFinder.find_references(String(target_path)))
	_show_results(results)


## Do again the last scene search. Nodes are found again by their path, because the scene could be changed
func _rescan_scene() -> void:
	var scene_root: Node = EditorInterface.get_edited_scene_root()
	if scene_root == null:
		_set_status("No scene is currently open.")
		return

	var target_nodes: Array[Node] = []
	for target_path in _last_target_paths:
		var node := SceneReferencesFinder.get_node_from_path(scene_root, String(target_path))
		if node != null:
			target_nodes.append(node)

	if target_nodes.is_empty():
		_set_status("The originally selected node(s) are no longer available in the open scene.")
		return

	start_scene_search(target_nodes, _last_include_children)


#endregion


#region results


func _show_results(results: Array[ReferenceResult]) -> void:
	_last_results = results
	_fill_results_tree()

	if results.is_empty():
		_set_status("No references found.")
	else:
		_set_status("%d reference(s) found." % results.size())


## Show [member _last_results] in the results list, using the view toggles (wrap text, file names only)
func _fill_results_tree() -> void:
	results_tree.clear()
	var root := results_tree.create_item()
	preview_text.text = ""

	for result: ReferenceResult in _last_results:
		# one row for every result
		var item := results_tree.create_item(root)
		var columns: Array[String] = [result.location, result.kind, result.details, result.target]
		for column in range(columns.size()):
			item.set_text(column, _get_shown_text(columns[column]))
			# tooltip always with the full text (useful when the text is cut or shows only the file name)
			item.set_tooltip_text(column, columns[column])
			item.set_auto_translate_mode(column, Node.AUTO_TRANSLATE_MODE_DISABLED)
			# go to a new line instead of cutting the text (word smart = break also inside long paths without spaces)
			if wrap_text_toggle.button_pressed:
				item.set_autowrap_mode(column, TextServer.AUTOWRAP_WORD_SMART)

		# save the result in the row, to know what to open on double click
		item.set_metadata(0, result)


## Text shown in a cell. If "File Names Only" is pressed, paths become only the file name
## (e.g. "res://player/player.tscn :: Body" -> "player.tscn :: Body")
func _get_shown_text(text: String) -> String:
	if not file_names_toggle.button_pressed or not text.begins_with("res://"):
		return text

	# split the file from the node path (" :: "), because node paths can contain "/" too
	var parts := text.split(" :: ", true, 1)
	parts[0] = parts[0].get_file()
	return " :: ".join(parts)


## Set the title, also as tooltip: if it's too long it ends with "...", and the tooltip shows it all
func _set_title(text: String) -> void:
	title_label.text = text
	title_label.tooltip_text = text


func _set_status(text: String) -> void:
	status_label.text = text


#endregion


#region events (connected in _ready)


## Wrap Text or File Names Only pressed: show again the same results with the new view
func _on_view_toggled(_toggled_on: bool) -> void:
	_fill_results_tree()


func _on_rescan_pressed() -> void:
	match _last_search_mode:
		ESearchMode.SCENE:
			_rescan_scene()
		ESearchMode.PROJECT:
			start_project_search(_last_target_paths)


func _on_copy_summary_pressed() -> void:
	if _last_results.is_empty():
		DisplayServer.clipboard_set("No references found.")
		_set_status("Summary copied.")
		return

	# title, empty line, then a line for every result
	var lines: Array[String] = [title_label.text, ""]
	for result: ReferenceResult in _last_results:
		lines.append("- %s" % result.to_line())

	DisplayServer.clipboard_set("\n".join(lines))
	_set_status("Summary copied.")


func _on_clear_pressed() -> void:
	_last_search_mode = ESearchMode.NONE
	_last_target_paths = []
	_last_results.clear()
	_set_title(DEFAULT_TITLE)
	_set_status("Cleared.")
	preview_text.text = ""
	results_tree.clear()
	results_tree.create_item()


## Selected a row: show the full result in the preview area
func _on_results_tree_item_selected() -> void:
	var item := results_tree.get_selected()
	if item == null:
		preview_text.text = ""
		return

	var result: ReferenceResult = item.get_metadata(0)
	preview_text.text = result.to_preview_text()


## Double click on a row: open the target (Target column) or the location (other columns)
func _on_results_tree_item_activated() -> void:
	var item := results_tree.get_selected()
	if item == null:
		return

	var column := results_tree.get_selected_column()
	var result: ReferenceResult = item.get_metadata(0)

	if column == TARGET_COLUMN and result.target_action != ReferenceResult.EOpenAction.NONE:
		_open(result.target_action, result.target_path, result.target_node_path)
	else:
		_open(result.location_action, result.location_path, result.location_node_path)


## Right click on a row: select it and show the menu to copy the cell or the row
func _on_results_tree_gui_input(event: InputEvent) -> void:
	var mouse_event := event as InputEventMouseButton
	if mouse_event == null or not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_RIGHT:
		return

	var item := results_tree.get_item_at_position(mouse_event.position)
	if item == null:
		return

	# save which cell was clicked, for the menu
	_popup_item = item
	_popup_column = results_tree.get_column_at_position(mouse_event.position)
	results_tree.set_selected(item, _popup_column)

	var result: ReferenceResult = item.get_metadata(0)
	preview_text.text = result.to_preview_text()

	# show the menu where the mouse is
	cell_popup.position = get_screen_position() + mouse_event.position
	cell_popup.popup()


func _on_cell_popup_id_pressed(id: int) -> void:
	if _popup_item == null:
		return

	match id:
		POPUP_COPY_CELL:
			DisplayServer.clipboard_set(_popup_item.get_text(_popup_column))
			_set_status("Cell copied.")
		POPUP_COPY_ROW:
			var result: ReferenceResult = _popup_item.get_metadata(0)
			DisplayServer.clipboard_set(result.to_line())
			_set_status("Row copied.")


#endregion


#region utils


## Open a scene, node or file in the editor
func _open(action: ReferenceResult.EOpenAction, path: String, node_path: String) -> void:
	match action:
		ReferenceResult.EOpenAction.CURRENT_SCENE_NODE:
			_plugin.focus_current_scene_node(node_path)
		ReferenceResult.EOpenAction.SCENE_NODE:
			_plugin.focus_scene_node(path, node_path)
		ReferenceResult.EOpenAction.SCENE_FILE:
			_plugin.focus_scene_file(path)
		ReferenceResult.EOpenAction.FILE:
			_plugin.focus_file(path)


## Text for the title: the node name, or how many nodes are selected (e.g. "Player (+ children)", "3 selected nodes")
func _get_nodes_label(target_nodes: Array[Node], include_children: bool) -> String:
	var label := String(target_nodes[0].name) if target_nodes.size() == 1 else "%d selected nodes" % target_nodes.size()
	if include_children:
		label += " (+ children)"
	return label


#endregion
