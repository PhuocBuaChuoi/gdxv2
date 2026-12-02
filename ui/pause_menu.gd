extends Control

## T8.04 — Menu tạm dừng: Tiếp tục / Checkpoint / Chơi lại / Cài đặt (Âm lượng, Ngôn ngữ, Chủ đề, Đổi phím) / Chọn màn.

const SELECT_SCENE := "res://ui/level_select.tscn"
const PanelDecor = preload("res://ui/themed_panel_decor.gd")
const KeybindMgr = preload("res://resources/keybind_manager.gd")
const KeybindSection = preload("res://ui/keybind_settings_section.gd")

@onready var _card: Control = get_node_or_null("Card") as Control
@onready var _menu_box: Control = get_node_or_null("MenuBox") as Control
@onready var _title: Label = get_node_or_null("MenuBox/Title") as Label
@onready var _resume_btn: Button = get_node_or_null("MenuBox/ResumeBtn") as Button
@onready var _ckpt_btn: Button = get_node_or_null("MenuBox/CheckpointBtn") as Button
@onready var _restart_btn: Button = get_node_or_null("MenuBox/RestartBtn") as Button
@onready var _settings_btn: Button = get_node_or_null("MenuBox/SettingsBtn") as Button
@onready var _select_btn: Button = get_node_or_null("MenuBox/SelectBtn") as Button
@onready var _return_editor_btn: Button = get_node_or_null("MenuBox/ReturnEditorBtn") as Button

var _settings_panel: PanelContainer = null
var _settings_title: Label = null
var _vol_label: Label = null
var _vol_slider: HSlider = null
var _vol_val: Label = null
var _lang_label: Label = null
var _lang_btn: Button = null
var _theme_label: Label = null
var _theme_btn: Button = null
var _keybinds_section: VBoxContainer = null
var _settings_close_btn: Button = null
var _theme_cb: Callable
var _keybind_cb: Callable


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	KeybindMgr.apply_saved_bindings()
	if _card != null:
		PanelDecor.attach(_card, true, 26.0, true)
	_build_settings_panel()
	LocalePack.subscribe(Callable(self, "_on_locale_changed"))
	_theme_cb = Callable(self, "_on_theme_changed")
	UiThemeManager.subscribe(_theme_cb)
	_keybind_cb = Callable(self, "_on_keybinds_changed")
	KeybindMgr.subscribe(_keybind_cb)
	_apply_theme_visuals()
	_apply_locale()


func _exit_tree() -> void:
	LocalePack.unsubscribe(Callable(self, "_on_locale_changed"))
	if _theme_cb.is_valid():
		UiThemeManager.unsubscribe(_theme_cb)
	if _keybind_cb.is_valid():
		KeybindMgr.unsubscribe(_keybind_cb)


func _build_settings_panel() -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.name = "SettingsPanel"
	_settings_panel.visible = false
	_settings_panel.z_index = 10
	_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	_settings_panel.offset_left = -390.0
	_settings_panel.offset_top = -315.0
	_settings_panel.offset_right = 390.0
	_settings_panel.offset_bottom = 315.0
	add_child(_settings_panel)

	var vbox := VBoxContainer.new()
	vbox.name = "SettingsBox"
	vbox.add_theme_constant_override("separation", 10)
	_settings_panel.add_child(vbox)
	PanelDecor.attach(_settings_panel, true, 26.0, false)

	_settings_title = Label.new()
	_settings_title.add_theme_font_size_override("font_size", 26)
	_settings_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_settings_title)

	# Volume row
	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 14)
	vbox.add_child(vol_row)

	_vol_label = Label.new()
	_vol_label.custom_minimum_size = Vector2(130, 0)
	_vol_label.add_theme_font_size_override("font_size", 19)
	vol_row.add_child(_vol_label)

	_vol_slider = HSlider.new()
	_vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vol_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_vol_slider.min_value = -24.0
	_vol_slider.max_value = 0.0
	var audio := get_node_or_null("/root/AudioManager")
	var init_db := float(audio.get("volume_db")) if audio != null else 0.0
	_vol_slider.value = init_db
	_vol_slider.value_changed.connect(_on_volume_changed)
	vol_row.add_child(_vol_slider)

	_vol_val = Label.new()
	_vol_val.custom_minimum_size = Vector2(64, 0)
	_vol_val.add_theme_font_size_override("font_size", 19)
	_vol_val.add_theme_color_override("font_color", Color(1.0, 0.84, 0.3, 1.0))
	_vol_val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_refresh_volume_label(init_db)
	vol_row.add_child(_vol_val)

	# Language row
	var lang_row := HBoxContainer.new()
	lang_row.add_theme_constant_override("separation", 14)
	vbox.add_child(lang_row)

	_lang_label = Label.new()
	_lang_label.custom_minimum_size = Vector2(130, 0)
	_lang_label.add_theme_font_size_override("font_size", 19)
	lang_row.add_child(_lang_label)

	_lang_btn = Button.new()
	_lang_btn.custom_minimum_size = Vector2(0, 42)
	_lang_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lang_btn.add_theme_font_size_override("font_size", 19)
	_lang_btn.expand_icon = true
	_lang_btn.pressed.connect(_on_lang_pressed)
	lang_row.add_child(_lang_btn)

	# Theme row
	var theme_row := HBoxContainer.new()
	theme_row.add_theme_constant_override("separation", 14)
	vbox.add_child(theme_row)

	_theme_label = Label.new()
	_theme_label.custom_minimum_size = Vector2(130, 0)
	_theme_label.add_theme_font_size_override("font_size", 19)
	theme_row.add_child(_theme_label)

	_theme_btn = Button.new()
	_theme_btn.custom_minimum_size = Vector2(0, 42)
	_theme_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_theme_btn.add_theme_font_size_override("font_size", 19)
	_theme_btn.pressed.connect(_on_theme_pressed)
	theme_row.add_child(_theme_btn)

	# Interactive keybinds section
	_keybinds_section = KeybindSection.new()
	_keybinds_section.name = "KeybindSettingsSection"
	vbox.add_child(_keybinds_section)

	_settings_close_btn = Button.new()
	_settings_close_btn.name = "CloseSettingsBtn"
	_settings_close_btn.custom_minimum_size = Vector2(0, 42)
	_settings_close_btn.add_theme_font_size_override("font_size", 19)
	_settings_close_btn.pressed.connect(_on_settings_close_pressed)
	vbox.add_child(_settings_close_btn)


func _on_locale_changed(_locale: String) -> void:
	_apply_locale()


func _on_theme_changed(_theme_id: String) -> void:
	_apply_theme_visuals()
	_apply_locale()


func _on_keybinds_changed() -> void:
	if _ckpt_btn != null:
		_ckpt_btn.text = LocalePack.tr_key("pause_checkpoint_fmt", [KeybindMgr.action_keys_label(&"game_restart_checkpoint")])


func _apply_theme_visuals() -> void:
	var accent := UiThemeManager.accent_color()
	if _title != null:
		_title.add_theme_color_override("font_color", accent)
	if _settings_title != null:
		_settings_title.add_theme_color_override("font_color", accent)


func _apply_locale() -> void:
	if _title != null:
		_title.text = LocalePack.tr_key("pause_title")
	if _resume_btn != null:
		_resume_btn.text = LocalePack.tr_key("pause_resume")
	if _ckpt_btn != null:
		_ckpt_btn.text = LocalePack.tr_key("pause_checkpoint_fmt", [KeybindMgr.action_keys_label(&"game_restart_checkpoint")])
	if _restart_btn != null:
		_restart_btn.text = LocalePack.tr_key("pause_restart")
	if _settings_btn != null:
		_settings_btn.text = LocalePack.tr_key("pause_settings")
	if _select_btn != null:
		_select_btn.text = LocalePack.tr_key("pause_select")
	if _return_editor_btn != null:
		_return_editor_btn.text = LocalePack.tr_key("pause_return_editor")
	if _settings_title != null:
		_settings_title.text = LocalePack.tr_key("settings_title")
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
	if _settings_close_btn != null:
		_settings_close_btn.text = LocalePack.tr_key("settings_close")


func _sync_playtest_mode() -> void:
	var mgr := get_node_or_null("/root/LevelManager")
	var playtesting := mgr != null and bool(mgr.get("is_playtest"))
	if _return_editor_btn != null:
		_return_editor_btn.visible = playtesting
	if _select_btn != null:
		_select_btn.visible = not playtesting


func _is_complete_popup_visible() -> bool:
	var parent := get_parent()
	if parent == null:
		return false
	for sibling_name in ["CompletePopup", "LevelCompletePopup"]:
		var sibling := parent.get_node_or_null(sibling_name) as CanvasItem
		if sibling != null and sibling.visible:
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if _keybinds_section != null and _keybinds_section.is_capturing():
		return
	if _settings_panel != null and _settings_panel.visible and (event.is_action_pressed("game_pause") or event.is_action_pressed("ui_cancel")):
		_on_settings_close_pressed()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("game_pause"):
		if not get_tree().paused and _is_complete_popup_visible():
			return
		toggle()
		get_viewport().set_input_as_handled()


func toggle() -> void:
	if get_tree().paused:
		resume()
	else:
		if _is_complete_popup_visible():
			return
		_sync_playtest_mode()
		_close_settings_quiet()
		get_tree().paused = true
		visible = true


func resume() -> void:
	_close_settings_quiet()
	get_tree().paused = false
	visible = false


func _close_settings_quiet() -> void:
	if _keybinds_section != null:
		_keybinds_section.cancel_capture()
	if _settings_panel != null:
		_settings_panel.visible = false
	if _card != null:
		_card.visible = true
	if _menu_box != null:
		_menu_box.visible = true


func _on_settings_pressed() -> void:
	AudioManager.play_sfx("click")
	if _vol_slider != null:
		var audio := get_node_or_null("/root/AudioManager")
		if audio != null:
			var db := float(audio.get("volume_db"))
			_vol_slider.value = db
			_refresh_volume_label(db)
	if _card != null:
		_card.visible = false
	if _menu_box != null:
		_menu_box.visible = false
	if _settings_panel != null:
		_settings_panel.visible = true


func _on_settings_close_pressed() -> void:
	AudioManager.play_sfx("click")
	_close_settings_quiet()


func _on_lang_pressed() -> void:
	AudioManager.play_sfx("click")
	LocalePack.cycle_locale()


func _on_theme_pressed() -> void:
	AudioManager.play_sfx("click")
	UiThemeManager.cycle_theme()


func _on_volume_changed(value: float) -> void:
	var audio := get_node_or_null("/root/AudioManager")
	if audio != null:
		audio.call("set_volume", value)
	_refresh_volume_label(value)


func _refresh_volume_label(db: float) -> void:
	if _vol_val == null:
		return
	var pct := clampi(int(round(((db + 24.0) / 24.0) * 100.0)), 0, 100)
	_vol_val.text = "%d%%" % pct


func _on_resume_pressed() -> void:
	AudioManager.play_sfx("click")
	resume()


func _on_checkpoint_pressed() -> void:
	AudioManager.play_sfx("click")
	var coord := _coordinator()
	get_tree().paused = false
	visible = false
	if coord != null and coord.has_method("is_respawning") and bool(coord.call("is_respawning")):
		return
	if coord == null or not bool(coord.call("request_respawn", 1)):
		_manager_reload()


func _on_restart_pressed() -> void:
	AudioManager.play_sfx("click")
	get_tree().paused = false
	visible = false
	_manager_reload()


func _on_select_pressed() -> bool:
	AudioManager.play_sfx("click")
	get_tree().paused = false
	visible = false
	var mgr := get_node_or_null("/root/LevelManager")
	if mgr != null and mgr.has_method("exit_to_level_select"):
		mgr.call("exit_to_level_select")
	return get_tree().change_scene_to_file(SELECT_SCENE) == OK


func _on_return_editor_pressed() -> void:
	AudioManager.play_sfx("click")
	get_tree().paused = false
	visible = false
	var mgr := get_node_or_null("/root/LevelManager")
	if mgr != null and mgr.has_method("return_to_editor"):
		mgr.call("return_to_editor")


func _coordinator() -> Node:
	var ancestor: Node = get_parent()
	while ancestor != null:
		var nested := ancestor.get_node_or_null("RespawnCoordinator")
		if nested != null:
			return nested
		ancestor = ancestor.get_parent()
	var sc: Node = get_tree().current_scene
	if sc == null:
		return null
	var direct := sc.get_node_or_null("RespawnCoordinator")
	if direct != null:
		return direct
	return sc.find_child("RespawnCoordinator", true, false)


func _manager_reload() -> void:
	var mgr: Node = get_node_or_null("/root/LevelManager")
	if mgr != null:
		mgr.call("reload_current_level")
