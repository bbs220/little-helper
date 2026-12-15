@tool
extends RefCounted

## SVG icon rasterizer, cache, and editor theme fallback helper for LittleHelper dock UI.

const ICONS_DIR := "res://addons/LittleHelper/icons/"
const TRASH_SVG := ICONS_DIR + "trash.svg"
const SEND_SVG := ICONS_DIR + "send.svg"
const PLUS_SVG := ICONS_DIR + "plus.svg"
const CHEVRON_DOWN_SVG := ICONS_DIR + "chevron_down.svg"
const CHEVRON_UP_SVG := ICONS_DIR + "chevron_up.svg"
const SETTINGS_SVG := ICONS_DIR + "settings.svg"
const CIRCLE_ARROW_SVG := ICONS_DIR + "circle_arrow.svg"
const CROSS_SVG := ICONS_DIR + "cross.svg"
const SCRIPT_SVG := ICONS_DIR + "script.svg"
const NODE_SVG := ICONS_DIR + "node.svg"
const TREE_SVG := ICONS_DIR + "tree.svg"
const BOOK_SVG := ICONS_DIR + "book.svg"
const TERMINAL_SVG := ICONS_DIR + "terminal.svg"
const FOLDER_SVG := ICONS_DIR + "folder.svg"
const BOLT_SVG := ICONS_DIR + "bolt.svg"
const COPY_SVG := ICONS_DIR + "copy.svg"
const EDIT_SVG := ICONS_DIR + "edit.svg"
const CHART_SVG := ICONS_DIR + "chart.svg"

const _MENTION_ICON_MAP := {
	"@script": {"svg": SCRIPT_SVG, "theme": ["Script"]},
	"@node": {"svg": NODE_SVG, "theme": ["Node"]},
	"@tree": {"svg": TREE_SVG, "theme": ["Tree"]},
	"@docs": {"svg": BOOK_SVG, "theme": ["Help"]},
	"@logs": {"svg": TERMINAL_SVG, "theme": ["FileList"]}
}

const _COMMAND_ICON_MAP := {
	"/help": {"theme": ["HelpSearch", "Help"]},
	"/selected": {"theme": ["ToolSelect", "Node"]},
	"/select": {"theme": ["ToolSelect", "Node"]},
	"/tree": {"theme": ["Tree", "FileList"]},
	"/inspect": {"theme": ["Search", "Zoom"]},
	"/tools": {"theme": ["Tools"]},
	"/save": {"theme": ["Save"]},
	"/open": {"theme": ["Load", "Folder"]},
	"/remove": {"theme": ["Remove", "Close"]},
	"/run": {"theme": ["MainPlay", "Play"]},
	"/stop": {"theme": ["Stop"]},
	"/logs": {"theme": ["FileList", "TextFile"]},
	"/setting": {"svg": SETTINGS_SVG, "size": 14},
	"/eval": {"theme": ["GDScript", "Script"]},
	"/doc": {"theme": ["HelpSearch", "Help"]},
	"/script": {"theme": ["Script"]},
	"/clear": {"svg": TRASH_SVG, "size": 14},
	"/error": {"svg": CROSS_SVG, "size": 14}
}

var _cache: Dictionary = {}


func get_svg_icon(path: String, target_size: int = 16) -> Texture2D:
	var key := "%s_%d" % [path, target_size]
	if _cache.has(key):
		return _cache[key]
	var tex := _load_svg_icon(path, target_size)
	if tex:
		_cache[key] = tex
	return tex


func _load_svg_icon(path: String, target_size: int = 16) -> Texture2D:
	if not FileAccess.file_exists(path):
		return null
	
	var svg_str := FileAccess.get_file_as_string(path)
	if svg_str.is_empty():
		return null
	
	# Strip DOCTYPE / comment headers so ThorVG parses a clean SVG root
	var svg_start := svg_str.find("<svg")
	if svg_start > 0:
		svg_str = svg_str.substr(svg_start)
	
	var img := Image.new()
	var err := img.load_svg_from_string(svg_str)
	if err != OK:
		err = img.load_svg_from_buffer(FileAccess.get_file_as_bytes(path))
	
	if err == OK and not img.is_empty():
		if img.get_width() != target_size or img.get_height() != target_size:
			var scale_factor := float(target_size) / float(maxi(img.get_width(), 1))
			var img_scaled := Image.new()
			if img_scaled.load_svg_from_string(svg_str, scale_factor) == OK and not img_scaled.is_empty():
				return ImageTexture.create_from_image(img_scaled)
			img.resize(target_size, target_size, Image.INTERPOLATE_LANCZOS)
		return ImageTexture.create_from_image(img)
	
	return null


func get_indicator_icon(host: Control, kind: String) -> Texture2D:
	if kind == "busy":
		var tex := get_svg_icon(CIRCLE_ARROW_SVG, 16)
		if tex:
			return tex
		return _find_editor_icon(host, ["Reload", "Progress1", "Loop", "Time"])
	elif kind == "error":
		var tex := get_svg_icon(CROSS_SVG, 16)
		if tex:
			return tex
		return _find_editor_icon(host, ["Close", "Error", "StatusError"])
	return null


func get_mention_icon(host: Control, mention_name: String) -> Texture2D:
	if mention_name == "@Browse...":
		var folder_tex := get_svg_icon(FOLDER_SVG, 16)
		return folder_tex if folder_tex else _find_editor_icon(host, ["Folder", "Load"])
	if mention_name.begins_with("res://"):
		var ext := mention_name.get_extension().to_lower()
		if ext == "gd" or ext == "cs" or ext == "gdshader" or ext == "shader":
			var script_tex := get_svg_icon(SCRIPT_SVG, 16)
			return script_tex if script_tex else _find_editor_icon(host, ["Script"])
		if ext == "tscn":
			var scene_tex := _find_editor_icon(host, ["PackedScene"])
			return scene_tex if scene_tex else get_svg_icon(TREE_SVG, 16)
		var file_tex := get_svg_icon(FOLDER_SVG, 16)
		return file_tex if file_tex else _find_editor_icon(host, ["File"])
	var entry: Dictionary = _MENTION_ICON_MAP.get(mention_name, {})
	if entry.is_empty():
		return null
	if entry.has("svg"):
		var tex := get_svg_icon(entry["svg"], 16)
		if tex:
			return tex
	return _find_editor_icon(host, entry.get("theme", []))


func get_command_icon(host: Control, cmd_name: String) -> Texture2D:
	var entry: Dictionary = _COMMAND_ICON_MAP.get(cmd_name, {})
	if entry.is_empty():
		return null
	if entry.has("svg"):
		return get_svg_icon(entry["svg"], int(entry.get("size", 14)))
	if not Engine.is_editor_hint():
		return null
	return _find_editor_icon(host, entry.get("theme", []))


func _find_editor_icon(host: Control, candidates: Array) -> Texture2D:
	if not Engine.is_editor_hint() or not is_instance_valid(host):
		return null
	for cand in candidates:
		if host.has_theme_icon(cand, "EditorIcons"):
			return host.get_theme_icon(cand, "EditorIcons")
	return null
