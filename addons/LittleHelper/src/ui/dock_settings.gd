@tool
extends RefCounted

## Manages the LittleHelper Settings drawer UI, ConfigFile persistence, provider presets, and MCP snippet.

const DockTheme = preload("res://addons/LittleHelper/src/ui/dock_theme.gd")
const SettingsStore = preload("res://addons/LittleHelper/src/core/settings_store.gd")

const _PROVIDER_CONFIGS := {
	0: {
		"label": "OpenAI (ChatGPT)",
		"model": "gpt-4o",
		"endpoint": "https://api.openai.com/v1/chat/completions",
		"editable": true,
		"placeholder": "sk-...",
		"key_link_text": "Get OpenAI API key ↗",
		"key_url": "https://platform.openai.com/api-keys"
	},
	1: {
		"label": "Anthropic (Claude)",
		"model": "claude-3-5-sonnet-latest",
		"endpoint": "https://api.anthropic.com/v1/messages",
		"editable": true,
		"placeholder": "sk-ant-...",
		"key_link_text": "Get Anthropic API key ↗",
		"key_url": "https://console.anthropic.com/settings/keys"
	},
	2: {
		"label": "Google Gemini",
		"model": "gemini-flash-lite-latest",
		"endpoint": "https://generativelanguage.googleapis.com/v1beta/models/",
		"editable": true,
		"placeholder": "AIzaSy... / AQ....",
		"key_link_text": "Get Gemini API key ↗",
		"key_url": "https://aistudio.google.com/apikey"
	},
	3: {
		"label": "DeepSeek",
		"model": "deepseek-chat",
		"endpoint": "https://api.deepseek.com/v1/chat/completions",
		"editable": true,
		"placeholder": "sk-...",
		"key_link_text": "Get DeepSeek API key ↗",
		"key_url": "https://platform.deepseek.com/api_keys"
	},
	4: {
		"label": "Ollama (Local)",
		"model": "llama3:latest",
		"endpoint": "http://localhost:11434/api/chat",
		"editable": false,
		"placeholder": "(Not needed for local Ollama)",
		"key_link_text": "Download Ollama ↗",
		"key_url": "https://ollama.com/download"
	},
	5: {
		"label": "Custom / Compatible",
		"model": "",
		"endpoint": "",
		"editable": true,
		"placeholder": "API Key",
		"key_link_text": "",
		"key_url": ""
	}
}

var _dock: Control = null
var _tween: Tween = null
var _api_key_link: LinkButton = null
var _api_key_url: String = ""
var _clear_all_dialog: ConfirmationDialog = null


func _init(dock: Control) -> void:
	_dock = dock


func setup_ui() -> void:
	setup_provider_options()
	_setup_thinking_and_instructions_ui()
	reset_panel_layout()


func setup_provider_options() -> void:
	if not is_instance_valid(_dock.provider_option):
		return
	_dock.provider_option.clear()
	for id in _PROVIDER_CONFIGS.keys():
		_dock.provider_option.add_item(_PROVIDER_CONFIGS[id]["label"], id)


func _setup_thinking_and_instructions_ui() -> void:
	if not is_instance_valid(_dock.direct_ai_section):
		return

	var ai_sec: VBoxContainer = _dock.direct_ai_section
	ai_sec.add_theme_constant_override("separation", 12)
	var form_layout := ai_sec.get_parent() as VBoxContainer
	if is_instance_valid(form_layout):
		form_layout.add_theme_constant_override("separation", 12)

	var conn_card := _make_section_card("CONNECTION")
	var conn_box: VBoxContainer = conn_card["box"]
	ai_sec.add_child(conn_card["panel"])

	var behavior_card := _make_section_card("BEHAVIOR & PERSONA")
	var behavior_box: VBoxContainer = behavior_card["box"]
	ai_sec.add_child(behavior_card["panel"])

	var prefs_card := _make_section_card("PREFERENCES")
	var prefs_box: VBoxContainer = prefs_card["box"]
	ai_sec.add_child(prefs_card["panel"])

	# Move existing Connection controls into Connection Card
	for node_name in ["ProviderLabel", "ProviderOption", "ModelLabel", "ModelInput"]:
		var n := ai_sec.get_node_or_null(node_name)
		if is_instance_valid(n):
			n.reparent(conn_box)
			_style_field_label(n)

	# API Key row: label on left + dynamic "Get API key ↗" link on right
	var key_header := HBoxContainer.new()
	key_header.name = "ApiKeyHeader"
	key_header.add_theme_constant_override("separation", 6)
	conn_box.add_child(key_header)

	var api_lbl := ai_sec.get_node_or_null("ApiKeyLabel")
	if is_instance_valid(api_lbl):
		api_lbl.reparent(key_header)
		_style_field_label(api_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_header.add_child(spacer)

	_api_key_link = LinkButton.new()
	_api_key_link.name = "GetApiKeyLink"
	_api_key_link.text = "Get API key ↗"
	_api_key_link.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
	_api_key_link.add_theme_font_size_override("font_size", 11)
	_api_key_link.add_theme_color_override("font_color", Color(0.48, 0.80, 1.0, 0.95))
	_api_key_link.add_theme_color_override("font_hover_color", Color(0.75, 0.92, 1.0, 1.0))
	_api_key_link.pressed.connect(func():
		if not _api_key_url.is_empty():
			OS.shell_open(_api_key_url)
	)
	key_header.add_child(_api_key_link)

	for node_name in ["ApiKeyInput", "EndpointLabel", "EndpointInput"]:
		var n := ai_sec.get_node_or_null(node_name)
		if is_instance_valid(n):
			n.reparent(conn_box)
			_style_field_label(n)

	# Move Temperature into Behavior Card
	for node_name in ["TempLabel", "TempSlider"]:
		var n := ai_sec.get_node_or_null(node_name)
		if is_instance_valid(n):
			n.reparent(behavior_box)
			_style_field_label(n)

	var think_label := Label.new()
	think_label.text = "Thinking / Reasoning Level:"
	_style_field_label(think_label)
	behavior_box.add_child(think_label)

	_dock.thinking_level_option = OptionButton.new()
	_dock.thinking_level_option.add_item("Default (Model Auto)", 0)
	_dock.thinking_level_option.add_item("Off / Minimal", 1)
	_dock.thinking_level_option.add_item("Low", 2)
	_dock.thinking_level_option.add_item("Medium", 3)
	_dock.thinking_level_option.add_item("High", 4)
	_dock.thinking_level_option.tooltip_text = "Controls reasoning budget / effort on supported models (Gemini, OpenAI o-series/GPT-5, Claude, Ollama)"
	behavior_box.add_child(_dock.thinking_level_option)

	var ctx_label := Label.new()
	ctx_label.text = "LLM Context Window (History Sent):"
	_style_field_label(ctx_label)
	behavior_box.add_child(ctx_label)

	_dock.context_window_option = OptionButton.new()
	_dock.context_window_option.add_item("4 messages (Ultra-low tokens)", 4)
	_dock.context_window_option.add_item("8 messages (Balanced default)", 8)
	_dock.context_window_option.add_item("12 messages (Extended)", 12)
	_dock.context_window_option.add_item("16 messages (Deep context)", 16)
	_dock.context_window_option.select(1)
	_dock.context_window_option.tooltip_text = "How many recent messages are sent to the LLM per request (saved thread scrollback remains 60)"
	behavior_box.add_child(_dock.context_window_option)

	var label := Label.new()
	label.text = "Custom Instructions / Project Persona:"
	_style_field_label(label)
	behavior_box.add_child(label)

	_dock.custom_instructions_edit = TextEdit.new()
	_dock.custom_instructions_edit.custom_minimum_size = Vector2(0, 76)
	_dock.custom_instructions_edit.placeholder_text = "Optional project rules (strict typing & docs lookup are already enabled by default)..."
	_dock.custom_instructions_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	behavior_box.add_child(_dock.custom_instructions_edit)

	_dock.enable_tools_check = CheckBox.new()
	_dock.enable_tools_check.name = "EnableToolsCheck"
	_dock.enable_tools_check.text = "Enable agent tool calling (25 editor tools)"
	_dock.enable_tools_check.tooltip_text = "Allow In-Engine AI to inspect scenes/scripts/logs and propose UndoRedo edits (mutating tools prompt for confirmation)"
	_dock.enable_tools_check.button_pressed = true
	prefs_box.add_child(_dock.enable_tools_check)

	_dock.show_timestamps_check = CheckBox.new()
	_dock.show_timestamps_check.name = "ShowTimestampsCheck"
	_dock.show_timestamps_check.text = "Show message timestamps"
	_dock.show_timestamps_check.tooltip_text = "Show inline message timestamps (tap to toggle full date & time)"
	_dock.show_timestamps_check.button_pressed = true
	_dock.show_timestamps_check.toggled.connect(func(pressed: bool): _dock.set_timestamps_enabled(pressed))
	prefs_box.add_child(_dock.show_timestamps_check)

	_dock.show_tooltips_check = CheckBox.new()
	_dock.show_tooltips_check.name = "ShowTooltipsCheck"
	_dock.show_tooltips_check.text = "Show prompt keyboard shortcut tooltips"
	_dock.show_tooltips_check.tooltip_text = "Show hover shortcut hints on the prompt box and input buttons"
	_dock.show_tooltips_check.button_pressed = true
	_dock.show_tooltips_check.toggled.connect(func(pressed: bool): _dock.set_input_tooltips_enabled(pressed))
	prefs_box.add_child(_dock.show_tooltips_check)

	var clear_all_btn := Button.new()
	clear_all_btn.name = "ClearAllChatsBtn"
	clear_all_btn.text = "Clear All Saved Chats..."
	clear_all_btn.tooltip_text = "Permanently delete all saved chat threads for this project"
	clear_all_btn.add_theme_color_override("font_color", Color(1.0, 0.58, 0.58, 0.95))
	clear_all_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.78, 0.78, 1.0))
	clear_all_btn.pressed.connect(_on_clear_all_chats_pressed)
	prefs_box.add_child(clear_all_btn)


func _on_clear_all_chats_pressed() -> void:
	if not is_instance_valid(_clear_all_dialog):
		_clear_all_dialog = ConfirmationDialog.new()
		_clear_all_dialog.name = "ClearAllChatsDialog"
		_clear_all_dialog.title = "Clear All Saved Chats?"
		_clear_all_dialog.ok_button_text = "Delete All Chats"
		_clear_all_dialog.confirmed.connect(func():
			if is_instance_valid(_dock) and _dock.has_method("clear_all_chat_threads"):
				_dock.clear_all_chat_threads()
		)
		if is_instance_valid(_dock):
			_dock.add_child(_clear_all_dialog)
	_clear_all_dialog.dialog_text = "This will permanently delete all saved chat threads for this project.\nThis action cannot be undone."
	_clear_all_dialog.popup_centered()


func _make_section_card(title_text: String) -> Dictionary:
	var colors := DockTheme.get_bubble_theme_colors(_dock)
	var bg: Color = colors.get("bg", Color(0.18, 0.21, 0.25, 1.0))
	var dark_1: Color = colors.get("dark_1", Color(0.14, 0.16, 0.20, 1.0))
	var border: Color = colors.get("border", Color(0.28, 0.32, 0.39, 1.0))

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg.lerp(dark_1, 0.42)
	sb.border_color = Color(border.r, border.g, border.b, 0.50)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	panel.add_child(vbox)

	var hdr := Label.new()
	hdr.text = title_text
	hdr.add_theme_font_size_override("font_size", 11)
	hdr.add_theme_color_override("font_color", Color(0.55, 0.80, 0.98, 0.90))
	vbox.add_child(hdr)

	var sep := HSeparator.new()
	sep.modulate = Color(1, 1, 1, 0.45)
	vbox.add_child(sep)

	return {"panel": panel, "box": vbox}


func _style_field_label(node: Node) -> void:
	if node is Label:
		var lbl := node as Label
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.76, 0.82, 0.90, 0.92))


func on_provider_selected(index: int, update_defaults: bool = true) -> void:
	var cfg: Dictionary = _PROVIDER_CONFIGS.get(index, _PROVIDER_CONFIGS[5])
	if update_defaults:
		_dock.model_input.text = cfg["model"]
		_dock.endpoint_input.text = cfg["endpoint"]
	_dock.api_key_input.editable = cfg["editable"]
	_dock.api_key_input.placeholder_text = cfg["placeholder"]
	_api_key_url = str(cfg.get("key_url", ""))
	if is_instance_valid(_api_key_link):
		var link_txt := str(cfg.get("key_link_text", ""))
		_api_key_link.visible = not _api_key_url.is_empty() and not link_txt.is_empty()
		_api_key_link.text = link_txt
		_api_key_link.tooltip_text = _api_key_url


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SettingsStore.ensure_settings_path()) == OK:
		var mode: int = int(config.get_value("general", "mode", 0))
		if mode != 0 and mode != 1:
			mode = 0 # Migrate legacy Dual Mode -> In-Engine Chat
		_dock.mode_option.selected = mode
		on_mode_selected(mode)
		
		var p_idx: int = int(config.get_value("llm", "provider", 0))
		_dock.provider_option.selected = p_idx
		on_provider_selected(p_idx, false)
		_dock.model_input.text = config.get_value("llm", "model", "gpt-4o")
		_dock.api_key_input.text = config.get_value("llm", "api_key", "")
		_dock.endpoint_input.text = config.get_value("llm", "endpoint", "https://api.openai.com/v1/chat/completions")
		var t_val: float = float(config.get_value("llm", "temperature", 0.7))
		_dock.temp_slider.value = t_val
		_dock.temp_label.text = "Temperature: %.2f" % t_val
		
		if is_instance_valid(_dock.thinking_level_option):
			_dock.thinking_level_option.selected = clampi(int(config.get_value("llm", "thinking_level", 0)), 0, _dock.thinking_level_option.item_count - 1)
		var ctx_win := int(config.get_value("llm", "context_window", 8))
		_select_context_window(ctx_win)
		_dock.set_context_window(ctx_win)
		if is_instance_valid(_dock.custom_instructions_edit):
			_dock.custom_instructions_edit.text = str(config.get_value("llm", "custom_instructions", ""))
		if is_instance_valid(_dock.enable_tools_check):
			_dock.enable_tools_check.button_pressed = bool(config.get_value("llm", "enable_tools", true))
		var show_tips := bool(config.get_value("general", "show_input_tooltips", true))
		if is_instance_valid(_dock.show_tooltips_check):
			_dock.show_tooltips_check.button_pressed = show_tips
		_dock.set_input_tooltips_enabled(show_tips)
		var show_ts := bool(config.get_value("general", "show_timestamps", true))
		if is_instance_valid(_dock.show_timestamps_check):
			_dock.show_timestamps_check.button_pressed = show_ts
		_dock.set_timestamps_enabled(show_ts)
		
		_dock.mcp_port_input.text = str(int(config.get_value("bridge", "port", 9099)))
		update_mcp_snippet()
	else:
		_dock.mode_option.selected = 0
		on_mode_selected(0)
		_dock.provider_option.selected = 0
		on_provider_selected(0, true)
		if is_instance_valid(_dock.thinking_level_option):
			_dock.thinking_level_option.selected = 0
		_select_context_window(8)
		_dock.set_context_window(8)
		if is_instance_valid(_dock.enable_tools_check):
			_dock.enable_tools_check.button_pressed = true
		if is_instance_valid(_dock.show_tooltips_check):
			_dock.show_tooltips_check.button_pressed = true
		_dock.set_input_tooltips_enabled(true)
		if is_instance_valid(_dock.show_timestamps_check):
			_dock.show_timestamps_check.button_pressed = true
		_dock.set_timestamps_enabled(true)
		_dock.mcp_port_input.text = "9099"
		update_mcp_snippet()


func _select_context_window(window_size: int) -> void:
	if not is_instance_valid(_dock.context_window_option):
		return
	var idx: int = int(_dock.context_window_option.get_item_index(window_size))
	_dock.context_window_option.selected = idx if idx != -1 else _dock.context_window_option.get_item_index(8)


func on_mode_selected(idx: int) -> void:
	var is_mcp := (idx == 1)
	if is_instance_valid(_dock.direct_ai_section):
		_dock.direct_ai_section.visible = not is_mcp
	if is_instance_valid(_dock.mcp_section):
		_dock.mcp_section.visible = is_mcp
	if is_instance_valid(_dock.prompt_input):
		_dock.prompt_input.placeholder_text = "Running as MCP server (use /help for tools)..." if is_mcp else "Ask anything, @ to mention, / for actions"
	if _dock.has_method("set_usage_stats_visible"):
		_dock.set_usage_stats_visible(not is_mcp)
	if is_mcp:
		update_mcp_snippet()


func update_mcp_snippet() -> void:
	if not is_instance_valid(_dock.mcp_snippet):
		return
	var port_str: String = _dock.mcp_port_input.text.strip_edges() if is_instance_valid(_dock.mcp_port_input) else "9099"
	if port_str.is_empty():
		port_str = "9099"
	var script_path := ProjectSettings.globalize_path("res://addons/LittleHelper/bridge/mcp_bridge.js").replace("\\", "/")
	var snippet := {
		"mcpServers": {
			"godot-little-helper": {
				"command": "node",
				"args": [script_path],
				"env": {"GODOT_PORT": port_str}
			}
		}
	}
	_dock.mcp_snippet.text = JSON.stringify(snippet, "  ")


func copy_mcp_config() -> void:
	update_mcp_snippet()
	DisplayServer.clipboard_set(_dock.mcp_snippet.text)
	_dock.mcp_feedback_label.text = "MCP config copied to clipboard!"
	_dock.mcp_feedback_label.add_theme_color_override("font_color", Color(0.4, 0.95, 0.45, 1.0))
	_dock.get_tree().create_timer(2.2).timeout.connect(func():
		if is_instance_valid(_dock) and is_instance_valid(_dock.mcp_feedback_label):
			_dock.mcp_feedback_label.text = ""
	)


func save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("general", "mode", _dock.mode_option.selected)
	config.set_value("llm", "provider", _dock.provider_option.selected)
	config.set_value("llm", "model", _dock.model_input.text.strip_edges())
	config.set_value("llm", "api_key", _dock.api_key_input.text.strip_edges())
	config.set_value("llm", "endpoint", _dock.endpoint_input.text.strip_edges())
	config.set_value("llm", "temperature", _dock.temp_slider.value)
	if is_instance_valid(_dock.thinking_level_option):
		config.set_value("llm", "thinking_level", _dock.thinking_level_option.selected)
	if is_instance_valid(_dock.context_window_option):
		var win_id: int = int(_dock.context_window_option.get_selected_id())
		if win_id <= 0:
			win_id = 8
		config.set_value("llm", "context_window", win_id)
		_dock.set_context_window(win_id)
	if is_instance_valid(_dock.custom_instructions_edit):
		config.set_value("llm", "custom_instructions", _dock.custom_instructions_edit.text.strip_edges())
	if is_instance_valid(_dock.enable_tools_check):
		config.set_value("llm", "enable_tools", _dock.enable_tools_check.button_pressed)
	if is_instance_valid(_dock.show_tooltips_check):
		config.set_value("general", "show_input_tooltips", _dock.show_tooltips_check.button_pressed)
		_dock.set_input_tooltips_enabled(_dock.show_tooltips_check.button_pressed)
	if is_instance_valid(_dock.show_timestamps_check):
		config.set_value("general", "show_timestamps", _dock.show_timestamps_check.button_pressed)
		_dock.set_timestamps_enabled(_dock.show_timestamps_check.button_pressed)
	
	config.set_value("bridge", "enabled", _dock.mode_option.selected == 1)
	config.set_value("bridge", "port", int(_dock.mcp_port_input.text.strip_edges()))
	
	var err := config.save(SettingsStore.ensure_settings_path())
	if err == OK:
		_dock.save_status_label.text = "Saved!"
		_dock.save_status_label.modulate = Color(0.4, 1.0, 0.4)
		_dock.settings_saved.emit()
		on_mode_selected(_dock.mode_option.selected)
		_dock.get_tree().create_timer(0.6).timeout.connect(func():
			if is_instance_valid(_dock) and is_instance_valid(_dock.save_status_label):
				_dock.save_status_label.text = ""
			close_settings()
		)
	else:
		_dock.save_status_label.text = "Failed to save!"
		_dock.save_status_label.modulate = Color(1.0, 0.4, 0.4)


func reset_panel_layout() -> void:
	var p: PanelContainer = _dock.settings_panel
	if not is_instance_valid(p):
		return
	p.anchor_left = 0.0
	p.anchor_top = 0.0
	p.anchor_right = 1.0
	p.anchor_bottom = 1.0
	p.grow_horizontal = Control.GROW_DIRECTION_END
	p.grow_vertical = Control.GROW_DIRECTION_END
	p.offset_left = 0.0
	p.offset_top = 0.0
	p.offset_right = 0.0
	p.offset_bottom = 0.0


func open_settings() -> void:
	if _tween and _tween.is_valid():
		_tween.kill()
	update_mcp_snippet()
	
	var dock_size: Vector2 = _dock.size
	if dock_size.x <= 0.0 or dock_size.y <= 0.0:
		dock_size = _dock.get_rect().size
	if dock_size.x <= 0.0:
		dock_size.x = 320.0
	if dock_size.y <= 0.0:
		dock_size.y = 500.0
	
	_dock.settings_overlay.visible = true
	_dock.settings_overlay.size = dock_size
	_dock.settings_overlay.position = Vector2.ZERO
	reset_panel_layout()
	_dock.settings_panel.size = dock_size
	_dock.settings_panel.position = Vector2(-dock_size.x, 0.0)
	
	_tween = _dock.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_dock.settings_panel, "position:x", 0.0, 0.25)


func close_settings() -> void:
	if not _dock.settings_overlay or not _dock.settings_overlay.visible:
		return
	if _tween and _tween.is_valid():
		_tween.kill()
	
	var target_x: float = -_dock.size.x if _dock.size.x > 0.0 else -_dock.settings_panel.size.x
	_tween = _dock.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_property(_dock.settings_panel, "position:x", target_x, 0.2)
	_tween.tween_callback(func():
		if is_instance_valid(_dock) and is_instance_valid(_dock.settings_overlay):
			_dock.settings_overlay.visible = false
	)


func toggle_settings() -> void:
	if _dock.settings_overlay and _dock.settings_overlay.visible and _dock.settings_panel.position.x >= -10.0:
		close_settings()
	else:
		open_settings()


func on_dock_resized() -> void:
	if is_instance_valid(_dock.settings_overlay) and _dock.settings_overlay.visible:
		var dock_size: Vector2 = _dock.size
		if dock_size.x > 0.0 and dock_size.y > 0.0:
			_dock.settings_overlay.size = dock_size
			_dock.settings_overlay.position = Vector2.ZERO
			_dock.settings_panel.size = dock_size
			_dock.settings_panel.offset_top = 0.0
			_dock.settings_panel.offset_bottom = 0.0
			_dock.settings_panel.position.y = 0.0
			if _tween == null or not _tween.is_valid():
				_dock.settings_panel.position.x = 0.0
