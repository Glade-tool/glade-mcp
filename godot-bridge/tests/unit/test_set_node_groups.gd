extends GutTest

# Pure tests for set_node_groups and the ToolUtils group helpers. apply() and the
# helpers act on nodes passed in directly, so free-standing nodes are enough: no
# edited scene or EditorInterface, safe to run headlessly. execute() resolves the
# node through the editor and is covered by driving the bridge.

const SetNodeGroupsTool = preload("res://addons/com.gladekit.mcp-bridge/tools/implementations/scene/set_node_groups.gd")
const ToolUtils = preload("res://addons/com.gladekit.mcp-bridge/bridge/tool_utils.gd")


func _tool():
	return SetNodeGroupsTool.new()


# ── apply: add / remove ───────────────────────────────────────────────────

func test_add_joins_the_group() -> void:
	var n: Node = autofree(Node.new())
	var r: Dictionary = _tool().apply(n, ["player"], null)
	assert_true(r.success)
	assert_true(n.is_in_group("player"))
	assert_eq(r.payload.added, ["player"])
	assert_eq(r.payload.groups, ["player"])


func test_added_group_is_persistent_so_it_is_saved_with_the_scene() -> void:
	# A non-persistent group is dropped when the scene is packed, which is what
	# saving does. Pack the node and check the copy still carries the group.
	var n: Node2D = autofree(Node2D.new())
	n.name = "Player"
	_tool().apply(n, ["player"], null)
	var packed := PackedScene.new()
	assert_eq(packed.pack(n), OK)
	var copy: Node = autofree(packed.instantiate())
	assert_true(copy.is_in_group("player"), "the group must survive packing, as it must survive save_scene")


func test_remove_leaves_the_group_and_keeps_others() -> void:
	var n: Node = autofree(Node.new())
	n.add_to_group("enemies", true)
	n.add_to_group("flying", true)
	var r: Dictionary = _tool().apply(n, null, ["enemies"])
	assert_true(r.success)
	assert_false(n.is_in_group("enemies"))
	assert_true(n.is_in_group("flying"), "groups not named must be left alone")
	assert_eq(r.payload.removed, ["enemies"])


func test_add_and_remove_in_one_call() -> void:
	var n: Node = autofree(Node.new())
	n.add_to_group("enemies", true)
	var r: Dictionary = _tool().apply(n, ["bosses"], ["enemies"])
	assert_true(r.success)
	assert_true(n.is_in_group("bosses"))
	assert_false(n.is_in_group("enemies"))


func test_no_op_changes_are_reported_as_unchanged() -> void:
	var n: Node = autofree(Node.new())
	n.add_to_group("player", true)
	var r: Dictionary = _tool().apply(n, ["player"], ["ghosts"])
	assert_true(r.success)
	assert_eq(r.payload.added, [])
	assert_eq(r.payload.removed, [])
	assert_eq(r.payload.unchanged, ["player", "ghosts"])


# ── apply: argument shapes ────────────────────────────────────────────────

func test_a_single_string_is_read_as_one_group() -> void:
	var n: Node = autofree(Node.new())
	var r: Dictionary = _tool().apply(n, "player", null)
	assert_true(r.success)
	assert_true(n.is_in_group("player"))


func test_names_are_trimmed_and_deduplicated() -> void:
	var n: Node = autofree(Node.new())
	var r: Dictionary = _tool().apply(n, [" player ", "player", ""], null)
	assert_true(r.success)
	assert_eq(r.payload.added, ["player"])


func test_no_group_named_is_an_error() -> void:
	var n: Node = autofree(Node.new())
	var r: Dictionary = _tool().apply(n, [], null)
	assert_false(r.success)
	r = _tool().apply(n, null, null)
	assert_false(r.success)


func test_same_group_in_add_and_remove_is_an_error() -> void:
	var n: Node = autofree(Node.new())
	var r: Dictionary = _tool().apply(n, ["player"], ["player"])
	assert_false(r.success)
	assert_false(n.is_in_group("player"), "nothing is applied when the call is rejected")


func test_non_string_items_are_an_error() -> void:
	var n: Node = autofree(Node.new())
	var r: Dictionary = _tool().apply(n, [3], null)
	assert_false(r.success)
	r = _tool().apply(n, {"player": true}, null)
	assert_false(r.success)


func test_internal_groups_are_not_reported() -> void:
	var n: Node = autofree(Node.new())
	n.add_to_group("_internal_bookkeeping")
	n.add_to_group("player", true)
	assert_eq(SetNodeGroupsTool.visible_groups(n), ["player"])


# ── ToolUtils group helpers ───────────────────────────────────────────────

func _scene() -> Node2D:
	var root: Node2D = autofree(Node2D.new())
	root.name = "Main"
	return root


func _child(parent: Node, node: Node, node_name: String) -> Node:
	node.name = node_name
	parent.add_child(node)
	return node


func test_find_in_group_searches_descendants_and_the_root() -> void:
	var root := _scene()
	var world := _child(root, Node2D.new(), "World")
	var hero := _child(world, CharacterBody2D.new(), "Hero")
	assert_null(ToolUtils.find_in_group(root, "player"))
	hero.add_to_group("player", true)
	assert_eq(ToolUtils.find_in_group(root, "player"), hero)
	root.add_to_group("level", true)
	assert_eq(ToolUtils.find_in_group(root, "level"), root)


func test_likely_player_prefers_a_node_named_player() -> void:
	var root := _scene()
	_child(root, CharacterBody2D.new(), "Npc")
	var p := _child(root, CharacterBody2D.new(), "Player")
	assert_eq(ToolUtils.likely_player(root), p)


func test_likely_player_takes_the_only_character_body() -> void:
	var root := _scene()
	var hero := _child(root, CharacterBody2D.new(), "Hero")
	_child(root, Area2D.new(), "Coin")
	assert_eq(ToolUtils.likely_player(root), hero)


func test_likely_player_ignores_enemies() -> void:
	# create_enemy_* builds a CharacterBody2D and then warns; with no player in
	# the scene yet, the enemy itself must not be offered as the player.
	var root := _scene()
	var enemy := _child(root, CharacterBody2D.new(), "Enemy")
	enemy.add_to_group("enemies", true)
	assert_null(ToolUtils.likely_player(root))


func test_likely_player_does_not_guess_between_two_bodies() -> void:
	var root := _scene()
	_child(root, CharacterBody2D.new(), "Hero")
	_child(root, CharacterBody2D.new(), "Sidekick")
	assert_null(ToolUtils.likely_player(root))


func test_missing_group_note_is_empty_when_the_group_has_a_member() -> void:
	var root := _scene()
	var hero := _child(root, CharacterBody2D.new(), "Hero")
	hero.add_to_group("player", true)
	assert_eq(ToolUtils.missing_group_note(root, "player", "x"), "")


func test_missing_group_note_names_the_group_effect_and_fix() -> void:
	var root := _scene()
	var note := ToolUtils.missing_group_note(root, "enemies", "a projectile damages nothing")
	assert_string_contains(note, "WARNING")
	assert_string_contains(note, "'enemies'")
	assert_string_contains(note, "a projectile damages nothing")
	assert_string_contains(note, "set_node_groups")
