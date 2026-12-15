@tool
extends RefCounted

## Handles [Apply to Script] diff previews, active ScriptEditor sync, 1-click [Revert], and [Save as File].

const ToolRegistry = preload("res://addons/LittleHelper/src/core/tool_registry.gd")
const Utils = preload("res://addons/LittleHelper/src/tools/tool_utils.gd")

var _host: Control = null
var _notice_cb: Callable = Callable()
var _apply_diff_dialog: ConfirmationDialog = null
var _apply_diff_label: RichTextLabel = null
var _pending_script_apply: Dictionary = {}
var _script_backups: Array[Dictionary] = []


func _init(host: Control, notice_cb: Callable) -> void:
	_host = host
	_notice_cb = notice_cb


func apply_code_to_active_script(code: String) -> void:
	var script: Script = Utils.get_active_script()
	if not is_instance_valid(script):
		_emit_notice("[color=#ffcc66]Please open a script in Godot's Script Editor first to apply this code.[/color]")
		return
	var path: String = script.resource_path
	if path.is_empty():
		_emit_notice("[color=#ff7777]Active script is unsaved. Please save it first.[/color]")
		return
	var existing: String = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else script.source_code
	if existing.replace("\r\n", "\n") == code.replace("\r\n", "\n"):
		_emit_notice("[color=#88ccff]No changes detected — [b]%s[/b] already matches this snippet.[/color]" % path.get_file())
		return
	_show_apply_diff_dialog(script, path, existing, code)


func revert_script_apply(backup_idx: int) -> void:
	if backup_idx < 0 or backup_idx >= _script_backups.size():
		return
	var entry := _script_backups[backup_idx]
	var path: String = str(entry.get("path", ""))
	var previous: String = str(entry.get("previous", ""))
	if path.is_empty():
		return
	var script: Script = ResourceLoader.load(path) as Script if ResourceLoader.exists(path) else null
	if _write_and_reload_script(path, previous, script):
		_emit_notice("[color=#66ccff]Reverted [b]%s[/b] back to its previous contents.[/color]" % path.get_file())
	else:
		_emit_notice("[color=#ff7777]Failed to revert %s.[/color]" % path)


func save_code_as_new_script(code: String) -> void:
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
		_emit_notice("[color=#66ff99]Saved and opened new script at [b]%s[/b].[/color]" % save_path)
	else:
		_emit_notice("[color=#ff7777]Error: %s[/color]" % str(res.get("error", "Failed to create script.")))


func _emit_notice(bbcode: String) -> void:
	if _notice_cb.is_valid():
		_notice_cb.call(bbcode)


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
		if is_instance_valid(_host):
			_host.add_child(_apply_diff_dialog)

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
		_emit_notice("[color=#ff7777]Failed to write to %s.[/color]" % path)
		return

	var backup_idx := _script_backups.size()
	_script_backups.append({
		"path": path,
		"previous": previous,
		"applied": code,
	})
	var added := int(pending.get("added", 0))
	var removed := int(pending.get("removed", 0))
	_emit_notice(
		"[color=#66ff99]Applied code to [b]%s[/b][/color] ([color=#66ff99]+%d[/color] / [color=#ff7777]-%d[/color] lines)  |  [url=revert_apply:%d][color=#ffcc66][Revert][/color][/url]" % [path.get_file(), added, removed, backup_idx]
	)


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
