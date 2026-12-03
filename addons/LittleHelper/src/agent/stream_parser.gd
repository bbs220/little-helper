@tool
extends RefCounted

## Incremental SSE and NDJSON stream frame decoder and URL parser for multi-provider LLM streaming.

const ToolAgent = preload("res://addons/LittleHelper/src/agent/tool_agent.gd")

var _provider: int = 0
var _is_ndjson: bool = false
var _byte_buf: PackedByteArray = PackedByteArray()
var _line_buf: String = ""
var _current_event: String = ""
var accumulated_text: String = ""
var accumulated_thinking: String = ""
var usage: Dictionary = {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
var finished: bool = false
var _in_think_tag: bool = false
var _tag_carry: String = ""
var _tool_calls_by_index: Dictionary = {}
var _direct_tool_calls: Array[Dictionary] = []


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
	return str(feed_bytes_split(chunk).get("text", ""))


func feed_bytes_split(chunk: PackedByteArray) -> Dictionary:
	if chunk.is_empty():
		return {"text": "", "thinking": ""}
	_byte_buf.append_array(chunk)
	var safe_len := _utf8_complete_prefix_len(_byte_buf)
	if safe_len <= 0:
		return {"text": "", "thinking": ""}
	var valid_bytes := _byte_buf.slice(0, safe_len)
	_byte_buf = _byte_buf.slice(safe_len)
	var text_piece := valid_bytes.get_string_from_utf8()
	_line_buf += text_piece.replace("\r\n", "\n")
	return _consume_complete_lines_split()


func flush() -> String:
	return str(flush_split().get("text", ""))


func flush_split() -> Dictionary:
	var out_text := ""
	var out_think := ""
	if not _byte_buf.is_empty():
		_line_buf += _byte_buf.get_string_from_utf8().replace("\r\n", "\n")
		_byte_buf = PackedByteArray()
	if not _line_buf.strip_edges().is_empty():
		var res := _process_line_split(_line_buf)
		out_text += str(res.get("text", ""))
		out_think += str(res.get("thinking", ""))
		_line_buf = ""
	if not _tag_carry.is_empty():
		if _in_think_tag:
			out_think += _tag_carry
			accumulated_thinking += _tag_carry
		else:
			out_text += _tag_carry
			accumulated_text += _tag_carry
		_tag_carry = ""
	return {"text": out_text, "thinking": out_think}


static func split_think_tags(raw_text: String) -> Dictionary:
	if raw_text.is_empty():
		return {"text": "", "thinking": ""}
	var parser := new(0, "")
	var p1 := parser._split_inline_think_tags(raw_text)
	var p2 := parser.flush_split()
	var full_text := str(p1.get("text", "")) + str(p2.get("text", ""))
	var full_think := str(p1.get("thinking", "")) + str(p2.get("thinking", ""))
	return {"text": full_text.strip_edges(), "thinking": full_think.strip_edges()}


func _consume_complete_lines_split() -> Dictionary:
	var out_text := ""
	var out_think := ""
	while true:
		var nl := _line_buf.find("\n")
		if nl == -1:
			break
		var line := _line_buf.substr(0, nl)
		_line_buf = _line_buf.substr(nl + 1)
		var res := _process_line_split(line)
		out_text += str(res.get("text", ""))
		out_think += str(res.get("thinking", ""))
	return {"text": out_text, "thinking": out_think}


func _process_line_split(raw_line: String) -> Dictionary:
	var line := raw_line.strip_edges()
	if line.is_empty():
		_current_event = ""
		return {"text": "", "thinking": ""}
	if _is_ndjson:
		return _parse_json_chunk_split(line)
	if line.begins_with(":"):
		return {"text": "", "thinking": ""}
	if line.begins_with("event:"):
		_current_event = line.substr(6).strip_edges()
		return {"text": "", "thinking": ""}
	if line.begins_with("data:"):
		var payload := line.substr(5).strip_edges()
		if payload == "[DONE]":
			finished = true
			return {"text": "", "thinking": ""}
		return _parse_json_chunk_split(payload)
	return {"text": "", "thinking": ""}


func _parse_json_chunk_split(json_str: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(json_str) != OK:
		return {"text": "", "thinking": ""}
	var data = json.get_data()
	if not data is Dictionary:
		return {"text": "", "thinking": ""}
	
	var parts := {"text": "", "thinking": ""}
	match _provider:
		0, 3, 5:
			parts = _extract_openai_parts(data)
			_extract_openai_usage(data)
		1:
			parts = _extract_anthropic_parts(data)
			_extract_anthropic_usage(data)
		2:
			parts = _extract_gemini_parts(data)
			_extract_gemini_usage(data)
		4:
			if _is_ndjson:
				parts = _extract_ollama_ndjson_parts(data)
				_extract_ollama_ndjson_usage(data)
			else:
				parts = _extract_openai_parts(data)
				_extract_openai_usage(data)
	
	var delta_text := str(parts.get("text", ""))
	var delta_think := str(parts.get("thinking", ""))
	if not delta_text.is_empty():
		accumulated_text += delta_text
	if not delta_think.is_empty():
		accumulated_thinking += delta_think
	return {"text": delta_text, "thinking": delta_think}


func _split_inline_think_tags(piece: String) -> Dictionary:
	if piece.is_empty() and _tag_carry.is_empty():
		return {"text": "", "thinking": ""}
	var work := _tag_carry + piece
	_tag_carry = ""
	var out_text := ""
	var out_think := ""
	
	while not work.is_empty():
		if not _in_think_tag:
			var open_idx := work.find("<think>")
			if open_idx != -1:
				out_text += work.substr(0, open_idx)
				work = work.substr(open_idx + 7)
				_in_think_tag = true
			else:
				var carry_len := _trailing_tag_prefix_len(work, "<think>")
				if carry_len > 0:
					out_text += work.substr(0, work.length() - carry_len)
					_tag_carry = work.substr(work.length() - carry_len)
				else:
					out_text += work
				work = ""
		else:
			var close_idx := work.find("</think>")
			if close_idx != -1:
				out_think += work.substr(0, close_idx)
				work = work.substr(close_idx + 8)
				_in_think_tag = false
			else:
				var carry_len := _trailing_tag_prefix_len(work, "</think>")
				if carry_len > 0:
					out_think += work.substr(0, work.length() - carry_len)
					_tag_carry = work.substr(work.length() - carry_len)
				else:
					out_think += work
				work = ""
	return {"text": out_text, "thinking": out_think}


static func _trailing_tag_prefix_len(s: String, tag: String) -> int:
	var max_k := mini(s.length(), tag.length() - 1)
	for k in range(max_k, 0, -1):
		if s.ends_with(tag.substr(0, k)):
			return k
	return 0


func _extract_openai_parts(data: Dictionary) -> Dictionary:
	var out_text := ""
	var out_think := ""
	var choices = data.get("choices", [])
	if choices is Array and not choices.is_empty():
		var c0 = choices[0]
		if c0 is Dictionary:
			var delta = c0.get("delta", {})
			if delta is Dictionary:
				var rc = delta.get("reasoning_content", null)
				if rc is String:
					out_think += rc
				elif delta.get("reasoning", null) is String:
					out_think += str(delta["reasoning"])
				if delta.get("tool_calls") is Array:
					_accumulate_openai_tool_deltas(delta["tool_calls"])
				var content = delta.get("content", null)
				if content is String:
					var split := _split_inline_think_tags(content)
					out_text += str(split["text"])
					out_think += str(split["thinking"])
			var msg = c0.get("message", {})
			if msg is Dictionary:
				var m_rc = msg.get("reasoning_content", null)
				if m_rc is String:
					out_think += m_rc
				elif msg.get("reasoning", null) is String:
					out_think += str(msg["reasoning"])
				if msg.get("tool_calls") is Array:
					_accumulate_openai_tool_deltas(msg["tool_calls"])
				var m_content = msg.get("content", null)
				if m_content is String:
					var m_split := _split_inline_think_tags(m_content)
					out_text += str(m_split["text"])
					out_think += str(m_split["thinking"])
	return {"text": out_text, "thinking": out_think}


func _extract_openai_usage(data: Dictionary) -> void:
	var u = data.get("usage", null)
	if u is Dictionary:
		var p := int(u.get("prompt_tokens", usage["prompt_tokens"]))
		var c := int(u.get("completion_tokens", usage["completion_tokens"]))
		var t := int(u.get("total_tokens", p + c))
		usage = {"prompt_tokens": p, "completion_tokens": c, "total_tokens": t if t > 0 else p + c}


func _extract_anthropic_parts(data: Dictionary) -> Dictionary:
	var ev_type: String = str(data.get("type", _current_event))
	if ev_type == "content_block_delta":
		var delta = data.get("delta", {})
		if delta is Dictionary:
			var d_type := str(delta.get("type", ""))
			if d_type == "text_delta":
				return {"text": str(delta.get("text", "")), "thinking": ""}
			elif d_type == "thinking_delta":
				return {"text": "", "thinking": str(delta.get("thinking", ""))}
			elif d_type == "input_json_delta":
				var idx := int(data.get("index", 0))
				var entry := _ensure_indexed_tool_call(idx)
				entry["arg_str"] = str(entry["arg_str"]) + str(delta.get("partial_json", ""))
	elif ev_type == "content_block_start":
		var blk = data.get("content_block", {})
		if blk is Dictionary:
			var b_type := str(blk.get("type", ""))
			if b_type == "thinking":
				return {"text": "", "thinking": str(blk.get("thinking", ""))}
			elif b_type == "tool_use":
				var idx := int(data.get("index", _tool_calls_by_index.size()))
				var entry := _ensure_indexed_tool_call(idx)
				entry["id"] = str(blk.get("id", ""))
				entry["name"] = str(blk.get("name", ""))
				if blk.get("input") is Dictionary and not (blk["input"] as Dictionary).is_empty():
					entry["args_dict"] = blk["input"]
					entry["has_args_dict"] = true
	elif ev_type == "message_stop":
		finished = true
	return {"text": "", "thinking": ""}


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


func _extract_gemini_parts(data: Dictionary) -> Dictionary:
	var out_text := ""
	var out_think := ""
	var candidates = data.get("candidates", [])
	if candidates is Array and not candidates.is_empty():
		var c0 = candidates[0]
		if c0 is Dictionary:
			var content = c0.get("content", {})
			if content is Dictionary and content.get("parts") is Array:
				for p in content["parts"]:
					if p is Dictionary:
						if p.get("functionCall") is Dictionary:
							var fc: Dictionary = p["functionCall"]
							var tc_name := str(fc.get("name", "")).strip_edges()
							if not tc_name.is_empty():
								_direct_tool_calls.append(ToolAgent.normalize_tool_call_entry({
									"id": "gem_call_%d" % (_direct_tool_calls.size() + 1),
									"name": tc_name,
									"arguments": fc.get("args", {}),
									"thought_signature": str(p.get("thoughtSignature", "")),
								}, _direct_tool_calls.size()))
						elif p.has("text"):
							if bool(p.get("thought", false)):
								out_think += str(p["text"])
							else:
								out_text += str(p["text"])
	return {"text": out_text, "thinking": out_think}


func _extract_gemini_usage(data: Dictionary) -> void:
	var meta = data.get("usageMetadata", null)
	if meta is Dictionary:
		var p := int(meta.get("promptTokenCount", usage["prompt_tokens"]))
		var c := int(meta.get("candidatesTokenCount", usage["completion_tokens"]))
		var t := int(meta.get("totalTokenCount", p + c))
		usage = {"prompt_tokens": p, "completion_tokens": c, "total_tokens": t if t > 0 else p + c}


func _extract_ollama_ndjson_parts(data: Dictionary) -> Dictionary:
	if bool(data.get("done", false)):
		finished = true
	var out_text := ""
	var out_think := ""
	var msg = data.get("message", null)
	if msg is Dictionary:
		if msg.has("thinking") and msg["thinking"] is String:
			out_think += str(msg["thinking"])
		if msg.get("tool_calls") is Array:
			for tc in msg["tool_calls"]:
				if tc is Dictionary:
					var fn = tc.get("function", {})
					if fn is Dictionary and not str(fn.get("name", "")).is_empty():
						_direct_tool_calls.append(ToolAgent.normalize_tool_call_entry({
							"id": str(tc.get("id", "")),
							"name": str(fn.get("name", "")),
							"arguments": fn.get("arguments", {}),
						}, _direct_tool_calls.size()))
		if msg.has("content") and msg["content"] is String:
			var split := _split_inline_think_tags(str(msg["content"]))
			out_text += str(split["text"])
			out_think += str(split["thinking"])
	elif data.has("thinking") and data["thinking"] is String:
		out_think += str(data["thinking"])
	if msg == null and data.has("response"):
		var r_split := _split_inline_think_tags(str(data["response"]))
		out_text += str(r_split["text"])
		out_think += str(r_split["thinking"])
	return {"text": out_text, "thinking": out_think}


func _ensure_indexed_tool_call(idx: int) -> Dictionary:
	if not _tool_calls_by_index.has(idx):
		_tool_calls_by_index[idx] = {
			"id": "",
			"name": "",
			"arg_str": "",
			"args_dict": {},
			"has_args_dict": false,
		}
	return _tool_calls_by_index[idx]


func _accumulate_openai_tool_deltas(tc_list: Array) -> void:
	for tc in tc_list:
		if not tc is Dictionary:
			continue
		var idx := int(tc.get("index", 0))
		var entry := _ensure_indexed_tool_call(idx)
		var tc_id := str(tc.get("id", "")).strip_edges()
		if not tc_id.is_empty():
			entry["id"] = tc_id
		var fn = tc.get("function", null)
		if fn is Dictionary:
			var fn_name := str(fn.get("name", ""))
			if not fn_name.is_empty():
				entry["name"] = str(entry["name"]) + fn_name
			if fn.has("arguments"):
				var raw_args = fn["arguments"]
				if raw_args is Dictionary:
					entry["args_dict"] = raw_args
					entry["has_args_dict"] = true
				elif raw_args is String:
					entry["arg_str"] = str(entry["arg_str"]) + raw_args


func get_tool_calls() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var indices := _tool_calls_by_index.keys()
	indices.sort()
	for i in indices:
		var raw: Dictionary = _tool_calls_by_index[i]
		var name_str := str(raw.get("name", "")).strip_edges()
		if name_str.is_empty():
			continue
		var args_source: Variant = raw.get("args_dict", {}) if bool(raw.get("has_args_dict", false)) else str(raw.get("arg_str", ""))
		result.append(ToolAgent.normalize_tool_call_entry({
			"id": str(raw.get("id", "")),
			"name": name_str,
			"arguments": args_source,
		}, result.size()))
	for d_call in _direct_tool_calls:
		if not str(d_call.get("name", "")).is_empty():
			result.append(d_call.duplicate(true))
	return result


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
