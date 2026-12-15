@tool
extends RefCounted

## Builds collapsible Thinking/Tools blocks, animated wave-dots, and agent confirmation cards.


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
	return _create_collapsible_block(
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


static func create_thinking_dots_row(theme_colors: Dictionary) -> HBoxContainer:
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
