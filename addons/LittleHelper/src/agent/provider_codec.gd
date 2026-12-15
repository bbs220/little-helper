@tool
extends RefCounted

## Provider configuration, request thinking payloads, and non-streaming response/usage codecs.

const StreamParser = preload("res://addons/LittleHelper/src/agent/stream_parser.gd")
const SettingsStore = preload("res://addons/LittleHelper/src/core/settings_store.gd")


static func load_settings(path: String = "") -> Dictionary:
	var resolved_path := path if not path.is_empty() else SettingsStore.ensure_settings_path()
	var cfg := ConfigFile.new()
	var err := cfg.load(resolved_path)
	if err == OK:
		return {
			"provider": int(cfg.get_value("llm", "provider", 0)),
			"model": str(cfg.get_value("llm", "model", "gpt-4o")),
			"api_key": str(cfg.get_value("llm", "api_key", "")),
			"endpoint": str(cfg.get_value("llm", "endpoint", "")),
			"temperature": float(cfg.get_value("llm", "temperature", 0.7)),
			"thinking_level": int(cfg.get_value("llm", "thinking_level", 0)),
			"context_window": clampi(int(cfg.get_value("llm", "context_window", 8)), 2, 60),
			"custom_instructions": str(cfg.get_value("llm", "custom_instructions", "")),
			"enable_tools": bool(cfg.get_value("llm", "enable_tools", true))
		}
	return {
		"provider": 0,
		"model": "gpt-4o",
		"api_key": "",
		"endpoint": "https://api.openai.com/v1/chat/completions",
		"temperature": 0.7,
		"thinking_level": 0,
		"context_window": 8,
		"custom_instructions": "",
		"enable_tools": true
	}


static func get_provider_name(provider: int) -> String:
	match provider:
		0: return "OpenAI"
		1: return "Anthropic Claude"
		2: return "Google Gemini"
		3: return "DeepSeek"
		4: return "Ollama"
		_: return "Custom Provider"


static func build_system_prompt(settings: Dictionary, tools_enabled: bool = false) -> String:
	var ver := Engine.get_version_info().get("string", "4.x")
	var active_scene_info := ""
	if Engine.is_editor_hint() and EditorInterface != null:
		if EditorInterface.has_method("get_edited_scene_root"):
			var root := EditorInterface.get_edited_scene_root()
			if is_instance_valid(root):
				active_scene_info = "\nActive scene: '%s' (%s) at %s." % [
					root.name,
					root.get_class(),
					root.scene_file_path if root.scene_file_path else "unsaved"
				]

	var base_prompt := "You are LittleHelper, an AI pair programmer embedded directly in the Godot 4 editor dock.\nEngine: Godot %s.%s\nProvide helpful, accurate, and idiomatic GDScript 2.0 advice. Format code blocks using ```gdscript.\nAlways write strictly typed GDScript 2.0 (explicit variable types `var x: Type`, typed parameters, and explicit return types `-> ReturnType`, avoiding untyped Variant inference)." % [ver, active_scene_info]
	if tools_enabled:
		base_prompt += "\nYou have direct Godot editor tools (inspect scene tree/nodes/scripts/logs, query ClassDB, edit scenes with UndoRedo, patch/write scripts). Before writing or patching code or using unfamiliar/version-sensitive Godot 4 APIs, call `get_documentation` / `get_class_info` and `read_script` / `get_scene_tree` / `inspect_node` first instead of guessing."

	var custom_inst: String = str(settings.get("custom_instructions", "")).strip_edges()
	if not custom_inst.is_empty():
		base_prompt += "\n\nUser Custom Instructions / Persona:\n" + custom_inst
	return base_prompt


static func apply_thinking_config(body_dict: Dictionary, provider: int, model: String, thinking_level: int, url: String) -> void:
	if thinking_level <= 0:
		return
	var lower_model := model.to_lower()
	match provider:
		0: # OpenAI reasoning models (o1, o3, o4, gpt-5)
			if lower_model.begins_with("o1") or lower_model.begins_with("o3") or lower_model.begins_with("o4") or lower_model.begins_with("gpt-5"):
				var effort := "low"
				match thinking_level:
					1: effort = "minimal" if lower_model.begins_with("gpt-5") else "low"
					2: effort = "low"
					3: effort = "medium"
					4: effort = "high"
				body_dict["reasoning_effort"] = effort
				if not lower_model.begins_with("gpt-5"):
					body_dict.erase("temperature")
		1: # Anthropic Claude extended thinking
			if thinking_level == 1:
				body_dict["thinking"] = {"type": "disabled"}
			else:
				var budget := 1024
				match thinking_level:
					2: budget = 1024
					3: budget = 4096
					4: budget = 8192
				body_dict["thinking"] = {"type": "enabled", "budget_tokens": budget}
				body_dict["max_tokens"] = maxi(int(body_dict.get("max_tokens", 2048)), budget + 2048)
				body_dict["temperature"] = 1.0
		2: # Google Gemini
			if not body_dict.has("generationConfig") or not body_dict["generationConfig"] is Dictionary:
				body_dict["generationConfig"] = {}
			var gen_cfg: Dictionary = body_dict["generationConfig"]
			if lower_model.contains("gemini-3"):
				var level_str := "low"
				match thinking_level:
					1: level_str = "minimal"
					2: level_str = "low"
					3: level_str = "medium"
					4: level_str = "high"
				gen_cfg["thinkingConfig"] = {"thinkingLevel": level_str, "includeThoughts": thinking_level >= 2}
			else:
				var budget := 0
				match thinking_level:
					1: budget = 0
					2: budget = 1024
					3: budget = 4096
					4: budget = 8192
				var tc := {"thinkingBudget": budget}
				if thinking_level >= 2:
					tc["includeThoughts"] = true
				gen_cfg["thinkingConfig"] = tc
		4: # Ollama native /api/chat
			if url.ends_with("/api/chat"):
				body_dict["think"] = (thinking_level >= 2)


static func extract_reply_parts(data: Dictionary, provider: int) -> Dictionary:
	var out_text := ""
	var out_think := ""
	match provider:
		0, 3, 5: # OpenAI, DeepSeek, Custom
			if data.has("choices") and data["choices"] is Array and not data["choices"].is_empty():
				var choice = data["choices"][0]
				if choice is Dictionary and choice.has("message") and choice["message"] is Dictionary:
					return _split_openai_message(choice["message"])
		1: # Anthropic
			if data.has("content") and data["content"] is Array:
				for block in data["content"]:
					if block is Dictionary:
						var b_type := str(block.get("type", ""))
						if b_type == "thinking":
							out_think += str(block.get("thinking", ""))
						elif b_type == "text":
							out_text += str(block.get("text", ""))
				return {"text": out_text, "thinking": out_think}
		2: # Gemini
			if data.has("candidates") and data["candidates"] is Array and not data["candidates"].is_empty():
				var candidate = data["candidates"][0]
				if candidate is Dictionary and candidate.has("content"):
					var c_content = candidate["content"]
					if c_content is Dictionary and c_content.has("parts") and c_content["parts"] is Array:
						for p in c_content["parts"]:
							if p is Dictionary and p.has("text"):
								if bool(p.get("thought", false)):
									out_think += str(p["text"])
								else:
									out_text += str(p["text"])
						return {"text": out_text, "thinking": out_think}
		4: # Ollama
			if data.has("message") and data["message"] is Dictionary:
				var msg: Dictionary = data["message"]
				out_think = str(msg.get("thinking", ""))
				var split := StreamParser.split_think_tags(str(msg.get("content", "")))
				out_text = str(split["text"])
				if not str(split["thinking"]).is_empty():
					out_think = (out_think + "\n" + str(split["thinking"])).strip_edges() if not out_think.is_empty() else str(split["thinking"])
				return {"text": out_text, "thinking": out_think}
			elif data.has("choices") and data["choices"] is Array and not data["choices"].is_empty():
				var choice = data["choices"][0]
				if choice is Dictionary and choice.has("message") and choice["message"] is Dictionary:
					return _split_openai_message(choice["message"])

	if data.has("text"):
		return StreamParser.split_think_tags(str(data["text"]))
	if data.has("response"):
		return StreamParser.split_think_tags(str(data["response"]))
	return {"text": "", "thinking": ""}


static func _split_openai_message(msg: Dictionary) -> Dictionary:
	var out_think := str(msg.get("reasoning_content", msg.get("reasoning", "")))
	var split := StreamParser.split_think_tags(str(msg.get("content", "")))
	var out_text := str(split["text"])
	if not str(split["thinking"]).is_empty():
		out_think = (out_think + "\n" + str(split["thinking"])).strip_edges() if not out_think.is_empty() else str(split["thinking"])
	return {"text": out_text, "thinking": out_think}


static func extract_error_detail(body_text: String) -> String:
	var json := JSON.new()
	if json.parse(body_text) == OK and json.get_data() is Dictionary:
		var d: Dictionary = json.get_data()
		if d.has("error"):
			var err = d["error"]
			if err is Dictionary and err.has("message"):
				return str(err["message"])
			return str(err)
		elif d.has("detail"):
			return str(d["detail"])
	return body_text.substr(0, 160)


static func extract_usage(data: Dictionary, provider: int) -> Dictionary:
	var prompt_tok := 0
	var comp_tok := 0
	var total_tok := 0

	match provider:
		0, 3, 5: # OpenAI, DeepSeek, Custom OpenAI-compatible
			var usage = data.get("usage", {})
			if usage is Dictionary:
				prompt_tok = int(usage.get("prompt_tokens", 0))
				comp_tok = int(usage.get("completion_tokens", 0))
				total_tok = int(usage.get("total_tokens", prompt_tok + comp_tok))
		1: # Anthropic Claude
			var usage = data.get("usage", {})
			if usage is Dictionary:
				prompt_tok = int(usage.get("input_tokens", 0))
				comp_tok = int(usage.get("output_tokens", 0))
				total_tok = prompt_tok + comp_tok
		2: # Google Gemini
			var meta = data.get("usageMetadata", {})
			if meta is Dictionary:
				prompt_tok = int(meta.get("promptTokenCount", 0))
				comp_tok = int(meta.get("candidatesTokenCount", 0))
				total_tok = int(meta.get("totalTokenCount", prompt_tok + comp_tok))
		4: # Ollama
			if data.has("prompt_eval_count") or data.has("eval_count"):
				prompt_tok = int(data.get("prompt_eval_count", 0))
				comp_tok = int(data.get("eval_count", 0))
				total_tok = prompt_tok + comp_tok
			else:
				var usage = data.get("usage", {})
				if usage is Dictionary:
					prompt_tok = int(usage.get("prompt_tokens", 0))
					comp_tok = int(usage.get("completion_tokens", 0))
					total_tok = int(usage.get("total_tokens", prompt_tok + comp_tok))

	if total_tok == 0 and (prompt_tok > 0 or comp_tok > 0):
		total_tok = prompt_tok + comp_tok

	return {
		"prompt_tokens": prompt_tok,
		"completion_tokens": comp_tok,
		"total_tokens": total_tok
	}
