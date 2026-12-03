class_name EosConfig
extends RefCounted

## Cấu hình Epic Online Services (EOS) & Easy Anti-Cheat (EAC) cho gdxv2.
## Nguồn nạp theo thứ tự ưu tiên:
##   1. Biến môi trường (EOS_PRODUCT_ID, EOS_SANDBOX_ID, EOS_DEPLOYMENT_ID, EOS_CLIENT_ID, EOS_CLIENT_SECRET, EOS_ENCRYPTION_KEY)
##   2. Tham số dòng lệnh do EAC Bootstrapper (start_protected_game.exe / start_protected_game_guard.exe) truyền vào
##   3. Tệp cấu hình ngoài <exe_dir>/eos_credentials.cfg hoặc res://resources/eos_credentials.cfg

const DEFAULT_CFG_RES := "res://resources/eos_credentials.cfg"
const DEFAULT_PRODUCT_NAME := "Wandering Duo"
const DEFAULT_PRODUCT_VERSION := "1.0.0"
## Khóa mã hóa 64 ký tự hex (32 byte) mặc định cho EOS PlayerDataStorage / TitleStorage
const DEFAULT_ENCRYPTION_KEY := "47445856324e454f4e434f4f50414553323536454f5353444b4b455932303236"


static func load_config() -> Dictionary:
	var cfg_data := {
		"product_name": DEFAULT_PRODUCT_NAME,
		"product_version": str(ProjectSettings.get_setting("application/config/version", DEFAULT_PRODUCT_VERSION)),
		"product_id": "",
		"sandbox_id": "",
		"deployment_id": "",
		"client_id": "",
		"client_secret": "",
		"encryption_key": DEFAULT_ENCRYPTION_KEY,
		"anticheat_mode": "ClientServer", # ClientServer | PeerToPeer
		"enforce_eac_in_shipping": false,
		"launched_by_eac_bootstrapper": false,
		"guard_token_verified": false,
	}

	# 1. Nạp từ file cấu hình nếu có
	var candidates: Array[String] = [DEFAULT_CFG_RES]
	var exe_dir := OS.get_executable_path().get_base_dir()
	if exe_dir != "":
		candidates.append(exe_dir.path_join("eos_credentials.cfg"))
	for path in candidates:
		if FileAccess.file_exists(path):
			var cf := ConfigFile.new()
			if cf.load(path) == OK:
				for k in ["product_name", "product_version", "product_id", "sandbox_id", "deployment_id", "client_id", "client_secret", "encryption_key", "anticheat_mode"]:
					if cf.has_section_key("eos", k):
						cfg_data[k] = str(cf.get_value("eos", k, cfg_data[k])).strip_edges()
				if cf.has_section_key("eac", "enforce_eac_in_shipping"):
					cfg_data["enforce_eac_in_shipping"] = bool(cf.get_value("eac", "enforce_eac_in_shipping", false))

	# 2. Nạp từ tham số dòng lệnh của EAC Bootstrapper / Epic Launcher / Native Guard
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

	# 3. Ghi đè bằng biến môi trường nếu có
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
