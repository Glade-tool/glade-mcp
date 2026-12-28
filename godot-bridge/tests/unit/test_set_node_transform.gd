extends GutTest

# Pure tests for set_node_transform's apply paths. _apply_2d/_apply_3d act on a
# node passed in directly, so a free-standing Node2D/Node3D is enough: no
# edited scene or EditorInterface needed, safe to run headlessly. execute()
# itself resolves the node through the editor and is covered by integration.

const SetNodeTransformTool = preload("res://addons/com.gladekit.mcp-bridge/tools/implementations/scene/set_node_transform.gd")


func _tool():
	return SetNodeTransformTool.new()


# ── 2D: the documented "x,y" form ─────────────────────────────────────────

func test_2d_position_accepts_two_component_string() -> void:
	# Used to go through parse_vector3_arg, which rejects 2 parts, so the node
	# silently stayed put while the tool reported success.
	var n: Node2D = autofree(Node2D.new())
	var r: Dictionary = _tool()._apply_2d(n, {"position": "100,200"}, false, "set", "Player")
	assert_true(r.success)
	assert_eq(n.position, Vector2(100, 200))


func test_2d_position_still_accepts_three_component_string() -> void:
	var n: Node2D = autofree(Node2D.new())
	_tool()._apply_2d(n, {"position": "5,6,0"}, false, "set", "Player")
	assert_eq(n.position, Vector2(5, 6))


func test_2d_position_add() -> void:
	var n: Node2D = autofree(Node2D.new())
	n.position = Vector2(1, 1)
	_tool()._apply_2d(n, {"position": "2,3"}, false, "add", "Player")
	assert_eq(n.position, Vector2(3, 4))


func test_2d_scale_accepts_two_component_string() -> void:
	var n: Node2D = autofree(Node2D.new())
	_tool()._apply_2d(n, {"scale": "2,3"}, false, "set", "Player")
	assert_eq(n.scale, Vector2(2, 3))


# ── 3D: unchanged happy path ──────────────────────────────────────────────

func test_3d_position_full_vector() -> void:
	var n: Node3D = autofree(Node3D.new())
	_tool()._apply_3d(n, {"position": "0,3,0"}, false, "set", "Player")
	assert_eq(n.position, Vector3(0, 3, 0))


# ── apply_to: blank optional args and combined errors ─────────────────────

func test_blank_vectors_mean_not_given() -> void:
	# A GPT client that fills every optional field sends exactly this for "move
	# it up one". It used to be refused over the blank rotation.
	var n: Node3D = autofree(Node3D.new())
	n.rotation_degrees = Vector3(0, 45, 0)
	n.scale = Vector3(2, 2, 2)
	var r: Dictionary = _tool().apply_to(n, {
		"position": "0,1,0", "rotation": "", "scale": " ", "space": "", "operation": "",
	}, "Cube")
	assert_true(r.success)
	assert_eq(n.position, Vector3(0, 1, 0))
	assert_almost_eq(n.rotation_degrees.y, 45.0, 0.001)
	assert_almost_eq(n.scale.x, 2.0, 0.001)


func test_blank_vectors_are_not_added_to_themselves() -> void:
	var n: Node2D = autofree(Node2D.new())
	n.rotation_degrees = 30.0
	n.scale = Vector2(2, 2)
	var r: Dictionary = _tool().apply_to(n, {
		"position": "5,0", "rotation": "", "scale": "", "operation": "add",
	}, "Player")
	assert_true(r.success)
	assert_eq(n.position, Vector2(5, 0))
	assert_almost_eq(n.rotation_degrees, 30.0, 0.001)
	assert_almost_eq(n.scale.x, 2.0, 0.001)


func test_all_blank_is_refused_not_a_silent_no_op() -> void:
	var n: Node3D = autofree(Node3D.new())
	var r: Dictionary = _tool().apply_to(n, {"position": "", "rotation": "", "scale": ""}, "Cube")
	assert_false(r.success)
	assert_string_contains(r.error, "at least one of")


func test_every_bad_vector_is_reported_in_one_error() -> void:
	var n: Node3D = autofree(Node3D.new())
	var r: Dictionary = _tool().apply_to(n, {"position": "0,1,0,0", "rotation": ",45,"}, "Cube")
	assert_false(r.success)
	assert_string_contains(r.error, "position '0,1,0,0' has 4 component(s)")
	assert_string_contains(r.error, "rotation ',45,' has a blank")
	assert_eq(n.position, Vector3.ZERO, "a refused call must not move the node")
