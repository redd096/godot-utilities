@tool
extends VBoxContainer

# context menu popup actions
const POPUP_COPY_CELL := 1
const POPUP_COPY_ROW := 2

var _plugin: EditorPlugin

# ui references
var _title_label: Label
var _status_label: Label
var _tree: Tree
var _preview_text: TextEdit
var _rescan_button: Button
var _clear_button: Button
var _copy_button: Button
var _cell_popup: PopupMenu

# cached search state
var _last_request: Dictionary = {}
var _last_results: Array[ReferenceResult] = []

# current popup target
var _popup_item: TreeItem = null
var _popup_column: int = -1


func setup(plugin: EditorPlugin) -> void:
	_plugin = plugin
	name = "GodotReferenceFinder"
	_build_ui()


func start_scene_search(selected_nodes: Array, include_children: bool) -> void:
	if selected_nodes.is_empty():
		_set_status("No node selected.")
		return

	var scene_root: Node = EditorInterface.get_edited_scene_root()
	if scene_root == null:
		_set_status("No scene is currently open.")
		return

	var target_nodes: Array[Node] = []
	for value in selected_nodes:
		if value is Node:
			target_nodes.append(value)

	if target_nodes.is_empty():
		_set_status("The current selection does not contain scene nodes.")
		return

	_last_request = {
		"mode": "scene",
		"include_children": include_children,
		"target_paths": SceneReferencesFinder.get_target_paths(scene_root, target_nodes, include_children),
	}

	var pretty_target: String = _build_scene_target_label(target_nodes, include_children)
	_title_label.text = "Current Scene References — %s" % pretty_target
	_set_status("Scanning current scene...")

	var results: Array[ReferenceResult] = SceneReferencesFinder.find_references(scene_root, target_nodes, include_children)
	_show_results(results)


func start_project_search(paths: PackedStringArray) -> void:
	if paths.is_empty():
		_set_status("No file selected.")
		return

	_last_request = {
		"mode": "project",
		"target_paths": paths,
	}

	# show the path if only one file is selected, else how many files
	var pretty_target := String(paths[0]) if paths.size() == 1 else "%d files" % paths.size()
	_title_label.text = "Project References — %s" % pretty_target
	_set_status("Scanning project...")

	# search every selected file, and show all results together (the Target column says which file is referenced)
	var results: Array[ReferenceResult] = []
	for target_path in paths:
		results.append_array(ProjectReferencesFinder.find_references(String(target_path)))
	_show_results(results)


func _build_ui() -> void:
	# keep editor text untouched by translation
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED

	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var toolbar := HBoxContainer.new()
	toolbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(toolbar)

	var labels := VBoxContainer.new()
	labels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	toolbar.add_child(labels)

	_title_label = Label.new()
	_title_label.text = "Reference Finder"
	_title_label.clip_text = true
	labels.add_child(_title_label)

	_status_label = Label.new()
	_status_label.text = "Right click a node in the Scene tree or a file in the FileSystem dock."
	_status_label.clip_text = true
	labels.add_child(_status_label)

	var button_bar := HBoxContainer.new()
	toolbar.add_child(button_bar)

	_rescan_button = Button.new()
	_rescan_button.text = "Rescan"
	_rescan_button.pressed.connect(_on_rescan_pressed)
	button_bar.add_child(_rescan_button)

	_copy_button = Button.new()
	_copy_button.text = "Copy Summary"
	_copy_button.pressed.connect(_on_copy_summary_pressed)
	button_bar.add_child(_copy_button)

	_clear_button = Button.new()
	_clear_button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_clear_button.text = "Clear All"
	_clear_button.pressed.connect(_on_clear_pressed)
	button_bar.add_child(_clear_button)

	_tree = Tree.new()
	_tree.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.columns = 4
	_tree.column_titles_visible = true
	_tree.select_mode = Tree.SELECT_ROW
	_tree.hide_root = true
	_tree.set_column_title(0, "Location")
	_tree.set_column_title(1, "Kind")
	_tree.set_column_title(2, "Details")
	_tree.set_column_title(3, "Target")
	_tree.set_column_expand(0, true)
	_tree.set_column_expand(1, true)
	_tree.set_column_expand(2, true)
	_tree.set_column_expand(3, true)
	_tree.set_column_expand_ratio(0, 1)
	_tree.set_column_expand_ratio(1, 1)
	_tree.set_column_expand_ratio(2, 1)
	_tree.set_column_expand_ratio(3, 1)
	_tree.set_column_custom_minimum_width(0, 220)
	_tree.set_column_custom_minimum_width(1, 220)
	_tree.set_column_custom_minimum_width(2, 220)
	_tree.set_column_custom_minimum_width(3, 220)
	_tree.item_activated.connect(_on_tree_item_activated)
	_tree.item_selected.connect(_on_tree_item_selected)
	_tree.gui_input.connect(_on_tree_gui_input)
	add_child(_tree)

	var preview_label := Label.new()
	preview_label.text = "Selected Result"
	add_child(preview_label)

	_preview_text = TextEdit.new()
	_preview_text.custom_minimum_size = Vector2(0, 120)
	_preview_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_text.size_flags_vertical = Control.SIZE_SHRINK_END
	_preview_text.editable = false
	_preview_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_preview_text.placeholder_text = "Select a result to inspect the full text. Double click to open it."
	add_child(_preview_text)

	_cell_popup = PopupMenu.new()
	_cell_popup.id_pressed.connect(_on_cell_popup_id_pressed)
	add_child(_cell_popup)
	_cell_popup.add_item("Copy Cell", POPUP_COPY_CELL)
	_cell_popup.add_item("Copy Row", POPUP_COPY_ROW)


func _set_status(text: String) -> void:
	_status_label.text = text


func _show_results(results: Array[ReferenceResult]) -> void:
	_last_results = results
	_tree.clear()
	var root := _tree.create_item()
	_preview_text.text = ""

	for result: ReferenceResult in results:
		# one row for every result, with the same text also as tooltip (useful when the text is cut)
		var item := _tree.create_item(root)
		var columns: Array[String] = [result.location, result.kind, result.details, result.target]
		for column in range(columns.size()):
			item.set_text(column, columns[column])
			item.set_tooltip_text(column, columns[column])
			item.set_auto_translate_mode(column, Node.AUTO_TRANSLATE_MODE_DISABLED)

		# save the result in the row, to know what to open on double click
		item.set_metadata(0, result)

	if results.is_empty():
		_set_status("No references found.")
	else:
		_set_status("%d reference(s) found." % results.size())


func _on_tree_item_selected() -> void:
	var item := _tree.get_selected()
	if item == null:
		_preview_text.text = ""
		return

	var result: ReferenceResult = item.get_metadata(0)
	_preview_text.text = result.to_preview_text()


func _on_tree_item_activated() -> void:
	var item := _tree.get_selected()
	if item == null:
		return

	var column := _tree.get_selected_column()
	var result: ReferenceResult = item.get_metadata(0)

	# double click in the Target column (index 3) opens the target, otherwise open the place where it was found
	if column == 3 and result.target_action != ReferenceResult.EOpenAction.NONE:
		_open(result.target_action, result.target_path, result.target_node_path)
	else:
		_open(result.location_action, result.location_path, result.location_node_path)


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


func _on_rescan_pressed() -> void:
	if _last_request.is_empty():
		return

	var mode := String(_last_request.get("mode", ""))
	if mode == "scene":
		_rescan_scene_request()
	elif mode == "project":
		start_project_search(_last_request.get("target_paths", PackedStringArray()))


func _rescan_scene_request() -> void:
	var scene_root: Node = EditorInterface.get_edited_scene_root()
	if scene_root == null:
		_set_status("No scene is currently open.")
		return

	var target_paths: PackedStringArray = _last_request.get("target_paths", PackedStringArray())
	var include_children := bool(_last_request.get("include_children", false))
	var target_nodes: Array[Node] = []

	for target_path in target_paths:
		var node := SceneReferencesFinder.get_node_from_path(scene_root, String(target_path))
		if node != null:
			target_nodes.append(node)

	if target_nodes.is_empty():
		_set_status("The originally selected node(s) are no longer available in the open scene.")
		return

	start_scene_search(target_nodes, include_children)


func _on_copy_summary_pressed() -> void:
	if _last_results.is_empty():
		DisplayServer.clipboard_set("No references found.")
		_set_status("Summary copied.")
		return

	var lines: Array[String] = []
	lines.append(_title_label.text)
	lines.append("")
	for result: ReferenceResult in _last_results:
		lines.append("- %s" % result.to_line())

	DisplayServer.clipboard_set("\n".join(lines))
	_set_status("Summary copied.")


func _on_clear_pressed() -> void:
	_last_request.clear()
	_last_results.clear()
	_title_label.text = "Reference Finder"
	_set_status("Cleared.")
	_preview_text.text = ""
	_tree.clear()
	_tree.create_item()


func _on_tree_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return

	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed:
		return

	var item := _tree.get_item_at_position(mouse_event.position)
	if item == null:
		return

	var column := _tree.get_column_at_position(mouse_event.position)
	if mouse_event.button_index != MOUSE_BUTTON_RIGHT:
		return

	_popup_item = item
	_popup_column = column
	_tree.set_selected(item, column)

	var result: ReferenceResult = item.get_metadata(0)
	_preview_text.text = result.to_preview_text()

	_cell_popup.position = get_screen_position() + mouse_event.position
	_cell_popup.popup()


func _on_cell_popup_id_pressed(id: int) -> void:
	if _popup_item == null:
		return

	if id == POPUP_COPY_CELL:
		DisplayServer.clipboard_set(_popup_item.get_text(_popup_column))
		_set_status("Cell copied.")
		return

	if id == POPUP_COPY_ROW:
		var result: ReferenceResult = _popup_item.get_metadata(0)
		DisplayServer.clipboard_set(result.to_line())
		_set_status("Row copied.")


func _build_scene_target_label(target_nodes: Array[Node], include_children: bool) -> String:
	if target_nodes.size() == 1:
		var label := target_nodes[0].name
		if include_children:
			label += " (+ children)"
		return label

	var label := "%d selected nodes" % target_nodes.size()
	if include_children:
		label += " (+ children)"
	return label


