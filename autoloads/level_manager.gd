extends Node

## T7.04 — Quản lý danh sách màn chiến dịch (level_01..level_06) + màn custom (.gdx.json)
## nằm ở vị trí SAU 6 màn khởi đầu, cùng chế độ Playtest cho Level Editor.

const LEVEL_DIR := "res://levels"
const LEVEL_PREFIX := "level_"
const CORE_CAMPAIGN_LEVELS := [
	"res://levels/level_01.tscn",
	"res://levels/level_02.tscn",
	"res://levels/level_03.tscn",
	"res://levels/level_04.tscn",
	"res://levels/level_05.tscn",
	"res://levels/level_06.tscn",
]
const EDITOR_SCENE := "res://ui/level_editor.tscn"
const HUB_SCENE := "res://ui/custom_levels_hub.tscn"
const Skins = preload("res://resources/character_skins.gd")
const EacCrypto = preload("res://autoloads/eos_eac_manager.gd")

signal coins_changed(new_total: int)
signal skins_changed()
signal save_tamper_detected(reason: String)

var save_path: String = "user://save_data.cfg"
var save_integrity_ok: bool = true
var last_save_tamper_reason: String = ""
var levels: Array[String] = []
var campaign_total: int = 0
var custom_meta: Dictionary = {}
var current_index: int = -1
var unlocked: int = 1
var best: Dictionary = {}

# Economy & Per-player Skins
var coins: int = 0
var claimed_first_clear: Dictionary = {}
var owned_skins: Array[String] = ["bird", "frog"]
var equipped_skin_p1: String = "bird"
var equipped_skin_p2: String = "frog"
var last_coins_earned: int = 0
var last_first_clear_bonus: bool = false

# Shadow-XOR Memory Guard (chống Cheat Engine sửa trực tiếp coins / unlocked trong RAM)
var _mem_salt_a: int = 0x5A3C19E7
var _mem_salt_b: int = 0x2F91B40D
var _coins_xor: int = 0
var _coins_chk: int = 0
var _unlocked_xor: int = 0
var _shadow_initialized: bool = false

# Playtest & Custom Editor handoff state
var is_playtest: bool = false
var playtest_data: Dictionary = {}
var playtest_source_path: String = ""
var _active_custom_data: Dictionary = {}
var _active_custom_path: String = ""
var pending_editor_data: Dictionary = {}
var pending_editor_path: String = ""


func _ready() -> void:
	_init_memory_salts()
	rescan()
	load_progress()
	_sync_memory_shadow()
	UiThemeManager.apply_saved_theme()
	Events.level_completed.connect(_on_level_completed)


func _init_memory_salts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_mem_salt_a = int(rng.randi()) & 0x7FFFFFFF
	_mem_salt_b = int(rng.randi()) & 0x7FFFFFFF
	if _mem_salt_a == 0:
		_mem_salt_a = 0x5A3C19E7
	if _mem_salt_b == 0:
		_mem_salt_b = 0x2F91B40D


func _sync_memory_shadow() -> void:
	_coins_xor = coins ^ _mem_salt_a
	_coins_chk = ((coins * 7919) ^ _mem_salt_b) & 0x7FFFFFFF
	_unlocked_xor = unlocked ^ _mem_salt_b
	_shadow_initialized = true


## Đối chiếu Shadow-XOR: phát hiện & hoàn tác ngay nếu RAM của coins/unlocked bị sửa bên ngoài (Cheat Engine).
func check_memory_integrity() -> Dictionary:
	if not _shadow_initialized:
		_sync_memory_shadow()
		return {"ok": true, "checked": true}
	var expected_coins := _coins_xor ^ _mem_salt_a
	var expected_chk := ((coins * 7919) ^ _mem_salt_b) & 0x7FFFFFFF
	if coins != expected_coins or expected_chk != _coins_chk:
		var tampered_val := coins
		coins = maxi(0, expected_coins)
		_sync_memory_shadow()
		coins_changed.emit(coins)
		return {"ok": false, "checked": true, "reason": "coins_ram_modified (%d -> reverted %d)" % [tampered_val, coins]}
	var expected_unlocked := _unlocked_xor ^ _mem_salt_b
	if unlocked != expected_unlocked:
		var tampered_u := unlocked
		unlocked = maxi(1, expected_unlocked)
		_sync_memory_shadow()
		return {"ok": false, "checked": true, "reason": "unlocked_ram_modified (%d -> reverted %d)" % [tampered_u, unlocked]}
	return {"ok": true, "checked": true}


func _exit_tree() -> void:
	if Events.level_completed.is_connected(_on_level_completed):
		Events.level_completed.disconnect(_on_level_completed)


func _on_level_completed(level_index: int, deaths: int, time_taken: float) -> void:
	if is_playtest:
		last_coins_earned = 0
		last_first_clear_bonus = false
		return
	record_result(level_index, time_taken, deaths)


func rescan() -> void:
	levels.clear()
	custom_meta.clear()
	# 1. Quét 6 màn chiến dịch gốc (hỗ trợ cả bản export .pck đổi đuôi sang .tscn.remap)
	var campaign_files: Array[String] = []
	var seen: Dictionary = {}
	var dir := DirAccess.open(LEVEL_DIR)
	if dir != null:
		dir.list_dir_begin()
		var f: String = dir.get_next()
		while f != "":
			if not dir.current_is_dir():
				var clean_f := f.trim_suffix(".remap")
				if clean_f.begins_with(LEVEL_PREFIX) and clean_f.ends_with(".tscn"):
					var full := LEVEL_DIR + "/" + clean_f
					if not seen.has(full):
						seen[full] = true
						campaign_files.append(full)
			f = dir.get_next()
		dir.list_dir_end()
	# Đảm bảo tuyệt đối 6 màn chiến dịch lõi luôn được nạp trong bản biên dịch .pck
	for core_path in CORE_CAMPAIGN_LEVELS:
		if not seen.has(core_path) and ResourceLoader.exists(core_path):
			seen[core_path] = true
			campaign_files.append(core_path)
	campaign_files.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	for path in campaign_files:
		levels.append(path)
	campaign_total = campaign_files.size()

	# 2. Quét màn custom (.gdx.json) xếp ngay SAU 6 màn khởi đầu
	for entry in CustomLevelStore.list_levels():
		var cpath := str(entry.get("path", ""))
		if cpath == "":
			continue
		var idx := levels.size()
		levels.append(cpath)
		custom_meta[idx] = {
			"id": str(entry.get("id", "")),
			"name": str(entry.get("name", cpath.get_file().trim_suffix(".gdx.json"))),
			"path": cpath,
		}


func level_count() -> int:
	return levels.size()


func campaign_count() -> int:
	return campaign_total


func is_custom_index(index: int) -> bool:
	if index < 0 or index >= levels.size():
		return false
	return levels[index].ends_with(".gdx.json")


func custom_info_at(index: int) -> Dictionary:
	return custom_meta.get(index, {}) as Dictionary


func load_level(index: int) -> bool:
	if index < 0 or index >= levels.size():
		return false
	is_playtest = false
	playtest_data = {}
	playtest_source_path = ""
	_active_custom_data = {}
	_active_custom_path = ""
	var target := levels[index]
	if target.ends_with(".gdx.json"):
		var scene := CustomLevelBuilder.build_from_file(target, index, false)
		if scene == null:
			return false
		if not _swap_current_scene(scene):
			scene.free()
			return false
		current_index = index
		return true
	var tree := get_tree()
	if tree == null:
		return false
	tree.paused = false
	if tree.change_scene_to_file(target) != OK:
		return false
	current_index = index
	return true


func play_custom_data(data: Dictionary, source_path: String = "") -> bool:
	is_playtest = false
	playtest_data = {}
	playtest_source_path = ""
	return _swap_to_custom_data(data, source_path)


func _swap_to_custom_data(data: Dictionary, source_path: String = "") -> bool:
	var idx := -1
	if source_path != "":
		idx = levels.find(source_path)
	var scene := CustomLevelBuilder.build_scene(data, idx, source_path, false)
	if scene == null:
		return false
	if not _swap_current_scene(scene):
		scene.free()
		return false
	current_index = idx
	_active_custom_data = data.duplicate(true)
	_active_custom_path = source_path
	return true


func start_playtest(data: Dictionary, source_path: String = "") -> bool:
	is_playtest = true
	_active_custom_data = {}
	_active_custom_path = ""
	playtest_data = data.duplicate(true)
	playtest_source_path = source_path
	pending_editor_data = data.duplicate(true)
	pending_editor_path = source_path
	var scene := CustomLevelBuilder.build_scene(playtest_data, -1, source_path, true)
	if scene == null:
		is_playtest = false
		playtest_data = {}
		playtest_source_path = ""
		return false
	if not _swap_current_scene(scene):
		is_playtest = false
		playtest_data = {}
		playtest_source_path = ""
		scene.free()
		return false
	current_index = -1
	return true


func return_to_editor() -> bool:
	is_playtest = false
	playtest_data = {}
	playtest_source_path = ""
	_active_custom_data = {}
	_active_custom_path = ""
	current_index = -1
	var tree := get_tree()
	if tree == null:
		return false
	tree.paused = false
	return tree.change_scene_to_file(EDITOR_SCENE) == OK


func open_editor(data: Dictionary = {}, source_path: String = "") -> bool:
	is_playtest = false
	playtest_data = {}
	playtest_source_path = ""
	_active_custom_data = {}
	_active_custom_path = ""
	current_index = -1
	pending_editor_data = data.duplicate(true)
	pending_editor_path = source_path
	var tree := get_tree()
	if tree == null:
		return false
	tree.paused = false
	return tree.change_scene_to_file(EDITOR_SCENE) == OK


func exit_to_level_select() -> void:
	is_playtest = false
	playtest_data = {}
	playtest_source_path = ""
	_active_custom_data = {}
	_active_custom_path = ""
	pending_editor_data = {}
	pending_editor_path = ""
	current_index = -1
	var tree := get_tree()
	if tree != null:
		tree.paused = false


func consume_pending_editor_state() -> Dictionary:
	var out := {
		"data": pending_editor_data.duplicate(true),
		"path": pending_editor_path,
	}
	pending_editor_data = {}
	pending_editor_path = ""
	return out


func _swap_current_scene(new_scene: Node) -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	tree.paused = false
	var old_scene := tree.current_scene
	tree.root.add_child(new_scene)
	tree.current_scene = new_scene
	if old_scene != null and is_instance_valid(old_scene):
		old_scene.queue_free()
	return true


func load_next_level() -> bool:
	if is_playtest or current_index < 0:
		return false
	return load_level(current_index + 1)


func reload_current_level() -> bool:
	if is_playtest and not playtest_data.is_empty():
		return start_playtest(playtest_data, playtest_source_path)
	if current_index < 0 and not _active_custom_data.is_empty():
		return _swap_to_custom_data(_active_custom_data, _active_custom_path)
	return load_level(current_index)


## Ghi nhận kết quả màn: màn chiến dịch mở khóa màn kế; màn custom chỉ lưu kỷ lục riêng.
func record_result(index: int, time_taken: float, death_count: int) -> void:
	if index < 0:
		return
	var eac := get_node_or_null("/root/EosEacManager")
	if eac != null and eac.has_method("validate_level_clear"):
		var check: Dictionary = eac.call("validate_level_clear", time_taken, death_count, is_custom_index(index))
		if not bool(check.get("ok", true)):
			last_coins_earned = 0
			last_first_clear_bonus = false
			return
	elif is_nan(time_taken) or is_inf(time_taken) or time_taken < 0.0 or death_count < 0:
		return
	if not is_custom_index(index):
		unlocked = mini(maxi(unlocked, index + 2), maxi(campaign_total, 1))
		_sync_memory_shadow()
	var key := str(index)
	if is_custom_index(index):
		var meta := custom_info_at(index)
		var cid := str(meta.get("id", ""))
		if cid != "":
			key = "custom_" + cid
	if not best.has(key):
		best[key] = {"time": time_taken, "deaths": death_count}
	else:
		best[key]["time"] = minf(float(best[key]["time"]), time_taken)
		best[key]["deaths"] = mini(int(best[key]["deaths"]), death_count)
	award_level_coins(index, death_count, key)
	save_progress()


func _result_key_for(index: int) -> String:
	var key := str(index)
	if is_custom_index(index):
		var meta := custom_info_at(index)
		var cid := str(meta.get("id", ""))
		if cid != "":
			key = "custom_" + cid
	return key


func award_level_coins(index: int, death_count: int, key_override: String = "") -> int:
	if index < 0:
		last_coins_earned = 0
		last_first_clear_bonus = false
		return 0
	var key := key_override if key_override != "" else _result_key_for(index)
	var is_custom := is_custom_index(index)
	var base := 20 if is_custom else 30
	var star_bonus := 20 if death_count < 3 else (10 if death_count < 6 else 0)
	var first_bonus := 0
	last_first_clear_bonus = not claimed_first_clear.has(key)
	if last_first_clear_bonus:
		claimed_first_clear[key] = true
		first_bonus = 30
	var earned := base + star_bonus + first_bonus
	coins += earned
	_sync_memory_shadow()
	last_coins_earned = earned
	coins_changed.emit(coins)
	return earned


func add_coins(amount: int) -> int:
	coins = maxi(0, coins + amount)
	_sync_memory_shadow()
	coins_changed.emit(coins)
	save_progress()
	return coins


func is_skin_owned(skin_id: String) -> bool:
	var id := skin_id.to_lower()
	return owned_skins.has(id) or id == "bird" or id == "frog"


func get_equipped_skin(player_id: int) -> String:
	var sid := equipped_skin_p2 if player_id == 2 else equipped_skin_p1
	return sid if Skins.has_skin(sid) and is_skin_owned(sid) else ("frog" if player_id == 2 else "bird")


func buy_skin(skin_id: String) -> bool:
	var id := skin_id.to_lower()
	if not Skins.has_skin(id) or is_skin_owned(id):
		return false
	var info := Skins.skin_info(id)
	var price := int(info.get("price", 0))
	if coins < price:
		return false
	coins -= price
	owned_skins.append(id)
	_sync_memory_shadow()
	save_progress()
	coins_changed.emit(coins)
	skins_changed.emit()
	return true


func equip_skin(player_id: int, skin_id: String) -> bool:
	var id := skin_id.to_lower()
	if not Skins.has_skin(id) or not is_skin_owned(id):
		return false
	if player_id == 2:
		equipped_skin_p2 = id
	else:
		equipped_skin_p1 = id
	save_progress()
	skins_changed.emit()
	return true


func best_record_for(index: int) -> Dictionary:
	if is_custom_index(index):
		var meta := custom_info_at(index)
		var cid := str(meta.get("id", ""))
		if cid != "" and best.has("custom_" + cid):
			return best["custom_" + cid] as Dictionary
	if best.has(str(index)):
		return best[str(index)] as Dictionary
	return {}


func _compute_save_hmac(cfg: ConfigFile) -> String:
	var payload := JSON.stringify({
		"unlocked": int(cfg.get_value("progress", "unlocked", 1)),
		"best": cfg.get_value("progress", "best", {}),
		"coins": int(cfg.get_value("economy", "coins", 0)),
		"claimed_first_clear": cfg.get_value("economy", "claimed_first_clear", {}),
		"owned": cfg.get_value("skins", "owned", ["bird", "frog"]),
		"p1": str(cfg.get_value("skins", "p1", "bird")),
		"p2": str(cfg.get_value("skins", "p2", "frog")),
	})
	return EacCrypto.compute_hmac_sha256(EacCrypto.derive_integrity_key("save_data"), payload.to_utf8_buffer())


func verify_save_integrity(path_override: String = "") -> Dictionary:
	var target := path_override if path_override != "" else save_path
	var cfg := ConfigFile.new()
	if cfg.load(target) != OK:
		return {"ok": true, "signed": false, "reason": "missing_file"}
	if not cfg.has_section_key("security", "hmac"):
		return {"ok": true, "signed": false, "reason": "legacy_unsigned"}
	var stored := str(cfg.get_value("security", "hmac", "")).strip_edges().to_lower()
	var expect := _compute_save_hmac(cfg)
	if stored != expect:
		return {"ok": false, "signed": true, "reason": "hmac_mismatch"}
	return {"ok": true, "signed": true, "reason": "verified"}


func save_progress() -> void:
	var cfg := ConfigFile.new()
	cfg.load(save_path)
	cfg.set_value("progress", "unlocked", unlocked)
	cfg.set_value("progress", "best", best)
	cfg.set_value("economy", "coins", coins)
	cfg.set_value("economy", "claimed_first_clear", claimed_first_clear)
	cfg.set_value("skins", "owned", owned_skins)
	cfg.set_value("skins", "p1", equipped_skin_p1)
	cfg.set_value("skins", "p2", equipped_skin_p2)
	cfg.set_value("security", "version", 1)
	cfg.set_value("security", "hmac", _compute_save_hmac(cfg))
	cfg.save(save_path)


func load_progress() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		return
	var check := verify_save_integrity(save_path)
	if not bool(check.get("ok", true)):
		save_integrity_ok = false
		last_save_tamper_reason = str(check.get("reason", "hmac_mismatch"))
		# Từ chối dữ liệu bị sửa đổi trái phép, khôi phục trạng thái an toàn
		unlocked = 1
		best = {}
		coins = 100
		claimed_first_clear = {}
		owned_skins = ["bird", "frog"]
		equipped_skin_p1 = "bird"
		equipped_skin_p2 = "frog"
		_sync_memory_shadow()
		save_tamper_detected.emit(last_save_tamper_reason)
		var eac := get_node_or_null("/root/EosEacManager")
		if eac != null and eac.has_method("report_local_tamper"):
			eac.call("report_local_tamper", EacCrypto.VIOLATION_LOCAL_SAVE_TAMPER, "Phát hiện chỉnh sửa trái phép tệp lưu save_data.cfg (" + last_save_tamper_reason + ")")
		return
	save_integrity_ok = true
	last_save_tamper_reason = ""
	unlocked = int(cfg.get_value("progress", "unlocked", 1))
	unlocked = clampi(unlocked, 1, maxi(campaign_total if campaign_total > 0 else level_count(), 1))
	best = cfg.get_value("progress", "best", {}) as Dictionary
	coins = maxi(0, int(cfg.get_value("economy", "coins", 0)))
	var cfc: Variant = cfg.get_value("economy", "claimed_first_clear", {})
	claimed_first_clear = (cfc as Dictionary).duplicate() if cfc is Dictionary else {}
	owned_skins = ["bird", "frog"]
	var saved_owned: Variant = cfg.get_value("skins", "owned", ["bird", "frog"])
	if saved_owned is Array:
		for item in (saved_owned as Array):
			var sid := str(item).to_lower()
			if Skins.has_skin(sid) and not owned_skins.has(sid):
				owned_skins.append(sid)
	var p1 := str(cfg.get_value("skins", "p1", "bird")).to_lower()
	var p2 := str(cfg.get_value("skins", "p2", "frog")).to_lower()
	equipped_skin_p1 = p1 if Skins.has_skin(p1) and is_skin_owned(p1) else "bird"
	equipped_skin_p2 = p2 if Skins.has_skin(p2) and is_skin_owned(p2) else "frog"
	_sync_memory_shadow()
