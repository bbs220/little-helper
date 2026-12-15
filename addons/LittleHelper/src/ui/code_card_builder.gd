@tool
extends RefCounted

## Builds native Godot CodeEdit syntax-highlighted code cards for AI chat turns.

const IconLoader = preload("res://addons/LittleHelper/src/ui/icon_loader.gd")


static func make_code_card(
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
