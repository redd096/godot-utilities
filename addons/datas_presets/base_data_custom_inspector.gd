@tool
@abstract
class_name BaseDataCustomInspector
extends EditorInspectorPlugin
## This add custom inspector (editor ui)


## Return true if this object is a supported type (e.g. CollisionObject3D or CSGShape3D for Collision3DCustomInspector)
@abstract
func _is_supported_type(object: Object) -> bool

## Return if this is the category where draw the UI [br]
## (e.g. Collision3DUI is drawed if this is CollisionObject3D. For CSGShape3D it is ignored, and ui is drawed before collision_layer property)
# @abstract
# func _is_correct_category(category: String) -> bool

## Return the property name before which the UI is shown [br]
## (e.g. Collision3DUI is showed before "collision_layer", so it is showed in Collision category for both CollisionObject3D and CSGShape3D)
@abstract
func _get_property() -> String

## Return the resource_path of the ui script (e.g. (Collision3DUI as Script).resource_path)
@abstract
func _get_ui_script_path() -> String




# EditorInspectorPlugin overrided functions


func _can_handle(object: Object) -> bool:
	# these are the nodes that can be used by this plugin
	return _is_supported_type(object)


# func _parse_category(object: Object, category: String) -> void:
# 	# add editor ui in inspector, in selected category
# 	if _is_correct_category(category):
# 		_add_preset_editor(object)


func _parse_property(
	object: Object,
	type: Variant.Type,
	name: String,
	hint_type: PropertyHint,
	hint_string: String,
	usage_flags: int,
	wide: bool
) -> bool:
	# add editor ui in inspector, before the variable to set
	if name == _get_property():
		_add_preset_editor(object)

	return false


func _add_preset_editor(object: Object) -> void:
	# instantiate editor ui
	var ui_script: Script = load(_get_ui_script_path())
	var ui: BaseDataUI = ui_script.new()

	# initialize and add to inspector
	ui.set_target(object as Node)
	add_custom_control(ui)
