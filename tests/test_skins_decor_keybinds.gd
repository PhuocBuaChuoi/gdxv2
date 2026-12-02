extends "res://tests/gdx_test.gd"

## Tests for:
## 1. Normalized skin proportions & centering across all 8 skins (Gameplay, MenuDancer, SkinShop).
## 2. Reusable ThemedPanelDecor live theme switching across all UI panels.
## 3. Interactive KeybindManager + Settings UI rebinding (MainMenu & PauseMenu), conflict swap, persistence, reset.

const Skins = preload("res://resources/character_skins.gd")
const PanelDecor = preload("res://ui/themed_panel_decor.gd")
const KeybindMgr = preload("res://resources/keybind_manager.gd")


func _despawn(n: Node) -> void:
	if n != null and n.get_parent() != null:
		n.get_parent().remove_child(n)
	if n != null:
		n.free()


func test_all_8_skins_normalized_scale_and_centering() -> void:
	var all_skins: Array = Skins.all_playable_skins()
	assert_eq(all_skins.size(), 8, "Co du 8 skin choi duoc")
	for s_var in all_skins:
		var sid := str(s_var)
		var metrics: Dictionary = Skins.skin_metrics(sid)
		var vis: Node2D = Skins.make_skin_visual(sid, "idle", 8.0, 48.0)
		var body := vis.get_node_or_null("Body") as AnimatedSprite2D
		assert_true(body != null, "Skin %s tao duoc AnimatedSprite2D" % sid)
		if body != null:
			assert_near(body.scale.x, body.scale.y, 0.0001, "Skin %s giu nguyen ti le X==Y" % sid)
			var rendered_h := body.scale.y * float(metrics.get("content_height", 48.0))
			assert_true(rendered_h >= 44.0 and rendered_h <= 50.0, "Skin %s chieu cao chuan hoa 44-50px (got=%.1f)" % [sid, rendered_h])
			assert_eq(body.offset, Skins.visual_offset(sid), "Skin %s offset can tam dung" % sid)
		vis.free()

		var prev_tex: Texture2D = Skins.preview_texture(sid)
		assert_true(prev_tex != null, "Skin %s co preview_texture" % sid)
		if prev_tex != null:
			assert_eq(prev_tex.get_width(), prev_tex.get_height(), "Skin %s preview_texture vuong can doi" % sid)
			var img := prev_tex.get_image()
			var opaque := 0
			var total := 0
			for y in range(0, img.get_height(), 2):
				for x in range(0, img.get_width(), 2):
					total += 1
					if img.get_pixel(x, y).a > 0.2:
						opaque += 1
			var ratio := float(opaque) / float(maxi(total, 1))
			assert_true(ratio >= 0.15 and ratio <= 0.90, "Skin %s preview fill hop ly (%.2f)" % [sid, ratio])

	# Verify GdxPlayer upright + no horizontal/vertical double-flip for all 8 skins
	var player := (load("res://characters/player.tscn") as PackedScene).instantiate() as GdxPlayer
	host_root.add_child(player)
	for s_var in all_skins:
		var sid := str(s_var)
		player.set_skin(sid)
		player.gravity_direction = 1
		player.last_facing_dir = -1
		player.velocity.x = -200.0
		player._update_skin_animation()
		assert_true(player._skin_body != null and not player._skin_body.flip_h, "Player skin %s khong bi double-flip ngang khi chay trai" % sid)
		assert_true(player._skin_body != null and not player._skin_body.flip_v, "Player skin %s khong flip_v khi trong luc thuong" % sid)
		var up := -player._skin_visual.global_transform.y.normalized()
		assert_true(up.is_equal_approx(Vector2.UP), "Player skin %s dau thang dung" % sid)

		# Inverted gravity: _sync_skin_rotation rotates by PI -> _skin_body.flip_v MUST stay false to avoid vertical double-flip
		player.gravity_direction = -1
		player._update_skin_animation()
		assert_true(player._skin_body != null and not player._skin_body.flip_v, "Player skin %s khong bi double-flip doc khi dao trong luc" % sid)
		var inv_up := -player._skin_visual.global_transform.y.normalized()
		assert_true(inv_up.is_equal_approx(Vector2.DOWN), "Player skin %s lat nguoc chuan khi dao trong luc" % sid)
	_despawn(player)


func test_themed_panel_decor_live_theme_switching() -> void:
	var prev_theme := UiThemeManager.get_theme_id()
	UiThemeManager.set_theme("CYBER_CYAN", false)

	PanelDecor.clear_cache()
	for tid: String in UiThemeManager.THEMES:
		var expected_path := "res://assets/sprites/ui/decor/decor_%s.png" % tid.to_lower()
		assert_eq(PanelDecor.decor_path_for(tid), expected_path, "Duong dan decor chuan cho %s" % tid)
		assert_true(ResourceLoader.exists(expected_path), "File asset decor ton tai cho %s" % tid)
		var tex := load(expected_path) as Texture2D
		assert_true(tex != null, "Load duoc Texture2D cho %s" % tid)
		if tex != null:
			assert_eq(tex.get_width(), 256, "Decor sheet %s rong 256px" % tid)
			assert_eq(tex.get_height(), 128, "Decor sheet %s cao 128px" % tid)

	var menu := (load("res://ui/main_menu.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(menu)
	var menu_decor := menu.get_node_or_null("MenuCard/ThemedPanelDecor")
	var set_decor := menu.get_node_or_null("SettingsPanel/ThemedPanelDecor")
	assert_true(menu_decor != null, "MainMenu/MenuCard co ThemedPanelDecor")
	assert_true(set_decor != null, "MainMenu/SettingsPanel co ThemedPanelDecor")
	if menu_decor is Control:
		assert_eq((menu_decor as Control).mouse_filter, Control.MOUSE_FILTER_IGNORE, "ThemedPanelDecor khong chan chuot")
		assert_eq((menu_decor as Control).z_index, 0, "ThemedPanelDecor z_index=0 de khong de len modal overlay")
	assert_true(bool(menu_decor.call("has_custom_texture")), "MainMenu/MenuCard nap duoc custom texture CYBER_CYAN")

	for tid: String in ["SOLAR_GOLD", "CRIMSON_SYNTH", "EMERALD_MATRIX", "CYBER_CYAN"]:
		UiThemeManager.set_theme(tid, false)
		assert_eq(str(menu_decor.get("_theme_id")), tid, "ThemedPanelDecor tu cap nhat live sang %s" % tid)
		assert_true(bool(menu_decor.call("has_custom_texture")), "ThemedPanelDecor nap custom texture cho %s" % tid)
		assert_eq(str(set_decor.get("_theme_id")), tid, "SettingsPanel decor tu cap nhat live sang %s" % tid)
		assert_true(bool(set_decor.call("has_custom_texture")), "SettingsPanel nap custom texture cho %s" % tid)
	_despawn(menu)

	var pause := (load("res://ui/pause_menu.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(pause)
	assert_true(pause.get_node_or_null("Card/ThemedPanelDecor") != null, "PauseMenu/Card co ThemedPanelDecor")
	assert_true(pause.get_node_or_null("SettingsPanel/ThemedPanelDecor") != null, "PauseMenu/SettingsPanel co ThemedPanelDecor")
	_despawn(pause)

	var sel := (load("res://ui/level_select.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(sel)
	assert_true(sel.get_node_or_null("CardsPanel/ThemedPanelDecor") != null, "LevelSelect/CardsPanel co ThemedPanelDecor")
	_despawn(sel)

	var shop := (load("res://ui/skin_shop.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(shop)
	assert_true(shop.get_node_or_null("SafeMargin/MainVBox/HeaderPanel/ThemedPanelDecor") != null, "SkinShop/HeaderPanel co ThemedPanelDecor")
	assert_true(shop.get_node_or_null("SafeMargin/MainVBox/CatalogPanel/ThemedPanelDecor") != null, "SkinShop/CatalogPanel co ThemedPanelDecor")
	_despawn(shop)

	var pop := (load("res://ui/level_complete_popup.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(pop)
	assert_true(pop.get_node_or_null("Card/ThemedPanelDecor") != null, "CompletePopup/Card co ThemedPanelDecor")
	UiThemeManager.set_theme("EMERALD_MATRIX", false)
	var pop_title := pop.get_node_or_null("PanelBox/Title") as Label
	assert_true(pop_title != null and pop_title.get_theme_color("font_color").is_equal_approx(UiThemeManager.accent_color()), "CompletePopup Title dong bo mau theo theme")
	_despawn(pop)

	var hub := (load("res://ui/custom_levels_hub.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(hub)
	assert_true(hub.get_node_or_null("SafeMargin/MainVBox/HeaderPanel/ThemedPanelDecor") != null, "CustomLevelsHub/HeaderPanel co ThemedPanelDecor")
	assert_true(hub.get_node_or_null("SafeMargin/MainVBox/BodyPanel/ThemedPanelDecor") != null, "CustomLevelsHub/BodyPanel co ThemedPanelDecor")
	assert_true(hub.get_node_or_null("ImportOverlay/ImportCenter/ImportDialog/ThemedPanelDecor") != null, "CustomLevelsHub/ImportDialog co ThemedPanelDecor")
	UiThemeManager.set_theme("SOLAR_GOLD", false)
	var hub_title := hub.get_node_or_null("SafeMargin/MainVBox/HeaderPanel/HeaderHBox/TitleVBox/TitleLabel") as Label
	assert_true(hub_title != null and hub_title.get_theme_color("font_color").is_equal_approx(UiThemeManager.accent_color()), "CustomLevelsHub Title dong bo mau theo theme")
	_despawn(hub)

	UiThemeManager.set_theme(prev_theme, false)


func test_keybind_manager_rebind_conflict_swap_persist_and_reset() -> void:
	var temp_save := OS.get_temp_dir().path_join("gdxv2_keybinds_test_tmp.cfg")
	if FileAccess.file_exists(temp_save):
		DirAccess.remove_absolute(temp_save)

	# Ensure starting from defaults
	KeybindMgr.reset_to_defaults(false)

	# 1. Invalid keys rejected
	var bad1: Dictionary = KeybindMgr.rebind_action(&"p1_left", KEY_NONE, true, temp_save)
	assert_true(not bool(bad1.get("ok", true)), "Tu choi KEY_NONE")
	var bad2: Dictionary = KeybindMgr.rebind_action(&"p1_left", KEY_CAPSLOCK, true, temp_save)
	assert_true(not bool(bad2.get("ok", true)), "Tu choi KEY_CAPSLOCK")
	assert_action_keys(&"p1_left", [KEY_A], "p1_left van giu mac dinh sau khi tu choi phim loi")

	# 2. Valid rebind updates InputMap live + deadzone 0.5
	var r1: Dictionary = KeybindMgr.rebind_action(&"p1_left", KEY_J, true, temp_save)
	assert_true(bool(r1.get("ok", false)), "Gan p1_left = J thanh cong")
	assert_eq(r1.get("swapped_with", &""), &"", "Khong trung phim")
	assert_action_keys(&"p1_left", [KEY_J], "InputMap p1_left doi sang J")
	assert_near(InputMap.action_get_deadzone(&"p1_left"), 0.5, 0.0001, "Deadzone giu nguyen 0.5")

	# 3. Duplicate-key conflict -> smart swap
	var r2: Dictionary = KeybindMgr.rebind_action(&"p2_left", KEY_J, true, temp_save)
	assert_true(bool(r2.get("ok", false)), "Gan p2_left = J (trung p1_left) thanh cong bang swap")
	assert_eq(r2.get("swapped_with", &""), &"p1_left", "Bao hoan doi voi p1_left")
	assert_action_keys(&"p2_left", [KEY_J], "p2_left nhan J")
	assert_action_keys(&"p1_left", [KEY_LEFT], "p1_left nhan lai Left tu p2_left")

	# 4. Multi-key action preserves secondary key
	var r3: Dictionary = KeybindMgr.rebind_action(&"p1_jump", KEY_I, true, temp_save)
	assert_true(bool(r3.get("ok", false)), "Gan p1_jump primary = I")
	assert_action_keys(&"p1_jump", [KEY_I, KEY_SPACE], "p1_jump giu phim phu Space")

	# 5. Persistence round-trip
	KeybindMgr.reset_to_defaults(false)
	assert_action_keys(&"p2_left", [KEY_LEFT], "Tam reset in-memory ve mac dinh")
	KeybindMgr.apply_saved_bindings(temp_save, true)
	assert_action_keys(&"p2_left", [KEY_J], "Tai lai p2_left = J tu file save")
	assert_action_keys(&"p1_left", [KEY_LEFT], "Tai lai p1_left = Left tu file save")
	assert_action_keys(&"p1_jump", [KEY_I, KEY_SPACE], "Tai lai p1_jump = [I, Space] tu file save")

	# 6. Reset defaults restores exact spec & removes [keybinds] section
	KeybindMgr.reset_to_defaults(true, temp_save)
	assert_action_keys(&"p1_left", [KEY_A], "Reset p1_left = A")
	assert_action_keys(&"p1_jump", [KEY_W, KEY_SPACE], "Reset p1_jump = W+Space")
	assert_action_keys(&"p2_left", [KEY_LEFT], "Reset p2_left = Left")
	assert_action_keys(&"game_pause", [KEY_ESCAPE], "Reset game_pause = Esc")

	if FileAccess.file_exists(temp_save):
		DirAccess.remove_absolute(temp_save)


func test_settings_ui_keybind_capture_in_main_menu_and_pause_menu() -> void:
	var temp_save := OS.get_temp_dir().path_join("gdxv2_keybinds_ui_tmp.cfg")
	if FileAccess.file_exists(temp_save):
		DirAccess.remove_absolute(temp_save)
	KeybindMgr.reset_to_defaults(false)

	# MainMenu SettingsPanel keybind capture + hides MenuCard/MenuBox to avoid ghosting
	var menu := (load("res://ui/main_menu.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(menu)
	menu.call("_on_settings_pressed")
	assert_true(not (menu.get_node("MenuCard") as Control).visible, "MainMenu an MenuCard khi mo SettingsPanel")
	assert_true(not (menu.get_node("MenuBox") as Control).visible, "MainMenu an MenuBox khi mo SettingsPanel")
	assert_eq(KeybindMgr.key_label(KEY_LEFT), "Left", "Nhan phim Left ro rang")
	assert_eq(KeybindMgr.key_label(KEY_UP), "Up", "Nhan phim Up ro rang")
	var kb_sec := menu.get_node_or_null("SettingsPanel/SettingsBox/KeybindSettingsSection")
	assert_true(kb_sec != null, "MainMenu SettingsPanel co KeybindSettingsSection")
	if kb_sec != null:
		kb_sec.set("save_path", temp_save)
		kb_sec.call("begin_capture", &"p1_action")
		assert_true(bool(kb_sec.call("is_capturing")), "MainMenu vao trang thai cho phim")
		kb_sec.call("cancel_capture")
		assert_true(not bool(kb_sec.call("is_capturing")), "Huy cho phim thanh cong")
		assert_action_keys(&"p1_action", [KEY_S], "Huy khong lam doi phim p1_action")

		kb_sec.call("begin_capture", &"p1_action")
		var key_ev := InputEventKey.new()
		key_ev.physical_keycode = KEY_E
		key_ev.pressed = true
		kb_sec._input(key_ev)
		assert_action_keys(&"p1_action", [KEY_E], "Gan phim p1_action = E qua _input(InputEventKey) thanh cong")
		assert_true(not bool(kb_sec.call("is_capturing")), "Hoan tat capture sau _input")
		var ctrl_lbl := menu.get_node("ControlsStrip/ControlsLabel") as Label
		assert_true(ctrl_lbl.text.contains("E"), "ControlsStrip cap nhat live phim moi E")
	_despawn(menu)

	# PauseMenu SettingsPanel + capture blocks unpause + ui_cancel closes settings even when game_pause rebound
	host_root.get_tree().paused = false
	var pause := (load("res://ui/pause_menu.tscn") as PackedScene).instantiate() as Control
	host_root.add_child(pause)
	pause.call("toggle")
	assert_true(host_root.get_tree().paused and pause.visible, "PauseMenu mo khi toggle")
	pause.call("_on_settings_pressed")
	var p_set := pause.get_node_or_null("SettingsPanel") as Control
	assert_true(p_set != null and p_set.visible, "PauseMenu mo duoc SettingsPanel")
	var p_kb := pause.get_node_or_null("SettingsPanel/SettingsBox/KeybindSettingsSection")
	assert_true(p_kb != null, "PauseMenu SettingsPanel co KeybindSettingsSection")
	if p_kb != null:
		p_kb.set("save_path", temp_save)
		p_kb.call("begin_capture", &"game_restart_checkpoint")
		var esc_ev := InputEventAction.new()
		esc_ev.action = &"game_pause"
		esc_ev.pressed = true
		pause._unhandled_input(esc_ev)
		assert_true(host_root.get_tree().paused and p_set.visible, "Dang cho gan phim -> game_pause KHONG unpause")
		var esc_key := InputEventKey.new()
		esc_key.physical_keycode = KEY_ESCAPE
		esc_key.pressed = true
		p_kb._input(esc_key)
		assert_true(not bool(p_kb.call("is_capturing")), "Phim Esc qua _input huy capture")
		# Rebind game_pause -> KEY_P, verify ui_cancel still closes PauseMenu SettingsPanel
		KeybindMgr.rebind_action(&"game_pause", KEY_P, true, temp_save)
		var cancel_ev := InputEventAction.new()
		cancel_ev.action = &"ui_cancel"
		cancel_ev.pressed = true
		pause._unhandled_input(cancel_ev)
		assert_true(host_root.get_tree().paused and not p_set.visible, "ui_cancel dong PauseMenu SettingsPanel ngay ca khi game_pause doi sang P")
		p_kb.call("reset_defaults")
	pause.call("resume")
	_despawn(pause)
	host_root.get_tree().paused = false

	# Final guarantee: defaults restored & temp file deleted
	KeybindMgr.reset_to_defaults(false)
	if FileAccess.file_exists(temp_save):
		DirAccess.remove_absolute(temp_save)
