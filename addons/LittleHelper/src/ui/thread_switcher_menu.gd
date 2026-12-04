@tool
extends RefCounted

## Manages the header chat thread switcher dropdown, new chat, rename dialog, and delete action.

const IconLoader = preload("res://addons/LittleHelper/src/ui/icon_loader.gd")

var _host: Control = null
var _llm_client = null
var _icons: RefCounted = null
var _on_thread_reloaded_cb: Callable = Callable()

var _thread_btn: Button = null
var _popup: PopupMenu = null
var _rename_dialog: ConfirmationDialog = null
var _rename_input: LineEdit = null
var _popup_thread_ids: Array[String] = []


func setup(
	host: Control,
	header_box: HBoxContainer,
	status_box: HBoxContainer,
	llm_client,
	icons: RefCounted,
	on_thread_reloaded_cb: Callable
) -> void:
	_host = host
	_llm_client = llm_client
	_icons = icons
	_on_thread_reloaded_cb = on_thread_reloaded_cb
	if not is_instance_valid(header_box) or not is_instance_valid(status_box):
		return

	_thread_btn = Button.new()
	_thread_btn.name = "ThreadSwitcherButton"
	_thread_btn.flat = true
	_thread_btn.custom_minimum_size = Vector2(0, 28)
	_thread_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_thread_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_thread_btn.add_theme_font_size_override("font_size", 12)
	_thread_btn.add_theme_color_override("font_color", Color(0.75, 0.88, 0.98, 0.95))
	_thread_btn.add_theme_color_override("font_hover_color", Color.WHITE)
	_thread_btn.pressed.connect(_on_thread_btn_pressed)
	header_box.add_child(_thread_btn)
	header_box.move_child(_thread_btn, status_box.get_index() + 1)

	_popup = PopupMenu.new()
	_popup.name = "ThreadSwitcherPopup"
	_popup.id_pressed.connect(_on_popup_id_pressed)
	host.add_child(_popup)

	refresh_title()


func update_icons() -> void:
	pass


func set_controls_visible(vis: bool) -> void:
	if is_instance_valid(_thread_btn):
		_thread_btn.visible = vis


func refresh_title(title_override: String = "") -> void:
	if not is_instance_valid(_thread_btn):
		return
	var title := title_override
	if title.is_empty() and is_instance_valid(_llm_client) and _llm_client.has_method("get_active_thread_title"):
		title = str(_llm_client.get_active_thread_title())
	if title.is_empty():
		title = "New Chat"
	var short_title := title if title.length() <= 18 else (title.substr(0, 16).strip_edges() + "..")
	_thread_btn.text = "%s ▾" % short_title
	_thread_btn.tooltip_text = "Chat Thread: %s (click to switch, rename, or delete)" % title


func _on_new_chat_pressed() -> void:
	if not is_instance_valid(_llm_client) or not _llm_client.has_method("create_thread"):
		return
	_llm_client.create_thread("New Chat")
	refresh_title()
	if _on_thread_reloaded_cb.is_valid():
		_on_thread_reloaded_cb.call()


func _on_thread_btn_pressed() -> void:
	if not is_instance_valid(_popup) or not is_instance_valid(_thread_btn) or not is_instance_valid(_llm_client):
		return
	_popup.clear()
	_popup_thread_ids.clear()

	_add_popup_action("New Chat", 1000, IconLoader.PLUS_SVG)
	_add_popup_action("Rename Current Chat...", 1001, IconLoader.EDIT_SVG)
	_add_popup_action("Delete Current Chat", 1002, IconLoader.TRASH_SVG)
	_popup.add_separator()

	var active_id: String = str(_llm_client.get_active_thread_id())
	var threads: Array = _llm_client.list_threads()
	for i in range(threads.size()):
		var t: Dictionary = threads[i]
		var tid := str(t.get("id", ""))
		var title := str(t.get("title", "New Chat"))
		var cnt := int(t.get("message_count", 0))
		_popup_thread_ids.append(tid)
		_popup.add_check_item("%s (%d)" % [title, cnt], i)
		_popup.set_item_checked(_popup.get_item_count() - 1, tid == active_id)

	_popup.reset_size()
	var pos := _thread_btn.get_screen_position()
	_popup.popup(Rect2i(Vector2i(int(pos.x), int(pos.y + _thread_btn.size.y) + 4), Vector2i.ZERO))


func _add_popup_action(label: String, id: int, svg_path: String) -> void:
	var ic: Texture2D = _icons.get_svg_icon(svg_path, 14) if _icons else null
	if ic:
		_popup.add_icon_item(ic, label, id)
	else:
		_popup.add_item(label, id)


func _on_popup_id_pressed(id: int) -> void:
	if id == 1000:
		_on_new_chat_pressed()
		return
	if id == 1001:
		_open_rename_dialog()
		return
	if id == 1002:
		if is_instance_valid(_llm_client) and _llm_client.has_method("delete_thread"):
			_llm_client.delete_thread(_llm_client.get_active_thread_id())
			refresh_title()
			if _on_thread_reloaded_cb.is_valid():
				_on_thread_reloaded_cb.call()
		return
	if id >= 0 and id < _popup_thread_ids.size():
		var target_id := _popup_thread_ids[id]
		if is_instance_valid(_llm_client) and target_id != str(_llm_client.get_active_thread_id()):
			_llm_client.switch_thread(target_id)
			refresh_title()
			if _on_thread_reloaded_cb.is_valid():
				_on_thread_reloaded_cb.call()


func _open_rename_dialog() -> void:
	if not is_instance_valid(_rename_dialog):
		_rename_dialog = ConfirmationDialog.new()
		_rename_dialog.name = "RenameThreadDialog"
		_rename_dialog.title = "Rename Chat Thread"
		_rename_dialog.min_size = Vector2i(320, 110)
		_rename_input = LineEdit.new()
		_rename_input.placeholder_text = "Enter thread title..."
		_rename_dialog.add_child(_rename_input)
		_rename_dialog.confirmed.connect(_on_rename_confirmed)
		_rename_input.text_submitted.connect(func(_t: String):
			_on_rename_confirmed()
			_rename_dialog.hide()
		)
		if is_instance_valid(_host):
			_host.add_child(_rename_dialog)

	var cur_title: String = str(_llm_client.get_active_thread_title()) if is_instance_valid(_llm_client) else ""
	_rename_input.text = cur_title
	_rename_dialog.popup_centered()
	_rename_input.grab_focus()
	_rename_input.select_all()


func _on_rename_confirmed() -> void:
	if not is_instance_valid(_llm_client) or not is_instance_valid(_rename_input):
		return
	var new_title := _rename_input.text.strip_edges()
	if not new_title.is_empty():
		_llm_client.rename_thread(_llm_client.get_active_thread_id(), new_title)
		refresh_title(new_title)
