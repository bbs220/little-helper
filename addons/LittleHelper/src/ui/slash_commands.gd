@tool
extends RefCounted

## Slash command router, autocomplete definitions, and prompt @context collector.

const ToolRegistry = preload("res://addons/LittleHelper/src/core/tool_registry.gd")
const Utils = preload("res://addons/LittleHelper/src/tools/tool_utils.gd")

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
				if ["gd", "tscn", "tres", "json", "cfg", "txt", "md", "csv"].has(ext):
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
