extends Node

## EosEacManager — Tích hợp Epic Online Services (EOS SDK v1.20.1.2+) & Easy Anti-Cheat (EAC) + Local Anti-Tamper
## Bọc trực tiếp GDExtension native `IEOS` (`EOSSDK-Win64-Shipping.dll` + `libeosg`).
## Quản lý vòng đời hai lớp (Kernel EAC + Local Anti-Tamper):
##   1. Khởi tạo EOS SDK (`EOS.Platform.PlatformInterface.initialize` & `create`).
##   2. Tự động đăng nhập EOS Connect (`DeviceID`) -> lấy `ProductUserId` -> gọi `begin_anticheat_session()`.
##   3. Kết nối callback phát hiện vi phạm toàn vẹn client (`anticheat_client_interface_client_integrity_violated_callback`).
##   4. Nạp catalog chữ ký toàn vẹn EAC (`EasyAntiCheat/Certificates/base.bin`) + xác thực SHA-256/HMAC manifest (`integrity.sig`).
##   5. Kiểm tra chống can thiệp cục bộ: HMAC file save, đồng hồ speedhack, và fail-hard khi mở bỏ qua `start_protected_game.exe`.

signal integrity_violated(violation_type: int, violation_message: String)
signal eac_status_changed(new_state: String)

const ConfigLoader = preload("res://resources/eos_config.gd")

const STATE_UNINITIALIZED := "UNINITIALIZED"
const STATE_SDK_READY_DEV := "SDK_READY_DEV_BYPASS"
const STATE_PLATFORM_ACTIVE := "PLATFORM_ACTIVE"
const STATE_EAC_PROTECTED := "EAC_PROTECTED"
const STATE_EAC_REQUIRED_BLOCKED := "EAC_REQUIRED_BLOCKED"
const STATE_INTEGRITY_VIOLATION := "INTEGRITY_VIOLATION"

const VIOLATION_LOCAL_MANIFEST := 9001
const VIOLATION_LOCAL_SAVE_TAMPER := 9002
const VIOLATION_LOCAL_SPEEDHACK := 9003
const VIOLATION_LOCAL_TELEPORT := 9004

var state: String = STATE_UNINITIALIZED
var sdk_available: bool = false
var sdk_version: String = ""
var sdk_initialized: bool = false
var platform_created: bool = false
var eac_session_active: bool = false
var local_product_user_id: String = ""
var manifest_verified: bool = false
var manifest_checked: bool = false
var local_tamper_count: int = 0
var last_violation_message: String = ""
var last_block_reason: String = ""
var last_eac_session_code: int = -1
var config: Dictionary = {}

var _ieos: Object = null
var _clock_wall_ms: int = 0
var _clock_engine_accum: float = 0.0
var _speedhack_strikes: int = 0
var _connect_in_progress: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	config = ConfigLoader.load_config()
	_detect_native_sdk()
	_clock_wall_ms = Time.get_ticks_msec()
	if DisplayServer.get_name() != "headless":
		verify_release_manifest()
		if state == STATE_INTEGRITY_VIOLATION:
			enforce_fail_hard.call_deferred(true)
			return
		initialize_eos(false)
		if state == STATE_EAC_REQUIRED_BLOCKED:
			enforce_fail_hard.call_deferred(true)
		elif platform_created and not OS.has_feature("editor"):
			connect_and_start_eac.call_deferred()
	else:
		_set_state(STATE_SDK_READY_DEV if sdk_available else STATE_UNINITIALIZED)


func _process(delta: float) -> void:
	# EOSGRuntime autoload đã gọi IEOS.tick() mỗi khung hình; chỉ fallback nếu chạy độc lập
	if platform_created and _ieos != null and get_node_or_null("/root/EOSGRuntime") == null:
		_ieos.call("tick")
	if DisplayServer.get_name() != "headless" and not Engine.is_editor_hint():
		_monitor_speedhack(delta)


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
		var msg := "Easy Anti-Cheat yêu cầu khởi chạy Wandering Duo qua start_protected_game.exe.\nTrò chơi sẽ đóng lại để bảo vệ công bằng."
		if state == STATE_INTEGRITY_VIOLATION and last_violation_message != "":
			msg = "Phát hiện vi phạm toàn vẹn Anti-Cheat:\n" + last_violation_message
		OS.alert(msg, "Wandering Duo — Easy Anti-Cheat")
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


## Sinh khóa HMAC-SHA256 nội bộ cho integrity.sig & save_data.cfg (khớp với tools/packaging/sign_release.py).
static func derive_integrity_key(domain: String = "release_manifest") -> PackedByteArray:
	var shard_a := PackedByteArray([
		0x57, 0x41, 0x4E, 0x44, 0x45, 0x52, 0x49, 0x4E,
		0x47, 0x5F, 0x44, 0x55, 0x4F, 0x5F, 0x41, 0x43,
		0xA7, 0x3D, 0x91, 0x5C, 0xE2, 0x0B, 0x68, 0xF4,
		0x19, 0x8E, 0x4A, 0xD3, 0x76, 0xC0, 0x2F, 0xB5,
	])
	var mixed := PackedByteArray()
	mixed.resize(32)
	for i in range(32):
		mixed[i] = shard_a[i] ^ ((i * 37 + 0x6D) & 0xFF)
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(mixed)
	hc.update(("wandering_duo::hmac::v1::" + domain).to_utf8_buffer())
	return hc.finish()


## RFC 2104 HMAC-SHA256 thuần GDScript (dùng cho save_data.cfg & integrity.sig).
static func compute_hmac_sha256(key: PackedByteArray, message: PackedByteArray) -> String:
	var k := key
	if k.size() > 64:
		var kh := HashingContext.new()
		kh.start(HashingContext.HASH_SHA256)
		kh.update(k)
		k = kh.finish()
	var block := PackedByteArray()
	block.resize(64)
	for i in range(64):
		block[i] = k[i] if i < k.size() else 0
	var ipad := PackedByteArray()
	var opad := PackedByteArray()
	ipad.resize(64)
	opad.resize(64)
	for i in range(64):
		ipad[i] = block[i] ^ 0x36
		opad[i] = block[i] ^ 0x5C
	var inner := HashingContext.new()
	inner.start(HashingContext.HASH_SHA256)
	inner.update(ipad)
	inner.update(message)
	var inner_hash := inner.finish()
	var outer := HashingContext.new()
	outer.start(HashingContext.HASH_SHA256)
	outer.update(opad)
	outer.update(inner_hash)
	return outer.finish().hex_encode()


static func sha256_file_hex(abs_path: String) -> String:
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return ""
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	while not f.eof_reached():
		var chunk := f.get_buffer(262144)
		if chunk.is_empty():
			break
		hc.update(chunk)
	f.close()
	return hc.finish().hex_encode()


## Xác thực chữ ký toàn vẹn integrity.sig của bản phát hành (phát hiện sửa .pck / .vpak / .dll).
func verify_release_manifest(base_dir_override: String = "") -> Dictionary:
	var base_dir := base_dir_override if base_dir_override != "" else OS.get_executable_path().get_base_dir()
	var sig_path := base_dir.path_join("integrity.sig")
	manifest_checked = true
	if not FileAccess.file_exists(sig_path):
		manifest_verified = false
		return {"ok": true, "present": false, "reason": "no_manifest_in_dev"}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(sig_path))
	if not (parsed is Dictionary):
		report_local_tamper(VIOLATION_LOCAL_MANIFEST, "integrity.sig bị hỏng định dạng")
		return {"ok": false, "present": true, "reason": "malformed_manifest"}
	var doc := parsed as Dictionary
	var files_dict: Variant = doc.get("files", {})
	var sig_hex := str(doc.get("hmac_sha256", "")).strip_edges().to_lower()
	if not (files_dict is Dictionary) or sig_hex.length() != 64:
		report_local_tamper(VIOLATION_LOCAL_MANIFEST, "integrity.sig thiếu chữ ký HMAC")
		return {"ok": false, "present": true, "reason": "missing_hmac"}

	var files_map := files_dict as Dictionary
	var sorted_names: Array = files_map.keys()
	sorted_names.sort()
	var canonical_lines: PackedStringArray = []
	for fn in sorted_names:
		canonical_lines.append("%s=%s" % [str(fn), str(files_map[fn]).to_lower()])
	var canonical := "\n".join(canonical_lines)
	var expected_hmac := compute_hmac_sha256(derive_integrity_key("release_manifest"), canonical.to_utf8_buffer())
	if expected_hmac != sig_hex:
		report_local_tamper(VIOLATION_LOCAL_MANIFEST, "Chữ ký HMAC của integrity.sig không hợp lệ (đã bị sửa đổi)")
		return {"ok": false, "present": true, "reason": "hmac_mismatch"}

	for fn in sorted_names:
		var rel := str(fn)
		var expected_sha := str(files_map[fn]).to_lower()
		var abs_f := base_dir.path_join(rel)
		if not FileAccess.file_exists(abs_f):
			report_local_tamper(VIOLATION_LOCAL_MANIFEST, "Thiếu tệp bảo vệ: " + rel)
			return {"ok": false, "present": true, "reason": "missing_file", "file": rel}
		var actual_sha := sha256_file_hex(abs_f)
		if actual_sha != expected_sha:
			report_local_tamper(VIOLATION_LOCAL_MANIFEST, "Tệp bị chỉnh sửa trái phép: " + rel)
			return {"ok": false, "present": true, "reason": "hash_mismatch", "file": rel}

	manifest_verified = true
	return {"ok": true, "present": true, "checked_files": sorted_names.size()}


## Đăng nhập EOS Connect DeviceID tự động để mở phiên Easy Anti-Cheat Client thật.
func connect_and_start_eac() -> void:
	if not platform_created or _connect_in_progress or eac_session_active:
		return
	if _ieos == null or not _ieos.has_method("connect_interface_login"):
		return
	_connect_in_progress = true
	if not _ieos.is_connected(&"connect_interface_create_device_id_callback", Callable(self, "_on_device_id_created")):
		if _ieos.has_signal(&"connect_interface_create_device_id_callback"):
			_ieos.connect(&"connect_interface_create_device_id_callback", Callable(self, "_on_device_id_created"))
	if not _ieos.is_connected(&"connect_interface_login_callback", Callable(self, "_on_connect_login")):
		if _ieos.has_signal(&"connect_interface_login_callback"):
			_ieos.connect(&"connect_interface_login_callback", Callable(self, "_on_connect_login"))
	var dev_opts := EOS.Connect.CreateDeviceIdOptions.new()
	dev_opts.device_model = "WanderingDuo-Win64"
	EOS.Connect.ConnectInterface.create_device_id(dev_opts)


func _on_device_id_created(_data: Dictionary) -> void:
	if not platform_created:
		_connect_in_progress = false
		return
	var creds := EOS.Connect.Credentials.new()
	creds.type = EOS.ExternalCredentialType.DeviceidAccessToken
	var login_opts := EOS.Connect.LoginOptions.new()
	login_opts.credentials = creds
	login_opts.user_login_info = EOS.Connect.UserLoginInfo.new()
	login_opts.user_login_info.display_name = "WanderingDuoPlayer"
	EOS.Connect.ConnectInterface.login(login_opts)


func _on_connect_login(data: Dictionary) -> void:
	_connect_in_progress = false
	var code := int(data.get("result_code", -1))
	var puid := str(data.get("local_user_id", ""))
	if code == EOS.Result.Success and puid != "":
		local_product_user_id = puid
		begin_anticheat_session(puid)


## Kiểm tra tính hợp lệ vật lý khi hoàn thành màn (chặn gian lận thời gian âm / NaN / siêu tốc phi lý).
func validate_level_clear(time_taken: float, death_count: int, is_custom: bool = false) -> Dictionary:
	if is_nan(time_taken) or is_inf(time_taken) or time_taken < 0.0 or death_count < 0:
		report_local_tamper(VIOLATION_LOCAL_SPEEDHACK, "Thông số hoàn thành màn bất thường (time=%s, deaths=%d)" % [str(time_taken), death_count])
		return {"ok": false, "reason": "invalid_metrics"}
	if not is_custom and DisplayServer.get_name() != "headless" and time_taken < 0.35:
		report_local_tamper(VIOLATION_LOCAL_SPEEDHACK, "Thời gian hoàn thành chiến dịch bất khả thi (%.3fs)" % time_taken)
		return {"ok": false, "reason": "impossible_clear_time"}
	return {"ok": true, "reason": ""}


func report_local_tamper(vtype: int, message: String, escalate_fail_hard: bool = false) -> void:
	local_tamper_count += 1
	last_violation_message = message
	push_warning("Anti-Cheat Local Guard [%d]: %s" % [vtype, message])
	if escalate_fail_hard or vtype == VIOLATION_LOCAL_MANIFEST:
		_set_state(STATE_INTEGRITY_VIOLATION)
	integrity_violated.emit(vtype, message)


func _monitor_speedhack(delta: float) -> void:
	_clock_engine_accum += clampf(delta, 0.0, 0.25)
	var now_ms := Time.get_ticks_msec()
	var wall_sec := float(now_ms - _clock_wall_ms) / 1000.0
	if wall_sec >= 4.0:
		var ratio := _clock_engine_accum / maxf(0.5, wall_sec)
		if ratio > 2.35:
			_speedhack_strikes += 1
			if _speedhack_strikes >= 2:
				report_local_tamper(VIOLATION_LOCAL_SPEEDHACK, "Phát hiện tăng tốc đồng hồ (speedhack %.2fx)" % ratio)
		else:
			_speedhack_strikes = maxi(0, _speedhack_strikes - 1)
		_clock_wall_ms = now_ms
		_clock_engine_accum = 0.0


func status_summary() -> Dictionary:
	return {
		"sdk_available": sdk_available,
		"sdk_version": sdk_version,
		"sdk_initialized": sdk_initialized,
		"platform_created": platform_created,
		"eac_session_active": eac_session_active,
		"local_product_user_id": local_product_user_id,
		"manifest_verified": manifest_verified,
		"local_tamper_count": local_tamper_count,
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
