extends GutTest

# The dock, without an editor: what it says for each state, and that Configure
# updates the row. File handling is covered in test_client_config.gd.

const SetupPanel = preload("res://addons/com.gladekit.mcp-bridge/ui/setup_panel.gd")
const WsServer = preload("res://addons/com.gladekit.mcp-bridge/bridge/ws_server.gd")

const RUNNING := {"running": true, "port": 8766, "version": "1.2.3", "tool_count": 116, "error": "", "msec_since_client": -1}


class FakeServer:
	extends RefCounted
	var status: Dictionary = {}
	func get_status() -> Dictionary:
		return status


func _status(overrides: Dictionary) -> Dictionary:
	var out := RUNNING.duplicate()
	out.merge(overrides, true)
	return out


func test_bridge_text() -> void:
	assert_eq(SetupPanel.bridge_text(RUNNING), "Bridge running (v1.2.3, 116 tools)")
	assert_string_contains(SetupPanel.bridge_text(_status({"port": 8868})), "GODOT_BRIDGE_URL=ws://localhost:8868")
	assert_eq(SetupPanel.bridge_text(_status({"running": false, "error": "Port 8766 is already in use."})), "Bridge not running. Port 8766 is already in use.")


func test_client_text() -> void:
	assert_eq(SetupPanel.client_text(RUNNING), "No AI client has connected yet")
	assert_eq(SetupPanel.client_text(_status({"msec_since_client": 4000})), "AI client connected")
	assert_eq(SetupPanel.client_text(_status({"msec_since_client": 180000})), "AI client last seen 3 min ago")
	assert_eq(SetupPanel.client_text(_status({"msec_since_client": 7200000})), "AI client last seen 2 h ago")


func test_a_server_that_never_started_reports_status() -> void:
	var server = WsServer.new()
	var status: Dictionary = server.get_status()
	assert_false(status["running"])
	assert_eq(status["msec_since_client"], -1)
	server.free()


func test_configure_button_sets_up_a_client() -> void:
	var home := ProjectSettings.globalize_path("user://setup_panel_test")
	DirAccess.make_dir_recursive_absolute(home.path_join(".cursor"))
	var fake := FakeServer.new()
	fake.status = RUNNING
	var panel = SetupPanel.new()
	panel.server = fake
	panel.env = {"os": "macOS", "home": home, "appdata": "", "path": ""}
	add_child_autofree(panel)
	assert_eq(panel._bridge_label.text, "Bridge running (v1.2.3, 116 tools)")
	assert_eq(panel._buttons.size(), 1, "only the client that is installed gets a button")
	panel._buttons[0].pressed.emit()
	assert_string_contains(panel._message.text, "Cursor is set up.")
	assert_eq(panel._buttons.size(), 0, "the button gives way to a Set up label")
	assert_true(FileAccess.file_exists(home.path_join(".cursor/mcp.json")))
	DirAccess.remove_absolute(home.path_join(".cursor/mcp.json"))
	DirAccess.remove_absolute(home.path_join(".cursor"))
	DirAccess.remove_absolute(home)
