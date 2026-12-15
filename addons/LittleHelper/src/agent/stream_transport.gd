@tool
extends RefCounted

## Non-blocking HTTPClient SSE/NDJSON streaming transport with raw JSON fallback detection.

signal thinking_delta(delta_thinking: String, full_thinking: String)
signal text_delta(delta_text: String, full_text: String)
signal http_error(status_code: int, body_text: String)
signal raw_json_received(body_text: String)
signal stream_completed(reply_text: String, thinking_text: String, usage: Dictionary, tool_calls: Array[Dictionary])
signal transport_failed(error_msg: String)

const StreamParser = preload("res://addons/LittleHelper/src/agent/stream_parser.gd")
const STREAM_IDLE_TIMEOUT_SEC := 60.0

var _http_client: HTTPClient = null
var _stream_parser = null
var is_streaming: bool = false
var _url_info: Dictionary = {}
var _headers: PackedStringArray = []
var _body: String = ""
var _request_sent: bool = false
var _has_response: bool = false
var _has_seen_body: bool = false
var _status_code: int = 0
var _content_type: String = ""
var _is_raw_buffer: bool = false
var _raw_bytes: PackedByteArray = PackedByteArray()
var _idle_elapsed: float = 0.0


func start(url: String, headers: PackedStringArray, json_body: String, provider: int) -> bool:
	cleanup()
	var parsed: Dictionary = StreamParser.parse_url(url)
	var host: String = str(parsed.get("host", ""))
	if host.is_empty():
		transport_failed.emit("Invalid endpoint URL: '%s'." % url)
		return false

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

	_stream_parser = StreamParser.new(provider, url)
	_url_info = parsed
	_headers = req_headers
	_body = json_body
	_request_sent = false
	_has_response = false
	_has_seen_body = false
	_status_code = 0
	_content_type = ""
	_is_raw_buffer = false
	_raw_bytes = PackedByteArray()
	_idle_elapsed = 0.0

	var use_tls: bool = bool(parsed.get("use_tls", false))
	var port: int = int(parsed.get("port", 80))
	var tls_opts: TLSOptions = TLSOptions.client() if use_tls else null
	var err := _http_client.connect_to_host(host, port, tls_opts)
	if err != OK:
		transport_failed.emit("Failed to connect to %s:%d (error code %d)." % [host, port, err])
		return false

	is_streaming = true
	return true


func cleanup() -> void:
	is_streaming = false
	if _http_client:
		_http_client.close()
	_request_sent = false
	_has_response = false
	_has_seen_body = false


func poll(delta: float) -> void:
	if not is_streaming or not _http_client:
		return

	_idle_elapsed += delta
	if _idle_elapsed >= STREAM_IDLE_TIMEOUT_SEC:
		_fail("LLM request timed out waiting for response data.")
		return

	var poll_err := _http_client.poll()
	if poll_err != OK:
		_fail("HTTP stream poll error (%d)." % poll_err)
		return

	var st := _http_client.get_status()
	match st:
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
			return
		HTTPClient.STATUS_CONNECTED:
			if not _request_sent:
				var path: String = str(_url_info.get("path", "/"))
				var req_err := _http_client.request(HTTPClient.METHOD_POST, path, _headers, _body)
				if req_err != OK:
					_fail("Failed to send HTTP request (error code %d)." % req_err)
					return
				_request_sent = true
				_idle_elapsed = 0.0
			elif _has_response or _has_seen_body:
				_finish()
			elif _http_client.has_response():
				_read_headers()
				_finish()
		HTTPClient.STATUS_BODY:
			if not _has_response and _http_client.has_response():
				_read_headers()
			_has_seen_body = true
			while _http_client.get_status() == HTTPClient.STATUS_BODY:
				var chunk: PackedByteArray = _http_client.read_response_body_chunk()
				if chunk.is_empty():
					break
				_idle_elapsed = 0.0
				_process_chunk(chunk)
			var after_st := _http_client.get_status()
			if after_st == HTTPClient.STATUS_CONNECTED or after_st == HTTPClient.STATUS_DISCONNECTED:
				_finish()
		HTTPClient.STATUS_DISCONNECTED:
			if _has_seen_body or _has_response:
				_finish()
			else:
				_fail("Connection closed by server before response.")
		HTTPClient.STATUS_CANT_RESOLVE:
			_fail("Could not resolve host '%s'." % str(_url_info.get("host", "")))
		HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CONNECTION_ERROR:
			_fail("Connection error talking to '%s'." % str(_url_info.get("host", "")))
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			_fail("TLS handshake failed for '%s'." % str(_url_info.get("host", "")))


func _fail(error_msg: String) -> void:
	cleanup()
	transport_failed.emit(error_msg)


func _read_headers() -> void:
	_has_response = true
	_status_code = _http_client.get_response_code()
	var hdrs := _http_client.get_response_headers_as_dictionary()
	_content_type = ""
	for k in hdrs.keys():
		if str(k).to_lower() == "content-type":
			_content_type = str(hdrs[k]).to_lower()
			break
	if _status_code < 200 or _status_code >= 300:
		_is_raw_buffer = true
	elif _content_type.contains("application/json") and not _content_type.contains("event-stream") and not _content_type.contains("ndjson"):
		_is_raw_buffer = true
	else:
		_is_raw_buffer = false


func _process_chunk(chunk: PackedByteArray) -> void:
	if _is_raw_buffer:
		_raw_bytes.append_array(chunk)
		return
	if _stream_parser:
		var parts: Dictionary = _stream_parser.feed_bytes_split(chunk)
		var delta_think := str(parts.get("thinking", ""))
		if not delta_think.is_empty():
			thinking_delta.emit(delta_think, _stream_parser.accumulated_thinking)
		var delta_text := str(parts.get("text", ""))
		if not delta_text.is_empty():
			text_delta.emit(delta_text, _stream_parser.accumulated_text)


func _finish() -> void:
	var status_code := _status_code
	var is_raw := _is_raw_buffer
	var raw_bytes := _raw_bytes
	var parser = _stream_parser
	cleanup()

	if status_code < 200 or status_code >= 300:
		http_error.emit(status_code, raw_bytes.get_string_from_utf8())
		return

	if is_raw:
		raw_json_received.emit(raw_bytes.get_string_from_utf8())
		return

	if parser:
		var tail: Dictionary = parser.flush_split()
		var tail_think := str(tail.get("thinking", ""))
		if not tail_think.is_empty():
			thinking_delta.emit(tail_think, parser.accumulated_thinking)
		var tail_text := str(tail.get("text", ""))
		if not tail_text.is_empty():
			text_delta.emit(tail_text, parser.accumulated_text)
		var reply_text: String = parser.accumulated_text.strip_edges()
		var thinking_text: String = parser.accumulated_thinking.strip_edges()
		var tool_calls: Array[Dictionary] = parser.get_tool_calls()
		stream_completed.emit(reply_text, thinking_text, parser.usage, tool_calls)
	else:
		transport_failed.emit("Stream parser was not initialized.")
