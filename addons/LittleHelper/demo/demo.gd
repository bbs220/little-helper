@tool
extends Control

const APP_ICON_PATH := "res://addons/LittleHelper/icons/app_icon.svg"
const PLUGIN_CFG_PATH := "res://addons/LittleHelper/plugin.cfg"

@onready var app_icon_rect: TextureRect = $CenterContainer/VBoxContainer/AppIcon
@onready var title_label: Label = $CenterContainer/VBoxContainer/Title

var _runtime_icon_tex: Texture2D = null


func _ready() -> void:
	_load_app_icon()
	_sync_version_title()


func _notification(what: int) -> void:
	if not Engine.is_editor_hint() or not is_instance_valid(app_icon_rect):
		return
	if what == NOTIFICATION_EDITOR_PRE_SAVE:
		app_icon_rect.texture = null
	elif what == NOTIFICATION_EDITOR_POST_SAVE:
		if _runtime_icon_tex:
			app_icon_rect.texture = _runtime_icon_tex


func _sync_version_title() -> void:
	if not is_instance_valid(title_label):
		return
	var cfg := ConfigFile.new()
	if cfg.load(PLUGIN_CFG_PATH) == OK:
		var ver := str(cfg.get_value("plugin", "version", "1.3.0"))
		title_label.text = "LittleHelper v%s" % ver


func _load_app_icon() -> void:
	if not is_instance_valid(app_icon_rect) or not FileAccess.file_exists(APP_ICON_PATH):
		return
	var svg_str := FileAccess.get_file_as_string(APP_ICON_PATH)
	if svg_str.is_empty():
		return
	var svg_start := svg_str.find("<svg")
	if svg_start > 0:
		svg_str = svg_str.substr(svg_start)
	var img := Image.new()
	var err := img.load_svg_from_string(svg_str)
	if err != OK:
		err = img.load_svg_from_buffer(FileAccess.get_file_as_bytes(APP_ICON_PATH))
	if err == OK and not img.is_empty():
		_runtime_icon_tex = ImageTexture.create_from_image(img)
		app_icon_rect.texture = _runtime_icon_tex
