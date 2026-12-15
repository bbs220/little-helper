@tool
extends RefCounted

## Editor theme color extraction and StyleBox/icon helpers for LittleHelperDock.


static func get_bubble_theme_colors(host: Control) -> Dictionary:
	var bg := Color(0.18, 0.21, 0.25, 1.0)
	var dark_1 := Color(0.14, 0.16, 0.20, 1.0)
	var dark_2 := Color(0.11, 0.13, 0.16, 1.0)
	var border := Color(0.28, 0.32, 0.39, 1.0)
	var accent := Color(0.35, 0.62, 0.95, 1.0)
	var code_font: Font = null
	if Engine.is_editor_hint() and is_instance_valid(host):
		if host.has_theme_color("base_color", "Editor"):
			bg = host.get_theme_color("base_color", "Editor")
		if host.has_theme_color("dark_color_1", "Editor"):
			dark_1 = host.get_theme_color("dark_color_1", "Editor")
		if host.has_theme_color("dark_color_2", "Editor"):
			dark_2 = host.get_theme_color("dark_color_2", "Editor")
		if host.has_theme_color("separator_color", "Editor"):
			border = host.get_theme_color("separator_color", "Editor")
		if host.has_theme_color("accent_color", "Editor"):
			accent = host.get_theme_color("accent_color", "Editor")
		if host.has_theme_font("source", "EditorFonts"):
			code_font = host.get_theme_font("source", "EditorFonts")
	return {
		"bg": bg,
		"dark_1": dark_1,
		"dark_2": dark_2,
		"border": border,
		"accent": accent,
		"code_font": code_font,
	}


static func make_recessed_scroll_style(bg: Color, dark_2: Color, border: Color, pad_h: int, pad_v: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lerp(dark_2, 0.72).darkened(0.45)
	sb.border_color = Color(border.r, border.g, border.b, 0.42)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	return sb


static func apply_elevated_input_styles(ctrl: Control, bg: Color, dark_1: Color, border: Color, accent: Color, pad_v: int = 5) -> void:
	if not is_instance_valid(ctrl):
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lerp(dark_1, 0.18)
	sb.border_color = Color(border.r, border.g, border.b, 0.60)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	var focus_sb := sb.duplicate()
	focus_sb.border_color = Color(accent.r, accent.g, accent.b, 0.75)
	ctrl.add_theme_stylebox_override("normal", sb)
	ctrl.add_theme_stylebox_override("read_only", sb)
	ctrl.add_theme_stylebox_override("focus", focus_sb)


static func apply_panel_styles(
	host: Control,
	chat_scroll: ScrollContainer,
	settings_scroll: ScrollContainer,
	prompt_input: Control,
	settings_inputs: Array,
	settings_panel: PanelContainer,
	autocomplete_box: PanelContainer,
	autocomplete_list: ItemList
) -> void:
	var colors := get_bubble_theme_colors(host)
	var bg: Color = colors.get("bg", Color(0.14, 0.16, 0.20, 1.0))
	var dark_1: Color = colors.get("dark_1", Color(0.14, 0.16, 0.20, 1.0))
	var dark_2: Color = colors.get("dark_2", Color(0.11, 0.13, 0.16, 1.0))
	var border: Color = colors.get("border", Color(0.25, 0.28, 0.35, 1.0))
	var accent: Color = colors.get("accent", Color(0.35, 0.62, 0.95, 1.0))

	if is_instance_valid(chat_scroll):
		chat_scroll.add_theme_stylebox_override("panel", make_recessed_scroll_style(bg, dark_2, border, 6, 8))
	if is_instance_valid(settings_scroll):
		settings_scroll.add_theme_stylebox_override("panel", make_recessed_scroll_style(bg, dark_2, border, 10, 10))

	apply_elevated_input_styles(prompt_input, bg, dark_1, border, accent, 6)
	for input_ctrl in settings_inputs:
		apply_elevated_input_styles(input_ctrl, bg, dark_1, border, accent, 5)

	if is_instance_valid(settings_panel):
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_width_right = 1
		sb.border_color = border
		sb.set_content_margin_all(8)
		settings_panel.add_theme_stylebox_override("panel", sb)

	if is_instance_valid(autocomplete_box):
		var ac_sb := StyleBoxFlat.new()
		ac_sb.bg_color = bg
		ac_sb.set_border_width_all(1)
		ac_sb.border_color = border
		ac_sb.corner_radius_top_left = 4
		ac_sb.corner_radius_top_right = 4
		ac_sb.set_content_margin_all(4)
		autocomplete_box.add_theme_stylebox_override("panel", ac_sb)

	if is_instance_valid(autocomplete_list):
		autocomplete_list.add_theme_stylebox_override("panel", StyleBoxEmpty.new())


static func assign_button_icon(host: Control, btn: Button, icons: RefCounted, svg_path: String, fallback_theme: String, sz: int) -> void:
	if not is_instance_valid(btn):
		return
	var icon: Texture2D = icons.get_svg_icon(svg_path, sz) if icons else null
	if icon:
		btn.icon = icon
	elif Engine.is_editor_hint() and is_instance_valid(host) and host.has_theme_icon(fallback_theme, "EditorIcons"):
		btn.icon = host.get_theme_icon(fallback_theme, "EditorIcons")
