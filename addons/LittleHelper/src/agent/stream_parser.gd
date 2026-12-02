@tool
extends RefCounted

## Incremental SSE and NDJSON stream frame decoder and URL parser for multi-provider LLM streaming.

var _provider: int = 0
var _is_ndjson: bool = false
var _byte_buf: PackedByteArray = PackedByteArray()
var _line_buf: String = ""
var _current_event: String = ""
var accumulated_text: String = ""
var usage: Dictionary = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
var finished: bool = false


func _init(provider: int = 0, url: String = "") -> void:
	_provider = provider
	_is_ndjson = (provider == 4 and url.ends_with("/api/chat"))


static func parse_url(url: String) -> Dictionary:
	var work := url.strip_edges()
	var use_tls := false
	if work.begins_with("https://"):
		use_tls = true
		work = work.substr(8)
	elif work.begins_with("http://"):
		work = work.substr(7)
	
	var slash_idx := work.find("/")
	var host_port := work if slash_idx == -1 else work.substr(0, slash_idx)
	var path := "/" if slash_idx == -1 else work.substr(slash_idx)
	
	var host := host_port
	var port := 443 if use_tls else 80
	var colon_idx := host_port.rfind(":")
	if colon_idx != -1:
		var port_str := host_port.substr(colon_idx + 1)
		if port_str.is_valid_int():
			host = host_port.substr(0, colon_idx)
			port = int(port_str)
	
	return {
		"scheme": "https" if use_tls else "http",
		"use_tls": use_tls,
		"host": host,
		"port": port,
		"path": path,
	}


func feed_bytes(chunk: PackedByteArray) -> String:
	if chunk.is_empty():
		return ""
	_byte_buf.append_array(chunk)
	var safe_len := _utf8_complete_prefix_len(_byte_buf)
	if safe_len <= 0:
		return ""
	var valid_bytes := _byte_buf.slice(0, safe_len)
	_byte_buf = _byte_buf.slice(safe_len)
	var text_piece := valid_bytes.get_string_from_utf8()
	_line_buf += text_piece.replace("\r\n", "\n")
	return _consume_complete_lines()


func flush() -> String:
	var delta := ""
	if not _byte_buf.is_empty():
		_line_buf += _byte_buf.get_string_from_utf8().replace("\r\n", "\n")
		_byte_buf = PackedByteArray()
	if not _line_buf.strip_edges().is_empty():
		delta += _process_line(_line_buf)
		_line_buf = ""
	return delta


func _consume_complete_lines() -> String:
	var delta := ""
	while true:
		var nl := _line_buf.find("\n")
		if nl == -1:
			break
		var line := _line_buf.substr(0, nl)
		_line_buf = _line_buf.substr(nl + 1)
		delta += _process_line(line)
	return delta


func _process_line(raw_line: String) -> String:
	var line := raw_line.strip_edges()
	if line.is_empty():
		_current_event = ""
		return ""
	if _is_ndjson:
		return _parse_json_chunk(line)
	if line.begins_with(":"):
		return ""
	if line.begins_with("event:"):
		_current_event = line.substr(6).strip_edges()
		return ""
	if line.begins_with("data:"):
		var payload := line.substr(5).strip_edges()
		if payload == "[DONE]":
			finished = true
			return ""
		return _parse_json_chunk(payload)
	return ""


func _parse_json_chunk(json_str: String) -> String:
	var json := JSON.new()
	if json.parse(json_str) != OK:
		return ""
	var data = json.get_data()
	if not data is Dictionary:
		return ""
	
	var delta_text := ""
	match _provider:
		0, 3, 5:
			delta_text = _extract_openai_delta(data)
			_extract_openai_usage(data)
		1:
			delta_text = _extract_anthropic_delta(data)
			_extract_anthropic_usage(data)
		2:
			delta_text = _extract_gemini_delta(data)
			_extract_gemini_usage(data)
		4:
			if _is_ndjson:
				delta_text = _extract_ollama_ndjson_delta(data)
				_extract_ollama_ndjson_usage(data)
			else:
				delta_text = _extract_openai_delta(data)
				_extract_openai_usage(data)
	
	if not delta_text.is_empty():
		accumulated_text += delta_text
	return delta_text


func _extract_openai_delta(data: Dictionary) -> String:
	var choices = data.get("choices", [])
	if choices is Array and not choices.is_empty():
		var c0 = choices[0]
		if c0 is Dictionary:
			var delta = c0.get("delta", {})
			if delta is Dictionary:
				var content = delta.get("content", null)
				if content is String:
					return content
			var msg = c0.get("message", {})
			if msg is Dictionary:
				var m_content = msg.get("content", null)
				if m_content is String:
					return m_content
	return ""


func _extract_openai_usage(data: Dictionary) -> void:
	var u = data.get("usage", null)
	if u is Dictionary:
		var p := int(u.get("prompt_tokens", usage["prompt_tokens"]))
		var c := int(u.get("completion_tokens", usage["completion_tokens"]))
		var t := int(u.get("total_tokens", p + c))
		usage = {"prompt_tokens": p, "completion_tokens": c, "total_tokens": t if t > 0 else p + c}


func _extract_anthropic_delta(data: Dictionary) -> String:
	var ev_type: String = str(data.get("type", _current_event))
	if ev_type == "content_block_delta":
		var delta = data.get("delta", {})
		if delta is Dictionary and delta.get("type") == "text_delta":
			return str(delta.get("text", ""))
	elif ev_type == "message_stop":
		finished = true
	return ""


func _extract_anthropic_usage(data: Dictionary) -> void:
	var ev_type: String = str(data.get("type", _current_event))
	if ev_type == "message_start":
		var msg = data.get("message", {})
		if msg is Dictionary and msg.get("usage") is Dictionary:
			var u: Dictionary = msg["usage"]
			usage["prompt_tokens"] = int(u.get("input_tokens", usage["prompt_tokens"]))
	elif ev_type == "message_delta":
		var u = data.get("usage", null)
		if u is Dictionary:
			usage["completion_tokens"] = int(u.get("output_tokens", usage["completion_tokens"]))
	usage["total_tokens"] = int(usage["prompt_tokens"]) + int(usage["completion_tokens"])


func _extract_gemini_delta(data: Dictionary) -> String:
	var candidates = data.get("candidates", [])
	if candidates is Array and not candidates.is_empty():
		var c0 = candidates[0]
		if c0 is Dictionary:
			var content = c0.get("content", {})
			if content is Dictionary and content.get("parts") is Array:
				var out := ""
				for p in content["parts"]:
					if p is Dictionary and p.has("text") and not bool(p.get("thought", false)):
						out += str(p["text"])
				return out
	return ""


func _extract_gemini_usage(data: Dictionary) -> void:
	var meta = data.get("usageMetadata", null)
	if meta is Dictionary:
		var p := int(meta.get("promptTokenCount", usage["prompt_tokens"]))
		var c := int(meta.get("candidatesTokenCount", usage["completion_tokens"]))
		var t := int(meta.get("totalTokenCount", p + c))
		usage = {"prompt_tokens": p, "completion_tokens": c, "total_tokens": t if t > 0 else p + c}


func _extract_ollama_ndjson_delta(data: Dictionary) -> String:
	if bool(data.get("done", false)):
		finished = true
	var msg = data.get("message", null)
	if msg is Dictionary and msg.has("content"):
		return str(msg["content"])
	if data.has("response"):
		return str(data["response"])
	return ""


func _extract_ollama_ndjson_usage(data: Dictionary) -> void:
	if data.has("prompt_eval_count") or data.has("eval_count"):
		var p := int(data.get("prompt_eval_count", usage["prompt_tokens"]))
		var c := int(data.get("eval_count", usage["completion_tokens"]))
		usage = {"prompt_tokens": p, "completion_tokens": c, "total_tokens": p + c}


static func _utf8_complete_prefix_len(buf: PackedByteArray) -> int:
	var n := buf.size()
	if n == 0:
		return 0
	var check_from := maxi(0, n - 4)
	for i in range(n - 1, check_from - 1, -1):
		var b := buf[i]
		if (b & 0x80) == 0:
			return n
		if (b & 0xC0) == 0xC0:
			var expected := 2
			if (b & 0xF0) == 0xF0:
				expected = 4
			elif (b & 0xE0) == 0xE0:
				expected = 3
			var have := n - i
			return n if have >= expected else i
	return n
