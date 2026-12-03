@tool
extends RefCounted

## Converts raw LLM Markdown replies into clean Godot RichTextLabel BBCode while extracting fenced code blocks.

static var _link_regex: RegEx = null
static var _bold_italic_regex: RegEx = null
static var _bold_regex: RegEx = null
static var _bold_under_regex: RegEx = null
static var _italic_star_regex: RegEx = null
static var _italic_under_regex: RegEx = null
static var _strike_regex: RegEx = null
static var _heading_regex: RegEx = null
static var _ul_regex: RegEx = null
static var _ol_regex: RegEx = null
static var _hr_regex: RegEx = null


static func render_segments(md_text: String, start_block_idx: int = 0) -> Dictionary:
	_ensure_regexes()
	var normalized := md_text.replace("\r\n", "\n")
	var lines := normalized.split("\n")
	var segments: Array[Dictionary] = []
	var prose_lines: Array[String] = []
	var code_blocks: Array[String] = []
	
	var in_fence := false
	var fence_marker := "```"
	var fence_lang := ""
	var fence_lines: Array[String] = []
	
	for line in lines:
		var trimmed := line.strip_edges()
		if not in_fence:
			if trimmed.begins_with("```") or trimmed.begins_with("~~~"):
				_flush_prose_segment(prose_lines, segments)
				in_fence = true
				fence_marker = trimmed.substr(0, 3)
				fence_lang = trimmed.substr(3).strip_edges()
				fence_lines.clear()
				continue
			prose_lines.append(_render_block_line(line))
		else:
			if trimmed.begins_with(fence_marker):
				_append_code_segment(fence_lang, fence_lines, start_block_idx, code_blocks, segments)
				in_fence = false
				fence_lang = ""
				fence_lines.clear()
			else:
				fence_lines.append(line)
	
	if in_fence:
		_append_code_segment(fence_lang, fence_lines, start_block_idx, code_blocks, segments)
	else:
		_flush_prose_segment(prose_lines, segments)
	
	return {
		"segments": segments,
		"code_blocks": code_blocks,
	}


static func render(md_text: String, start_block_idx: int = 0) -> Dictionary:
	var seg_res := render_segments(md_text, start_block_idx)
	var parts: Array[String] = []
	for seg in seg_res.get("segments", []):
		if seg.get("type") == "prose":
			parts.append(str(seg.get("bbcode", "")))
		else:
			var idx := int(seg.get("block_idx", 0))
			var lang := str(seg.get("lang", ""))
			var header := "[color=#7fa1c3][font_size=11]%s[/font_size][/color]\n" % _escape_bbcode(lang) if not lang.is_empty() else ""
			var code_box := "%s[code]%s[/code]" % [header, _escape_bbcode(str(seg.get("code", "")))]
			var action_bar := "[color=#888888]Actions:[/color] [url=copy:%d][color=#66ccff][lb]Copy][/color][/url]  |  [url=apply:%d][color=#66ffaa][lb]Apply to Script][/color][/url]  |  [url=new_script:%d][color=#ffcc66][lb]Save as File][/color][/url]" % [idx, idx, idx]
			parts.append("%s\n%s" % [code_box, action_bar])
	return {
		"bbcode": "\n".join(parts).strip_edges(),
		"code_blocks": seg_res.get("code_blocks", []),
	}


static func _flush_prose_segment(prose_lines: Array[String], segments: Array[Dictionary]) -> void:
	if prose_lines.is_empty():
		return
	var joined := "\n".join(prose_lines).strip_edges()
	prose_lines.clear()
	if not joined.is_empty():
		segments.append({"type": "prose", "bbcode": joined})


static func _append_code_segment(lang: String, code_lines: Array[String], start_block_idx: int, code_blocks: Array[String], segments: Array[Dictionary]) -> void:
	var raw_code := "\n".join(code_lines).strip_edges()
	var block_idx := start_block_idx + code_blocks.size()
	code_blocks.append(raw_code)
	segments.append({
		"type": "code",
		"lang": lang,
		"code": raw_code,
		"block_idx": block_idx,
	})


static func _render_block_line(line: String) -> String:
	var trimmed := line.strip_edges()
	if trimmed.is_empty():
		return ""
	
	if _hr_regex.search(trimmed):
		return "[color=#444c5c]────────────────────[/color]"
	
	var hm := _heading_regex.search(line)
	if hm:
		var level := hm.get_string(1).length()
		var body := _render_inline(hm.get_string(2).strip_edges())
		if level == 1:
			return "[font_size=17][b][color=#99ddff]%s[/color][/b][/font_size]" % body
		elif level == 2:
			return "[font_size=15][b][color=#99ddff]%s[/color][/b][/font_size]" % body
		return "[b][color=#b8e6ff]%s[/color][/b]" % body
	
	if trimmed.begins_with(">"):
		var quote_body := trimmed.substr(1).strip_edges()
		return "[color=#6a7788]┃[/color] [i][color=#b4c0cf]%s[/color][/i]" % _render_inline(quote_body)
	
	var ulm := _ul_regex.search(line)
	if ulm:
		var indent_len := ulm.get_string(1).replace("\t", "  ").length()
		var level := mini(indent_len / 2, 4)
		var indent_str := "   ".repeat(level)
		return "%s• %s" % [indent_str, _render_inline(ulm.get_string(2))]
	
	var olm := _ol_regex.search(line)
	if olm:
		var indent_prefix := "  " if olm.get_string(1).length() >= 2 else ""
		return "%s[b][color=#88bbff]%s.[/color][/b] %s" % [indent_prefix, olm.get_string(2), _render_inline(olm.get_string(3))]
	
	return _render_inline(line)


static func _render_inline(text: String) -> String:
	if text.is_empty():
		return ""
	# Replace inline `code` spans with placeholders first so **bold** / *italic* / [links]
	# still match across inline code (e.g. **`Player` script**), while keeping code contents raw.
	var placeholders: Array[String] = []
	var rebuilt := ""
	var pos := 0
	var n := text.length()
	while pos < n:
		var tick_start := text.find("`", pos)
		if tick_start == -1:
			rebuilt += text.substr(pos)
			break
		var tick_end := text.find("`", tick_start + 1)
		if tick_end == -1:
			rebuilt += text.substr(pos)
			break
		if tick_start > pos:
			rebuilt += text.substr(pos, tick_start - pos)
		var code_span := text.substr(tick_start + 1, tick_end - tick_start - 1)
		var token := "\u001aLH_CODE_%d\u001a" % placeholders.size()
		placeholders.append("[color=#93d4ff][code]%s[/code][/color]" % _escape_bbcode(code_span))
		rebuilt += token
		pos = tick_end + 1

	var out := _render_prose_segment(rebuilt)
	for i in range(placeholders.size()):
		out = out.replace("\u001aLH_CODE_%d\u001a" % i, placeholders[i])
	return out


static func _render_prose_segment(segment: String) -> String:
	if segment.is_empty():
		return ""
	# Parse [label](url) links before escaping '['
	var out := ""
	var cursor := 0
	var matches := _link_regex.search_all(segment)
	for m in matches:
		var start := m.get_start()
		var end := m.get_end()
		if start > cursor:
			out += _apply_emphasis(_escape_bbcode(segment.substr(cursor, start - cursor)))
		var label := _apply_emphasis(_escape_bbcode(m.get_string(1)))
		var url := _escape_bbcode(m.get_string(2).strip_edges())
		out += "[url=%s][color=#66ccff]%s[/color][/url]" % [url, label]
		cursor = end
	if cursor < segment.length():
		out += _apply_emphasis(_escape_bbcode(segment.substr(cursor)))
	return out


static func _apply_emphasis(escaped_text: String) -> String:
	var res := escaped_text
	res = _bold_italic_regex.sub(res, "[b][i]$1[/i][/b]", true)
	res = _bold_regex.sub(res, "[b]$1[/b]", true)
	res = _bold_under_regex.sub(res, "$1[b]$2[/b]", true)
	res = _italic_star_regex.sub(res, "[i]$1[/i]", true)
	res = _italic_under_regex.sub(res, "$1[i]$2[/i]", true)
	res = _strike_regex.sub(res, "[s]$1[/s]", true)
	return res


static func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")


static func _ensure_regexes() -> void:
	if _link_regex != null:
		return
	_link_regex = RegEx.new()
	_link_regex.compile("\\[([^\\]\\n]+)\\]\\(([^)\\s]+)\\)")
	_bold_italic_regex = RegEx.new()
	_bold_italic_regex.compile("\\*\\*\\*([^\\n]+?)\\*\\*\\*")
	_bold_regex = RegEx.new()
	_bold_regex.compile("\\*\\*(?!\\*)([^\\n]+?)(?<!\\*)\\*\\*")
	_bold_under_regex = RegEx.new()
	_bold_under_regex.compile("(^|[\\s(])__(?!\\s)([^_\\n]+?)(?<!\\s)__(?=$|[\\s.,:;!?)])")
	_italic_star_regex = RegEx.new()
	_italic_star_regex.compile("(?<!\\*)\\*(?!\\s)([^\\*\\n]+?)(?<!\\s)\\*(?!\\*)")
	_italic_under_regex = RegEx.new()
	_italic_under_regex.compile("(^|[\\s(])_(?!\\s)([^_\\n]+?)(?<!\\s)_(?=$|[\\s.,:;!?)])")
	_strike_regex = RegEx.new()
	_strike_regex.compile("~~([^\\n]+?)~~")
	_heading_regex = RegEx.new()
	_heading_regex.compile("^\\s{0,3}(#{1,6})\\s+(.*)$")
	_ul_regex = RegEx.new()
	_ul_regex.compile("^(\\s*)[-*+]\\s+(.*)$")
	_ol_regex = RegEx.new()
	_ol_regex.compile("^(\\s*)(\\d+)\\.\\s+(.*)$")
	_hr_regex = RegEx.new()
	_hr_regex.compile("^([-*_])(?:\\s*\\1){2,}$")
