@tool
class_name ThemeVariationCustomInspector
extends BaseDataCustomInspector
## This add custom inspector (editor ui)


func _is_supported_type(object: Object) -> bool:
	return object is Control

# func _is_correct_category(category: String) -> bool:
# 	return category == "Control"

func _get_property() -> String:
	return "theme"

func _get_ui_script_path() -> String:
	return (ThemeVariationUI as Script).resource_path
