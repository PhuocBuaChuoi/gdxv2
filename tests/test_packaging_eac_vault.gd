extends "res://tests/gdx_test.gd"

## Kiểm chứng toàn diện:
##   1. Điểm vào game mặc định là MainMenu (`res://ui/main_menu.tscn`).
##   2. `AssetVault` nén ZSTD + mã hóa AES-256-CBC và giải nén theo từng tài nguyên (on-demand) + chống chỉnh sửa.
##   3. `LocalePack` & `AudioManager` nạp/giải nén theo yêu cầu mà không nạp thừa lúc mở game.
##   4. `EosEacManager` nạp thành công EOS SDK native (`EOSSDK-Win64-Shipping.dll` v1.19+) & giao diện `EOS.AntiCheatClient`.

const VaultScript = preload("res://autoloads/asset_vault.gd")
const EosConfigScript = preload("res://resources/eos_config.gd")


func test_entry_point_is_main_menu() -> void:
	var main_scene := str(ProjectSettings.get_setting("application/run/main_scene"))
	assert_eq(main_scene, "res://ui/main_menu.tscn", "diem vao game phai la MainMenu")
	assert_eq(ProjectSettings.get_setting("autoload/AssetVault"), "*res://autoloads/asset_vault.gd", "AssetVault autoload da dang ky")
	assert_eq(ProjectSettings.get_setting("autoload/EosEacManager"), "*res://autoloads/eos_eac_manager.gd", "EosEacManager autoload da dang ky")


func test_asset_vault_aes256_zstd_per_resource_and_tamper_guard() -> void:
	var tmp_vault := "user://test_unit_vault.vpak"
	var raw_text := ("GDXV2_COMPRESSIBLE_JSON_PAYLOAD_" + "NEON_COOP_1234567890_".repeat(40)).to_utf8_buffer()
	var png_bytes := FileAccess.get_file_as_bytes("res://assets/sprites/coop_box.png")
	assert_true(png_bytes.size() > 64, "doc duoc coop_box.png")

	var build_info: Dictionary = VaultScript.build_vault(tmp_vault, {
		"res://virtual/doc_a.json": raw_text,
		"res://virtual/box.png": png_bytes,
	})
	assert_true(bool(build_info.get("ok", false)), "tao vault GDXVPAK1 thanh cong")
	assert_eq(int(build_info.get("entries", 0)), 2, "vault chua dung 2 tai nguyen")
	assert_true(int(build_info.get("encrypted_payload_bytes", 999999)) < int(build_info.get("raw_bytes", 0)), "ZSTD nen nho hon kich thuoc goc")

	var v := VaultScript.new()
	assert_true(v.mount_vault(tmp_vault), "mount vault thanh cong chi doc index")
	# Khi vừa mount, chưa tài nguyên nào bị giải nén lên RAM
	assert_eq(int(v.stats()["on_demand_loads"]), 0, "khong giai nen toan bo khi vua mo game")

	# Giải nén đúng 1 tài nguyên đầu tiên theo yêu cầu
	var got_a := v.get_bytes("res://virtual/doc_a.json")
	assert_eq(got_a, raw_text, "giai ma AES-256 + giai nen ZSTD khop tuyet doi")
	assert_eq(int(v.stats()["on_demand_loads"]), 1, "chi giai nen dung 1 tai nguyen duoc goi")

	# Giải nén texture từ tài nguyên thứ hai + kiểm tra cache hit
	var tex := v.get_texture("res://virtual/box.png")
	assert_true(tex != null and tex.get_width() > 0, "tao ImageTexture tu vault thanh cong")
	assert_eq(int(v.stats()["on_demand_loads"]), 2, "tai nguyen thu 2 giai nen khi duoc goi")
	var tex_cached := v.get_texture("res://virtual/box.png")
	assert_eq(tex_cached, tex, "goi lai tra ve tu cache RAM")
	assert_eq(int(v.stats()["on_demand_loads"]), 2, "cache hit khong giai nen lai")

	# Thử lật 1 bit trong phần ciphertext của tài nguyên để kiểm chứng chống dịch ngược/chỉnh sửa
	var corrupted_bytes := FileAccess.get_file_as_bytes(tmp_vault)
	corrupted_bytes[80] = corrupted_bytes[80] ^ 0xFF
	var f := FileAccess.open(tmp_vault, FileAccess.WRITE)
	f.store_buffer(corrupted_bytes)
	f.close()

	v.clear_caches()
	var after_tamper := v.get_bytes("res://virtual/box.png") + v.get_bytes("res://virtual/doc_a.json")
	assert_true(int(v.stats()["tamper_rejections"]) >= 1, "phat hien & tu choi chunk bi chinh sua trai phep")
	assert_true(after_tamper.size() < raw_text.size() + png_bytes.size(), "khong chap nhan du lieu bi sua")

	v.unmount_vault()
	v.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_vault))


func test_eos_sdk_and_eac_integration() -> void:
	assert_true(Engine.has_singleton("IEOS"), "GDExtension IEOS (EOSSDK-Win64-Shipping.dll) da nap")
	var mgr: Node = host_root.get_node_or_null("EosEacManager")
	assert_true(mgr != null, "EosEacManager autoload ton tai")
	if mgr != null:
		var summary: Dictionary = mgr.call("status_summary")
		assert_true(bool(summary.get("sdk_available", false)), "EOS SDK san sang")
		var ver := str(summary.get("sdk_version", ""))
		assert_true(ver.begins_with("1."), "EOS SDK tra ve phien ban hop le: " + ver)

		# Kiểm chứng gọi trực tiếp EOS_Initialize & EOS_Platform_Create với bộ mã Epic Portal thật
		var init_res: Dictionary = mgr.call("initialize_eos", true)
		assert_true(bool(init_res.get("ok", false)), "EOS_Initialize thanh cong")
		assert_true(bool(init_res.get("sdk_initialized", false)), "co sdk_initialized = true")
		assert_true(bool(init_res.get("platform_created", false)), "EOS Platform tao thanh cong voi ma Epic Portal")
		assert_eq(str(init_res.get("state", "")), "PLATFORM_ACTIVE", "chuyen trang thai sang PLATFORM_ACTIVE")

		# Kiểm chứng kết nối tín hiệu vi phạm toàn vẹn Anti-Cheat trên IEOS
		var ieos: Object = Engine.get_singleton("IEOS")
		assert_true(ieos != null and ieos.has_signal(&"anticheat_client_interface_client_integrity_violated_callback"), "IEOS co signal anticheat integrity_violated")
		if ieos != null and ieos.has_signal(&"anticheat_client_interface_client_integrity_violated_callback"):
			assert_true(ieos.is_connected(&"anticheat_client_interface_client_integrity_violated_callback", Callable(mgr, "_on_client_integrity_violated")), "EosEacManager da ket noi callback vi pham toan ven")

		# Kiểm chứng gọi EOS_AntiCheatClient_BeginSession (trả Success khi qua start_protected_game.exe,
		# hoặc AntiCheatClientProtectionNotAvailable=12000 / InvalidState=38 khi s_antiCheatClientInterface null ở chế độ dev local)
		var sess_res: Dictionary = mgr.call("begin_anticheat_session", "local_test_user")
		var sess_ok := bool(sess_res.get("ok", false))
		var sess_code := int(sess_res.get("code", -1))
		assert_true(
			sess_ok or sess_code == int(EOS.Result.AntiCheatClientProtectionNotAvailable) or sess_code == int(EOS.Result.InvalidState),
			"begin_anticheat_session goi that thanh cong hoac tra ma 12000/38 an toan (got ok=%s code=%d)" % [str(sess_ok), sess_code]
		)
		var sample_pkt := PackedByteArray([1, 2, 3, 4])
		if not bool(sess_res.get("eac_active", false)):
			assert_eq(mgr.call("protect_network_packet", sample_pkt), sample_pkt, "protect_network_packet giu nguyen payload khi chua bat phien EAC")

		# Kiểm chứng phản hồi callback vi phạm toàn vẹn client (integrity_violated)
		var captured := {"count": 0, "type": -99, "msg": ""}
		var on_viol := func(vtype: int, vmsg: String) -> void:
			captured["count"] = int(captured["count"]) + 1
			captured["type"] = vtype
			captured["msg"] = vmsg
		mgr.connect("integrity_violated", on_viol)
		mgr.call("_on_client_integrity_violated", {"violation_type": 4, "violation_message": "Simulated tamper test"})
		assert_eq(int(captured["count"]), 1, "integrity_violated phat tin hieu dung 1 lan")
		assert_eq(int(captured["type"]), 4, "truyen dung violation_type")
		assert_eq(str(captured["msg"]), "Simulated tamper test", "truyen dung violation_message")
		assert_eq(str(mgr.get("state")), "INTEGRITY_VIOLATION", "chuyen trang thai sang INTEGRITY_VIOLATION")
		mgr.disconnect("integrity_violated", on_viol)

		mgr.call("shutdown_eos")
		assert_eq(str(mgr.get("state")), "UNINITIALIZED", "shutdown_eos dua trang thai ve UNINITIALIZED")

		# Kiểm chứng cơ chế fail-hard khi không mở qua start_protected_game.exe
		var prev_cfg: Dictionary = (mgr.get("config") as Dictionary).duplicate()
		var blocked_cfg := prev_cfg.duplicate()
		blocked_cfg["launched_by_eac_bootstrapper"] = false
		blocked_cfg["enforce_eac_in_shipping"] = true
		mgr.set("config", blocked_cfg)
		var gate_blocked: Dictionary = mgr.call("check_eac_launch_requirement", true, true)
		assert_true(not bool(gate_blocked.get("allowed", true)), "Fail-hard chan chay khi thieu start_protected_game.exe")
		assert_eq(str(gate_blocked.get("reason", "")), "must_launch_via_start_protected_game_exe", "Dung ly do chan EAC")
		assert_eq(str(mgr.get("state")), "EAC_REQUIRED_BLOCKED", "Trang thai chuyen sang EAC_REQUIRED_BLOCKED")
		assert_true(bool(mgr.call("enforce_fail_hard", false)), "enforce_fail_hard kich hoat dung khi bi chan")

		# Khi có cờ khởi chạy từ start_protected_game.exe -> cho phép chạy tiếp
		var allowed_cfg := prev_cfg.duplicate()
		allowed_cfg["launched_by_eac_bootstrapper"] = true
		allowed_cfg["enforce_eac_in_shipping"] = true
		mgr.set("config", allowed_cfg)
		var gate_ok: Dictionary = mgr.call("check_eac_launch_requirement", true, true)
		assert_true(bool(gate_ok.get("allowed", false)), "Cho phep chay khi khoi chay qua start_protected_game.exe")
		mgr.set("config", prev_cfg)
		mgr.call("shutdown_eos")

	var cfg: Dictionary = EosConfigScript.load_config()
	assert_true(EosConfigScript.has_portal_credentials(cfg), "EosConfig co du bo ma Epic Developer Portal that")
	assert_eq(str(cfg.get("product_name", "")), "GDXv2", "EosConfig doc dung product_name")
	assert_eq(str(cfg.get("encryption_key", "")).length(), 64, "khoa EOS 256-bit du 64 ky tu hex")


func test_ufo_pixel_art_and_app_logo_assets() -> void:
	for p in ["res://assets/sprites/player_ufo.png", "res://assets/sprites/player_ufo_p2.png"]:
		var tex := load(p) as Texture2D
		assert_true(tex != null and tex.get_width() == 64 and tex.get_height() == 44, "UFO sprite 64x44: " + p)

	var p1 := (load("res://characters/player.tscn") as PackedScene).instantiate()
	p1.set("player_id", 1)
	host_root.add_child(p1)
	p1.call("switch_form", &"UFO")
	var ufo_spr := p1.get_node_or_null("VisualRoot/FormVisuals/UfoVisual/UfoSprite") as Sprite2D
	assert_true(ufo_spr != null and ufo_spr.texture != null, "P1 co UfoSprite pixel-art")
	assert_true(p1.get_node("VisualRoot/FormVisuals/UfoVisual").visible, "UfoVisual hien thi khi o dang UFO")
	assert_true(not (p1.get_node("VisualRoot/FillPolygon") as Polygon2D).visible, "An FillPolygon thu cong khi co UfoSprite")
	p1.set("gravity_direction", -1)
	p1.call("_update_visual")
	assert_true(ufo_spr.flip_v, "UfoSprite lat nguoc khi dao trong luc")
	host_root.remove_child(p1)
	p1.free()

	var app_tex := load("res://assets/sprites/app_icon.png") as Texture2D
	assert_true(app_tex != null and app_tex.get_width() == 256 and app_tex.get_height() == 256, "app_icon.png 256x256 ton tai")
	assert_true(FileAccess.file_exists("res://assets/sprites/app_icon.ico"), "app_icon.ico da do phan giai ton tai")
	assert_eq(str(ProjectSettings.get_setting("application/config/windows_native_icon")), "res://assets/sprites/app_icon.ico", "project.godot gan windows_native_icon")

	var menu := (load("res://ui/main_menu.tscn") as PackedScene).instantiate() as Control
	var emblem := menu.get_node_or_null("AppEmblem") as TextureRect
	assert_true(emblem != null and emblem.texture != null, "MainMenu co AppEmblem hien thi logo app")
	menu.free()


func test_level_manager_campaign_levels_export_safe() -> void:
	var lm := host_root.get_node_or_null("LevelManager")
	assert_true(lm != null, "LevelManager autoload ton tai")
	if lm != null:
		lm.call("rescan")
		assert_eq(int(lm.get("campaign_total")), 6, "LevelManager tim du 6 man chien dich")
		var lvls: Array = lm.get("levels") as Array
		for i in range(6):
			var expect := "res://levels/level_%02d.tscn" % (i + 1)
			assert_eq(str(lvls[i]), expect, "Man chien dich %d khop: %s" % [i + 1, expect])
			assert_true(ResourceLoader.exists(expect), "ResourceLoader ton tai " + expect)
