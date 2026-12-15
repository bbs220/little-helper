@tool
class_name LittleHelperLLMClient
extends Node

signal response_received(text: String)
signal stream_chunk(delta_text: String, full_text: String)
signal thinking_chunk(delta_thinking: String, full_thinking: String)
signal tool_call_started(call_id: String, tool_name: String, summary: String, iteration: int)
signal tool_call_finished(call_id: String, tool_name: String, summary: String, result: Dictionary, status: String)
signal tool_confirmation_requested(call_id: String, tool_name: String, args: Dictionary, summary: String, is_high_risk: bool)
signal request_failed(error_message: String)
signal status_changed(is_busy: bool, message: String)
signal usage_updated(last_usage: Dictionary, session_usage: Dictionary)
signal thread_changed(thread_id: String, title: String)

const ChatHistoryStore = preload("res://addons/LittleHelper/src/agent/chat_history_store.gd")
const ProviderCodec = preload("res://addons/LittleHelper/src/agent/provider_codec.gd")
const StreamTransport = preload("res://addons/LittleHelper/src/agent/stream_transport.gd")
const ToolAgent = preload("res://addons/LittleHelper/src/agent/tool_agent.gd")
const ToolRegistry = preload("res://addons/LittleHelper/src/core/tool_registry.gd")
const TurnCheckpoints = preload("res://addons/LittleHelper/src/agent/turn_checkpoints.gd")
const MAX_TOOL_ITERATIONS := 8

var _transport = null
var _history_store = ChatHistoryStore.new()
var _history: Array[Dictionary] = [] # Array of {"role": "user"|"assistant", "content": "..."}
var _current_provider: int = 0
var _cancelled: bool = false
var _last_usage: Dictionary = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
var _session_usage: Dictionary = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "requests": 0}
var _last_thinking: String = ""
var _last_tool_summaries: Array[String] = []
var _turn_checkpoints = TurnCheckpoints.new()
var _last_checkpoint_id: int = -1
var _context_window: int = ChatHistoryStore.MAX_API_CONTEXT_MESSAGES
var _agent_active: bool = false
var _agent_settings: Dictionary = {}
var _agent_sys_prompt: String = ""
var _agent_steps: Array[Dictionary] = []
var _agent_iteration: int = 0
var _agent_tools_enabled: bool = true
var _agent_auto_approve: bool = false
var _default_auto_approve: bool = false
var _agent_accumulated_usage: Dictionary = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
var _agent_accumulated_thinking: String = ""
var _agent_tool_summaries: Array[String] = []
var _pending_step_assistant_text: String = ""
var _pending_step_assistant_thinking: String = ""
var _pending_tool_queue: Array[Dictionary] = []
var _pending_tool_results: Array[Dictionary] = []
var _awaiting_confirmation: bool = false


func _init() -> void:
	name = "LittleHelperLLMClient"


func _ready() -> void:
	set_process(false)
	_ensure_transport()
	load_history()


func _ensure_transport() -> void:
	if _transport != null:
		return
	_transport = StreamTransport.new()
	_transport.thinking_delta.connect(func(d: String, full: String): thinking_chunk.emit(d, full))
	_transport.text_delta.connect(func(d: String, full: String): stream_chunk.emit(d, full))
	_transport.http_error.connect(_on_transport_http_error)
	_transport.raw_json_received.connect(_on_transport_raw_json)
	_transport.stream_completed.connect(_on_transport_stream_completed)
	_transport.transport_failed.connect(_on_transport_failed)


func _process(delta: float) -> void:
	if not _transport or not _transport.is_streaming:
		set_process(false)
		return
	if _cancelled:
		_transport.cleanup()
		set_process(false)
		_cancelled = false
		return
	_transport.poll(delta)
	if not _transport.is_streaming:
		set_process(false)


func get_history() -> Array[Dictionary]:
	return _history


func load_history() -> Array[Dictionary]:
	_history = _history_store.load_active_history()
	thread_changed.emit(_history_store.get_active_thread_id(), _history_store.get_active_thread_title())
	return _history


func save_history() -> void:
	_history_store.save_active_history(_history)
	thread_changed.emit(_history_store.get_active_thread_id(), _history_store.get_active_thread_title())


func clear_history() -> void:
	_history.clear()
	_last_thinking = ""
	_last_tool_summaries.clear()
	_history_store.clear_active_thread()
	thread_changed.emit(_history_store.get_active_thread_id(), _history_store.get_active_thread_title())


func clear_all_threads() -> void:
	_history.clear()
	_last_thinking = ""
	_last_tool_summaries.clear()
	_last_checkpoint_id = -1
	_history_store.clear_all_threads()
	thread_changed.emit(_history_store.get_active_thread_id(), _history_store.get_active_thread_title())


func list_threads() -> Array[Dictionary]:
	return _history_store.list_threads()


func get_active_thread_id() -> String:
	return _history_store.get_active_thread_id()


func get_active_thread_title() -> String:
	return _history_store.get_active_thread_title()


func create_thread(title: String = "New Chat") -> String:
	var tid: String = _history_store.create_thread(title)
	_history = _history_store.load_active_history()
	_last_thinking = ""
	_last_tool_summaries.clear()
	_last_checkpoint_id = -1
	thread_changed.emit(tid, _history_store.get_active_thread_title())
	return tid


func switch_thread(thread_id: String) -> Array[Dictionary]:
	_history = _history_store.switch_thread(thread_id)
	_last_thinking = ""
	_last_tool_summaries.clear()
	_last_checkpoint_id = -1
	thread_changed.emit(_history_store.get_active_thread_id(), _history_store.get_active_thread_title())
	return _history


func rename_thread(thread_id: String, new_title: String) -> bool:
	var ok: bool = _history_store.rename_thread(thread_id, new_title)
	if ok:
		thread_changed.emit(_history_store.get_active_thread_id(), _history_store.get_active_thread_title())
	return ok


func delete_thread(thread_id: String) -> Array[Dictionary]:
	_history = _history_store.delete_thread(thread_id)
	_last_thinking = ""
	_last_tool_summaries.clear()
	_last_checkpoint_id = -1
	thread_changed.emit(_history_store.get_active_thread_id(), _history_store.get_active_thread_title())
	return _history


func get_history_count() -> int:
	return _history.size()


func truncate_history(new_size: int) -> void:
	var target_size := clampi(new_size, 0, _history.size())
	if target_size == 0:
		clear_history()
		return
	if target_size < _history.size():
		_history = _history.slice(0, target_size)
		save_history()


func send_chat(user_prompt: String) -> void:
	_ensure_transport()
	var settings := ProviderCodec.load_settings()
	var provider: int = int(settings.get("provider", 0))
	_current_provider = provider
	var api_key: String = str(settings.get("api_key", "")).strip_edges()

	# Validate API key (Ollama does not require an API key)
	if provider != 4 and api_key.is_empty():
		var p_name := ProviderCodec.get_provider_name(provider)
		request_failed.emit("No API key configured for %s. Click the Settings gear icon to set your API key." % p_name)
		return

	_cancelled = false
	_last_thinking = ""
	_last_tool_summaries.clear()
	_last_checkpoint_id = -1
	_turn_checkpoints.begin_turn()
	_reset_agent_state()
	_agent_active = true
	_agent_settings = settings.duplicate(true)
	_agent_tools_enabled = bool(settings.get("enable_tools", true))
	_agent_auto_approve = _default_auto_approve
	status_changed.emit(true, "Thinking...")

	_history.append({
		"role": "user",
		"content": user_prompt,
		"timestamp": int(Time.get_unix_time_from_system()),
	})
	if _history.size() > ChatHistoryStore.MAX_SAVED_MESSAGES:
		_history = _history.slice(_history.size() - ChatHistoryStore.MAX_SAVED_MESSAGES)
	save_history()

	_agent_sys_prompt = ProviderCodec.build_system_prompt(_agent_settings, _agent_tools_enabled)
	_dispatch_agent_iteration()


func _dispatch_agent_iteration() -> void:
	if not _agent_active or _cancelled:
		return
	var provider: int = int(_agent_settings.get("provider", 0))
	var model: String = str(_agent_settings.get("model", "gpt-4o"))
	var api_key: String = str(_agent_settings.get("api_key", "")).strip_edges()
	var endpoint: String = str(_agent_settings.get("endpoint", "")).strip_edges()
	var temperature: float = float(_agent_settings.get("temperature", 0.7))
	var thinking_level: int = int(_agent_settings.get("thinking_level", 0))
	_context_window = clampi(int(_agent_settings.get("context_window", ChatHistoryStore.MAX_API_CONTEXT_MESSAGES)), 2, ChatHistoryStore.MAX_SAVED_MESSAGES)
	var api_history: Array[Dictionary] = ChatHistoryStore.get_api_history(_history, _context_window)

	var headers: PackedStringArray = []
	var body_dict: Dictionary = {}
	var url: String = endpoint

	match provider:
		0, 3, 5: # OpenAI, DeepSeek, Custom / Compatible
			headers.append("Content-Type: application/json")
			if not api_key.is_empty():
				headers.append("Authorization: Bearer " + api_key)
			if url.is_empty():
				url = "https://api.openai.com/v1/chat/completions" if provider == 0 else "https://api.deepseek.com/v1/chat/completions"
			body_dict = {
				"model": model,
				"messages": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, api_history, _agent_steps),
				"temperature": temperature,
				"stream": true
			}
			if provider == 0 or provider == 3:
				body_dict["stream_options"] = {"include_usage": true}

		1: # Anthropic (Claude)
			headers.append("Content-Type: application/json")
			headers.append("x-api-key: " + api_key)
			headers.append("anthropic-version: 2023-06-01")
			if url.is_empty():
				url = "https://api.anthropic.com/v1/messages"
			body_dict = {
				"model": model,
				"system": _agent_sys_prompt,
				"messages": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, api_history, _agent_steps),
				"max_tokens": 2048,
				"temperature": temperature,
				"stream": true
			}

		2: # Google Gemini
			headers.append("Content-Type: application/json")
			var clean_model := model.trim_prefix("models/").strip_edges()
			if clean_model.is_empty():
				clean_model = "gemini-flash-lite-latest"
			if url.is_empty() or (not url.contains(":generateContent") and not url.contains(":streamGenerateContent")):
				url = "https://generativelanguage.googleapis.com/v1beta/models/%s:streamGenerateContent?alt=sse&key=%s" % [clean_model, api_key]
			else:
				if url.contains(":generateContent"):
					url = url.replace(":generateContent", ":streamGenerateContent")
				if url.contains(":streamGenerateContent") and not url.contains("alt=sse"):
					url += ("&alt=sse" if url.contains("?") else "?alt=sse")
				if not url.contains("key="):
					url += ("&key=" if url.contains("?") else "?key=") + api_key
			body_dict = {
				"systemInstruction": {"parts": [{"text": _agent_sys_prompt}]},
				"contents": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, api_history, _agent_steps),
				"generationConfig": {"temperature": temperature}
			}

		4: # Ollama (Local)
			headers.append("Content-Type: application/json")
			if url.is_empty():
				url = "http://localhost:11434/api/chat"
			body_dict = {
				"model": model,
				"messages": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, api_history, _agent_steps),
				"stream": true
			}
			if url.ends_with("/api/chat"):
				body_dict["options"] = {"temperature": temperature}
			else:
				body_dict["temperature"] = temperature

	if _agent_tools_enabled:
		body_dict["tools"] = ToolAgent.build_tools_payload(provider, ToolRegistry.get_tool_definitions())
		if provider in [0, 3, 5]:
			body_dict["tool_choice"] = "auto"

	ProviderCodec.apply_thinking_config(body_dict, provider, model, thinking_level, url)

	_ensure_transport()
	if _transport.start(url, headers, JSON.stringify(body_dict), provider):
		set_process(true)


func cancel_request() -> void:
	_cancelled = true
	_reset_agent_state()
	if _transport and _transport.is_streaming:
		_transport.cleanup()
	set_process(false)
	status_changed.emit(false, "")


func set_auto_approve_tools(enabled: bool) -> void:
	_default_auto_approve = enabled
	_agent_auto_approve = enabled


func resolve_tool_confirmation(approved: bool, allow_all_in_turn: bool = false) -> void:
	if not _awaiting_confirmation or _pending_tool_queue.is_empty():
		return
	_awaiting_confirmation = false
	if approved and allow_all_in_turn:
		_agent_auto_approve = true
	var tc: Dictionary = _pending_tool_queue.pop_front()
	_execute_and_record_tool(tc, approved)
	_process_next_tool_in_queue()


func _reset_agent_state() -> void:
	_agent_active = false
	_agent_steps.clear()
	_agent_iteration = 0
	_agent_accumulated_usage = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
	_agent_accumulated_thinking = ""
	_agent_tool_summaries.clear()
	_pending_step_assistant_text = ""
	_pending_step_assistant_thinking = ""
	_pending_tool_queue.clear()
	_pending_tool_results.clear()
	_awaiting_confirmation = false


func _on_transport_failed(error_msg: String) -> void:
	set_process(false)
	_reset_agent_state()
	if _cancelled:
		_cancelled = false
		return
	status_changed.emit(false, "")
	request_failed.emit(error_msg)


func _on_transport_http_error(status_code: int, err_body: String) -> void:
	set_process(false)
	if _cancelled:
		_reset_agent_state()
		_cancelled = false
		return
	var detail := ProviderCodec.extract_error_detail(err_body)
	var lower_detail := detail.to_lower()
	if status_code == 400 and _agent_active and _agent_tools_enabled and _agent_steps.is_empty() and (lower_detail.contains("tool") or lower_detail.contains("function")):
		_agent_tools_enabled = false
		_agent_sys_prompt = ProviderCodec.build_system_prompt(_agent_settings, false)
		_dispatch_agent_iteration()
		return
	_reset_agent_state()
	status_changed.emit(false, "")
	request_failed.emit("API Error %d: %s" % [status_code, detail])


func _on_transport_raw_json(body_text: String) -> void:
	set_process(false)
	if _cancelled:
		_reset_agent_state()
		_cancelled = false
		return
	var json := JSON.new()
	if json.parse(body_text) != OK:
		_reset_agent_state()
		status_changed.emit(false, "")
		request_failed.emit("Failed to parse API JSON response: %s" % json.get_error_message())
		return
	var data = json.get_data()
	if not data is Dictionary:
		_reset_agent_state()
		status_changed.emit(false, "")
		request_failed.emit("Unexpected response format from API.")
		return
	var parts := ProviderCodec.extract_reply_parts(data, _current_provider)
	var reply_text := str(parts.get("text", "")).strip_edges()
	var thinking_text := str(parts.get("thinking", "")).strip_edges()
	var turn_usage := ProviderCodec.extract_usage(data, _current_provider)
	var tool_calls: Array[Dictionary] = ToolAgent.extract_tool_calls_from_json(data, _current_provider) if _agent_active else ([] as Array[Dictionary])
	_handle_parsed_hop(reply_text, thinking_text, turn_usage, tool_calls)


func _on_transport_stream_completed(reply_text: String, thinking_text: String, hop_usage: Dictionary, tool_calls: Array[Dictionary]) -> void:
	set_process(false)
	if _cancelled:
		_reset_agent_state()
		_cancelled = false
		return
	_handle_parsed_hop(reply_text, thinking_text, hop_usage, tool_calls)


func _handle_parsed_hop(reply_text: String, thinking_text: String, hop_usage: Dictionary, tool_calls: Array[Dictionary]) -> void:
	_agent_accumulated_usage["prompt_tokens"] = int(_agent_accumulated_usage.get("prompt_tokens", 0)) + int(hop_usage.get("prompt_tokens", 0))
	_agent_accumulated_usage["completion_tokens"] = int(_agent_accumulated_usage.get("completion_tokens", 0)) + int(hop_usage.get("completion_tokens", 0))
	_agent_accumulated_usage["total_tokens"] = int(_agent_accumulated_usage.get("total_tokens", 0)) + int(hop_usage.get("total_tokens", 0))
	if not thinking_text.is_empty():
		_agent_accumulated_thinking = thinking_text if _agent_accumulated_thinking.is_empty() else (_agent_accumulated_thinking + "\n\n" + thinking_text)

	if _agent_active and not tool_calls.is_empty() and _agent_iteration < MAX_TOOL_ITERATIONS:
		_pending_step_assistant_text = reply_text
		_pending_step_assistant_thinking = thinking_text
		_pending_tool_queue = tool_calls.duplicate(true)
		_pending_tool_results.clear()
		call_deferred("_process_next_tool_in_queue")
		return

	var final_usage := _agent_accumulated_usage.duplicate() if _agent_active else hop_usage
	var final_thinking := _agent_accumulated_thinking.strip_edges() if _agent_active else thinking_text
	var final_tool_summaries := _agent_tool_summaries.duplicate()
	_reset_agent_state()
	status_changed.emit(false, "")

	if reply_text.is_empty() and final_thinking.is_empty():
		request_failed.emit("Received empty response from LLM.")
		return
	if reply_text.is_empty():
		reply_text = "*(Model stopped during reasoning before outputting a final answer.)*"

	_finalize_success(reply_text, final_usage, final_thinking, final_tool_summaries)


func _process_next_tool_in_queue() -> void:
	if not _agent_active or _cancelled:
		_reset_agent_state()
		status_changed.emit(false, "")
		return
	if _pending_tool_queue.is_empty():
		_agent_steps.append({
			"assistant_text": _pending_step_assistant_text,
			"assistant_thinking": _pending_step_assistant_thinking,
			"tool_calls": _pending_tool_results_to_wire_calls(),
			"tool_results": _pending_tool_results.duplicate(true),
		})
		_agent_iteration += 1
		status_changed.emit(true, "Thinking...")
		_dispatch_agent_iteration()
		return

	var tc: Dictionary = _pending_tool_queue[0]
	var cid := str(tc.get("id", ""))
	var tool_name := str(tc.get("name", ""))
	var args: Dictionary = tc.get("arguments", {}) if tc.get("arguments") is Dictionary else {}
	var summary := ToolAgent.format_tool_summary(tool_name, args)

	if not _agent_auto_approve and ToolAgent.requires_confirmation(tool_name, args):
		_awaiting_confirmation = true
		tool_confirmation_requested.emit(cid, tool_name, args.duplicate(true), summary, ToolAgent.is_high_risk_tool(tool_name))
		return

	_pending_tool_queue.pop_front()
	_execute_and_record_tool(tc, true)
	call_deferred("_process_next_tool_in_queue")


func _pending_tool_results_to_wire_calls() -> Array[Dictionary]:
	var wire: Array[Dictionary] = []
	for entry in _pending_tool_results:
		var item := {
			"id": str(entry.get("id", "")),
			"name": str(entry.get("name", "")),
			"arguments": entry.get("arguments", {}),
		}
		if entry.has("thought_signature") and not str(entry["thought_signature"]).is_empty():
			item["thought_signature"] = str(entry["thought_signature"])
		wire.append(item)
	return wire


func _execute_and_record_tool(tc: Dictionary, approved: bool) -> void:
	var cid := str(tc.get("id", ""))
	var tool_name := str(tc.get("name", ""))
	var raw_args: Dictionary = tc.get("arguments", {}) if tc.get("arguments") is Dictionary else {}
	var summary := ToolAgent.format_tool_summary(tool_name, raw_args)
	var result: Dictionary = {}
	var status := "ok"
	if approved:
		tool_call_started.emit(cid, tool_name, summary, _agent_iteration)
		var exec_args := ToolAgent.coerce_tool_args_for_execution(tool_name, raw_args)
		var is_script_edit := tool_name in ["write_script", "patch_script"]
		var edit_path := str(exec_args.get("file_path", "")) if is_script_edit else ""
		if is_script_edit:
			_turn_checkpoints.snapshot_before_edit(edit_path)
		result = ToolRegistry.execute_tool(tool_name, exec_args)
		if result.has("error"):
			status = "error"
			_agent_tool_summaries.append("✗ %s — %s" % [summary, str(result["error"])])
		else:
			if is_script_edit:
				_turn_checkpoints.mark_edit_succeeded(edit_path)
			_agent_tool_summaries.append("✓ %s" % summary)
	else:
		status = "denied"
		result = {"error": "Action denied by user. Do not retry this blocked action; explain or proceed another way."}
		_agent_tool_summaries.append("⊘ Denied: %s" % summary)

	var rec := {
		"id": cid,
		"name": tool_name,
		"arguments": raw_args,
		"result": result,
	}
	if tc.has("thought_signature") and not str(tc["thought_signature"]).is_empty():
		rec["thought_signature"] = str(tc["thought_signature"])
	_pending_tool_results.append(rec)
	tool_call_finished.emit(cid, tool_name, summary, result, status)


func _finalize_success(reply_text: String, turn_usage: Dictionary, thinking_text: String = "", tool_summaries: Array[String] = []) -> void:
	_last_thinking = thinking_text.strip_edges()
	_last_tool_summaries = tool_summaries.duplicate()
	_last_checkpoint_id = _turn_checkpoints.commit_turn()
	var hist_entry := {
		"role": "assistant",
		"content": reply_text,
		"timestamp": int(Time.get_unix_time_from_system()),
	}
	if not _last_thinking.is_empty():
		hist_entry["thinking"] = _last_thinking
	if not _last_tool_summaries.is_empty():
		hist_entry["tool_summaries"] = _last_tool_summaries.duplicate()
	_history.append(hist_entry)
	save_history()

	_last_usage = turn_usage.duplicate()
	_session_usage["prompt_tokens"] = int(_session_usage.get("prompt_tokens", 0)) + int(turn_usage.get("prompt_tokens", 0))
	_session_usage["completion_tokens"] = int(_session_usage.get("completion_tokens", 0)) + int(turn_usage.get("completion_tokens", 0))
	_session_usage["total_tokens"] = int(_session_usage.get("total_tokens", 0)) + int(turn_usage.get("total_tokens", 0))
	_session_usage["requests"] = int(_session_usage.get("requests", 0)) + 1
	usage_updated.emit(_last_usage.duplicate(), _session_usage.duplicate())

	response_received.emit(reply_text)


func get_last_thinking() -> String:
	return _last_thinking


func get_last_tool_summaries() -> Array[String]:
	return _last_tool_summaries.duplicate()


func get_last_checkpoint_id() -> int:
	return _last_checkpoint_id


func commit_active_turn_checkpoint() -> int:
	_last_checkpoint_id = _turn_checkpoints.commit_turn()
	return _last_checkpoint_id


func get_checkpoint_info(checkpoint_id: int) -> Dictionary:
	return _turn_checkpoints.get_checkpoint_info(checkpoint_id)


func revert_turn_checkpoint(checkpoint_id: int) -> Dictionary:
	return _turn_checkpoints.revert_checkpoint(checkpoint_id)


func get_last_usage() -> Dictionary:
	return _last_usage.duplicate()


func get_session_usage() -> Dictionary:
	return _session_usage.duplicate()


func set_context_window(window_size: int) -> void:
	_context_window = clampi(window_size, 2, ChatHistoryStore.MAX_SAVED_MESSAGES)


func get_context_stats() -> Dictionary:
	return ChatHistoryStore.get_context_stats(_history, _context_window)


func reset_session_usage() -> void:
	_last_usage = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
	_session_usage = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "requests": 0}
	usage_updated.emit(_last_usage.duplicate(), _session_usage.duplicate())
