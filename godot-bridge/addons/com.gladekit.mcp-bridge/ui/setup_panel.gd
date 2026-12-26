@tool
extends VBoxContainer

# The GladeKit dock: is the bridge up, has an AI client reached it, and one
# button per client that adds the MCP server to that client's config.
#
# Built in code so the addon ships no scene file. All file handling lives in
# services/client_config.gd; this script only shows state and reports results.

const ClientConfig = preload("res://addons/com.gladekit.mcp-bridge/services/client_config.gd")

const UV_INSTALL_URL := "https://docs.astral.sh/uv/getting-started/installation/"
const GUIDE_URL := "https://github.com/Glade-tool/glade-mcp#quick-start"
const POLL_SECONDS := 1.0
const DEFAULT_PORT := 8766

## Set by plugin.gd before the panel enters the tree. Anything with get_status().
var server: Object = null
## Tests replace this so nothing touches the real home folder.
var env: Dictionary = {}

var _bridge_dot: ColorRect
var _bridge_label: Label
var _client_dot: ColorRect
var _client_label: Label
var _uv_box: VBoxContainer
var _rows: VBoxContainer
var _message: Label
var _buttons: Array = []
var _uvx_path: String = ""
var _cli_thread: Thread = null


func _ready() -> void:
	if env.is_empty():
		env = ClientConfig.current_env()
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", _px(8))
	_build()
	refresh_clients()
	refresh_status()
	var timer := Timer.new()
	timer.wait_time = POLL_SECONDS
	timer.autostart = true
	timer.timeout.connect(_on_poll)
	add_child(timer)
	visibility_changed.connect(_on_visibility_changed)


func _exit_tree() -> void:
	if _cli_thread != null:
		_cli_thread.wait_to_finish()
		_cli_thread = null


func _on_poll() -> void:
	if is_visible_in_tree():
		refresh_status()


func _on_visibility_changed() -> void:
	# The user may have edited a config, or installed uv, since last time.
	if is_visible_in_tree():
		refresh_clients()
		refresh_status()


# ── Layout ───────────────────────────────────────────────────────────────

func _build() -> void:
	var bridge := _status_row()
	_bridge_dot = bridge[0]
	_bridge_label = bridge[1]
	var client := _status_row()
	_client_dot = client[0]
	_client_label = client[1]

	_uv_box = VBoxContainer.new()
	_uv_box.add_child(_text("GladeKit needs uv, a free tool that runs the MCP server. Install it, then come back to this tab."))
	var uv_button := Button.new()
	uv_button.text = "How to install uv"
	uv_button.pressed.connect(func() -> void: OS.shell_open(UV_INSTALL_URL))
	_uv_box.add_child(uv_button)
	add_child(_uv_box)

	add_child(HSeparator.new())
	add_child(_text("Connect your AI client"))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = _px(120)
	add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)

	_message = _text("")
	_message.hide()
	add_child(_message)

	var footer := HFlowContainer.new()
	var copy := Button.new()
	copy.text = "Copy config"
	copy.tooltip_text = "Copies the MCP server config, for a client that isn't listed."
	copy.pressed.connect(_on_copy_pressed)
	footer.add_child(copy)
	var guide := Button.new()
	guide.text = "Setup guide"
	guide.pressed.connect(func() -> void: OS.shell_open(GUIDE_URL))
	footer.add_child(guide)
	add_child(footer)


func _status_row() -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", _px(8))
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(_px(8), _px(8))
	# One line tall, so the dot stays beside the first line of wrapped text.
	var dot_box := CenterContainer.new()
	dot_box.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	dot_box.add_child(dot)
	row.add_child(dot_box)
	var label := _text("")
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	add_child(row)
	dot_box.custom_minimum_size.y = label.get_combined_minimum_size().y
	return [dot, label]


func _text(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _px(size: int) -> int:
	return int(size * EditorInterface.get_editor_scale()) if Engine.is_editor_hint() else size


func _color(color_name: String) -> Color:
	return get_theme_color(color_name, "Editor")


# ── Status ───────────────────────────────────────────────────────────────

func refresh_status() -> void:
	var status: Dictionary = server.get_status() if server != null and is_instance_valid(server) else {}
	_bridge_label.text = bridge_text(status)
	_bridge_dot.color = _color("success_color" if status.get("running", false) else "error_color")
	_client_label.text = client_text(status)
	var connected: bool = int(status.get("msec_since_client", -1)) >= 0
	_client_dot.color = _color("success_color" if connected else "disabled_font_color")


static func bridge_text(status: Dictionary) -> String:
	if not status.get("running", false):
		var error := str(status.get("error", ""))
		return "Bridge not running. %s" % (error if error != "" else "Turn the plugin off and on in Project Settings.")
	var text := "Bridge running (v%s, %d tools)" % [status["version"], status["tool_count"]]
	if int(status["port"]) != DEFAULT_PORT:
		# Clients dial the default port unless they are told otherwise.
		text += " on port %d. Set GODOT_BRIDGE_URL=ws://localhost:%d in your AI client's config." % [status["port"], status["port"]]
	return text


static func client_text(status: Dictionary) -> String:
	var msec := int(status.get("msec_since_client", -1))
	if msec < 0:
		return "No AI client has connected yet"
	var seconds := msec / 1000
	if seconds < 60:
		return "AI client connected"
	if seconds < 3600:
		return "AI client last seen %d min ago" % (seconds / 60)
	return "AI client last seen %d h ago" % (seconds / 3600)


# ── Client rows ──────────────────────────────────────────────────────────

func refresh_clients() -> void:
	_uvx_path = ClientConfig.find_executable("uvx", env)
	_uv_box.visible = _uvx_path == ""
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_buttons.clear()
	var project_path := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var missing: Array = []
	for client: Dictionary in ClientConfig.clients(env):
		var status := ClientConfig.status(client, project_path)
		if status["state"] == ClientConfig.STATE_NOT_INSTALLED:
			missing.append(client["label"])
		else:
			_add_client_row(client, status)
	if _rows.get_child_count() == 0:
		_rows.add_child(_text("No supported AI client was found on this computer."))
	if not missing.is_empty():
		var note := _text("Not found on this computer: %s" % ", ".join(missing))
		note.add_theme_color_override("font_color", _color("disabled_font_color"))
		_rows.add_child(note)


func _add_client_row(client: Dictionary, status: Dictionary) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = client["label"]
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.clip_text = true
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.tooltip_text = client["path"]
	row.add_child(label)
	match status["state"]:
		ClientConfig.STATE_CONFIGURED:
			var done := Label.new()
			done.text = "Unity only" if status["unity_only"] else "Set up"
			done.mouse_filter = Control.MOUSE_FILTER_PASS
			done.tooltip_text = (
				"This client's GladeKit entry sets GLADEKIT_MCP_FORCE_ENGINE=unity. Remove that to use it with Godot."
				if status["unity_only"] else "GladeKit is in this client's config."
			)
			done.add_theme_color_override("font_color", _color("warning_color" if status["unity_only"] else "success_color"))
			row.add_child(done)
		ClientConfig.STATE_UNREADABLE:
			var manual := Label.new()
			manual.text = "Set up by hand"
			manual.mouse_filter = Control.MOUSE_FILTER_PASS
			manual.tooltip_text = "GladeKit can't edit this file safely because it isn't plain JSON. Use Copy config and paste it in yourself:\n%s" % client["path"]
			manual.add_theme_color_override("font_color", _color("warning_color"))
			row.add_child(manual)
		_:
			var button := Button.new()
			button.text = "Configure"
			button.disabled = _cli_thread != null
			button.tooltip_text = (
				"Runs: %s" % ClientConfig.claude_add_command()
				if client["kind"] == ClientConfig.KIND_CLAUDE_CLI
				else "Adds GladeKit to %s\nYour current file is backed up first." % client["path"]
			)
			button.pressed.connect(_on_configure_pressed.bind(client))
			row.add_child(button)
			_buttons.append(button)
	_rows.add_child(row)


# ── Actions ──────────────────────────────────────────────────────────────

func _on_copy_pressed() -> void:
	DisplayServer.clipboard_set(ClientConfig.snippet())
	_show_message("Config copied. Paste it into your client's MCP settings.", "success_color")


func _on_configure_pressed(client: Dictionary) -> void:
	if client["kind"] == ClientConfig.KIND_CLAUDE_CLI:
		_configure_claude_code(client)
		return
	var result := ClientConfig.configure_file(client, _uvx_path)
	refresh_clients()
	if result["ok"]:
		_show_message("%s is set up. %s" % [client["label"], client["next_step"]], "success_color")
	else:
		_show_message("%s Use Copy config to add it yourself." % result["error"], "error_color")


# `claude` takes a second or two to start, so it runs off the main thread.
func _configure_claude_code(client: Dictionary) -> void:
	var claude := ClientConfig.find_executable("claude", env)
	if claude == "":
		_offer_claude_command("Couldn't find the claude command.")
		return
	var args := ClientConfig.claude_add_args(_uvx_path)
	if claude.ends_with(".cmd"):
		args = PackedStringArray(["/c", claude]) + args
		claude = "cmd.exe"
	for button: Button in _buttons:
		button.disabled = true
	_show_message("Adding GladeKit to Claude Code...", "font_color")
	_cli_thread = Thread.new()
	_cli_thread.start(_run_claude.bind(claude, args, client))


func _run_claude(claude: String, args: PackedStringArray, client: Dictionary) -> void:
	var output: Array = []
	var exit_code := OS.execute(claude, args, output, true)
	_on_claude_finished.call_deferred(exit_code, "".join(output), client)


func _on_claude_finished(exit_code: int, output: String, client: Dictionary) -> void:
	if _cli_thread == null:
		return  # The panel closed while the command was running.
	_cli_thread.wait_to_finish()
	_cli_thread = null
	refresh_clients()
	if exit_code == 0:
		_show_message("%s is set up. %s" % [client["label"], client["next_step"]], "success_color")
	else:
		push_warning("[GladeKit MCP Bridge] claude mcp add failed (%d): %s" % [exit_code, output.strip_edges()])
		_offer_claude_command("Claude Code didn't accept the change (details are in the Output panel).")


func _offer_claude_command(reason: String) -> void:
	DisplayServer.clipboard_set(ClientConfig.claude_add_command())
	_show_message("%s The setup command is on your clipboard: paste it into a terminal." % reason, "warning_color")


func _show_message(text: String, color_name: String) -> void:
	_message.text = text
	_message.add_theme_color_override("font_color", get_theme_color("font_color", "Label") if color_name == "font_color" else _color(color_name))
	_message.show()
