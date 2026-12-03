@tool
extends RefCounted

## Builds left-aligned AI cards, right-aligned user bubbles, and centered system notice rows for ChatScroll/MessageList.

const IconLoader = preload("res://addons/LittleHelper/src/ui/icon_loader.gd")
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
	
	var dots_row := _create_thinking_dots_row(theme_colors)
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
	return _create_collapsible_block(
		"ThinkingBlock",
		"ThinkingToggle",
		"ThinkingPanel",
		"ThinkingRTL",
		"Thinking",
		thinking_text.strip_edges().replace("[", "[lb]"),
		theme_colors,
		expanded,
		Color(0.60, 0.72, 0.86, 0.85),
		Color(0.72, 0.78, 0.86, 0.88)
	)


static func create_tools_log_block(summaries: Array[String], theme_colors: Dictionary, expanded: bool = false) -> Dictionary:
	var title := "Tools (%d)" % summaries.size() if not summaries.is_empty() else "Tools"
	var ui := _create_collapsible_block(
		"ToolsLogBlock",
		"ToolsLogToggle",
		"ToolsLogPanel",
		"ToolsLogRTL",
		title,
		format_tool_summaries_bbcode(summaries),
		theme_colors,
		expanded,
		Color(0.56, 0.82, 0.70, 0.90),
		Color(0.76, 0.84, 0.90, 0.92)
	)
	return ui


static func format_tool_summaries_bbcode(summaries: Array[String]) -> String:
	var lines: Array[String] = []
	for s in summaries:
		var esc := s.replace("[", "[lb]")
		if esc.begins_with("✓"):
			lines.append("[color=#77dd99]%s[/color]" % esc)
		elif esc.begins_with("✗"):
			lines.append("[color=#ff7777]%s[/color]" % esc)
		elif esc.begins_with("⊘"):
			lines.append("[color=#99a4b4]%s[/color]" % esc)
		else:
			lines.append("[color=#ffcc66]%s[/color]" % esc)
	return "\n".join(lines)


static func _create_collapsible_block(
	box_name: String,
	toggle_name: String,
	panel_name: String,
	rtl_name: String,
	label_base: String,
	bbcode_body: String,
	theme_colors: Dictionary,
	expanded: bool,
	toggle_color: Color,
	body_color: Color
) -> Dictionary:
	var box := VBoxContainer.new()
	box.name = box_name
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 3)
	
	var border: Color = theme_colors.get("border", Color(0.28, 0.32, 0.39, 1.0))
	var bg: Color = theme_colors.get("bg", Color(0.18, 0.21, 0.25, 1.0))
	var dark_2: Color = theme_colors.get("dark_2", Color(0.11, 0.13, 0.16, 1.0))
	
	var toggle_btn := Button.new()
	toggle_btn.name = toggle_name
	toggle_btn.flat = true
	toggle_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	toggle_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	toggle_btn.add_theme_font_size_override("font_size", 11)
	toggle_btn.add_theme_color_override("font_color", toggle_color)
	toggle_btn.add_theme_color_override("font_hover_color", Color(0.85, 0.94, 1.0, 1.0))
	toggle_btn.add_theme_color_override("font_pressed_color", Color.WHITE)
	var pad := StyleBoxEmpty.new()
	pad.content_margin_left = 2
	pad.content_margin_right = 6
	pad.content_margin_top = 1
	pad.content_margin_bottom = 1
	toggle_btn.add_theme_stylebox_override("normal", pad)
	toggle_btn.add_theme_stylebox_override("hover", pad)
	toggle_btn.add_theme_stylebox_override("pressed", pad)
	toggle_btn.add_theme_stylebox_override("focus", pad)
	toggle_btn.set_meta("label_base", label_base)
	toggle_btn.set_meta("user_toggled", false)
	box.add_child(toggle_btn)
	
	var panel := PanelContainer.new()
	panel.name = panel_name
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lerp(dark_2, 0.52)
	sb.border_color = Color(border.r, border.g, border.b, 0.55)
	sb.border_width_left = 2
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	panel.add_theme_stylebox_override("panel", sb)
	box.add_child(panel)
	
	var rtl := RichTextLabel.new()
	rtl.name = rtl_name
	rtl.bbcode_enabled = true
	rtl.fit_content = true
	rtl.scroll_active = false
	rtl.selection_enabled = true
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.add_theme_font_size_override("normal_font_size", 12)
	rtl.add_theme_color_override("default_color", body_color)
	rtl.add_theme_constant_override("line_separation", 2)
	rtl.text = bbcode_body
	panel.add_child(rtl)
	
	var ui := {"container": box, "toggle": toggle_btn, "panel": panel, "rtl": rtl}
	set_thinking_block_expanded(ui, expanded)
	toggle_btn.pressed.connect(func():
		toggle_btn.set_meta("user_toggled", true)
		var next_open := not panel.visible
		set_thinking_block_expanded(ui, next_open)
	)
	return ui


static func create_tool_confirmation_card(tool_name: String, summary: String, args: Dictionary, is_high_risk: bool, theme_colors: Dictionary, resolve_cb: Callable) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = "ToolConfirmCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bg: Color = theme_colors.get("bg", Color(0.18, 0.21, 0.25, 1.0))
	var dark_2: Color = theme_colors.get("dark_2", Color(0.11, 0.13, 0.16, 1.0))
	var accent: Color = theme_colors.get("accent", Color(0.35, 0.62, 0.95, 1.0))
	var warn_col := Color(0.95, 0.65, 0.28, 0.85) if is_high_risk else Color(accent.r, accent.g, accent.b, 0.72)
	
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lerp(dark_2, 0.55)
	sb.border_color = warn_col
	sb.set_border_width_all(1)
	sb.border_width_left = 3
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	card.add_theme_stylebox_override("panel", sb)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	card.add_child(vbox)
	
	var title := Label.new()
	title.text = ("Confirm Code / Destructive Action: %s" % tool_name) if is_high_risk else ("Confirm Editor Action: %s" % tool_name)
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color(1.0, 0.80, 0.45, 0.98) if is_high_risk else Color(0.75, 0.90, 1.0, 0.98))
	vbox.add_child(title)
	
	var desc := RichTextLabel.new()
	desc.bbcode_enabled = true
	desc.fit_content = true
	desc.scroll_active = false
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("normal_font_size", 11)
	var args_str := JSON.stringify(args, "  ")
	if args_str.length() > 240:
		args_str = args_str.substr(0, 237) + "..."
	desc.text = "[b]%s[/b]\n[color=#9aa7b8][code]%s[/code][/color]" % [summary.replace("[", "[lb]"), args_str.replace("[", "[lb]")]
	vbox.add_child(desc)
	
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	vbox.add_child(btn_row)
	
	var allow_btn := Button.new()
	allow_btn.name = "AllowToolBtn"
	allow_btn.text = "Allow"
	allow_btn.add_theme_font_size_override("font_size", 11)
	allow_btn.add_theme_color_override("font_color", Color(0.55, 0.95, 0.65, 1.0))
	allow_btn.pressed.connect(func(): resolve_cb.call(true, false))
	btn_row.add_child(allow_btn)
	
	var allow_all_btn := Button.new()
	allow_all_btn.name = "AllowAllToolsBtn"
	allow_all_btn.text = "Allow All (Turn)"
	allow_all_btn.add_theme_font_size_override("font_size", 11)
	allow_all_btn.add_theme_color_override("font_color", Color(0.65, 0.85, 1.0, 1.0))
	allow_all_btn.pressed.connect(func(): resolve_cb.call(true, true))
	btn_row.add_child(allow_all_btn)
	
	var deny_btn := Button.new()
	deny_btn.name = "DenyToolBtn"
	deny_btn.text = "Deny"
	deny_btn.add_theme_font_size_override("font_size", 11)
	deny_btn.add_theme_color_override("font_color", Color(1.0, 0.55, 0.55, 1.0))
	deny_btn.pressed.connect(func(): resolve_cb.call(false, false))
	btn_row.add_child(deny_btn)
	
	return card


static func set_thinking_block_expanded(think_ui: Dictionary, expanded: bool, title_override: String = "") -> void:
	var panel = think_ui.get("panel", null)
	var toggle_btn = think_ui.get("toggle", null)
	if is_instance_valid(panel):
		panel.visible = expanded
	if is_instance_valid(toggle_btn):
		var base := str(toggle_btn.get_meta("label_base", "Thinking"))
		if not title_override.is_empty():
			base = title_override
			toggle_btn.set_meta("label_base", base)
		toggle_btn.text = "%s %s" % ["▾" if expanded else "▸", base]


static func _create_thinking_dots_row(theme_colors: Dictionary) -> HBoxContainer:
	var dots_row := HBoxContainer.new()
	dots_row.name = "ThinkingDots"
	dots_row.add_theme_constant_override("separation", 5)
	dots_row.custom_minimum_size = Vector2(0, 18)
	dots_row.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	dots_row.tooltip_text = "Thinking..."
	
	var accent: Color = theme_colors.get("accent", Color(0.45, 0.80, 0.98, 1.0))
	var dot_color := Color(accent.r, accent.g, accent.b, 0.92).lerp(Color(0.85, 0.92, 1.0, 0.92), 0.35)
	var dot_style := StyleBoxFlat.new()
	dot_style.bg_color = dot_color
	dot_style.set_corner_radius_all(4)
	
	var dot_nodes: Array[Panel] = []
	for i in range(3):
		var slot := Control.new()
		slot.name = "DotSlot_%d" % i
		slot.custom_minimum_size = Vector2(7, 16)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		
		var dot := Panel.new()
		dot.name = "Dot_%d" % i
		dot.size = Vector2(6, 6)
		dot.position = Vector2(0, 7)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.add_theme_stylebox_override("panel", dot_style)
		dot.modulate.a = 0.45
		slot.add_child(dot)
		dots_row.add_child(slot)
		dot_nodes.append(dot)
	
	dots_row.set_meta("dot_nodes", dot_nodes)
	return dots_row


static func start_thinking_wave(dots_row: Control) -> Tween:
	if not is_instance_valid(dots_row) or not dots_row.is_inside_tree():
		return null
	stop_thinking_wave(dots_row)
	var dot_nodes: Array = dots_row.get_meta("dot_nodes", [])
	if dot_nodes.is_empty():
		return null
	var tw := dots_row.create_tween().set_loops()
	tw.tween_method(func(phase: float):
		for i in range(dot_nodes.size()):
			var dot: Control = dot_nodes[i]
			if not is_instance_valid(dot):
				return
			var wave := sin(phase - float(i) * 0.95)
			var lift := maxf(wave, 0.0)
			dot.position.y = 7.0 - lift * 5.0
			dot.modulate.a = 0.45 + lift * 0.55
	, 0.0, TAU, 1.05)
	dots_row.set_meta("wave_tween", tw)
	return tw


static func stop_thinking_wave(dots_row: Control) -> void:
	if not is_instance_valid(dots_row) or not dots_row.has_meta("wave_tween"):
		return
	var tw = dots_row.get_meta("wave_tween")
	if tw is Tween and tw.is_valid():
		tw.kill()
	dots_row.remove_meta("wave_tween")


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
				vbox.add_child(_make_code_card(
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


static func _make_code_card(
	lang: String,
	code: String,
	block_idx: int,
	theme_colors: Dictionary,
	icons: RefCounted,
	meta_cb: Callable
) -> PanelContainer:
	var dark_1: Color = theme_colors.get("dark_1", Color(0.14, 0.16, 0.20, 1.0))
	var dark_2: Color = theme_colors.get("dark_2", Color(0.11, 0.13, 0.16, 1.0))
	var border: Color = theme_colors.get("border", Color(0.28, 0.32, 0.39, 1.0))
	var code_font: Font = theme_colors.get("code_font", null)
	
	var card := PanelContainer.new()
	card.name = "CodeCard_%d" % block_idx
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = dark_2
	card_sb.border_color = border
	card_sb.set_border_width_all(1)
	card_sb.set_corner_radius_all(6)
	card_sb.set_content_margin_all(0)
	card.add_theme_stylebox_override("panel", card_sb)
	
	var card_vbox := VBoxContainer.new()
	card_vbox.add_theme_constant_override("separation", 0)
	card.add_child(card_vbox)
	
	var header_panel := PanelContainer.new()
	var hdr_sb := StyleBoxFlat.new()
	hdr_sb.bg_color = dark_1
	hdr_sb.border_color = border
	hdr_sb.border_width_bottom = 1
	hdr_sb.corner_radius_top_left = 5
	hdr_sb.corner_radius_top_right = 5
	hdr_sb.content_margin_left = 10
	hdr_sb.content_margin_right = 6
	hdr_sb.content_margin_top = 3
	hdr_sb.content_margin_bottom = 3
	header_panel.add_theme_stylebox_override("panel", hdr_sb)
	card_vbox.add_child(header_panel)
	
	var hdr_hbox := HBoxContainer.new()
	hdr_hbox.add_theme_constant_override("separation", 4)
	header_panel.add_child(hdr_hbox)
	
	var lang_lbl := Label.new()
	lang_lbl.text = lang if not lang.is_empty() else "code"
	lang_lbl.add_theme_font_size_override("font_size", 11)
	lang_lbl.add_theme_color_override("font_color", Color(0.62, 0.72, 0.84, 0.90))
	hdr_hbox.add_child(lang_lbl)
	
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_hbox.add_child(spacer)
	
	if meta_cb.is_valid():
		hdr_hbox.add_child(_make_code_header_button("Copy", "Copy snippet", IconLoader.COPY_SVG, Color(0.68, 0.82, 0.98), icons, func(): meta_cb.call("copy:%d" % block_idx)))
		hdr_hbox.add_child(_make_code_header_button("Apply", "Preview diff & apply to active script", "", Color(0.45, 0.92, 0.65), icons, func(): meta_cb.call("apply:%d" % block_idx)))
		hdr_hbox.add_child(_make_code_header_button("Save", "Save as new .gd script", "", Color(1.0, 0.80, 0.45), icons, func(): meta_cb.call("new_script:%d" % block_idx)))
	
	var code_edit := CodeEdit.new()
	code_edit.name = "CodeView"
	code_edit.editable = false
	code_edit.text = code
	code_edit.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	code_edit.highlight_current_line = false
	code_edit.draw_tabs = false
	code_edit.draw_spaces = false
	code_edit.gutters_draw_line_numbers = false
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var line_cnt := code.split("\n").size()
	if line_cnt > 16:
		code_edit.scroll_fit_content_height = false
		code_edit.custom_minimum_size.y = 250.0
	else:
		code_edit.scroll_fit_content_height = true
	
	var code_sb := StyleBoxEmpty.new()
	code_sb.content_margin_left = 10
	code_sb.content_margin_right = 10
	code_sb.content_margin_top = 8
	code_sb.content_margin_bottom = 8
	code_edit.add_theme_stylebox_override("normal", code_sb)
	code_edit.add_theme_stylebox_override("focus", code_sb)
	code_edit.add_theme_stylebox_override("read_only", code_sb)
	if code_font:
		code_edit.add_theme_font_override("font", code_font)
	code_edit.add_theme_font_size_override("font_size", 12)
	code_edit.add_theme_color_override("font_readonly_color", Color(0.86, 0.90, 0.96, 1.0))
	code_edit.syntax_highlighter = _make_gdscript_highlighter()
	card_vbox.add_child(code_edit)
	return card


static func _make_code_header_button(label: String, tooltip: String, svg_path: String, tint: Color, icons: RefCounted, pressed_cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.flat = true
	btn.tooltip_text = tooltip
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_color", tint)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("icon_normal_color", tint)
	btn.add_theme_color_override("icon_hover_color", Color.WHITE)
	var pad := StyleBoxEmpty.new()
	pad.content_margin_left = 5
	pad.content_margin_right = 5
	pad.content_margin_top = 1
	pad.content_margin_bottom = 1
	var hover_sb := StyleBoxFlat.new()
	hover_sb.bg_color = Color(1.0, 1.0, 1.0, 0.10)
	hover_sb.set_corner_radius_all(4)
	hover_sb.content_margin_left = 5
	hover_sb.content_margin_right = 5
	hover_sb.content_margin_top = 1
	hover_sb.content_margin_bottom = 1
	btn.add_theme_stylebox_override("normal", pad)
	btn.add_theme_stylebox_override("focus", pad)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", hover_sb)
	if not svg_path.is_empty() and icons and icons.has_method("get_svg_icon"):
		var tex: Texture2D = icons.get_svg_icon(svg_path, 11)
		if tex:
			btn.icon = tex
	btn.pressed.connect(pressed_cb)
	return btn


static func _make_gdscript_highlighter() -> CodeHighlighter:
	var hl := CodeHighlighter.new()
	var kw_col := Color(1.0, 0.44, 0.52)
	var ctrl_col := Color(1.0, 0.55, 0.80)
	var str_col := Color(1.0, 0.93, 0.63)
	var com_col := Color(0.55, 0.60, 0.68)
	var num_col := Color(0.63, 1.0, 0.88)
	var sym_col := Color(0.67, 0.79, 1.0)
	var fn_col := Color(0.34, 0.70, 1.0)
	var type_col := Color(0.26, 1.0, 0.76)
	if Engine.is_editor_hint() and EditorInterface != null:
		var es := EditorInterface.get_editor_settings()
		if es:
			kw_col = _editor_hl_color(es, "text_editor/theme/highlighting/keyword_color", kw_col)
			ctrl_col = _editor_hl_color(es, "text_editor/theme/highlighting/control_flow_keyword_color", ctrl_col)
			str_col = _editor_hl_color(es, "text_editor/theme/highlighting/string_color", str_col)
			com_col = _editor_hl_color(es, "text_editor/theme/highlighting/comment_color", com_col)
			num_col = _editor_hl_color(es, "text_editor/theme/highlighting/number_color", num_col)
			sym_col = _editor_hl_color(es, "text_editor/theme/highlighting/symbol_color", sym_col)
			fn_col = _editor_hl_color(es, "text_editor/theme/highlighting/function_color", fn_col)
			type_col = _editor_hl_color(es, "text_editor/theme/highlighting/engine_type_color", type_col)
	
	hl.number_color = num_col
	hl.symbol_color = sym_col
	hl.function_color = fn_col
	hl.member_variable_color = Color(0.74, 0.86, 1.0)
	for kw in ["extends", "class_name", "func", "var", "const", "signal", "enum", "static", "true", "false", "null", "self", "super", "and", "or", "not", "in", "is", "as"]:
		hl.add_keyword_color(kw, kw_col)
	for ctrl in ["if", "elif", "else", "for", "while", "match", "break", "continue", "return", "pass", "await"]:
		hl.add_keyword_color(ctrl, ctrl_col)
	for tp in ["void", "int", "float", "bool", "String", "Vector2", "Vector3", "Color", "Node", "Control", "Node2D", "Node3D", "CharacterBody2D", "CharacterBody3D", "Array", "Dictionary"]:
		hl.add_keyword_color(tp, type_col)
	hl.add_color_region("\"", "\"", str_col)
	hl.add_color_region("'", "'", str_col)
	hl.add_color_region("#", "", com_col, true)
	return hl


static func _editor_hl_color(es: Variant, key: String, fallback: Color) -> Color:
	if es and es.has_setting(key):
		var val = es.get_setting(key)
		if val is Color:
			return val
	return fallback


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
