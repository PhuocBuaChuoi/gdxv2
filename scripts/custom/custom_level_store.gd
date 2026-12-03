class_name CustomLevelStore
extends RefCounted

## Portable `.gdx.json` storage inside `res://levels/custom/` (copyable/portable across machines),
## with automatic fallback to `user://custom_levels/` if `res://` is read-only in exported builds.

const RES_CUSTOM_DIR := "res://levels/custom"
const USER_CUSTOM_DIR := "user://custom_levels"
const EXT := ".gdx.json"


static func _ensure_dir(dir_path: String) -> bool:
	var abs_path := ProjectSettings.globalize_path(dir_path)
	if DirAccess.dir_exists_absolute(abs_path):
		return true
	return DirAccess.make_dir_recursive_absolute(abs_path) == OK


static func _can_write_dir(dir_path: String) -> bool:
	if dir_path.begins_with("res://") and not OS.has_feature("editor"):
		return false
	if not _ensure_dir(dir_path):
		return false
	var probe := dir_path.path_join(".write_probe.tmp")
	var abs_probe := ProjectSettings.globalize_path(probe)
	var f := FileAccess.open(abs_probe, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("ok")
	f.close()
	DirAccess.remove_absolute(abs_probe)
	return true


static func active_save_dir(dir_override: String = "") -> String:
	if dir_override != "":
		_ensure_dir(dir_override)
		return dir_override
	if _can_write_dir(RES_CUSTOM_DIR):
		return RES_CUSTOM_DIR
	_ensure_dir(USER_CUSTOM_DIR)
	return USER_CUSTOM_DIR


static func get_portable_dir_abs(dir_override: String = "") -> String:
	return ProjectSettings.globalize_path(active_save_dir(dir_override))


static func open_custom_folder(dir_override: String = "") -> void:
	OS.shell_open(get_portable_dir_abs(dir_override))


static func slugify(text: String) -> String:
	var lower := text.strip_edges().to_lower()
	var out := ""
	var prev_dash := false
	for i in range(lower.length()):
		var ch := lower.unicode_at(i)
		var is_alnum := (ch >= 97 and ch <= 122) or (ch >= 48 and ch <= 57)
		if is_alnum:
			out += char(ch)
			prev_dash = false
		elif not prev_dash and out != "":
			out += "_"
			prev_dash = true
	out = out.trim_suffix("_")
	if out == "":
		out = "custom_level"
	return out


static func _scan_dir(dir_path: String) -> Array[String]:
	var found: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		var abs_dir := ProjectSettings.globalize_path(dir_path)
		if DirAccess.dir_exists_absolute(abs_dir):
			dir = DirAccess.open(abs_dir)
	if dir == null:
		return found
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(EXT):
			found.append(dir_path.path_join(fname))
		fname = dir.get_next()
	dir.list_dir_end()
	found.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	return found


static func pack_bonus_levels_dir() -> String:
	var exe_dir := OS.get_executable_path().get_base_dir()
	if exe_dir == "":
		return ""
	return exe_dir.path_join("packs").path_join("bonus_levels")


static func list_level_files(dir_override: String = "") -> Array[String]:
	if dir_override != "":
		var out_override: Array[String] = []
		for path in _scan_dir(dir_override):
			var data := load_file(path)
			if data.is_empty():
				continue
			out_override.append(path)
		return out_override
	var files: Array[String] = []
	var seen_ids := {}
	var candidates: Array[String] = _scan_dir(USER_CUSTOM_DIR)
	var bonus_dir := pack_bonus_levels_dir()
	if bonus_dir != "" and DirAccess.dir_exists_absolute(bonus_dir):
		candidates.append_array(_scan_dir(bonus_dir))
	candidates.append_array(_scan_dir(RES_CUSTOM_DIR))
	for path in candidates:
		var data := load_file(path)
		if data.is_empty():
			continue
		var lid := str(data.get("id", path.get_file()))
		if seen_ids.has(lid):
			continue
		seen_ids[lid] = true
		files.append(path)
	return files


static func list_levels(dir_override: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for path in list_level_files(dir_override):
		var data := load_file(path)
		if data.is_empty():
			continue
		out.append({
			"path": path,
			"data": data,
			"name": str(data.get("name", path.get_file().trim_suffix(EXT))),
			"id": str(data.get("id", "")),
			"is_portable_res": path.begins_with(RES_CUSTOM_DIR),
		})
	return out


static func load_file(path: String) -> Dictionary:
	var abs_path := ProjectSettings.globalize_path(path)
	var use_path := path if FileAccess.file_exists(path) else abs_path
	if not FileAccess.file_exists(use_path):
		return {}
	return parse_json_data(FileAccess.get_file_as_string(use_path))


static func _is_valid_num(v: Variant) -> bool:
	if v is int:
		return true
	if v is float:
		return not (is_nan(v as float) or is_inf(v as float))
	return false


static func _sanitize_str(v: Variant, fallback: String) -> String:
	if v == null or not (v is String):
		return fallback
	var s := (v as String).strip_edges()
	return fallback if s == "" else (v as String)


static func _sanitize_vec2_arr(v: Variant, fallback: Array[float]) -> Array[float]:
	if v is Array:
		var arr := v as Array
		if arr.size() >= 2 and _is_valid_num(arr[0]) and _is_valid_num(arr[1]):
			return [float(arr[0]), float(arr[1])]
	return fallback.duplicate()


static func _sanitize_vec2i_arr(v: Variant, fallback: Array[int], min_val: int = 1) -> Array[int]:
	if v is Array:
		var arr := v as Array
		if arr.size() >= 2 and _is_valid_num(arr[0]) and _is_valid_num(arr[1]):
			return [maxi(min_val, int(arr[0])), maxi(min_val, int(arr[1]))]
	return fallback.duplicate()


static func _sanitize_int(v: Variant, fallback: int) -> int:
	if _is_valid_num(v):
		return int(v)
	if v is String and (v as String).is_valid_int():
		return int(v)
	return fallback


static func _sanitize_float(v: Variant, fallback: float) -> float:
	if _is_valid_num(v):
		return float(v)
	if v is String and (v as String).is_valid_float():
		return float(v)
	return fallback


static func _sanitize_bool(v: Variant, fallback: bool) -> bool:
	if v is bool:
		return v as bool
	return fallback


static func _sanitize_str_arr(v: Variant) -> Array[String]:
	var out: Array[String] = []
	if v is Array:
		for item in (v as Array):
			if item is String:
				var s := (item as String).strip_edges()
				if s != "":
					out.append(s)
	return out


static func _sanitize_rgba_arr(v: Variant, fallback: Array[float]) -> Array[float]:
	if v is Array:
		var arr := v as Array
		if arr.size() >= 3 and _is_valid_num(arr[0]) and _is_valid_num(arr[1]) and _is_valid_num(arr[2]):
			var a := clampf(float(arr[3]), 0.0, 1.0) if (arr.size() >= 4 and _is_valid_num(arr[3])) else 1.0
			return [
				clampf(float(arr[0]), 0.0, 1.0),
				clampf(float(arr[1]), 0.0, 1.0),
				clampf(float(arr[2]), 0.0, 1.0),
				a,
			]
	if v is String and Color.html_is_valid(str(v)):
		var c := Color.html(str(v))
		return [c.r, c.g, c.b, c.a]
	return fallback.duplicate()


static func _sanitize_obj_props(obj_type: String, raw_props: Variant) -> Dictionary:
	var src: Dictionary = raw_props as Dictionary if (raw_props is Dictionary) else {}
	var clean: Dictionary = {}
	for k in src.keys():
		var val: Variant = src[k]
		if val != null:
			clean[k] = val.duplicate(true) if (val is Dictionary or val is Array) else val
	match obj_type:
		"ControlSign":
			clean["text"] = _sanitize_str(src.get("text", null), "P1 & P2 CO-OP!")
		"SpikeHazard":
			clean["hazard_type"] = _sanitize_int(src.get("hazard_type", null), 0)
			clean["tile_count"] = maxi(1, _sanitize_int(src.get("tile_count", null), 2))
			clean["orientation"] = _sanitize_int(src.get("orientation", null), 0)
		"LaserHazard":
			clean["hazard_type"] = _sanitize_int(src.get("hazard_type", null), 0)
			clean["period"] = _sanitize_float(src.get("period", null), 2.0)
			clean["duty"] = clampf(_sanitize_float(src.get("duty", null), 0.5), 0.0, 1.0)
			clean["start_on"] = _sanitize_bool(src.get("start_on", null), true)
		"FormPortal":
			var tf := _sanitize_str(src.get("target_form", null), "CUBE").to_upper()
			clean["target_form"] = tf if tf in ["CUBE", "SHIP", "UFO", "DASH"] else "CUBE"
			var ap := _sanitize_str(src.get("allowed_player", null), "BOTH").to_upper()
			clean["allowed_player"] = ap if ap in ["BOTH", "P1_ONLY", "P2_ONLY"] else "BOTH"
		"GravityPortal":
			clean["direction_mode"] = _sanitize_int(src.get("direction_mode", null), 1)
			clean["target_direction"] = _sanitize_int(src.get("target_direction", null), -1)
			clean["one_shot"] = _sanitize_bool(src.get("one_shot", null), false)
			var gp_ap := _sanitize_str(src.get("allowed_player", null), "BOTH").to_upper()
			clean["allowed_player"] = gp_ap if gp_ap in ["BOTH", "P1_ONLY", "P2_ONLY"] else "BOTH"
		"JumpPad":
			clean["pad_type"] = _sanitize_int(src.get("pad_type", null), 0)
		"JumpOrb":
			clean["orb_type"] = _sanitize_int(src.get("orb_type", null), 0)
		"PressureButton":
			clean["mode"] = _sanitize_int(src.get("mode", null), 0)
			clean["activator"] = _sanitize_int(src.get("activator", null), 0)
			clean["pair_window"] = _sanitize_float(src.get("pair_window", null), 0.5)
			clean["paired_uid"] = _sanitize_str(src.get("paired_uid", null), "")
		"MechanizedPlatform":
			clean["move_offset"] = _sanitize_vec2_arr(src.get("move_offset", null), [0.0, -96.0])
			clean["speed"] = _sanitize_float(src.get("speed", null), 140.0)
			clean["require_all"] = _sanitize_bool(src.get("require_all", null), false)
			clean["linked_uids"] = _sanitize_str_arr(src.get("linked_uids", null))
		"EnergyGate":
			clean["gate_size"] = _sanitize_vec2i_arr(src.get("gate_size", null), [2, 3], 1)
			clean["require_all"] = _sanitize_bool(src.get("require_all", null), true)
			clean["open_time"] = _sanitize_float(src.get("open_time", null), 0.18)
			clean["linked_uids"] = _sanitize_str_arr(src.get("linked_uids", null))
		"BreakableDashBlock":
			clean["block_size"] = _sanitize_vec2i_arr(src.get("block_size", null), [1, 3], 1)
		"BalancedFloatPair":
			clean["horizontal_separation"] = _sanitize_float(src.get("horizontal_separation", null), 96.0)
			clean["spring_strength"] = _sanitize_float(src.get("spring_strength", null), 18.0)
			clean["damping"] = _sanitize_float(src.get("damping", null), 7.0)
		"RestorePoint":
			clean["checkpoint_order"] = _sanitize_int(src.get("checkpoint_order", null), 1)
			clean["require_both_players"] = _sanitize_bool(src.get("require_both_players", null), false)
		"DualExitGate":
			clean["hold_time"] = _sanitize_float(src.get("hold_time", null), 0.5)
		"DecoProp":
			clean["prop_type"] = _sanitize_int(src.get("prop_type", null), 0)
			clean["flip_h"] = _sanitize_bool(src.get("flip_h", null), false)
		"GdDecoBlock":
			clean["block_type"] = clampi(_sanitize_int(src.get("block_type", null), 0), 0, 5)
			clean["block_scale"] = clampf(_sanitize_float(src.get("block_scale", null), 1.0), 0.25, 4.0)
			clean["spin_speed"] = clampf(_sanitize_float(src.get("spin_speed", null), 0.0), -12.0, 12.0)
			clean["pulse_amount"] = clampf(_sanitize_float(src.get("pulse_amount", null), 0.0), 0.0, 2.0)
			clean["rotation_deg"] = _sanitize_float(src.get("rotation_deg", null), 0.0)
			clean["color_channel"] = clampi(_sanitize_int(src.get("color_channel", null), 0), 0, 2)
			clean["custom_color"] = _sanitize_rgba_arr(src.get("custom_color", null), [0.0, 0.94, 1.0, 1.0])
		"ColorTrigger":
			clean["condition_type"] = clampi(_sanitize_int(src.get("condition_type", null), 0), 0, 4)
			clean["target_channel"] = clampi(_sanitize_int(src.get("target_channel", null), 2), 0, 2)
			clean["target_color"] = _sanitize_rgba_arr(src.get("target_color", null), [1.0, 0.25, 0.45, 1.0])
			clean["duration"] = clampf(_sanitize_float(src.get("duration", null), 0.45), 0.0, 8.0)
			clean["one_shot"] = _sanitize_bool(src.get("one_shot", null), true)
			clean["revert_on_release"] = _sanitize_bool(src.get("revert_on_release", null), false)
			var ct_p := _sanitize_str(src.get("required_player", null), "BOTH").to_upper()
			clean["required_player"] = ct_p if ct_p in ["BOTH", "P1_ONLY", "P2_ONLY"] else "BOTH"
			var ct_f := _sanitize_str(src.get("required_form", null), "SHIP").to_upper()
			clean["required_form"] = ct_f if ct_f in ["CUBE", "SHIP", "UFO", "DASH"] else "SHIP"
			clean["trigger_time"] = clampf(_sanitize_float(src.get("trigger_time", null), 3.0), 0.0, 300.0)
			clean["zone_height"] = clampf(_sanitize_float(src.get("zone_height", null), 192.0), 48.0, 960.0)
			clean["require_all"] = _sanitize_bool(src.get("require_all", null), false)
			clean["linked_uids"] = _sanitize_str_arr(src.get("linked_uids", null))
	return clean


static func parse_json_data(raw: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return {}
	var d := (parsed as Dictionary).duplicate(true)
	var raw_map_v: Variant = d.get("ascii_map", null)
	if not (raw_map_v is Array):
		return {}
	var raw_map := raw_map_v as Array
	if raw_map.is_empty():
		return {}
	var clean_map: Array[String] = []
	var max_cols := 0
	for row_v in raw_map:
		var row_s := (row_v as String) if (row_v is String) else ""
		clean_map.append(row_s)
		max_cols = maxi(max_cols, row_s.length())
	if max_cols <= 0:
		return {}
	d["ascii_map"] = clean_map

	d["format"] = _sanitize_str(d.get("format", null), "gdxv2-level")
	var ver_v: Variant = d.get("version", null)
	d["version"] = int(ver_v) if _is_valid_num(ver_v) else 1

	var raw_id: Variant = d.get("id", null)
	var id_str := ""
	if raw_id is String:
		id_str = (raw_id as String).strip_edges()
	elif _is_valid_num(raw_id):
		var num_f := float(raw_id)
		id_str = str(int(num_f)) if is_equal_approx(num_f, float(int(num_f))) else str(num_f)
	if id_str == "":
		id_str = "custom_%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 1000]
	d["id"] = id_str

	d["name"] = _sanitize_str(d.get("name", null), "Custom Stage")
	d["author"] = _sanitize_str(d.get("author", null), "Player")

	var bg := _sanitize_str(d.get("background", null), "FOREST").to_upper()
	d["background"] = bg if bg in CustomLevelCatalog.STAGE_THEMES else "FOREST"

	var dim_v: Variant = d.get("dim", null)
	d["dim"] = clampf(float(dim_v), 0.0, 1.0) if _is_valid_num(dim_v) else 0.55
	d["terrain_color"] = _sanitize_rgba_arr(d.get("terrain_color", null), [0.0, 0.94, 1.0, 1.0])
	d["deco_color"] = _sanitize_rgba_arr(d.get("deco_color", null), [0.0, 0.94, 1.0, 1.0])

	var valid_forms := ["CUBE", "SHIP", "UFO", "DASH"]
	var sf1 := _sanitize_str(d.get("start_form_p1", null), "CUBE").to_upper()
	d["start_form_p1"] = sf1 if sf1 in valid_forms else "CUBE"
	var sf2 := _sanitize_str(d.get("start_form_p2", null), "CUBE").to_upper()
	d["start_form_p2"] = sf2 if sf2 in valid_forms else "CUBE"

	var cols_v: Variant = d.get("grid_cols", null)
	d["grid_cols"] = int(cols_v) if (_is_valid_num(cols_v) and int(cols_v) > 0) else max_cols
	var rows_v: Variant = d.get("grid_rows", null)
	d["grid_rows"] = int(rows_v) if (_is_valid_num(rows_v) and int(rows_v) > 0) else clean_map.size()

	d["spawn_p1"] = _sanitize_vec2_arr(d.get("spawn_p1", null), [144.0, 384.0])
	d["spawn_p2"] = _sanitize_vec2_arr(d.get("spawn_p2", null), [216.0, 384.0])

	var clean_objs: Array[Dictionary] = []
	var seen_uids := {}
	var raw_objs: Variant = d.get("objects", null)
	if raw_objs is Array:
		var idx := 0
		for item in (raw_objs as Array):
			if not (item is Dictionary):
				continue
			var obj := (item as Dictionary).duplicate(true)
			var obj_type := _sanitize_str(obj.get("type", null), "")
			obj["type"] = obj_type
			var uid := _sanitize_str(obj.get("uid", null), "")
			if uid == "" or seen_uids.has(uid):
				var prefix := obj_type.to_lower() if obj_type != "" else "obj"
				uid = "%s_%d_%d" % [prefix, Time.get_ticks_usec() % 1000000, idx]
				while seen_uids.has(uid):
					idx += 1
					uid = "%s_%d_%d" % [prefix, Time.get_ticks_usec() % 1000000, idx]
			seen_uids[uid] = true
			obj["uid"] = uid
			idx += 1
			obj["pos"] = _sanitize_vec2_arr(obj.get("pos", null), [0.0, 0.0])
			obj["props"] = _sanitize_obj_props(obj_type, obj.get("props", null))
			var default_container := str(CustomLevelCatalog.TYPE_TO_CONTAINER.get(obj_type, "Mechanisms"))
			obj["container"] = _sanitize_str(obj.get("container", null), default_container)
			clean_objs.append(obj)
	d["objects"] = clean_objs
	return d


static func _unique_path_in_dir(target_dir: String, clean: Dictionary) -> String:
	var base := slugify(_sanitize_str(clean.get("name", null), "custom_stage"))
	var out_path := target_dir.path_join("%s%s" % [base, EXT])
	var n := 2
	while FileAccess.file_exists(out_path) or FileAccess.file_exists(ProjectSettings.globalize_path(out_path)):
		var existing := load_file(out_path)
		if not existing.is_empty() and str(existing.get("id", "")) == str(clean["id"]):
			break
		out_path = target_dir.path_join("%s_%d%s" % [base, n, EXT])
		n += 1
	return out_path


static func _write_json_to_path(out_path: String, clean: Dictionary) -> bool:
	if out_path.begins_with("res://") and not OS.has_feature("editor"):
		return false
	var abs_out := ProjectSettings.globalize_path(out_path)
	var parent_dir := abs_out.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent_dir):
		DirAccess.make_dir_recursive_absolute(parent_dir)
	var f := FileAccess.open(abs_out, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(export_json_string(clean))
	f.close()
	return true


static func save_level(data: Dictionary, existing_path: String = "", dir_override: String = "") -> String:
	var clean := data.duplicate(true)
	clean["format"] = "gdxv2-level"
	clean["version"] = 1
	clean["name"] = _sanitize_str(clean.get("name", null), "Custom Stage")
	if clean.get("id", null) == null or str(clean.get("id", "")).strip_edges() == "":
		clean["id"] = "custom_%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 1000]
	var target_dir := active_save_dir(dir_override)
	var out_path := existing_path
	if dir_override == "" and out_path.begins_with("res://") and not _can_write_dir(RES_CUSTOM_DIR):
		_ensure_dir(USER_CUSTOM_DIR)
		out_path = _unique_path_in_dir(USER_CUSTOM_DIR, clean)
	if out_path == "" or not out_path.ends_with(EXT):
		out_path = _unique_path_in_dir(target_dir, clean)
	if _write_json_to_path(out_path, clean):
		return out_path
	if dir_override == "" and not out_path.begins_with(USER_CUSTOM_DIR):
		_ensure_dir(USER_CUSTOM_DIR)
		var fallback_path := _unique_path_in_dir(USER_CUSTOM_DIR, clean)
		if _write_json_to_path(fallback_path, clean):
			return fallback_path
	return ""


static func delete_file(path: String) -> bool:
	var abs_path := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(abs_path):
		return false
	return DirAccess.remove_absolute(abs_path) == OK


static func duplicate_file(path: String, dir_override: String = "") -> String:
	var src := load_file(path)
	if src.is_empty():
		return ""
	src["id"] = "custom_%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 1000]
	src["name"] = "%s (Copy)" % str(src.get("name", "Custom"))
	return save_level(src, "", dir_override)


static func export_json_string(data: Dictionary) -> String:
	return JSON.stringify(data, "\t")


static func import_json_string(raw: String, dir_override: String = "") -> Dictionary:
	var data := parse_json_data(raw)
	if data.is_empty():
		return {"ok": false, "path": "", "data": {}, "error": "invalid_json"}
	var existing_ids := {}
	for entry in list_levels(dir_override):
		var eid := str(entry.get("id", ""))
		if eid != "":
			existing_ids[eid] = true
	var cid := str(data.get("id", ""))
	if cid == "" or existing_ids.has(cid):
		var fresh_id := "custom_%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 100000]
		while existing_ids.has(fresh_id):
			fresh_id = "custom_%d_%d" % [int(Time.get_unix_time_from_system()), randi() % 100000]
		data["id"] = fresh_id
	var saved_path := save_level(data, "", dir_override)
	if saved_path == "":
		return {"ok": false, "path": "", "data": {}, "error": "write_failed"}
	return {"ok": true, "path": saved_path, "data": data, "error": ""}


static func import_from_file(src_path: String, dir_override: String = "") -> Dictionary:
	var clean_src := src_path.strip_edges().trim_prefix("\"").trim_suffix("\"")
	var abs_src := ProjectSettings.globalize_path(clean_src)
	var use_path := clean_src if FileAccess.file_exists(clean_src) else abs_src
	if not FileAccess.file_exists(use_path):
		return {"ok": false, "path": "", "data": {}, "error": "not_found"}
	return import_json_string(FileAccess.get_file_as_string(use_path), dir_override)
