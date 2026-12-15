@tool
extends RefCounted

## Snapshots pre-edit script contents per agent turn and supports 1-click multi-file revert.

var _active_snapshots: Dictionary = {} # path -> {"existed": bool, "content": String}
var _active_committed: Dictionary = {} # path -> true
var _checkpoints: Array[Dictionary] = []


func begin_turn() -> void:
	_active_snapshots.clear()
	_active_committed.clear()


func snapshot_before_edit(raw_path: String) -> void:
	var path := _normalize_res_path(raw_path)
	if path.is_empty() or _active_snapshots.has(path):
		return
	var existed := FileAccess.file_exists(path)
	var content := FileAccess.get_file_as_string(path) if existed else ""
	_active_snapshots[path] = {
		"existed": existed,
		"content": content,
	}


func mark_edit_succeeded(raw_path: String) -> void:
	var path := _normalize_res_path(raw_path)
	if path.is_empty() or not _active_snapshots.has(path):
		return
	_active_committed[path] = true


func commit_turn() -> int:
	if _active_committed.is_empty():
		begin_turn()
		return -1
	var files := {}
	for path in _active_committed.keys():
		if _active_snapshots.has(path):
			files[path] = _active_snapshots[path].duplicate(true)
	begin_turn()
	if files.is_empty():
		return -1
	var ckpt_id := _checkpoints.size()
	_checkpoints.append({
		"files": files,
		"reverted": false,
	})
	return ckpt_id


func get_checkpoint_info(checkpoint_id: int) -> Dictionary:
	if checkpoint_id < 0 or checkpoint_id >= _checkpoints.size():
		return {"exists": false, "count": 0, "reverted": false, "paths": []}
	var ckpt: Dictionary = _checkpoints[checkpoint_id]
	var files: Dictionary = ckpt.get("files", {})
	var paths: Array[String] = []
	for p in files.keys():
		paths.append(str(p))
	return {
		"exists": true,
		"count": files.size(),
		"reverted": bool(ckpt.get("reverted", false)),
		"paths": paths,
	}


func revert_checkpoint(checkpoint_id: int) -> Dictionary:
	if checkpoint_id < 0 or checkpoint_id >= _checkpoints.size():
		return {"error": "Checkpoint not found."}
	var ckpt: Dictionary = _checkpoints[checkpoint_id]
	if bool(ckpt.get("reverted", false)):
		return {"error": "This turn's edits were already reverted."}

	var files: Dictionary = ckpt.get("files", {})
	var restored: Array[String] = []
	var deleted: Array[String] = []
	var errors: Array[String] = []

	for raw_p in files.keys():
		var path := str(raw_p)
		var snap: Dictionary = files[raw_p]
		var existed := bool(snap.get("existed", true))
		if existed:
			var prev_content := str(snap.get("content", ""))
			if _write_and_reload_script(path, prev_content):
				restored.append(path)
			else:
				errors.append("Failed to restore %s" % path)
		else:
			if _delete_created_script(path):
				deleted.append(path)
			else:
				errors.append("Failed to delete %s" % path)

	if Engine.is_editor_hint() and EditorInterface != null:
		var fs := EditorInterface.get_resource_filesystem()
		if fs:
			fs.scan()

	if errors.is_empty():
		ckpt["reverted"] = true

	return {
		"success": errors.is_empty(),
		"restored": restored,
		"deleted": deleted,
		"errors": errors,
	}


func _normalize_res_path(raw_path: String) -> String:
	var p := raw_path.strip_edges()
	if p.is_empty():
		return ""
	if not p.begins_with("res://"):
		p = "res://" + p.trim_prefix("/")
	return p


func _write_and_reload_script(path: String, content: String) -> bool:
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if not fa:
		return false
	fa.store_string(content)
	fa.close()

	if Engine.is_editor_hint() and EditorInterface != null:
		var script_res := ResourceLoader.load(path) as Script if ResourceLoader.exists(path) else null
		if is_instance_valid(script_res):
			script_res.source_code = content
			script_res.reload(true)
			var se := EditorInterface.get_script_editor()
			if se and se.has_method("get_open_script_editors"):
				var open_eds := se.get_open_script_editors()
				var open_scripts := se.get_open_scripts()
				for i in range(mini(open_eds.size(), open_scripts.size())):
					var s = open_scripts[i]
					if is_instance_valid(s) and s.resource_path == path:
						var ed = open_eds[i]
						if ed and ed.has_method("get_base_editor"):
							var base := ed.get_base_editor()
							if base is TextEdit:
								if base.text != content:
									base.text = content
								base.tag_saved_version()
	return true


func _delete_created_script(path: String) -> bool:
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		var err := DirAccess.remove_absolute(abs_path)
		if err != OK:
			return false
	var uid_path := path + ".uid"
	if FileAccess.file_exists(uid_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(uid_path))
	return true
