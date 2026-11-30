@tool
extends Control

const APP_ICON_PATH := "res://addons/LittleHelper/icons/app_icon.svg"

@onready var app_icon_rect: TextureRect = $CenterContainer/VBoxContainer/AppIcon


func _ready() -> void:
	_load_app_icon()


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
		app_icon_rect.texture = ImageTexture.create_from_image(img)
