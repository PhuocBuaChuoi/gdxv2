extends SceneTree

## CLI Packer: godot --headless --path . --script tools/packaging/vault_packer.gd -- --out=build/staging/game_assets.vpak
## Chỉ đóng gói tài nguyên runtime thực sự sử dụng (bỏ qua 40 ảnh prototype ai_* thừa và không phình PCM16 vì
## AudioManager đã tổng hợp mượt 2 bản nhạc trực tiếp từ ~8KB mã nguồn theo yêu cầu).

const VaultScript = preload("res://autoloads/asset_vault.gd")


func _collect_files(dir_path: String, exts: Array[String], out: Array[String], skip_ai_raw: bool = false) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if fn != "." and fn != ".." and not fn.begins_with("."):
			var full := dir_path.path_join(fn)
			if d.current_is_dir():
				_collect_files(full, exts, out, skip_ai_raw)
			else:
				if skip_ai_raw and fn.begins_with("ai_"):
					fn = d.get_next()
					continue
				for ext in exts:
					if fn.to_lower().ends_with(ext):
						out.append(full)
						break
		fn = d.get_next()
	d.list_dir_end()


func _init() -> void:
	var out_path := "build/staging/game_assets.vpak"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_path = arg.substr(6)

	var abs_out := ProjectSettings.globalize_path("res://").path_join(out_path) if not out_path.is_absolute_path() else out_path
	DirAccess.make_dir_recursive_absolute(abs_out.get_base_dir())

	var entries: Dictionary = {}
	var files: Array[String] = []
	_collect_files("res://assets/sprites", [".png"], files, true)
	_collect_files("res://resources/lang", [".json"], files, false)
	files.append("res://resources/neon_tiles_atlas.png")

	for res_p in files:
		if FileAccess.file_exists(res_p):
			entries[res_p] = FileAccess.get_file_as_bytes(res_p)

	var summary: Dictionary = VaultScript.build_vault(abs_out, entries)
	print("VAULT_PACK_RESULT=" + JSON.stringify(summary))
	quit(0 if bool(summary.get("ok", false)) else 1)
