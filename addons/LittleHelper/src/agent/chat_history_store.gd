@tool
extends RefCounted

## Persistent chat history storage and context-size stats for LittleHelperLLMClient.

const DEFAULT_HISTORY_PATH := "user://little_helper_chat_history.json"


static func load_history(path: String = DEFAULT_HISTORY_PATH) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not FileAccess.file_exists(path):
		return out
	var fa := FileAccess.open(path, FileAccess.READ)
	if not fa:
		return out
	var text := fa.get_as_text()
	fa.close()
	var json := JSON.new()
	if json.parse(text) == OK and json.get_data() is Array:
		for item in json.get_data():
			if item is Dictionary and item.has("role") and item.has("content"):
				var entry := {
					"role": str(item["role"]),
					"content": str(item["content"]),
					"timestamp": int(item.get("timestamp", 0)),
				}
				var saved_think := str(item.get("thinking", "")).strip_edges()
				if not saved_think.is_empty():
					entry["thinking"] = saved_think
				if item.get("tool_summaries", null) is Array:
					entry["tool_summaries"] = item["tool_summaries"]
				out.append(entry)
	return out


static func save_history(history: Array[Dictionary], path: String = DEFAULT_HISTORY_PATH) -> void:
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify(history, "  "))
		fa.close()


static func clear_history_file(path: String = DEFAULT_HISTORY_PATH) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


static func build_api_messages(history: Array[Dictionary], system_prompt: String = "") -> Array:
	var msgs := []
	if not system_prompt.is_empty():
		msgs.append({"role": "system", "content": system_prompt})
	for m in history:
		msgs.append({"role": str(m.get("role", "user")), "content": str(m.get("content", ""))})
	return msgs


static func get_context_stats(history: Array[Dictionary]) -> Dictionary:
	var total_chars := 0
	for msg in history:
		total_chars += str(msg.get("content", "")).length()
	return {
		"messages": history.size(),
		"max_messages": 10,
		"chars": total_chars,
		"est_tokens": int(ceili(float(total_chars) / 4.0))
	}
