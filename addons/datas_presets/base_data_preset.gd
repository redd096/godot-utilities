@tool
@abstract
class_name BaseDataPreset 
extends Resource
## Single preset to add in database resource


## Preset name shown in the inspector
@export var name: String = "":
    set(new_value):
        if name != new_value:
            name = new_value
            emit_changed()

## Unique identifier, so renaming a preset does not break nodes that already reference it
@export_storage var id: String = "":
    set(new_value):
        if id != new_value:
            id = new_value
            emit_changed()
#export_storage is like @export but hidden in inspector

## Optional note about what the preset is for or where it is used
@export_multiline var description: String = "":
    set(new_value):
        if description != new_value:
            description = new_value
            emit_changed()

# ## Apply values to node. [br]
# ## Return true if some variable is changed after apply
# @abstract
# func apply_values(node: Object) -> bool

## Apply values to node. [br]
## Return true if some variable is changed after apply. [br]
## By default: copy every property returned by [method get_applied_properties] from the preset to the node
func apply_values(node: Object) -> bool:
    var properties: Array[StringName] = get_applied_properties(node)
    for property: StringName in properties:
        node.set(property, get(property))

    return not properties.is_empty()


## Returns the node properties changed by [method apply_values]. Used to undo them in editor. [br]
## By default: return every exported property of the preset (except the ones in [BaseDataPreset])
func get_applied_properties(node: Object) -> Array[StringName]:
    # properties of this base class (name, id, description)
    var base_properties: Array[StringName] = []
    for property: Dictionary in (BaseDataPreset as Script).get_script_property_list():
        base_properties.append(property.name)

    # cycle every property of the preset and keep only "apply_values" properties
    var applied: Array[StringName] = []
    for property: Dictionary in get_script().get_script_property_list():
        # "usage" says it is an "export" variable
        if property.usage & PROPERTY_USAGE_EDITOR \
            # it isn't in BaseDataPreset class
            and not base_properties.has(property.name) \
            # this variable is in the node (same check as "apply_values" in the preset overrides)
            and property.name in node:
                applied.append(property.name)

    return applied
