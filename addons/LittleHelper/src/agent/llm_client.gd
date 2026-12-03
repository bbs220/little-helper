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

const SETTINGS_FILE_PATH := "user://little_helper_settings.cfg"
const HISTORY_FILE_PATH := "user://little_helper_chat_history.json"
const StreamParser = preload("res://addons/LittleHelper/src/agent/stream_parser.gd")
const ToolAgent = preload("res://addons/LittleHelper/src/agent/tool_agent.gd")
const ToolRegistry = preload("res://addons/LittleHelper/src/core/tool_registry.gd")
const STREAM_IDLE_TIMEOUT_SEC := 60.0
const MAX_TOOL_ITERATIONS := 8

var _http_request: HTTPRequest = null
var _http_client: HTTPClient = null
var _stream_parser = null
var _is_streaming: bool = false
var _stream_url_info: Dictionary = {}
var _stream_headers: PackedStringArray = []
var _stream_body: String = ""
var _stream_request_sent: bool = false
var _stream_has_response: bool = false
var _stream_has_seen_body: bool = false
var _stream_status_code: int = 0
var _stream_content_type: String = ""
var _stream_is_raw_buffer: bool = false
var _stream_raw_bytes: PackedByteArray = PackedByteArray()
var _stream_idle_elapsed: float = 0.0
var _history: Array[Dictionary] = [] # Array of {"role": "user"|"assistant", "content": "..."}
var _current_provider: int = 0
var _cancelled: bool = false
var _last_usage: Dictionary = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
var _session_usage: Dictionary = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "requests": 0}
var _last_thinking: String = ""
var _last_tool_summaries: Array[String] = []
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
	if not _http_request:
		_http_request = HTTPRequest.new()
		_http_request.name = "HTTPRequest"
		add_child(_http_request)
		_http_request.request_completed.connect(_on_request_completed)
	load_history()


func get_history() -> Array[Dictionary]:
	return _history


func load_history() -> Array[Dictionary]:
	if not FileAccess.file_exists(HISTORY_FILE_PATH):
		return []
	var fa := FileAccess.open(HISTORY_FILE_PATH, FileAccess.READ)
	if not fa:
		return []
	var text := fa.get_as_text()
	fa.close()
	var json := JSON.new()
	if json.parse(text) == OK and json.get_data() is Array:
		_history.clear()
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
				_history.append(entry)
	return _history


func save_history() -> void:
	var fa := FileAccess.open(HISTORY_FILE_PATH, FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify(_history, "  "))
		fa.close()


func clear_history() -> void:
	_history.clear()
	_last_thinking = ""
	_last_tool_summaries.clear()
	if FileAccess.file_exists(HISTORY_FILE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(HISTORY_FILE_PATH))


func get_history_count() -> int:
	return _history.size()


func _build_api_messages(system_prompt: String = "") -> Array:
	var msgs := []
	if not system_prompt.is_empty():
		msgs.append({"role": "system", "content": system_prompt})
	for m in _history:
		msgs.append({"role": str(m.get("role", "user")), "content": str(m.get("content", ""))})
	return msgs


func truncate_history(new_size: int) -> void:
	var target_size := clampi(new_size, 0, _history.size())
	if target_size == 0:
		clear_history()
		return
	if target_size < _history.size():
		_history = _history.slice(0, target_size)
		save_history()


func send_chat(user_prompt: String) -> void:
	if not _http_request:
		_http_request = HTTPRequest.new()
		_http_request.name = "HTTPRequest"
		add_child(_http_request)
		_http_request.request_completed.connect(_on_request_completed)
	
	var settings := _load_settings()
	var provider: int = settings.get("provider", 0)
	_current_provider = provider
	var model: String = settings.get("model", "gpt-4o")
	var api_key: String = settings.get("api_key", "").strip_edges()
	var endpoint: String = settings.get("endpoint", "").strip_edges()
	var temperature: float = float(settings.get("temperature", 0.7))
	var thinking_level: int = int(settings.get("thinking_level", 0))
	
	# Validate API key (Ollama does not require an API key)
	if provider != 4 and api_key.is_empty():
		var p_name := _get_provider_name(provider)
		request_failed.emit("No API key configured for %s. Click the Settings gear icon to set your API key." % p_name)
		return
	
	_cancelled = false
	_last_thinking = ""
	_last_tool_summaries.clear()
	_reset_agent_state()
	_agent_active = true
	_agent_settings = settings.duplicate(true)
	_agent_tools_enabled = bool(settings.get("enable_tools", true))
	_agent_auto_approve = _default_auto_approve
	status_changed.emit(true, "Thinking...")
	
	# Append to history
	_history.append({
		"role": "user",
		"content": user_prompt,
		"timestamp": int(Time.get_unix_time_from_system()),
	})
	# Limit history to last 10 messages
	if _history.size() > 10:
		_history = _history.slice(_history.size() - 10)
	save_history()
	
	_agent_sys_prompt = _build_system_prompt(_agent_tools_enabled)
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
				"messages": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, _history, _agent_steps),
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
				"messages": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, _history, _agent_steps),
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
				"systemInstruction": {
					"parts": [{"text": _agent_sys_prompt}]
				},
				"contents": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, _history, _agent_steps),
				"generationConfig": {
					"temperature": temperature
				}
			}
		
		4: # Ollama (Local)
			headers.append("Content-Type: application/json")
			if url.is_empty():
				url = "http://localhost:11434/api/chat"
			
			if url.ends_with("/api/chat"):
				body_dict = {
					"model": model,
					"messages": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, _history, _agent_steps),
					"stream": true,
					"options": {"temperature": temperature}
				}
			else:
				body_dict = {
					"model": model,
					"messages": ToolAgent.build_provider_messages(provider, url, _agent_sys_prompt, _history, _agent_steps),
					"temperature": temperature,
					"stream": true
				}
	
	if _agent_tools_enabled:
		body_dict["tools"] = ToolAgent.build_tools_payload(provider, ToolRegistry.get_tool_definitions())
		if provider in [0, 3, 5]:
			body_dict["tool_choice"] = "auto"
	
	_apply_thinking_config(body_dict, provider, model, thinking_level, url)
	
	var json_body := JSON.stringify(body_dict)
	_start_stream_request(url, headers, json_body)


func cancel_request() -> void:
	_cancelled = true
	_reset_agent_state()
	if _is_streaming:
		_cleanup_stream()
	if is_instance_valid(_http_request):
		_http_request.cancel_request()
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


func _start_stream_request(url: String, headers: PackedStringArray, json_body: String) -> void:
	_cleanup_stream()
	var parsed: Dictionary = StreamParser.parse_url(url)
	var host: String = str(parsed.get("host", ""))
	if host.is_empty():
		status_changed.emit(false, "")
		request_failed.emit("Invalid endpoint URL: '%s'." % url)
		return
	
	if not _http_client:
		_http_client = HTTPClient.new()
	
	var req_headers := headers.duplicate()
	var has_accept := false
	for h in req_headers:
		if h.to_lower().begins_with("accept:"):
			has_accept = true
			break
	if not has_accept:
		req_headers.append("Accept: text/event-stream, application/x-ndjson, application/json")
	
	_stream_parser = StreamParser.new(_current_provider, url)
	_stream_url_info = parsed
	_stream_headers = req_headers
	_stream_body = json_body
	_stream_request_sent = false
	_stream_has_response = false
	_stream_has_seen_body = false
	_stream_status_code = 0
	_stream_content_type = ""
	_stream_is_raw_buffer = false
	_stream_raw_bytes = PackedByteArray()
	_stream_idle_elapsed = 0.0
	
	var use_tls: bool = bool(parsed.get("use_tls", false))
	var port: int = int(parsed.get("port", 80))
	var tls_opts: TLSOptions = TLSOptions.client() if use_tls else null
	var err := _http_client.connect_to_host(host, port, tls_opts)
	if err != OK:
		status_changed.emit(false, "")
		request_failed.emit("Failed to connect to %s:%d (error code %d)." % [host, port, err])
		return
	
	_is_streaming = true
	set_process(true)


func _cleanup_stream() -> void:
	_is_streaming = false
	set_process(false)
	if _http_client:
		_http_client.close()
	_stream_request_sent = false
	_stream_has_response = false
	_stream_has_seen_body = false


func _fail_stream(error_msg: String) -> void:
	_cleanup_stream()
	_reset_agent_state()
	if _cancelled:
		_cancelled = false
		return
	status_changed.emit(false, "")
	request_failed.emit(error_msg)


func _process(delta: float) -> void:
	if not _is_streaming or not _http_client:
		set_process(false)
		return
	if _cancelled:
		_cleanup_stream()
		_cancelled = false
		return
	
	_stream_idle_elapsed += delta
	if _stream_idle_elapsed >= STREAM_IDLE_TIMEOUT_SEC:
		_fail_stream("LLM request timed out waiting for response data.")
		return
	
	var poll_err := _http_client.poll()
	if poll_err != OK:
		_fail_stream("HTTP stream poll error (%d)." % poll_err)
		return
	
	var st := _http_client.get_status()
	match st:
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
			return
		HTTPClient.STATUS_CONNECTED:
			if not _stream_request_sent:
				var path: String = str(_stream_url_info.get("path", "/"))
				var req_err := _http_client.request(HTTPClient.METHOD_POST, path, _stream_headers, _stream_body)
				if req_err != OK:
					_fail_stream("Failed to send HTTP request (error code %d)." % req_err)
					return
				_stream_request_sent = true
				_stream_idle_elapsed = 0.0
			elif _stream_has_response or _stream_has_seen_body:
				_finish_stream()
			elif _http_client.has_response():
				_read_stream_headers()
				_finish_stream()
		HTTPClient.STATUS_BODY:
			if not _stream_has_response and _http_client.has_response():
				_read_stream_headers()
			_stream_has_seen_body = true
			while _http_client.get_status() == HTTPClient.STATUS_BODY:
				var chunk: PackedByteArray = _http_client.read_response_body_chunk()
				if chunk.is_empty():
					break
				_stream_idle_elapsed = 0.0
				_process_stream_chunk(chunk)
			var after_st := _http_client.get_status()
			if after_st == HTTPClient.STATUS_CONNECTED or after_st == HTTPClient.STATUS_DISCONNECTED:
				_finish_stream()
		HTTPClient.STATUS_DISCONNECTED:
			if _stream_has_seen_body or _stream_has_response:
				_finish_stream()
			else:
				_fail_stream("Connection closed by server before response.")
		HTTPClient.STATUS_CANT_RESOLVE:
			_fail_stream("Could not resolve host '%s'." % str(_stream_url_info.get("host", "")))
		HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CONNECTION_ERROR:
			_fail_stream("Connection error talking to '%s'." % str(_stream_url_info.get("host", "")))
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			_fail_stream("TLS handshake failed for '%s'." % str(_stream_url_info.get("host", "")))


func _read_stream_headers() -> void:
	_stream_has_response = true
	_stream_status_code = _http_client.get_response_code()
	var hdrs := _http_client.get_response_headers_as_dictionary()
	_stream_content_type = ""
	for k in hdrs.keys():
		if str(k).to_lower() == "content-type":
			_stream_content_type = str(hdrs[k]).to_lower()
			break
	if _stream_status_code < 200 or _stream_status_code >= 300:
		_stream_is_raw_buffer = true
	elif _stream_content_type.contains("application/json") and not _stream_content_type.contains("event-stream") and not _stream_content_type.contains("ndjson"):
		_stream_is_raw_buffer = true
	else:
		_stream_is_raw_buffer = false


func _process_stream_chunk(chunk: PackedByteArray) -> void:
	if _stream_is_raw_buffer:
		_stream_raw_bytes.append_array(chunk)
		return
	if _stream_parser:
		var parts: Dictionary = _stream_parser.feed_bytes_split(chunk)
		var delta_think := str(parts.get("thinking", ""))
		if not delta_think.is_empty():
			thinking_chunk.emit(delta_think, _stream_parser.accumulated_thinking)
		var delta_text := str(parts.get("text", ""))
		if not delta_text.is_empty():
			stream_chunk.emit(delta_text, _stream_parser.accumulated_text)


func _finish_stream() -> void:
	var status_code := _stream_status_code
	var is_raw := _stream_is_raw_buffer
	var raw_bytes := _stream_raw_bytes
	var parser = _stream_parser
	_cleanup_stream()
	if _cancelled:
		_reset_agent_state()
		_cancelled = false
		return
	
	if status_code < 200 or status_code >= 300:
		var err_body := raw_bytes.get_string_from_utf8()
		var detail := _extract_error_detail(err_body)
		var lower_detail := detail.to_lower()
		if status_code == 400 and _agent_active and _agent_tools_enabled and _agent_steps.is_empty() and (lower_detail.contains("tool") or lower_detail.contains("function")):
			_agent_tools_enabled = false
			_agent_sys_prompt = _build_system_prompt(false)
			_dispatch_agent_iteration()
			return
		_reset_agent_state()
		status_changed.emit(false, "")
		request_failed.emit("API Error %d: %s" % [status_code, detail])
		return
	
	if is_raw:
		_parse_and_finalize_json(raw_bytes.get_string_from_utf8())
		return
	
	if parser:
		var tail: Dictionary = parser.flush_split()
		var tail_think := str(tail.get("thinking", ""))
		if not tail_think.is_empty():
			thinking_chunk.emit(tail_think, parser.accumulated_thinking)
		var tail_text := str(tail.get("text", ""))
		if not tail_text.is_empty():
			stream_chunk.emit(tail_text, parser.accumulated_text)
		var reply_text: String = parser.accumulated_text.strip_edges()
		var thinking_text: String = parser.accumulated_thinking.strip_edges()
		var tool_calls: Array[Dictionary] = parser.get_tool_calls()
		_handle_parsed_hop(reply_text, thinking_text, parser.usage, tool_calls)
	else:
		_reset_agent_state()
		status_changed.emit(false, "")
		request_failed.emit("Stream parser was not initialized.")


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	status_changed.emit(false, "")
	if _cancelled:
		_reset_agent_state()
		_cancelled = false
		return
	
	if result != HTTPRequest.RESULT_SUCCESS:
		_reset_agent_state()
		var err_str := "HTTP request failed (result %d)." % result
		request_failed.emit(err_str)
		return
	
	var body_text := body.get_string_from_utf8()
	if response_code < 200 or response_code >= 300:
		_reset_agent_state()
		var err_msg := "API Error %d: %s" % [response_code, _extract_error_detail(body_text)]
		request_failed.emit(err_msg)
		return
	
	_parse_and_finalize_json(body_text)


func _parse_and_finalize_json(body_text: String) -> void:
	var json := JSON.new()
	var parse_err := json.parse(body_text)
	if parse_err != OK:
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
	
	var parts := _extract_reply_parts(data, _current_provider)
	var reply_text := str(parts.get("text", "")).strip_edges()
	var thinking_text := str(parts.get("thinking", "")).strip_edges()
	var turn_usage := _extract_usage(data, _current_provider)
	var tool_calls: Array[Dictionary] = ToolAgent.extract_tool_calls_from_json(data, _current_provider) if _agent_active else ([] as Array[Dictionary])
	_handle_parsed_hop(reply_text, thinking_text, turn_usage, tool_calls)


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
		result = ToolRegistry.execute_tool(tool_name, exec_args)
		if result.has("error"):
			status = "error"
			_agent_tool_summaries.append("✗ %s — %s" % [summary, str(result["error"])])
		else:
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


func _extract_reply_text(data: Dictionary, provider: int) -> String:
	return str(_extract_reply_parts(data, provider).get("text", ""))


func _extract_reply_parts(data: Dictionary, provider: int) -> Dictionary:
	var out_text := ""
	var out_think := ""
	match provider:
		0, 3, 5: # OpenAI, DeepSeek, Custom
			if data.has("choices") and data["choices"] is Array and not data["choices"].is_empty():
				var choice = data["choices"][0]
				if choice is Dictionary and choice.has("message") and choice["message"] is Dictionary:
					var msg: Dictionary = choice["message"]
					out_think = str(msg.get("reasoning_content", msg.get("reasoning", "")))
					var split := StreamParser.split_think_tags(str(msg.get("content", "")))
					out_text = str(split["text"])
					if not str(split["thinking"]).is_empty():
						out_think = (out_think + "\n" + str(split["thinking"])).strip_edges() if not out_think.is_empty() else str(split["thinking"])
					return {"text": out_text, "thinking": out_think}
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
					var cmsg: Dictionary = choice["message"]
					out_think = str(cmsg.get("reasoning_content", cmsg.get("reasoning", "")))
					var csplit := StreamParser.split_think_tags(str(cmsg.get("content", "")))
					out_text = str(csplit["text"])
					if not str(csplit["thinking"]).is_empty():
						out_think = (out_think + "\n" + str(csplit["thinking"])).strip_edges() if not out_think.is_empty() else str(csplit["thinking"])
					return {"text": out_text, "thinking": out_think}
	
	# Generic fallback lookup
	if data.has("text"):
		return StreamParser.split_think_tags(str(data["text"]))
	if data.has("response"):
		return StreamParser.split_think_tags(str(data["response"]))
	return {"text": "", "thinking": ""}


func _extract_error_detail(body_text: String) -> String:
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


func _build_system_prompt(tools_enabled: bool = false) -> String:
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
	
	var base_prompt := "You are LittleHelper, an AI pair programmer embedded directly in the Godot 4 editor dock.\nEngine: Godot %s.%s\nProvide helpful, accurate, and idiomatic GDScript 2.0 advice. Format code blocks using ```gdscript." % [ver, active_scene_info]
	if tools_enabled:
		base_prompt += "\nYou have direct Godot editor tools (inspect scene tree/nodes/scripts/logs, query ClassDB, edit scenes with UndoRedo, patch/write scripts). Inspect relevant files or nodes with tools before guessing."
	
	var settings := _load_settings()
	var custom_inst: String = str(settings.get("custom_instructions", "")).strip_edges()
	if not custom_inst.is_empty():
		base_prompt += "\n\nUser Custom Instructions / Persona:\n" + custom_inst
	
	return base_prompt


func _get_provider_name(provider: int) -> String:
	match provider:
		0: return "OpenAI"
		1: return "Anthropic Claude"
		2: return "Google Gemini"
		3: return "DeepSeek"
		4: return "Ollama"
		_: return "Custom Provider"


func _apply_thinking_config(body_dict: Dictionary, provider: int, model: String, thinking_level: int, url: String) -> void:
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


func _load_settings() -> Dictionary:
	var cfg := ConfigFile.new()
	var err := cfg.load(SETTINGS_FILE_PATH)
	if err == OK:
		return {
			"provider": int(cfg.get_value("llm", "provider", 0)),
			"model": str(cfg.get_value("llm", "model", "gpt-4o")),
			"api_key": str(cfg.get_value("llm", "api_key", "")),
			"endpoint": str(cfg.get_value("llm", "endpoint", "")),
			"temperature": float(cfg.get_value("llm", "temperature", 0.7)),
			"thinking_level": int(cfg.get_value("llm", "thinking_level", 0)),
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
		"custom_instructions": "",
		"enable_tools": true
	}


func get_last_thinking() -> String:
	return _last_thinking


func get_last_tool_summaries() -> Array[String]:
	return _last_tool_summaries.duplicate()


func get_last_usage() -> Dictionary:
	return _last_usage.duplicate()


func get_session_usage() -> Dictionary:
	return _session_usage.duplicate()


func get_context_stats() -> Dictionary:
	var total_chars := 0
	for msg in _history:
		total_chars += str(msg.get("content", "")).length()
	return {
		"messages": _history.size(),
		"max_messages": 10,
		"chars": total_chars,
		"est_tokens": int(ceili(float(total_chars) / 4.0))
	}


func reset_session_usage() -> void:
	_last_usage = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
	_session_usage = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "requests": 0}
	usage_updated.emit(_last_usage.duplicate(), _session_usage.duplicate())


func _extract_usage(data: Dictionary, provider: int) -> Dictionary:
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

