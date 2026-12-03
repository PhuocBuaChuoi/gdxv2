extends "res://tests/gdx_test.gd"

const EacScript = preload("res://autoloads/eos_eac_manager.gd")
const GuardScript = preload("res://autoloads/anti_cheat_guard.gd")
const MgrScript = preload("res://autoloads/level_manager.gd")
const VaultScript = preload("res://autoloads/asset_vault.gd")
const GdBlockScene = preload("res://components/gd_deco_block.tscn")
const ColorTriggerScene = preload("res://components/color_trigger.tscn")
const PlayerScene = preload("res://characters/player.tscn")


func test_rebrand_and_assets() -> void:
	assert_eq(str(ProjectSettings.get_setting("application/config/name", "")), "Wandering Duo", "project name rebranded to Wandering Duo")
	for p in [
		"res://assets/sprites/app_icon.png",
		"res://assets/sprites/ui_logo_wandering_duo.png",
		"res://assets/sprites/player_ship.png",
		"res://assets/sprites/player_ship_p2.png",
		"res://assets/sprites/player_ship_alt.png",
		"res://assets/sprites/player_ship_p2_alt.png",
		"res://assets/sprites/player_ufo.png",
		"res://assets/sprites/player_ufo_p2.png",
		"res://assets/sprites/player_ufo_alt.png",
		"res://assets/sprites/player_ufo_p2_alt.png",
		"res://assets/sprites/gd_deco_grid.png",
		"res://assets/sprites/gd_deco_chevron.png",
		"res://assets/sprites/gd_deco_diamond.png",
		"res://assets/sprites/gd_deco_pillar.png",
		"res://assets/sprites/gd_deco_frame.png",
		"res://assets/sprites/gd_deco_gear.png",
		"res://assets/sprites/color_trigger_icon.png",
	]:
		assert_true(ResourceLoader.exists(p), "asset exists: " + p)

	var p1 := PlayerScene.instantiate() as GdxPlayer
	p1.player_id = 1
	host_root.add_child(p1)
	p1.set_skin("bird")
	var default_ship_tex: Texture2D = p1._ship_sprite.texture
	p1.set_skin("astro_bot")
	var alt_ship_tex: Texture2D = p1._ship_sprite.texture
	assert_true(default_ship_tex != null and alt_ship_tex != null, "player ship textures loaded")
	assert_true(default_ship_tex != alt_ship_tex, "astro_bot skin equips alternate Ship variant")
	p1.free()


func test_gd_deco_and_recolor_shader() -> void:
	var def_mat := LevelColorStyle.make_recolor_material(LevelColorStyle.DEFAULT_TERRAIN_COLOR)
	assert_true(def_mat != null and def_mat.shader != null, "recolor shader material compiles")
	assert_true(is_equal_approx(float(def_mat.get_shader_parameter("recolor_strength")), 0.0), "default cyan uses zero recolor strength")

	var crimson := Color(1.0, 0.2, 0.35, 0.85)
	var red_mat := LevelColorStyle.make_recolor_material(crimson)
	assert_true(is_equal_approx(float(red_mat.get_shader_parameter("recolor_strength")), 1.0), "custom RGBA enables recolor strength")
	var param_col: Color = red_mat.get_shader_parameter("target_color")
	assert_true(absf(param_col.r - 1.0) < 0.01 and absf(param_col.a - 0.85) < 0.01, "shader receives full RGBA target_color")

	for bt in range(6):
		var blk := GdBlockScene.instantiate() as GdDecoBlock
		blk.block_type = bt
		blk.color_channel = 0
		host_root.add_child(blk)
		var spr := blk.get_node_or_null("Sprite2D") as Sprite2D
		assert_true(spr != null and spr.texture != null, "GdDecoBlock type %d has texture" % bt)
		blk.apply_shared_material(red_mat)
		assert_eq(spr.material, red_mat, "GdDecoBlock shares level deco shader material")
		blk.free()


func test_color_triggers_all_conditions() -> void:
	var lvl := CustomLevelBuilder.build_from_file("res://levels/custom/sample_crimson_pulse.gdx.json", 6, true)
	assert_true(lvl != null, "sample_crimson_pulse builds cleanly")
	host_root.add_child(lvl)
	var init_tcol: Color = lvl.call("get_channel_color", "TERRAIN")
	assert_true(absf(init_tcol.r - 1.0) < 0.05 and absf(init_tcol.g - 0.22) < 0.05, "level starts with crimson terrain RGBA")

	var trig := ColorTriggerScene.instantiate() as ColorTrigger
	trig.condition_type = ColorTrigger.ConditionType.ON_BUTTON
	trig.target_channel = ColorTrigger.TargetChannel.TERRAIN
	trig.target_color = Color(0.1, 0.9, 0.4, 1.0)
	trig.duration = 0.0
	trig.one_shot = false
	trig.revert_on_release = true
	lvl.get_node("Mechanisms").add_child(trig)
	trig.on_trigger_activated()
	var after_btn: Color = lvl.call("get_channel_color", "TERRAIN")
	assert_true(absf(after_btn.g - 0.9) < 0.05, "ON_BUTTON ColorTrigger switches terrain to emerald")
	trig.on_trigger_deactivated()
	var after_rel: Color = lvl.call("get_channel_color", "TERRAIN")
	assert_true(absf(after_rel.r - 1.0) < 0.05, "ON_BUTTON revert_on_release restores default crimson")

	var trig_f := ColorTriggerScene.instantiate() as ColorTrigger
	trig_f.condition_type = ColorTrigger.ConditionType.ON_FORM
	trig_f.required_form = &"UFO"
	trig_f.target_channel = ColorTrigger.TargetChannel.DECO
	trig_f.target_color = Color(0.7, 0.2, 1.0, 0.9)
	trig_f.duration = 0.0
	lvl.get_node("Mechanisms").add_child(trig_f)
	Events.player_form_changed.emit(1, &"UFO")
	var after_form: Color = lvl.call("get_channel_color", "DECO")
	assert_true(absf(after_form.b - 1.0) < 0.05 and absf(after_form.a - 0.9) < 0.05, "ON_FORM ColorTrigger transitions deco RGBA")

	var trig_cp := ColorTriggerScene.instantiate() as ColorTrigger
	trig_cp.condition_type = ColorTrigger.ConditionType.ON_CHECKPOINT
	trig_cp.target_channel = ColorTrigger.TargetChannel.TERRAIN
	trig_cp.target_color = Color(0.2, 0.6, 1.0, 1.0)
	trig_cp.duration = 0.0
	lvl.get_node("Mechanisms").add_child(trig_cp)
	Events.checkpoint_activated.emit(&"cp_1", Vector2.ZERO)
	var after_cp: Color = lvl.call("get_channel_color", "TERRAIN")
	assert_true(absf(after_cp.b - 1.0) < 0.05, "ON_CHECKPOINT ColorTrigger updates terrain")

	lvl.free()


func test_sample_custom_levels() -> void:
	for fname in [
		"res://levels/custom/sample_crimson_pulse.gdx.json",
		"res://levels/custom/sample_emerald_skies.gdx.json",
		"res://levels/custom/sample_violet_prism.gdx.json",
	]:
		var data := CustomLevelStore.load_file(fname)
		assert_true(not data.is_empty(), "sample loads: " + fname)
		var v := CustomLevelCatalog.validate_level_data(data)
		assert_true(bool(v.get("ok", false)), "sample validates cleanly: " + fname)
		var scene := CustomLevelBuilder.build_from_file(fname, 10, true)
		assert_true(scene != null, "sample builds scene: " + fname)
		var has_gd := false
		var has_ct := false
		for c in scene.get_node("Decorations").get_children():
			if c is GdDecoBlock:
				has_gd = true
		for c in scene.get_node("Mechanisms").get_children():
			if c is ColorTrigger:
				has_ct = true
		assert_true(has_gd, "sample includes GdDecoBlock: " + fname)
		assert_true(has_ct, "sample includes ColorTrigger: " + fname)
		scene.free()


func test_save_hmac_and_local_anticheat() -> void:
	var tmp_save := "user://test_hmac_save_%d.cfg" % Time.get_ticks_usec()
	var mgr := MgrScript.new()
	mgr.save_path = tmp_save
	mgr.coins = 250
	mgr.unlocked = 3
	mgr.save_progress()

	var ok_check: Dictionary = mgr.verify_save_integrity(tmp_save)
	assert_true(bool(ok_check.get("ok", false)) and bool(ok_check.get("signed", false)), "saved file has valid HMAC-SHA256")

	var raw_txt := FileAccess.get_file_as_string(tmp_save)
	var tampered_txt := raw_txt.replace("coins=250", "coins=999999")
	var wf := FileAccess.open(tmp_save, FileAccess.WRITE)
	wf.store_string(tampered_txt)
	wf.close()

	var bad_check: Dictionary = mgr.verify_save_integrity(tmp_save)
	assert_true(not bool(bad_check.get("ok", true)), "HMAC detects edited coins in save_data.cfg")
	mgr.load_progress()
	assert_true(not mgr.save_integrity_ok, "LevelManager flags tampered save")
	assert_eq(mgr.coins, 100, "LevelManager rejects tampered 999999 coins and resets safely")
	mgr.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_save))


func test_eos_v120_and_manifest_verify() -> void:
	if Engine.has_singleton("IEOS"):
		var ver := str(Engine.get_singleton("IEOS").call("version_interface_get_version"))
		assert_true(ver.begins_with("1.20."), "EOS SDK upgraded to v1.20.x (got %s)" % ver)

	var tmp_dir := ProjectSettings.globalize_path("user://test_manifest_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var f1 := tmp_dir.path_join("dummy.pck")
	var wf := FileAccess.open(f1, FileAccess.WRITE)
	wf.store_string("wandering-duo-original-payload")
	wf.close()

	var sha1 := EacScript.sha256_file_hex(f1)
	var canonical := "dummy.pck=" + sha1
	var sig := EacScript.compute_hmac_sha256(EacScript.derive_integrity_key("release_manifest"), canonical.to_utf8_buffer())
	var mf := FileAccess.open(tmp_dir.path_join("integrity.sig"), FileAccess.WRITE)
	mf.store_string(JSON.stringify({"schema": "wandering_duo_integrity_v1", "files": {"dummy.pck": sha1}, "hmac_sha256": sig}))
	mf.close()

	var eac := EacScript.new()
	var pass_res: Dictionary = eac.verify_release_manifest(tmp_dir)
	assert_true(bool(pass_res.get("ok", false)) and eac.manifest_verified, "valid HMAC integrity.sig passes verification")

	var tf := FileAccess.open(f1, FileAccess.WRITE)
	tf.store_string("wandering-duo-HACKED-payload!!")
	tf.close()
	var fail_res: Dictionary = eac.verify_release_manifest(tmp_dir)
	assert_true(not bool(fail_res.get("ok", true)), "modified file rejected by integrity.sig")
	assert_eq(eac.state, EacScript.STATE_INTEGRITY_VIOLATION, "manifest tamper sets INTEGRITY_VIOLATION state")

	var bad_time: Dictionary = eac.validate_level_clear(-0.5, 0, false)
	assert_true(not bool(bad_time.get("ok", true)), "negative clear time rejected by local anti-cheat")
	eac.free()

	DirAccess.remove_absolute(f1)
	DirAccess.remove_absolute(tmp_dir.path_join("integrity.sig"))
	DirAccess.remove_absolute(tmp_dir)


func test_runtime_anticheat_guard() -> void:
	var guard := GuardScript.new()
	host_root.add_child(guard)

	# 1. Shadow-XOR Memory Guard: simulate Cheat Engine editing coins directly in RAM
	var mgr := MgrScript.new()
	mgr._init_memory_salts()
	mgr.coins = 150
	mgr.unlocked = 2
	mgr._sync_memory_shadow()
	assert_true(bool(guard.audit_economy_memory(mgr).get("ok", false)), "untouched RAM passes shadow-XOR audit")

	mgr.coins = 999999 # Direct RAM write bypassing API!
	var mem_res: Dictionary = guard.audit_economy_memory(mgr)
	assert_true(not bool(mem_res.get("ok", true)), "Shadow-XOR detects direct RAM tamper on coins")
	assert_eq(mgr.coins, 150, "Shadow-XOR reverts tampered coins back to 150")
	mgr.free()

	# 2. Gameplay Integrity Guard: God-mode, Noclip & Teleport hack detection + automatic revert
	var lvl := CustomLevelBuilder.build_from_file("res://levels/custom/sample_crimson_pulse.gdx.json", 6, true)
	host_root.add_child(lvl)
	var p1 := lvl.get_node("Players/PlayerP1") as GdxPlayer
	# Prime position tracking & clear grace window
	guard.audit_active_level(lvl)
	guard._teleport_grace_until_ms = 0
	var orig_pos := p1.global_position

	# Simulate God-Mode (disabling HazardDetector monitoring)
	p1.hazard_detector.monitoring = false
	var gm_res: Dictionary = guard.audit_active_level(lvl)
	assert_true(not bool(gm_res.get("ok", true)), "God-mode hazard bypass detected")
	assert_true(p1.hazard_detector.monitoring, "AntiCheatGuard re-enables HazardDetector.monitoring")

	# Simulate Noclip (clearing terrain collision layer 1)
	p1.collision_mask = p1.collision_mask & ~1
	var nc_res: Dictionary = guard.audit_active_level(lvl)
	assert_true(not bool(nc_res.get("ok", true)), "Noclip terrain mask bypass detected")
	assert_true((p1.collision_mask & 1) != 0, "AntiCheatGuard restores World_Terrain collision mask")

	# Simulate Teleport Hack (+1200px in 1 tick without respawn grace)
	p1.global_position = orig_pos + Vector2(1200.0, 0.0)
	var tp_res: Dictionary = guard.audit_active_level(lvl)
	assert_true(not bool(tp_res.get("ok", true)), "Teleport hack detected")
	assert_true(p1.global_position.distance_to(orig_pos) < 1.0, "AntiCheatGuard snaps teleported player back")

	assert_true(guard.total_violations >= 4, "AntiCheatGuard logged all 4 simulated cheat violations")
	lvl.free()
	guard.free()


func test_encrypted_eos_credentials_vault() -> void:
	var tmp_vpak := ProjectSettings.globalize_path("user://test_sec_vault_%d.vpak" % Time.get_ticks_usec())
	var fake_secret := "SuperSecretTestToken_9988776655"
	var fake_enc_key := "11223344556677889900aabbccddeeff11223344556677889900aabbccddeeff"
	var cfg_body := "[eos]\nproduct_id=\"pid123\"\nsandbox_id=\"sid123\"\ndeployment_id=\"did123\"\nclient_id=\"cid123\"\nclient_secret=\"%s\"\nencryption_key=\"%s\"\n" % [fake_secret, fake_enc_key]
	var build_res: Dictionary = VaultScript.build_vault(tmp_vpak, {
		"res://resources/eos_credentials.cfg": cfg_body.to_utf8_buffer(),
	})
	assert_true(bool(build_res.get("ok", false)), "encrypted vault builds cleanly")

	# Prove ZERO plaintext secret bytes exist on disk inside the .vpak file
	var disk_bytes := FileAccess.get_file_as_bytes(tmp_vpak)
	var disk_latin := disk_bytes.get_string_from_ascii()
	assert_true(not disk_latin.contains(fake_secret), "client_secret is NOT plaintext in .vpak")
	assert_true(not disk_latin.contains(fake_enc_key), "encryption_key is NOT plaintext in .vpak")

	# Decrypt in RAM via EosConfig.load_config(vault) without leaving plaintext in _text_cache
	var vault := VaultScript.new()
	assert_true(vault.mount_vault(tmp_vpak), "vault mounts cleanly")
	var loaded: Dictionary = EosConfig.load_config(vault)
	assert_eq(str(loaded.get("credentials_source", "")), "encrypted_vault", "EosConfig loads from encrypted vault")
	assert_eq(str(loaded.get("client_secret", "")), fake_secret, "decrypted client_secret matches in RAM")
	assert_eq(str(loaded.get("encryption_key", "")), fake_enc_key, "decrypted encryption_key matches in RAM")
	assert_eq(int((vault.stats() as Dictionary).get("text_cache_count", -1)), 0, "decrypted credentials NOT cached in _text_cache")
	vault.free()
	DirAccess.remove_absolute(tmp_vpak)


func test_optional_extra_vault_overlay() -> void:
	var core_p := ProjectSettings.globalize_path("user://test_core_%d.vpak" % Time.get_ticks_usec())
	var extra_p := ProjectSettings.globalize_path("user://test_extra_%d.vpak" % Time.get_ticks_usec())
	assert_true(bool(VaultScript.build_vault(core_p, {"res://virtual/core.txt": "core_ok".to_utf8_buffer()}).get("ok", false)), "core vault built")
	assert_true(bool(VaultScript.build_vault(extra_p, {"res://virtual/extra.txt": "extra_ok".to_utf8_buffer()}).get("ok", false)), "extra vault built")

	var vault := VaultScript.new()
	assert_true(vault.mount_vault(core_p), "core vault mounts")
	assert_true(not vault.has_extra_vault(), "no extra vault before overlay mount")
	assert_true(not vault.has_entry("res://virtual/extra.txt"), "extra asset absent before overlay mount")
	assert_true(vault.mount_extra_vault(extra_p), "extra overlay vault mounts cleanly")
	assert_true(vault.has_extra_vault(), "has_extra_vault reports true")
	assert_eq(vault.get_text("res://virtual/core.txt"), "core_ok", "core entry still readable")
	assert_eq(vault.get_text("res://virtual/extra.txt"), "extra_ok", "extra entry readable via overlay")
	vault.free()
	DirAccess.remove_absolute(core_p)
	DirAccess.remove_absolute(extra_p)
