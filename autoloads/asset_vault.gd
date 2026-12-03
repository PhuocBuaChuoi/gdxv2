extends Node

## AssetVault — Hệ thống lưu trữ & giải nén theo từng tài nguyên (On-Demand Per-Resource Vault)
## Định dạng nhị phân GDXVPAK1:
##   - Mỗi tài nguyên được nén độc lập bằng ZSTD (FileAccess.COMPRESSION_ZSTD)
##     và mã hóa AES-256-CBC (AESContext) kèm chữ ký toàn vẹn Keyed-SHA256.
##   - Khi mở game, chỉ đọc & giải mã bảng mục lục (Index Table vài KB), KHÔNG giải nén toàn bộ ra ổ cứng.
##   - Khi scene/UI cần tài nguyên nào, AssetVault mới seek() tới đúng offset của tài nguyên đó,
##     kiểm tra SHA-256 chống chỉnh sửa, giải mã AES-256 và giải nén ZSTD ngay trên RAM,
##     kèm bộ nhớ đệm LRU giới hạn để giải phóng nền màn cũ và giữ nguyên FPS 120Hz.

const MAGIC := "GDXVPAK1"
const FORMAT_VERSION := 1
const HEADER_SIZE := 72
const COMP_NONE := 0
const COMP_ZSTD := 1

## Giới hạn số lượng texture nền cỡ lớn giữ đồng thời trong RAM (tránh phình VRAM khi đổi màn).
const MAX_BG_CACHE := 2
const MAX_SPRITE_CACHE := 64

var _vault_path: String = ""
var _vault_key: PackedByteArray = PackedByteArray()
var _index: Dictionary = {} # res_path -> {offset, comp_size, raw_size, comp_mode, iv_hex, tag_hex}
var _mounted: bool = false
var _extra_vaults: Array[Dictionary] = [] # [{path, key, index}]

var _sprite_cache: Dictionary = {}
var _sprite_lru: Array[String] = []
var _bg_cache: Dictionary = {}
var _bg_lru: Array[String] = []
var _text_cache: Dictionary = {}

var _stats: Dictionary = {
	"mounted": false,
	"indexed_entries": 0,
	"extra_vaults_mounted": 0,
	"extra_entries": 0,
	"on_demand_loads": 0,
	"cache_hits": 0,
	"bytes_read_encrypted": 0,
	"bytes_decompressed_ram": 0,
	"tamper_rejections": 0,
}


func _ready() -> void:
	mount_default_vault()


## Sinh khóa AES-256 (32 byte) lúc runtime bằng kết hợp mảnh XOR + SHA-256 (không lưu chuỗi khóa trần trong binary).
static func derive_default_key(custom_hex: String = "") -> PackedByteArray:
	if custom_hex.length() == 64:
		return custom_hex.hex_decode()
	var env_hex := OS.get_environment("GDXV2_VAULT_KEY_HEX").strip_edges()
	if env_hex.length() == 64:
		return env_hex.hex_decode()
	var shard_a := PackedByteArray([
		0x47, 0x44, 0x58, 0x56, 0x32, 0x5F, 0x4E, 0x45,
		0x4F, 0x4E, 0x5F, 0x56, 0x41, 0x55, 0x4C, 0x54,
		0x9A, 0xC3, 0x51, 0x7E, 0x2B, 0x84, 0xD0, 0x19,
		0x6F, 0xE2, 0x3C, 0xA5, 0x71, 0x08, 0xB6, 0x4D,
	])
	var shard_b := PackedByteArray([
		0x13, 0x7A, 0x91, 0x0C, 0xE5, 0x28, 0x63, 0xB4,
		0xDF, 0x10, 0x8E, 0x37, 0x59, 0xFA, 0x42, 0xC1,
		0x25, 0x68, 0xAD, 0xF0, 0x9E, 0x31, 0x77, 0xBC,
		0x04, 0x5B, 0x82, 0xE9, 0x1D, 0xCF, 0x60, 0x93,
	])
	var mixed := PackedByteArray()
	mixed.resize(32)
	for i in range(32):
		mixed[i] = (shard_a[i] ^ shard_b[(i * 7 + 3) % 32]) ^ ((i * 29 + 0x5A) & 0xFF)
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(mixed)
	hc.update("gdxv2::aes256::per_resource_vault::v1".to_utf8_buffer())
	return hc.finish()


static func _compute_tag(key: PackedByteArray, iv: PackedByteArray, ciphertext: PackedByteArray) -> PackedByteArray:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(key)
	hc.update(iv)
	hc.update(ciphertext)
	return hc.finish()


static func _pkcs7_pad(data: PackedByteArray) -> PackedByteArray:
	var pad_len: int = 16 - (data.size() % 16)
	if pad_len <= 0:
		pad_len = 16
	var out := data.duplicate()
	var old_sz := out.size()
	out.resize(old_sz + pad_len)
	for i in range(pad_len):
		out[old_sz + i] = pad_len
	return out


static func _pkcs7_unpad(data: PackedByteArray) -> PackedByteArray:
	if data.is_empty() or (data.size() % 16) != 0:
		return PackedByteArray()
	var pad_len: int = int(data[data.size() - 1])
	if pad_len < 1 or pad_len > 16 or pad_len > data.size():
		return PackedByteArray()
	for i in range(data.size() - pad_len, data.size()):
		if int(data[i]) != pad_len:
			return PackedByteArray()
	return data.slice(0, data.size() - pad_len)


static func _aes256_encrypt_cbc(plain: PackedByteArray, key: PackedByteArray, iv: PackedByteArray) -> PackedByteArray:
	var padded := _pkcs7_pad(plain)
	var aes := AESContext.new()
	if aes.start(AESContext.MODE_CBC_ENCRYPT, key, iv) != OK:
		return PackedByteArray()
	var enc := aes.update(padded)
	aes.finish()
	return enc


static func _aes256_decrypt_cbc(cipher: PackedByteArray, key: PackedByteArray, iv: PackedByteArray) -> PackedByteArray:
	if cipher.is_empty() or (cipher.size() % 16) != 0:
		return PackedByteArray()
	var aes := AESContext.new()
	if aes.start(AESContext.MODE_CBC_DECRYPT, key, iv) != OK:
		return PackedByteArray()
	var dec := aes.update(cipher)
	aes.finish()
	return _pkcs7_unpad(dec)


## Đóng gói danh sách tài nguyên { "res://...": PackedByteArray } thành 1 tệp .vpak nén ZSTD + mã hóa AES-256-CBC.
static func build_vault(output_path: String, raw_entries: Dictionary, key: PackedByteArray = PackedByteArray()) -> Dictionary:
	var use_key := key if key.size() == 32 else derive_default_key()
	var f := FileAccess.open(output_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "cannot_open_output"}

	var crypto := Crypto.new()
	# Ghi placeholder header 72 byte trước
	var blank_hdr := PackedByteArray()
	blank_hdr.resize(HEADER_SIZE)
	f.store_buffer(blank_hdr)

	var index_dict: Dictionary = {}
	var total_raw: int = 0
	var total_enc: int = 0
	var sorted_keys: Array = raw_entries.keys()
	sorted_keys.sort()

	for k in sorted_keys:
		var res_path := str(k)
		var raw: PackedByteArray = raw_entries[k] as PackedByteArray
		total_raw += raw.size()
		var comp_mode := COMP_NONE
		var payload := raw
		if raw.size() >= 64:
			var zstd := raw.compress(FileAccess.COMPRESSION_ZSTD)
			if not zstd.is_empty() and zstd.size() < raw.size():
				payload = zstd
				comp_mode = COMP_ZSTD
		var iv := crypto.generate_random_bytes(16)
		var enc := _aes256_encrypt_cbc(payload, use_key, iv)
		var tag := _compute_tag(use_key, iv, enc)
		var offset := f.get_position()
		f.store_buffer(enc)
		total_enc += enc.size()
		index_dict[res_path] = {
			"o": offset,
			"c": enc.size(),
			"r": raw.size(),
			"u": payload.size(),
			"m": comp_mode,
			"iv": iv.hex_encode(),
			"tag": tag.hex_encode(),
		}

	var idx_json := JSON.stringify(index_dict).to_utf8_buffer()
	var idx_zstd := idx_json.compress(FileAccess.COMPRESSION_ZSTD)
	var idx_iv := crypto.generate_random_bytes(16)
	var idx_enc := _aes256_encrypt_cbc(idx_zstd, use_key, idx_iv)
	var idx_tag := _compute_tag(use_key, idx_iv, idx_enc)
	var idx_offset := f.get_position()
	f.store_buffer(idx_enc)

	# Ghi header chính thức
	f.seek(0)
	f.store_buffer(MAGIC.to_ascii_buffer()) # 8B
	f.store_32(FORMAT_VERSION)              # 4B (12)
	f.store_32(index_dict.size())           # 4B (16)
	f.store_64(idx_offset)                  # 8B (24)
	f.store_32(idx_enc.size())              # 4B (28)
	f.store_32(idx_json.size())             # 4B (32)
	f.store_buffer(idx_iv.slice(0, 16))     # 16B (48)
	f.store_buffer(idx_tag.slice(0, 24))    # 24B truncated keyed-SHA256 (72B total header!)
	f.flush()
	var final_size := f.get_length()
	f.close()
	return {
		"ok": true,
		"entries": index_dict.size(),
		"raw_bytes": total_raw,
		"encrypted_payload_bytes": total_enc,
		"vault_file_bytes": final_size,
	}


func mount_default_vault() -> bool:
	var candidates: Array[String] = []
	var exe_dir := OS.get_executable_path().get_base_dir()
	if exe_dir != "":
		candidates.append(exe_dir.path_join("game_assets.vpak"))
	candidates.append("res://game_assets.vpak")
	var mounted_main := false
	for cand in candidates:
		if FileAccess.file_exists(cand):
			if mount_vault(cand):
				mounted_main = true
				break
	if exe_dir != "":
		var extra_cand := exe_dir.path_join("packs").path_join("extra_assets.vpak")
		if FileAccess.file_exists(extra_cand):
			mount_extra_vault(extra_cand)
	return mounted_main


func _read_vault_index(vault_path: String, use_key: PackedByteArray) -> Dictionary:
	if not FileAccess.file_exists(vault_path):
		return {}
	var f := FileAccess.open(vault_path, FileAccess.READ)
	if f == null or f.get_length() < HEADER_SIZE:
		return {}
	var magic := f.get_buffer(8).get_string_from_ascii()
	var ver := f.get_32()
	var _entry_cnt := f.get_32()
	var idx_offset := f.get_64()
	var idx_enc_size := f.get_32()
	var idx_raw_size := f.get_32()
	var idx_iv := f.get_buffer(16)
	var idx_tag24 := f.get_buffer(24)
	if magic != MAGIC or ver != FORMAT_VERSION:
		f.close()
		return {}
	if idx_offset < HEADER_SIZE or idx_offset + idx_enc_size > f.get_length():
		f.close()
		return {}
	f.seek(idx_offset)
	var idx_enc := f.get_buffer(idx_enc_size)
	f.close()

	var expect_tag := _compute_tag(use_key, idx_iv, idx_enc).slice(0, 24)
	if expect_tag != idx_tag24:
		_stats["tamper_rejections"] = int(_stats["tamper_rejections"]) + 1
		push_warning("AssetVault: Index integrity check failed for " + vault_path)
		return {}

	var idx_zstd := _aes256_decrypt_cbc(idx_enc, use_key, idx_iv)
	if idx_zstd.is_empty():
		return {}
	var idx_json_bytes := idx_zstd.decompress(idx_raw_size, FileAccess.COMPRESSION_ZSTD)
	if idx_json_bytes.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(idx_json_bytes.get_string_from_utf8())
	if not (parsed is Dictionary):
		return {}
	return parsed as Dictionary


func mount_vault(vault_path: String, key: PackedByteArray = PackedByteArray()) -> bool:
	unmount_vault()
	var use_key := key if key.size() == 32 else derive_default_key()
	var parsed := _read_vault_index(vault_path, use_key)
	if parsed.is_empty():
		return false

	_vault_path = vault_path
	_vault_key = use_key
	_index = parsed
	_mounted = true
	_stats["mounted"] = true
	_stats["indexed_entries"] = _index.size()
	return true


## Mount thêm gói tài nguyên mở rộng (ví dụ packs/extra_assets.vpak từ cài đặt Custom).
func mount_extra_vault(vault_path: String, key: PackedByteArray = PackedByteArray()) -> bool:
	var use_key := key if key.size() == 32 else derive_default_key()
	var parsed := _read_vault_index(vault_path, use_key)
	if parsed.is_empty():
		return false
	for existing in _extra_vaults:
		if str(existing.get("path", "")) == vault_path:
			existing["key"] = use_key
			existing["index"] = parsed
			_refresh_extra_stats()
			return true
	_extra_vaults.append({
		"path": vault_path,
		"key": use_key,
		"index": parsed,
	})
	_refresh_extra_stats()
	return true


func _refresh_extra_stats() -> void:
	var total_extra := 0
	for ev in _extra_vaults:
		var idx: Dictionary = ev.get("index", {}) as Dictionary
		total_extra += idx.size()
	_stats["extra_vaults_mounted"] = _extra_vaults.size()
	_stats["extra_entries"] = total_extra


func unmount_vault() -> void:
	_vault_path = ""
	_vault_key = PackedByteArray()
	_index.clear()
	_extra_vaults.clear()
	_mounted = false
	clear_caches()
	_stats["mounted"] = false
	_stats["indexed_entries"] = 0
	_stats["extra_vaults_mounted"] = 0
	_stats["extra_entries"] = 0


func is_mounted() -> bool:
	return _mounted


func has_extra_vault() -> bool:
	return not _extra_vaults.is_empty()


func has_entry(res_path: String) -> bool:
	if _mounted and _index.has(res_path):
		return true
	for ev in _extra_vaults:
		var idx: Dictionary = ev.get("index", {}) as Dictionary
		if idx.has(res_path):
			return true
	return false


func stats() -> Dictionary:
	var out := _stats.duplicate()
	out["sprite_cache_count"] = _sprite_cache.size()
	out["bg_cache_count"] = _bg_cache.size()
	out["text_cache_count"] = _text_cache.size()
	return out


func clear_caches() -> void:
	_sprite_cache.clear()
	_sprite_lru.clear()
	_bg_cache.clear()
	_bg_lru.clear()
	_text_cache.clear()


## Giải phóng bộ nhớ RAM các texture gameplay khi thoát màn (chỉ giải nén lại khi vào game).
func evict_gameplay_caches() -> void:
	_bg_cache.clear()
	_bg_lru.clear()
	_sprite_cache.clear()
	_sprite_lru.clear()


func _read_entry_from_vault(vault_path: String, vault_key: PackedByteArray, meta: Dictionary, res_path: String) -> PackedByteArray:
	var f := FileAccess.open(vault_path, FileAccess.READ)
	if f == null:
		return PackedByteArray()
	var offset := int(meta.get("o", 0))
	var enc_sz := int(meta.get("c", 0))
	var raw_sz := int(meta.get("r", 0))
	var comp_mode := int(meta.get("m", COMP_NONE))
	var iv := str(meta.get("iv", "")).hex_decode()
	var tag_expect := str(meta.get("tag", "")).hex_decode()
	if offset < HEADER_SIZE or offset + enc_sz > f.get_length():
		f.close()
		return PackedByteArray()
	f.seek(offset)
	var enc := f.get_buffer(enc_sz)
	f.close()
	var actual_tag := _compute_tag(vault_key, iv, enc)
	if actual_tag != tag_expect:
		_stats["tamper_rejections"] = int(_stats["tamper_rejections"]) + 1
		push_warning("AssetVault: Tampered chunk rejected: " + res_path)
		return PackedByteArray()
	var payload := _aes256_decrypt_cbc(enc, vault_key, iv)
	if payload.is_empty() and raw_sz > 0:
		return PackedByteArray()
	var raw: PackedByteArray = payload
	if comp_mode == COMP_ZSTD and raw_sz > 0:
		raw = payload.decompress(raw_sz, FileAccess.COMPRESSION_ZSTD)
	if raw.size() == raw_sz:
		_stats["on_demand_loads"] = int(_stats["on_demand_loads"]) + 1
		_stats["bytes_read_encrypted"] = int(_stats["bytes_read_encrypted"]) + enc_sz
		_stats["bytes_decompressed_ram"] = int(_stats["bytes_decompressed_ram"]) + raw.size()
		return raw
	return PackedByteArray()


## Giải mã AES-256 + giải nén ZSTD đúng 1 tài nguyên theo yêu cầu (không chạm các tài nguyên khác).
func get_bytes(res_path: String) -> PackedByteArray:
	if _mounted and _index.has(res_path):
		var main_raw := _read_entry_from_vault(_vault_path, _vault_key, _index[res_path] as Dictionary, res_path)
		if not main_raw.is_empty():
			return main_raw
		# Nếu chunk có trong vault chính nhưng bị tamper/hỏng, không fallback ra đĩa
		return PackedByteArray()
	for ev in _extra_vaults:
		var idx: Dictionary = ev.get("index", {}) as Dictionary
		if idx.has(res_path):
			var ev_raw := _read_entry_from_vault(str(ev.get("path", "")), ev.get("key", PackedByteArray()) as PackedByteArray, idx[res_path] as Dictionary, res_path)
			if not ev_raw.is_empty():
				return ev_raw
			return PackedByteArray()
	if FileAccess.file_exists(res_path):
		return FileAccess.get_file_as_bytes(res_path)
	return PackedByteArray()


func get_text(res_path: String, cache_result: bool = true) -> String:
	if cache_result and _text_cache.has(res_path):
		_stats["cache_hits"] = int(_stats["cache_hits"]) + 1
		return str(_text_cache[res_path])
	var raw := get_bytes(res_path)
	if raw.is_empty():
		return ""
	var txt := raw.get_string_from_utf8()
	if cache_result:
		_text_cache[res_path] = txt
	return txt


func _is_bg_path(res_path: String) -> bool:
	var bn := res_path.get_file().to_lower()
	return bn.begins_with("bg_") or bn.begins_with("ai_bg_")


func get_texture(res_path: String) -> Texture2D:
	var is_bg := _is_bg_path(res_path)
	if is_bg and _bg_cache.has(res_path):
		_stats["cache_hits"] = int(_stats["cache_hits"]) + 1
		_bg_lru.erase(res_path)
		_bg_lru.append(res_path)
		return _bg_cache[res_path] as Texture2D
	if not is_bg and _sprite_cache.has(res_path):
		_stats["cache_hits"] = int(_stats["cache_hits"]) + 1
		_sprite_lru.erase(res_path)
		_sprite_lru.append(res_path)
		return _sprite_cache[res_path] as Texture2D

	var tex: Texture2D = null
	if has_entry(res_path):
		var img_bytes := get_bytes(res_path)
		if not img_bytes.is_empty():
			var img := Image.new()
			var load_err := ERR_INVALID_DATA
			# Nhận diện tự động WebP (RIFF....WEBP) để nén mạnh hơn ~65% hoặc PNG nguyên gốc
			if img_bytes.size() >= 12 and img_bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and img_bytes.slice(8, 12).get_string_from_ascii() == "WEBP":
				load_err = img.load_webp_from_buffer(img_bytes)
			else:
				load_err = img.load_png_from_buffer(img_bytes)
			if load_err == OK and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	if tex == null and ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D

	if tex != null:
		if is_bg:
			_bg_cache[res_path] = tex
			_bg_lru.append(res_path)
			while _bg_lru.size() > MAX_BG_CACHE:
				var oldest := _bg_lru.pop_front() as String
				_bg_cache.erase(oldest)
		else:
			_sprite_cache[res_path] = tex
			_sprite_lru.append(res_path)
			while _sprite_lru.size() > MAX_SPRITE_CACHE:
				var oldest_sp := _sprite_lru.pop_front() as String
				_sprite_cache.erase(oldest_sp)
	return tex
