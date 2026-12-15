@tool
extends Node

## Handles checking GitHub Releases and installing LittleHelper ZIP updates in-engine.

const RELEASE_API_URL := "https://api.github.com/repos/bbs220/little-helper/releases/latest"
const UPDATE_ZIP_CACHE := "user://LittleHelper_update.zip"

var _update_http_req: HTTPRequest = null
var _download_http_req: HTTPRequest = null
var _version_label: Label = null
var _check_btn: Button = null
var _status_label: Label = null
var _action_btn: Button = null
var _progress_bar: ProgressBar = null
var _pending_url: String = ""
var _pending_tag: String = ""


func _ready() -> void:
	name = "LittleHelperPluginUpdater"
	if not _update_http_req:
		_update_http_req = HTTPRequest.new()
		_update_http_req.name = "UpdateCheckHTTP"
		add_child(_update_http_req)
		_update_http_req.request_completed.connect(_on_release_check_completed)
	
	if not _download_http_req:
		_download_http_req = HTTPRequest.new()
		_download_http_req.name = "UpdateDownloadHTTP"
		add_child(_download_http_req)
		_download_http_req.request_completed.connect(_on_download_completed)


func setup_ui(form_layout: VBoxContainer, icon_loader) -> void:
	if not is_instance_valid(form_layout):
		return
	
	form_layout.add_child(HSeparator.new())
	
	var update_section := VBoxContainer.new()
	update_section.name = "UpdateSection"
	update_section.add_theme_constant_override("separation", 6)
	form_layout.add_child(update_section)
	
	var title_lbl := Label.new()
	title_lbl.text = "Plugin Updates:"
	update_section.add_child(title_lbl)
	
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	update_section.add_child(row)
	
	_version_label = Label.new()
	_version_label.text = "Current: v%s" % get_current_plugin_version()
	_version_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_version_label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	row.add_child(_version_label)
	
	_check_btn = Button.new()
	_check_btn.text = "Check for Updates"
	_check_btn.tooltip_text = "Check GitHub for newer releases of LittleHelper"
	if icon_loader:
		var check_icon: Texture2D = icon_loader.get_svg_icon(icon_loader.CIRCLE_ARROW_SVG, 14)
		if check_icon:
			_check_btn.icon = check_icon
	_check_btn.pressed.connect(check_for_updates)
	row.add_child(_check_btn)
	
	_status_label = Label.new()
	_status_label.text = ""
	_status_label.custom_minimum_size = Vector2(100, 0)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	update_section.add_child(_status_label)
	
	_progress_bar = ProgressBar.new()
	_progress_bar.custom_minimum_size = Vector2(0, 14)
	_progress_bar.visible = false
	_progress_bar.show_percentage = false
	update_section.add_child(_progress_bar)
	
	_action_btn = Button.new()
	_action_btn.text = "Download & Install Update"
	_action_btn.visible = false
	_action_btn.add_theme_color_override("font_color", Color(0.35, 0.95, 0.55))
	_action_btn.pressed.connect(_on_install_update_pressed)
	update_section.add_child(_action_btn)


func get_current_plugin_version() -> String:
	var cfg := ConfigFile.new()
	if cfg.load("res://addons/LittleHelper/plugin.cfg") == OK:
		return str(cfg.get_value("plugin", "version", "1.3.0"))
	return "1.3.0"


func _parse_semver(ver: String) -> Array[int]:
	var clean := ver.strip_edges().trim_prefix("v")
	var parts := clean.split(".")
	var res: Array[int] = [0, 0, 0]
	for i in range(mini(parts.size(), 3)):
		res[i] = parts[i].to_int()
	return res


func _is_remote_version_greater(remote: String, local: String) -> bool:
	var r := _parse_semver(remote)
	var l := _parse_semver(local)
	for i in range(3):
		if r[i] > l[i]:
			return true
		elif r[i] < l[i]:
			return false
	return false


func check_for_updates() -> void:
	if not is_instance_valid(_update_http_req):
		return
	_set_status("Checking GitHub releases...", Color(0.7, 0.7, 0.7))
	if is_instance_valid(_check_btn):
		_check_btn.disabled = true
	if is_instance_valid(_action_btn):
		_action_btn.visible = false
	
	var headers := PackedStringArray([
		"User-Agent: Godot-LittleHelper-Updater",
		"Accept: application/vnd.github.v3+json"
	])
	var err := _update_http_req.request(RELEASE_API_URL, headers)
	if err != OK:
		_set_status("Failed to start update check (error %d)" % err, Color(1.0, 0.4, 0.4))
		if is_instance_valid(_check_btn):
			_check_btn.disabled = false


func _on_release_check_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not is_instance_valid(_check_btn) or not is_instance_valid(_status_label):
		return
	_check_btn.disabled = false
	if result != HTTPRequest.RESULT_SUCCESS:
		_set_status("Network connection failed", Color(1.0, 0.4, 0.4))
		return
	
	if response_code == 404:
		_set_status("No published releases found on GitHub.", Color(0.7, 0.7, 0.7))
		return
	elif response_code == 403:
		_set_status("GitHub API rate limit reached. Please try again later.", Color(1.0, 0.6, 0.2))
		return
	elif response_code != 200:
		_set_status("GitHub returned HTTP %d" % response_code, Color(1.0, 0.4, 0.4))
		return
	
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK or not json.data is Dictionary:
		_set_status("Failed to parse release metadata", Color(1.0, 0.4, 0.4))
		return
	
	var release_data: Dictionary = json.data
	var remote_tag: String = str(release_data.get("tag_name", ""))
	var current_ver: String = get_current_plugin_version()
	
	if _is_remote_version_greater(remote_tag, current_ver):
		_set_status("Update available: %s!" % remote_tag, Color(0.35, 0.95, 0.55))
		var download_url := ""
		var assets: Array = release_data.get("assets", [])
		for a in assets:
			if a is Dictionary and str(a.get("name", "")).to_lower().ends_with(".zip"):
				download_url = str(a.get("browser_download_url", ""))
				break
		if download_url.is_empty():
			download_url = str(release_data.get("zipball_url", ""))
		
		_pending_url = download_url
		_pending_tag = remote_tag
		_action_btn.text = "Download & Install %s" % remote_tag
		_action_btn.visible = not download_url.is_empty()
	else:
		_set_status("LittleHelper is up to date (v%s)" % current_ver, Color(0.65, 0.7, 0.75))
		_action_btn.visible = false


func _on_install_update_pressed() -> void:
	if _pending_url.is_empty() or not is_instance_valid(_download_http_req):
		return
	
	_action_btn.disabled = true
	_check_btn.disabled = true
	_set_status("Downloading update from GitHub...", Color(0.4, 0.8, 1.0))
	_progress_bar.visible = true
	_progress_bar.value = 0.0
	
	_download_http_req.download_file = UPDATE_ZIP_CACHE
	var headers := PackedStringArray(["User-Agent: Godot-LittleHelper-Updater"])
	var err := _download_http_req.request(_pending_url, headers)
	if err != OK:
		_set_status("Failed to start download (error %d)" % err, Color(1.0, 0.4, 0.4))
		_action_btn.disabled = false
		_check_btn.disabled = false
		_progress_bar.visible = false


func _on_download_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_progress_bar.visible = false
	if result != HTTPRequest.RESULT_SUCCESS or (response_code != 200 and response_code != 302):
		_set_status("Download failed (HTTP %d)" % response_code, Color(1.0, 0.4, 0.4))
		_action_btn.disabled = false
		_check_btn.disabled = false
		return
	
	if not FileAccess.file_exists(UPDATE_ZIP_CACHE):
		_set_status("Downloaded file not found on disk", Color(1.0, 0.4, 0.4))
		_action_btn.disabled = false
		_check_btn.disabled = false
		return
	
	_status_label.text = "Extracting files..."
	
	var reader := ZIPReader.new()
	var open_err := reader.open(UPDATE_ZIP_CACHE)
	if open_err != OK:
		_set_status("Failed to open ZIP (error %d)" % open_err, Color(1.0, 0.4, 0.4))
		_action_btn.disabled = false
		_check_btn.disabled = false
		return
	
	var success_count := _extract_addon_zip(reader)
	reader.close()
	DirAccess.remove_absolute(UPDATE_ZIP_CACHE)
	
	if success_count < 0:
		_set_status("Update failed: archive is missing LittleHelper addon files.", Color(1.0, 0.4, 0.4))
		_action_btn.disabled = false
		_check_btn.disabled = false
		return
	
	_set_status("Updated to %s! (%d files updated)" % [_pending_tag, success_count], Color(0.35, 0.95, 0.55))
	_action_btn.visible = false
	_check_btn.disabled = false
	_version_label.text = "Current: %s" % _pending_tag
	
	if Engine.is_editor_hint():
		var fs = EditorInterface.get_resource_filesystem()
		if fs:
			fs.scan()
	
	_show_restart_dialog(_pending_tag)


func _extract_addon_zip(reader: ZIPReader) -> int:
	const ADDON_ROOT := "res://addons/LittleHelper/"
	var incoming_files := {}
	var zip_entries: Array[Dictionary] = []
	
	for f in reader.get_files():
		var clean_rel := _normalize_addon_rel_path(f)
		if clean_rel.is_empty():
			continue
		var is_dir := f.ends_with("/")
		if not is_dir:
			incoming_files[clean_rel] = true
		zip_entries.append({
			"raw": f,
			"rel": clean_rel,
			"is_dir": is_dir,
		})
	
	if incoming_files.is_empty() or not incoming_files.has("plugin.cfg"):
		return -1
	
	var success_count := 0
	for entry in zip_entries:
		var dest_path := ADDON_ROOT.path_join(entry["rel"])
		if entry["is_dir"]:
			DirAccess.make_dir_recursive_absolute(dest_path)
			continue
		var dir := dest_path.get_base_dir()
		if not DirAccess.dir_exists_absolute(dir):
			DirAccess.make_dir_recursive_absolute(dir)
		var fa := FileAccess.open(dest_path, FileAccess.WRITE)
		if fa:
			fa.store_buffer(reader.read_file(entry["raw"]))
			fa.close()
			success_count += 1
	
	_prune_stale_files(ADDON_ROOT, "", incoming_files)
	return success_count


func _normalize_addon_rel_path(zip_entry: String) -> String:
	var normalized := zip_entry.replace("\\", "/")
	for marker in ["addons/LittleHelper/", "addons/little_helper/"]:
		var idx := normalized.find(marker)
		if idx != -1:
			var rel := normalized.substr(idx + marker.length())
			if rel.begins_with("/") or rel.find("..") != -1:
				return ""
			return rel.trim_suffix("/")
	return ""


func _prune_stale_files(base_dir: String, rel_dir: String, incoming_files: Dictionary) -> bool:
	var current_dir := base_dir.path_join(rel_dir) if not rel_dir.is_empty() else base_dir
	var da := DirAccess.open(current_dir)
	if not da:
		return false
	
	da.list_dir_begin()
	var items: Array[Dictionary] = []
	var item := da.get_next()
	while not item.is_empty():
		if item != "." and item != "..":
			items.append({
				"name": item,
				"is_dir": da.current_is_dir(),
			})
		item = da.get_next()
	da.list_dir_end()
	
	var has_remaining := false
	for entry in items:
		var name: String = entry["name"]
		var child_rel := rel_dir.path_join(name) if not rel_dir.is_empty() else name
		var child_abs := current_dir.path_join(name)
		if entry["is_dir"]:
			var sub_kept := _prune_stale_files(base_dir, child_rel, incoming_files)
			if not sub_kept:
				DirAccess.remove_absolute(child_abs)
			else:
				has_remaining = true
		elif _is_stale_file(child_rel, incoming_files):
			DirAccess.remove_absolute(child_abs)
		else:
			has_remaining = true
	
	return has_remaining


func _is_stale_file(rel_path: String, incoming_files: Dictionary) -> bool:
	if incoming_files.has(rel_path):
		return false
	for sidecar_ext in [".uid", ".import"]:
		if rel_path.ends_with(sidecar_ext):
			var asset_rel := rel_path.left(rel_path.length() - sidecar_ext.length())
			if incoming_files.has(asset_rel):
				return false
	return true


func _set_status(msg: String, color: Color) -> void:
	if not is_instance_valid(_status_label):
		return
	_status_label.text = msg
	_status_label.add_theme_color_override("font_color", color)


func _show_restart_dialog(new_version: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var dialog := AcceptDialog.new()
	dialog.title = "LittleHelper Updated"
	dialog.dialog_text = "LittleHelper has been updated to %s!\n\nPlease reload your project (Project -> Reload Current Project) or restart Godot to finish applying the update." % new_version
	dialog.confirmed.connect(func(): dialog.queue_free())
	dialog.canceled.connect(func(): dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()
