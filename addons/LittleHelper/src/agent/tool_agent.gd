@tool
extends RefCounted

## Provider schema adapters, safety classification, and multi-turn tool-loop message builders.

const SAFE_READ_TOOLS: Array[String] = [
	"get_selected_nodes",
	"get_scene_tree",
	"inspect_node",
	"select_node",
	"get_debug_logs",
	"get_class_info",
	"read_script",
	"get_documentation",
	"search_project",
]


static func requires_confirmation(tool_name: String, args: Dictionary) -> bool:
	if SAFE_READ_TOOLS.has(tool_name):
		return false
	if tool_name == "project_setting":
		return args.has("value") and args["value"] != null
	return true


static func is_high_risk_tool(tool_name: String) -> bool:
	return tool_name in ["execute_code", "remove_node", "write_script", "patch_script"]


static func format_tool_summary(tool_name: String, args: Dictionary) -> String:
	match tool_name:
		"read_script", "write_script", "patch_script", "open_scene", "instantiate_scene":
			var fp := str(args.get("file_path", args.get("scene_path", "")))
			return "%s (%s)" % [tool_name, fp] if not fp.is_empty() else tool_name
		"inspect_node", "select_node", "remove_node", "attach_script":
			var np := str(args.get("node_path", ""))
			return "%s (%s)" % [tool_name, np if not np.is_empty() else "."]
		"add_node":
			return "add_node (%s '%s')" % [str(args.get("type", "Node")), str(args.get("name", ""))]
		"set_node_property":
			return "set_node_property (%s.%s)" % [str(args.get("node_path", ".")), str(args.get("property", ""))]
		"reparent_node":
			return "reparent_node (%s -> %s)" % [str(args.get("node_path", "")), str(args.get("new_parent_path", "."))]
		"connect_signal":
			return "connect_signal (%s.%s)" % [str(args.get("source_node", ".")), str(args.get("signal_name", ""))]
		"get_class_info", "get_documentation":
			var cn := str(args.get("class_name", ""))
			var sym := str(args.get("symbol", ""))
			return "%s (%s)" % [tool_name, "%s.%s" % [cn, sym] if not sym.is_empty() else cn]
		"project_setting":
			return "project_setting (%s)" % str(args.get("setting", ""))
		"search_project":
			return "search_project (\"%s\")" % str(args.get("query", ""))
		"execute_code":
			var code := str(args.get("code", "")).strip_edges().replace("\n", " ")
			if code.length() > 60:
				code = code.substr(0, 57) + "..."
			return "execute_code: %s" % code
		_:
			return tool_name


static func normalize_tool_call_entry(raw_call: Dictionary, fallback_idx: int = 0) -> Dictionary:
	var cid := str(raw_call.get("id", "")).strip_edges()
	if cid.is_empty():
		cid = "call_%d" % (fallback_idx + 1)
	var name_str := str(raw_call.get("name", "")).strip_edges()
	var args_dict := parse_args_dict(raw_call.get("arguments", {}))
	var out := {
		"id": cid,
		"name": name_str,
		"arguments": args_dict,
	}
	if raw_call.has("thought_signature") and not str(raw_call["thought_signature"]).is_empty():
		out["thought_signature"] = str(raw_call["thought_signature"])
	return out


static func parse_args_dict(raw_args: Variant) -> Dictionary:
	if raw_args is Dictionary:
		return raw_args.duplicate(true)
	if raw_args is String:
		var s := str(raw_args).strip_edges()
		if s.is_empty():
			return {}
		var json := JSON.new()
		if json.parse(s) == OK and json.get_data() is Dictionary:
			return json.get_data()
	return {}


static func coerce_tool_args_for_execution(tool_name: String, args: Dictionary) -> Dictionary:
	var out := args.duplicate(true)
	# Gemini requires typed schema fields; coerce JSON-stringified 'value' if passed as string.
	if (tool_name == "set_node_property" or tool_name == "project_setting") and out.has("value") and out["value"] is String:
		var v_str := str(out["value"]).strip_edges()
		if v_str == "true":
			out["value"] = true
		elif v_str == "false":
			out["value"] = false
		elif v_str.begins_with("[") or v_str.begins_with("{") or v_str.is_valid_int() or v_str.is_valid_float():
			var json := JSON.new()
			if json.parse(v_str) == OK:
				out["value"] = json.get_data()
	return out


static func build_tools_payload(provider: int, raw_defs: Array[Dictionary]) -> Variant:
	match provider:
		1: # Anthropic
			var arr: Array[Dictionary] = []
			for d in raw_defs:
				arr.append({
					"name": str(d.get("name", "")),
					"description": str(d.get("description", "")),
					"input_schema": d.get("parameters", {"type": "object", "properties": {}, "required": []}),
				})
			return arr
		2: # Google Gemini
			var decls: Array[Dictionary] = []
			for d in raw_defs:
				var decl := {
					"name": str(d.get("name", "")),
					"description": str(d.get("description", "")),
				}
				var params: Dictionary = _sanitize_gemini_schema(d.get("parameters", {}))
				var props = params.get("properties", {})
				if props is Dictionary and not props.is_empty():
					decl["parameters"] = params
				decls.append(decl)
			return [{"functionDeclarations": decls}]
		_: # OpenAI (0), DeepSeek (3), Ollama (4), Custom (5)
			var arr: Array[Dictionary] = []
			for d in raw_defs:
				arr.append({
					"type": "function",
					"function": {
						"name": str(d.get("name", "")),
						"description": str(d.get("description", "")),
						"parameters": d.get("parameters", {"type": "object", "properties": {}, "required": []}),
					}
				})
			return arr


static func _sanitize_gemini_schema(schema: Dictionary) -> Dictionary:
	var out := schema.duplicate(true)
	if out.has("type"):
		out["type"] = str(out["type"]).to_upper()
	else:
		out["type"] = "OBJECT"
	if out.has("properties") and out["properties"] is Dictionary:
		var new_props := {}
		for k in out["properties"].keys():
			var prop_val = out["properties"][k]
			if prop_val is Dictionary:
				var p_copy: Dictionary = prop_val.duplicate(true)
				if p_copy.has("type"):
					p_copy["type"] = str(p_copy["type"]).to_upper()
				else:
					p_copy["type"] = "STRING"
				new_props[k] = p_copy
		out["properties"] = new_props
	return out


static func extract_tool_calls_from_json(data: Dictionary, provider: int) -> Array[Dictionary]:
	var calls: Array[Dictionary] = []
	match provider:
		0, 3, 5:
			var choices = data.get("choices", [])
			if choices is Array and not choices.is_empty() and choices[0] is Dictionary:
				var msg = choices[0].get("message", {})
				if msg is Dictionary and msg.get("tool_calls") is Array:
					for i in range(msg["tool_calls"].size()):
						var tc = msg["tool_calls"][i]
						if tc is Dictionary:
							var fn = tc.get("function", {})
							if fn is Dictionary and not str(fn.get("name", "")).is_empty():
								calls.append(normalize_tool_call_entry({
									"id": str(tc.get("id", "")),
									"name": str(fn.get("name", "")),
									"arguments": fn.get("arguments", {}),
								}, i))
		1:
			var blocks = data.get("content", [])
			if blocks is Array:
				for i in range(blocks.size()):
					var blk = blocks[i]
					if blk is Dictionary and str(blk.get("type", "")) == "tool_use":
						calls.append(normalize_tool_call_entry({
							"id": str(blk.get("id", "")),
							"name": str(blk.get("name", "")),
							"arguments": blk.get("input", {}),
						}, i))
		2:
			var cands = data.get("candidates", [])
			if cands is Array and not cands.is_empty() and cands[0] is Dictionary:
				var content = cands[0].get("content", {})
				if content is Dictionary and content.get("parts") is Array:
					for i in range(content["parts"].size()):
						var p = content["parts"][i]
						if p is Dictionary and p.get("functionCall") is Dictionary:
							var fc: Dictionary = p["functionCall"]
							calls.append(normalize_tool_call_entry({
								"id": "gem_call_%d" % (i + 1),
								"name": str(fc.get("name", "")),
								"arguments": fc.get("args", {}),
								"thought_signature": str(p.get("thoughtSignature", "")),
							}, i))
		4:
			var msg = data.get("message", null)
			if msg is Dictionary and msg.get("tool_calls") is Array:
				for i in range(msg["tool_calls"].size()):
					var tc = msg["tool_calls"][i]
					if tc is Dictionary:
						var fn = tc.get("function", {})
						if fn is Dictionary and not str(fn.get("name", "")).is_empty():
							calls.append(normalize_tool_call_entry({
								"id": str(tc.get("id", "")),
								"name": str(fn.get("name", "")),
								"arguments": fn.get("arguments", {}),
							}, i))
			elif data.has("choices"):
				return extract_tool_calls_from_json(data, 0)
	return calls


static func build_provider_messages(provider: int, url: String, sys_prompt: String, base_history: Array[Dictionary], agent_steps: Array[Dictionary]) -> Variant:
	match provider:
		1: # Anthropic (returns Array of messages; system is top-level)
			var msgs: Array = []
			for m in base_history:
				msgs.append({"role": str(m.get("role", "user")), "content": str(m.get("content", ""))})
			for step in agent_steps:
				var content_blocks: Array = []
				var ast_text := str(step.get("assistant_text", ""))
				if not ast_text.is_empty():
					content_blocks.append({"type": "text", "text": ast_text})
				for tc in step.get("tool_calls", []):
					content_blocks.append({
						"type": "tool_use",
						"id": str(tc.get("id", "")),
						"name": str(tc.get("name", "")),
						"input": tc.get("arguments", {}),
					})
				msgs.append({"role": "assistant", "content": content_blocks})
				var result_blocks: Array = []
				for res_entry in step.get("tool_results", []):
					result_blocks.append({
						"type": "tool_result",
						"tool_use_id": str(res_entry.get("id", "")),
						"content": JSON.stringify(res_entry.get("result", {})),
					})
				msgs.append({"role": "user", "content": result_blocks})
			return msgs
		2: # Google Gemini (returns contents Array)
			var contents: Array = []
			for m in base_history:
				var g_role := "model" if str(m.get("role", "user")) == "assistant" else "user"
				contents.append({"role": g_role, "parts": [{"text": str(m.get("content", ""))}]})
			for step in agent_steps:
				var model_parts: Array = []
				var ast_text := str(step.get("assistant_text", ""))
				if not ast_text.is_empty():
					model_parts.append({"text": ast_text})
				for tc in step.get("tool_calls", []):
					var fc_part: Dictionary = {
						"functionCall": {
							"name": str(tc.get("name", "")),
							"args": tc.get("arguments", {}),
						}
					}
					var tsig := str(tc.get("thought_signature", ""))
					if not tsig.is_empty():
						fc_part["thoughtSignature"] = tsig
					model_parts.append(fc_part)
				contents.append({"role": "model", "parts": model_parts})
				var resp_parts: Array = []
				for res_entry in step.get("tool_results", []):
					resp_parts.append({
						"functionResponse": {
							"name": str(res_entry.get("name", "")),
							"response": res_entry.get("result", {}),
						}
					})
				contents.append({"role": "user", "parts": resp_parts})
			return contents
		_: # OpenAI (0), DeepSeek (3), Ollama (4), Custom (5)
			var msgs: Array = []
			if not sys_prompt.is_empty():
				msgs.append({"role": "system", "content": sys_prompt})
			for m in base_history:
				msgs.append({"role": str(m.get("role", "user")), "content": str(m.get("content", ""))})
			var is_ollama_native := (provider == 4 and url.ends_with("/api/chat"))
			for step in agent_steps:
				var ast_msg: Dictionary = {
					"role": "assistant",
					"content": str(step.get("assistant_text", "")),
				}
				var ast_think := str(step.get("assistant_thinking", ""))
				if provider == 3 and not ast_think.is_empty():
					ast_msg["reasoning_content"] = ast_think
				var wire_calls: Array = []
				for tc in step.get("tool_calls", []):
					if is_ollama_native:
						wire_calls.append({
							"function": {
								"name": str(tc.get("name", "")),
								"arguments": tc.get("arguments", {}),
							}
						})
					else:
						wire_calls.append({
							"id": str(tc.get("id", "")),
							"type": "function",
							"function": {
								"name": str(tc.get("name", "")),
								"arguments": JSON.stringify(tc.get("arguments", {})),
							}
						})
				ast_msg["tool_calls"] = wire_calls
				msgs.append(ast_msg)
				for res_entry in step.get("tool_results", []):
					if is_ollama_native:
						msgs.append({
							"role": "tool",
							"tool_name": str(res_entry.get("name", "")),
							"content": JSON.stringify(res_entry.get("result", {})),
						})
					else:
						msgs.append({
							"role": "tool",
							"tool_call_id": str(res_entry.get("id", "")),
							"content": JSON.stringify(res_entry.get("result", {})),
						})
			return msgs
