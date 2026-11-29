# Datas Presets

![Datas Presets icon](icon.png)

**Datas Presets** is a Godot 4 editor plugin to save common node settings (collision layers and masks, render layers, themes, audio settings...) in reusable preset Resources, and assign them to nodes directly from the Inspector.

Instead of configuring the same values on many nodes by hand, create a database Resource with your presets, then pick a preset from a dropdown. If you change the preset later, every node that uses it is updated.

## Features

- Create as many database Resources as you need, e.g. one per system (characters, interactables, environment...).
- Select the database and the preset directly in the node's Inspector.
- Preset values are applied to the node immediately.
- Undo/redo support for every change made from the preset UI.
- Rename presets safely: nodes reference presets through a hidden stable ID.
- Optional description for each preset, shown under the dropdown.
- Presets are reapplied at runtime by the plugin autoload, also in exported games.
- New preset types can be added by creating a few small scripts (see [Adding a new preset type](#adding-a-new-preset-type)).

## Supported nodes

| Database | Nodes | Applied properties |
|---|---|---|---|
| `AudioStreamPlayerPresetsDatabase` | `AudioStreamPlayer`, `AudioStreamPlayer2D`, `AudioStreamPlayer3D` | `stream`, `volume_db`, `bus` |
| `CanvasLayerPresetsDatabase` | `CanvasLayer` | `layer` |
| `Casts2DPresetsDatabase` | `RayCast2D`, `ShapeCast2D` | `collision_mask` |
| `Casts3DAndSpringArmPresetsDatabase` | `RayCast3D`, `ShapeCast3D`, `SpringArm3D` | `collision_mask` |
| `Collision2DPresetsDatabase` | `CollisionObject2D` | `collision_layer`, `collision_mask` |
| `Collision3DPresetsDatabase` | `CollisionObject3D`, `CSGShape3D` | `collision_layer`, `collision_mask` |
| `Rendering2DPresetsDatabase` | `CanvasItem` | `light_mask`, `visibility_layer` |
| `Rendering3DPresetsDatabase` | `VisualInstance3D` | `layers` |
| `ThemeVariationPresetsDatabase` | `Control` | `theme`, `theme_type_variation` |

A node can use more than one database at the same time, one per type (e.g. a `CharacterBody3D` can have a collision preset, and its `MeshInstance3D` child a rendering preset).

On `CSGShape3D` the preset UI is shown only while **Use Collision** is enabled, because Godot hides the collision properties otherwise.

## Installation

1. Copy the `datas_presets` folder into `res://addons/datas_presets/`.
2. Open **Project > Project Settings > Plugins**.
3. Enable **Datas Presets**.

While enabled, the plugin registers the `DataPresetsRuntime` autoload. Disabling the plugin removes it.

## Usage

### 1. Create a database

Create a new Resource of one of the database types above (e.g. `Collision3DPresetsDatabase`) and save it anywhere in your project:

```text
Presets/
├── CharactersCollisions.tres
├── InteractablesCollisions.tres
└── UIThemes.tres
```

### 2. Add presets

Add presets to the database `presets` array. Each preset has:

- `name`: shown in the dropdown.
- `description`: optional note about the preset or where it is used.
- the values to apply to the node (e.g. `collision_layer` and `collision_mask`).

The dropdown shows presets in the same order of the array.

The plugin automatically generates an internal ID for the preset. The ID is hidden in the Inspector and is used to keep references valid if the preset is renamed later.

### 3. Assign the preset to a node

Select a supported node. In the Inspector, you will find:

```text
Preset Database: CharactersCollisions.tres
Preset:          Player
```

When you pick a preset, its values are applied to the node. Use **Ctrl+Z** / **Ctrl+Shift+Z** to undo or redo the change.

### 4. Edit or rename presets

Editing a preset in the database updates the nodes that use it: immediately for the node selected in the Inspector, the next time you select the others, and always at runtime.

Nodes reference presets by an internal ID, so renaming a preset (e.g. `Player` to `Player Character`) doesn't break them. The ID is generated automatically and hidden in the Inspector.

## Runtime

The `DataPresetsRuntime` autoload applies the saved presets to every supported node already in the scene tree, and to every node added later (e.g. instantiated scenes).

You can also use `DataPresetsAPI` from your own scripts, e.g.:

```gdscript
# apply again every preset saved on a node
DataPresetsAPI.apply_node_preset(node)

# assign a preset by code and apply it
DataPresetsAPI.set_node_and_apply(node, database, preset)
```

## Adding a new preset type

Create a folder with 4 scripts. **Every script needs `@tool`**: it isn't inherited, and without it the class doesn't run in the editor.

**Preset**: extends `BaseDataPreset`. Export the values to apply, with the **same names** of the node properties. The default `apply_values()` copies every exported property that also exists on the node. Override `apply_values()` (and `get_applied_properties()`, used by undo) only if the preset applies values in a different way.

```gdscript
@tool
class_name MyPreset
extends BaseDataPreset

@export var my_property: int = 0:
	set(new_value):
		if my_property != new_value:
			my_property = new_value
			emit_changed()  # update the inspector UI when the preset is edited
```

**Database**: extends `BaseDataPresetsDatabase`. `get_database_type()` returns the class name.

```gdscript
@tool
class_name MyPresetsDatabase
extends BaseDataPresetsDatabase

func get_database_type() -> StringName:
	return &"MyPresetsDatabase"

@export var presets: Array[MyPreset] = []:
	set(new_value):
		if presets != new_value:
			update_presets_signals(presets, new_value)
			presets = new_value
			emit_changed()
```

**UI**: extends `BaseDataUI`. Returns the same database type. Override other functions here if this type needs a custom UI.

```gdscript
@tool
class_name MyUI
extends BaseDataUI

func _get_database_type() -> StringName:
	return &"MyPresetsDatabase"
```

**Custom inspector**: extends `BaseDataCustomInspector`. Says which nodes are supported, before which property the UI is shown, and which UI to use.

```gdscript
@tool
class_name MyCustomInspector
extends BaseDataCustomInspector

func _is_supported_type(object: Object) -> bool:
	return object is MyNode

func _get_property() -> String:
	return "my_property"

func _get_ui_script_path() -> String:
	return (MyUI as Script).resource_path
```

The plugin finds every non-abstract class that extends `BaseDataCustomInspector` by itself, so there is nothing to add in `plugin.gd`. Disable and enable the plugin again (or restart the editor) to load a new inspector.

Tip: `_validate_property()` in a preset is called often (inspector redraw, save, duplicate...). Use it only to change how properties are shown, never to change their values.

## Notes

- A node stores in its metadata the selected database and the preset ID and name, one entry per database type.
- Preset names don't need to be unique across databases, because each node also references its database.
- Don't duplicate preset IDs by hand. Missing or duplicated IDs are repaired automatically when the database is used in the editor.
- Clearing a preset or a database from a node doesn't reset the node values: they stay as the last applied preset.
