class_name EosConfig
extends RefCounted

## Cấu hình Epic Online Services (EOS) & Easy Anti-Cheat (EAC) cho Wandering Duo.
## Nguồn nạp bảo mật (KHÔNG lưu plaintext eos_credentials.cfg trong bản phát hành):
##   1. Giải mã trực tiếp trên RAM từ AssetVault AES-256-CBC (`res://resources/eos_credentials.cfg` trong game_assets.vpak)
##   2. Fallback tệp nguồn cục bộ `res://resources/eos_credentials.cfg` khi chạy dev/editor
##   3. Tham số dòng lệnh EAC Bootstrapper (`start_protected_game.exe`)
##   4. Ghi đè qua biến môi trường (`EOS_PRODUCT_ID`, `EOS_CLIENT_SECRET`, ...)

const VaultScript = preload("res://autoloads/asset_vault.gd")
const DEFAULT_CFG_RES := "res://resources/eos_credentials.cfg"
const DEFAULT_PRODUCT_NAME := "Wandering Duo"
const DEFAULT_PRODUCT_VERSION := "1.0.0"


static func _derive_fallback_encryption_key() -> String:
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(VaultScript.derive_default_key())
	hc.update("wandering_duo::eos::storage_key::v1".to_utf8_buffer())
	return hc.finish().hex_encode()


static func _apply_config_file(cf: ConfigFile, cfg_data: Dictionary) -> void:
	for k in ["product_name", "product_version", "product_id", "sandbox_id", "deployment_id", "client_id", "client_secret", "encryption_key", "anticheat_mode"]:
		if cf.has_section_key("eos", k):
			cfg_data[k] = str(cf.get_value("eos", k, cfg_data[k])).strip_edges()
	if cf.has_section_key("eac", "enforce_eac_in_shipping"):
		cfg_data["enforce_eac_in_shipping"] = bool(cf.get_value("eac", "enforce_eac_in_shipping", false))


static func _load_from_vault(vault_override: Node = null) -> String:
	var av: Node = vault_override
	if av == null:
		var loop := Engine.get_main_loop()
		if loop is SceneTree:
			av = (loop as SceneTree).root.get_node_or_null("AssetVault")
	if av != null and av.has_method("is_mounted") and bool(av.call("is_mounted")):
		if av.has_method("has_entry") and bool(av.call("has_entry", DEFAULT_CFG_RES)):
			# cache_result=false để không giữ bản rõ credentials trong _text_cache RAM
			return str(av.call("get_text", DEFAULT_CFG_RES, false))
	return ""


static func load_config(vault_override: Node = null) -> Dictionary:
	var cfg_data := {
		"product_name": DEFAULT_PRODUCT_NAME,
		"product_version": str(ProjectSettings.get_setting("application/config/version", DEFAULT_PRODUCT_VERSION)),
		"product_id": "",
		"sandbox_id": "",
		"deployment_id": "",
		"client_id": "",
		"client_secret": "",
		"encryption_key": _derive_fallback_encryption_key(),
		"anticheat_mode": "ClientServer", # ClientServer | PeerToPeer
		"enforce_eac_in_shipping": false,
		"launched_by_eac_bootstrapper": false,
		"guard_token_verified": false,
		"credentials_source": "none",
	}

	# 1. Ưu tiên giải mã trực tiếp từ AssetVault AES-256-CBC trên RAM (bản phát hành)
	var vault_txt := _load_from_vault(vault_override)
	if vault_txt != "":
		var vcf := ConfigFile.new()
		if vcf.parse(vault_txt) == OK:
			_apply_config_file(vcf, cfg_data)
			cfg_data["credentials_source"] = "encrypted_vault"

	# 2. Fallback chỉ dùng trong môi trường phát triển (khi chạy trực tiếp từ mã nguồn chưa đóng gói)
	if str(cfg_data["credentials_source"]) == "none" and FileAccess.file_exists(DEFAULT_CFG_RES):
		var cf := ConfigFile.new()
		if cf.load(DEFAULT_CFG_RES) == OK:
			_apply_config_file(cf, cfg_data)
			cfg_data["credentials_source"] = "dev_local_file"

	# 3. Nạp từ tham số dòng lệnh của EAC Bootstrapper / Epic Launcher
	var all_args := OS.get_cmdline_args()
	all_args.append_array(OS.get_cmdline_user_args())
	for raw_arg in all_args:
		var arg := str(raw_arg)
		if arg.begins_with("-epicapp="):
			var v := arg.substr(9).strip_edges()
			if v != "" and str(cfg_data["product_id"]) == "":
				cfg_data["product_id"] = v
			cfg_data["launched_by_eac_bootstrapper"] = true
		elif arg.begins_with("-epicsandboxid="):
			cfg_data["sandbox_id"] = arg.substr(15).strip_edges()
			cfg_data["launched_by_eac_bootstrapper"] = true
		elif arg.begins_with("-epicdeploymentid="):
			cfg_data["deployment_id"] = arg.substr(18).strip_edges()
			cfg_data["launched_by_eac_bootstrapper"] = true
		elif arg.begins_with("-eac_launcher") or arg == "--eac-bootstrapped":
			cfg_data["launched_by_eac_bootstrapper"] = true
		elif arg == "--eac-guard-verified":
			cfg_data["guard_token_verified"] = true
		elif arg == "--enforce-eac":
			cfg_data["enforce_eac_in_shipping"] = true

	# 4. Ghi đè bằng biến môi trường nếu có
	var env_map := {
		"EOS_PRODUCT_ID": "product_id",
		"EOS_SANDBOX_ID": "sandbox_id",
		"EOS_DEPLOYMENT_ID": "deployment_id",
		"EOS_CLIENT_ID": "client_id",
		"EOS_CLIENT_SECRET": "client_secret",
		"EOS_ENCRYPTION_KEY": "encryption_key",
	}
	for env_k in env_map.keys():
		var ev := OS.get_environment(env_k).strip_edges()
		if ev != "":
			cfg_data[env_map[env_k]] = ev

	if OS.get_environment("EAC_FORCE_PROTECTED") == "1" or OS.get_environment("EOS_ANTICHEAT_BOOTSTRAPPER") == "1":
		cfg_data["launched_by_eac_bootstrapper"] = true
	if OS.get_environment("EOS_ENFORCE_EAC") == "1":
		cfg_data["enforce_eac_in_shipping"] = true

	return cfg_data


static func has_portal_credentials(cfg_data: Dictionary) -> bool:
	for req in ["product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"]:
		var v := str(cfg_data.get(req, "")).strip_edges()
		if v == "" or v.begins_with("YOUR_"):
			return false
	return true
