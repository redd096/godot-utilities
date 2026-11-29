@tool
class_name DataPresetsEditorAPI
extends RefCounted
## Editor only API: same operations of [DataPresetsAPI], but registered as undo/redo actions. [br]
## Kept separate from [DataPresetsAPI] because that one is used also at runtime,
## where EditorInterface and EditorUndoRedoManager don't exist


## Connect to undo and redo (e.g. to refresh ui when user do undo or redo)
static func connect_refresh(callable: Callable) -> void:
	EditorInterface.get_editor_undo_redo().version_changed.connect(callable)


## Remove previous database and preset, then save the new database. [br]
## If [param database] is null, only removes previous
static func set_database_with_undo(node: Node, database_type: StringName, database: BaseDataPresetsDatabase) -> void:
	var undo_redo: EditorUndoRedoManager = EditorInterface.get_editor_undo_redo()
	undo_redo.create_action("Set Preset Database", UndoRedo.MERGE_DISABLE, node)

	# do: remove previous database and preset, then save the new database
	undo_redo.add_do_method(DataPresetsAPI, &"clear_node_preset_and_database", node, database_type)
	if database != null:
		undo_redo.add_do_method(DataPresetsAPI, &"set_node_database", node, database)

	# undo: restore metas (node values are not changed by this action)
	_add_undo_metas(undo_redo, node)

	undo_redo.commit_action()


## Save preset on node and apply its values
static func apply_preset_with_undo(node: Node, database: BaseDataPresetsDatabase, preset: BaseDataPreset) -> void:
	var undo_redo: EditorUndoRedoManager = EditorInterface.get_editor_undo_redo()
	undo_redo.create_action("Apply Preset", UndoRedo.MERGE_DISABLE, node)

	# do: save metas and apply values
	undo_redo.add_do_method(DataPresetsAPI, &"set_node_and_apply", node, database, preset)

	# undo: restore metas and the node values changed by the preset
	_add_undo_metas(undo_redo, node)
	for property: StringName in preset.get_applied_properties(node):
		undo_redo.add_undo_property(node, property, node.get(property))

	undo_redo.commit_action()


## Remove preset from node. Node values are left unchanged
static func clear_preset_with_undo(node: Node, database_type: StringName) -> void:
	var undo_redo: EditorUndoRedoManager = EditorInterface.get_editor_undo_redo()
	undo_redo.create_action("Clear Preset", UndoRedo.MERGE_DISABLE, node)

	# do: remove preset metas
	undo_redo.add_do_method(DataPresetsAPI, &"clear_node_preset", node, database_type)

	# undo: restore metas
	_add_undo_metas(undo_redo, node)

	undo_redo.commit_action()


## Register undo to restore every plugin's meta as it is now
static func _add_undo_metas(undo_redo: EditorUndoRedoManager, node: Node) -> void:
	# set_meta with null, removes it from the node's meta, as we want.
	# NB don't use add_undo_property with meta, because setting it to null keeps the meta (just with a null value)
	for key: StringName in DataPresetsConstants.META_KEYS:
		var value: Variant = node.get_meta(key).duplicate() if node.has_meta(key) else null
		undo_redo.add_undo_method(node, &"set_meta", key, value)
