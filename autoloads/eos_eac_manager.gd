extends Node

## EosEacManager — Tích hợp Epic Online Services (EOS SDK v1.19+) & Easy Anti-Cheat (EAC)
## Bọc trực tiếp GDExtension native `IEOS` (`EOSSDK-Win64-Shipping.dll` + `libeosg`).
## Quản lý vòng đời:
##   1. Khởi tạo EOS SDK (`EOS.Platform.PlatformInterface.initialize` & `create`).
##   2. Kết nối callback phát hiện vi phạm toàn vẹn client (`anticheat_client_interface_client_integrity_violated_callback`).
##   3. Nạp catalog chữ ký toàn vẹn ngoài (`EasyAntiCheat/Certificates/base.bin`) nếu có.
##   4. Khởi chạy / kết thúc phiên bảo vệ EAC (`begin_anticheat_session` / `end_anticheat_session`) & mã hóa gói tin P2P/Server.
##   5. Kiểm tra chống can thiệp & cờ EAC Bootstrapper (`start_protected_game.exe` / `start_protected_game_guard.exe`).

signal integrity_violated(violation_type: int, violation_message: String)
signal eac_status_changed(new_state: String)

const ConfigLoader = preload("res://resources/eos_config.gd")

const STATE_UNINITIALIZED := "UNINITIALIZED"
const STATE_SDK_READY_DEV := "SDK_READY_DEV_BYPASS"
const STATE_PLATFORM_ACTIVE := "PLATFORM_ACTIVE"
const STATE_EAC_PROTECTED := "EAC_PROTECTED"
const STATE_EAC_REQUIRED_BLOCKED := "EAC_REQUIRED_BLOCKED"
const STATE_INTEGRITY_VIOLATION := "INTEGRITY_VIOLATION"

var state: String = STATE_UNINITIALIZED
var sdk_available: bool = false
var sdk_version: String = ""
var sdk_initialized: bool = false
var platform_created: bool = false
var eac_session_active: bool = false
var last_violation_message: String = ""
var last_block_reason: String = ""
var last_eac_session_code: int = -1
var config: Dictionary = {}

var _ieos: Object = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	config = ConfigLoader.load_config()
	_detect_native_sdk()
	if DisplayServer.get_name() != "headless":
		initialize_eos(false)
		if state == STATE_EAC_REQUIRED_BLOCKED:
			enforce_fail_hard.call_deferred(true)
	else:
		_set_state(STATE_SDK_READY_DEV if sdk_available else STATE_UNINITIALIZED)


func _process(_delta: float) -> void:
	# EOSGRuntime autoload đã gọi IEOS.tick() mỗi khung hình; chỉ fallback nếu chạy độc lập
	if platform_created and _ieos != null and get_node_or_null("/root/EOSGRuntime") == null:
		_ieos.call("tick")


func _exit_tree() -> void:
	shutdown_eos()


func _set_state(next_state: String) -> void:
	if state == next_state:
		return
	state = next_state
	eac_status_changed.emit(state)


func _detect_native_sdk() -> void:
	sdk_available = Engine.has_singleton("IEOS")
	if sdk_available:
		_ieos = Engine.get_singleton("IEOS")
		if _ieos != null and _ieos.has_method("version_interface_get_version"):
			sdk_version = str(_ieos.call("version_interface_get_version"))


## Khởi tạo EOS SDK & cấu hình Anti-Cheat Client.
## Đặt force_headless = true trong bài test tích hợp để kiểm chứng trực tiếp lệnh gọi vào EOSSDK-Win64-Shipping.dll.
func initialize_eos(force_headless: bool = false) -> Dictionary:
	config = ConfigLoader.load_config()
	_detect_native_sdk()
	if not sdk_available or _ieos == null:
		_set_state(STATE_UNINITIALIZED)
		return {"ok": false, "reason": "ieos_singleton_missing", "state": state}

	if DisplayServer.get_name() == "headless" and not force_headless:
		_set_state(STATE_SDK_READY_DEV)
		return {"ok": true, "sdk_version": sdk_version, "state": state, "headless_deferred": true}

	# Kiểm tra cổng bắt buộc chạy qua EAC Bootstrapper (start_protected_game.exe) trên bản Shipping
	var gate := check_eac_launch_requirement(false, false)
	if not bool(gate.get("allowed", true)):
		return {"ok": false, "reason": str(gate.get("reason", "")), "state": state}

	if not sdk_initialized:
		var init_opts := EOS.Platform.InitializeOptions.new()
		init_opts.product_name = str(config.get("product_name", "gdxv2"))
		init_opts.product_version = str(config.get("product_version", "1.0.0"))
		var init_res: int = EOS.Platform.PlatformInterface.initialize(init_opts)
		# Success = 0, AlreadyConfigured = 15
		if init_res == EOS.Result.Success or init_res == EOS.Result.AlreadyConfigured:
			sdk_initialized = true
		else:
			return {"ok": false, "reason": "eos_initialize_failed", "code": init_res, "state": state}

	_bind_anticheat_signals()

	if ConfigLoader.has_portal_credentials(config) and not platform_created:
		var create_opts := EOS.Platform.CreateOptions.new()
		create_opts.product_id = str(config["product_id"])
		create_opts.sandbox_id = str(config["sandbox_id"])
		create_opts.deployment_id = str(config["deployment_id"])
		create_opts.client_id = str(config["client_id"])
		create_opts.client_secret = str(config["client_secret"])
		create_opts.encryption_key = str(config["encryption_key"])
		create_opts.cache_directory = ProjectSettings.globalize_path("user://eosg-cache")
		DirAccess.make_dir_recursive_absolute(create_opts.cache_directory)
		if DisplayServer.get_name() == "headless" or not OS.has_feature("windows"):
			# Flag 2 = EOS_PF_DISABLE_OVERLAY cho môi trường không cửa sổ
			create_opts.flags = 2
		platform_created = EOS.Platform.PlatformInterface.create(create_opts)
		if platform_created:
			_try_load_external_integrity_catalog()
			_set_state(STATE_PLATFORM_ACTIVE)
		else:
			_set_state(STATE_SDK_READY_DEV)
	else:
		_set_state(STATE_SDK_READY_DEV)

	return {
		"ok": true,
		"sdk_version": sdk_version,
		"sdk_initialized": sdk_initialized,
		"platform_created": platform_created,
		"state": state,
	}


func _bind_anticheat_signals() -> void:
	if _ieos == null:
		return
	var sig_name := &"anticheat_client_interface_client_integrity_violated_callback"
	if _ieos.has_signal(sig_name):
		var cb := Callable(self, "_on_client_integrity_violated")
		if not _ieos.is_connected(sig_name, cb):
			_ieos.connect(sig_name, cb)


func _on_client_integrity_violated(data: Dictionary) -> void:
	var vtype := int(data.get("violation_type", -1))
	var vmsg := str(data.get("violation_message", "Anti-Cheat integrity violation detected"))
	last_violation_message = vmsg
	_set_state(STATE_INTEGRITY_VIOLATION)
	push_warning("EAC Integrity Violated [%d]: %s" % [vtype, vmsg])
	integrity_violated.emit(vtype, vmsg)


func _try_load_external_integrity_catalog() -> int:
	var exe_dir := OS.get_executable_path().get_base_dir()
	var cert_bin := exe_dir.path_join("EasyAntiCheat/Certificates/base.bin")
	if FileAccess.file_exists(cert_bin):
		var opts := EOS.AntiCheatClient.AddExternalIntegrityCatalogOptions.new()
		opts.path_to_file_bin = cert_bin
		return EOS.AntiCheatClient.AntiCheatClientInterface.add_external_integrity_catalog(opts)
	return -1


## Kiểm tra điều kiện bắt buộc khởi chạy qua start_protected_game.exe (fail-hard).
func check_eac_launch_requirement(force_shipping: bool = false, force_enforce: bool = false) -> Dictionary:
	var is_shipping := (not OS.is_debug_build()) or force_shipping
	var enforce_eac := bool(config.get("enforce_eac_in_shipping", false)) or force_enforce
	var launched_by_eac := bool(config.get("launched_by_eac_bootstrapper", false))
	if is_shipping and enforce_eac and not launched_by_eac:
		last_block_reason = "must_launch_via_start_protected_game_exe"
		_set_state(STATE_EAC_REQUIRED_BLOCKED)
		return {"allowed": false, "reason": last_block_reason, "state": state}
	last_block_reason = ""
	return {"allowed": true, "reason": "", "state": state}


## Fail-hard: hiển thị cảnh báo hệ điều hành và thoát ngay nếu thiếu start_protected_game.exe hoặc vi phạm toàn vẹn.
func enforce_fail_hard(allow_quit: bool = true) -> bool:
	if state != STATE_EAC_REQUIRED_BLOCKED and state != STATE_INTEGRITY_VIOLATION:
		return false
	if allow_quit and DisplayServer.get_name() != "headless":
		var msg := "Easy Anti-Cheat yêu cầu khởi chạy trò chơi qua start_protected_game.exe.\nTrò chơi sẽ đóng lại để bảo vệ công bằng."
		if state == STATE_INTEGRITY_VIOLATION and last_violation_message != "":
			msg = "Phát hiện vi phạm toàn vẹn Anti-Cheat:\n" + last_violation_message
		OS.alert(msg, "GDXv2 — Easy Anti-Cheat")
		var tree := get_tree()
		if tree != null:
			tree.quit(0xEAC1)
	return true


## Bắt đầu phiên bảo vệ Easy Anti-Cheat Client (ClientServer hoặc PeerToPeer).
func begin_anticheat_session(local_user_id: String, mode_override: String = "") -> Dictionary:
	if not platform_created:
		last_eac_session_code = -1
		return {"ok": false, "reason": "platform_not_created", "eac_active": false}
	var mode_str := mode_override if mode_override != "" else str(config.get("anticheat_mode", "ClientServer"))
	var opts := EOS.AntiCheatClient.BeginSessionOptions.new()
	opts.local_user_id = local_user_id
	opts.mode = EOS.AntiCheatClientMode.PeerToPeer if mode_str == "PeerToPeer" else EOS.AntiCheatClientMode.ClientServer
	var res: int = EOS.AntiCheatClient.AntiCheatClientInterface.begin_session(opts)
	last_eac_session_code = res
	if res == EOS.Result.Success:
		eac_session_active = true
		_set_state(STATE_EAC_PROTECTED)
		return {"ok": true, "code": res, "eac_active": true}
	# Khi chạy local không qua start_protected_game.exe sẽ trả về InvalidState (38) hoặc AntiCheatClientProtectionNotAvailable (12000)
	return {"ok": false, "code": res, "eac_active": false}


func end_anticheat_session() -> int:
	if not eac_session_active or not platform_created:
		return EOS.Result.Success
	var res: int = EOS.AntiCheatClient.AntiCheatClientInterface.end_session()
	eac_session_active = false
	if state == STATE_EAC_PROTECTED:
		_set_state(STATE_PLATFORM_ACTIVE)
	return res


## Bọc mã hóa gói tin mạng qua EAC AntiCheatClient.
func protect_network_packet(payload: PackedByteArray) -> PackedByteArray:
	if not eac_session_active or payload.is_empty():
		return payload
	var len_opts := EOS.AntiCheatClient.GetProtectMessageOutputLengthOptions.new()
	len_opts.data_length_bytes = payload.size()
	var len_info: Dictionary = EOS.AntiCheatClient.AntiCheatClientInterface.get_protect_message_output_length(len_opts)
	if int(len_info.get("result_code", -1)) != EOS.Result.Success:
		return payload
	var p_opts := EOS.AntiCheatClient.ProtectMessageOptions.new()
	p_opts.data = payload
	p_opts.out_buffer_size_bytes = int(len_info.get("out_buffer_size_bytes", payload.size() + 64))
	var res: Dictionary = EOS.AntiCheatClient.AntiCheatClientInterface.protect_message(p_opts)
	if int(res.get("result_code", -1)) == EOS.Result.Success:
		return res.get("out_buffer", payload) as PackedByteArray
	return payload


func status_summary() -> Dictionary:
	return {
		"sdk_available": sdk_available,
		"sdk_version": sdk_version,
		"sdk_initialized": sdk_initialized,
		"platform_created": platform_created,
		"eac_session_active": eac_session_active,
		"launched_by_eac": bool(config.get("launched_by_eac_bootstrapper", false)),
		"guard_verified": bool(config.get("guard_token_verified", false)),
		"state": state,
	}


func shutdown_eos() -> void:
	if eac_session_active:
		end_anticheat_session()
	if _ieos != null:
		var sig_name := &"anticheat_client_interface_client_integrity_violated_callback"
		var cb := Callable(self, "_on_client_integrity_violated")
		if _ieos.has_signal(sig_name) and _ieos.is_connected(sig_name, cb):
			_ieos.disconnect(sig_name, cb)
	if platform_created:
		EOS.Platform.PlatformInterface.release()
		platform_created = false
	if sdk_initialized:
		EOS.Platform.PlatformInterface.shutdown()
		sdk_initialized = false
	_set_state(STATE_UNINITIALIZED)
