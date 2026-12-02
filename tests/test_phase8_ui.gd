extends "res://tests/gdx_test.gd"

## Phase 8 (T8.01–T8.06): menu, chọn màn, HUD, pause, popup, audio.
## Nguyên tắc: KHÔNG bấm nút nào đổi scene giữa suite (Play/Next/Card/Menu
## chỉ assert cấu trúc + nhánh an toàn với manager rỗng).


func _new_manager(empty: bool = false) -> Node:
	var mgr: Node = (load("res://autoloads/level_manager.gd") as Script).new()
	host_root.add_child(mgr)
	mgr.call("rescan")
	if empty:
		# Clear tại chỗ (giữ kiểu Array[String]): set([]) rỗng sẽ lỗi kiểu.
		(mgr.get("levels") as Array).clear()
	return mgr


func _despawn(n: Node) -> void:
	host_root.remove_child(n)
	n.free()


func test_main_menu_structure() -> void:
	var menu: Control = (load("res://ui/main_menu.tscn") as PackedScene).instantiate() as Control
	var mgr := _new_manager(true)
	mgr.set("levels", [])
	menu.set("manager", mgr)
	host_root.add_child(menu)
	for b in ["MenuBox/PlayBtn", "MenuBox/SelectBtn", "MenuBox/SettingsBtn", "MenuBox/QuitBtn"]:
		assert_true(menu.get_node_or_null(b) is Button, "T8.01 co nut " + b)
	assert_true(not (menu.get_node("SettingsPanel") as Control).visible, "T8.01 panel cai dat mac dinh an")
	menu.call("_on_settings_pressed")
	assert_true((menu.get_node("SettingsPanel") as Control).visible, "T8.01 bat panel cai dat")
	assert_true(not bool(menu.call("_on_play_pressed")), "T8.01 Play voi manager rong that bai an toan (khong doi scene)")
	assert_eq(int(mgr.get("current_index")), -1, "T8.01 khong doi scene khi that bai")
	_despawn(menu)
	_despawn(mgr)


func test_play_index_clamps_stale_save() -> void:
	var menu: Control = (load("res://ui/main_menu.tscn") as PackedScene).instantiate() as Control
	var mgr := _new_manager()
	menu.set("manager", mgr)
	host_root.add_child(menu)
	var count: int = int(mgr.call("level_count"))
	assert_true(count > 0, "T8.01 manager co man de test clamp")
	mgr.set("unlocked", 999)
	assert_eq(int(menu.call("_play_index", mgr)), count - 1, "T8.01 save cu mo khoa vuot -> kep man cuoi")
	mgr.set("unlocked", 0)
	assert_eq(int(menu.call("_play_index", mgr)), 0, "T8.01 unlocked 0 -> khong am")
	(mgr.get("levels") as Array).clear()
	assert_eq(int(menu.call("_play_index", mgr)), -1, "T8.01 manager rong -> -1")
	_despawn(menu)
	_despawn(mgr)


func test_level_select_cards() -> void:
	# LocalePack doc locale tu user://save_data.cfg nen test nay tung do khi lan
	# chay truoc luu "en". Ep "vi" (khong persist) de test khong phu thuoc file save.
	LocalePack.set_locale("vi", false)
	var sel: Control = (load("res://ui/level_select.tscn") as PackedScene).instantiate() as Control
	var mgr := _new_manager()
	mgr.set("unlocked", 1)
	sel.set("manager", mgr)
	host_root.add_child(sel)
	var cards: Array = (sel.get_node("CardsBox") as VBoxContainer).get_children()
	assert_true(cards.size() >= 1, "T8.02 sinh the theo LevelManager (level_01 ton tai)")
	assert_true(not (cards[0] as Button).disabled, "T8.02 man mo khoa bam duoc")
	assert_true((cards[0] as Button).text.begins_with("Màn 1"), "T8.02 the dung ten")
	_despawn(sel)
	_despawn(mgr)


## Do day cua phan vien the ma chu phai nam trong: StyleBoxTexture ve vien theo
## texture_margin, StyleBoxFlat ve theo border_width.
func _card_frame_inset(panel: Control) -> float:
	var sb := panel.get_theme_stylebox("panel")
	if sb is StyleBoxTexture:
		var t := sb as StyleBoxTexture
		return maxf(t.texture_margin_left, t.texture_margin_right)
	if sb is StyleBoxFlat:
		var f := sb as StyleBoxFlat
		return maxf(f.border_width_left, f.border_width_right)
	return 0.0


func test_hud_wiring() -> void:
	var prev_loc := LocalePack.get_locale()
	LocalePack.set_locale("en", false)
	var lvl: Node = (load("res://levels/base_level.tscn") as PackedScene).instantiate()
	host_root.add_child(lvl)
	var hud: Control = lvl.get_node_or_null("LevelHUD/HUD") as Control
	assert_true(hud != null, "T8.03 base co HUD instance")
	var attempt: Label = lvl.get_node_or_null("LevelHUD/HUD/TopLeft/AttemptLabel") as Label
	var forms: Label = lvl.get_node_or_null("LevelHUD/HUD/TopRight/FormsLabel") as Label
	var time_l: Label = lvl.get_node_or_null("LevelHUD/HUD/TopRight/TimeLabel") as Label
	assert_true(attempt != null and forms != null and time_l != null, "T8.03 du 3 nhan HUD")
	assert_eq(attempt.text, "Attempt 0", "T8.03 HUD dong bo attempt ban dau")
	# Khung the (StyleBoxTexture) ve vien 36px tinh tu mep panel: chu phai nam trong
	# phan nen toi, neu khong glyph cuoi bi vien de len (loi thay tren frame live man 2).
	var hud_r: Rect2 = hud.get_global_rect()
	var panel_l: Control = hud.get_node("PanelLeft") as Control
	var panel_r: Control = hud.get_node("PanelRight") as Control
	var left_inset: float = (hud.get_node("TopLeft") as Control).get_global_rect().position.x - panel_l.get_global_rect().position.x
	var right_inset: float = panel_r.get_global_rect().end.x - forms.get_global_rect().end.x
	# Nguong lay tu chinh stylebox cua the (texture margin 36px hoac border 2-4px),
	# khong hard-code: doi khung the thi assertion van bat dung viec chu de len vien.
	var need_l: float = _card_frame_inset(panel_l) + 4.0
	var need_r: float = _card_frame_inset(panel_r) + 4.0
	assert_true(left_inset >= need_l, "T8.03 cot chu trai khong de len vien the (inset " + str(left_inset) + " >= " + str(need_l) + ")")
	assert_true(right_inset >= need_r, "T8.03 cot chu phai khong de len vien the (inset " + str(right_inset) + " >= " + str(need_r) + ")")
	var top_l: Control = hud.get_node("TopLeft") as Control
	var top_r: Control = hud.get_node("TopRight") as Control
	assert_true(top_l.get_global_rect().position.y - panel_l.get_global_rect().position.y >= 6.0, "T8.03 chu trai khong cham vien tren")
	assert_true(panel_l.get_global_rect().end.y - top_l.get_global_rect().end.y >= 6.0, "T8.03 chu trai khong cham vien duoi")
	assert_true(top_r.get_global_rect().position.y - panel_r.get_global_rect().position.y >= 6.0, "T8.03 chu phai khong cham vien tren")
	assert_true(forms.get_global_rect().end.x <= hud_r.end.x, "T8.03 nhan form nam trong HUD")
	lvl.set_meta("is_custom_level", true)
	lvl.set_meta("custom_level_name", "Màn 2 - Không Lực Co-op")
	hud.call("_refresh_title")
	assert_true(panel_l.offset_right - panel_l.offset_left >= 240.0, "T8.03 PanelLeft tu noi rong cho ten man custom dai")
	assert_true(top_l.offset_right <= panel_l.offset_right - 14.0, "T8.03 ten man custom khong tran vien phai")
	assert_true(not (lvl.get_node("LevelHUD/AttemptLabel") as Label).visible, "T8.03 label legacy an de tranh chong HUD")
	Events.player_form_changed.emit(1, &"SHIP")
	assert_eq(forms.text, "P1: SHIP   P2: CUBE", "T8.03 doi dang P1 qua Events")
	var coord: Node = lvl.get_node_or_null("RespawnCoordinator")
	assert_true(coord != null, "T8.03 base co RespawnCoordinator")
	coord.emit_signal("attempt_changed", 3)
	assert_eq(attempt.text, "Attempt 3", "T8.03 Attempt theo coordinator")
	lvl.call("reset_stats")
	lvl.call("_process", 0.5)
	hud.call("_process", 0.0)
	assert_eq(time_l.text, "00:00.50", "T8.03 dong ho theo controller")
	_despawn(lvl)
	LocalePack.set_locale(prev_loc, false)


func test_completion_popup_listens_to_level_event() -> void:
	var lvl: Node = (load("res://levels/base_level.tscn") as PackedScene).instantiate()
	host_root.add_child(lvl)
	var popup := lvl.get_node("LevelHUD/CompletePopup") as Control
	assert_true(not popup.visible, "T8.05 popup an truoc khi hoan thanh")
	Events.level_completed.emit(0, 1, 12.5)
	assert_true(popup.visible, "T8.05 popup tu mo khi nhan level_completed")
	assert_true((popup.get_node("PanelBox/TimeLabel") as Label).text.contains("00:12"), "T8.05 popup nhan dung thoi gian")
	_despawn(lvl)


func test_pause_menu_finds_nested_coordinator() -> void:
	var level := (load("res://levels/base_level.tscn") as PackedScene).instantiate()
	host_root.add_child(level)
	var pause := (load("res://ui/pause_menu.tscn") as PackedScene).instantiate() as Control
	level.add_child(pause)
	assert_true(pause.call("_coordinator") == level.get_node("RespawnCoordinator"), "T8.04 pause tim coordinator long qua Main/BaseLevel")
	level.remove_child(pause)
	pause.free()
	_despawn(level)


func test_pause_toggle() -> void:
	host_root.get_tree().paused = false
	var menu: Control = (load("res://ui/pause_menu.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(menu)
	assert_eq(menu.process_mode, Node.PROCESS_MODE_ALWAYS, "T8.04 ALWAYS (WHEN_PAUSED khong bat duoc pause)")
	assert_true(not menu.visible, "T8.04 mac dinh an")
	var ev := InputEventAction.new()
	ev.action = &"game_pause"
	ev.pressed = true
	menu._unhandled_input(ev)
	assert_true(host_root.get_tree().paused and menu.visible, "T8.04 Esc dung game + hien menu")
	menu._unhandled_input(ev)
	assert_true(not host_root.get_tree().paused and not menu.visible, "T8.04 Esc tiep resume")
	menu.call("_on_checkpoint_pressed")
	assert_true(not host_root.get_tree().paused, "T8.04 checkpoint khong treo pause (manager rong -> no-op an toan)")
	_despawn(menu)
	host_root.get_tree().paused = false


func test_complete_popup() -> void:
	var pop: Control = (load("res://ui/level_complete_popup.tscn") as PackedScene).instantiate() as Control
	var mgr := _new_manager(true)
	mgr.set("levels", [])
	pop.set("manager", mgr)
	host_root.add_child(pop)
	assert_true(not pop.visible, "T8.05 mac dinh an")
	assert_eq(int(pop.call("show_result", 95.5, 2)), 3, "T8.05 chet 2 -> 3 sao")
	assert_true(pop.visible, "T8.05 hien bang ket qua")
	assert_true((pop.get_node("PanelBox/TimeLabel") as Label).text.contains("01:35"), "T8.05 hien gio 95.5s")
	assert_eq(int(pop.call("show_result", 10.0, 5)), 2, "T8.05 chet 5 -> 2 sao")
	assert_eq(int(pop.call("show_result", 10.0, 9)), 1, "T8.05 chet 9 -> 1 sao")
	assert_true(not bool(pop.call("_on_next_pressed")), "T8.05 Next voi manager rong an toan")
	assert_true(not bool(pop.call("_on_retry_pressed")), "T8.05 Retry voi manager rong an toan")
	_despawn(pop)
	_despawn(mgr)


func test_audio_manager() -> void:
	assert_eq(ProjectSettings.get_setting("autoload/AudioManager"), "*res://autoloads/audio_manager.gd", "T8.06 autoload dang ky")
	var am: Node = (load("res://autoloads/audio_manager.gd") as Script).new()
	host_root.add_child(am)
	var names: Array = am.call("sfx_names")
	for s in ["click", "jump", "checkpoint", "death", "portal", "win", "door", "tether"]:
		assert_true(names.has(s), "T8.06 co sfx " + s)
		var stream: AudioStreamWAV = am.get("_sfx")[s]
		assert_true(stream.data.size() > 100, "T8.06 %s co du lieu" % s)
		assert_eq(stream.mix_rate, 22050, "T8.06 mix rate chuan")
		assert_eq(stream.format, AudioStreamWAV.FORMAT_16_BITS, "T8.06 %s dung 16-bit PCM khong re" % s)
		assert_true(bool(am.call("play_sfx", s)), "T8.06 phat %s khong crash" % s)
	var bgm: AudioStreamWAV = am.get("_music_stream")
	assert_true(bgm != null, "T8.06 co stream nhac nen")
	if bgm != null:
		assert_eq(bgm.format, AudioStreamWAV.FORMAT_16_BITS, "T8.06 nhac nen 16-bit signed PCM")
		assert_eq(bgm.mix_rate, 22050, "T8.06 nhac nen mix rate 22050")
		assert_eq(bgm.loop_mode, AudioStreamWAV.LOOP_FORWARD, "T8.06 nhac nen loop muot")
		# Kiem tra khong bi lech DC (bug cu ghi unsigned 128 vao signed 8-bit gay re/no)
		var samples := mini(bgm.data.size() / 2, 4096)
		var sum_norm := 0.0
		for i in range(samples):
			sum_norm += float(bgm.data.decode_s16(i * 2)) / 32768.0
		assert_true(absf(sum_norm / float(maxi(samples, 1))) < 0.08, "T8.06 song nhac can bang quanh 0 (khong DC/re)")
	assert_true(not bool(am.call("play_sfx", "khong-co")), "T8.06 ten la tra false")
	am.call("set_volume", -12.0)
	assert_near(float(am.get("volume_db")), -12.0, 0.001, "T8.06 chinh am luong")
	am.call("set_volume", 99.0)
	assert_near(float(am.get("volume_db")), 0.0, 0.001, "T8.06 volume kep tran")
	_despawn(am)


func test_locale_pack_switching() -> void:
	var prev := LocalePack.get_locale()
	LocalePack.set_locale("vi", false)
	var menu: Control = (load("res://ui/main_menu.tscn") as PackedScene).instantiate() as Control
	var mgr := _new_manager()
	menu.set("manager", mgr)
	host_root.add_child(menu)
	assert_eq((menu.get_node("MenuBox/PlayBtn") as Button).text, "CHƠI NGAY", "Pack VI dich nut Play")
	assert_true(menu.get_node_or_null("Subtitle") == null, "Da luoc bo chu vang duoi logo")
	menu.call("_on_lang_pressed")
	assert_eq(LocalePack.get_locale(), "en", "Doi ngon ngu sang EN")
	assert_eq((menu.get_node("MenuBox/PlayBtn") as Button).text, "PLAY NOW", "Pack EN cap nhat live")
	assert_eq((menu.get_node("SettingsPanel/SettingsBox/LangRow/LangBtn") as Button).text, "English", "Nut chon ngon ngu hien English")
	LocalePack.set_locale(prev, true)
	_despawn(menu)
	_despawn(mgr)


func test_five_locales_parity_and_flags() -> void:
	var prev := LocalePack.get_locale()
	assert_eq(LocalePack.SUPPORTED, ["vi", "en", "ja", "zh", "fr"], "Ho tro du 5 ngon ngu vi/en/ja/zh/fr")
	var base_keys: Array = LocalePack.pack_keys("vi")
	assert_true(base_keys.size() >= 200, "Pack VI co day du key (>=200)")
	for code in LocalePack.SUPPORTED:
		var tex := LocalePack.get_flag_texture(code)
		assert_true(tex != null, "Co icon co/badge cho ngon ngu " + code)
		LocalePack.set_locale(code, false)
		var keys: Array = LocalePack.pack_keys(code)
		assert_eq(keys.size(), base_keys.size(), "So key cua %s khop VI" % code)
		for k in base_keys:
			var val := LocalePack.tr_key(str(k))
			assert_true(val != "" and val != str(k), "Key %s da dich trong %s" % [str(k), code])
	LocalePack.set_locale("vi", false)
	for expected in ["en", "ja", "zh", "fr", "vi"]:
		LocalePack.cycle_locale()
		assert_eq(LocalePack.get_locale(), expected, "Cycle ngon ngu toi " + expected)
	LocalePack.set_locale(prev, false)


func test_economy_skin_shop_and_menu_dancer_jump() -> void:
	var prev_loc := LocalePack.get_locale()
	LocalePack.set_locale("vi", false)
	var temp_save := OS.get_temp_dir().path_join("gdxv2_shop_econ_tmp.cfg")
	var mgr: Node = (load("res://autoloads/level_manager.gd") as Script).new()
	mgr.set("save_path", temp_save)
	host_root.add_child(mgr)
	mgr.call("rescan")

	# 1. Thuong xu qua man + qua dau tien
	var earned1 := int(mgr.call("award_level_coins", 0, 1))
	assert_eq(earned1, 80, "Qua man 1 lan dau (<=2 chet) duoc 30+20+30 = 80 xu")
	var earned2 := int(mgr.call("award_level_coins", 0, 1))
	assert_eq(earned2, 50, "Qua lai man 1 chi cong 30+20 = 50 xu")
	assert_eq(int(mgr.get("coins")), 130, "Tong xu tich luy dung 130")

	# 2. Mua & trang bi skin rieng cho P1 va P2
	assert_true(not bool(mgr.call("buy_skin", "solar_dragon")), "Khong du 250 xu bi tu choi mua")
	assert_true(bool(mgr.call("buy_skin", "cyber_cat")), "Du 130 xu mua duoc cyber_cat (60 xu)")
	assert_eq(int(mgr.get("coins")), 70, "Sau khi mua con 70 xu")
	assert_true(bool(mgr.call("equip_skin", 1, "cyber_cat")), "Trang bi cyber_cat cho P1")
	assert_eq(str(mgr.call("get_equipped_skin", 1)), "cyber_cat", "P1 dung cyber_cat")
	assert_eq(str(mgr.call("get_equipped_skin", 2)), "frog", "P2 van giu frog doc lap")

	# Luu/tai lai khong mat xu hay skin
	var mgr2: Node = (load("res://autoloads/level_manager.gd") as Script).new()
	mgr2.set("save_path", temp_save)
	host_root.add_child(mgr2)
	mgr2.call("load_progress")
	assert_eq(int(mgr2.get("coins")), 70, "Luu/tai lai xu thanh cong")
	assert_true(bool(mgr2.call("is_skin_owned", "cyber_cat")), "Luu/tai lai skin da mua")
	assert_eq(str(mgr2.call("get_equipped_skin", 1)), "cyber_cat", "Luu/tai lai skin trang bi P1")
	_despawn(mgr2)

	# 3. Skin Shop UI flow + MenuDancer trigger_jump
	var shop: Control = (load("res://ui/skin_shop.tscn") as PackedScene).instantiate() as Control
	shop.set("manager", mgr)
	host_root.add_child(shop)
	shop.call("select_player", 2)
	assert_eq(str(shop.call("activate_skin", "bunny")), "bought", "Shop mua & trang bi bunny cho P2")
	assert_eq(str(mgr.call("get_equipped_skin", 2)), "bunny", "P2 da doi sang bunny")
	_despawn(shop)

	var menu: Control = (load("res://ui/main_menu.tscn") as PackedScene).instantiate() as Control
	menu.set("manager", mgr)
	host_root.add_child(menu)
	var d1 := menu.get_node("DancerP1") as MenuDancer
	var d2 := menu.get_node("DancerP2") as MenuDancer
	assert_true(bool(d1.trigger_jump(1.0)), "DancerP1 trigger_jump hoat dong")
	assert_true(d1.is_jumping(), "DancerP1 dang trang thai nhay")
	d1.call("_process", 0.08)
	assert_true(d1.position.y < float(d1.get("_base_y")) - 10.0, "DancerP1 bat len cao khi nhay")
	assert_true(bool(d2.trigger_jump(1.0)), "DancerP2 trigger_jump hoat dong")
	_despawn(menu)

	_despawn(mgr)
	DirAccess.remove_absolute(temp_save)
	LocalePack.set_locale(prev_loc, false)


func test_ui_theme_manager_cycle_and_persist() -> void:
	var prev_theme := UiThemeManager.get_theme_id()
	UiThemeManager.set_theme("CYBER_CYAN", false)
	var expected := ["SOLAR_GOLD", "CRIMSON_SYNTH", "EMERALD_MATRIX", "CYBER_CYAN"]
	for tid: String in expected:
		var got := UiThemeManager.cycle_theme()
		assert_eq(got, tid, "UiThemeManager cycle dung theme " + tid)
		assert_true(CustomLevelCatalog.STAGE_THEMES.has(UiThemeManager.stage_backdrop()), "Backdrop cua %s hop le" % tid)
	UiThemeManager.set_theme("CRIMSON_SYNTH", true)
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(UiThemeManager.SAVE_PATH), OK, "Doc duoc user://save_data.cfg sau khi luu theme")
	assert_eq(str(cfg.get_value("settings", "ui_theme", "")), "CRIMSON_SYNTH", "Theme da duoc luu vao ConfigFile")
	UiThemeManager.set_theme(prev_theme, true)
