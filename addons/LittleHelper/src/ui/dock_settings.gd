@tool
extends RefCounted

## Manages the LittleHelper Settings drawer UI, ConfigFile persistence, provider presets, and MCP snippet.

const SETTINGS_FILE_PATH := "user://little_helper_settings.cfg"

const _PROVIDER_CONFIGS := {
	0: {
		"label": "OpenAI (ChatGPT)",
		"model": "gpt-4o",
		"endpoint": "https://api.openai.com/v1/chat/completions",
		"editable": true,
		"placeholder": "sk-..."
	},
	1: {
		"label": "Anthropic (Claude)",
		"model": "claude-3-5-sonnet-latest",
		"endpoint": "https://api.anthropic.com/v1/messages",
		"editable": true,
		"placeholder": "sk-ant-..."
	},
	2: {
		"label": "Google Gemini",
		"model": "gemini-flash-lite-latest",
		"endpoint": "https://generativelanguage.googleapis.com/v1beta/models/",
		"editable": true,
		"placeholder": "AIzaSy... / AQ...."
	},
	3: {
		"label": "DeepSeek",
		"model": "deepseek-chat",
		"endpoint": "https://api.deepseek.com/v1/chat/completions",
		"editable": true,
		"placeholder": "sk-..."
	},
	4: {
		"label": "Ollama (Local)",
		"model": "llama3:latest",
		"endpoint": "http://localhost:11434/api/chat",
		"editable": false,
		"placeholder": "(Not needed for local Ollama)"
	},
	5: {
		"label": "Custom / Compatible",
		"model": "",
		"endpoint": "",
		"editable": true,
		"placeholder": "API Key"
	}
}

var _dock: Control = null
var _tween: Tween = null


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
	var think_label := Label.new()
	think_label.text = "Thinking / Reasoning Level:"
	_dock.direct_ai_section.add_child(think_label)
	
	_dock.thinking_level_option = OptionButton.new()
	_dock.thinking_level_option.add_item("Default (Model Auto)", 0)
	_dock.thinking_level_option.add_item("Off / Minimal", 1)
	_dock.thinking_level_option.add_item("Low", 2)
	_dock.thinking_level_option.add_item("Medium", 3)
	_dock.thinking_level_option.add_item("High", 4)
	_dock.thinking_level_option.tooltip_text = "Controls reasoning budget / effort on supported models (Gemini, OpenAI o-series/GPT-5, Claude, Ollama)"
	_dock.direct_ai_section.add_child(_dock.thinking_level_option)
	
	var label := Label.new()
	label.text = "Custom Instructions / Project Persona:"
	_dock.direct_ai_section.add_child(label)
	
	_dock.custom_instructions_edit = TextEdit.new()
	_dock.custom_instructions_edit.custom_minimum_size = Vector2(0, 68)
	_dock.custom_instructions_edit.placeholder_text = "e.g. 2D platformer, use static typing (-> void), prefer composition, Godot 4 conventions..."
	_dock.custom_instructions_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_dock.direct_ai_section.add_child(_dock.custom_instructions_edit)
	
	_dock.show_tooltips_check = CheckBox.new()
	_dock.show_tooltips_check.name = "ShowTooltipsCheck"
	_dock.show_tooltips_check.text = "Show prompt keyboard shortcut tooltips"
	_dock.show_tooltips_check.tooltip_text = "Show hover shortcut hints on the prompt box and input buttons"
	_dock.show_tooltips_check.button_pressed = true
	_dock.show_tooltips_check.toggled.connect(func(pressed: bool): _dock.set_input_tooltips_enabled(pressed))
	_dock.direct_ai_section.add_child(_dock.show_tooltips_check)
	
	_dock.show_timestamps_check = CheckBox.new()
	_dock.show_timestamps_check.name = "ShowTimestampsCheck"
	_dock.show_timestamps_check.text = "Show message timestamps"
	_dock.show_timestamps_check.tooltip_text = "Show inline message timestamps (tap to toggle full date & time)"
	_dock.show_timestamps_check.button_pressed = true
	_dock.show_timestamps_check.toggled.connect(func(pressed: bool): _dock.set_timestamps_enabled(pressed))
	_dock.direct_ai_section.add_child(_dock.show_timestamps_check)
	
	_dock.enable_tools_check = CheckBox.new()
	_dock.enable_tools_check.name = "EnableToolsCheck"
	_dock.enable_tools_check.text = "Enable agent tool calling (24 editor tools)"
	_dock.enable_tools_check.tooltip_text = "Allow In-Engine AI to inspect scenes/scripts/logs and propose UndoRedo edits (mutating tools prompt for confirmation)"
	_dock.enable_tools_check.button_pressed = true
	_dock.direct_ai_section.add_child(_dock.enable_tools_check)


func on_provider_selected(index: int, update_defaults: bool = true) -> void:
	var cfg: Dictionary = _PROVIDER_CONFIGS.get(index, _PROVIDER_CONFIGS[5])
	if update_defaults:
		_dock.model_input.text = cfg["model"]
		_dock.endpoint_input.text = cfg["endpoint"]
	_dock.api_key_input.editable = cfg["editable"]
	_dock.api_key_input.placeholder_text = cfg["placeholder"]


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_FILE_PATH) == OK:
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


func on_mode_selected(idx: int) -> void:
	var is_mcp := (idx == 1)
	if is_instance_valid(_dock.direct_ai_section):
		_dock.direct_ai_section.visible = not is_mcp
	if is_instance_valid(_dock.mcp_section):
		_dock.mcp_section.visible = is_mcp
	if is_instance_valid(_dock.prompt_input):
		_dock.prompt_input.placeholder_text = "Running as MCP server (use /help for tools)..." if is_mcp else "Ask anything, @ to mention, / for actions"
	if is_instance_valid(_dock._usage_stats_button):
		_dock._usage_stats_button.visible = not is_mcp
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
	
	var err := config.save(SETTINGS_FILE_PATH)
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
