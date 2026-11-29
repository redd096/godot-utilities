@tool
class_name ReferenceResult
extends RefCounted
## A single reference found by a search. Every result is a row in the results list of the panel


## What to open when the user double clicks a result
enum EOpenAction {
	NONE,                ## nothing to open
	CURRENT_SCENE_NODE,  ## select a node in the scene currently open in editor
	SCENE_NODE,          ## open a scene file, then select one of its nodes
	SCENE_FILE,          ## select a scene file in FileSystem dock
	FILE,                ## select a file in FileSystem dock, and open it
}


#region columns shown in results list


## Where the reference was found (e.g. "res://player.tscn :: Body")
var location: String
## Type of reference (e.g. "Property", "Signal", "Script", "Text Match")
var kind: String
## More info about the reference (e.g. the property name, or the line in a text file)
var details: String
## What is referenced (the searched node path or file path)
var target: String


#endregion


#region double click


## What to open on double click in Location, Kind or Details columns
var location_action: EOpenAction = EOpenAction.NONE
## Scene or file to open (empty for CURRENT_SCENE_NODE)
var location_path: String = ""
## Node to select inside the scene (only for CURRENT_SCENE_NODE and SCENE_NODE)
var location_node_path: String = "."

## What to open on double click in Target column. If NONE, open the location instead
var target_action: EOpenAction = EOpenAction.NONE
## Scene or file to open (empty for CURRENT_SCENE_NODE)
var target_path: String = ""
## Node to select inside the scene (only for CURRENT_SCENE_NODE and SCENE_NODE)
var target_node_path: String = "."


#endregion


func _init(p_location: String = "", p_kind: String = "", p_details: String = "", p_target: String = "") -> void:
	location = p_location
	kind = p_kind
	details = p_details
	target = p_target


## Set what to open on double click in Location, Kind or Details columns. [br]
## Return this result, so it can be used in the same line where it's created
func set_location_open(action: EOpenAction, path: String = "", node_path: String = ".") -> ReferenceResult:
	location_action = action
	location_path = path
	location_node_path = node_path
	return self


## Set what to open on double click in Target column. [br]
## Return this result, so it can be used in the same line where it's created
func set_target_open(action: EOpenAction, path: String = "", node_path: String = ".") -> ReferenceResult:
	target_action = action
	target_path = path
	target_node_path = node_path
	return self


## Add [param result] to [param results], only if there isn't already one with the same text in every column
static func add_unique(results: Array[ReferenceResult], result: ReferenceResult) -> void:
	var line := result.to_line()
	for existing: ReferenceResult in results:
		if existing.to_line() == line:
			return

	results.append(result)


## Returns a copy of this result. [br]
## Used when the same location and double click actions are shared by more results (e.g. every property of a node)
func copy() -> ReferenceResult:
	var result := ReferenceResult.new(location, kind, details, target)
	result.set_location_open(location_action, location_path, location_node_path)
	result.set_target_open(target_action, target_path, target_node_path)
	return result


#region text


## Text shown in the preview area when the result is selected
func to_preview_text() -> String:
	return "Location: %s\nKind: %s\nDetails: %s\nTarget: %s" % [location, kind, details, target]


## Single line used when copying a row (e.g. "res://a.tscn | Property | mesh | res://b.tres")
func to_line() -> String:
	return "%s | %s | %s | %s" % [location, kind, details, target]


#endregion
