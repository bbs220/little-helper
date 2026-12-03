@tool
extends RefCounted

## Converts raw LLM Markdown replies into clean Godot RichTextLabel BBCode while extracting fenced code blocks.

static var _link_regex: RegEx = null
static var _autolink_regex: RegEx = null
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
static var _table_sep_regex: RegEx = null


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

	var i := 0
	while i < lines.size():
		var line := lines[i]
		var trimmed := line.strip_edges()
		if not in_fence:
			if trimmed.begins_with("```") or trimmed.begins_with("~~~"):
				_flush_prose_segment(prose_lines, segments)
				in_fence = true
				var ch := trimmed.substr(0, 1)
				var run_len := 3
				while run_len < trimmed.length() and trimmed.substr(run_len, 1) == ch:
					run_len += 1
				fence_marker = ch.repeat(run_len)
				fence_lang = trimmed.substr(run_len).strip_edges()
				fence_lines.clear()
				i += 1
				continue
			if i + 1 < lines.size() and _is_table_start(line, lines[i + 1]):
				var table_res := _consume_table_bbcode(lines, i)
				prose_lines.append(str(table_res["bbcode"]))
				i = int(table_res["next_index"])
				continue
			prose_lines.append(_render_block_line(line))
		else:
			if trimmed.begins_with(fence_marker) and trimmed.substr(fence_marker.length()).strip_edges().is_empty():
				_append_code_segment(fence_lang, fence_lines, start_block_idx, code_blocks, segments)
				in_fence = false
				fence_lang = ""
				fence_lines.clear()
			else:
				fence_lines.append(line)
		i += 1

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
		var depth := 0
		var q := trimmed
		while q.begins_with(">"):
			depth += 1
			q = q.substr(1).strip_edges()
		var bars := "[color=#6a7788]┃[/color] ".repeat(mini(depth, 4))
		return "%s[i][color=#b4c0cf]%s[/color][/i]" % [bars, _render_inline(q)]
	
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
	# Replace inline `code` / ``code`` spans with placeholders first so **bold** / *italic* / [links]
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
		var tick_len := 1
		while tick_start + tick_len < n and text.unicode_at(tick_start + tick_len) == 96:
			tick_len += 1
		var close_marker := "`".repeat(tick_len)
		var tick_end := text.find(close_marker, tick_start + tick_len)
		while tick_end != -1 and tick_end + tick_len < n and text.unicode_at(tick_end + tick_len) == 96:
			# Skip longer backtick runs when looking for an exact tick_len closer
			var run_end := tick_end + tick_len
			while run_end < n and text.unicode_at(run_end) == 96:
				run_end += 1
			tick_end = text.find(close_marker, run_end)
		if tick_end == -1:
			rebuilt += text.substr(pos, tick_start + tick_len - pos)
			pos = tick_start + tick_len
			continue
		if tick_start > pos:
			rebuilt += text.substr(pos, tick_start - pos)
		var code_span := text.substr(tick_start + tick_len, tick_end - tick_start - tick_len)
		if tick_len > 1 and code_span.length() >= 2 and code_span.begins_with(" ") and code_span.ends_with(" "):
			code_span = code_span.substr(1, code_span.length() - 2)
		var token := "\u001aLH_CODE_%d\u001a" % placeholders.size()
		placeholders.append("[color=#93d4ff][code]%s[/code][/color]" % _escape_bbcode(code_span))
		rebuilt += token
		pos = tick_end + tick_len

	var out := _render_prose_segment(rebuilt)
	for i in range(placeholders.size()):
		out = out.replace("\u001aLH_CODE_%d\u001a" % i, placeholders[i])
	return out


static func _render_prose_segment(segment: String) -> String:
	if segment.is_empty():
		return ""
	# Convert <https://...> autolinks to [url](url) before matching [label](url),
	# and decode common LLM HTML entities (&nbsp;, <br>, &lt;, &gt;, &amp;, etc.)
	var normalized := _decode_html_entities(_autolink_regex.sub(segment, "[$1]($1)", true))
	# Parse [label](url) links before escaping '['
	var out := ""
	var cursor := 0
	var matches := _link_regex.search_all(normalized)
	for m in matches:
		var start := m.get_start()
		var end := m.get_end()
		if start > cursor:
			out += _apply_emphasis(_escape_bbcode(normalized.substr(cursor, start - cursor)))
		var label := _apply_emphasis(_escape_bbcode(m.get_string(1)))
		var url := _escape_bbcode(m.get_string(2).strip_edges())
		out += "[url=%s][color=#66ccff]%s[/color][/url]" % [url, label]
		cursor = end
	if cursor < normalized.length():
		out += _apply_emphasis(_escape_bbcode(normalized.substr(cursor)))
	return out


static func _decode_html_entities(text: String) -> String:
	if not text.contains("&") and not text.contains("<br"):
		return text
	return (text
		.replace("<br />", "\n")
		.replace("<br/>", "\n")
		.replace("<br>", "\n")
		.replace("&nbsp;", "\u00a0")
		.replace("&lt;", "<")
		.replace("&gt;", ">")
		.replace("&quot;", "\"")
		.replace("&#39;", "'")
		.replace("&amp;", "&"))


static func _apply_emphasis(escaped_text: String) -> String:
	var res := escaped_text
	res = _bold_italic_regex.sub(res, "[b][i]$1[/i][/b]", true)
	res = _bold_regex.sub(res, "[b]$1[/b]", true)
	res = _bold_under_regex.sub(res, "[b]$1[/b]", true)
	res = _italic_star_regex.sub(res, "[i]$1[/i]", true)
	res = _italic_under_regex.sub(res, "[i]$1[/i]", true)
	res = _strike_regex.sub(res, "[s]$1[/s]", true)
	return res


static func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")


static func _is_table_start(header_line: String, sep_line: String) -> bool:
	var h := header_line.strip_edges()
	var s := sep_line.strip_edges()
	if not h.contains("|") or not s.contains("-"):
		return false
	return _table_sep_regex.search(s) != null


static func _consume_table_bbcode(lines: PackedStringArray, start_idx: int) -> Dictionary:
	var header_cells := _split_table_row(lines[start_idx])
	var sep_cells := _split_table_row(lines[start_idx + 1])
	var col_count := maxi(header_cells.size(), 1)
	var aligns: Array[String] = []
	for c in range(col_count):
		var raw_sep := sep_cells[c].strip_edges() if c < sep_cells.size() else "---"
		if raw_sep.begins_with(":") and raw_sep.ends_with(":"):
			aligns.append("center")
		elif raw_sep.ends_with(":"):
			aligns.append("right")
		else:
			aligns.append("left")

	var out: Array[String] = ["[table=%d]" % col_count]
	for c in range(col_count):
		var cell_txt := _render_inline(header_cells[c] if c < header_cells.size() else "")
		var aligned := _wrap_table_align(cell_txt, aligns[c])
		out.append("[cell bg=#1d2533 border=#364254 padding=8,4,8,4][b][color=#99ddff]%s[/color][/b][/cell]" % aligned)

	var idx := start_idx + 2
	var row_num := 0
	while idx < lines.size():
		var t := lines[idx].strip_edges()
		if t.is_empty() or not t.contains("|") or t.begins_with("```") or t.begins_with("~~~"):
			break
		var row_cells := _split_table_row(lines[idx])
		var bg_hex := "#151a22" if (row_num % 2 == 0) else "#19202a"
		for c in range(col_count):
			var cell_txt := _render_inline(row_cells[c] if c < row_cells.size() else "")
			var aligned := _wrap_table_align(cell_txt, aligns[c])
			out.append("[cell bg=%s border=#2a3342 padding=8,4,8,4]%s[/cell]" % [bg_hex, aligned])
		row_num += 1
		idx += 1

	out.append("[/table]")
	return {"bbcode": "".join(out), "next_index": idx}


static func _wrap_table_align(bbcode: String, align: String) -> String:
	if align == "center":
		return "[center]%s[/center]" % bbcode
	if align == "right":
		return "[right]%s[/right]" % bbcode
	return bbcode


static func _split_table_row(line: String) -> Array[String]:
	var s := line.strip_edges()
	if s.begins_with("|"):
		s = s.substr(1)
	if s.ends_with("|") and not s.ends_with("\\|"):
		s = s.substr(0, s.length() - 1)
	var cells: Array[String] = []
	var cur := ""
	var in_ticks := false
	var i := 0
	while i < s.length():
		var ch := s.substr(i, 1)
		if ch == "\\" and i + 1 < s.length() and s.substr(i + 1, 1) == "|":
			cur += "|"
			i += 2
			continue
		if ch == "`":
			in_ticks = not in_ticks
			cur += ch
		elif ch == "|" and not in_ticks:
			cells.append(cur.strip_edges())
			cur = ""
		else:
			cur += ch
		i += 1
	cells.append(cur.strip_edges())
	return cells


static func _ensure_regexes() -> void:
	if _link_regex != null:
		return
	_link_regex = RegEx.new()
	_link_regex.compile("\\[([^\\]\\n]+)\\]\\(((?:[^()\\s]+|\\([^()\\s]*\\))+)\\)")
	_autolink_regex = RegEx.new()
	_autolink_regex.compile("<(https?://[^>\\s]+)>")
	_bold_italic_regex = RegEx.new()
	_bold_italic_regex.compile("(?:\\*\\*\\*|___)([^\\n]+?)(?:\\*\\*\\*|___)")
	_bold_regex = RegEx.new()
	_bold_regex.compile("\\*\\*(?!\\*)([^\\n]+?)(?<!\\*)\\*\\*")
	_bold_under_regex = RegEx.new()
	_bold_under_regex.compile("(?<![A-Za-z0-9_])__(?!\\s|_)([^\\n]+?)(?<!\\s|_)__(?![A-Za-z0-9_])")
	_italic_star_regex = RegEx.new()
	_italic_star_regex.compile("(?<!\\*)\\*(?!\\s)([^\\*\\n]+?)(?<!\\s)\\*(?!\\*)")
	_italic_under_regex = RegEx.new()
	_italic_under_regex.compile("(?<![A-Za-z0-9_])_(?!\\s|_)([^_\\n]+?)(?<!\\s|_)_(?![A-Za-z0-9_])")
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
	_table_sep_regex = RegEx.new()
	_table_sep_regex.compile("^\\|?(?:\\s*:?-{3,}:?\\s*\\|)+\\s*(?::?-{3,}:?\\s*\\|?)?$")
