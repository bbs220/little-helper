@tool
extends RefCounted

## Builds left-aligned AI cards, right-aligned user bubbles, and centered system notice rows for ChatScroll/MessageList.

const IconLoader = preload("res://addons/LittleHelper/src/ui/icon_loader.gd")
const AgentWidgets = preload("res://addons/LittleHelper/src/ui/agent_widgets.gd")
const CodeCardBuilder = preload("res://addons/LittleHelper/src/ui/code_card_builder.gd")
const MASCOT_ICON_PATH := "res://addons/LittleHelper/icon.svg"
const _MONTH_NAMES := ["", "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]


static func create_turn_row(
	turn_idx: int,
	turn: Dictionary,
	formatted_body: String,
	avail_width: float,
	theme_colors: Dictionary,
	icons: RefCounted,
	host: Control,
	meta_cb: Callable,
	edit_cb: Callable,
	retry_cb: Callable,
	copy_cb: Callable,
	segments: Array = [],
	show_timestamps: bool = true,
	starter_cb: Callable = Callable()
) -> Control:
	var sender: String = str(turn.get("sender", "LittleHelper"))
	var show_actions: bool = bool(turn.get("show_actions", false))
	var is_greeting: bool = bool(turn.get("is_greeting", false))
	
	if sender == "LittleHelper" and not show_actions and not is_greeting:
		return _create_notice_row(formatted_body, str(turn.get("raw_copy", formatted_body)), avail_width, theme_colors, meta_cb)
	if sender == "You":
		return _create_user_row(turn_idx, turn, formatted_body, avail_width, theme_colors, icons, host, meta_cb, edit_cb, copy_cb, show_timestamps)
	return _create_ai_row(turn_idx, turn, formatted_body, theme_colors, icons, host, meta_cb, retry_cb, copy_cb, segments, show_timestamps, starter_cb)


static func refresh_row_timestamp(row: Control, show_timestamps: bool, now_ts: int = -1) -> void:
	if not is_instance_valid(row):
		return
	var ts_btn := row.find_child("TimestampButton", true, false) as Button
	if not is_instance_valid(ts_btn):
		return
	var unix_ts := int(ts_btn.get_meta("unix_timestamp", 0))
	ts_btn.visible = show_timestamps and unix_ts > 0
	if ts_btn.visible and not bool(ts_btn.get_meta("show_full_ts", false)):
		ts_btn.text = format_relative_timestamp(unix_ts, now_ts)


static func format_relative_timestamp(unix_ts: int, now_ts: int = -1) -> String:
	if unix_ts <= 0:
		return ""
	var cur := now_ts if now_ts >= 0 else int(Time.get_unix_time_from_system())
	var diff := maxi(cur - unix_ts, 0)
	if diff < 2:
		return "just now"
	if diff < 60:
		return "%ds ago" % diff
	if diff < 3600:
		return "%dm ago" % int(diff / 60)
	if diff < 86400:
		return "%dh ago" % int(diff / 3600)
	return "%dd ago" % int(diff / 86400)


static func format_full_timestamp(unix_ts: int) -> String:
	if unix_ts <= 0:
		return ""
	var bias_min := int(Time.get_time_zone_from_system().get("bias", 0))
	var dt := Time.get_datetime_dict_from_unix_time(unix_ts + bias_min * 60)
	var month_idx := clampi(int(dt.get("month", 1)), 1, 12)
	var day := int(dt.get("day", 1))
	var hour24 := int(dt.get("hour", 0))
	var minute := int(dt.get("minute", 0))
	var ampm := "AM" if hour24 < 12 else "PM"
	var hour12 := hour24 % 12
	if hour12 == 0:
		hour12 = 12
	return "%s %d%s at %d:%02d %s" % [_MONTH_NAMES[month_idx], day, _ordinal_suffix(day), hour12, minute, ampm]


static func _ordinal_suffix(day: int) -> String:
	var mod100 := day % 100
	if mod100 >= 11 and mod100 <= 13:
		return "th"
	match day % 10:
		1: return "st"
		2: return "nd"
		3: return "rd"
		_: return "th"


static func update_row_width(row: Control, avail_width: float) -> void:
	if not is_instance_valid(row) or not row.has_meta("bubble_kind"):
		return
	var kind: String = str(row.get_meta("bubble_kind"))
	if kind != "user":
		return
	var rtl: RichTextLabel = row.get_meta("body_rtl", null)
	if not is_instance_valid(rtl):
		return
	var plain: String = str(row.get_meta("raw_text", ""))
	_apply_user_wrapping(rtl, plain, avail_width)


static func _create_user_row(
	turn_idx: int,
	turn: Dictionary,
	formatted_body: String,
	avail_width: float,
	theme_colors: Dictionary,
	icons: RefCounted,
	_host: Control,
	meta_cb: Callable,
	edit_cb: Callable,
	copy_cb: Callable,
	show_timestamps: bool = true
) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "UserTurn_%d" % turn_idx
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_END
	row.set_meta("bubble_kind", "user")
	
	var left_spacer := Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_spacer.size_flags_stretch_ratio = 0.22
	left_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(left_spacer)
	
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_SHRINK_END
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)
	
	var bubble := PanelContainer.new()
	bubble.name = "UserBubble"
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_END
	bubble.add_theme_stylebox_override("panel", _make_user_bubble_style(theme_colors))
	col.add_child(bubble)
	
	var rtl := _make_body_rtl(formatted_body.strip_edges(), meta_cb)
	var raw_text: String = str(turn.get("message", "")).strip_edges()
	row.set_meta("body_rtl", rtl)
	row.set_meta("raw_text", raw_text)
	_apply_user_wrapping(rtl, raw_text, avail_width)
	bubble.add_child(rtl)
	
	if bool(turn.get("show_actions", false)):
		var actions := HBoxContainer.new()
		actions.alignment = BoxContainer.ALIGNMENT_END
		actions.add_theme_constant_override("separation", 2)
		var user_tint := Color(0.72, 0.78, 0.86, 0.60)
		var unix_ts := int(turn.get("timestamp", 0))
		if unix_ts > 0:
			actions.add_child(_make_timestamp_button(unix_ts, user_tint, show_timestamps))
		actions.add_child(_make_ghost_icon_button("Edit & resend", IconLoader.EDIT_SVG, user_tint, icons, edit_cb.bind(turn_idx)))
		actions.add_child(_make_ghost_icon_button("Copy message", IconLoader.COPY_SVG, user_tint, icons, copy_cb.bind(turn_idx)))
		col.add_child(actions)
	
	return row


static func create_streaming_ai_row(theme_colors: Dictionary, meta_cb: Callable, show_thinking: bool = false) -> Dictionary:
	var shell := _create_ai_shell("AiStreamingTurn", theme_colors)
	var row: HBoxContainer = shell["row"]
	var col: VBoxContainer = shell["col"]
	var vbox: VBoxContainer = shell["vbox"]
	
	if show_thinking:
		col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	
	var dots_row := AgentWidgets.create_thinking_dots_row(theme_colors)
	dots_row.visible = show_thinking
	vbox.add_child(dots_row)
	
	var tools_ui := create_tools_log_block([], theme_colors, true)
	var tools_box: Control = tools_ui["container"]
	tools_box.visible = false
	vbox.add_child(tools_box)
	
	var think_ui := create_thinking_block("", theme_colors, false)
	var think_box: Control = think_ui["container"]
	think_box.visible = false
	vbox.add_child(think_box)
	
	var rtl := _make_body_rtl("", meta_cb)
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.add_theme_constant_override("line_separation", 2)
	rtl.visible = not show_thinking
	vbox.add_child(rtl)
	return {"row": row, "col": col, "vbox": vbox, "rtl": rtl, "dots": dots_row, "think": think_ui, "tools": tools_ui}


static func create_thinking_block(thinking_text: String, theme_colors: Dictionary, expanded: bool = false) -> Dictionary:
	return AgentWidgets.create_thinking_block(thinking_text, theme_colors, expanded)


static func create_tools_log_block(summaries: Array[String], theme_colors: Dictionary, expanded: bool = false) -> Dictionary:
	return AgentWidgets.create_tools_log_block(summaries, theme_colors, expanded)


static func format_tool_summaries_bbcode(summaries: Array[String]) -> String:
	return AgentWidgets.format_tool_summaries_bbcode(summaries)


static func create_tool_confirmation_card(tool_name: String, summary: String, args: Dictionary, is_high_risk: bool, theme_colors: Dictionary, resolve_cb: Callable) -> PanelContainer:
	return AgentWidgets.create_tool_confirmation_card(tool_name, summary, args, is_high_risk, theme_colors, resolve_cb)


static func set_thinking_block_expanded(think_ui: Dictionary, expanded: bool, title_override: String = "") -> void:
	AgentWidgets.set_thinking_block_expanded(think_ui, expanded, title_override)


static func start_thinking_wave(dots_row: Control) -> Tween:
	return AgentWidgets.start_thinking_wave(dots_row)


static func stop_thinking_wave(dots_row: Control) -> void:
	AgentWidgets.stop_thinking_wave(dots_row)


static func _create_ai_shell(row_name: String, theme_colors: Dictionary) -> Dictionary:
	var row := HBoxContainer.new()
	row.name = row_name
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.set_meta("bubble_kind", "ai")
	
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 0.94
	col.add_theme_constant_override("separation", 3)
	row.add_child(col)
	
	var bubble := PanelContainer.new()
	bubble.name = "AiBubble"
	bubble.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bubble.add_theme_stylebox_override("panel", _make_ai_bubble_style(theme_colors))
	col.add_child(bubble)
	
	var right_spacer := Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_spacer.size_flags_stretch_ratio = 0.06
	right_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(right_spacer)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	bubble.add_child(vbox)
	
	return {"row": row, "col": col, "vbox": vbox}


static func _create_ai_row(
	turn_idx: int,
	turn: Dictionary,
	formatted_body: String,
	theme_colors: Dictionary,
	icons: RefCounted,
	_host: Control,
	meta_cb: Callable,
	retry_cb: Callable,
	copy_cb: Callable,
	segments: Array = [],
	show_timestamps: bool = true,
	starter_cb: Callable = Callable()
) -> HBoxContainer:
	var shell := _create_ai_shell("AiTurn_%d" % turn_idx, theme_colors)
	var row: HBoxContainer = shell["row"]
	var col: VBoxContainer = shell["col"]
	var vbox: VBoxContainer = shell["vbox"]
	
	var tool_summaries: Array[String] = []
	for item in turn.get("tool_summaries", []):
		var ts := str(item).strip_edges()
		if not ts.is_empty():
			tool_summaries.append(ts)
	if not tool_summaries.is_empty():
		var tools_ui := create_tools_log_block(tool_summaries, theme_colors, false)
		vbox.add_child(tools_ui["container"])
	
	var thinking_text := str(turn.get("thinking", "")).strip_edges()
	if not thinking_text.is_empty():
		var think_ui := create_thinking_block(thinking_text, theme_colors, false)
		vbox.add_child(think_ui["container"])
	
	if not segments.is_empty():
		for seg in segments:
			if str(seg.get("type", "")) == "code":
				vbox.add_child(CodeCardBuilder.make_code_card(
					str(seg.get("lang", "")),
					str(seg.get("code", "")),
					int(seg.get("block_idx", 0)),
					theme_colors,
					icons,
					meta_cb
				))
			else:
				var prose_rtl := _make_body_rtl(str(seg.get("bbcode", "")).strip_edges(), meta_cb)
				prose_rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				prose_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				prose_rtl.add_theme_constant_override("line_separation", 2)
				vbox.add_child(prose_rtl)
	else:
		var rtl := _make_body_rtl(formatted_body.strip_edges(), meta_cb)
		rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rtl.add_theme_constant_override("line_separation", 2)
		vbox.add_child(rtl)
	
	if bool(turn.get("show_actions", false)):
		var actions := HBoxContainer.new()
		actions.alignment = BoxContainer.ALIGNMENT_BEGIN
		actions.add_theme_constant_override("separation", 2)
		var bot_tint := Color(0.68, 0.76, 0.86, 0.60)
		var has_retry := not str(turn.get("retry_prompt", "")).is_empty()
		if has_retry:
			actions.add_child(_make_ghost_icon_button("Retry response", IconLoader.CIRCLE_ARROW_SVG, bot_tint, icons, retry_cb.bind(turn_idx)))
		actions.add_child(_make_ghost_icon_button("Copy message", IconLoader.COPY_SVG, bot_tint, icons, copy_cb.bind(turn_idx)))
		var ckpt_id := int(turn.get("checkpoint_id", -1))
		if ckpt_id >= 0 and meta_cb.is_valid():
			var ckpt_count := int(turn.get("checkpoint_count", 1))
			var is_reverted := bool(turn.get("checkpoint_reverted", false))
			var rev_btn := Button.new()
			rev_btn.name = "RevertTurnBtn"
			rev_btn.flat = true
			rev_btn.disabled = is_reverted
			rev_btn.mouse_default_cursor_shape = Control.CURSOR_ARROW if is_reverted else Control.CURSOR_POINTING_HAND
			rev_btn.text = "Reverted" if is_reverted else ("Revert Turn (%d)" % ckpt_count)
			rev_btn.tooltip_text = "Already reverted" if is_reverted else "Revert %d script file(s) modified during this turn" % ckpt_count
			rev_btn.add_theme_font_size_override("font_size", 11)
			rev_btn.add_theme_color_override("font_color", Color(0.55, 0.62, 0.70, 0.55) if is_reverted else Color(1.0, 0.78, 0.42, 0.90))
			rev_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.90, 0.65, 1.0))
			rev_btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.62, 0.70, 0.55))
			rev_btn.pressed.connect(func(): meta_cb.call("revert_turn:%d:%d" % [turn_idx, ckpt_id]))
			actions.add_child(rev_btn)
		var unix_ts := int(turn.get("timestamp", 0))
		if unix_ts > 0:
			actions.add_child(_make_timestamp_button(unix_ts, bot_tint, show_timestamps))
		col.add_child(actions)
	elif bool(turn.get("is_greeting", false)) and starter_cb.is_valid():
		col.add_child(_make_starter_chips(theme_colors, icons, starter_cb))
	
	return row


static func _make_starter_chips(theme_colors: Dictionary, icons: RefCounted, starter_cb: Callable) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.name = "StarterChips"
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	
	var bg: Color = theme_colors.get("bg", Color(0.18, 0.21, 0.25, 1.0))
	var dark_1: Color = theme_colors.get("dark_1", Color(0.14, 0.16, 0.20, 1.0))
	var border: Color = theme_colors.get("border", Color(0.28, 0.32, 0.39, 1.0))
	var accent: Color = theme_colors.get("accent", Color(0.35, 0.62, 0.95, 1.0))
	
	var normal_sb := StyleBoxFlat.new()
	normal_sb.bg_color = bg.lerp(dark_1, 0.35)
	normal_sb.border_color = Color(border.r, border.g, border.b, 0.45)
	normal_sb.set_border_width_all(1)
	normal_sb.set_corner_radius_all(12)
	normal_sb.content_margin_left = 10
	normal_sb.content_margin_right = 10
	normal_sb.content_margin_top = 4
	normal_sb.content_margin_bottom = 4
	
	var hover_sb := normal_sb.duplicate()
	hover_sb.bg_color = bg.lerp(accent, 0.20)
	hover_sb.border_color = Color(accent.r, accent.g, accent.b, 0.70)
	
	var chips := [
		{"label": "Explain @script", "prompt": "Explain what @script does and suggest improvements", "svg": IconLoader.SCRIPT_SVG},
		{"label": "Inspect @tree", "prompt": "Inspect @tree and summarize the scene structure", "svg": IconLoader.TREE_SVG},
		{"label": "Check @logs", "prompt": "Check @logs for any errors or warnings and explain how to fix them", "svg": IconLoader.TERMINAL_SVG},
		{"label": "/help", "prompt": "/help", "svg": IconLoader.BOLT_SVG},
	]
	for item in chips:
		var btn := Button.new()
		btn.text = item["label"]
		btn.tooltip_text = item["prompt"]
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_font_size_override("font_size", 11)
		btn.add_theme_color_override("font_color", Color(0.80, 0.86, 0.94, 0.92))
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("icon_normal_color", Color(0.55, 0.80, 0.98, 0.90))
		btn.add_theme_color_override("icon_hover_color", Color.WHITE)
		btn.add_theme_stylebox_override("normal", normal_sb)
		btn.add_theme_stylebox_override("hover", hover_sb)
		btn.add_theme_stylebox_override("pressed", hover_sb)
		btn.add_theme_stylebox_override("focus", hover_sb)
		if icons and icons.has_method("get_svg_icon"):
			var tex: Texture2D = icons.get_svg_icon(item["svg"], 12)
			if tex:
				btn.icon = tex
		btn.pressed.connect(starter_cb.bind(item["prompt"]))
		flow.add_child(btn)
	
	return flow


static func _create_notice_row(formatted_body: String, raw_plain: String, avail_width: float, theme_colors: Dictionary, meta_cb: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "NoticeTurn"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.set_meta("bubble_kind", "notice")
	
	var pill := PanelContainer.new()
	pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pill.add_theme_stylebox_override("panel", _make_notice_style(theme_colors))
	row.add_child(pill)
	
	var rtl := _make_body_rtl(formatted_body, meta_cb)
	var max_w := maxf(avail_width - 40.0, 160.0)
	var est_w := _estimate_text_width(rtl, raw_plain)
	if est_w > max_w:
		rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rtl.custom_minimum_size.x = max_w
	else:
		rtl.autowrap_mode = TextServer.AUTOWRAP_OFF
		rtl.custom_minimum_size.x = 0.0
	pill.add_child(rtl)
	return row


static func _make_body_rtl(bbcode_text: String, meta_cb: Callable) -> RichTextLabel:
	var rtl := RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.selection_enabled = true
	rtl.focus_mode = Control.FOCUS_CLICK
	rtl.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	rtl.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	rtl.text = bbcode_text
	if meta_cb.is_valid():
		rtl.meta_clicked.connect(meta_cb)
	return rtl


static func _apply_user_wrapping(rtl: RichTextLabel, raw_text: String, avail_width: float) -> void:
	var max_w := maxf(avail_width * 0.74 - 24.0, 140.0)
	var est_w := _estimate_text_width(rtl, raw_text)
	if est_w > max_w:
		rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rtl.custom_minimum_size.x = max_w
	else:
		rtl.autowrap_mode = TextServer.AUTOWRAP_OFF
		rtl.custom_minimum_size.x = maxf(est_w + 4.0, 40.0)


static func _estimate_text_width(rtl: RichTextLabel, raw_text: String) -> float:
	var font := rtl.get_theme_font("normal_font")
	var font_size := rtl.get_theme_font_size("normal_font_size")
	if font_size <= 0:
		font_size = 14
	var max_w := 0.0
	for line in raw_text.split("\n"):
		var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x if font else float(line.length() * 8)
		max_w = maxf(max_w, w)
	return max_w


static func _make_ghost_icon_button(tooltip: String, svg_path: String, tint: Color, icons: RefCounted, pressed_cb: Callable) -> Button:
	var btn := Button.new()
	btn.flat = true
	btn.tooltip_text = tooltip
	btn.custom_minimum_size = Vector2(22, 20)
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_color_override("icon_normal_color", tint)
	btn.add_theme_color_override("icon_hover_color", Color.WHITE)
	btn.add_theme_color_override("icon_pressed_color", Color(0.45, 0.80, 1.0))
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var hover_sb := StyleBoxFlat.new()
	hover_sb.bg_color = Color(1.0, 1.0, 1.0, 0.08)
	hover_sb.set_corner_radius_all(4)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", hover_sb)
	if icons and icons.has_method("get_svg_icon"):
		var tex: Texture2D = icons.get_svg_icon(svg_path, 13)
		if tex:
			btn.icon = tex
			btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if pressed_cb.is_valid():
		btn.pressed.connect(pressed_cb)
	return btn


static func _make_timestamp_button(unix_ts: int, tint: Color, visible_on_init: bool) -> Button:
	var btn := Button.new()
	btn.name = "TimestampButton"
	btn.flat = true
	btn.visible = visible_on_init
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.set_meta("unix_timestamp", unix_ts)
	btn.set_meta("show_full_ts", false)
	btn.text = format_relative_timestamp(unix_ts)
	btn.tooltip_text = format_full_timestamp(unix_ts)
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_color", Color(tint.r, tint.g, tint.b, 0.55))
	btn.add_theme_color_override("font_hover_color", Color(tint.r, tint.g, tint.b, 0.95))
	btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	var pad := StyleBoxEmpty.new()
	pad.content_margin_left = 4
	pad.content_margin_right = 4
	pad.content_margin_top = 1
	pad.content_margin_bottom = 1
	btn.add_theme_stylebox_override("normal", pad)
	btn.add_theme_stylebox_override("hover", pad)
	btn.add_theme_stylebox_override("pressed", pad)
	btn.add_theme_stylebox_override("focus", pad)
	btn.pressed.connect(func():
		var show_full := not bool(btn.get_meta("show_full_ts", false))
		btn.set_meta("show_full_ts", show_full)
		var ts := int(btn.get_meta("unix_timestamp", 0))
		btn.text = format_full_timestamp(ts) if show_full else format_relative_timestamp(ts)
	)
	return btn


static func _make_user_bubble_style(theme_colors: Dictionary) -> StyleBoxFlat:
	var bg: Color = theme_colors.get("bg", Color(0.18, 0.21, 0.25, 1.0))
	var accent: Color = theme_colors.get("accent", Color(0.35, 0.62, 0.95, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lerp(accent, 0.18)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.25)
	sb.set_border_width_all(1)
	sb.corner_radius_top_left = 9
	sb.corner_radius_top_right = 9
	sb.corner_radius_bottom_left = 9
	sb.corner_radius_bottom_right = 3
	sb.content_margin_left = 11
	sb.content_margin_right = 11
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


static func _make_ai_bubble_style(theme_colors: Dictionary) -> StyleBoxFlat:
	var bg: Color = theme_colors.get("bg", Color(0.18, 0.21, 0.25, 1.0))
	var dark_1: Color = theme_colors.get("dark_1", Color(0.14, 0.16, 0.20, 1.0))
	var border: Color = theme_colors.get("border", Color(0.28, 0.32, 0.39, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lerp(dark_1, 0.48)
	sb.border_color = Color(border.r, border.g, border.b, 0.30)
	sb.set_border_width_all(1)
	sb.corner_radius_top_left = 9
	sb.corner_radius_top_right = 9
	sb.corner_radius_bottom_right = 9
	sb.corner_radius_bottom_left = 3
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	return sb


static func _make_notice_style(theme_colors: Dictionary) -> StyleBoxFlat:
	var bg: Color = theme_colors.get("bg", Color(0.14, 0.16, 0.20, 1.0))
	var border: Color = theme_colors.get("border", Color(0.25, 0.28, 0.35, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.darkened(0.12)
	sb.border_color = Color(border.r, border.g, border.b, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb
