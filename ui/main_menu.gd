extends Control

## T8.01 — Menu chính: Chơi tiếp, Chọn màn, Tạo màn, Shop Skin, Cài đặt (Âm lượng + 5 Ngôn ngữ + 4 Chủ đề UI), Thoát.
## Manager inject được để test headless (không đổi scene thật).

const SELECT_SCENE := "res://ui/level_select.tscn"
const HUB_SCENE := "res://ui/custom_levels_hub.tscn"
const SHOP_SCENE := "res://ui/skin_shop.tscn"
const Skins = preload("res://resources/character_skins.gd")
const PanelDecor = preload("res://ui/themed_panel_decor.gd")
const KeybindMgr = preload("res://resources/keybind_manager.gd")
const KeybindSection = preload("res://ui/keybind_settings_section.gd")

var manager: Node = null
var _settings_title: Label = null
var _keybinds_section: VBoxContainer = null
var _settings_close_btn: Button = null
var _keybind_cb: Callable

@onready var _stage_bg: Node = get_node_or_null("StageBackground")
@onready var _menu_card: Control = get_node_or_null("MenuCard") as Control
@onready var _menu_box: Control = get_node_or_null("MenuBox") as Control
@onready var _settings: Control = $SettingsPanel
@onready var _settings_box: VBoxContainer = $SettingsPanel/SettingsBox
@onready var _volume: HSlider = $SettingsPanel/SettingsBox/VolumeRow/VolumeSlider
@onready var _volume_val: Label = $SettingsPanel/SettingsBox/VolumeRow/VolumeValue
@onready var _console_tag: Label = $MenuBox/ConsoleTag
@onready var _play_btn: Button = $MenuBox/PlayBtn
@onready var _select_btn: Button = $MenuBox/SelectBtn
@onready var _editor_btn: Button = get_node_or_null("MenuBox/EditorBtn") as Button
@onready var _shop_btn: Button = get_node_or_null("MenuBox/ShopBtn") as Button
@onready var _settings_btn: Button = $MenuBox/SettingsBtn
@onready var _quit_btn: Button = $MenuBox/QuitBtn
@onready var _vol_label: Label = $SettingsPanel/SettingsBox/VolumeRow/VolumeLabel
@onready var _lang_label: Label = $SettingsPanel/SettingsBox/LangRow/LangLabel
@onready var _lang_btn: Button = $SettingsPanel/SettingsBox/LangRow/LangBtn
@onready var _theme_label: Label = get_node_or_null("SettingsPanel/SettingsBox/ThemeRow/ThemeLabel") as Label
@onready var _theme_btn: Button = get_node_or_null("SettingsPanel/SettingsBox/ThemeRow/ThemeBtn") as Button
@onready var _controls_label: Label = $ControlsStrip/ControlsLabel
@onready var _coins_label: Label = get_node_or_null("CoinsPill/CoinsRow/CoinsLabel") as Label
@onready var _progress_badge: Label = get_node_or_null("ProfilePill/ProfileRow/ProgressBadge") as Label
@onready var _p1_skin_icon: TextureRect = get_node_or_null("ProfilePill/ProfileRow/P1SkinIcon") as TextureRect
@onready var _p2_skin_icon: TextureRect = get_node_or_null("ProfilePill/ProfileRow/P2SkinIcon") as TextureRect
@onready var _dance_hint_label: Label = get_node_or_null("DanceHintLabel") as Label
@onready var _dancer_p1: Node = get_node_or_null("DancerP1")
@onready var _dancer_p2: Node = get_node_or_null("DancerP2")
var _ac_badge: Label = null


func _ready() -> void:
	var av := get_node_or_null("/root/AssetVault")
	if av != null and av.has_method("evict_gameplay_caches"):
		av.call("evict_gameplay_caches")
	if manager == null:
		manager = get_node_or_null("/root/LevelManager")
	KeybindMgr.apply_saved_bindings()
	_settings.visible = false
	_setup_settings_extensions()
	if _menu_card != null:
		PanelDecor.attach(_menu_card, true, 26.0, true)
	if _settings != null:
		PanelDecor.attach(_settings, true, 26.0, false)
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null and _volume != null:
		var db := float(audio.get("volume_db"))
		_volume.value = db
		_refresh_volume_label(db)
	if audio != null:
		audio.call("play_music", "menu")
	LocalePack.subscribe(Callable(self, "_on_locale_changed"))
	UiThemeManager.subscribe(Callable(self, "_on_theme_changed"))
	_keybind_cb = Callable(self, "_on_keybinds_changed")
	KeybindMgr.subscribe(_keybind_cb)
	UiThemeManager.apply_saved_theme()
	_apply_theme_visuals()
	_apply_locale()
	_refresh_economy_and_skins()
	_setup_anticheat_badge()
	_setup_eac_corner_logo()
	StartupSplashOverlay.attach_to(self)
	if OS.get_cmdline_user_args().has("--self-check"):
		_run_release_self_check.call_deferred()
	elif OS.get_cmdline_user_args().has("--screenshot"):
		get_tree().call_deferred("change_scene_to_file", "res://levels/level_01.tscn")


func _setup_settings_extensions() -> void:
	if _settings_box == null:
		return
	_settings_title = Label.new()
	_settings_title.name = "SettingsTitle"
	_settings_title.add_theme_font_size_override("font_size", 26)
	_settings_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_settings_box.add_child(_settings_title)
	_settings_box.move_child(_settings_title, 0)

	_keybinds_section = KeybindSection.new()
	_keybinds_section.name = "KeybindSettingsSection"
	_settings_box.add_child(_keybinds_section)

	_settings_close_btn = Button.new()
	_settings_close_btn.name = "CloseSettingsBtn"
	_settings_close_btn.custom_minimum_size = Vector2(0, 42)
	_settings_close_btn.add_theme_font_size_override("font_size", 19)
	_settings_close_btn.pressed.connect(_on_settings_close_pressed)
	_settings_box.add_child(_settings_close_btn)


func _setup_anticheat_badge() -> void:
	if _ac_badge != null:
		return
	var pill := PanelContainer.new()
	pill.name = "AntiCheatStatusPill"
	pill.position = Vector2(26.0, 86.0)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.10, 0.14, 0.88)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.18, 0.92, 0.64, 0.78)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 10.0
	sb.content_margin_right = 10.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	pill.add_theme_stylebox_override("panel", sb)
	_ac_badge = Label.new()
	_ac_badge.add_theme_font_size_override("font_size", 13)
	pill.add_child(_ac_badge)
	add_child(pill)
	_refresh_anticheat_badge()


func _refresh_anticheat_badge() -> void:
	if _ac_badge == null:
		return
	var eos := get_node_or_null("/root/EosEacManager")
	var guard := get_node_or_null("/root/AntiCheatGuard")
	var st := str(eos.get("state")) if eos != null else "LOCAL"
	var ver := str(eos.get("sdk_version")).split("-")[0] if eos != null and str(eos.get("sdk_version")) != "" else "1.20"
	var viols := int(guard.get("total_violations")) if guard != null else 0
	if st == "INTEGRITY_VIOLATION" or viols > 0:
		_ac_badge.text = "ANTI-CHEAT: ALERT (%d)" % maxi(1, viols)
		_ac_badge.add_theme_color_override("font_color", Color(1.0, 0.35, 0.38, 1.0))
	elif st == "EAC_PROTECTED":
		_ac_badge.text = "EAC KERNEL + GUARD ACTIVE · EOS %s" % ver
		_ac_badge.add_theme_color_override("font_color", Color(0.28, 1.0, 0.68, 1.0))
	else:
		_ac_badge.text = "ANTI-CHEAT GUARD ACTIVE · EOS %s" % ver
		_ac_badge.add_theme_color_override("font_color", Color(0.35, 0.95, 0.82, 1.0))


func _setup_eac_corner_logo() -> void:
	if get_node_or_null("EacCornerLogo") != null:
		return
	var panel := PanelContainer.new()
	panel.name = "EacCornerLogo"
	panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.offset_left = -286.0
	panel.offset_right = -20.0
	panel.offset_top = -84.0
	panel.offset_bottom = -16.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.09, 0.17, 0.88)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(0.24, 0.84, 1.0, 0.58)
	sb.corner_radius_top_left = 8
	sb.corner_radius_top_right = 8
	sb.corner_radius_bottom_left = 8
	sb.corner_radius_bottom_right = 8
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 4.0
	sb.content_margin_bottom = 4.0
	panel.add_theme_stylebox_override("panel", sb)

	var tr := TextureRect.new()
	tr.name = "EacLogoTexture"
	tr.custom_minimum_size = Vector2(246, 58)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var av := get_node_or_null("/root/AssetVault")
	var tex: Texture2D = null
	if av != null and av.has_method("get_texture"):
		tex = av.call("get_texture", "res://assets/sprites/eac_logo.png") as Texture2D
	if tex == null and ResourceLoader.exists("res://assets/sprites/eac_logo.png"):
		tex = load("res://assets/sprites/eac_logo.png") as Texture2D
	tr.texture = tex
	panel.add_child(tr)
	add_child(panel)


func _run_release_self_check() -> void:
	var mgr: Node = manager if manager != null else get_node_or_null("/root/LevelManager")
	var av: Node = get_node_or_null("/root/AssetVault")
	var eos: Node = get_node_or_null("/root/EosEacManager")
	var camp_cnt := int(mgr.get("campaign_total")) if mgr != null else -1
	var lvls: Array = (mgr.get("levels") as Array) if mgr != null else []
	var all_loadable := camp_cnt >= 6
	var terrain_cells: Array[int] = []
	var terrain_ok := true
	for i in range(6):
		var lpath := "res://levels/level_%02d.tscn" % (i + 1)
		if not ResourceLoader.exists(lpath):
			all_loadable = false
			terrain_ok = false
			terrain_cells.append(-1)
			continue
		var ps := load(lpath) as PackedScene
		if ps == null:
			all_loadable = false
			terrain_ok = false
			terrain_cells.append(-1)
			continue
		var inst := ps.instantiate()
		var amap: Variant = inst.get("ascii_map")
		var amap_len := (amap as PackedStringArray).size() if amap is PackedStringArray else 0
		var tl := inst.get_node_or_null("TerrainLayer") as TileMapLayer
		if tl != null and inst.has_method("paint_terrain"):
			inst.set("terrain_layer", tl)
			inst.call("paint_terrain")
		var cells := tl.get_used_cells().size() if tl != null else 0
		terrain_cells.append(cells)
		if amap_len < 10 or cells < 100 or tl == null or tl.tile_set == null:
			terrain_ok = false
		inst.free()
	var vault_ok := bool(av.call("is_mounted")) if av != null else false
	var ufo_ok := (av.call("get_texture", "res://assets/sprites/player_ufo.png") != null) if av != null else false
	var editor_icons_ok := (
		ResourceLoader.exists("res://assets/sprites/ai_tile_cyber_block.png")
		and ResourceLoader.exists("res://assets/sprites/ai_cyber_arrow.png")
	)
	var eos_ok := Engine.has_singleton("IEOS")
	var eos_ver := str(eos.get("sdk_version")) if eos != null else ""
	var eos_cfg: Dictionary = eos.get("config") as Dictionary if eos != null and eos.get("config") is Dictionary else {}
	var creds_src := str(eos_cfg.get("credentials_source", ""))
	var creds_loaded := EosConfig.has_portal_credentials(eos_cfg)
	var mcp_absent := (get_node_or_null("/root/GodotMcpRuntime") == null)
	var exe_dir := OS.get_executable_path().get_base_dir()
	var no_plain_cfg_file := not FileAccess.file_exists(exe_dir.path_join("eos_credentials.cfg"))
	var manifest_res: Dictionary = eos.call("verify_release_manifest") if eos != null and eos.has_method("verify_release_manifest") else {"ok": true, "present": false}
	var manifest_ok := bool(manifest_res.get("ok", false))
	var bonus_dir := CustomLevelStore.pack_bonus_levels_dir()
	var bonus_pack_present := (bonus_dir != "" and DirAccess.dir_exists_absolute(bonus_dir))
	var listed_custom := CustomLevelStore.list_level_files()
	var sample_count := 0
	for cp in listed_custom:
		if cp.get_file().begins_with("sample_"):
			sample_count += 1
	var samples_ok := (sample_count >= 3) if (bonus_pack_present or OS.has_feature("editor")) else true
	var extra_vault_mounted := bool(av.call("has_extra_vault")) if av != null and av.has_method("has_extra_vault") else false
	var extra_ufo_ok := (av.call("get_texture", "res://assets/sprites/player_ufo_alt.png") != null) if extra_vault_mounted else true
	var pre_decompressed := int((av.call("stats") as Dictionary).get("bytes_decompressed_ram", -1)) if av != null else -1
	print("RELEASE_SELF_CHECK=" + JSON.stringify({
		"app_name": str(ProjectSettings.get_setting("application/config/name", "")),
		"scene": "MainMenu",
		"campaign_total": camp_cnt,
		"levels_head": lvls.slice(0, 6),
		"all_6_campaign_exist": all_loadable,
		"terrain_cells_per_level": terrain_cells,
		"terrain_ok": terrain_ok,
		"editor_icons_ok": editor_icons_ok,
		"bonus_levels_installed": bonus_pack_present,
		"bonus_samples_count": sample_count,
		"samples_ok": samples_ok,
		"extra_assets_installed": extra_vault_mounted,
		"extra_ufo_ok": extra_ufo_ok,
		"vault_mounted": vault_ok,
		"vault_ufo_loaded": ufo_ok,
		"vault_bytes_decompressed_ram": pre_decompressed,
		"eos_loaded": eos_ok,
		"eos_version": eos_ver,
		"eos_creds_source": creds_src,
		"eos_creds_loaded": creds_loaded,
		"no_plaintext_cfg_file": no_plain_cfg_file,
		"mcp_autoload_absent": mcp_absent,
		"manifest_check": manifest_res,
	}))
	var ok := (
		camp_cnt == 6 and all_loadable and terrain_ok and editor_icons_ok
		and samples_ok and extra_ufo_ok and vault_ok and ufo_ok and eos_ok and manifest_ok
		and creds_loaded and no_plain_cfg_file and mcp_absent
		and (OS.has_feature("editor") or creds_src == "encrypted_vault")
	)
	get_tree().quit(0 if ok else 2)


func _exit_tree() -> void:
	LocalePack.unsubscribe(Callable(self, "_on_locale_changed"))
	UiThemeManager.unsubscribe(Callable(self, "_on_theme_changed"))
	if _keybind_cb.is_valid():
		KeybindMgr.unsubscribe(_keybind_cb)


func _unhandled_input(event: InputEvent) -> void:
	if _settings != null and _settings.visible and event.is_action_pressed("ui_cancel"):
		if _keybinds_section != null and _keybinds_section.is_capturing():
			return
		_on_settings_close_pressed()
		get_viewport().set_input_as_handled()


func _on_locale_changed(_locale: String) -> void:
	_apply_locale()
	_refresh_economy_and_skins()


func _on_theme_changed(_theme_id: String) -> void:
	_apply_theme_visuals()
	_apply_locale()


func _on_keybinds_changed() -> void:
	if _controls_label != null:
		_controls_label.text = KeybindMgr.build_controls_hint()
	if _dance_hint_label != null:
		_dance_hint_label.text = KeybindMgr.build_dance_hint()


func _apply_theme_visuals() -> void:
	if _stage_bg != null:
		_stage_bg.set("background", UiThemeManager.stage_backdrop())
	var pal := UiThemeManager.palette()
	var accent: Color = pal.get("accent", Color(0.24, 0.95, 1.0)) as Color
	if _console_tag != null:
		_console_tag.add_theme_color_override("font_color", accent)
	if _settings_title != null:
		_settings_title.add_theme_color_override("font_color", accent)
	if _play_btn != null:
		var p_norm := _play_btn.get_theme_stylebox("normal")
		if p_norm is StyleBoxFlat:
			(p_norm as StyleBoxFlat).border_color = accent


func _refresh_economy_and_skins() -> void:
	var mgr: Node = manager if manager != null else get_node_or_null("/root/LevelManager")
	var coins_amt := int(mgr.get("coins")) if mgr != null and mgr.get("coins") != null else 0
	if _coins_label != null:
		_coins_label.text = LocalePack.tr_key("menu_coins", [coins_amt])
	if _progress_badge != null and mgr != null:
		var unlocked := int(mgr.get("unlocked"))
		var camp := int(mgr.call("campaign_count")) if mgr.has_method("campaign_count") else 6
		_progress_badge.text = LocalePack.tr_key("menu_progress_badge", [mini(unlocked, maxi(camp, 1)), maxi(camp, 1)])
	var s1 := str(mgr.call("get_equipped_skin", 1)) if mgr != null and mgr.has_method("get_equipped_skin") else "bird"
	var s2 := str(mgr.call("get_equipped_skin", 2)) if mgr != null and mgr.has_method("get_equipped_skin") else "frog"
	if _p1_skin_icon != null:
		_p1_skin_icon.texture = Skins.preview_texture(s1)
	if _p2_skin_icon != null:
		_p2_skin_icon.texture = Skins.preview_texture(s2)
	if _dancer_p1 != null and _dancer_p1.has_method("refresh_skin"):
		_dancer_p1.call("refresh_skin")
	if _dancer_p2 != null and _dancer_p2.has_method("refresh_skin"):
		_dancer_p2.call("refresh_skin")


func _apply_locale() -> void:
	if _console_tag != null:
		_console_tag.text = LocalePack.tr_key("menu_console_tag")
	if _play_btn != null:
		_play_btn.text = LocalePack.tr_key("menu_play")
	if _select_btn != null:
		_select_btn.text = LocalePack.tr_key("menu_select")
	if _editor_btn != null:
		_editor_btn.text = LocalePack.tr_key("menu_editor")
	if _shop_btn != null:
		_shop_btn.text = LocalePack.tr_key("menu_shop")
	if _settings_btn != null:
		_settings_btn.text = LocalePack.tr_key("menu_settings")
	if _quit_btn != null:
		_quit_btn.text = LocalePack.tr_key("menu_quit")
	if _vol_label != null:
		_vol_label.text = LocalePack.tr_key("settings_volume")
	if _lang_label != null:
		_lang_label.text = LocalePack.tr_key("settings_language")
	if _lang_btn != null:
		_lang_btn.text = LocalePack.tr_key("lang_name")
		_lang_btn.icon = LocalePack.get_flag_texture(LocalePack.get_locale())
	if _theme_label != null:
		_theme_label.text = LocalePack.tr_key("settings_theme")
	if _theme_btn != null:
		var pal := UiThemeManager.palette()
		_theme_btn.text = LocalePack.tr_key(str(pal.get("name_key", "theme_cyber_cyan")))
	if _settings_title != null:
		_settings_title.text = LocalePack.tr_key("settings_title")
	if _settings_close_btn != null:
		_settings_close_btn.text = LocalePack.tr_key("settings_close")
	if _controls_label != null:
		_controls_label.text = KeybindMgr.build_controls_hint()
	if _dance_hint_label != null:
		_dance_hint_label.text = KeybindMgr.build_dance_hint()


func _play_index(mgr: Node) -> int:
	var count: int = int(mgr.call("level_count"))
	if count <= 0:
		return -1
	return clampi(int(mgr.get("unlocked")) - 1, 0, count - 1)


func _on_play_pressed() -> bool:
	AudioManager.play_sfx("click")
	var mgr: Node = manager if manager != null else get_node_or_null("/root/LevelManager")
	if mgr == null:
		return false
	var idx: int = _play_index(mgr)
	if idx < 0:
		return false
	return bool(mgr.call("load_level", idx))


func _on_select_pressed() -> bool:
	AudioManager.play_sfx("click")
	return get_tree().change_scene_to_file(SELECT_SCENE) == OK


func _on_editor_pressed() -> bool:
	AudioManager.play_sfx("click")
	return get_tree().change_scene_to_file(HUB_SCENE) == OK


func _on_shop_pressed() -> bool:
	AudioManager.play_sfx("click")
	return get_tree().change_scene_to_file(SHOP_SCENE) == OK


func _on_settings_pressed() -> void:
	AudioManager.play_sfx("click")
	_settings.visible = not _settings.visible
	if not _settings.visible and _keybinds_section != null:
		_keybinds_section.cancel_capture()
	if _menu_card != null:
		_menu_card.visible = not _settings.visible
	if _menu_box != null:
		_menu_box.visible = not _settings.visible
	if _dance_hint_label != null:
		_dance_hint_label.visible = not _settings.visible


func _on_settings_close_pressed() -> void:
	AudioManager.play_sfx("click")
	if _keybinds_section != null:
		_keybinds_section.cancel_capture()
	_settings.visible = false
	if _menu_card != null:
		_menu_card.visible = true
	if _menu_box != null:
		_menu_box.visible = true
	if _dance_hint_label != null:
		_dance_hint_label.visible = true


func _on_lang_pressed() -> void:
	AudioManager.play_sfx("click")
	LocalePack.cycle_locale()


func _on_theme_pressed() -> void:
	AudioManager.play_sfx("click")
	UiThemeManager.cycle_theme()


func _on_volume_changed(value: float) -> void:
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("set_volume", value)
	_refresh_volume_label(value)


func _refresh_volume_label(db: float) -> void:
	if _volume_val == null:
		return
	var pct := clampi(int(round(((db + 24.0) / 24.0) * 100.0)), 0, 100)
	_volume_val.text = "%d%%" % pct


func _on_quit_pressed() -> void:
	get_tree().quit()
