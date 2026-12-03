@tool
@icon('res://addons/LittleHelper/icon.svg')
extends MarginContainer

## Main LittleHelper dock controller; delegates icons, settings, updater, and slash commands to focused helpers.

@onready var status_box: HBoxContainer = $VBoxContainer/HeaderBox/StatusBox
@onready var status_icon: TextureRect = $VBoxContainer/HeaderBox/StatusBox/StatusIcon
@onready var status_label: Label = $VBoxContainer/HeaderBox/StatusBox/StatusLabel
@onready var settings_button: Button = $VBoxContainer/HeaderBox/SettingsButton
@onready var clear_button: Button = $VBoxContainer/HeaderBox/ClearButton
@onready var chat_scroll: ScrollContainer = $VBoxContainer/ChatScroll
@onready var message_list: VBoxContainer = $VBoxContainer/ChatScroll/MessageList
@onready var autocomplete_box: PanelContainer = $VBoxContainer/AutocompleteBox
@onready var autocomplete_list: ItemList = $VBoxContainer/AutocompleteBox/AutocompleteList
@onready var context_chips_bar: HFlowContainer = $VBoxContainer/ContextChipsBar
@onready var input_box: HBoxContainer = $VBoxContainer/InputBox
@onready var attach_button: Button = $VBoxContainer/InputBox/AttachButton
@onready var prompt_input: TextEdit = $VBoxContainer/InputBox/PromptInput
@onready var send_button: Button = $VBoxContainer/InputBox/SendButton

signal settings_saved

# Settings Overlay and Panel
@onready var settings_overlay: Control = $SettingsOverlay
@onready var settings_panel: PanelContainer = $SettingsOverlay/SettingsPanel
@onready var close_settings_button: Button = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsHeader/CloseSettingsButton
@onready var mode_option: OptionButton = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/ModeOption
@onready var direct_ai_section: VBoxContainer = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/DirectAiSection
@onready var provider_option: OptionButton = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/DirectAiSection/ProviderOption
@onready var model_input: LineEdit = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/DirectAiSection/ModelInput
@onready var api_key_input: LineEdit = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/DirectAiSection/ApiKeyInput
@onready var endpoint_input: LineEdit = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/DirectAiSection/EndpointInput
@onready var temp_label: Label = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/DirectAiSection/TempLabel
@onready var temp_slider: HSlider = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/DirectAiSection/TempSlider

@onready var mcp_section: VBoxContainer = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/McpSection
@onready var mcp_port_input: LineEdit = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/McpSection/McpPortBox/McpPortInput
@onready var mcp_snippet: TextEdit = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/McpSection/McpSnippet
@onready var copy_config_button: Button = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/McpSection/CopyConfigButton
@onready var mcp_feedback_label: Label = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout/McpSection/McpFeedbackLabel

@onready var save_status_label: Label = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsFooter/SaveStatusLabel
@onready var save_settings_button: Button = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsFooter/SaveSettingsButton

const INITIAL_GREETING := "Hi! Ask me anything, use [color=#66ccff][b]@[/b][/color] to attach editor context (@script, @node, @tree), or [color=#eebb44][b]/[/b][/color] for actions.\nClick [b]+[/b] to attach files or resources."
const LLMClient = preload("res://addons/LittleHelper/src/agent/llm_client.gd")
const Utils = preload("res://addons/LittleHelper/src/tools/tool_utils.gd")
const ToolRegistry = preload("res://addons/LittleHelper/src/core/tool_registry.gd")
const IconLoader = preload("res://addons/LittleHelper/src/ui/icon_loader.gd")
const SlashCommands = preload("res://addons/LittleHelper/src/ui/slash_commands.gd")
const DockSettings = preload("res://addons/LittleHelper/src/ui/dock_settings.gd")
const PluginUpdater = preload("res://addons/LittleHelper/src/core/plugin_updater.gd")
const ChatBubbles = preload("res://addons/LittleHelper/src/ui/chat_bubbles.gd")
const MarkdownRenderer = preload("res://addons/LittleHelper/src/ui/markdown_renderer.gd")

var _icons = null
var _settings = null
var _updater: Node = null
var _llm_client: Node = null

var _is_busy: bool = false
var _spin_tween: Tween = null
var _attach_popup: PopupMenu = null
var _file_dialog: FileDialog = null
var _apply_diff_dialog: ConfirmationDialog = null
var _apply_diff_label: RichTextLabel = null
var _pending_script_apply: Dictionary = {}
var _script_backups: Array[Dictionary] = []
var _code_blocks: Array[String] = []
var _chat_turns: Array[Dictionary] = []
var _attached_contexts: Array[String] = []
var _active_prompt_text: String = ""
var _active_prompt_attachments: Array[String] = []
var _active_prompt_hist_idx: int = -1
var _streaming_row: Control = null
var _streaming_col: Control = null
var _streaming_rtl: RichTextLabel = null
var _streaming_dots: Control = null
var _streaming_think: Dictionary = {}
var _streaming_tools: Dictionary = {}
var _streaming_vbox: VBoxContainer = null
var _tool_confirm_card: Control = null
var _streaming_tool_lines: Array[String] = []
var _streaming_text: String = ""
var _streaming_thinking: String = ""
var _last_stream_render_msec: int = -1000
var _last_think_render_msec: int = -1000
const STREAM_RENDER_INTERVAL_MSEC := 65
var _prompt_history: Array[String] = []
var _prompt_history_idx: int = -1
var _prompt_draft: String = ""
var _is_navigating_history: bool = false

var thinking_level_option: OptionButton = null
var custom_instructions_edit: TextEdit = null
var show_tooltips_check: CheckBox = null
var _show_input_tooltips: bool = true
var show_timestamps_check: CheckBox = null
var enable_tools_check: CheckBox = null
var _show_timestamps: bool = true
var _timestamp_timer: Timer = null
var _default_prompt_tooltip: String = ""
var _default_attach_tooltip: String = ""
var _usage_stats_button: Button = null
var _usage_popup: PopupMenu = null


func _ready() -> void:
	_icons = IconLoader.new()
	_settings = DockSettings.new(self)
	_updater = PluginUpdater.new()
	add_child(_updater)
	
	status_icon.custom_minimum_size = Vector2(16, 16)
	status_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_icon.pivot_offset = Vector2(8, 8)
	status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	set_idle()
	
	_connect_signals()
	
	settings_overlay.visible = false
	_settings.setup_ui()
	var form_layout: VBoxContainer = $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll/FormLayout
	_updater.setup_ui(form_layout, _icons)
	_apply_panel_style()
	_setup_usage_stats_ui()
	_setup_attach_popup()
	if is_instance_valid(prompt_input):
		_default_prompt_tooltip = prompt_input.tooltip_text
	if is_instance_valid(attach_button):
		_default_attach_tooltip = attach_button.tooltip_text
	_settings.load_settings()
	
	_update_button_icons()
	_hide_autocomplete()
	
	if not _llm_client:
		_llm_client = LLMClient.new()
		add_child(_llm_client)
		_llm_client.response_received.connect(_on_llm_response)
		_llm_client.stream_chunk.connect(_on_llm_stream_chunk)
		_llm_client.thinking_chunk.connect(_on_llm_thinking_chunk)
		_llm_client.tool_call_started.connect(_on_llm_tool_call_started)
		_llm_client.tool_call_finished.connect(_on_llm_tool_call_finished)
		_llm_client.tool_confirmation_requested.connect(_on_llm_tool_confirmation_requested)
		_llm_client.request_failed.connect(_on_llm_error)
		_llm_client.status_changed.connect(_on_llm_status_changed)
		_llm_client.usage_updated.connect(_on_llm_usage_updated)
	
	_restore_chat_history()
	_refresh_usage_display()
	
	_timestamp_timer = Timer.new()
	_timestamp_timer.name = "TimestampRefreshTimer"
	_timestamp_timer.wait_time = 30.0
	_timestamp_timer.autostart = true
	_timestamp_timer.timeout.connect(_refresh_message_timestamps)
	add_child(_timestamp_timer)


func _connect_signals() -> void:
	chat_scroll.resized.connect(_on_chat_scroll_resized)
	attach_button.pressed.connect(_on_attach_button_pressed)
	send_button.pressed.connect(_on_send_pressed)
	prompt_input.text_changed.connect(_on_prompt_text_changed)
	prompt_input.gui_input.connect(_on_prompt_gui_input)
	autocomplete_list.item_clicked.connect(_on_autocomplete_item_clicked)
	clear_button.pressed.connect(_on_clear_pressed)
	
	settings_button.pressed.connect(func(): _settings.toggle_settings())
	close_settings_button.pressed.connect(func(): _settings.close_settings())
	mode_option.item_selected.connect(func(idx: int): _settings.on_mode_selected(idx))
	provider_option.item_selected.connect(func(idx: int): _settings.on_provider_selected(idx))
	temp_slider.value_changed.connect(func(val: float): temp_label.text = "Temperature: %.2f" % val)
	copy_config_button.pressed.connect(func(): _settings.copy_mcp_config())
	mcp_port_input.text_changed.connect(func(_t: String): _settings.update_mcp_snippet())
	save_settings_button.pressed.connect(func(): _settings.save_settings())
	resized.connect(func(): _settings.on_dock_resized())
	settings_overlay.resized.connect(func(): _settings.on_dock_resized())


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready():
		_apply_panel_style()
		_update_button_icons()


func _open_settings() -> void:
	if _settings:
		_settings.open_settings()


func _on_mode_selected(idx: int) -> void:
	if _settings:
		_settings.on_mode_selected(idx)


func _on_check_updates_pressed() -> void:
	if is_instance_valid(_updater):
		_updater.check_for_updates()


func _get_svg_icon(path: String, target_size: int = 16) -> Texture2D:
	return _icons.get_svg_icon(path, target_size) if _icons else null


func _make_recessed_scroll_style(bg: Color, dark_2: Color, border: Color, pad_h: int, pad_v: int) -> StyleBoxFlat:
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


func _apply_elevated_input_styles(ctrl: Control, bg: Color, dark_1: Color, border: Color, accent: Color, pad_v: int = 5) -> void:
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


func _apply_panel_style() -> void:
	var colors := _get_bubble_theme_colors()
	var bg: Color = colors.get("bg", Color(0.14, 0.16, 0.20, 1.0))
	var dark_1: Color = colors.get("dark_1", Color(0.14, 0.16, 0.20, 1.0))
	var dark_2: Color = colors.get("dark_2", Color(0.11, 0.13, 0.16, 1.0))
	var border: Color = colors.get("border", Color(0.25, 0.28, 0.35, 1.0))
	var accent: Color = colors.get("accent", Color(0.35, 0.62, 0.95, 1.0))
	
	if is_instance_valid(chat_scroll):
		chat_scroll.add_theme_stylebox_override("panel", _make_recessed_scroll_style(bg, dark_2, border, 6, 8))
	
	var settings_scroll := $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll as ScrollContainer
	if is_instance_valid(settings_scroll):
		settings_scroll.add_theme_stylebox_override("panel", _make_recessed_scroll_style(bg, dark_2, border, 8, 8))
	
	_apply_elevated_input_styles(prompt_input, bg, dark_1, border, accent, 6)
	for input_ctrl in [model_input, api_key_input, endpoint_input, mcp_port_input, custom_instructions_edit, mcp_snippet]:
		_apply_elevated_input_styles(input_ctrl, bg, dark_1, border, accent, 5)
	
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
		ac_sb.border_width_left = 1
		ac_sb.border_width_top = 1
		ac_sb.border_width_right = 1
		ac_sb.border_width_bottom = 1
		ac_sb.border_color = border
		ac_sb.corner_radius_top_left = 4
		ac_sb.corner_radius_top_right = 4
		ac_sb.set_content_margin_all(4)
		autocomplete_box.add_theme_stylebox_override("panel", ac_sb)
	
	if is_instance_valid(autocomplete_list):
		autocomplete_list.add_theme_stylebox_override("panel", StyleBoxEmpty.new())


func _update_button_icons() -> void:
	_assign_button_icon(settings_button, IconLoader.SETTINGS_SVG, "Tools", 16)
	_assign_button_icon(clear_button, IconLoader.TRASH_SVG, "Remove", 16)
	_update_send_button_state()
	if is_instance_valid(attach_button):
		_assign_button_icon(attach_button, IconLoader.PLUS_SVG, "Add", 16)
		attach_button.text = "" if attach_button.icon else "+"
	if is_instance_valid(close_settings_button):
		_assign_button_icon(close_settings_button, IconLoader.CROSS_SVG, "Close", 14)
		close_settings_button.text = ""
	if is_instance_valid(_usage_stats_button):
		var chart_icon := _get_svg_icon(IconLoader.CHART_SVG, 14)
		if chart_icon:
			_usage_stats_button.icon = chart_icon


func _assign_button_icon(btn: Button, svg_path: String, fallback_theme: String, sz: int) -> void:
	if not is_instance_valid(btn):
		return
	var icon := _get_svg_icon(svg_path, sz)
	if icon:
		btn.icon = icon
	elif Engine.is_editor_hint() and has_theme_icon(fallback_theme, "EditorIcons"):
		btn.icon = get_theme_icon(fallback_theme, "EditorIcons")


func set_input_tooltips_enabled(enabled: bool) -> void:
	_show_input_tooltips = enabled
	if is_instance_valid(prompt_input):
		prompt_input.tooltip_text = _default_prompt_tooltip if enabled else ""
	if is_instance_valid(attach_button):
		attach_button.tooltip_text = _default_attach_tooltip if enabled else ""
	_update_send_button_state()


func set_timestamps_enabled(enabled: bool) -> void:
	_show_timestamps = enabled
	_refresh_message_timestamps()


func _refresh_message_timestamps() -> void:
	if not is_instance_valid(message_list):
		return
	var now_ts := int(Time.get_unix_time_from_system())
	for child in message_list.get_children():
		ChatBubbles.refresh_row_timestamp(child, _show_timestamps, now_ts)


func _update_send_button_state() -> void:
	if not is_instance_valid(send_button):
		return
	if _is_busy:
		send_button.text = "Stop"
		send_button.tooltip_text = "Cancel active request" if _show_input_tooltips else ""
		if Engine.is_editor_hint() and has_theme_icon("Stop", "EditorIcons"):
			send_button.icon = get_theme_icon("Stop", "EditorIcons")
		else:
			send_button.icon = _get_svg_icon(IconLoader.CROSS_SVG, 16)
	else:
		send_button.text = "Send"
		send_button.tooltip_text = "Send message (Enter)" if _show_input_tooltips else ""
		_assign_button_icon(send_button, IconLoader.SEND_SVG, "ArrowUp", 16)


func _show_header_brand() -> void:
	if _spin_tween and _spin_tween.is_valid():
		_spin_tween.kill()
		_spin_tween = null
	if is_instance_valid(status_icon):
		status_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		status_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		status_icon.custom_minimum_size = Vector2(16, 16)
		status_icon.texture = ResourceLoader.load(ChatBubbles.MASCOT_ICON_PATH) as Texture2D if ResourceLoader.exists(ChatBubbles.MASCOT_ICON_PATH) else null
		status_icon.modulate = Color.WHITE
		status_icon.pivot_offset = Vector2(8, 8)
		status_icon.rotation = 0.0
		status_icon.visible = (status_icon.texture != null)
	if is_instance_valid(status_label):
		status_label.text = "LittleHelper"
		status_label.tooltip_text = ""
		status_label.add_theme_color_override("font_color", Color(0.45, 0.80, 0.98, 0.95))
		status_label.visible = true


func set_idle() -> void:
	_is_busy = false
	_show_header_brand()
	_update_send_button_state()


func set_busy(_message: String = "Thinking...") -> void:
	_is_busy = true
	_show_header_brand()
	_update_send_button_state()


func set_error(message: String = "Error") -> void:
	_is_busy = false
	if _spin_tween and _spin_tween.is_valid():
		_spin_tween.kill()
		_spin_tween = null
	var icon: Texture2D = _icons.get_indicator_icon(self, "error") if _icons else null
	if is_instance_valid(status_icon):
		status_icon.texture = icon
		status_icon.modulate = Color(1.0, 0.35, 0.35, 1.0)
		status_icon.pivot_offset = Vector2(8, 8)
		status_icon.rotation = 0.0
		status_icon.visible = (icon != null)
	if is_instance_valid(status_label):
		status_label.text = message
		status_label.tooltip_text = message
		status_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45, 1.0))
		status_label.visible = not message.is_empty()
	_update_send_button_state()


func _on_prompt_text_changed() -> void:
	if not _is_navigating_history:
		_prompt_history_idx = -1
	_update_prompt_height()
	_update_autocomplete()


func _update_prompt_height() -> void:
	if not is_instance_valid(prompt_input):
		return
	var line_count := prompt_input.get_total_visible_line_count()
	if line_count > 5:
		prompt_input.scroll_fit_content_height = false
		prompt_input.custom_minimum_size.y = 112.0
	else:
		prompt_input.scroll_fit_content_height = true
		prompt_input.custom_minimum_size.y = 34.0


func _get_caret_offset() -> int:
	var line := prompt_input.get_caret_line()
	var col := prompt_input.get_caret_column()
	var offset := 0
	for i in range(line):
		offset += prompt_input.get_line(i).length() + 1
	return offset + col


func _set_caret_offset(offset: int) -> void:
	var remaining := maxi(offset, 0)
	var line_count := prompt_input.get_line_count()
	for i in range(line_count):
		var line_len := prompt_input.get_line(i).length()
		if remaining <= line_len or i == line_count - 1:
			prompt_input.set_caret_line(i)
			prompt_input.set_caret_column(mini(remaining, line_len))
			return
		remaining -= line_len + 1


func _find_last_whitespace(s: String) -> int:
	return maxi(s.rfind(" "), maxi(s.rfind("\n"), s.rfind("\t")))


func _update_autocomplete(text: String = "") -> void:
	var raw_text := prompt_input.text if text.is_empty() else text
	var caret := _get_caret_offset() if text.is_empty() else text.length()
	var text_before_caret := raw_text.substr(0, caret)
	var last_ws := _find_last_whitespace(text_before_caret)
	var current_word := text_before_caret.substr(last_ws + 1)
	
	var is_slash_cmd := (last_ws == -1 and current_word.begins_with("/"))
	var is_mention := current_word.begins_with("@")
	if not is_slash_cmd and not is_mention:
		_hide_autocomplete()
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
		_hide_autocomplete()
		return
	
	autocomplete_list.clear()
	for item in matches:
		var display_name := str(item.get("display", item["name"]))
		var label := "%s  —  %s" % [display_name, item["desc"]]
		var icon: Texture2D = _icons.get_mention_icon(self, item["name"]) if is_mention else _icons.get_command_icon(self, item["name"])
		var idx := autocomplete_list.add_item(label, icon)
		autocomplete_list.set_item_metadata(idx, item["name"])
		autocomplete_list.set_item_tooltip(idx, str(item["name"]) if item.has("display") else str(item["desc"]))
	
	autocomplete_list.select(0)
	autocomplete_list.ensure_current_is_visible()
	autocomplete_box.custom_minimum_size.y = clampf(matches.size() * 26.0 + 10.0, 36.0, 140.0)
	autocomplete_box.visible = true


func _on_prompt_gui_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.is_pressed()):
		return
	match event.keycode:
		KEY_UP:
			if autocomplete_box.visible:
				_navigate_autocomplete(-1)
				prompt_input.accept_event()
			elif _should_navigate_prompt_history(-1, event.alt_pressed):
				_navigate_prompt_history(-1)
				prompt_input.accept_event()
		KEY_DOWN:
			if autocomplete_box.visible:
				_navigate_autocomplete(1)
				prompt_input.accept_event()
			elif _should_navigate_prompt_history(1, event.alt_pressed):
				_navigate_prompt_history(1)
				prompt_input.accept_event()
		KEY_TAB:
			if autocomplete_box.visible and autocomplete_list.item_count > 0:
				_apply_selected_autocomplete()
				prompt_input.accept_event()
			else:
				_update_autocomplete()
				if autocomplete_box.visible and autocomplete_list.item_count > 0:
					_apply_selected_autocomplete()
					prompt_input.accept_event()
		KEY_ENTER, KEY_KP_ENTER:
			if autocomplete_box.visible and autocomplete_list.item_count > 0:
				_apply_selected_autocomplete()
				prompt_input.accept_event()
			elif not event.shift_pressed and not event.ctrl_pressed and not event.alt_pressed:
				_on_prompt_submitted(prompt_input.text)
				prompt_input.accept_event()
		KEY_ESCAPE:
			if autocomplete_box.visible:
				_hide_autocomplete()
				prompt_input.accept_event()


func _navigate_autocomplete(direction: int) -> void:
	var count := autocomplete_list.item_count
	if count == 0:
		return
	var selected := autocomplete_list.get_selected_items()
	var current := selected[0] if selected.size() > 0 else 0
	autocomplete_list.select(posmod(current + direction, count))
	autocomplete_list.ensure_current_is_visible()


func _apply_selected_autocomplete() -> void:
	var selected := autocomplete_list.get_selected_items()
	_apply_autocomplete_index(selected[0] if selected.size() > 0 else 0)


func _on_autocomplete_item_clicked(index: int, _at_position: Vector2, _mouse_button_index: int) -> void:
	_apply_autocomplete_index(index)


func _apply_autocomplete_index(index: int) -> void:
	if index < 0 or index >= autocomplete_list.item_count:
		return
	var item_name: String = autocomplete_list.get_item_metadata(index)
	var text := prompt_input.text
	var caret := _get_caret_offset()
	var word_start := _find_last_whitespace(text.substr(0, caret)) + 1
	if item_name == "@Browse..." or item_name.begins_with("res://"):
		var after := text.substr(caret)
		var before := text.substr(0, word_start)
		if before.ends_with(" ") and after.begins_with(" "):
			after = after.substr(1)
		prompt_input.text = before + after
		_set_caret_offset(word_start)
		_update_prompt_height()
		_hide_autocomplete()
		if item_name == "@Browse...":
			_open_file_dialog()
		else:
			_add_context_chip(item_name)
		return
	prompt_input.text = text.substr(0, word_start) + item_name + " " + text.substr(caret)
	_set_caret_offset(word_start + item_name.length() + 1)
	_update_prompt_height()
	_hide_autocomplete()
	prompt_input.grab_focus()


func _hide_autocomplete() -> void:
	if is_instance_valid(autocomplete_box):
		autocomplete_box.visible = false
	if is_instance_valid(autocomplete_list):
		autocomplete_list.clear()


func _show_greeting() -> void:
	_append_message("LittleHelper", INITIAL_GREETING, false, "", -1, "", true)


func _on_send_pressed() -> void:
	if _is_busy:
		var partial_text := _streaming_text.strip_edges()
		var partial_thinking := _streaming_thinking.strip_edges()
		var partial_tools := _streaming_tool_lines.duplicate()
		_clear_streaming_bubble()
		var cancelled_prompt := _active_prompt_text
		var cancelled_atts := _active_prompt_attachments.duplicate()
		var cancelled_idx := _active_prompt_hist_idx
		_active_prompt_text = ""
		_active_prompt_attachments.clear()
		_active_prompt_hist_idx = -1
		if _llm_client and _llm_client.has_method("cancel_request"):
			_llm_client.cancel_request()
		else:
			set_idle()
		if not partial_text.is_empty():
			var cancelled_md := partial_text + "\n\n*[Cancelled]*"
			_append_message("LittleHelper", cancelled_md, true, cancelled_prompt, cancelled_idx, partial_text, false, true, -1, cancelled_atts, "", partial_thinking, partial_tools)
		elif not partial_thinking.is_empty():
			_append_message("LittleHelper", "*[Cancelled during thinking]*", true, cancelled_prompt, cancelled_idx, partial_thinking, false, true, -1, cancelled_atts, "", partial_thinking, partial_tools)
		elif not cancelled_prompt.is_empty():
			_append_message("LittleHelper", "[color=#999999]Request cancelled.[/color]", true, cancelled_prompt, cancelled_idx, "Request cancelled.", false, false, -1, cancelled_atts, "", "", partial_tools)
		return
	_on_prompt_submitted(prompt_input.text)


func _on_prompt_submitted(text: String) -> void:
	if _is_busy:
		return
	var clean_text := text.strip_edges()
	if autocomplete_box.visible and autocomplete_list.item_count > 0:
		var sel := autocomplete_list.get_selected_items()
		var candidate: String = autocomplete_list.get_item_metadata(sel[0] if sel.size() > 0 else 0)
		if candidate != "@Browse..." and not candidate.begins_with("res://") and not clean_text.contains(" ") and not clean_text.contains("\n") and candidate.begins_with(clean_text):
			clean_text = candidate
	
	_hide_autocomplete()
	if clean_text.is_empty() and _attached_contexts.is_empty():
		return
	
	var attached_snapshot := _attached_contexts.duplicate()
	var display_text := clean_text
	if not attached_snapshot.is_empty():
		var chip_labels: Array[String] = []
		for tok in attached_snapshot:
			if not clean_text.contains(tok):
				chip_labels.append(tok)
		if not chip_labels.is_empty():
			var joined_chips := " ".join(chip_labels)
			display_text = joined_chips if display_text.is_empty() else "%s\n%s" % [joined_chips, display_text]
	
	_record_prompt_history(clean_text if not clean_text.is_empty() else display_text)
	_prompt_history_idx = -1
	_prompt_draft = ""
	prompt_input.clear()
	_clear_context_chips()
	_update_prompt_height()
	
	var mode_status := _build_mode_status_text()
	var cmd_res: Dictionary = SlashCommands.try_execute(clean_text, mode_status) if not clean_text.is_empty() else {"handled": false}
	var is_mcp_mode := is_instance_valid(mode_option) and mode_option.selected == 1
	var hist_idx_before := -1
	if not cmd_res.get("handled", false) and not is_mcp_mode and _llm_client and _llm_client.has_method("get_history_count"):
		hist_idx_before = mini(_llm_client.get_history_count(), 9)
	
	_append_message("You", display_text, true, "", hist_idx_before, display_text, false, false, -1, attached_snapshot, clean_text)
	
	if cmd_res.get("handled", false):
		match cmd_res.get("action", ""):
			"clear":
				_on_clear_pressed()
			"error":
				set_error("Connection error")
				get_tree().create_timer(3.0).timeout.connect(func():
					if is_instance_valid(self):
						set_idle()
				)
			"reply":
				_append_message("LittleHelper", str(cmd_res.get("text", "")), true)
		return
	
	if is_mcp_mode:
		_append_message("LittleHelper", "LittleHelper is set to [b]External Agent (MCP Bridge)[/b] mode.\n\n• Talk to your agent in your IDE (Antigravity, Cursor, Claude Desktop) to inspect & modify Godot live.\n• To chat directly in this dock using an API key or local Ollama, open Settings (gear icon) and select [b]In-Engine Chat[/b].", false)
		return
	
	_dispatch_prompt_to_llm(clean_text, hist_idx_before, attached_snapshot)


func _dispatch_prompt_to_llm(prompt_text: String, hist_idx_before: int, attachments: Array[String] = []) -> void:
	_active_prompt_text = prompt_text
	_active_prompt_attachments = attachments.duplicate()
	_active_prompt_hist_idx = hist_idx_before
	if _llm_client:
		var context_query := prompt_text
		for tok in attachments:
			if not context_query.contains(tok):
				context_query += (" " + tok) if not context_query.is_empty() else tok
		var base_prompt := prompt_text if not prompt_text.is_empty() else "Please review the attached context: %s" % ", ".join(attachments)
		_llm_client.send_chat(base_prompt + SlashCommands.gather_prompt_context(context_query))
	else:
		_active_prompt_text = ""
		_active_prompt_attachments.clear()
		_active_prompt_hist_idx = -1
		_append_message("LittleHelper", "[color=#ff6666]Error: LLM client is not initialized.[/color]", false)


func _build_mode_status_text() -> String:
	var cur_mode := mode_option.selected if is_instance_valid(mode_option) else 0
	var mode_name := mode_option.get_item_text(cur_mode) if is_instance_valid(mode_option) and cur_mode >= 0 else "In-Engine Chat"
	if cur_mode == 1:
		var port_txt := mcp_port_input.text.strip_edges() if is_instance_valid(mcp_port_input) else "9099"
		return "%s (port %s)" % [mode_name, port_txt]
	return mode_name


func _clear_streaming_bubble() -> void:
	if is_instance_valid(_streaming_dots):
		ChatBubbles.stop_thinking_wave(_streaming_dots)
	if is_instance_valid(_tool_confirm_card):
		_tool_confirm_card.queue_free()
	if is_instance_valid(_streaming_row):
		var parent := _streaming_row.get_parent()
		if is_instance_valid(parent):
			parent.remove_child(_streaming_row)
		_streaming_row.queue_free()
	_streaming_row = null
	_streaming_col = null
	_streaming_vbox = null
	_streaming_rtl = null
	_streaming_dots = null
	_streaming_think = {}
	_streaming_tools = {}
	_tool_confirm_card = null
	_streaming_tool_lines.clear()
	_streaming_text = ""
	_streaming_thinking = ""
	_last_stream_render_msec = -1000
	_last_think_render_msec = -1000


func _ensure_streaming_row(show_dots: bool) -> bool:
	if not is_instance_valid(message_list):
		return false
	if is_instance_valid(_streaming_row) and is_instance_valid(_streaming_rtl):
		return false
	var created: Dictionary = ChatBubbles.create_streaming_ai_row(_get_bubble_theme_colors(), _on_chat_meta_clicked, show_dots)
	_streaming_row = created["row"]
	_streaming_col = created["col"]
	_streaming_vbox = created.get("vbox", null)
	_streaming_rtl = created["rtl"]
	_streaming_dots = created["dots"]
	_streaming_think = created.get("think", {})
	_streaming_tools = created.get("tools", {})
	_hide_starter_chips()
	message_list.add_child(_streaming_row)
	return true


func _hide_thinking_dots_and_expand() -> void:
	if is_instance_valid(_streaming_dots) and _streaming_dots.visible:
		ChatBubbles.stop_thinking_wave(_streaming_dots)
		_streaming_dots.visible = false
	if is_instance_valid(_streaming_col) and _streaming_col.size_flags_horizontal != Control.SIZE_EXPAND_FILL:
		_streaming_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_streaming_col.size_flags_stretch_ratio = 0.94


func _show_thinking_bubble() -> void:
	if is_instance_valid(_streaming_row):
		return
	if _ensure_streaming_row(true):
		ChatBubbles.start_thinking_wave(_streaming_dots)
		_scroll_to_bottom()


func _on_llm_thinking_chunk(_delta_thinking: String, full_thinking: String) -> void:
	_streaming_thinking = full_thinking
	if not is_instance_valid(message_list):
		return
	var is_new := _ensure_streaming_row(false)
	_hide_thinking_dots_and_expand()
	var think_box = _streaming_think.get("container", null)
	if is_instance_valid(think_box) and not think_box.visible:
		think_box.visible = true
		var toggle_btn = _streaming_think.get("toggle", null)
		if not is_instance_valid(toggle_btn) or not bool(toggle_btn.get_meta("user_toggled", false)):
			ChatBubbles.set_thinking_block_expanded(_streaming_think, _streaming_text.is_empty(), "Thinking..." if _streaming_text.is_empty() else "Thinking")
		is_new = true
	
	var now_msec := Time.get_ticks_msec()
	if not is_new and (now_msec - _last_think_render_msec) < STREAM_RENDER_INTERVAL_MSEC:
		return
	_render_streaming_thinking(now_msec)


func _render_streaming_thinking(now_msec: int) -> void:
	var think_rtl = _streaming_think.get("rtl", null)
	if not is_instance_valid(think_rtl):
		return
	_last_think_render_msec = now_msec
	think_rtl.text = _streaming_thinking.strip_edges().replace("[", "[lb]")
	_scroll_to_bottom()


func _on_llm_stream_chunk(_delta_text: String, full_text: String) -> void:
	_streaming_text = full_text
	if not is_instance_valid(message_list):
		return
	var is_new := _ensure_streaming_row(false)
	_hide_thinking_dots_and_expand()
	if is_instance_valid(_streaming_rtl) and not _streaming_rtl.visible:
		_streaming_rtl.visible = true
		is_new = true
	
	var think_box = _streaming_think.get("container", null)
	if is_instance_valid(think_box) and think_box.visible:
		_render_streaming_thinking(Time.get_ticks_msec())
		var toggle_btn = _streaming_think.get("toggle", null)
		if is_instance_valid(toggle_btn) and str(toggle_btn.get_meta("label_base", "")) == "Thinking...":
			var t_panel = _streaming_think.get("panel", null)
			var should_keep_open: bool = bool(toggle_btn.get_meta("user_toggled", false)) and is_instance_valid(t_panel) and bool(t_panel.visible)
			ChatBubbles.set_thinking_block_expanded(_streaming_think, should_keep_open, "Thinking")
	
	var now_msec := Time.get_ticks_msec()
	if not is_new and (now_msec - _last_stream_render_msec) < STREAM_RENDER_INTERVAL_MSEC:
		return
	_render_streaming_text(now_msec)


func _render_streaming_text(now_msec: int) -> void:
	if not is_instance_valid(_streaming_rtl):
		return
	_last_stream_render_msec = now_msec
	var md_res := MarkdownRenderer.render(_streaming_text, _code_blocks.size())
	_streaming_rtl.text = str(md_res.get("bbcode", ""))
	_scroll_to_bottom()


func _on_llm_tool_call_started(_call_id: String, _tool_name: String, summary: String, _iteration: int) -> void:
	if not is_instance_valid(message_list):
		return
	_ensure_streaming_row(false)
	_hide_thinking_dots_and_expand()
	var live_lines := _streaming_tool_lines.duplicate()
	live_lines.append("⟳ Running %s..." % summary)
	_update_streaming_tools_log(live_lines, "Running tool...")


func _on_llm_tool_call_finished(_call_id: String, _tool_name: String, summary: String, result: Dictionary, status: String) -> void:
	if status == "ok":
		_streaming_tool_lines.append("✓ %s" % summary)
	elif status == "denied":
		_streaming_tool_lines.append("⊘ Denied: %s" % summary)
	else:
		_streaming_tool_lines.append("✗ %s — %s" % [summary, str(result.get("error", "Failed"))])
	_update_streaming_tools_log(_streaming_tool_lines, "Tools (%d)" % _streaming_tool_lines.size())


func _update_streaming_tools_log(lines: Array[String], title_label: String) -> void:
	var tools_box = _streaming_tools.get("container", null)
	var tools_rtl = _streaming_tools.get("rtl", null)
	if is_instance_valid(tools_box):
		tools_box.visible = true
		ChatBubbles.set_thinking_block_expanded(_streaming_tools, true, title_label)
	if is_instance_valid(tools_rtl):
		tools_rtl.text = ChatBubbles.format_tool_summaries_bbcode(lines)
	_scroll_to_bottom()


func _on_llm_tool_confirmation_requested(_call_id: String, tool_name: String, args: Dictionary, summary: String, is_high_risk: bool) -> void:
	if not is_instance_valid(message_list):
		return
	_ensure_streaming_row(false)
	_hide_thinking_dots_and_expand()
	if is_instance_valid(_tool_confirm_card):
		_tool_confirm_card.queue_free()
		_tool_confirm_card = null
	_tool_confirm_card = ChatBubbles.create_tool_confirmation_card(
		tool_name,
		summary,
		args,
		is_high_risk,
		_get_bubble_theme_colors(),
		func(approved: bool, allow_all: bool):
			if is_instance_valid(_tool_confirm_card):
				_tool_confirm_card.queue_free()
				_tool_confirm_card = null
			if _llm_client and _llm_client.has_method("resolve_tool_confirmation"):
				_llm_client.resolve_tool_confirmation(approved, allow_all)
	)
	if is_instance_valid(_streaming_vbox):
		_streaming_vbox.add_child(_tool_confirm_card)
	_scroll_to_bottom()


func _on_llm_response(text: String) -> void:
	set_idle()
	var final_thinking: String = str(_llm_client.get_last_thinking()) if (_llm_client and _llm_client.has_method("get_last_thinking")) else _streaming_thinking.strip_edges()
	if final_thinking.is_empty():
		final_thinking = _streaming_thinking.strip_edges()
	var final_tools: Array[String] = _llm_client.get_last_tool_summaries() if (_llm_client and _llm_client.has_method("get_last_tool_summaries")) else _streaming_tool_lines.duplicate()
	if final_tools.is_empty():
		final_tools = _streaming_tool_lines.duplicate()
	_clear_streaming_bubble()
	var prompt_used := _active_prompt_text
	var atts_used := _active_prompt_attachments.duplicate()
	var hist_idx := _active_prompt_hist_idx
	_active_prompt_text = ""
	_active_prompt_attachments.clear()
	_active_prompt_hist_idx = -1
	_append_message("LittleHelper", text, true, prompt_used, hist_idx, text, false, true, -1, atts_used, "", final_thinking, final_tools)


func _on_llm_error(error_msg: String) -> void:
	set_error("Request error")
	var partial_text := _streaming_text.strip_edges()
	var partial_thinking := _streaming_thinking.strip_edges()
	var partial_tools := _streaming_tool_lines.duplicate()
	_clear_streaming_bubble()
	var prompt_used := _active_prompt_text
	var atts_used := _active_prompt_attachments.duplicate()
	var hist_idx := _active_prompt_hist_idx
	_active_prompt_text = ""
	_active_prompt_attachments.clear()
	_active_prompt_hist_idx = -1
	if not partial_text.is_empty():
		var err_md := partial_text + "\n\n> *Stream interrupted: %s*" % error_msg
		_append_message("LittleHelper", err_md, true, prompt_used, hist_idx, partial_text, false, true, -1, atts_used, "", partial_thinking, partial_tools)
	elif not partial_thinking.is_empty():
		_append_message("LittleHelper", "> *Stream interrupted during thinking: %s*" % error_msg, true, prompt_used, hist_idx, partial_thinking, false, true, -1, atts_used, "", partial_thinking, partial_tools)
	else:
		_append_message("LittleHelper", "[color=#ff7777]%s[/color]" % error_msg, true, prompt_used, hist_idx, error_msg, false, false, -1, atts_used, "", "", partial_tools)
	get_tree().create_timer(4.0).timeout.connect(func():
		if is_instance_valid(self):
			set_idle()
	)


func _on_llm_status_changed(busy: bool, msg: String) -> void:
	if busy:
		set_busy(msg if not msg.is_empty() else "Thinking...")
		_show_thinking_bubble()
	else:
		set_idle()


func _on_clear_pressed() -> void:
	_clear_streaming_bubble()
	_clear_message_list()
	_code_blocks.clear()
	_chat_turns.clear()
	_clear_context_chips()
	_active_prompt_text = ""
	_active_prompt_attachments.clear()
	_active_prompt_hist_idx = -1
	set_idle()
	if _llm_client:
		_llm_client.clear_history()
	_show_greeting()
	_refresh_usage_display()


func _clear_message_list() -> void:
	if is_instance_valid(_streaming_dots):
		ChatBubbles.stop_thinking_wave(_streaming_dots)
	if is_instance_valid(_tool_confirm_card):
		_tool_confirm_card.queue_free()
	_streaming_row = null
	_streaming_col = null
	_streaming_vbox = null
	_streaming_rtl = null
	_streaming_dots = null
	_streaming_think = {}
	_streaming_tools = {}
	_tool_confirm_card = null
	_streaming_tool_lines.clear()
	_streaming_text = ""
	_streaming_thinking = ""
	_last_stream_render_msec = -1000
	_last_think_render_msec = -1000
	if not is_instance_valid(message_list):
		return
	for child in message_list.get_children():
		message_list.remove_child(child)
		child.queue_free()


func _get_chat_avail_width() -> float:
	var w := chat_scroll.size.x if is_instance_valid(chat_scroll) else 0.0
	if w <= 0.0:
		w = size.x
	if w <= 0.0:
		w = 340.0
	return maxf(w - 24.0, 180.0)


func _get_bubble_theme_colors() -> Dictionary:
	var bg := Color(0.18, 0.21, 0.25, 1.0)
	var dark_1 := Color(0.14, 0.16, 0.20, 1.0)
	var dark_2 := Color(0.11, 0.13, 0.16, 1.0)
	var border := Color(0.28, 0.32, 0.39, 1.0)
	var accent := Color(0.35, 0.62, 0.95, 1.0)
	var code_font: Font = null
	if Engine.is_editor_hint():
		if has_theme_color("base_color", "Editor"):
			bg = get_theme_color("base_color", "Editor")
		if has_theme_color("dark_color_1", "Editor"):
			dark_1 = get_theme_color("dark_color_1", "Editor")
		if has_theme_color("dark_color_2", "Editor"):
			dark_2 = get_theme_color("dark_color_2", "Editor")
		if has_theme_color("separator_color", "Editor"):
			border = get_theme_color("separator_color", "Editor")
		if has_theme_color("accent_color", "Editor"):
			accent = get_theme_color("accent_color", "Editor")
		if has_theme_font("source", "EditorFonts"):
			code_font = get_theme_font("source", "EditorFonts")
	return {
		"bg": bg,
		"dark_1": dark_1,
		"dark_2": dark_2,
		"border": border,
		"accent": accent,
		"code_font": code_font,
	}


func _on_chat_scroll_resized() -> void:
	if not is_instance_valid(message_list):
		return
	var avail_w := _get_chat_avail_width()
	for child in message_list.get_children():
		ChatBubbles.update_row_width(child, avail_w)


func _scroll_to_bottom() -> void:
	if not is_instance_valid(chat_scroll) or not is_inside_tree():
		return
	var tree := get_tree()
	if tree and not tree.process_frame.is_connected(_apply_scroll_to_bottom):
		tree.process_frame.connect(_apply_scroll_to_bottom, CONNECT_ONE_SHOT)


func _apply_scroll_to_bottom() -> void:
	if not is_instance_valid(chat_scroll):
		return
	var vbar := chat_scroll.get_v_scroll_bar()
	if vbar:
		chat_scroll.scroll_vertical = int(ceilf(vbar.max_value))


func _append_message(sender: String, message: String, show_actions: bool = true, retry_prompt: String = "", llm_hist_idx: int = -1, raw_copy: String = "", is_greeting: bool = false, is_markdown: bool = false, timestamp: int = -1, attachments: Array[String] = [], edit_text: String = "", thinking: String = "", tool_summaries: Array[String] = []) -> void:
	var copy_text := raw_copy if not raw_copy.is_empty() else message
	var resolved_ts := timestamp if timestamp >= 0 else (int(Time.get_unix_time_from_system()) if show_actions else 0)
	var turn := {
		"sender": sender,
		"message": message,
		"edit_text": edit_text if not edit_text.is_empty() or not attachments.is_empty() else message,
		"attachments": attachments.duplicate(),
		"raw_copy": copy_text,
		"show_actions": show_actions,
		"retry_prompt": retry_prompt,
		"llm_history_index": llm_hist_idx,
		"is_greeting": is_greeting,
		"is_markdown": is_markdown,
		"timestamp": resolved_ts,
		"thinking": thinking.strip_edges(),
		"tool_summaries": tool_summaries.duplicate(),
	}
	var turn_idx := _chat_turns.size()
	_chat_turns.append(turn)
	if turn_idx > 0:
		_hide_starter_chips()
	_render_turn(turn_idx, turn)


func _hide_starter_chips() -> void:
	if not is_instance_valid(message_list):
		return
	for child in message_list.get_children():
		var chips := child.find_child("StarterChips", true, false)
		if is_instance_valid(chips):
			chips.visible = false


func _on_starter_prompt_pressed(prompt_text: String) -> void:
	if _is_busy:
		return
	_on_prompt_submitted(prompt_text)


func _rebuild_chat_history() -> void:
	_clear_message_list()
	_code_blocks.clear()
	for i in range(_chat_turns.size()):
		_render_turn(i, _chat_turns[i])


func _render_turn(turn_idx: int, turn: Dictionary) -> void:
	if not is_instance_valid(message_list):
		return
	var sender: String = str(turn.get("sender", "LittleHelper"))
	var message: String = str(turn.get("message", ""))
	var formatted := message
	var segments: Array = []
	if sender == "You":
		formatted = message.replace("[", "[lb]")
		var mention_regex := RegEx.new()
		if mention_regex.compile("(@[A-Za-z0-9_]+)") == OK:
			formatted = mention_regex.sub(formatted, "[color=#66ccff][b]$1[/b][/color]", true)
	elif sender == "LittleHelper" and bool(turn.get("is_markdown", false)):
		var md_res := MarkdownRenderer.render_segments(message, _code_blocks.size())
		for blk in md_res.get("code_blocks", []):
			_code_blocks.append(str(blk))
		segments = md_res.get("segments", [])
	elif sender == "LittleHelper" and (message.contains("```gdscript") or message.contains("```")):
		formatted = _inject_code_actions(message)
	
	var starter_cb: Callable = _on_starter_prompt_pressed if (bool(turn.get("is_greeting", false)) and _chat_turns.size() == 1) else Callable()
	var row := ChatBubbles.create_turn_row(
		turn_idx,
		turn,
		formatted,
		_get_chat_avail_width(),
		_get_bubble_theme_colors(),
		_icons,
		self,
		_on_chat_meta_clicked,
		_edit_message_turn,
		_retry_message_turn,
		_copy_message_turn,
		segments,
		_show_timestamps,
		starter_cb
	)
	message_list.add_child(row)
	_scroll_to_bottom()


func _inject_code_actions(msg: String) -> String:
	var regex := RegEx.new()
	if regex.compile("```(?:gdscript)?\\s*\\n([\\s\\S]*?)\\n```") != OK:
		return msg
	var matches := regex.search_all(msg)
	if matches.is_empty():
		return msg
	
	var result := msg
	for i in range(matches.size() - 1, -1, -1):
		var m := matches[i]
		var block_idx := _code_blocks.size()
		_code_blocks.append(m.get_string(1).strip_edges())
		var action_bar := "\n[color=#888888]Actions:[/color] [url=copy:%d][color=#66ccff][Copy][/color][/url]  |  [url=apply:%d][color=#66ffaa][Apply to Script][/color][/url]  |  [url=new_script:%d][color=#ffcc66][Save as File][/color][/url]" % [block_idx, block_idx, block_idx]
		result = result.substr(0, m.get_start()) + m.get_string(0) + "\n" + action_bar + result.substr(m.get_end())
	return result


func _on_chat_meta_clicked(meta) -> void:
	var meta_str := str(meta)
	if meta_str.begins_with("copy:"):
		var idx := int(meta_str.substr(5))
		if idx >= 0 and idx < _code_blocks.size():
			DisplayServer.clipboard_set(_code_blocks[idx])
			_append_message("LittleHelper", "[color=#66ff99]Code snippet copied to clipboard.[/color]", false)
	elif meta_str.begins_with("copy_msg:"):
		var turn_idx := int(meta_str.substr(9))
		_copy_message_turn(turn_idx)
	elif meta_str.begins_with("retry:"):
		var turn_idx := int(meta_str.substr(6))
		_retry_message_turn(turn_idx)
	elif meta_str.begins_with("edit_msg:"):
		var turn_idx := int(meta_str.substr(9))
		_edit_message_turn(turn_idx)
	elif meta_str.begins_with("apply:"):
		var idx := int(meta_str.substr(6))
		if idx >= 0 and idx < _code_blocks.size():
			_apply_code_to_active_script(_code_blocks[idx])
	elif meta_str.begins_with("revert_apply:"):
		var backup_idx := int(meta_str.substr(13))
		_revert_script_apply(backup_idx)
	elif meta_str.begins_with("new_script:"):
		var idx := int(meta_str.substr(11))
		if idx >= 0 and idx < _code_blocks.size():
			_save_code_as_new_script(_code_blocks[idx])
	elif meta_str.begins_with("https://") or meta_str.begins_with("http://"):
		OS.shell_open(meta_str)


func _copy_message_turn(turn_idx: int) -> void:
	if turn_idx < 0 or turn_idx >= _chat_turns.size():
		return
	var raw_text: String = str(_chat_turns[turn_idx].get("raw_copy", _chat_turns[turn_idx].get("message", "")))
	DisplayServer.clipboard_set(raw_text)
	_append_message("LittleHelper", "[color=#66ff99]Message copied to clipboard.[/color]", false)


func _retry_message_turn(turn_idx: int) -> void:
	if _is_busy or turn_idx < 0 or turn_idx >= _chat_turns.size():
		return
	var turn := _chat_turns[turn_idx]
	var prompt_to_retry := str(turn.get("retry_prompt", "")).strip_edges()
	var atts_to_retry: Array[String] = []
	for a in turn.get("attachments", []):
		atts_to_retry.append(str(a))
	if prompt_to_retry.is_empty() and atts_to_retry.is_empty():
		return
	var hist_idx := int(turn.get("llm_history_index", -1))
	if hist_idx >= 0 and _llm_client and _llm_client.has_method("truncate_history"):
		_llm_client.truncate_history(hist_idx)
	_chat_turns = _chat_turns.slice(0, turn_idx)
	_rebuild_chat_history()
	var next_hist_idx: int = int(_llm_client.get_history_count()) if _llm_client and _llm_client.has_method("get_history_count") else -1
	_dispatch_prompt_to_llm(prompt_to_retry, mini(next_hist_idx, 9) if next_hist_idx >= 0 else -1, atts_to_retry)


func _edit_message_turn(turn_idx: int) -> void:
	if _is_busy or turn_idx < 0 or turn_idx >= _chat_turns.size():
		return
	var turn := _chat_turns[turn_idx]
	if str(turn.get("sender", "")) != "You":
		return
	var prompt_to_edit := str(turn.get("edit_text", turn.get("message", "")))
	var saved_atts: Array = turn.get("attachments", [])
	var hist_idx := int(turn.get("llm_history_index", -1))
	if hist_idx >= 0 and _llm_client and _llm_client.has_method("truncate_history"):
		_llm_client.truncate_history(hist_idx)
	_chat_turns = _chat_turns.slice(0, turn_idx)
	_rebuild_chat_history()
	if _chat_turns.is_empty():
		_show_greeting()
	_clear_context_chips()
	for a in saved_atts:
		_add_context_chip(str(a), false)
	_prompt_history_idx = -1
	_prompt_draft = ""
	_is_navigating_history = true
	prompt_input.text = prompt_to_edit
	_set_caret_offset(prompt_to_edit.length())
	_update_prompt_height()
	_hide_autocomplete()
	_is_navigating_history = false
	prompt_input.grab_focus()


func _apply_code_to_active_script(code: String) -> void:
	var script: Script = Utils.get_active_script()
	if not is_instance_valid(script):
		_append_message("LittleHelper", "[color=#ffcc66]Please open a script in Godot's Script Editor first to apply this code.[/color]", false)
		return
	var path: String = script.resource_path
	if path.is_empty():
		_append_message("LittleHelper", "[color=#ff7777]Active script is unsaved. Please save it first.[/color]", false)
		return
	var existing: String = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else script.source_code
	if existing.replace("\r\n", "\n") == code.replace("\r\n", "\n"):
		_append_message("LittleHelper", "[color=#88ccff]No changes detected — [b]%s[/b] already matches this snippet.[/color]" % path.get_file(), false)
		return
	_show_apply_diff_dialog(script, path, existing, code)


func _show_apply_diff_dialog(script: Script, path: String, existing: String, code: String) -> void:
	var diff_info := _build_script_diff_preview(existing, code)
	_pending_script_apply = {
		"script": script,
		"path": path,
		"previous": existing,
		"code": code,
		"added": diff_info["added"],
		"removed": diff_info["removed"],
	}
	if not is_instance_valid(_apply_diff_dialog):
		_apply_diff_dialog = ConfirmationDialog.new()
		_apply_diff_dialog.name = "ApplyDiffDialog"
		_apply_diff_dialog.ok_button_text = "Apply Changes"
		_apply_diff_dialog.min_size = Vector2i(560, 400)
		_apply_diff_label = RichTextLabel.new()
		_apply_diff_label.bbcode_enabled = true
		_apply_diff_label.selection_enabled = true
		_apply_diff_label.scroll_active = true
		_apply_diff_label.custom_minimum_size = Vector2(520, 310)
		_apply_diff_dialog.add_child(_apply_diff_label)
		_apply_diff_dialog.confirmed.connect(_on_apply_diff_confirmed)
		add_child(_apply_diff_dialog)
	
	_apply_diff_dialog.title = "Apply Code to %s?" % path.get_file()
	var old_count := _split_diff_lines(existing).size()
	var new_count := _split_diff_lines(code).size()
	var header := "[b]Target:[/b] [code]%s[/code]\n[b]Changes:[/b] [color=#66ff99]+%d[/color] / [color=#ff7777]-%d[/color] lines  (%d -> %d total lines)" % [
		path, int(diff_info["added"]), int(diff_info["removed"]), old_count, new_count
	]
	if old_count > 20 and new_count < int(float(old_count) * 0.4):
		header += "\n[color=#ffcc66][b]Warning:[/b] Incoming snippet is much shorter than the current script. Confirm this isn't a partial excerpt.[/color]"
	_apply_diff_label.text = header + "\n\n" + str(diff_info["preview_bbcode"])
	_apply_diff_dialog.popup_centered()


func _on_apply_diff_confirmed() -> void:
	if _pending_script_apply.is_empty():
		return
	var pending := _pending_script_apply.duplicate()
	_pending_script_apply.clear()
	_commit_script_apply(pending)


func _commit_script_apply(pending: Dictionary) -> void:
	var path: String = str(pending.get("path", ""))
	var code: String = str(pending.get("code", ""))
	var previous: String = str(pending.get("previous", ""))
	var script: Script = pending.get("script", null)
	if path.is_empty():
		return
	if not _write_and_reload_script(path, code, script):
		_append_message("LittleHelper", "[color=#ff7777]Failed to write to %s.[/color]" % path, false)
		return
	
	var backup_idx := _script_backups.size()
	_script_backups.append({
		"path": path,
		"previous": previous,
		"applied": code,
	})
	var added := int(pending.get("added", 0))
	var removed := int(pending.get("removed", 0))
	_append_message(
		"LittleHelper",
		"[color=#66ff99]Applied code to [b]%s[/b][/color] ([color=#66ff99]+%d[/color] / [color=#ff7777]-%d[/color] lines)  |  [url=revert_apply:%d][color=#ffcc66][Revert][/color][/url]" % [path.get_file(), added, removed, backup_idx],
		false
	)


func _revert_script_apply(backup_idx: int) -> void:
	if backup_idx < 0 or backup_idx >= _script_backups.size():
		return
	var entry := _script_backups[backup_idx]
	var path: String = str(entry.get("path", ""))
	var previous: String = str(entry.get("previous", ""))
	if path.is_empty():
		return
	var script: Script = ResourceLoader.load(path) as Script if ResourceLoader.exists(path) else null
	if _write_and_reload_script(path, previous, script):
		_append_message("LittleHelper", "[color=#66ccff]Reverted [b]%s[/b] back to its previous contents.[/color]" % path.get_file(), false)
	else:
		_append_message("LittleHelper", "[color=#ff7777]Failed to revert %s.[/color]" % path, false)


func _write_and_reload_script(path: String, new_text: String, target_script: Script = null) -> bool:
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if not fa:
		return false
	fa.store_string(new_text)
	fa.close()
	
	if Engine.is_editor_hint() and EditorInterface != null:
		var fs := EditorInterface.get_resource_filesystem()
		if fs:
			fs.scan()
		var script_res := target_script
		if not is_instance_valid(script_res) and ResourceLoader.exists(path):
			script_res = ResourceLoader.load(path) as Script
		if is_instance_valid(script_res):
			script_res.source_code = new_text
			script_res.reload(true)
			EditorInterface.edit_script(script_res)
			var se := EditorInterface.get_script_editor()
			if se:
				var cur_ed := se.get_current_editor()
				if cur_ed and cur_ed.has_method("get_base_editor"):
					var base := cur_ed.get_base_editor()
					if base is TextEdit:
						if base.text != new_text:
							base.text = new_text
						base.tag_saved_version()
	return true


func _split_diff_lines(text: String) -> PackedStringArray:
	if text.is_empty():
		return PackedStringArray()
	return text.replace("\r\n", "\n").split("\n")


func _build_script_diff_preview(old_text: String, new_text: String, max_preview_lines: int = 80) -> Dictionary:
	var old_lines := _split_diff_lines(old_text)
	var new_lines := _split_diff_lines(new_text)
	var prefix := 0
	var max_prefix := mini(old_lines.size(), new_lines.size())
	while prefix < max_prefix and old_lines[prefix] == new_lines[prefix]:
		prefix += 1
	
	var old_end := old_lines.size() - 1
	var new_end := new_lines.size() - 1
	while old_end >= prefix and new_end >= prefix and old_lines[old_end] == new_lines[new_end]:
		old_end -= 1
		new_end -= 1
	
	var diff_ops: Array[Dictionary] = []
	var ctx_start := maxi(0, prefix - 2)
	for i in range(ctx_start, prefix):
		diff_ops.append({"kind": " ", "line": old_lines[i]})
	
	var mid_old := old_lines.slice(prefix, old_end + 1)
	var mid_new := new_lines.slice(prefix, new_end + 1)
	var added := 0
	var removed := 0
	
	if mid_old.size() * mid_new.size() <= 40000:
		var m := mid_old.size()
		var n := mid_new.size()
		var dp: Array = []
		dp.resize(m + 1)
		for i in range(m + 1):
			var row: PackedInt32Array = PackedInt32Array()
			row.resize(n + 1)
			dp[i] = row
		for i in range(m - 1, -1, -1):
			for j in range(n - 1, -1, -1):
				if mid_old[i] == mid_new[j]:
					dp[i][j] = dp[i + 1][j + 1] + 1
				else:
					dp[i][j] = maxi(dp[i + 1][j], dp[i][j + 1])
		var i := 0
		var j := 0
		while i < m and j < n:
			if mid_old[i] == mid_new[j]:
				diff_ops.append({"kind": " ", "line": mid_old[i]})
				i += 1
				j += 1
			elif dp[i + 1][j] >= dp[i][j + 1]:
				diff_ops.append({"kind": "-", "line": mid_old[i]})
				removed += 1
				i += 1
			else:
				diff_ops.append({"kind": "+", "line": mid_new[j]})
				added += 1
				j += 1
		while i < m:
			diff_ops.append({"kind": "-", "line": mid_old[i]})
			removed += 1
			i += 1
		while j < n:
			diff_ops.append({"kind": "+", "line": mid_new[j]})
			added += 1
			j += 1
	else:
		for l in mid_old:
			diff_ops.append({"kind": "-", "line": l})
			removed += 1
		for l in mid_new:
			diff_ops.append({"kind": "+", "line": l})
			added += 1
	
	var ctx_end := mini(old_lines.size(), old_end + 3)
	for k in range(old_end + 1, ctx_end):
		diff_ops.append({"kind": " ", "line": old_lines[k]})
	
	var preview_lines: Array[String] = []
	var shown := 0
	for op in diff_ops:
		if shown >= max_preview_lines:
			preview_lines.append("[color=#8892a0]... (%d more diff lines)[/color]" % (diff_ops.size() - shown))
			break
		var esc := str(op["line"]).replace("[", "[lb]")
		match op["kind"]:
			"-":
				preview_lines.append("[color=#ff7777]- %s[/color]" % esc)
			"+":
				preview_lines.append("[color=#66ff99]+ %s[/color]" % esc)
			_:
				preview_lines.append("[color=#8892a0]  %s[/color]" % esc)
		shown += 1
	
	return {
		"added": added,
		"removed": removed,
		"preview_bbcode": "\n".join(preview_lines),
	}


func _save_code_as_new_script(code: String) -> void:
	var script_name := "new_script.gd"
	var regex := RegEx.new()
	if regex.compile("class_name\\s+([A-Za-z0-9_]+)") == OK:
		var m := regex.search(code)
		if m:
			script_name = m.get_string(1).to_snake_case() + ".gd"
	var save_path := "res://" + script_name
	var res := ToolRegistry.execute_tool("write_script", {
		"file_path": save_path,
		"content": code,
		"open_in_editor": true
	})
	if res.has("success"):
		_append_message("LittleHelper", "[color=#66ff99]Saved and opened new script at [b]%s[/b].[/color]" % save_path, false)
	else:
		_append_message("LittleHelper", "[color=#ff7777]Error: %s[/color]" % str(res.get("error", "Failed to create script.")), false)


func _setup_attach_popup() -> void:
	if is_instance_valid(_attach_popup):
		return
	_attach_popup = PopupMenu.new()
	_attach_popup.name = "AttachPopup"
	add_child(_attach_popup)
	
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
		var ic := _get_svg_icon(entry["svg"], 16)
		if ic:
			_attach_popup.add_icon_item(ic, entry["label"], entry["id"])
		else:
			_attach_popup.add_item(entry["label"], entry["id"])
	_attach_popup.id_pressed.connect(_on_attach_menu_id_pressed)


func _on_attach_button_pressed() -> void:
	if not is_instance_valid(_attach_popup):
		_setup_attach_popup()
	_attach_popup.reset_size()
	var btn_pos := attach_button.global_position
	_attach_popup.popup(Rect2i(Vector2i(int(btn_pos.x), int(btn_pos.y) - _attach_popup.size.y - 6), Vector2i.ZERO))


func _on_attach_menu_id_pressed(id: int) -> void:
	match id:
		0: _add_context_chip("@script")
		1: _add_context_chip("@node")
		2: _add_context_chip("@tree")
		3: _add_context_chip("@docs")
		4: _add_context_chip("@logs")
		5: _open_file_dialog()
		6:
			prompt_input.text = "/"
			_set_caret_offset(1)
			_update_prompt_height()
			prompt_input.grab_focus()
			_update_autocomplete("/")


func _add_context_chip(token: String, focus_prompt: bool = true) -> void:
	var clean := token.strip_edges()
	if clean.is_empty():
		return
	if not _attached_contexts.has(clean):
		_attached_contexts.append(clean)
		_rebuild_context_chips_bar()
	_hide_autocomplete()
	if focus_prompt and is_instance_valid(prompt_input):
		prompt_input.grab_focus()


func _remove_context_chip(token: String) -> void:
	var idx := _attached_contexts.find(token)
	if idx != -1:
		_attached_contexts.remove_at(idx)
		_rebuild_context_chips_bar()


func _clear_context_chips() -> void:
	_attached_contexts.clear()
	_rebuild_context_chips_bar()


func _rebuild_context_chips_bar() -> void:
	if not is_instance_valid(context_chips_bar):
		return
	for ch in context_chips_bar.get_children():
		context_chips_bar.remove_child(ch)
		ch.queue_free()
	if _attached_contexts.is_empty():
		context_chips_bar.visible = false
		return
	var colors := _get_bubble_theme_colors()
	for tok in _attached_contexts:
		context_chips_bar.add_child(_build_context_chip_pill(tok, colors))
	context_chips_bar.visible = true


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
	
	var icon_tex := _get_svg_icon(_get_chip_icon_path(token), 12)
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
	var x_tex := _get_svg_icon(IconLoader.CROSS_SVG, 10)
	if x_tex:
		rm_btn.icon = x_tex
		rm_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		rm_btn.text = "x"
	rm_btn.add_theme_color_override("icon_normal_color", Color(0.72, 0.78, 0.86, 0.65))
	rm_btn.add_theme_color_override("icon_hover_color", Color(1.0, 0.55, 0.55, 1.0))
	rm_btn.pressed.connect(_remove_context_chip.bind(token))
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
		_file_dialog.file_selected.connect(func(path: String): _add_context_chip(path))
		add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.65)


func _restore_chat_history() -> void:
	if not _llm_client:
		return
	var hist: Array[Dictionary] = _llm_client.load_history()
	if hist.is_empty():
		_show_greeting()
		return
	_clear_message_list()
	_code_blocks.clear()
	_chat_turns.clear()
	var last_user_prompt := ""
	var last_user_hist_idx := -1
	for i in range(hist.size()):
		var m := hist[i]
		var sender := "You" if m.get("role") == "user" else "LittleHelper"
		var content: String = str(m.get("content", ""))
		var ts := int(m.get("timestamp", 0))
		if sender == "You":
			var ctx_pos := content.find("\n\n[Active Editor Context]")
			if ctx_pos != -1:
				content = content.substr(0, ctx_pos)
			_record_prompt_history(content)
			last_user_prompt = content
			last_user_hist_idx = i
			_append_message(sender, content, true, "", i, content, false, false, ts)
		else:
			var restored_tools: Array[String] = []
			for ts_item in m.get("tool_summaries", []):
				restored_tools.append(str(ts_item))
			_append_message(sender, content, true, last_user_prompt, last_user_hist_idx, content, false, true, ts, [], "", str(m.get("thinking", "")), restored_tools)


func _record_prompt_history(prompt_text: String) -> void:
	var trimmed := prompt_text.strip_edges()
	if trimmed.is_empty():
		return
	if _prompt_history.is_empty() or _prompt_history[_prompt_history.size() - 1] != trimmed:
		_prompt_history.append(trimmed)
	if _prompt_history.size() > 50:
		_prompt_history.pop_front()


func _should_navigate_prompt_history(direction: int, alt_pressed: bool) -> bool:
	if _prompt_history.is_empty():
		return false
	if alt_pressed:
		return true
	if direction < 0:
		return prompt_input.text.is_empty() or (_prompt_history_idx != -1 and prompt_input.get_caret_line() == 0)
	return _prompt_history_idx != -1 and prompt_input.get_caret_line() >= prompt_input.get_line_count() - 1


func _navigate_prompt_history(direction: int) -> void:
	if _prompt_history.is_empty():
		return
	if _prompt_history_idx == -1:
		if direction > 0:
			return
		_prompt_draft = prompt_input.text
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
	prompt_input.text = new_text
	_set_caret_offset(new_text.length())
	_update_prompt_height()
	_hide_autocomplete()
	_is_navigating_history = false


func _setup_usage_stats_ui() -> void:
	var header_box: HBoxContainer = $VBoxContainer/HeaderBox
	if not is_instance_valid(header_box):
		return
	_usage_stats_button = Button.new()
	_usage_stats_button.name = "UsageStatsButton"
	_usage_stats_button.flat = true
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
	add_child(_usage_popup)


func _format_token_count(count: int) -> String:
	if count >= 1000000:
		return "%.1fM" % (float(count) / 1000000.0)
	if count >= 1000:
		return "%.1fk" % (float(count) / 1000.0)
	return str(count)


func _refresh_usage_display() -> void:
	if not is_instance_valid(_usage_stats_button):
		return
	if not is_instance_valid(_llm_client):
		_usage_stats_button.text = "0 tok"
		return
	var sess: Dictionary = _llm_client.get_session_usage()
	var last: Dictionary = _llm_client.get_last_usage()
	var ctx: Dictionary = _llm_client.get_context_stats()
	var sess_total := int(sess.get("total_tokens", 0))
	_usage_stats_button.text = "%s tok" % _format_token_count(sess_total)
	_usage_stats_button.tooltip_text = "Session: %d tok (%d reqs)\nLast Turn: %d in / %d out\nHistory: %d/%d msgs (~%d est. tok)" % [
		sess_total, int(sess.get("requests", 0)),
		int(last.get("prompt_tokens", 0)), int(last.get("completion_tokens", 0)),
		int(ctx.get("messages", 0)), int(ctx.get("max_messages", 10)), int(ctx.get("est_tokens", 0))
	]


func _on_llm_usage_updated(_last_usage: Dictionary, _session_usage: Dictionary) -> void:
	_refresh_usage_display()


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
	var p_name := provider_option.get_item_text(provider_option.selected) if is_instance_valid(provider_option) and provider_option.selected >= 0 else "Provider"
	var m_name := model_input.text.strip_edges() if is_instance_valid(model_input) else ""
	var last: Dictionary = _llm_client.get_last_usage() if is_instance_valid(_llm_client) else {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0}
	var sess: Dictionary = _llm_client.get_session_usage() if is_instance_valid(_llm_client) else {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "requests": 0}
	var ctx: Dictionary = _llm_client.get_context_stats() if is_instance_valid(_llm_client) else {"messages": 0, "max_messages": 10, "est_tokens": 0}
	
	_usage_popup.add_item("Active: %s (%s)" % [m_name, p_name], 0)
	_usage_popup.add_item("Last Turn: %d in / %d out (%d total)" % [int(last.get("prompt_tokens", 0)), int(last.get("completion_tokens", 0)), int(last.get("total_tokens", 0))], 1)
	_usage_popup.add_item("Session Total: %d tok (%d requests)" % [int(sess.get("total_tokens", 0)), int(sess.get("requests", 0))], 2)
	_usage_popup.add_item("Chat History: %d/%d msgs (~%d est. tok)" % [int(ctx.get("messages", 0)), int(ctx.get("max_messages", 10)), int(ctx.get("est_tokens", 0))], 3)
	_usage_popup.add_separator()
	_usage_popup.add_item("Copy Usage Summary", 100)
	var copy_ic := _get_svg_icon(IconLoader.COPY_SVG, 14)
	if copy_ic:
		_usage_popup.set_item_icon(_usage_popup.get_item_count() - 1, copy_ic)
	_usage_popup.add_item("Reset Session Stats", 101)
	var trash_ic := _get_svg_icon(IconLoader.TRASH_SVG, 14)
	if trash_ic:
		_usage_popup.set_item_icon(_usage_popup.get_item_count() - 1, trash_ic)
	
	_popup_below_button(_usage_popup, _usage_stats_button, true)


func _on_usage_popup_id_pressed(id: int) -> void:
	if id == 100:
		DisplayServer.clipboard_set(_usage_stats_button.tooltip_text if is_instance_valid(_usage_stats_button) else "")
	elif id == 101:
		if is_instance_valid(_llm_client):
			_llm_client.reset_session_usage()
		_refresh_usage_display()
