class_name LocalePack
extends RefCounted

## Language Pack loader & switcher ("vi" / "en" / "ja" / "zh" / "fr") persisted in user://save_data.cfg.

const SAVE_PATH := "user://save_data.cfg"
const DEFAULT_LOCALE := "vi"
const SUPPORTED := ["vi", "en", "ja", "zh", "fr"]
const PACK_PATHS := {
	"vi": "res://resources/lang/vi.json",
	"en": "res://resources/lang/en.json",
	"ja": "res://resources/lang/ja.json",
	"zh": "res://resources/lang/zh.json",
	"fr": "res://resources/lang/fr.json",
}
const FLAG_PATHS := {
	"vi": "res://assets/sprites/ui/lang_vi.png",
	"en": "res://assets/sprites/ui/lang_en.png",
	"ja": "res://assets/sprites/ui/lang_ja.png",
	"zh": "res://assets/sprites/ui/lang_zh.png",
	"fr": "res://assets/sprites/ui/lang_fr.png",
}

static var _loaded: bool = false
static var _locale: String = DEFAULT_LOCALE
static var _cache: Dictionary = {}
static var _listeners: Array[Callable] = []


static func _vault() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		return tree.root.get_node_or_null("AssetVault")
	return null


static func _ensure_code_loaded(code: String) -> void:
	if _cache.has(code) or not SUPPORTED.has(code):
		return
	var path := str(PACK_PATHS.get(code, ""))
	if path == "":
		return
	var raw := ""
	var vault := _vault()
	if vault != null and vault.has_method("get_text"):
		raw = str(vault.call("get_text", path))
	if raw == "" and FileAccess.file_exists(path):
		raw = FileAccess.get_file_as_string(path)
	if raw != "":
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			_cache[code] = parsed


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		var saved := str(cfg.get_value("settings", "locale", DEFAULT_LOCALE))
		if SUPPORTED.has(saved):
			_locale = saved
	# Giải nén/nạp đúng gói ngôn ngữ đang dùng theo yêu cầu (lazy per-resource)
	_ensure_code_loaded(_locale)
	if _locale != DEFAULT_LOCALE:
		_ensure_code_loaded(DEFAULT_LOCALE)


static func subscribe(cb: Callable) -> void:
	if not _listeners.has(cb):
		_listeners.append(cb)


static func unsubscribe(cb: Callable) -> void:
	_listeners.erase(cb)


static func get_locale() -> String:
	_ensure_loaded()
	return _locale


static func pack_keys(code: String) -> Array:
	_ensure_loaded()
	_ensure_code_loaded(code)
	var pack := _cache.get(code, {}) as Dictionary
	return pack.keys()


static func get_flag_texture(code: String) -> Texture2D:
	var path := str(FLAG_PATHS.get(code, ""))
	if path == "":
		return null
	var vault := _vault()
	if vault != null and vault.has_method("get_texture"):
		var vtex := vault.call("get_texture", path) as Texture2D
		if vtex != null:
			return vtex
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


static func set_locale(code: String, persist: bool = true) -> void:
	_ensure_loaded()
	var target := code if SUPPORTED.has(code) else DEFAULT_LOCALE
	_ensure_code_loaded(target)
	var changed := _locale != target
	_locale = target
	if persist:
		var cfg := ConfigFile.new()
		cfg.load(SAVE_PATH)
		cfg.set_value("settings", "locale", _locale)
		cfg.save(SAVE_PATH)
	if changed:
		var alive: Array[Callable] = []
		for cb in _listeners:
			if cb.is_valid():
				alive.append(cb)
				cb.call(_locale)
		_listeners = alive


static func cycle_locale() -> String:
	var cur := get_locale()
	var idx := SUPPORTED.find(cur)
	var next_code: String = SUPPORTED[(idx + 1) % SUPPORTED.size()]
	set_locale(next_code)
	return next_code


static func tr_key(key: String, args: Array = []) -> String:
	_ensure_loaded()
	var pack := _cache.get(_locale, _cache.get(DEFAULT_LOCALE, {})) as Dictionary
	var text := str(pack.get(key, key))
	if args.is_empty():
		return text
	return text % args
