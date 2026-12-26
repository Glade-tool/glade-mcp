extends GutTest

# The setup panel edits config files that belong to other apps. These tests pin
# the promises client_config.gd makes about them: nothing else in the file
# changes, a file we can't read is left alone, and a backup exists first.

const ClientConfig = preload("res://addons/com.gladekit.mcp-bridge/services/client_config.gd")
const UVX := "/opt/homebrew/bin/uvx"

var _dir: String


func before_each() -> void:
	_dir = ProjectSettings.globalize_path("user://client_config_test")
	_remove(_dir)
	DirAccess.make_dir_recursive_absolute(_dir)


func after_each() -> void:
	_remove(_dir)


func _remove(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	var dir := DirAccess.open(path)
	dir.include_hidden = true
	for sub in dir.get_directories():
		_remove(path.path_join(sub))
	for file in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _env(os_name: String = "macOS") -> Dictionary:
	return {"os": os_name, "home": _dir, "appdata": _dir.path_join("AppData/Roaming"), "path": ""}


func _client(id: String, os_name: String = "macOS") -> Dictionary:
	for client: Dictionary in ClientConfig.clients(_env(os_name)):
		if client["id"] == id:
			return client
	return {}


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _insert(text: String, root_key: String = "mcpServers") -> Dictionary:
	return ClientConfig.insert_json_server(text, root_key, "gladekit-mcp", {"command": UVX, "args": ["gladekit-mcp"]})


# ── JSON edits ───────────────────────────────────────────────────────────

func test_insert_keeps_every_other_character() -> void:
	var original := "{\n    \"theme\": \"dark\",\n    \"mcpServers\": {\n        \"other\": {\n            \"command\": \"npx\",\n            \"timeout\": 60,\n            \"env\": {\"TOKEN\": \"a\\\"}{b\"}\n        }\n    }\n}\n"
	var result := _insert(original)
	assert_true(result["ok"], str(result["error"]))
	var added := "\n        \"gladekit-mcp\": {\n            \"command\": \"%s\",\n            \"args\": [\n                \"gladekit-mcp\"\n            ]\n        }," % UVX
	assert_eq(result["text"].replace(added, ""), original, "only our block was added, in the file's own indent")
	assert_string_contains(result["text"], "\"timeout\": 60,", "numbers are not rewritten as 60.0")


func test_insert_into_empty_and_missing_objects() -> void:
	for text: String in ["", "  \n", "{}", "{\n}\n", "{\"mcpServers\": {}}", "{\"mcpServers\":{ }}", "{\"a\": 1}", "{\n\t\"a\": [1, 2]\n}"]:
		var result := _insert(text)
		assert_true(result["ok"], "%s: %s" % [JSON.stringify(text), result["error"]])
		var data = JSON.parse_string(result["text"])
		assert_eq(data["mcpServers"]["gladekit-mcp"]["args"], ["gladekit-mcp"])
		if text.contains("\"a\""):
			assert_true(data.has("a"), "the existing key survives")


func test_insert_handles_one_line_files() -> void:
	var result := _insert("{\"mcpServers\":{\"x\":{\"command\":\"y\"}}}")
	assert_true(result["ok"], str(result["error"]))
	assert_eq(JSON.parse_string(result["text"])["mcpServers"].size(), 2)


func test_insert_ignores_the_same_key_elsewhere() -> void:
	var original := "{\n  \"note\": \"mcpServers\",\n  \"projects\": {\"p\": {\"mcpServers\": {\"deep\": {}}}},\n  \"mcpServers\": {\"top\": {}}\n}"
	var data = JSON.parse_string(_insert(original)["text"])
	assert_true(data["mcpServers"].has("gladekit-mcp"))
	assert_false(data["projects"]["p"]["mcpServers"].has("gladekit-mcp"))


func test_insert_keeps_windows_line_endings() -> void:
	var result := _insert("{\r\n  \"mcpServers\": {\r\n    \"x\": {}\r\n  }\r\n}\r\n")
	assert_true(result["ok"], str(result["error"]))
	assert_eq(result["text"].replace("\r\n", "").count("\n"), 0, "no bare newline was mixed in")


func test_insert_refuses_what_it_cannot_edit() -> void:
	for text: String in [
		"{\n  // my servers\n  \"mcpServers\": {}\n}",
		"{\"mcpServers\": {}",
		"[]",
		"{\"mcpServers\": []}",
		"{\"mcpServers\": {\"gladekit-mcp\": {\"command\": \"mine\"}}}",
	]:
		var result := _insert(text)
		assert_false(result["ok"], text)
		assert_eq(result["text"], text)
		assert_ne(result["error"], "")


func test_vscode_uses_its_own_shape() -> void:
	var client := _client("vscode")
	assert_eq(client["root_key"], "servers")
	assert_eq(ClientConfig.server_entry(client, "")["type"], "stdio")
	assert_eq(ClientConfig.server_entry(client, "")["command"], "uvx")


# ── Files ────────────────────────────────────────────────────────────────

func test_configure_backs_up_then_writes() -> void:
	var client := _client("cursor")
	var original := "{\n  \"mcpServers\": {\n    \"other\": {\"command\": \"npx\"}\n  }\n}\n"
	_write(client["path"], original)
	var result := ClientConfig.configure_file(client, UVX)
	assert_true(result["ok"], str(result["error"]))
	assert_eq(FileAccess.get_file_as_string(result["backup"]), original)
	assert_eq(ClientConfig.status(client)["state"], ClientConfig.STATE_CONFIGURED)
	assert_eq(JSON.parse_string(FileAccess.get_file_as_string(client["path"]))["mcpServers"].size(), 2)


func test_backup_is_private_and_permissions_survive() -> void:
	if OS.get_name() == "Windows":
		pending("unix permissions")
		return
	var client := _client("cursor")
	_write(client["path"], "{\"mcpServers\": {}}")
	FileAccess.set_unix_permissions(client["path"], 0x180)  # 0600
	var result := ClientConfig.configure_file(client, UVX)
	assert_eq(FileAccess.get_unix_permissions(result["backup"]), 0x180, "backups can hold tokens")
	assert_eq(FileAccess.get_unix_permissions(client["path"]), 0x180)


func test_configure_writes_through_a_symlink() -> void:
	if OS.get_name() == "Windows":
		pending("symlinks need admin rights on Windows")
		return
	var client := _client("cursor")
	var target := _dir.path_join("dotfiles/mcp.json")
	_write(target, "{\"mcpServers\": {}}")
	DirAccess.make_dir_recursive_absolute(client["path"].get_base_dir())
	assert_eq(DirAccess.open(_dir).create_link(target, client["path"]), OK)
	assert_true(ClientConfig.configure_file(client, UVX)["ok"])
	assert_string_contains(FileAccess.get_file_as_string(target), "gladekit-mcp")
	assert_true(DirAccess.open(client["path"].get_base_dir()).is_link(client["path"]), "the link itself is kept")


func test_configure_leaves_an_unreadable_file_alone() -> void:
	var client := _client("cursor")
	var original := "{\n  // comment\n  \"mcpServers\": {}\n}"
	_write(client["path"], original)
	assert_eq(ClientConfig.status(client)["state"], ClientConfig.STATE_UNREADABLE)
	var result := ClientConfig.configure_file(client, UVX)
	assert_false(result["ok"])
	assert_eq(FileAccess.get_file_as_string(client["path"]), original)
	assert_false(FileAccess.file_exists(client["path"] + ClientConfig.BACKUP_SUFFIX))


func test_configure_creates_a_missing_file() -> void:
	var client := _client("windsurf")
	DirAccess.make_dir_recursive_absolute(client["detect"][0])
	assert_eq(ClientConfig.status(client)["state"], ClientConfig.STATE_NOT_CONFIGURED)
	assert_true(ClientConfig.configure_file(client, "")["ok"])
	assert_eq(ClientConfig.status(client)["state"], ClientConfig.STATE_CONFIGURED)


func test_codex_appends_a_table() -> void:
	var client := _client("codex")
	var original := "model = \"gpt\"\n\n[mcp_servers.other]\ncommand = \"npx\""
	_write(client["path"], original)
	assert_true(ClientConfig.configure_file(client, "C:\\bin\\uvx.exe")["ok"])
	var text := FileAccess.get_file_as_string(client["path"])
	assert_true(text.begins_with(original))
	assert_string_contains(text, "\n\n[mcp_servers.gladekit-mcp]\ncommand = \"C:\\\\bin\\\\uvx.exe\"\nargs = [\"gladekit-mcp\"]\n")
	assert_false(ClientConfig.configure_file(client, UVX)["ok"], "a second click adds nothing")


func test_codex_refuses_an_inline_table() -> void:
	var result := ClientConfig.append_toml_server("mcp_servers = { a = { command = \"b\" } }\n", {"command": UVX, "args": []})
	assert_false(result["ok"])


# ── Status ───────────────────────────────────────────────────────────────

func test_status_not_installed() -> void:
	for client: Dictionary in ClientConfig.clients(_env()):
		assert_eq(ClientConfig.status(client)["state"], ClientConfig.STATE_NOT_INSTALLED, client["id"])


func test_status_finds_gladekit_under_any_name() -> void:
	for entry: Dictionary in [
		{"command": "uvx", "args": ["gladekit-mcp"]},
		{"command": "cmd", "args": ["/c", "uvx", "gladekit-mcp@latest"]},
		{"command": "python", "args": ["-m", "gladekit_mcp"]},
		{"command": "/Users/me/.local/bin/gladekit-mcp"},
	]:
		assert_true(ClientConfig.is_gladekit_entry(entry), str(entry))
	for entry in [{"command": "uvx", "args": ["other-mcp"]}, {"url": "https://x"}, "text", null]:
		assert_false(ClientConfig.is_gladekit_entry(entry), str(entry))


func test_status_flags_an_entry_pinned_to_unity() -> void:
	var client := _client("cursor")
	_write(client["path"], JSON.stringify({"mcpServers": {"gladekit-unity": {
		"command": "uvx", "args": ["gladekit-mcp"], "env": {"GLADEKIT_MCP_FORCE_ENGINE": "unity"},
	}}}))
	var status := ClientConfig.status(client)
	assert_eq(status["entry_name"], "gladekit-unity")
	assert_true(status["unity_only"])


func test_status_reads_claude_code_project_scope() -> void:
	var client := _client("claude_code")
	_write(client["path"], JSON.stringify({"projects": {"/game": {"mcpServers": {"g": {"command": "uvx", "args": ["gladekit-mcp"]}}}}}))
	assert_eq(ClientConfig.status(client, "/game")["state"], ClientConfig.STATE_CONFIGURED)
	assert_eq(ClientConfig.status(client, "/other")["state"], ClientConfig.STATE_NOT_CONFIGURED)


# ── Paths ────────────────────────────────────────────────────────────────

func test_paths_per_platform() -> void:
	assert_string_ends_with(_client("claude_desktop", "macOS")["path"], "/Library/Application Support/Claude/claude_desktop_config.json")
	assert_string_ends_with(_client("claude_desktop", "Windows")["path"], "/AppData/Roaming/Claude/claude_desktop_config.json")
	assert_string_ends_with(_client("vscode", "Linux")["path"], "/.config/Code/User/mcp.json")


func test_executables_are_found_outside_path() -> void:
	assert_eq(ClientConfig.find_executable("no-such-tool", _env()), "")
	var tool := _dir.path_join(".local/bin/no-such-tool")
	_write(tool, "")
	assert_eq(ClientConfig.find_executable("no-such-tool", _env()), tool)
	var windows := ClientConfig.executable_candidates("claude", {"os": "Windows", "home": "C:/Users/me", "appdata": "C:/A", "path": "C:\\bin;D:\\x"})
	assert_true(windows.has("C:/bin/claude.exe"))
	assert_true(windows.has("C:/A/npm/claude.cmd"))


## The panel, the README and `claude mcp add` must all name the same server.
func test_snippet_matches_the_readme() -> void:
	var data = JSON.parse_string(ClientConfig.snippet())
	assert_eq(data, {"mcpServers": {"gladekit-mcp": {"command": "uvx", "args": ["gladekit-mcp"]}}})
	assert_string_contains(ClientConfig.claude_add_command(), "--scope user --transport stdio gladekit-mcp -- uvx gladekit-mcp")
