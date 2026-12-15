@tool
extends RefCounted

## Manages multi-thread chat history persistence under user://little_helper/threads/
## with 20-thread cap, 60 saved messages/thread, and an 8-message API context window.

const DEFAULT_BASE_DIR := "user://little_helper"
const INDEX_FILENAME := "threads.json"
const THREADS_SUBDIR := "threads"
const LEGACY_HISTORY_PATH := "user://little_helper_chat_history.json"
const DEFAULT_TITLE := "New Chat"

const MAX_THREADS := 20
const MAX_SAVED_MESSAGES := 60
const MAX_API_CONTEXT_MESSAGES := 8

var _base_dir: String = DEFAULT_BASE_DIR
var _legacy_path: String = LEGACY_HISTORY_PATH
var _initialized: bool = false
var _active_id: String = ""
var _threads: Array[Dictionary] = []
var _id_counter: int = 0


func _init(base_dir: String = DEFAULT_BASE_DIR, legacy_path: String = LEGACY_HISTORY_PATH) -> void:
	_base_dir = base_dir
	_legacy_path = legacy_path


func ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_ensure_dirs()

	var index_path := _index_path()
	if FileAccess.file_exists(index_path):
		_load_index()
	elif not _legacy_path.is_empty() and FileAccess.file_exists(_legacy_path):
		_migrate_legacy_history()

	if _threads.is_empty():
		_create_thread_internal(DEFAULT_TITLE, [], true)
	elif _find_thread_idx(_active_id) == -1:
		_active_id = str(_threads[0].get("id", ""))
		_save_index()


func list_threads() -> Array[Dictionary]:
	ensure_initialized()
	var sorted := _threads.duplicate(true)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("updated_at", 0)) > int(b.get("updated_at", 0))
	)
	return sorted


func get_active_thread_id() -> String:
	ensure_initialized()
	return _active_id


func get_active_thread_title() -> String:
	ensure_initialized()
	var idx := _find_thread_idx(_active_id)
	if idx == -1:
		return DEFAULT_TITLE
	return str(_threads[idx].get("title", DEFAULT_TITLE))


func load_active_history() -> Array[Dictionary]:
	ensure_initialized()
	return _read_thread_messages(_active_id)


func save_active_history(history: Array[Dictionary]) -> void:
	ensure_initialized()
	var capped := history
	if capped.size() > MAX_SAVED_MESSAGES:
		capped = capped.slice(capped.size() - MAX_SAVED_MESSAGES)

	var idx := _find_thread_idx(_active_id)
	if idx == -1:
		_create_thread_internal(DEFAULT_TITLE, capped, true)
		return

	var meta := _threads[idx]
	if str(meta.get("title", DEFAULT_TITLE)) == DEFAULT_TITLE and not capped.is_empty():
		var auto_title := _derive_title_from_messages(capped)
		if not auto_title.is_empty():
			meta["title"] = auto_title
	meta["updated_at"] = int(Time.get_unix_time_from_system())
	meta["message_count"] = capped.size()
	_write_thread_messages(_active_id, capped)
	_save_index()


func create_thread(title: String = DEFAULT_TITLE) -> String:
	ensure_initialized()
	var clean_title := title.strip_edges()
	if clean_title.is_empty():
		clean_title = DEFAULT_TITLE
	return _create_thread_internal(clean_title, [], true)


func switch_thread(thread_id: String) -> Array[Dictionary]:
	ensure_initialized()
	if _find_thread_idx(thread_id) == -1:
		return load_active_history()
	_active_id = thread_id
	_save_index()
	return _read_thread_messages(_active_id)


func rename_thread(thread_id: String, new_title: String) -> bool:
	ensure_initialized()
	var idx := _find_thread_idx(thread_id)
	var clean := new_title.strip_edges()
	if idx == -1 or clean.is_empty():
		return false
	if clean.length() > 48:
		clean = clean.substr(0, 48).strip_edges()
	_threads[idx]["title"] = clean
	_save_index()
	return true


func delete_thread(thread_id: String) -> Array[Dictionary]:
	ensure_initialized()
	var idx := _find_thread_idx(thread_id)
	if idx == -1:
		return load_active_history()
	_threads.remove_at(idx)
	_delete_thread_file(thread_id)

	if _threads.is_empty():
		_create_thread_internal(DEFAULT_TITLE, [], true)
		return []

	if _active_id == thread_id:
		var sorted := list_threads()
		_active_id = str(sorted[0].get("id", ""))
	_save_index()
	return _read_thread_messages(_active_id)


func clear_active_thread() -> void:
	ensure_initialized()
	var idx := _find_thread_idx(_active_id)
	if idx != -1:
		_threads[idx]["title"] = DEFAULT_TITLE
		_threads[idx]["message_count"] = 0
		_threads[idx]["updated_at"] = int(Time.get_unix_time_from_system())
	_write_thread_messages(_active_id, [])
	_save_index()


func clear_all_threads() -> void:
	ensure_initialized()
	for t in _threads:
		_delete_thread_file(str(t.get("id", "")))
	_threads.clear()
	_active_id = ""
	_create_thread_internal(DEFAULT_TITLE, [], true)


static func get_api_history(history: Array[Dictionary], window_size: int = MAX_API_CONTEXT_MESSAGES) -> Array[Dictionary]:
	var cap := clampi(window_size, 2, MAX_SAVED_MESSAGES)
	if history.size() <= cap:
		return history
	return history.slice(history.size() - cap)


static func get_context_stats(history: Array[Dictionary], window_size: int = MAX_API_CONTEXT_MESSAGES) -> Dictionary:
	var cap := clampi(window_size, 2, MAX_SAVED_MESSAGES)
	var api_slice := get_api_history(history, cap)
	var api_chars := 0
	for msg in api_slice:
		api_chars += str(msg.get("content", "")).length()
	return {
		"messages": history.size(),
		"max_messages": MAX_SAVED_MESSAGES,
		"api_messages": api_slice.size(),
		"api_max": cap,
		"chars": api_chars,
		"est_tokens": int(ceili(float(api_chars) / 4.0))
	}


func _ensure_dirs() -> void:
	for p in [_base_dir, _threads_dir()]:
		var abs_p := ProjectSettings.globalize_path(p)
		if not DirAccess.dir_exists_absolute(abs_p):
			DirAccess.make_dir_recursive_absolute(abs_p)


func _index_path() -> String:
	return _base_dir.path_join(INDEX_FILENAME)


func _threads_dir() -> String:
	return _base_dir.path_join(THREADS_SUBDIR)


func _thread_file_path(thread_id: String) -> String:
	return _threads_dir().path_join("%s.json" % thread_id)


func _find_thread_idx(thread_id: String) -> int:
	for i in range(_threads.size()):
		if str(_threads[i].get("id", "")) == thread_id:
			return i
	return -1


func _create_thread_internal(title: String, messages: Array[Dictionary], make_active: bool) -> String:
	_id_counter += 1
	var tid := "t_%d_%d" % [int(Time.get_unix_time_from_system()), _id_counter]
	var now := int(Time.get_unix_time_from_system())
	_threads.append({
		"id": tid,
		"title": title,
		"updated_at": now,
		"message_count": messages.size(),
	})
	if make_active:
		_active_id = tid
	_prune_excess_threads()
	_write_thread_messages(tid, messages)
	_save_index()
	return tid


func _prune_excess_threads() -> void:
	while _threads.size() > MAX_THREADS:
		var oldest_idx := -1
		var oldest_ts := 999999999999
		for i in range(_threads.size()):
			if str(_threads[i].get("id", "")) == _active_id:
				continue
			var ts := int(_threads[i].get("updated_at", 0))
			if oldest_idx == -1 or ts < oldest_ts:
				oldest_ts = ts
				oldest_idx = i
		if oldest_idx == -1:
			break
		var victim_id := str(_threads[oldest_idx].get("id", ""))
		_threads.remove_at(oldest_idx)
		_delete_thread_file(victim_id)


func _migrate_legacy_history() -> void:
	var legacy_msgs := _parse_messages_file(_legacy_path)
	var title := _derive_title_from_messages(legacy_msgs)
	if title.is_empty():
		title = DEFAULT_TITLE
	if legacy_msgs.size() > MAX_SAVED_MESSAGES:
		legacy_msgs = legacy_msgs.slice(legacy_msgs.size() - MAX_SAVED_MESSAGES)
	_create_thread_internal(title, legacy_msgs, true)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_legacy_path))


func _derive_title_from_messages(messages: Array[Dictionary]) -> String:
	for m in messages:
		if str(m.get("role", "")) == "user":
			var raw := str(m.get("content", ""))
			var ctx_pos := raw.find("\n\n[Active Editor Context]")
			if ctx_pos != -1:
				raw = raw.substr(0, ctx_pos)
			raw = raw.replace("\r\n", " ").replace("\n", " ").strip_edges()
			if raw.is_empty():
				continue
			if raw.length() > 36:
				return raw.substr(0, 33).strip_edges() + "..."
			return raw
	return ""


func _load_index() -> void:
	_threads.clear()
	_active_id = ""
	var fa := FileAccess.open(_index_path(), FileAccess.READ)
	if not fa:
		return
	var text := fa.get_as_text()
	fa.close()
	var json := JSON.new()
	if json.parse(text) == OK and json.get_data() is Dictionary:
		var data: Dictionary = json.get_data()
		_active_id = str(data.get("active_id", ""))
		var arr = data.get("threads", [])
		if arr is Array:
			for item in arr:
				if item is Dictionary and item.has("id"):
					_threads.append({
						"id": str(item.get("id", "")),
						"title": str(item.get("title", DEFAULT_TITLE)),
						"updated_at": int(item.get("updated_at", 0)),
						"message_count": int(item.get("message_count", 0)),
					})


func _save_index() -> void:
	_ensure_dirs()
	var fa := FileAccess.open(_index_path(), FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify({
			"active_id": _active_id,
			"threads": _threads,
		}, "  "))
		fa.close()


func _read_thread_messages(thread_id: String) -> Array[Dictionary]:
	if thread_id.is_empty():
		return []
	return _parse_messages_file(_thread_file_path(thread_id))


func _parse_messages_file(path: String) -> Array[Dictionary]:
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


func _write_thread_messages(thread_id: String, messages: Array[Dictionary]) -> void:
	if thread_id.is_empty():
		return
	_ensure_dirs()
	var fa := FileAccess.open(_thread_file_path(thread_id), FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify(messages, "  "))
		fa.close()


func _delete_thread_file(thread_id: String) -> void:
	if thread_id.is_empty():
		return
	var p := _thread_file_path(thread_id)
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
