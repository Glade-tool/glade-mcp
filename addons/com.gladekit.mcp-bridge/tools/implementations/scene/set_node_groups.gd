extends "res://addons/com.gladekit.mcp-bridge/tools/i_tool.gd"

# Adds a node to Godot groups and/or removes it from groups. Groups not named
# are left alone. Joins are persistent, so they are written into the .tscn when
# the scene is saved, exactly like ticking a group in the editor's Node > Groups
# dock.
#
# Groups are how Godot code finds things at runtime, and the gameplay
# scaffolders depend on them: collectibles, hazards, enemies, the GameManager's
# respawn and the health bar all find the player with the "player" group. Only
# create_2d_controller and create_third_person_controller ever put a node in it,
# so a project with its own player got pickups that never collect and enemies
# that never chase, while every tool reported success. Before this tool the only
# way an agent could fix that was a script calling add_to_group in _ready, and
# attach_script_to_node REPLACES a node's script: the fix deleted the player's
# controller.
#
# Args:
#   node_path: String (required) — target node in the edited scene.
#   add:       Array[String] | String (optional) — groups to join.
#   remove:    Array[String] | String (optional) — groups to leave.
#   At least one group must be named across add + remove.
#
# Response payload:
#   node_path  — scene-relative path of the node
#   groups     — the node's groups after the change (internal "_" groups omitted)
#   added      — groups it newly joined
#   removed    — groups it left
#   unchanged  — named groups that needed no change (already in / never in)

const ToolUtils = preload("res://addons/com.gladekit.mcp-bridge/bridge/tool_utils.gd")


func _init() -> void:
	tool_name = "set_node_groups"
	requires_edit_mode = true


func execute(args: Dictionary) -> Dictionary:
	if not args.has("node_path"):
		return ToolUtils.error("node_path is required")
	var node_path: String = ToolUtils.parse_string_arg(args, "node_path")
	var node: Node = ToolUtils.find_node_by_path(node_path)
	if node == null:
		return ToolUtils.error_with_solutions(
			"Node '%s' not found in edited scene" % node_path,
			["Call find_nodes or get_scene_tree to get the node's exact path"]
		)

	var result := apply(node, args.get("add"), args.get("remove"))
	if not result.success:
		return result

	var root: Node = ToolUtils.get_edited_scene_root_safe()
	var note := ""
	if root != null and node != root and node.owner != root:
		# Nodes inside an instanced sub-scene belong to that scene's file; a
		# change made from the parent scene may not be saved with it.
		note = (
			" NOTE: '%s' belongs to an instanced scene, so this change may not be saved with the current scene. "
			% ToolUtils.node_relative_path(node)
			+ "To make it permanent, open that scene and change the group there."
		)

	var payload: Dictionary = result.payload
	payload["node_path"] = ToolUtils.node_relative_path(node)
	return ToolUtils.success(_summary(payload) + " Call save_scene to keep it." + note, payload)


# Applies the add/remove lists to `node` and reads the result back. Takes the node
# directly (no editor lookup), so unit tests can drive it with a free-standing
# Node. Returns {success, payload} on success or a ToolUtils error dictionary.
func apply(node: Node, add_raw, remove_raw) -> Dictionary:
	var add := _group_list(add_raw, "add")
	if add.has("error"):
		return ToolUtils.error(add.error)
	var remove := _group_list(remove_raw, "remove")
	if remove.has("error"):
		return ToolUtils.error(remove.error)
	var to_add: Array = add.groups
	var to_remove: Array = remove.groups

	if to_add.is_empty() and to_remove.is_empty():
		return ToolUtils.error_with_solutions(
			"Name at least one group in add or remove",
			[
				"To join a group: add=[\"player\"]",
				"To leave a group: remove=[\"enemies\"]",
			]
		)
	for g in to_add:
		if to_remove.has(g):
			return ToolUtils.error("Group '%s' is in both add and remove; name it in one" % g)

	var added: Array = []
	var removed: Array = []
	var unchanged: Array = []
	for g in to_add:
		if node.is_in_group(g):
			unchanged.append(g)
		else:
			node.add_to_group(g, true)  # persistent: saved into the .tscn
			added.append(g)
	for g in to_remove:
		if node.is_in_group(g):
			node.remove_from_group(g)
			removed.append(g)
		else:
			unchanged.append(g)

	return {
		"success": true,
		"payload": {
			"groups": visible_groups(node),
			"added": added,
			"removed": removed,
			"unchanged": unchanged,
		},
	}


# The node's groups minus Godot's internal ones (names starting with "_", such
# as the viewport and canvas bookkeeping groups), which no user code joins.
static func visible_groups(node: Node) -> Array:
	var out: Array = []
	for g in node.get_groups():
		var s := String(g)
		if not s.begins_with("_"):
			out.append(s)
	return out


# Accepts an Array of names or a single name (a model often sends "player" for a
# one-element list). Trims, drops blanks, de-duplicates, keeps order.
# Returns {groups: Array} or {error: String}.
func _group_list(raw, arg_name: String) -> Dictionary:
	if raw == null:
		return {"groups": []}
	var items: Array = []
	if raw is String or raw is StringName:
		items = [String(raw)]
	elif raw is Array or raw is PackedStringArray:
		items = Array(raw)
	else:
		return {"error": "%s must be a list of group names, e.g. [\"player\"]" % arg_name}
	var out: Array = []
	for item in items:
		if not (item is String or item is StringName):
			return {"error": "%s must contain only group-name strings, got %s" % [arg_name, type_string(typeof(item))]}
		var name := String(item).strip_edges()
		if name.is_empty() or out.has(name):
			continue
		out.append(name)
	return {"groups": out}


func _summary(payload: Dictionary) -> String:
	var parts: Array = []
	if not payload.added.is_empty():
		parts.append("joined %s" % _quoted(payload.added))
	if not payload.removed.is_empty():
		parts.append("left %s" % _quoted(payload.removed))
	if parts.is_empty():
		parts.append("no change needed")
	var who: String = payload.get("node_path", "")
	return "%s %s. Groups now: %s." % [
		who if not who.is_empty() else "Scene root",
		", ".join(parts),
		_quoted(payload.groups) if not payload.groups.is_empty() else "none",
	]


func _quoted(names: Array) -> String:
	var q: Array = []
	for n in names:
		q.append("'%s'" % n)
	return ", ".join(q)
