@tool
extends RefCounted

## Centralizes the user://little_helper/settings.cfg path and one-time legacy migration.

const SETTINGS_DIR := "user://little_helper"
const SETTINGS_FILE_PATH := "user://little_helper/settings.cfg"
const LEGACY_SETTINGS_FILE_PATH := "user://little_helper_settings.cfg"


static func ensure_settings_path() -> String:
	var abs_dir := ProjectSettings.globalize_path(SETTINGS_DIR)
	if not DirAccess.dir_exists_absolute(abs_dir):
		DirAccess.make_dir_recursive_absolute(abs_dir)

	if FileAccess.file_exists(LEGACY_SETTINGS_FILE_PATH) and not FileAccess.file_exists(SETTINGS_FILE_PATH):
		var legacy_abs := ProjectSettings.globalize_path(LEGACY_SETTINGS_FILE_PATH)
		var new_abs := ProjectSettings.globalize_path(SETTINGS_FILE_PATH)
		var copy_err := DirAccess.copy_absolute(legacy_abs, new_abs)
		if copy_err == OK and FileAccess.file_exists(SETTINGS_FILE_PATH):
			DirAccess.remove_absolute(legacy_abs)
	return SETTINGS_FILE_PATH
