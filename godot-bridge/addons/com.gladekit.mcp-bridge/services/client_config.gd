extends RefCounted

# Adds the GladeKit MCP server to an AI client's own config, for the setup
# panel's Configure buttons (ui/setup_panel.gd).
#
# These files belong to other apps and often hold other servers' secrets, so:
#   - A JSON file is edited as TEXT, not parsed and written back. Godot's JSON
#     turns every number into a float and drops the user's formatting, which
#     would rewrite settings we have no business touching.
#   - Every edit is checked before it is written: the result must parse, hold
#     our entry, and equal the original once our entry is taken out.
#   - A file we can't read as plain JSON (comments, a typo) is left alone.
#   - The previous contents go to <file>.gladekit-backup, readable only by the
#     owner, before anything is written.
#   - An existing GladeKit entry, under any name, is never changed.
#
# Claude Code goes through its own `claude mcp add` instead: ~/.claude.json is
# live state that a running session rewrites, so editing it could lose data.

const SERVER_NAME := "gladekit-mcp"
const PACKAGE := "gladekit-mcp"
const MODULE := "gladekit_mcp"
const BACKUP_SUFFIX := ".gladekit-backup"

const KIND_JSON := "json"
const KIND_TOML := "toml"
const KIND_CLAUDE_CLI := "claude_cli"

const STATE_NOT_INSTALLED := "not_installed"
const STATE_NOT_CONFIGURED := "not_configured"
const STATE_CONFIGURED := "configured"
const STATE_UNREADABLE := "unreadable"


# ── Client catalog ───────────────────────────────────────────────────────

## The clients the panel can set up. Pure: `env` carries os, home and appdata,
## so tests can ask for any platform's paths.
static func clients(env: Dictionary) -> Array:
	var home := str(env.get("home", ""))
	var support := _support_dir(env)
	var vscode_user := support.path_join("Code/User")
	var cline := vscode_user.path_join("globalStorage/saoudrizwan.claude-dev")
	return [
		{
			"id": "claude_code", "label": "Claude Code", "kind": KIND_CLAUDE_CLI,
			"path": home.path_join(".claude.json"), "root_key": "mcpServers",
			"detect": [home.path_join(".claude.json"), home.path_join(".claude")],
			"next_step": "Start a new Claude Code session to load it.",
		},
		{
			"id": "claude_desktop", "label": "Claude Desktop", "kind": KIND_JSON,
			"path": support.path_join("Claude/claude_desktop_config.json"), "root_key": "mcpServers",
			"detect": [support.path_join("Claude")],
			"next_step": "Quit and reopen Claude Desktop to load it.",
		},
		{
			"id": "codex", "label": "Codex", "kind": KIND_TOML,
			"path": home.path_join(".codex/config.toml"), "root_key": "mcp_servers",
			"detect": [home.path_join(".codex")],
			"next_step": "Start a new Codex session to load it.",
		},
		{
			"id": "cursor", "label": "Cursor", "kind": KIND_JSON,
			"path": home.path_join(".cursor/mcp.json"), "root_key": "mcpServers",
			"detect": [home.path_join(".cursor")],
			"next_step": "Restart Cursor if the server doesn't appear in its MCP settings.",
		},
		{
			"id": "vscode", "label": "VS Code (Copilot)", "kind": KIND_JSON,
			"path": vscode_user.path_join("mcp.json"), "root_key": "servers",
			"stdio_type": true,
			"detect": [vscode_user],
			"next_step": "In VS Code, run \"MCP: List Servers\" and start gladekit-mcp.",
		},
		{
			"id": "windsurf", "label": "Windsurf", "kind": KIND_JSON,
			"path": home.path_join(".codeium/windsurf/mcp_config.json"), "root_key": "mcpServers",
			"detect": [home.path_join(".codeium/windsurf")],
			"next_step": "Refresh the MCP servers list in Windsurf to load it.",
		},
		{
			"id": "cline", "label": "Cline", "kind": KIND_JSON,
			"path": cline.path_join("settings/cline_mcp_settings.json"), "root_key": "mcpServers",
			"detect": [cline],
			"next_step": "Open Cline's MCP servers list to check it started.",
		},
	]


static func current_env() -> Dictionary:
	var home := OS.get_environment("HOME")
	if home == "":
		home = OS.get_environment("USERPROFILE")
	return {
		"os": OS.get_name(),
		"home": home.replace("\\", "/"),
		"appdata": OS.get_environment("APPDATA").replace("\\", "/"),
		"path": OS.get_environment("PATH"),
	}


static func _support_dir(env: Dictionary) -> String:
	var home := str(env.get("home", ""))
	match str(env.get("os", "")):
		"macOS":
			return home.path_join("Library/Application Support")
		"Windows":
			var appdata := str(env.get("appdata", ""))
			return appdata if appdata != "" else home.path_join("AppData/Roaming")
	return home.path_join(".config")


# ── Finding executables ──────────────────────────────────────────────────

## Full path of `tool` ("uvx", "claude"), or "" when it isn't found. An editor
## started from the Dock or Start menu has a much shorter PATH than a terminal,
## so the usual install folders are searched too.
static func find_executable(tool: String, env: Dictionary) -> String:
	for candidate: String in executable_candidates(tool, env):
		if FileAccess.file_exists(candidate):
			return candidate
	return ""


static func executable_candidates(tool: String, env: Dictionary) -> Array:
	var home := str(env.get("home", ""))
	var windows := str(env.get("os", "")) == "Windows"
	var dirs: Array = []
	for dir: String in str(env.get("path", "")).split(";" if windows else ":", false):
		dirs.append(dir.replace("\\", "/"))
	dirs.append(home.path_join(".local/bin"))
	dirs.append(home.path_join(".cargo/bin"))
	if windows:
		dirs.append(_support_dir(env).path_join("npm"))
	else:
		dirs.append_array(["/opt/homebrew/bin", "/usr/local/bin", home.path_join(".claude/local")])
	if str(env.get("os", "")) == "macOS":
		# python.org's installer: `pip install uv` lands here.
		var versions := "/Library/Frameworks/Python.framework/Versions"
		if DirAccess.dir_exists_absolute(versions):
			for version in DirAccess.get_directories_at(versions):
				dirs.append(versions.path_join(version).path_join("bin"))
	var names: Array = [tool + ".exe", tool + ".cmd"] if windows else [tool]
	var out: Array = []
	for dir: String in dirs:
		for file_name: String in names:
			var full := dir.path_join(file_name)
			if not out.has(full):
				out.append(full)
	return out


# ── The entry we add ─────────────────────────────────────────────────────

## The server entry. `uvx_path` is the full path when known: clients started
## from the Dock often can't see a bare `uvx`.
static func server_entry(client: Dictionary, uvx_path: String) -> Dictionary:
	var entry: Dictionary = {}
	if bool(client.get("stdio_type", false)):
		entry["type"] = "stdio"
	entry["command"] = uvx_path if uvx_path != "" else "uvx"
	entry["args"] = [PACKAGE]
	return entry


## What "Copy config" puts on the clipboard. Works in any client that reads
## the common `mcpServers` shape.
static func snippet() -> String:
	return JSON.stringify(
		{"mcpServers": {SERVER_NAME: {"command": "uvx", "args": [PACKAGE]}}}, "  ", false
	)


static func claude_add_args(uvx_path: String) -> PackedStringArray:
	return PackedStringArray([
		"mcp", "add", "--scope", "user", "--transport", "stdio", SERVER_NAME,
		"--", uvx_path if uvx_path != "" else "uvx", PACKAGE,
	])


static func claude_add_command() -> String:
	return "claude mcp add --scope user --transport stdio %s -- uvx %s" % [SERVER_NAME, PACKAGE]


# ── Status ───────────────────────────────────────────────────────────────

## {state, entry_name, unity_only}. Reads the client's config, never writes.
static func status(client: Dictionary, project_path: String = "") -> Dictionary:
	var path := str(client["path"])
	if not FileAccess.file_exists(path):
		for marker: String in client["detect"]:
			if DirAccess.dir_exists_absolute(marker) or FileAccess.file_exists(marker):
				return _status(STATE_NOT_CONFIGURED)
		return _status(STATE_NOT_INSTALLED)
	var text := FileAccess.get_file_as_string(path)
	if client["kind"] == KIND_TOML:
		return _status(STATE_CONFIGURED if toml_has_server(text) else STATE_NOT_CONFIGURED)
	if text.strip_edges() == "":
		return _status(STATE_NOT_CONFIGURED)
	var data = _parse_object(text)
	if data == null:
		return _status(STATE_UNREADABLE)
	var scopes: Array = [data]
	if client["kind"] == KIND_CLAUDE_CLI and data.get("projects") is Dictionary:
		# `claude mcp add` without --scope files the server under the project.
		scopes.append(data["projects"].get(project_path, {}))
	for scope in scopes:
		if not (scope is Dictionary) or not (scope.get(client["root_key"]) is Dictionary):
			continue
		var servers: Dictionary = scope[client["root_key"]]
		for entry_name in servers:
			if is_gladekit_entry(servers[entry_name]):
				return _status(STATE_CONFIGURED, str(entry_name), _is_unity_only(servers[entry_name]))
	return _status(STATE_NOT_CONFIGURED)


static func _status(state: String, entry_name: String = "", unity_only: bool = false) -> Dictionary:
	return {"state": state, "entry_name": entry_name, "unity_only": unity_only}


## True for any way of launching the server: uvx, pip's console script, or
## `python -m gladekit_mcp`, with or without a pinned version.
static func is_gladekit_entry(entry) -> bool:
	if not (entry is Dictionary):
		return false
	var words: Array = [str(entry.get("command", "")).get_file().get_basename()]
	if entry.get("args") is Array:
		words.append_array(entry["args"])
	for word in words:
		var text := str(word)
		if text == PACKAGE or text == MODULE or text.begins_with(PACKAGE + "@") or text.begins_with(PACKAGE + "="):
			return true
	return false


static func _is_unity_only(entry: Dictionary) -> bool:
	return entry.get("env") is Dictionary and str(entry["env"].get("GLADEKIT_MCP_FORCE_ENGINE", "")).to_lower() == "unity"


static func toml_has_server(text: String) -> bool:
	for line: String in text.split("\n"):
		var code := line.strip_edges()
		if not code.begins_with("#") and (code.contains(PACKAGE) or code.contains(MODULE)):
			return true
	return false


# ── Writing ──────────────────────────────────────────────────────────────

## Add the server to a JSON or TOML client config. {ok, error, backup}.
static func configure_file(client: Dictionary, uvx_path: String) -> Dictionary:
	var path := str(client["path"])
	var exists := FileAccess.file_exists(path)
	var text := ""
	if exists:
		text = FileAccess.get_file_as_string(path)
		if text == "" and FileAccess.get_open_error() != OK:
			return _failed("Could not read %s." % path)
	var entry := server_entry(client, uvx_path)
	var edited: Dictionary
	if client["kind"] == KIND_TOML:
		edited = append_toml_server(text, entry)
	else:
		edited = insert_json_server(text, str(client["root_key"]), SERVER_NAME, entry)
	if not edited["ok"]:
		return _failed(str(edited["error"]))

	if not exists:
		var mkdir_error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		if mkdir_error != OK and not DirAccess.dir_exists_absolute(path.get_base_dir()):
			return _failed("Could not create %s." % path.get_base_dir())
		if not _write_new(path, edited["text"]):
			return _failed("Could not write %s." % path)
		return {"ok": true, "error": "", "backup": ""}

	var backup := path + BACKUP_SUFFIX
	if not _write_new(backup, text, true):
		return _failed("Could not save a backup next to %s, so nothing was changed." % path)
	if not _overwrite(path, edited["text"]):
		_overwrite(path, text)
		return _failed("Could not write %s. The previous contents are in %s." % [path, backup])
	return {"ok": true, "error": "", "backup": backup}


static func _failed(error: String) -> Dictionary:
	return {"ok": false, "error": error, "backup": ""}


static func _write_new(path: String, text: String, private: bool = false) -> bool:
	if private and OS.get_name() != "Windows":
		# Create it empty and locked down first, so its contents are never
		# readable by other users, even briefly.
		var empty := FileAccess.open(path, FileAccess.WRITE)
		if empty == null:
			return false
		empty.close()
		FileAccess.set_unix_permissions(path, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
		return _overwrite(path, text)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(text)
	file.close()
	return FileAccess.get_file_as_string(path) == text


## Replace a file's contents in place. READ_WRITE rather than WRITE: the editor
## turns WRITE into "write a temp file, then rename it over", which can swap out
## a symlinked dotfile or lose its permissions.
static func _overwrite(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null:
		return false
	var bytes := text.to_utf8_buffer()
	file.store_buffer(bytes)
	file.resize(bytes.size())
	file.close()
	return FileAccess.get_file_as_string(path) == text


# ── TOML (Codex) ─────────────────────────────────────────────────────────

## A new table at the end of the file is valid TOML after any content, except
## when `mcp_servers` was written as an inline table, which can't be extended.
static func append_toml_server(text: String, entry: Dictionary) -> Dictionary:
	if toml_has_server(text):
		return {"ok": false, "text": text, "error": "GladeKit is already in this file."}
	for line: String in text.split("\n"):
		var compact := line.replace(" ", "").replace("\t", "")
		if compact.begins_with("mcp_servers=") or compact.begins_with("mcp_servers."):
			return {"ok": false, "text": text, "error": "This file writes mcp_servers in a form that can't be extended safely, so nothing was changed."}
	var newline := "\r\n" if text.contains("\r\n") else "\n"
	var out := text
	if out != "" and not out.ends_with("\n"):
		out += newline
	if out != "":
		out += newline
	# A JSON string is also a valid TOML basic string.
	out += "[mcp_servers.%s]" % SERVER_NAME + newline
	out += "command = %s" % JSON.stringify(entry["command"]) + newline
	out += "args = %s" % JSON.stringify(entry["args"]) + newline
	return {"ok": true, "text": out, "error": ""}


# ── JSON ─────────────────────────────────────────────────────────────────

## Insert `entry` as `root_key`.`entry_name`, leaving every other character of
## `text` as it was. {ok, text, error}.
static func insert_json_server(text: String, root_key: String, entry_name: String, entry: Dictionary) -> Dictionary:
	if text.strip_edges() == "":
		return {"ok": true, "text": JSON.stringify({root_key: {entry_name: entry}}, "  ", false) + "\n", "error": ""}
	var before = _parse_object(text)
	if before == null:
		return _json_failed(text, "This file isn't plain JSON (it may contain comments or a typo), so nothing was changed.")
	if before.has(root_key) and not (before[root_key] is Dictionary):
		return _json_failed(text, "\"%s\" in this file isn't an object, so nothing was changed." % root_key)
	if before.has(root_key) and before[root_key].has(entry_name):
		return _json_failed(text, "This file already has a server named \"%s\"." % entry_name)

	var root_open := text.find("{")
	var servers_open := _find_object_open(text, root_open, root_key) if before.has(root_key) else -1
	var newline := "\r\n" if text.contains("\r\n") else "\n"
	var out: String
	if before.has(root_key):
		if servers_open < 0:
			return _json_failed(text, "Could not find \"%s\" in this file, so nothing was changed." % root_key)
		var outer := _line_indent(text, servers_open)
		var unit := outer if outer != "" else "  "
		out = _insert_member(text, servers_open, entry_name, entry, outer, unit, newline)
	else:
		var unit := _first_indent(text)
		out = _insert_member(text, root_open, root_key, {entry_name: entry}, "", unit, newline)

	# Check the edit before anyone writes it.
	var after = _parse_object(out)
	if after == null or not (after.get(root_key) is Dictionary) or after[root_key].get(entry_name) != entry:
		return _json_failed(text, "Could not edit this file safely, so nothing was changed.")
	after[root_key].erase(entry_name)
	if not before.has(root_key):
		after.erase(root_key)
	if after != before:
		return _json_failed(text, "Could not edit this file safely, so nothing was changed.")
	return {"ok": true, "text": out, "error": ""}


static func _json_failed(text: String, error: String) -> Dictionary:
	return {"ok": false, "text": text, "error": error}


## The parsed object, or null. Instance parse: the static helper prints an
## engine error for a file that is simply the user's to fix.
static func _parse_object(text: String):
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return null
	return json.data


## Put `"key": value` first inside the object whose "{" is at `open`.
static func _insert_member(text: String, open: int, key: String, value, outer: String, unit: String, newline: String) -> String:
	var inner := outer + unit
	var body := JSON.stringify(value, unit, false).replace("\n", newline + inner)
	var member := "%s: %s" % [JSON.stringify(key), body]
	var next := _skip_space(text, open + 1)
	var head := text.substr(0, open + 1) + newline + inner + member
	if text[next] == "}":
		return head + newline + outer + text.substr(next)
	if text.substr(open + 1, next - open - 1).contains("\n"):
		return head + "," + text.substr(open + 1)
	return head + "," + newline + inner + text.substr(next)


## Index of the "{" that opens root[key]. Only looks at the root object's own
## keys, so the same name nested deeper or inside a string doesn't match.
static func _find_object_open(text: String, root_open: int, key: String) -> int:
	var depth := 0
	var i := root_open
	while i < text.length():
		var c := text[i]
		if c == "\"":
			var end := _string_end(text, i)
			if end < 0:
				return -1
			var colon := _skip_space(text, end + 1)
			if depth == 1 and colon < text.length() and text[colon] == ":" and text.substr(i + 1, end - i - 1) == key:
				var value := _skip_space(text, colon + 1)
				return value if value < text.length() and text[value] == "{" else -1
			i = end
		elif c == "{" or c == "[":
			depth += 1
		elif c == "}" or c == "]":
			depth -= 1
		i += 1
	return -1


static func _string_end(text: String, start: int) -> int:
	var i := start + 1
	while i < text.length():
		if text[i] == "\\":
			i += 1
		elif text[i] == "\"":
			return i
		i += 1
	return -1


static func _skip_space(text: String, from: int) -> int:
	var i := from
	while i < text.length() and text[i] in [" ", "\t", "\n", "\r"]:
		i += 1
	return i


static func _line_indent(text: String, index: int) -> String:
	var start := text.rfind("\n", index) + 1
	var end := start
	while end < text.length() and text[end] in [" ", "\t"]:
		end += 1
	return text.substr(start, end - start)


## The file's own indent (its first indented line), or two spaces.
static func _first_indent(text: String) -> String:
	for line: String in text.split("\n"):
		var trimmed := line.lstrip(" \t")
		if trimmed.strip_edges() != "" and trimmed.length() < line.length():
			return line.substr(0, line.length() - trimmed.length())
	return "  "
