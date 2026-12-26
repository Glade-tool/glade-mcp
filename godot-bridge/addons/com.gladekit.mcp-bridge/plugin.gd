@tool
extends EditorPlugin

# EditorPlugin entry point for the GladeKit MCP Bridge.
#
# Lifecycle:
#   _enter_tree() — addon enabled OR editor reloaded a script in this addon.
#                   Start the WebSocket server and add the GladeKit dock.
#   _exit_tree()  — addon disabled OR script in this addon changed (Godot
#                   tears down then re-enters). Remove the dock, stop the
#                   server and release the socket so the next _enter_tree()
#                   can bind cleanly.

const WsServer = preload("res://addons/com.gladekit.mcp-bridge/bridge/ws_server.gd")
const SetupPanel = preload("res://addons/com.gladekit.mcp-bridge/ui/setup_panel.gd")
const DOCK_TITLE := "GladeKit"

var _server: Node = null
var _panel: Control = null
# Godot 4.6+ only: the EditorDock wrapping _panel. Untyped, because the class
# doesn't exist in the older versions this addon supports.
var _dock: Node = null


func _enter_tree() -> void:
	_server = WsServer.new()
	_server.name = "GladeKitMcpBridgeServer"
	add_child(_server)
	_server.start()
	_add_panel()


func _exit_tree() -> void:
	_remove_panel()
	if _server == null:
		return
	_server.stop()
	_server.queue_free()
	_server = null


func _add_panel() -> void:
	_panel = SetupPanel.new()
	_panel.name = DOCK_TITLE
	_panel.server = _server
	if ClassDB.class_exists("EditorDock"):
		_dock = ClassDB.instantiate("EditorDock")
		_dock.set("title", DOCK_TITLE)
		_dock.set("layout_key", "gladekit_mcp_bridge")
		_dock.set("default_slot", DOCK_SLOT_RIGHT_UL)
		_dock.add_child(_panel)
		call("add_dock", _dock)
	else:
		add_control_to_dock(DOCK_SLOT_RIGHT_UL, _panel)


func _remove_panel() -> void:
	if _dock != null:
		call("remove_dock", _dock)
		_dock.queue_free()  # Frees the panel inside it too.
	elif _panel != null:
		remove_control_from_docks(_panel)
		_panel.queue_free()
	_dock = null
	_panel = null
