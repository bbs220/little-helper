@tool
extends RefCounted

## Manages the prompt TextEdit, @// autocomplete popup, context chips bar, attach menu, and prompt history recall.

const DockTheme = preload("res://addons/LittleHelper/src/ui/dock_theme.gd")
const IconLoader = preload("res://addons/LittleHelper/src/ui/icon_loader.gd")
const SlashCommands = preload("res://addons/LittleHelper/src/ui/slash_commands.gd")

var _host: Control = null
var _prompt_input: TextEdit = null
var _autocomplete_box: PanelContainer = null
var _autocomplete_list: ItemList = null
var _context_chips_bar: HFlowContainer = null
var _attach_button: Button = null
var _icons: RefCounted = null
var _submit_cb: Callable = Callable()

var _attach_popup: PopupMenu = null
var _file_dialog: FileDialog = null
var _attached_contexts: Array[String] = []
var _prompt_history: Array[String] = []
var _prompt_history_idx: int = -1
var _prompt_draft: String = ""
var _is_navigating_history: bool = false


func setup(
	host: Control,
	prompt_input: TextEdit,
	autocomplete_box: PanelContainer,
	autocomplete_list: ItemList,
	context_chips_bar: HFlowContainer,
	attach_button: Button,
	icons: RefCounted,
	submit_cb: Callable
) -> void:
	_host = host
	_prompt_input = prompt_input
	_autocomplete_box = autocomplete_box
	_autocomplete_list = autocomplete_list
	_context_chips_bar = context_chips_bar
	_attach_button = attach_button
	_icons = icons
	_submit_cb = submit_cb
	_setup_attach_popup()


func on_text_changed() -> void:
	if not _is_navigating_history:
		_prompt_history_idx = -1
	update_height()
	update_autocomplete()


func on_gui_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.is_pressed()):
		return
	match event.keycode:
		KEY_UP:
			if _autocomplete_box.visible:
				_navigate_autocomplete(-1)
				_prompt_input.accept_event()
			elif _should_navigate_prompt_history(-1, event.alt_pressed):
				_navigate_prompt_history(-1)
				_prompt_input.accept_event()
		KEY_DOWN:
			if _autocomplete_box.visible:
				_navigate_autocomplete(1)
				_prompt_input.accept_event()
			elif _should_navigate_prompt_history(1, event.alt_pressed):
				_navigate_prompt_history(1)
				_prompt_input.accept_event()
		KEY_TAB:
			if _autocomplete_box.visible and _autocomplete_list.item_count > 0:
				_apply_selected_autocomplete()
				_prompt_input.accept_event()
			else:
				update_autocomplete()
				if _autocomplete_box.visible and _autocomplete_list.item_count > 0:
					_apply_selected_autocomplete()
					_prompt_input.accept_event()
		KEY_ENTER, KEY_KP_ENTER:
			if _autocomplete_box.visible and _autocomplete_list.item_count > 0:
				_apply_selected_autocomplete()
				_prompt_input.accept_event()
			elif not event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed:
				if _submit_cb.is_valid():
					_submit_cb.call(_prompt_input.text)
				_prompt_input.accept_event()
		KEY_ESCAPE:
			if _autocomplete_box.visible:
				hide_autocomplete()
				_prompt_input.accept_event()


func on_autocomplete_item_clicked(index: int) -> void:
	_apply_autocomplete_index(index)


func on_attach_button_pressed() -> void:
	if not is_instance_valid(_attach_popup):
		_setup_attach_popup()
	_attach_popup.reset_size()
	var btn_pos := _attach_button.global_position
	_attach_popup.popup(Rect2i(Vector2i(int(btn_pos.x), int(btn_pos.y) - _attach_popup.size.y - 6), Vector2i.ZERO))


func update_height() -> void:
	if not is_instance_valid(_prompt_input):
		return
	var line_count := _prompt_input.get_total_visible_line_count()
	if line_count > 5:
		_prompt_input.scroll_fit_content_height = false
		_prompt_input.custom_minimum_size.y = 112.0
	else:
		_prompt_input.scroll_fit_content_height = true
		_prompt_input.custom_minimum_size.y = 34.0


func update_autocomplete(text: String = "") -> void:
	var raw_text := _prompt_input.text if text.is_empty() else text
	var caret := _get_caret_offset() if text.is_empty() else text.length()
	var text_before_caret := raw_text.substr(0, caret)
	var last_ws := _find_last_whitespace(text_before_caret)
	var current_word := text_before_caret.substr(last_ws + 1)

	var is_slash_cmd := (last_ws == -1 and current_word.begins_with("/"))
	var is_mention := current_word.begins_with("@")
	if not is_slash_cmd and not is_mention:
		hide_autocomplete()
		return

	var matches: Array[Dictionary] = []
	var query := current_word.to_lower()
	if is_mention:
		matches = SlashCommands.get_mention_matches(current_word)
	else:
		for item in SlashCommands.COMMANDS:
			if query == "/" or str(item["name"]).to_lower().begins_with(query):
				matches.append(item)

	if matches.is_empty():
		hide_autocomplete()
		return

	_autocomplete_list.clear()
	for item in matches:
		var display_name := str(item.get("display", item["name"]))
		var label := "%s  —  %s" % [display_name, item["desc"]]
		var icon: Texture2D = _icons.get_mention_icon(_host, item["name"]) if is_mention else _icons.get_command_icon(_host, item["name"])
		var idx := _autocomplete_list.add_item(label, icon)
		_autocomplete_list.set_item_metadata(idx, item["name"])
		_autocomplete_list.set_item_tooltip(idx, str(item["name"]) if item.has("display") else str(item["desc"]))

	_autocomplete_list.select(0)
	_autocomplete_list.ensure_current_is_visible()
	_autocomplete_box.custom_minimum_size.y = clampf(matches.size() * 26.0 + 10.0, 36.0, 140.0)
	_autocomplete_box.visible = true


func hide_autocomplete() -> void:
	if is_instance_valid(_autocomplete_box):
		_autocomplete_box.visible = false
	if is_instance_valid(_autocomplete_list):
		_autocomplete_list.clear()


func add_chip(token: String, focus_prompt: bool = true) -> void:
	var clean := token.strip_edges()
	if clean.is_empty():
		return
	if not _attached_contexts.has(clean):
		_attached_contexts.append(clean)
		_rebuild_context_chips_bar()
	hide_autocomplete()
	if focus_prompt and is_instance_valid(_prompt_input):
		_prompt_input.grab_focus()


func remove_chip(token: String) -> void:
	var idx := _attached_contexts.find(token)
	if idx != -1:
		_attached_contexts.remove_at(idx)
		_rebuild_context_chips_bar()


func clear_chips() -> void:
	_attached_contexts.clear()
	_rebuild_context_chips_bar()


func get_attached_contexts() -> Array[String]:
	return _attached_contexts.duplicate()


func set_prompt_text(new_text: String, focus: bool = true) -> void:
	if not is_instance_valid(_prompt_input):
		return
	_prompt_input.text = new_text
	_set_caret_offset(new_text.length())
	update_height()
	hide_autocomplete()
	if focus:
		_prompt_input.grab_focus()


func record_history(prompt_text: String) -> void:
	var trimmed := prompt_text.strip_edges()
	if trimmed.is_empty():
		return
	if _prompt_history.is_empty() or _prompt_history[_prompt_history.size() - 1] != trimmed:
		_prompt_history.append(trimmed)
	if _prompt_history.size() > 50:
		_prompt_history.pop_front()
	_prompt_history_idx = -1
	_prompt_draft = ""


func _get_caret_offset() -> int:
	var line := _prompt_input.get_caret_line()
	var col := _prompt_input.get_caret_column()
	var offset := 0
	for i in range(line):
		offset += _prompt_input.get_line(i).length() + 1
	return offset + col


func _set_caret_offset(offset: int) -> void:
	var remaining := maxi(offset, 0)
	var line_count := _prompt_input.get_line_count()
	for i in range(line_count):
		var line_len := _prompt_input.get_line(i).length()
		if remaining <= line_len or i == line_count - 1:
			_prompt_input.set_caret_line(i)
			_prompt_input.set_caret_column(mini(remaining, line_len))
			return
		remaining -= line_len + 1


func _find_last_whitespace(s: String) -> int:
	return maxi(s.rfind(" "), maxi(s.rfind("\n"), s.rfind("\t")))


func _navigate_autocomplete(direction: int) -> void:
	var count := _autocomplete_list.item_count
	if count == 0:
		return
	var selected := _autocomplete_list.get_selected_items()
	var current := selected[0] if selected.size() > 0 else 0
	_autocomplete_list.select(posmod(current + direction, count))
	_autocomplete_list.ensure_current_is_visible()


func _apply_selected_autocomplete() -> void:
	var selected := _autocomplete_list.get_selected_items()
	_apply_autocomplete_index(selected[0] if selected.size() > 0 else 0)


func _apply_autocomplete_index(index: int) -> void:
	if index < 0 or index >= _autocomplete_list.item_count:
		return
	var item_name: String = _autocomplete_list.get_item_metadata(index)
	var text := _prompt_input.text
	var caret := _get_caret_offset()
	var word_start := _find_last_whitespace(text.substr(0, caret)) + 1
	if item_name == "@Browse..." or item_name.begins_with("res://"):
		var after := text.substr(caret)
		var before := text.substr(0, word_start)
		if before.ends_with(" ") and after.begins_with(" "):
			after = after.substr(1)
		_prompt_input.text = before + after
		_set_caret_offset(word_start)
		update_height()
		hide_autocomplete()
		if item_name == "@Browse...":
			_open_file_dialog()
		else:
			add_chip(item_name)
		return
	_prompt_input.text = text.substr(0, word_start) + item_name + " " + text.substr(caret)
	_set_caret_offset(word_start + item_name.length() + 1)
	update_height()
	hide_autocomplete()
	_prompt_input.grab_focus()


func _setup_attach_popup() -> void:
	if is_instance_valid(_attach_popup) or not is_instance_valid(_host):
		return
	_attach_popup = PopupMenu.new()
	_attach_popup.name = "AttachPopup"
	_host.add_child(_attach_popup)

	var entries := [
		{"id": 0, "label": "Active Script (@script)", "svg": IconLoader.SCRIPT_SVG},
		{"id": 1, "label": "Selected Node (@node)", "svg": IconLoader.NODE_SVG},
		{"id": 2, "label": "Scene Tree (@tree)", "svg": IconLoader.TREE_SVG},
		{"id": 3, "label": "Documentation (@docs)", "svg": IconLoader.BOOK_SVG},
		{"id": 4, "label": "Debug Logs (@logs)", "svg": IconLoader.TERMINAL_SVG},
		{"sep": true},
		{"id": 5, "label": "Attach Project File...", "svg": IconLoader.FOLDER_SVG},
		{"sep": true},
		{"id": 6, "label": "Actions Palette (/)", "svg": IconLoader.BOLT_SVG}
	]
	for entry in entries:
		if entry.get("sep", false):
			_attach_popup.add_separator()
			continue
		var ic: Texture2D = _icons.get_svg_icon(entry["svg"], 16) if _icons else null
		if ic:
			_attach_popup.add_icon_item(ic, entry["label"], entry["id"])
		else:
			_attach_popup.add_item(entry["label"], entry["id"])
	_attach_popup.id_pressed.connect(_on_attach_menu_id_pressed)


func _on_attach_menu_id_pressed(id: int) -> void:
	match id:
		0: add_chip("@script")
		1: add_chip("@node")
		2: add_chip("@tree")
		3: add_chip("@docs")
		4: add_chip("@logs")
		5: _open_file_dialog()
		6:
			_prompt_input.text = "/"
			_set_caret_offset(1)
			update_height()
			_prompt_input.grab_focus()
			update_autocomplete("/")


func _rebuild_context_chips_bar() -> void:
	if not is_instance_valid(_context_chips_bar):
		return
	for ch in _context_chips_bar.get_children():
		_context_chips_bar.remove_child(ch)
		ch.queue_free()
	if _attached_contexts.is_empty():
		_context_chips_bar.visible = false
		return
	var colors := DockTheme.get_bubble_theme_colors(_host)
	for tok in _attached_contexts:
		_context_chips_bar.add_child(_build_context_chip_pill(tok, colors))
	_context_chips_bar.visible = true


func _build_context_chip_pill(token: String, theme_colors: Dictionary) -> PanelContainer:
	var bg: Color = theme_colors.get("bg", Color(0.18, 0.21, 0.25, 1.0))
	var dark_1: Color = theme_colors.get("dark_1", Color(0.14, 0.16, 0.20, 1.0))
	var border: Color = theme_colors.get("border", Color(0.28, 0.32, 0.39, 1.0))

	var pill := PanelContainer.new()
	pill.tooltip_text = token
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lerp(dark_1, 0.35)
	sb.border_color = Color(border.r, border.g, border.b, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 8
	sb.content_margin_right = 4
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pill.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	pill.add_child(hbox)

	var icon_tex: Texture2D = _icons.get_svg_icon(_get_chip_icon_path(token), 12) if _icons else null
	if icon_tex:
		var icon_rect := TextureRect.new()
		icon_rect.custom_minimum_size = Vector2(12, 12)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.modulate = Color(0.55, 0.80, 0.98, 0.95)
		icon_rect.texture = icon_tex
		hbox.add_child(icon_rect)

	var lbl := Label.new()
	lbl.text = token.get_file() if token.begins_with("res://") else token
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.98, 0.95))
	hbox.add_child(lbl)

	var rm_btn := Button.new()
	rm_btn.name = "RemoveChip"
	rm_btn.flat = true
	rm_btn.tooltip_text = "Remove %s" % token
	rm_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	rm_btn.custom_minimum_size = Vector2(16, 16)
	var empty_sb := StyleBoxEmpty.new()
	rm_btn.add_theme_stylebox_override("normal", empty_sb)
	rm_btn.add_theme_stylebox_override("hover", empty_sb)
	rm_btn.add_theme_stylebox_override("pressed", empty_sb)
	rm_btn.add_theme_stylebox_override("focus", empty_sb)
	var x_tex: Texture2D = _icons.get_svg_icon(IconLoader.CROSS_SVG, 10) if _icons else null
	if x_tex:
		rm_btn.icon = x_tex
		rm_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		rm_btn.text = "x"
	rm_btn.add_theme_color_override("icon_normal_color", Color(0.72, 0.78, 0.86, 0.65))
	rm_btn.add_theme_color_override("icon_hover_color", Color(1.0, 0.55, 0.55, 1.0))
	rm_btn.pressed.connect(remove_chip.bind(token))
	hbox.add_child(rm_btn)
	return pill


func _get_chip_icon_path(token: String) -> String:
	match token:
		"@script": return IconLoader.SCRIPT_SVG
		"@node": return IconLoader.NODE_SVG
		"@tree": return IconLoader.TREE_SVG
		"@docs": return IconLoader.BOOK_SVG
		"@logs": return IconLoader.TERMINAL_SVG
		_: return IconLoader.SCRIPT_SVG if token.ends_with(".gd") else IconLoader.FOLDER_SVG


func _open_file_dialog() -> void:
	if not is_instance_valid(_file_dialog):
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_RESOURCES
		_file_dialog.title = "Select File to Attach"
		_file_dialog.filters = PackedStringArray(["*.gd ; GDScript", "*.tscn ; Scene", "*.tres ; Resource", "*.json, *.cfg, *.txt, *.md ; Text Data", "* ; All Files"])
		_file_dialog.file_selected.connect(func(path: String): add_chip(path))
		if is_instance_valid(_host):
			_host.add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.65)


func _should_navigate_prompt_history(direction: int, alt_pressed: bool) -> bool:
	if _prompt_history.is_empty():
		return false
	if alt_pressed:
		return true
	if direction < 0:
		return _prompt_input.text.is_empty() or (_prompt_history_idx != -1 and _prompt_input.get_caret_line() == 0)
	return _prompt_history_idx != -1 and _prompt_input.get_caret_line() >= _prompt_input.get_line_count() - 1


func _navigate_prompt_history(direction: int) -> void:
	if _prompt_history.is_empty():
		return
	if _prompt_history_idx == -1:
		if direction > 0:
			return
		_prompt_draft = _prompt_input.text
		_prompt_history_idx = _prompt_history.size() - 1
	else:
		var next_idx := _prompt_history_idx + direction
		if next_idx < 0:
			_prompt_history_idx = 0
		elif next_idx >= _prompt_history.size():
			_prompt_history_idx = -1
			_apply_recalled_prompt(_prompt_draft)
			return
		else:
			_prompt_history_idx = next_idx
	_apply_recalled_prompt(_prompt_history[_prompt_history_idx])


func _apply_recalled_prompt(new_text: String) -> void:
	_is_navigating_history = true
	_prompt_input.text = new_text
	_set_caret_offset(new_text.length())
	update_height()
	hide_autocomplete()
	_is_navigating_history = false
