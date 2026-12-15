@tool
extends RefCounted

## Manages the dock header token usage stats button and breakdown popup menu.

const IconLoader = preload("res://addons/LittleHelper/src/ui/icon_loader.gd")

var _host: Control = null
var _icons: RefCounted = null
var _llm_client = null
var _provider_option: OptionButton = null
var _model_input: LineEdit = null
var _usage_stats_button: Button = null
var _usage_popup: PopupMenu = null


func setup(
	host: Control,
	header_box: HBoxContainer,
	clear_button: Button,
	provider_option: OptionButton,
	model_input: LineEdit,
	llm_client,
	icons: RefCounted
) -> void:
	_host = host
	_provider_option = provider_option
	_model_input = model_input
	_llm_client = llm_client
	_icons = icons
	if not is_instance_valid(header_box):
		return

	_usage_stats_button = Button.new()
	_usage_stats_button.name = "UsageStatsButton"
	_usage_stats_button.flat = true
	_usage_stats_button.custom_minimum_size = Vector2(0, 28)
	_usage_stats_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_usage_stats_button.text = "0 tok"
	_usage_stats_button.tooltip_text = "View token consumption & chat context stats"
	_usage_stats_button.add_theme_color_override("font_color", Color(0.65, 0.85, 0.75))
	_usage_stats_button.pressed.connect(_on_usage_stats_pressed)
	header_box.add_child(_usage_stats_button)
	if is_instance_valid(clear_button):
		header_box.move_child(_usage_stats_button, clear_button.get_index())

	_usage_popup = PopupMenu.new()
	_usage_popup.name = "UsageStatsPopup"
	_usage_popup.id_pressed.connect(_on_usage_popup_id_pressed)
	host.add_child(_usage_popup)
	update_icon()


func update_icon() -> void:
	if is_instance_valid(_usage_stats_button) and _icons:
		var chart_icon: Texture2D = _icons.get_svg_icon(IconLoader.CHART_SVG, 14)
		if chart_icon:
			_usage_stats_button.icon = chart_icon


func set_visible(vis: bool) -> void:
	if is_instance_valid(_usage_stats_button):
		_usage_stats_button.visible = vis


func refresh() -> void:
	if not is_instance_valid(_usage_stats_button):
		return
	if not is_instance_valid(_llm_client):
		_usage_stats_button.text = "0 tok"
		return
	var sess: Dictionary = _llm_client.get_session_usage()
	var last: Dictionary = _llm_client.get_last_usage()
	var ctx: Dictionary = _llm_client.get_context_stats()
	var sess_total := int(sess.get("total_tokens", 0))
	_usage_stats_button.text = "%s tok" % format_token_count(sess_total)
	_usage_stats_button.tooltip_text = "Session: %d tok (%d reqs)\nLast Turn: %d in / %d out\nThread: %d/%d saved (LLM window: %d/%d, ~%d est. tok)" % [
		sess_total, int(sess.get("requests", 0)),
		int(last.get("prompt_tokens", 0)), int(last.get("completion_tokens", 0)),
		int(ctx.get("messages", 0)), int(ctx.get("max_messages", 60)),
		int(ctx.get("api_messages", 0)), int(ctx.get("api_max", 8)), int(ctx.get("est_tokens", 0))
	]


static func format_token_count(count: int) -> String:
	if count >= 1000000:
		return "%.1fM" % (float(count) / 1000000.0)
	if count >= 1000:
		return "%.1fk" % (float(count) / 1000.0)
	return str(count)


func _popup_below_button(popup: PopupMenu, btn: Button, align_right: bool = false) -> void:
	popup.reset_size()
	var screen_pos: Vector2 = btn.get_screen_position()
	var px := int(screen_pos.x + btn.size.x) - popup.size.x if align_right else int(screen_pos.x)
	var py := int(screen_pos.y + btn.size.y) + 4
	popup.popup(Rect2i(Vector2i(px, py), Vector2i.ZERO))


func _on_usage_stats_pressed() -> void:
	if not is_instance_valid(_usage_popup) or not is_instance_valid(_usage_stats_button):
		return
	_usage_popup.clear()
	var p_name := _provider_option.get_item_text(_provider_option.selected) if is_instance_valid(_provider_option) and _provider_option.selected >= 0 else "Provider"
	var m_name := _model_input.text.strip_edges() if is_instance_valid(_model_input) else ""
	var last: Dictionary = _llm_client.get_last_usage() if is_instance_valid(_llm_client) else {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
	var sess: Dictionary = _llm_client.get_session_usage() if is_instance_valid(_llm_client) else {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "requests": 0}
	var ctx: Dictionary = _llm_client.get_context_stats() if is_instance_valid(_llm_client) else {"messages": 0, "max_messages": 10, "est_tokens": 0}

	_usage_popup.add_item("Active: %s (%s)" % [m_name, p_name], 0)
	_usage_popup.add_item("Last Turn: %d in / %d out (%d total)" % [int(last.get("prompt_tokens", 0)), int(last.get("completion_tokens", 0)), int(last.get("total_tokens", 0))], 1)
	_usage_popup.add_item("Session Total: %d tok (%d requests)" % [int(sess.get("total_tokens", 0)), int(sess.get("requests", 0))], 2)
	_usage_popup.add_item("Thread: %d/%d saved | LLM Window: %d/%d (~%d est. tok)" % [int(ctx.get("messages", 0)), int(ctx.get("max_messages", 60)), int(ctx.get("api_messages", 0)), int(ctx.get("api_max", 8)), int(ctx.get("est_tokens", 0))], 3)
	_usage_popup.add_separator()
	_usage_popup.add_item("Copy Usage Summary", 100)
	var copy_ic: Texture2D = _icons.get_svg_icon(IconLoader.COPY_SVG, 14) if _icons else null
	if copy_ic:
		_usage_popup.set_item_icon(_usage_popup.get_item_count() - 1, copy_ic)
	_usage_popup.add_item("Reset Session Stats", 101)
	var trash_ic: Texture2D = _icons.get_svg_icon(IconLoader.TRASH_SVG, 14) if _icons else null
	if trash_ic:
		_usage_popup.set_item_icon(_usage_popup.get_item_count() - 1, trash_ic)

	_popup_below_button(_usage_popup, _usage_stats_button, true)


func _on_usage_popup_id_pressed(id: int) -> void:
	if id == 100:
		DisplayServer.clipboard_set(_usage_stats_button.tooltip_text if is_instance_valid(_usage_stats_button) else "")
	elif id == 101:
		if is_instance_valid(_llm_client):
			_llm_client.reset_session_usage()
		refresh()
