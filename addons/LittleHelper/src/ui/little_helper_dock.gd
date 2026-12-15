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
const DockTheme = preload("res://addons/LittleHelper/src/ui/dock_theme.gd")
const PromptComposer = preload("res://addons/LittleHelper/src/ui/prompt_composer.gd")
const ScriptApplyHelper = preload("res://addons/LittleHelper/src/ui/script_apply_helper.gd")
const UsageStatsMenu = preload("res://addons/LittleHelper/src/ui/usage_stats_menu.gd")
const ThreadSwitcherMenu = preload("res://addons/LittleHelper/src/ui/thread_switcher_menu.gd")

var _icons = null
var _settings = null
var _updater: Node = null
var _llm_client: Node = null
var _composer = null
var _script_apply = null
var _usage_stats = null
var _thread_switcher = null

var _is_busy: bool = false
var _spin_tween: Tween = null
var _code_blocks: Array[String] = []
var _chat_turns: Array[Dictionary] = []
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

var thinking_level_option: OptionButton = null
var context_window_option: OptionButton = null
var custom_instructions_edit: TextEdit = null
var show_tooltips_check: CheckBox = null
var _show_input_tooltips: bool = true
var show_timestamps_check: CheckBox = null
var enable_tools_check: CheckBox = null
var _show_timestamps: bool = true
var _timestamp_timer: Timer = null
var _default_prompt_tooltip: String = ""
var _default_attach_tooltip: String = ""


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
	_composer = PromptComposer.new()
	_composer.setup(self, prompt_input, autocomplete_box, autocomplete_list, context_chips_bar, attach_button, _icons, _on_prompt_submitted)
	_script_apply = ScriptApplyHelper.new(self, func(bbcode: String): _append_message("LittleHelper", bbcode, false))
	_usage_stats = UsageStatsMenu.new()
	_apply_panel_style()
	if is_instance_valid(prompt_input):
		_default_prompt_tooltip = prompt_input.tooltip_text
	if is_instance_valid(attach_button):
		_default_attach_tooltip = attach_button.tooltip_text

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
		_llm_client.thread_changed.connect(func(_tid: String, title: String):
			if _thread_switcher:
				_thread_switcher.refresh_title(title)
		)

	_thread_switcher = ThreadSwitcherMenu.new()
	_thread_switcher.setup(self, $VBoxContainer/HeaderBox as HBoxContainer, status_box, _llm_client, _icons, _on_thread_reloaded)
	_usage_stats.setup(self, $VBoxContainer/HeaderBox as HBoxContainer, clear_button, provider_option, model_input, _llm_client, _icons)
	_settings.load_settings()

	_update_button_icons()
	_composer.hide_autocomplete()

	_restore_chat_history()
	_usage_stats.refresh()
	
	_timestamp_timer = Timer.new()
	_timestamp_timer.name = "TimestampRefreshTimer"
	_timestamp_timer.wait_time = 30.0
	_timestamp_timer.autostart = true
	_timestamp_timer.timeout.connect(_refresh_message_timestamps)
	add_child(_timestamp_timer)


func _connect_signals() -> void:
	chat_scroll.resized.connect(_on_chat_scroll_resized)
	attach_button.pressed.connect(func(): _composer.on_attach_button_pressed())
	send_button.pressed.connect(_on_send_pressed)
	prompt_input.text_changed.connect(func(): _composer.on_text_changed())
	prompt_input.gui_input.connect(func(ev: InputEvent): _composer.on_gui_input(ev))
	autocomplete_list.item_clicked.connect(func(idx: int, _pos: Vector2, _btn: int): _composer.on_autocomplete_item_clicked(idx))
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


func set_usage_stats_visible(vis: bool) -> void:
	if _usage_stats:
		_usage_stats.set_visible(vis)


func _on_check_updates_pressed() -> void:
	if is_instance_valid(_updater):
		_updater.check_for_updates()


func _get_svg_icon(path: String, target_size: int = 16) -> Texture2D:
	return _icons.get_svg_icon(path, target_size) if _icons else null


func _apply_panel_style() -> void:
	var settings_scroll := $SettingsOverlay/SettingsPanel/SettingsLayout/SettingsScroll as ScrollContainer
	DockTheme.apply_panel_styles(
		self,
		chat_scroll,
		settings_scroll,
		prompt_input,
		[model_input, api_key_input, endpoint_input, mcp_port_input, custom_instructions_edit, mcp_snippet],
		settings_panel,
		autocomplete_box,
		autocomplete_list
	)


func _update_button_icons() -> void:
	DockTheme.assign_button_icon(self, settings_button, _icons, IconLoader.SETTINGS_SVG, "Tools", 16)
	DockTheme.assign_button_icon(self, clear_button, _icons, IconLoader.TRASH_SVG, "Remove", 16)
	_update_send_button_state()
	if is_instance_valid(attach_button):
		DockTheme.assign_button_icon(self, attach_button, _icons, IconLoader.PLUS_SVG, "Add", 16)
		attach_button.text = "" if attach_button.icon else "+"
	if is_instance_valid(close_settings_button):
		DockTheme.assign_button_icon(self, close_settings_button, _icons, IconLoader.CROSS_SVG, "Close", 14)
		close_settings_button.text = ""
	if _usage_stats:
		_usage_stats.update_icon()
	if _thread_switcher:
		_thread_switcher.update_icons()


func _assign_button_icon(btn: Button, svg_path: String, fallback_theme: String, sz: int) -> void:
	DockTheme.assign_button_icon(self, btn, _icons, svg_path, fallback_theme, sz)


func set_input_tooltips_enabled(enabled: bool) -> void:
	_show_input_tooltips = enabled
	if is_instance_valid(prompt_input):
		prompt_input.tooltip_text = _default_prompt_tooltip if enabled else ""
	if is_instance_valid(attach_button):
		attach_button.tooltip_text = _default_attach_tooltip if enabled else ""
	_update_send_button_state()


func set_context_window(window_size: int) -> void:
	if _llm_client and _llm_client.has_method("set_context_window"):
		_llm_client.set_context_window(window_size)
	if _usage_stats:
		_usage_stats.refresh()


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
		status_label.text = ""
		status_label.tooltip_text = ""
		status_label.visible = false
	if _thread_switcher:
		_thread_switcher.set_controls_visible(true)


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
	if _thread_switcher:
		_thread_switcher.set_controls_visible(false)
	_update_send_button_state()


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
		var partial_ckpt: int = int(_llm_client.commit_active_turn_checkpoint()) if (_llm_client and _llm_client.has_method("commit_active_turn_checkpoint")) else -1
		if _llm_client and _llm_client.has_method("cancel_request"):
			_llm_client.cancel_request()
		else:
			set_idle()
		if not partial_text.is_empty():
			var cancelled_md := partial_text + "\n\n*[Cancelled]*"
			_append_message("LittleHelper", cancelled_md, true, cancelled_prompt, cancelled_idx, partial_text, false, true, -1, cancelled_atts, "", partial_thinking, partial_tools, partial_ckpt)
		elif not partial_thinking.is_empty():
			_append_message("LittleHelper", "*[Cancelled during thinking]*", true, cancelled_prompt, cancelled_idx, partial_thinking, false, true, -1, cancelled_atts, "", partial_thinking, partial_tools, partial_ckpt)
		elif not cancelled_prompt.is_empty():
			_append_message("LittleHelper", "[color=#999999]Request cancelled.[/color]", true, cancelled_prompt, cancelled_idx, "Request cancelled.", false, false, -1, cancelled_atts, "", "", partial_tools, partial_ckpt)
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
	
	_composer.hide_autocomplete()
	var attached_snapshot: Array[String] = _composer.get_attached_contexts()
	if clean_text.is_empty() and attached_snapshot.is_empty():
		return
	
	var display_text := clean_text
	if not attached_snapshot.is_empty():
		var chip_labels: Array[String] = []
		for tok in attached_snapshot:
			if not clean_text.contains(tok):
				chip_labels.append(tok)
		if not chip_labels.is_empty():
			var joined_chips := " ".join(chip_labels)
			display_text = joined_chips if display_text.is_empty() else "%s\n%s" % [joined_chips, display_text]
	
	_composer.record_history(clean_text if not clean_text.is_empty() else display_text)
	prompt_input.clear()
	_composer.clear_chips()
	_composer.update_height()
	
	var mode_status := _build_mode_status_text()
	var cmd_res: Dictionary = SlashCommands.try_execute(clean_text, mode_status) if not clean_text.is_empty() else {"handled": false}
	var is_mcp_mode := is_instance_valid(mode_option) and mode_option.selected == 1
	var hist_idx_before := -1
	if not cmd_res.get("handled", false) and not is_mcp_mode and _llm_client and _llm_client.has_method("get_history_count"):
		hist_idx_before = mini(_llm_client.get_history_count(), 59)
	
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
	var ckpt_id: int = int(_llm_client.get_last_checkpoint_id()) if (_llm_client and _llm_client.has_method("get_last_checkpoint_id")) else -1
	_append_message("LittleHelper", text, true, prompt_used, hist_idx, text, false, true, -1, atts_used, "", final_thinking, final_tools, ckpt_id)


func _on_llm_error(error_msg: String) -> void:
	set_error("Request error")
	var partial_text := _streaming_text.strip_edges()
	var partial_thinking := _streaming_thinking.strip_edges()
	var partial_tools := _streaming_tool_lines.duplicate()
	var partial_ckpt: int = int(_llm_client.commit_active_turn_checkpoint()) if (_llm_client and _llm_client.has_method("commit_active_turn_checkpoint")) else -1
	_clear_streaming_bubble()
	var prompt_used := _active_prompt_text
	var atts_used := _active_prompt_attachments.duplicate()
	var hist_idx := _active_prompt_hist_idx
	_active_prompt_text = ""
	_active_prompt_attachments.clear()
	_active_prompt_hist_idx = -1
	if not partial_text.is_empty():
		var err_md := partial_text + "\n\n> *Stream interrupted: %s*" % error_msg
		_append_message("LittleHelper", err_md, true, prompt_used, hist_idx, partial_text, false, true, -1, atts_used, "", partial_thinking, partial_tools, partial_ckpt)
	elif not partial_thinking.is_empty():
		_append_message("LittleHelper", "> *Stream interrupted during thinking: %s*" % error_msg, true, prompt_used, hist_idx, partial_thinking, false, true, -1, atts_used, "", partial_thinking, partial_tools, partial_ckpt)
	else:
		_append_message("LittleHelper", "[color=#ff7777]%s[/color]" % error_msg, true, prompt_used, hist_idx, error_msg, false, false, -1, atts_used, "", "", partial_tools, partial_ckpt)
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
	_composer.clear_chips()
	_active_prompt_text = ""
	_active_prompt_attachments.clear()
	_active_prompt_hist_idx = -1
	set_idle()
	if _llm_client:
		_llm_client.clear_history()
	_show_greeting()
	if _usage_stats:
		_usage_stats.refresh()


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
	return DockTheme.get_bubble_theme_colors(self)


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


func _append_message(sender: String, message: String, show_actions: bool = true, retry_prompt: String = "", llm_hist_idx: int = -1, raw_copy: String = "", is_greeting: bool = false, is_markdown: bool = false, timestamp: int = -1, attachments: Array[String] = [], edit_text: String = "", thinking: String = "", tool_summaries: Array[String] = [], checkpoint_id: int = -1) -> void:
	var copy_text := raw_copy if not raw_copy.is_empty() else message
	var resolved_ts := timestamp if timestamp >= 0 else (int(Time.get_unix_time_from_system()) if show_actions else 0)
	var ckpt_count := 0
	if checkpoint_id >= 0 and _llm_client and _llm_client.has_method("get_checkpoint_info"):
		ckpt_count = int(_llm_client.get_checkpoint_info(checkpoint_id).get("count", 0))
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
		"checkpoint_id": checkpoint_id if ckpt_count > 0 else -1,
		"checkpoint_count": ckpt_count,
		"checkpoint_reverted": false,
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
			_script_apply.apply_code_to_active_script(_code_blocks[idx])
	elif meta_str.begins_with("revert_apply:"):
		var backup_idx := int(meta_str.substr(13))
		_script_apply.revert_script_apply(backup_idx)
	elif meta_str.begins_with("revert_turn:"):
		var parts := meta_str.split(":")
		if parts.size() >= 3:
			_revert_turn_checkpoint(int(parts[1]), int(parts[2]))
	elif meta_str.begins_with("new_script:"):
		var idx := int(meta_str.substr(11))
		if idx >= 0 and idx < _code_blocks.size():
			_script_apply.save_code_as_new_script(_code_blocks[idx])
	elif meta_str.begins_with("https://") or meta_str.begins_with("http://"):
		OS.shell_open(meta_str)


func _revert_turn_checkpoint(turn_idx: int, ckpt_id: int) -> void:
	if not _llm_client or not _llm_client.has_method("revert_turn_checkpoint"):
		return
	var res: Dictionary = _llm_client.revert_turn_checkpoint(ckpt_id)
	if res.has("error"):
		_append_message("LittleHelper", "[color=#ffcc66]%s[/color]" % str(res["error"]), false)
		return
	if turn_idx >= 0 and turn_idx < _chat_turns.size():
		_chat_turns[turn_idx]["checkpoint_reverted"] = true
		_rebuild_chat_history()
	var msgs: Array[String] = []
	for p in res.get("restored", []):
		msgs.append("restored [b]%s[/b]" % str(p).get_file())
	for p in res.get("deleted", []):
		msgs.append("removed new [b]%s[/b]" % str(p).get_file())
	var summary := ", ".join(msgs) if not msgs.is_empty() else "no changes"
	if bool(res.get("success", false)):
		_append_message("LittleHelper", "[color=#66ccff]Reverted turn script edits (%s).[/color]" % summary, false)
	else:
		_append_message("LittleHelper", "[color=#ff7777]Partial revert (%s): %s[/color]" % [summary, "; ".join(res.get("errors", []))], false)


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
	_dispatch_prompt_to_llm(prompt_to_retry, mini(next_hist_idx, 59) if next_hist_idx >= 0 else -1, atts_to_retry)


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
	_composer.clear_chips()
	for a in saved_atts:
		_composer.add_chip(str(a), false)
	_composer.set_prompt_text(prompt_to_edit, true)


func clear_all_chat_threads() -> void:
	if _is_busy:
		return
	if _llm_client and _llm_client.has_method("clear_all_threads"):
		_llm_client.clear_all_threads()
	_on_thread_reloaded()


func _on_thread_reloaded() -> void:
	_clear_streaming_bubble()
	_clear_message_list()
	_code_blocks.clear()
	_chat_turns.clear()
	_active_prompt_text = ""
	_active_prompt_attachments.clear()
	_active_prompt_hist_idx = -1
	set_idle()
	_restore_chat_history()
	if _usage_stats:
		_usage_stats.refresh()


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
			_composer.record_history(content)
			last_user_prompt = content
			last_user_hist_idx = i
			_append_message(sender, content, true, "", i, content, false, false, ts)
		else:
			var restored_tools: Array[String] = []
			for ts_item in m.get("tool_summaries", []):
				restored_tools.append(str(ts_item))
			_append_message(sender, content, true, last_user_prompt, last_user_hist_idx, content, false, true, ts, [], "", str(m.get("thinking", "")), restored_tools)


func _on_llm_usage_updated(_last_usage: Dictionary, _session_usage: Dictionary) -> void:
	if _usage_stats:
		_usage_stats.refresh()
