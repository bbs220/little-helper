@tool
extends RefCounted

## Slash command router, autocomplete definitions, and prompt @context collector.

const ToolRegistry = preload("res://addons/LittleHelper/src/core/tool_registry.gd")
const Utils = preload("res://addons/LittleHelper/src/tools/tool_utils.gd")

const BROWSE_MENTION: Dictionary = {
	"name": "@Browse...",
	"desc": "Pick a project file via file dialog",
	"usage": "@Browse..."
}
const READABLE_FILE_EXTS: Array[String] = [
	"gd", "tscn", "tres", "json", "cfg", "txt", "md", "csv", "gdshader", "shader", "godot", "cs"
]
const FILE_CACHE_TTL_MSEC := 5000
const MAX_SCAN_FILES := 600

static var _cached_project_files: Array[String] = []
static var _cached_files_msec: int = -100000

const CONTEXT_MENTIONS: Array[Dictionary] = [
	{"name": "@script", "desc": "Active GDScript in Godot Script Editor", "usage": "@script"},
	{"name": "@node", "desc": "Selected node in scene tree & inspector", "usage": "@node"},
	{"name": "@tree", "desc": "Active scene node tree hierarchy", "usage": "@tree"},
	{"name": "@docs", "desc": "Engine documentation from ClassDB", "usage": "@docs"},
	{"name": "@logs", "desc": "Recent Godot debug & error logs", "usage": "@logs"}
]

const COMMANDS: Array[Dictionary] = [
	{"name": "/help", "desc": "Show all available commands and usage", "usage": "/help"},
	{"name": "/selected", "desc": "Inspect currently selected node in editor", "usage": "/selected"},
	{"name": "/select", "desc": "Select & focus a node in scene tree & inspector", "usage": "/select <node_path>"},
	{"name": "/tree", "desc": "View full scene tree hierarchy", "usage": "/tree"},
	{"name": "/inspect", "desc": "Inspect node properties by path", "usage": "/inspect <node_path>"},
	{"name": "/tools", "desc": "List registered MCP & engine tools", "usage": "/tools"},
	{"name": "/clear", "desc": "Clear chat history", "usage": "/clear"},
	{"name": "/save", "desc": "Save active scene (or '/save all' for all scenes)", "usage": "/save [all]"},
	{"name": "/open", "desc": "Open a scene (.tscn) in editor tab", "usage": "/open <scene_path>"},
	{"name": "/remove", "desc": "Remove node from scene with Undo/Redo", "usage": "/remove <node_path>"},
	{"name": "/run", "desc": "Play main project scene (or custom scene path)", "usage": "/run [scene_path]"},
	{"name": "/stop", "desc": "Stop playing running project scene", "usage": "/stop"},
	{"name": "/logs", "desc": "View recent Godot debug & error logs", "usage": "/logs [lines]"},
	{"name": "/setting", "desc": "Get, set, or search ProjectSettings", "usage": "/setting <name_or_prefix> [value]"},
	{"name": "/eval", "desc": "Execute GDScript snippet or expression", "usage": "/eval <code>"},
	{"name": "/doc", "desc": "Inspect Godot 4 class or method documentation from ClassDB", "usage": "/doc <class_name>[.<symbol>]"},
	{"name": "/script", "desc": "Inspect the active GDScript open in Godot Script Editor", "usage": "/script"},
	{"name": "/error", "desc": "Test error status indicator", "usage": "/error"}
]


static func try_execute(clean_text: String, mode_status: String) -> Dictionary:
	if clean_text == "/clear":
		return {"handled": true, "action": "clear"}
	if clean_text == "/error":
		return {"handled": true, "action": "error"}
	if clean_text == "/help":
		return _reply(_build_help_text(mode_status))
	if clean_text == "/tools":
		return _reply(_build_tools_text())
	if clean_text == "/selected":
		return _reply("[code]%s[/code]" % JSON.stringify(ToolRegistry.execute_tool("get_selected_nodes", {}), "\t"))
	if clean_text == "/select" or clean_text.begins_with("/select "):
		var res := ToolRegistry.execute_tool("select_node", {"node_path": clean_text.substr(7).strip_edges()})
		if res.has("success"):
			return _reply("[color=#66ff99]Selected node:[/color] [b]%s[/b] (%s) at [code]%s[/code]" % [res["selected_node"], res["type"], res["path"]])
		return _reply("[color=#ff7777]%s[/color]" % str(res.get("error", "Failed to select node.")))
	if clean_text == "/tree":
		return _reply("[code]%s[/code]" % JSON.stringify(ToolRegistry.execute_tool("get_scene_tree", {}), "\t"))
	if clean_text == "/inspect" or clean_text.begins_with("/inspect "):
		var res := ToolRegistry.execute_tool("inspect_node", {"node_path": clean_text.substr(8).strip_edges()})
		return _reply("[code]%s[/code]" % JSON.stringify(res, "\t"))
	if clean_text == "/save" or clean_text.begins_with("/save "):
		var arg := clean_text.substr(5).strip_edges().to_lower()
		var res := ToolRegistry.execute_tool("save_scene", {"all": arg == "all"})
		return _status_reply(res)
	if clean_text == "/run" or clean_text.begins_with("/run "):
		var res := ToolRegistry.execute_tool("run_project", {"scene_path": clean_text.substr(4).strip_edges()})
		return _status_reply(res)
	if clean_text == "/stop":
		var res := ToolRegistry.execute_tool("stop_project", {})
		return _reply(str(res.get("message", res.get("error", "Done"))))
	if clean_text == "/logs" or clean_text.begins_with("/logs "):
		var arg := clean_text.substr(5).strip_edges()
		var lines_cnt := int(arg) if arg.is_valid_int() else 35
		var res := ToolRegistry.execute_tool("get_debug_logs", {"max_lines": lines_cnt})
		if res.has("logs"):
			return _reply("[b]Debug Logs (%s):[/b]\n[code]%s[/code]" % [res.get("log_file", "godot.log"), res["logs"]])
		return _reply(str(res.get("message", res.get("error", "No logs found."))))
	if clean_text == "/open" or clean_text.begins_with("/open "):
		var res := ToolRegistry.execute_tool("open_scene", {"scene_path": clean_text.substr(5).strip_edges()})
		if res.has("success"):
			return _reply("[color=#66ff99]Opened scene:[/color] [code]%s[/code]" % res["opened_scene"])
		return _reply("[color=#ff7777]%s[/color]" % str(res.get("error", "Failed to open scene.")))
	if clean_text == "/remove" or clean_text.begins_with("/remove "):
		var res := ToolRegistry.execute_tool("remove_node", {"node_path": clean_text.substr(7).strip_edges()})
		if res.has("success"):
			return _reply("[color=#66ff99]Removed node:[/color] [b]%s[/b] from [code]%s[/code] (Ctrl+Z to undo)" % [res["removed_node"], res["parent"]])
		return _reply("[color=#ff7777]%s[/color]" % str(res.get("error", "Failed to remove node.")))
	if clean_text == "/setting" or clean_text.begins_with("/setting "):
		var parts := clean_text.substr(8).strip_edges().split(" ", false, 1)
		var dict := {"setting": parts[0] if parts.size() > 0 else ""}
		if parts.size() > 1:
			dict["value"] = parts[1]
		return _reply("[code]%s[/code]" % JSON.stringify(ToolRegistry.execute_tool("project_setting", dict), "\t"))
	if clean_text == "/eval" or clean_text.begins_with("/eval "):
		var res := ToolRegistry.execute_tool("execute_code", {"code": clean_text.substr(5).strip_edges()})
		if res.has("success"):
			var result_str: String = JSON.stringify(res["result"], "\t") if (res["result"] is Dictionary or res["result"] is Array) else str(res["result"])
			return _reply("[color=#66ff99]Result (%s):[/color] [code]%s[/code]" % [res.get("mode", "ok"), result_str])
		return _reply("[color=#ff7777]Eval error: %s[/color]" % str(res.get("error", "Execution failed.")))
	if clean_text == "/doc" or clean_text.begins_with("/doc "):
		return _reply(_build_doc_text(clean_text.substr(5).strip_edges()))
	if clean_text == "/script":
		return _reply(_build_active_script_text())
	
	return {"handled": false}


static func _reply(text: String) -> Dictionary:
	return {"handled": true, "action": "reply", "text": text}


static func _status_reply(res: Dictionary) -> Dictionary:
	var msg: String = str(res.get("message", res.get("error", "Done")))
	var color := "#66ff99" if res.has("success") else "#ff7777"
	return _reply("[color=%s]%s[/color]" % [color, msg])


static func _build_help_text(mode_status: String) -> String:
	var lines: Array[String] = ["[b]Available Commands:[/b]"]
	for cmd in COMMANDS:
		lines.append("• [b]%s[/b] — %s" % [cmd.get("usage", cmd["name"]), cmd["desc"]])
	lines.append("\n[color=#888888]Tip: Press [b]Tab[/b] to autocomplete slash commands.[/color]")
	lines.append("\n[b]Mode:[/b] %s" % mode_status)
	return "\n".join(lines)


static func _build_tools_text() -> String:
	var defs := ToolRegistry.get_tool_definitions()
	var lines := ["[b]Available Tools (%d):[/b]" % defs.size()]
	for d in defs:
		lines.append("• [b]%s[/b]: %s" % [d["name"], d["description"]])
	return "\n".join(lines)


static func _build_doc_text(arg: String) -> String:
	if arg.is_empty():
		return "Usage: [b]/doc <class_name>[.<method_or_property>][/b]\nExample: [code]/doc CharacterBody3D[/code] or [code]/doc CharacterBody3D.move_and_slide[/code]"
	var parts := arg.split(".", false, 1)
	var sym := parts[1] if parts.size() > 1 else ""
	var res := ToolRegistry.execute_tool("get_documentation", {"class_name": parts[0], "symbol": sym})
	if res.has("error"):
		return "[color=#ff7777]%s[/color]" % str(res["error"])
	if res.get("type") == "method":
		return "[b]%s.%s[/b] (Method):\n[code]%s[/code]" % [res["class"], res["name"], res["signature"]]
	if res.get("type") == "property":
		return "[b]%s.%s[/b] (Property):\n[code]var %s: %s[/code] (Hint: %s)" % [res["class"], res["name"], res["name"], res["property_type"], res.get("hint_string", "")]
	if res.get("type") == "signal":
		return "[b]%s.%s[/b] (Signal):\n[code]%s[/code]" % [res["class"], res["name"], res["signature"]]
	
	var lines := [
		"[b]Class: %s[/b] (Inherits: %s)" % [res["class_name"], res.get("inherits", "Object")],
		"\n[b]Key Methods (%d):[/b]" % res.get("methods", []).size()
	]
	for m in res.get("methods", []):
		lines.append("  • [code]%s[/code]" % m)
	if not res.get("properties", []).is_empty():
		lines.append("\n[b]Key Properties:[/b]")
		for p in res.get("properties", []):
			lines.append("  • [code]%s[/code]" % p)
	if not res.get("signals", []).is_empty():
		lines.append("\n[b]Signals:[/b]")
		for s in res.get("signals", []):
			lines.append("  • [code]%s[/code]" % s)
	return "\n".join(lines)


static func _build_active_script_text() -> String:
	var script: Script = Utils.get_active_script()
	if not is_instance_valid(script):
		return "No GDScript is currently open in the Godot Script Editor."
	var path: String = script.resource_path if script.resource_path else "Unsaved Script"
	var lines: PackedStringArray = script.source_code.split("\n")
	return "[b]Active Script:[/b] [code]%s[/code] (%d lines)\n[color=#888888]Tip: Type [color=#66ccff][b]@script[/b][/color] in your prompt to include this script as context.[/color]" % [path, lines.size()]


static func gather_prompt_context(prompt_text: String) -> String:
	var parts: Array[String] = []
	var lower := prompt_text.to_lower()
	
	# 1. Active Script (@script)
	if lower.contains("@script") or lower.contains("@active_script"):
		var script: Script = Utils.get_active_script()
		if is_instance_valid(script):
			var path: String = script.resource_path if script.resource_path else "active_script.gd"
			var code: String = script.source_code
			if code.length() > 4000:
				code = code.substr(0, 4000) + "\n# ... (truncated)"
			parts.append("--- Active Script (%s) ---\n```gdscript\n%s\n```" % [path, code])
	
	# 2. Selected Node (@node)
	if lower.contains("@node") or lower.contains("@selected"):
		var sel := ToolRegistry.execute_tool("get_selected_nodes", {})
		var nodes: Array = sel.get("selected_nodes", [])
		if not nodes.is_empty():
			var node_path: String = str(nodes[0].get("path", ""))
			var insp := ToolRegistry.execute_tool("inspect_node", {"node_path": node_path})
			parts.append("--- Selected Node ---\n```json\n%s\n```" % JSON.stringify(insp, "\t"))
	
	# 3. Scene Tree (@tree)
	if lower.contains("@tree"):
		var tree_res := ToolRegistry.execute_tool("get_scene_tree", {"max_depth": 4})
		parts.append("--- Active Scene Tree ---\n```json\n%s\n```" % JSON.stringify(tree_res, "\t"))
	
	# 4. Godot Engine Docs (@docs)
	if lower.contains("@docs"):
		parts.append("--- Documentation Note ---\nUse strict Godot 4 GDScript APIs. Check ClassDB methods carefully.")
	
	# 5. Debug Logs (@logs)
	if lower.contains("@logs"):
		var logs_res := ToolRegistry.execute_tool("get_debug_logs", {"max_lines": 25})
		if logs_res.has("logs"):
			parts.append("--- Recent Debug Logs ---\n```\n%s\n```" % logs_res["logs"])
	
	# 6. Attached Files (e.g. res://...)
	var path_regex := RegEx.new()
	if path_regex.compile("res://[^\\s,;\"'\\)]+") == OK:
		for m in path_regex.search_all(prompt_text):
			var file_path := m.get_string()
			if FileAccess.file_exists(file_path):
				var ext := file_path.get_extension().to_lower()
				if READABLE_FILE_EXTS.has(ext):
					var fa := FileAccess.open(file_path, FileAccess.READ)
					if fa:
						var content := fa.get_as_text()
						fa.close()
						if content.length() > 3000:
							content = content.substr(0, 3000) + "\n# ... (truncated)"
						parts.append("--- Attached File (%s) ---\n```\n%s\n```" % [file_path, content])
	
	if parts.is_empty():
		return ""
	return "\n\n[Active Editor Context]\n" + "\n\n".join(parts)


static func invalidate_file_cache() -> void:
	_cached_files_msec = -100000
	_cached_project_files.clear()


static func get_mention_matches(current_word: String, max_file_results: int = 10) -> Array[Dictionary]:
	var query := current_word.to_lower().strip_edges()
	var matches: Array[Dictionary] = []
	for item in CONTEXT_MENTIONS:
		if query == "@" or str(item["name"]).to_lower().begins_with(query):
			matches.append(item)
	
	var raw_q := query.substr(1) if query.begins_with("@") else query
	if raw_q == "" or "browse".begins_with(raw_q) or "file".begins_with(raw_q):
		matches.append(BROWSE_MENTION)
	
	if not raw_q.is_empty():
		var file_query := "" if ("file".begins_with(raw_q) or raw_q == "files") else raw_q
		if file_query.begins_with("file:"):
			file_query = file_query.substr(5)
		var file_matches := find_project_files(file_query, max_file_results)
		for f_item in file_matches:
			matches.append(f_item)
	
	return matches


static func find_project_files(query: String, max_results: int = 10) -> Array[Dictionary]:
	var q := query.to_lower().strip_edges()
	var files := _get_project_files()
	var scored: Array[Dictionary] = []
	for path in files:
		var score := _score_file_match(path, q)
		if score > 0:
			var fname := path.get_file()
			var parent_dir := path.get_base_dir()
			scored.append({
				"score": score,
				"item": {
					"name": path,
					"display": fname,
					"desc": parent_dir,
					"usage": path,
				}
			})
	
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: int = int(a["score"])
		var sb: int = int(b["score"])
		if sa != sb:
			return sa > sb
		return str(a["item"]["name"]) < str(b["item"]["name"])
	)
	
	var out: Array[Dictionary] = []
	for i in range(mini(scored.size(), max_results)):
		out.append(scored[i]["item"])
	return out


static func _score_file_match(path: String, lower_query: String) -> int:
	var lower_path := path.to_lower()
	var fname := path.get_file().to_lower()
	var ext := fname.get_extension()
	var ext_bonus := 15 if (ext == "gd" or ext == "tscn") else 0
	if lower_query.is_empty():
		return 100 + ext_bonus
	if fname == lower_query:
		return 1000 + ext_bonus
	if fname.begins_with(lower_query):
		return 700 + ext_bonus
	if fname.contains(lower_query):
		return 500 + ext_bonus
	var clean_rel := lower_path.trim_prefix("res://")
	if clean_rel.contains(lower_query):
		return 300 + ext_bonus
	if _is_subsequence(lower_query, fname):
		return 180 + ext_bonus
	if _is_subsequence(lower_query, clean_rel):
		return 100 + ext_bonus
	return 0


static func _is_subsequence(needle: String, haystack: String) -> bool:
	if needle.is_empty():
		return true
	if needle.length() > haystack.length():
		return false
	var ni := 0
	for hi in range(haystack.length()):
		if haystack.unicode_at(hi) == needle.unicode_at(ni):
			ni += 1
			if ni >= needle.length():
				return true
	return false


static func _get_project_files() -> Array[String]:
	var now_msec := Time.get_ticks_msec()
	if not _cached_project_files.is_empty() and (now_msec - _cached_files_msec) < FILE_CACHE_TTL_MSEC:
		return _cached_project_files
	var found: Array[String] = []
	_scan_dir_recursive("res://", found)
	found.sort()
	_cached_project_files = found
	_cached_files_msec = now_msec
	return found


static func _scan_dir_recursive(dir_path: String, out: Array[String]) -> void:
	if out.size() >= MAX_SCAN_FILES:
		return
	var da := DirAccess.open(dir_path)
	if not da:
		return
	da.list_dir_begin()
	var entry := da.get_next()
	while not entry.is_empty():
		if out.size() >= MAX_SCAN_FILES:
			break
		if not entry.begins_with("."):
			var full := dir_path.path_join(entry)
			if da.current_is_dir():
				_scan_dir_recursive(full, out)
			else:
				var lower_entry := entry.to_lower()
				if not lower_entry.ends_with(".uid") and not lower_entry.ends_with(".import"):
					var ext := lower_entry.get_extension()
					if READABLE_FILE_EXTS.has(ext):
						out.append(full)
		entry = da.get_next()
	da.list_dir_end()
